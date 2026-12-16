using Perch.Core.Bridge;
using Perch.Core.Protocol;

namespace Perch.Core.State;

public enum ConnectionState
{
    Disconnected,
    Connecting,
    Online,
    Faulted,
}

/// What the reader may ask the bridge to do with its own next-turn queue. Nothing here
/// sends a waiting message by itself: `Resume` lifts a park and lets the bridge drain in
/// order, `Pause` parks everything, and `Cancel` drops one message that has not been
/// handed to a runtime yet. DismissUncertain only removes a reviewed queue entry.
public enum QueueAction
{
    Resume,
    Pause,
    Cancel,
    DismissUncertain,
}

/// Raised on any change the UI should reflect. The controller mutates state on the
/// caller's thread; the WPF layer marshals these to the dispatcher.
public interface ISessionObserver
{
    void OnConnectionStateChanged();
    void OnCatalogChanged();
    void OnSelectionChanged();
    void OnTranscriptChanged();
    void OnOutboxChanged();
    void OnError(string message);
}

/// A no-op observer, so the controller is usable from tests without a UI.
public sealed class NullSessionObserver : ISessionObserver
{
    public static readonly NullSessionObserver Instance = new();
    public void OnConnectionStateChanged() { }
    public void OnCatalogChanged() { }
    public void OnSelectionChanged() { }
    public void OnTranscriptChanged() { }
    public void OnOutboxChanged() { }
    public void OnError(string message) { }
}

/// Connection configuration validated before any SSH process starts. The local
/// forward port is allocated per connection by the coordinator, not fixed by the user:
/// the user supplies the SSH alias and the *remote* bridge loopback port.
public sealed record ConnectionConfig(
    string Destination,
    int RemotePort,
    int ForwardReadyTimeoutMs = 15000,
    int PollIntervalMs = 1500,
    int IdlePollIntervalMs = 4000)
{
    public void Validate()
    {
        Ssh.SshCommand.ValidateDestination(Destination);
        Ssh.SshCommand.ValidatePort(RemotePort, "远端桥接端口");
    }
}

/// Owns one connection to one remote bridge and the currently selected session.
///
/// Correctness rules this class enforces (all covered by tests against real fixtures):
///   * a connection generation token: a poll that returns after a reconnect or
///     disconnect is discarded, never applied;
///   * a selection generation token: a snapshot for a previously selected session
///     cannot overwrite the newly selected one;
///   * transcript merges by index, so repeated polls never re-append the growing reply;
///   * an older page extends the held window backwards only when it joins it exactly;
///     a page that does not — or that the bridge refuses because history was replaced —
///     ends in a clean first-page re-read, never in a partial append;
///   * cancel (abort the live turn) and disconnect (release only this client) are
///     separate operations with separate effects;
///   * a pending approval or question is answered only by an explicit decision the
///     reader made — polling reads it, an offline client refuses, and nothing is ever
///     approved or denied on its own.
public sealed class SessionController
{
    private readonly BridgeClient _client;
    private readonly ISessionObserver _observer;
    private readonly Outbox _outbox = new();
    private readonly object _stateGate = new();
    private readonly HashSet<string> _answering = new(StringComparer.Ordinal);

    private long _connectionGeneration;
    private long _selectionGeneration;
    private bool _loadingOlder;

    public SessionController(BridgeClient client, ISessionObserver? observer = null)
    {
        _client = client;
        _observer = observer ?? NullSessionObserver.Instance;
    }

    public ConnectionState ConnectionState { get; private set; } = ConnectionState.Disconnected;
    public string? ConnectionError { get; private set; }
    public IReadOnlyList<SessionSummary> Sessions { get; private set; } = Array.Empty<SessionSummary>();
    public string? SelectedId { get; private set; }
    public Transcript? Transcript { get; private set; }
    public BridgeSnapshot? Snapshot { get; private set; }
    public Outbox Outbox => _outbox;

    /// Pending approvals/questions of the selected session. Polling only reads them; a
    /// request is answered only by AnswerAsync, and only with the reader's own decision.
    public IReadOnlyList<BridgeInteraction> PendingInteractions =>
        Snapshot?.InteractionsOrEmpty ?? Array.Empty<BridgeInteraction>();

    /// The bridge's own next-turn queue for the selected session. Polling only reads it:
    /// a parked queue stays parked, and nothing is sent, resumed or cancelled until the
    /// reader asks through QueueActionAsync.
    public IReadOnlyList<QueuedMessage> QueuedMessages => Snapshot?.QueueOrEmpty ?? Array.Empty<QueuedMessage>();

    public bool QueuePaused => Snapshot?.QueuePaused == true;

    public bool IsOnline => ConnectionState == ConnectionState.Online;
    public SessionSummary? SelectedSession => SelectedId is { } id ? Sessions.FirstOrDefault(s => s.Id == id) : null;

    /// Marks this controller online at a fixed generation. The SSH/HTTP wiring lives in
    /// the app layer; tests and the connection coordinator call this once the tunnel is
    /// confirmed healthy, then drive PollOnceAsync().
    public void BeginOnlineSession()
    {
        Interlocked.Increment(ref _connectionGeneration);
        ConnectionState = ConnectionState.Online;
        ConnectionError = null;
        _observer.OnConnectionStateChanged();
    }

    /// One catalog + selected-snapshot refresh. Returns false when a newer generation
    /// superseded this call mid-flight, so the caller stops the loop.
    public async Task<bool> PollOnceAsync(CancellationToken cancellationToken)
    {
        long connectionToken, selectionToken;
        string? selectedId;
        lock (_stateGate)
        {
            connectionToken = _connectionGeneration;
        }

        await RefreshCatalogAsync(connectionToken, cancellationToken).ConfigureAwait(false);
        lock (_stateGate)
        {
            if (connectionToken != _connectionGeneration) return false;
            selectionToken = _selectionGeneration;
            selectedId = SelectedId;
        }

        if (selectedId is { } id)
        {
            var applied = await RefreshSelectedAsync(id, connectionToken, selectionToken, cancellationToken)
                .ConfigureAwait(false);
            if (connectionToken != _connectionGeneration) return false;
            await ReconcileOutboxAsync(cancellationToken).ConfigureAwait(false);
            if (applied) _observer.OnTranscriptChanged();
        }
        return true;
    }

    private async Task RefreshCatalogAsync(long connectionToken, CancellationToken cancellationToken)
    {
        var sessions = await _client.SessionsAsync(cancellationToken).ConfigureAwait(false);
        bool changed, selectionCleared = false;
        lock (_stateGate)
        {
            if (connectionToken != _connectionGeneration) return;
            // Newest first, matching the sidebar the macOS client shows.
            var ordered = sessions.OrderByDescending(s => s.Updated).ThenBy(s => s.Id, StringComparer.Ordinal).ToList();
            changed = !SequenceEqual(ordered, Sessions);
            Sessions = ordered;
            // A selection that vanished (deleted remotely) is cleared rather than left stale.
            if (SelectedId is { } id && ordered.All(s => s.Id != id))
            {
                SelectedId = null;
                Transcript = null;
                Snapshot = null;
                Interlocked.Increment(ref _selectionGeneration);
                selectionCleared = true;
            }
        }
        if (selectionCleared) _observer.OnSelectionChanged();
        if (changed) _observer.OnCatalogChanged();
    }

    private static bool SequenceEqual(IReadOnlyList<SessionSummary> a, IReadOnlyList<SessionSummary> b)
    {
        if (a.Count != b.Count) return false;
        for (var i = 0; i < a.Count; i++)
            if (a[i].Id != b[i].Id || a[i].Revision != b[i].Revision || a[i].Busy != b[i].Busy ||
                a[i].Pending != b[i].Pending || a[i].Updated != b[i].Updated || a[i].Error != b[i].Error)
                return false;
        return true;
    }

    private async Task<bool> RefreshSelectedAsync(string id, long connectionToken, long selectionToken,
        CancellationToken cancellationToken)
    {
        SnapshotQuery query;
        lock (_stateGate)
        {
            // A first read of a selection is paged, establishing the history window. Later
            // reads ask for changes since the revision covered by the whole window.
            query = Transcript is { Epoch: { } epoch } && Snapshot?.Id == id
                ? SnapshotQuery.Delta((int)Transcript.DeltaRevision, Transcript.Start, epoch)
                : SnapshotQuery.FirstPage();
        }

        var response = await _client.SnapshotAsync(id, query, cancellationToken).ConfigureAwait(false);
        lock (_stateGate)
        {
            if (connectionToken != _connectionGeneration || selectionToken != _selectionGeneration || id != SelectedId)
                return false;
            if (response.Unchanged) return false;

            var snapshot = response.Snapshot!;
            if (snapshot.Id != id) return false;

            if (Transcript is null || Transcript.SessionId != id)
            {
                Snapshot = snapshot;
                Transcript = Transcript.FromFull(snapshot);
                return true;
            }
            if (Transcript.TryApplyDelta(snapshot, out var needsFullRead, out var windowMoved))
            {
                Snapshot = snapshot;
                return true;
            }
            if (windowMoved)
            {
                // An older page widened the window while this delta was in flight, so the
                // delta describes the narrower window we no longer index from. Keep the
                // page and its delta base: the next read asks for the widened
                // window and reconciles everything since. Re-reading the first page here
                // would throw the older page away.
                return false;
            }
            if (!needsFullRead)
            {
                Snapshot = snapshot;
                Transcript = Transcript.FromFull(snapshot);
                return true;
            }
        }
        // The window moved or the epoch changed while the delta was in flight: re-read
        // the first page and replace, so no position is duplicated or dropped.
        return await RereadFirstPageAsync(id, connectionToken, selectionToken, cancellationToken).ConfigureAwait(false);
    }

    /// Replaces the held window with a fresh first page. Used whenever the positions this
    /// client holds can no longer be trusted (a replaced epoch, a refused older page):
    /// the transcript is replaced wholesale, never appended to. The caller publishes the
    /// change, so a poll that re-reads reports it once.
    private async Task<bool> RereadFirstPageAsync(string id, long connectionToken, long selectionToken,
        CancellationToken cancellationToken)
    {
        var full = await _client.SnapshotAsync(id, SnapshotQuery.FirstPage(), cancellationToken).ConfigureAwait(false);
        lock (_stateGate)
        {
            if (connectionToken != _connectionGeneration || selectionToken != _selectionGeneration || id != SelectedId)
                return false;
            if (full.Unchanged || full.Snapshot is null || full.Snapshot.Id != id) return false;
            Snapshot = full.Snapshot;
            Transcript = Transcript.FromFull(full.Snapshot);
            return true;
        }
    }

    /// Reads one page of older messages and prepends it to the held window.
    ///
    /// Returns true when the transcript now starts earlier. Nothing is appended blindly:
    /// the page must belong to this session, this epoch and end exactly where the held
    /// window starts, and a page that does not (or a `before` read the bridge refuses
    /// because history was replaced) ends in a clean first-page re-read. Only one page is
    /// read at a time, and a page that arrives after the selection or the connection
    /// changed is discarded.
    public async Task<bool> LoadOlderAsync(CancellationToken cancellationToken)
    {
        if (!IsOnline) throw new PerchException("尚未连接到桥接服务。");
        var id = SelectedId ?? throw new PerchException("请先选择一个会话。");

        long connectionToken, selectionToken;
        int start;
        string epoch;
        lock (_stateGate)
        {
            var transcript = Transcript;
            if (transcript is null || transcript.SessionId != id)
                throw new PerchException("请先同步会话，再读取更早的记录。");
            if (!transcript.HasOlder) return false;
            if (transcript.Epoch is null)
                throw new PerchException("当前会话没有可用的历史窗口，请同步会话后重试。");
            if (_loadingOlder) return false;
            _loadingOlder = true;
            connectionToken = _connectionGeneration;
            selectionToken = _selectionGeneration;
            start = transcript.Start;
            epoch = transcript.Epoch;
        }

        try
        {
            // A clean re-read replaces the window, so it publishes the change itself: the
            // poll loop does not run for this call.
            async Task<bool> RereadAsync()
            {
                var reread = await RereadFirstPageAsync(id, connectionToken, selectionToken, cancellationToken)
                    .ConfigureAwait(false);
                if (reread) _observer.OnTranscriptChanged();
                return reread;
            }

            SnapshotResponse response;
            try
            {
                response = await _client.SnapshotAsync(id, SnapshotQuery.OlderPage(start, epoch), cancellationToken)
                    .ConfigureAwait(false);
            }
            catch (BridgeException ex) when (ex is not UnauthorizedException && ex.StatusCode is int status &&
                                              status >= 400 && status < 500)
            {
                // The bridge refused the cursor — history was replaced under this epoch.
                // Re-read the first page instead of splicing positions that no longer
                // exist; a transport failure or a rejected token is not this case and
                // surfaces to the caller.
                return await RereadAsync().ConfigureAwait(false);
            }

            bool prepended;
            lock (_stateGate)
            {
                if (connectionToken != _connectionGeneration || selectionToken != _selectionGeneration ||
                    id != SelectedId || Transcript is null || Transcript.SessionId != id)
                    return false;
                if (response.Unchanged || response.Snapshot is null) return false;
                prepended = Transcript.TryPrependOlder(response.Snapshot);
            }

            if (prepended)
            {
                _observer.OnTranscriptChanged();
                return true;
            }
            // The page does not join the window now held (a poll replaced it, or the
            // epoch moved between the two reads): re-read cleanly rather than append.
            return await RereadAsync().ConfigureAwait(false);
        }
        finally
        {
            lock (_stateGate) _loadingOlder = false;
        }
    }

    /// Selects a session. Clears the previous transcript and bumps the selection
    /// generation so an in-flight poll for the old session is discarded.
    public void Select(string? id)
    {
        lock (_stateGate)
        {
            if (SelectedId == id) return;
            Interlocked.Increment(ref _selectionGeneration);
            SelectedId = id;
            Transcript = null;
            Snapshot = null;
        }
        _observer.OnSelectionChanged();
    }

    /// Sends a message to the selected session: a prompt when idle, a steer when a turn
    /// is running (Codex supports running guidance). Returns the request id.
    ///
    /// `queue` is the reader's own choice to wait instead of steering: the bridge then
    /// persists the message in this session's next-turn queue and sends it in order when
    /// the turn settles — even if this client has exited by then. The receipt says so
    /// (`status: queued` / `parked`), and the outbox entry stays until the message lands
    /// in the transcript.
    public async Task<string> SendAsync(string text, CancellationToken cancellationToken, bool queue = false)
    {
        if (!IsOnline) throw new PerchException("尚未连接到桥接服务。");
        var id = SelectedId ?? throw new PerchException("请先选择一个会话。");
        if (string.IsNullOrWhiteSpace(text)) throw new PerchException("消息不能为空。");

        var session = SelectedSession;
        // Steer only when a turn is live AND the session declares running guidance
        // (summary().steer — true for codex/omp). Otherwise send as a prompt; the bridge
        // refuses a prompt into a busy turn, and that refusal surfaces to the user.
        // Queueing replaces both: the reader asked for the message to wait.
        var busy = session?.Busy == true || Snapshot?.Busy == true;
        var useSteer = !queue && busy && session?.Steer == true;
        var requestId = NewRequestId();
        var entry = _outbox.Enqueue(requestId, id, text, useSteer);
        entry.State = OutboxState.Sending;
        _observer.OnOutboxChanged();

        var connectionToken = _connectionGeneration;
        var selectionToken = _selectionGeneration;
        RequestReceipt receipt;
        try
        {
            receipt = useSteer
                ? await _client.SteerAsync(id, requestId, text, cancellationToken).ConfigureAwait(false)
                : await _client.PromptAsync(id, requestId, text, queue, cancellationToken).ConfigureAwait(false);
        }
        catch (BridgeException ex)
        {
            if (connectionToken == _connectionGeneration && selectionToken == _selectionGeneration)
            {
                _outbox.SetState(requestId, OutboxState.Failed, ex.Message);
                _observer.OnOutboxChanged();
            }
            throw;
        }

        if (connectionToken != _connectionGeneration || selectionToken != _selectionGeneration)
            return requestId; // superseded; the outbox entry stays and settles on reconnect

        ApplyReceipt(entry, receipt);
        _observer.OnOutboxChanged();
        if (entry.State is OutboxState.Failed or OutboxState.Unknown)
            throw new PerchException(entry.Error!);
        return requestId;
    }

    /// Asks the bridge to resume, pause or cancel one entry of this session's next-turn
    /// queue. The queue belongs to the bridge, not to this client, so nothing here is
    /// implicit: an offline client refuses instead of holding a decision for later, a
    /// cancel may only name an entry this client currently reads (another client may
    /// have dropped or drained it since), and a refusal from the bridge is surfaced
    /// rather than retried. Nothing is sent by `Resume` itself — the bridge drains in
    /// order, and only when no turn is running.
    public async Task QueueActionAsync(QueueAction action, string? requestId = null,
        CancellationToken cancellationToken = default, BridgeSnapshot? reviewed = null)
    {
        if (!IsOnline) throw new PerchException("尚未连接到桥接服务；队列未改动，请连接后重试。");
        var id = SelectedId ?? throw new PerchException("请先选择一个会话。");
        var snapshot = Snapshot;
        var head = snapshot?.QueueOrEmpty.FirstOrDefault();
        long? revision = null;
        var wire = action switch
        {
            QueueAction.Resume => "resume",
            QueueAction.Pause => "pause",
            QueueAction.Cancel => "cancel",
            QueueAction.DismissUncertain => "dismissUncertain",
            _ => throw new PerchException("未知的队列操作。"),
        };
        if (action == QueueAction.DismissUncertain)
        {
            // Polling can replace the selection or snapshot while the dialog is open.
            if (reviewed?.Id != id || snapshot?.Id != id || snapshot.Revision != reviewed.Revision ||
                snapshot.QueuePaused != true || head?.DeliveryUncertain != true ||
                string.IsNullOrEmpty(requestId) || head.Id != requestId ||
                reviewed.QueueOrEmpty.FirstOrDefault()?.Id != requestId)
                throw new PerchException("队首或会话已变化，请刷新后重新核对。");
            revision = reviewed.Revision;
        }
        else if (action is QueueAction.Cancel or QueueAction.Resume)
        {
            var entry = action == QueueAction.Resume ? head :
                snapshot?.QueueOrEmpty.FirstOrDefault(q => q.Id == requestId);
            if (snapshot?.Id != id || entry is null || string.IsNullOrEmpty(entry.Id))
                throw new PerchException("该消息已不在排队中，请同步会话后重试。");
            if (!entry.IsKnownUnsent(snapshot.Provider))
                throw new PerchException(entry.DeliveryUncertain == true
                    ? "消息可能已送达，请核对原会话后单独移除排队记录。"
                    : "旧版桥接服务无法确认消息是否送达，请先升级桥接服务。");
        }
        try
        {
            await _client.QueueActionAsync(id, wire, requestId, cancellationToken: cancellationToken, revision: revision)
                .ConfigureAwait(false);
        }
        catch (BridgeException ex)
        {
            // "该消息不在排队中" means another client or the drain already moved it;
            // surface it, do not retry, and let the next poll show the real queue.
            _observer.OnError(ex.Message);
            throw;
        }
        // The queue lives on the bridge; the next poll shows what actually changed.
        _observer.OnTranscriptChanged();
    }

    private void ApplyReceipt(OutboxEntry entry, RequestReceipt receipt)
    {
        entry.TurnId = receipt.ActiveTurnId;
        entry.State = receipt.Status switch
        {
            "submitting" or "submitted" => OutboxState.Submitting,
            "accepted" => OutboxState.Accepted,
            "running" => OutboxState.Running,
            // Waiting in the bridge's next-turn queue, or parked there: delivered is not
            // claimed, and the entry leaves the outbox only when the message lands.
            "queued" or "parked" => OutboxState.Queued,
            "cancelled" => OutboxState.Cancelled,
            "consumed" => OutboxState.Delivered,
            "completed" or "stopped" => OutboxState.Delivered,
            "failed" => OutboxState.Failed,
            "notFound" => OutboxState.Failed,
            _ => OutboxState.Unknown,
        };
        if (entry.State == OutboxState.Queued)
            // A parked entry carries why the queue stopped; a waiting one clears it.
            entry.Error = receipt.Error;
        else if (entry.State is OutboxState.Failed or OutboxState.Unknown)
            entry.Error = receipt.Error ?? (entry.State == OutboxState.Failed ? "运行时拒绝消息" : "结果未知，请同步后核对，勿重复提交");
    }

    private async Task ReconcileOutboxAsync(CancellationToken cancellationToken)
    {
        var transcript = Transcript;
        if (transcript is not null)
            _outbox.ReconcileWithTranscript(transcript.Messages.Select(m => m.Id));
        foreach (var entry in _outbox.Entries)
        {
            if (entry.SessionId != SelectedId) continue;
            if (entry.State is not (OutboxState.Submitting or OutboxState.Accepted or OutboxState.Running
                or OutboxState.Queued or OutboxState.Unknown)) continue;
            var previousState = entry.State;
            var previousError = entry.Error;
            var receipt = await _client.ReceiptAsync(entry.SessionId, entry.RequestId, cancellationToken).ConfigureAwait(false);
            ApplyReceipt(entry, receipt);
            if (entry.State == OutboxState.Cancelled)
            {
                // The reader dropped it from the queue; nothing will ever deliver it.
                _outbox.Remove(entry.RequestId);
                continue;
            }
            if (entry.State is OutboxState.Failed or OutboxState.Unknown &&
                (entry.State != previousState || entry.Error != previousError))
                _observer.OnError(entry.Error!);
        }
        _observer.OnOutboxChanged();
    }

    /// Answers one pending request of the selected session with the reader's own
    /// decision. Nothing here answers on its own: an offline client refuses instead of
    /// queueing, one request cannot be answered twice at once, a decision that does not
    /// belong to the request's shape never reaches the wire, and a refusal from the
    /// bridge is surfaced rather than retried.
    public async Task AnswerAsync(InteractionReply reply, CancellationToken cancellationToken)
    {
        if (!IsOnline) throw new PerchException("尚未连接到桥接服务；未自动应答，请连接后手动处理。");
        var id = SelectedId ?? throw new PerchException("请先选择一个会话。");
        BridgeInteraction interaction;
        lock (_stateGate)
        {
            interaction = PendingInteractions.FirstOrDefault(
                               x => string.Equals(x.Id, reply.InteractionId, StringComparison.Ordinal))
                           ?? throw new PerchException("该请求已不在会话中，请同步会话后重试。");
            if (!_answering.Add(reply.InteractionId))
                throw new PerchException("正在提交该答复，请稍候。");
        }

        try
        {
            // Built here, from the interaction this client holds: the transport only ever
            // carries a body derived from the request the reader is looking at.
            await _client.AnswerAsync(id, InteractionAnswer.Body(interaction, reply), cancellationToken)
                .ConfigureAwait(false);
        }
        catch (BridgeException ex)
        {
            // A request the bridge no longer holds (already answered, expired or
            // replaced) comes back without a message of its own, so that case is named
            // here instead of showing a bare status code.
            var message = ex.Message.StartsWith("HTTP ", StringComparison.Ordinal)
                ? "桥接拒绝了该答复：它可能已被应答或已失效，请同步会话后重试。"
                : ex.Message;
            _observer.OnError(message);
            throw new BridgeException(message, ex) { StatusCode = ex.StatusCode };
        }
        finally
        {
            lock (_stateGate) _answering.Remove(reply.InteractionId);
        }
    }

    /// Cancels the current turn only. Distinct from disconnect: the bridge and the
    /// remote agent keep running; this asks the runtime to interrupt the live turn.
    public async Task CancelTurnAsync(CancellationToken cancellationToken)
    {
        if (!IsOnline) throw new PerchException("尚未连接到桥接服务。");
        var id = SelectedId ?? throw new PerchException("请先选择一个会话。");
        var turnId = Snapshot?.TurnId ?? SelectedSession?.TurnId;
        if (string.IsNullOrEmpty(turnId))
            throw new PerchException("当前没有进行中的回合可取消。");
        try
        {
            await _client.AbortAsync(id, turnId, cancellationToken).ConfigureAwait(false);
        }
        catch (BridgeException ex)
        {
            // "轮次已变化" means the turn already moved on; surface it, do not retry.
            _observer.OnError(ex.Message);
            throw;
        }
    }

    /// Releases only this client: stops the poll loop and clears local state. It does
    /// NOT touch the remote bridge, the SSH tunnel process, or any running agent turn —
    /// those are handled by the connection coordinator that owns the tunnel.
    public void MarkOffline(string? error = null)
    {
        Interlocked.Increment(ref _connectionGeneration);
        ConnectionState = error is null ? ConnectionState.Disconnected : ConnectionState.Faulted;
        ConnectionError = error;
        _observer.OnConnectionStateChanged();
    }

    /// Drives PollOnceAsync on a timer until cancelled or the connection generation
    /// changes. A transient error reports and backs off; it does not tear down state.
    public async Task RunPollLoopAsync(CancellationToken cancellationToken)
    {
        var connectionToken = _connectionGeneration;
        while (!cancellationToken.IsCancellationRequested && connectionToken == _connectionGeneration)
        {
            // True unless a poll reports this generation was superseded, which stops
            // the loop. A transient error leaves it true so we back off and retry.
            var shouldContinue = true;
            try
            {
                shouldContinue = await PollOnceAsync(cancellationToken).ConfigureAwait(false);
                if (ConnectionState == ConnectionState.Faulted && ConnectionError is not null)
                {
                    ConnectionState = ConnectionState.Online;
                    ConnectionError = null;
                    _observer.OnConnectionStateChanged();
                }
            }
            catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
            {
                return;
            }
            catch (UnauthorizedException ex)
            {
                // The token was rejected; retrying cannot help. Stop and report.
                if (connectionToken != _connectionGeneration) return;
                MarkOffline(ex.Message);
                return;
            }
            catch (Exception ex) when (ex is BridgeException or PerchException)
            {
                if (connectionToken != _connectionGeneration) return;
                ConnectionState = ConnectionState.Faulted;
                ConnectionError = ex.Message;
                _observer.OnConnectionStateChanged();
                _observer.OnError(ex.Message);
            }

            if (!shouldContinue || connectionToken != _connectionGeneration) return;

            var interval = NeedsFastTick() ? PollIntervalMs : IdlePollIntervalMs;
            try
            {
                await Task.Delay(interval, cancellationToken).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                return;
            }
        }
    }

    /// The poll cadence knobs, set by the coordinator from the connection config.
    public int PollIntervalMs { get; set; } = 1500;
    public int IdlePollIntervalMs { get; set; } = 4000;

    private bool NeedsFastTick()
    {
        if (Sessions.Any(s => s.Busy)) return true;
        if (Snapshot?.Busy == true) return true;
        if (PendingInteractions.Count > 0) return true;
        return _outbox.Entries.Any(e => e.State is OutboxState.Sending or OutboxState.Submitting or OutboxState.Accepted or OutboxState.Running or OutboxState.Unknown);
    }

    private static string NewRequestId() => "req-" + Guid.NewGuid().ToString("N");
}
