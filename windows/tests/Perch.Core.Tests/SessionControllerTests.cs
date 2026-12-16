using System.Text.Json;
using Perch.Core.Bridge;
using Perch.Core.Protocol;
using Perch.Core.State;
using Perch.Core.Transport;

namespace Perch.Core.Tests;

/// A fixture-backed bridge: serves the real JSON by route and records what was asked.
/// Lets the state machine be driven deterministically without a model, Windows or
/// private credentials.
public sealed class FixtureBridge : IBridgeTransport
{
    private readonly Dictionary<string, string> _routes;
    public List<BridgeRequest> Requests { get; } = new();

    /// Canned replies for prompt/steer/abort, keyed by action; set by tests.
    public RequestReceipt? NextReceipt { get; set; }
    public string? NextError { get; set; }
    public Task? PostGate { get; set; }
    public int AbortCalls { get; private set; }
    public string? LastAbortTurnId { get; private set; }

    /// Every `/answer` the client sent, with the body it carried. `AnswerError` makes the
    /// route refuse the way the bridge refuses a request it no longer holds.
    public int AnswerCalls { get; private set; }
    public object? LastAnswerBody { get; private set; }
    public string? AnswerError { get; set; }
    public int AnswerStatus { get; set; } = 400;

    /// Every `/queue` action the client sent, with the body it carried. `QueueError` makes
    /// the route refuse the way the bridge refuses an entry it no longer holds.
    public int QueueCalls { get; private set; }
    public object? LastQueueBody { get; private set; }
    public string? QueueError { get; set; }

    /// Holds every older-page read (`before=`) until the gate opens, so a test can change
    /// the selection while one is genuinely in flight.
    public Task? OlderGate { get; set; }

    /// Makes an older-page read fail the way the bridge refuses a cursor whose epoch has
    /// been replaced.
    public string? OlderError { get; set; }
    public int OlderErrorStatus { get; set; } = 400;

    public FixtureBridge()
    {
        _routes = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["/health"] = Fixtures.Raw("health.json"),
            ["/sessions"] = Fixtures.Raw("sessions.json"),
        };
    }

    public FixtureBridge WithSnapshot(string sessionPath, string fixture)
    {
        _routes[sessionPath] = Fixtures.Raw(fixture);
        return this;
    }

    /// Serves another catalog fixture, for sessions the default catalog does not list.
    public FixtureBridge WithCatalog(string fixture)
    {
        _routes["/sessions"] = Fixtures.Raw(fixture);
        return this;
    }

    public FixtureBridge WithJson(string sessionPath, string body)
    {
        _routes[sessionPath] = body;
        return this;
    }

    public async Task<string> SendAsync(BridgeRequest request, CancellationToken cancellationToken)
    {
        Requests.Add(request);
        if (request.Method == "POST")
        {
            if (PostGate is not null) await PostGate;
            if (request.PathAndQuery.EndsWith("/answer"))
            {
                AnswerCalls++;
                LastAnswerBody = request.Body;
                if (AnswerError is not null) throw new BridgeException(AnswerError) { StatusCode = AnswerStatus };
                return "{\"ok\":true}";
            }
            if (request.PathAndQuery.EndsWith("/abort"))
            {
                AbortCalls++;
                LastAbortTurnId = ExtractTurnId(request.Body);
                if (NextError is not null) throw new BridgeException(NextError) { StatusCode = 400 };
                return "{\"ok\":true}";
            }
            if (request.PathAndQuery.EndsWith("/queue"))
            {
                QueueCalls++;
                LastQueueBody = request.Body;
                if (QueueError is not null) throw new BridgeException(QueueError) { StatusCode = 400 };
                return "{\"ok\":true}";
            }
            if (NextError is not null) throw new BridgeException(NextError) { StatusCode = 400 };
            var receipt = NextReceipt ?? Fixtures.Read<RequestReceipt>("prompt-receipt.json");
            return BridgeJson.Write(receipt);
        }
        if (request.PathAndQuery.Contains("before=", StringComparison.Ordinal))
        {
            if (OlderGate is not null) await OlderGate;
            if (OlderError is not null) throw new BridgeException(OlderError) { StatusCode = OlderErrorStatus };
        }
        if (_routes.TryGetValue(request.PathAndQuery, out var body))
            return body;
        throw new BridgeException("未知路径：" + request.PathAndQuery) { StatusCode = 400 };
    }

    private static string? ExtractTurnId(object? body)
    {
        if (body is null) return null;
        var json = JsonSerializer.Serialize(body);
        using var document = JsonDocument.Parse(json);
        return document.RootElement.TryGetProperty("turnId", out var value) ? value.GetString() : null;
    }
}

/// Records observer callbacks so tests can assert what the UI would have been told.
public sealed class RecordingObserver : ISessionObserver
{
    public int ConnectionChanges;
    public int CatalogChanges;
    public int SelectionChanges;
    public int TranscriptChanges;
    public List<string> Errors { get; } = new();
    public void OnConnectionStateChanged() => ConnectionChanges++;
    public void OnCatalogChanged() => CatalogChanges++;
    public void OnSelectionChanged() => SelectionChanges++;
    public void OnTranscriptChanged() => TranscriptChanges++;
    public void OnOutboxChanged() { }
    public void OnError(string message) => Errors.Add(message);
}

public class SessionControllerTests
{
    private static SessionController MakeController(IBridgeTransport bridge, RecordingObserver? observer = null)
        => new(new BridgeClient(bridge), observer ?? new RecordingObserver());

    [Fact]
    public async Task FirstPollLoadsCatalogNewestFirst()
    {
        var bridge = new FixtureBridge();
        var observer = new RecordingObserver();
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();

        await controller.PollOnceAsync(default);

        Assert.Equal(3, controller.Sessions.Count);
        // ses-busy has the newest `updated` in the fixtures.
        Assert.Equal("ses-busy", controller.Sessions[0].Id);
        Assert.True(observer.CatalogChanges >= 1);
    }

    [Fact]
    public async Task SelectThenPollLoadsTheTranscript()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        await controller.PollOnceAsync(default);

        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);

        Assert.NotNull(controller.Transcript);
        Assert.Equal("ses-busy", controller.Transcript!.SessionId);
        Assert.Equal(2, controller.Transcript.Messages.Count);
        // The first read of a selection is paged, establishing the window.
        Assert.Contains(bridge.Requests, r => r.PathAndQuery == "/sessions/ses-busy?turns=25");
    }

    [Fact]
    public async Task SecondPollUsesADeltaPinnedToRevisionAndEpoch()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json")
            .WithSnapshot("/sessions/ses-busy?revision=3&start=0&epoch=" + Epoch(), "session-snapshot-delta.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");
        await controller.PollOnceAsync(default); // paged read, revision 3
        await controller.PollOnceAsync(default); // delta read

        Assert.Equal(2, controller.Transcript!.Messages.Count);
        Assert.Equal("正在处理 中文 🚀 完成 ✅", controller.Transcript.Messages[1].Content.Single().Text);
        Assert.Contains(bridge.Requests, r => r.PathAndQuery.StartsWith("/sessions/ses-busy?revision=3&start=0&epoch="));
    }

    [Fact]
    public async Task SwitchingSessionDiscardsTheOldTranscriptAndSelectionGeneration()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json")
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();

        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);
        Assert.Equal("ses-busy", controller.Transcript!.SessionId);

        controller.Select("ses-idle");
        // Immediately after switching, the old transcript is cleared so nothing from
        // ses-busy can be shown for ses-idle.
        Assert.Null(controller.Transcript);
        await controller.PollOnceAsync(default);
        Assert.Equal("ses-idle", controller.Transcript!.SessionId);
        Assert.DoesNotContain(controller.Transcript.Messages, m => m.Id == "codex:item-1");
    }

    [Fact]
    public async Task StaleResponseForOldSelectionDoesNotOverwriteNewSelection()
    {
        // A snapshot read for ses-busy is in flight when the user switches to ses-idle.
        // The generation guard must drop the late ses-busy response so it cannot land
        // on top of the newly selected session's transcript.
        var releaseBusy = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new BlockingBridge(releaseBusy.Task)
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json")
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();

        controller.Select("ses-busy");
        var inFlight = controller.PollOnceAsync(default); // blocks on the ses-busy read

        controller.Select("ses-idle");        // user switches while the read is in flight
        Assert.Null(controller.Transcript);   // old transcript cleared immediately

        releaseBusy.SetResult();              // now let the stale ses-busy response land
        await inFlight;

        // The stale response was dropped: nothing from ses-busy is shown.
        Assert.True(controller.Transcript is null || controller.Transcript.SessionId != "ses-busy");

        await controller.PollOnceAsync(default); // read the newly selected session
        Assert.Equal("ses-idle", controller.Transcript!.SessionId);
        Assert.DoesNotContain(controller.Transcript.Messages, m => m.Id == "codex:item-1");
    }

    [Fact]
    public async Task SelectionAndSnapshotPublicationAreSerialized()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json")
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        for (var iteration = 0; iteration < 50; iteration++)
        {
            var controller = MakeController(bridge);
            controller.BeginOnlineSession();
            controller.Select("ses-busy");

            var polling = controller.PollOnceAsync(default);
            var selecting = Task.Run(() => controller.Select("ses-idle"));
            await Task.WhenAll(polling, selecting);

            Assert.Equal("ses-idle", controller.SelectedId);
            Assert.True(controller.Transcript is null || controller.Transcript.SessionId == "ses-idle");
        }
    }

    [Fact]
    public async Task LateResponseAfterDisconnectIsIgnored()
    {
        var release = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new BlockingBridge(release.Task)
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");

        var inFlight = controller.PollOnceAsync(default);
        controller.MarkOffline();   // disconnect while the read is in flight
        release.SetResult();
        var applied = await inFlight;

        Assert.False(applied);      // superseded generation: the poll reports "not applied"
        Assert.Null(controller.Transcript);
    }

    [Fact]
    public async Task SendWhenIdlePostsPromptWithRequestIdAndText()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);

        var text = "shell 元字符 $VAR `whoami` && rm -rf / \"引号\" 'single' 中文 🚀 C:\\路径 空格";
        var requestId = await controller.SendAsync(text, default);

        var prompt = bridge.Requests.Single(r => r.Method == "POST" && r.PathAndQuery.EndsWith("/prompt"));
        Assert.Equal("/sessions/ses-idle/prompt", prompt.PathAndQuery);
        // The text rides as a JSON body, never interpolated into any shell. Assert the
        // exact round trip: Chinese, emoji (encoded as a valid JSON surrogate escape),
        // quotes, backslashes and shell metacharacters all survive to the wire and back.
        var serialized = BridgeJson.Write(prompt.Body!);
        using var document = JsonDocument.Parse(serialized);
        var sentText = document.RootElement.GetProperty("text").GetString();
        Assert.Equal(text, sentText);
        Assert.Equal(requestId, document.RootElement.GetProperty("requestId").GetString());
        Assert.Equal(OutboxState.Accepted, controller.Outbox.Find(requestId)!.State);
    }

    [Fact]
    public async Task UnknownReceiptIsSurfacedAsARecoverableSendFailure()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        bridge.NextReceipt = Fixtures.Read<RequestReceipt>("prompt-receipt.json") with
        {
            Status = "unknown", Error = "runtime unavailable",
        };
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);

        var ex = await Assert.ThrowsAsync<PerchException>(() => controller.SendAsync("keep draft", default));

        Assert.Equal("runtime unavailable", ex.Message);
        var entry = Assert.Single(controller.Outbox.Entries);
        Assert.Equal(OutboxState.Unknown, entry.State);
        Assert.Equal("runtime unavailable", entry.Error);
    }

    [Fact]
    public async Task InitialPostDoesNotPollReceiptBeforeItSettles()
    {
        var postGate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        bridge.PostGate = postGate.Task;
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);

        var sending = controller.SendAsync("initial post", default);
        await controller.PollOnceAsync(default);

        var entry = Assert.Single(controller.Outbox.Entries);
        Assert.Equal(OutboxState.Sending, entry.State);
        Assert.DoesNotContain(bridge.Requests, request => request.PathAndQuery.Contains("/requests/"));
        Assert.False(sending.IsCompleted);
        postGate.SetResult();
        var requestId = await sending;
        Assert.Equal(OutboxState.Accepted, controller.Outbox.Find(requestId)!.State);
    }

    [Theory]
    [InlineData("failed")]
    [InlineData("unknown")]
    public async Task PollRefreshesPendingReceiptAndSurfacesTerminalOutcome(string status)
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        bridge.NextReceipt = Fixtures.Read<RequestReceipt>("prompt-receipt.json") with { Status = "submitted" };
        var observer = new RecordingObserver();
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);
        var requestId = await controller.SendAsync("pending steer", default);
        var terminal = Fixtures.Read<RequestReceipt>("prompt-receipt.json") with
        {
            Id = requestId, Status = status, Error = "steer rejected",
        };
        bridge.WithJson($"/sessions/ses-idle/requests/{requestId}", BridgeJson.Write(terminal));

        await controller.PollOnceAsync(default);
        await controller.PollOnceAsync(default);

        var entry = controller.Outbox.Find(requestId)!;
        Assert.Equal(status == "failed" ? OutboxState.Failed : OutboxState.Unknown, entry.State);
        Assert.Equal("steer rejected", entry.Error);
        Assert.Equal("steer rejected", observer.Errors.Single());
        Assert.Contains(bridge.Requests, request =>
            request.Method == "GET" && request.PathAndQuery == $"/sessions/ses-idle/requests/{requestId}");
    }

    [Fact]
    public async Task SendWhenBusyPostsSteerNotPrompt()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);
        Assert.True(controller.Snapshot!.Busy);

        await controller.SendAsync("加一句中文 🚀", default);

        Assert.Contains(bridge.Requests, r => r.Method == "POST" && r.PathAndQuery.EndsWith("/steer"));
        Assert.DoesNotContain(bridge.Requests, r => r.Method == "POST" && r.PathAndQuery.EndsWith("/prompt"));
    }

    [Fact]
    public async Task BusySessionWithoutSteerCapabilityFallsBackToPrompt()
    {
        // The bridge only accepts steer for providers that declare it (summary().steer).
        // A busy session that does not must be sent a prompt, not a steer the bridge
        // would reject.
        var bridge = new StubSteerBridge(steer: false);
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-x");
        await controller.PollOnceAsync(default);

        await controller.SendAsync("你好", default);

        Assert.Contains(bridge.Requests, r => r.Method == "POST" && r.PathAndQuery.EndsWith("/prompt"));
        Assert.DoesNotContain(bridge.Requests, r => r.Method == "POST" && r.PathAndQuery.EndsWith("/steer"));
    }

    [Fact]
    public async Task CancelPostsAbortWithTheLiveTurnId()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);

        await controller.CancelTurnAsync(default);

        Assert.Equal(1, bridge.AbortCalls);
        Assert.Equal("turn-1", bridge.LastAbortTurnId);
        Assert.Contains(bridge.Requests, r => r.Method == "POST" && r.PathAndQuery == "/sessions/ses-busy/abort");
    }

    [Fact]
    public async Task CancelWithNoLiveTurnIsRefused()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);

        await Assert.ThrowsAsync<PerchException>(() => controller.CancelTurnAsync(default));
        Assert.Equal(0, bridge.AbortCalls);
    }

    [Fact]
    public async Task CancelSurfacesBridgeRejectionWithoutRetrying()
    {
        var bridge = new FixtureBridge { NextError = "轮次已变化，请重新同步" }
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var observer = new RecordingObserver();
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);

        await Assert.ThrowsAsync<BridgeException>(() => controller.CancelTurnAsync(default));
        Assert.Equal(1, bridge.AbortCalls); // one attempt, no retry
        Assert.Contains("轮次已变化", observer.Errors.Single());
    }

    [Fact]
    public async Task PollingSurfacesAPendingApprovalAndNeverAnswersIt()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);

        var pending = Assert.Single(controller.PendingInteractions);
        Assert.Equal("codex-request-7", pending.Id);
        // Reading a pending request never answers it: no decision leaves this client
        // until the reader makes one.
        Assert.Equal(0, bridge.AnswerCalls);
        Assert.DoesNotContain(bridge.Requests, r => r.PathAndQuery.EndsWith("/answer"));
    }

    [Fact]
    public async Task AnExplicitAnswerPostsThatRequestsOwnDecision()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);

        await controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Approve), default);

        var request = bridge.Requests.Single(r => r.PathAndQuery.EndsWith("/answer"));
        Assert.Equal("POST", request.Method);
        Assert.Equal("/sessions/ses-approval/answer", request.PathAndQuery);
        using var document = JsonDocument.Parse(BridgeJson.Write(request.Body!));
        Assert.Equal("codex-request-7", document.RootElement.GetProperty("id").GetString());
        Assert.True(document.RootElement.GetProperty("allow").GetBoolean());
        Assert.False(document.RootElement.TryGetProperty("cancelled", out _));
        Assert.False(document.RootElement.TryGetProperty("value", out _));
    }

    [Fact]
    public async Task AnsweringWhileOfflineIsRefusedAndNothingIsSent()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);

        controller.MarkOffline();

        await Assert.ThrowsAsync<PerchException>(() =>
            controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Approve), default));
        // Neither approved nor denied while the client is offline.
        Assert.Equal(0, bridge.AnswerCalls);
    }

    [Fact]
    public async Task ARepeatedAnswerIsRefusedByTheBridgeAndSurfaced()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var observer = new RecordingObserver();
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);
        await controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Approve), default);

        // The bridge no longer holds the request, and answers that case without a message
        // of its own; the client must still say what happened instead of showing a status.
        bridge.AnswerError = "HTTP 400";
        var refused = await Assert.ThrowsAsync<BridgeException>(() =>
            controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Approve), default));

        Assert.Equal(400, refused.StatusCode);
        Assert.Contains("已被应答", refused.Message);
        Assert.Contains(observer.Errors, message => message.Contains("已被应答"));
        Assert.Equal(2, bridge.AnswerCalls);
    }

    [Fact]
    public async Task ASecondAnswerWhileOneIsInFlightIsRefused()
    {
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);
        bridge.PostGate = gate.Task;

        var first = controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Approve), default);
        await WaitUntil(() => bridge.Requests.Any(r => r.PathAndQuery.EndsWith("/answer")));

        await Assert.ThrowsAsync<PerchException>(() =>
            controller.AnswerAsync(new InteractionReply("codex-request-7", InteractionDecision.Reject), default));

        gate.SetResult();
        await first;
        Assert.Equal(1, bridge.Requests.Count(r => r.PathAndQuery.EndsWith("/answer")));
    }

    [Fact]
    public async Task ADecisionTheRequestDoesNotAcceptSendsNothing()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);

        // A tool approval takes allow/deny only: cancelling it, or answering it as if it
        // were a question or a plan, is refused before anything reaches the bridge.
        foreach (var decision in new[]
                 {
                     InteractionDecision.Cancel, InteractionDecision.Choose, InteractionDecision.Answer,
                     InteractionDecision.ApprovePlan, InteractionDecision.DeferPlan,
                 })
        {
            await Assert.ThrowsAsync<PerchException>(() =>
                controller.AnswerAsync(new InteractionReply("codex-request-7", decision), default));
        }
        Assert.Equal(0, bridge.AnswerCalls);
    }

    [Fact]
    public async Task AnsweringARequestThatIsNotPendingIsRefused()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-approval?turns=25", "session-snapshot-approval.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-approval");
        await controller.PollOnceAsync(default);

        await Assert.ThrowsAsync<PerchException>(() =>
            controller.AnswerAsync(new InteractionReply("codex-request-8", InteractionDecision.Approve), default));
        Assert.Equal(0, bridge.AnswerCalls);
    }

    [Fact]
    public async Task LoadingAnOlderPagePrependsItAndKeepsTheWindow()
    {
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);
        Assert.Equal(110, controller.Transcript!.Start);

        Assert.True(await controller.LoadOlderAsync(default));

        Assert.Equal(10, controller.Transcript.Start);
        Assert.Equal(150, controller.Transcript.Messages.Count);
        Assert.Equal("req-long-5", controller.Transcript.Messages[0].Id);
        Assert.Equal("codex:long-79", controller.Transcript.Messages[^1].Id);
        Assert.True(controller.Transcript.HasOlder);
        // Nothing was appended twice.
        Assert.Equal(150, controller.Transcript.Messages.Select(m => m.Id).Distinct().Count());
        Assert.Contains(bridge.Requests, r => r.PathAndQuery == OlderPath(110));
    }

    [Fact]
    public async Task APageBehindTheLatestDeltaCatchesUpWithoutRewindingTheTail()
    {
        var first = Fixtures.Read<BridgeSnapshot>("session-snapshot-long-paged.json");
        var older = Fixtures.Read<BridgeSnapshot>("session-snapshot-long-older.json");
        var tool = Fixtures.Read<BridgeSnapshot>("session-snapshot-delta-append.json").MessagesOrEmpty[^1];
        BridgeMessage Result(string text, bool failed)
        {
            var part = tool.Content.Single() with
            {
                Output = JsonSerializer.SerializeToNode(new[] { new { type = "text", text } }),
                IsError = failed
            };
            return tool with { Content = new[] { part } };
        }
        var page = older with { Messages = older.MessagesOrEmpty.SkipLast(1).Append(Result("running", false)).ToArray() };
        var last = first.MessagesOrEmpty[^1];
        var tail = last with { Content = new[] { last.Content.Single() with { Text = "new tail" } } };
        var narrow = first with
        {
            Revision = 3, History = first.History! with { BaseRevision = 1, Indices = new[] { 159 } },
            Messages = new[] { tail }
        };
        var wide = narrow with
        {
            History = narrow.History! with { Start = 10, Indices = new[] { 109, 159 } },
            Messages = new[] { Result("failed", true), tail }
        };
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        string Delta(int revision, int start) => BridgeRoutes.SessionSnapshot(first.Id, revision, start, first.History!.Epoch);
        var bridge = new FixtureBridge { OlderGate = gate.Task }
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithJson(OlderPath(110), BridgeJson.Write(page))
            .WithJson(Delta(1, 110), BridgeJson.Write(narrow))
            .WithJson(Delta(1, 10), BridgeJson.Write(wide))
            .WithJson(Delta(3, 10), "{\"unchanged\":true}");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select(first.Id);
        await controller.PollOnceAsync(default);
        var loading = controller.LoadOlderAsync(default);
        Assert.False(loading.IsCompleted);
        await controller.PollOnceAsync(default);
        Assert.Equal(3, controller.Transcript!.Revision);
        gate.SetResult();
        Assert.True(await loading);
        Assert.Equal(10, controller.Transcript.Start);
        Assert.Equal(3, controller.Transcript.Revision);
        Assert.Equal("new tail", controller.Transcript.Messages[^1].Content.Single().Text);

        await controller.PollOnceAsync(default);
        Assert.Equal(Delta(1, 10), bridge.Requests[^1].PathAndQuery);
        await controller.PollOnceAsync(default);
        Assert.Equal(Delta(3, 10), bridge.Requests[^1].PathAndQuery);
        var blocks = MessageProjection.Project(controller.Transcript.Messages);
        Assert.Equal(150, blocks.Count);
        var result = blocks[109 - controller.Transcript.Start];
        Assert.Equal(tool.Id, result.MessageId);
        Assert.Equal("failed", result.Text);
        Assert.True(result.IsError);
        Assert.Equal("new tail", blocks[^1].Text);
    }

    [Fact]
    public async Task LoadingOlderTwiceReachesTheStartOfHistory()
    {
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json")
            .WithSnapshot(OlderPath(10), "session-snapshot-long-oldest.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);

        Assert.True(await controller.LoadOlderAsync(default));
        Assert.True(await controller.LoadOlderAsync(default));

        Assert.Equal(0, controller.Transcript!.Start);
        Assert.False(controller.Transcript.HasOlder);
        Assert.Equal(160, controller.Transcript.Messages.Count);
        Assert.Equal("req-long-0", controller.Transcript.Messages[0].Id);
    }

    [Fact]
    public async Task ARefusedOlderReadEndsInACleanFirstPageReread()
    {
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);
        // History was replaced under this epoch: the bridge refuses the cursor, exactly as
        // the error fixture shows.
        bridge.OlderError = "History changed; reopen the conversation";

        Assert.True(await controller.LoadOlderAsync(default));

        // The window was replaced, not extended: nothing of the refused page leaked in,
        // and the messages held are not duplicated.
        Assert.Equal(110, controller.Transcript!.Start);
        Assert.Equal(50, controller.Transcript.Messages.Count);
        Assert.DoesNotContain(controller.Transcript.Messages, m => m.Id == "req-long-5");
        Assert.Equal(1, bridge.Requests.Count(r => r.PathAndQuery.Contains("before=")));
        Assert.Equal(2, bridge.Requests.Count(r => r.PathAndQuery == "/sessions/ses-long?turns=25"));
    }

    [Fact]
    public async Task AnOlderPageThatDoesNotJoinTheWindowIsNeverAppended()
    {
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            // A page that ends at position 10 cannot join a window that starts at 110.
            .WithSnapshot(OlderPath(110), "session-snapshot-long-oldest.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);

        Assert.True(await controller.LoadOlderAsync(default));

        Assert.Equal(110, controller.Transcript!.Start);
        Assert.Equal(50, controller.Transcript.Messages.Count);
        Assert.DoesNotContain(controller.Transcript.Messages, m => m.Id == "req-long-0");
        Assert.Equal(2, bridge.Requests.Count(r => r.PathAndQuery == "/sessions/ses-long?turns=25"));
    }

    [Fact]
    public async Task AnOlderPageThatArrivesAfterASelectionChangeIsDiscarded()
    {
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new FixtureBridge()
            .WithJson("/sessions", MergedCatalog())
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json")
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);
        bridge.OlderGate = gate.Task;

        var loading = controller.LoadOlderAsync(default);
        await WaitUntil(() => bridge.Requests.Any(r => r.PathAndQuery.Contains("before=")));
        controller.Select("ses-idle");   // the reader moves on while the page is in flight
        gate.SetResult();

        Assert.False(await loading);
        await controller.PollOnceAsync(default);

        // The late page for ses-long never reaches the session now on screen.
        Assert.Equal("ses-idle", controller.Transcript!.SessionId);
        Assert.DoesNotContain(controller.Transcript.Messages, m => m.Id.StartsWith("req-long-", StringComparison.Ordinal));
    }

    [Fact]
    public async Task OnlyOneOlderPageIsReadAtATime()
    {
        var gate = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);
        bridge.OlderGate = gate.Task;

        var first = controller.LoadOlderAsync(default);
        await WaitUntil(() => bridge.Requests.Any(r => r.PathAndQuery.Contains("before=")));
        Assert.False(await controller.LoadOlderAsync(default));

        gate.SetResult();
        Assert.True(await first);
        Assert.Equal(1, bridge.Requests.Count(r => r.PathAndQuery.Contains("before=")));
    }

    [Fact]
    public async Task LoadingOlderWhileOfflineIsRefusedAndNothingIsSent()
    {
        var bridge = new FixtureBridge()
            .WithCatalog("sessions-long.json")
            .WithSnapshot("/sessions/ses-long?turns=25", "session-snapshot-long-paged.json")
            .WithSnapshot(OlderPath(110), "session-snapshot-long-older.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-long");
        await controller.PollOnceAsync(default);

        controller.MarkOffline();

        await Assert.ThrowsAsync<PerchException>(() => controller.LoadOlderAsync(default));
        Assert.DoesNotContain(bridge.Requests, r => r.PathAndQuery.Contains("before="));
    }

    [Fact]
    public async Task LoadingOlderWithNothingOlderSendsNothing()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-idle?turns=25", "session-snapshot-idle.json");
        var controller = MakeController(bridge);
        controller.BeginOnlineSession();
        controller.Select("ses-idle");
        await controller.PollOnceAsync(default);
        Assert.False(controller.Transcript!.HasOlder);

        Assert.False(await controller.LoadOlderAsync(default));

        Assert.DoesNotContain(bridge.Requests, r => r.PathAndQuery.Contains("before="));
    }

    [Fact]
    public async Task DisconnectMarksOfflineAndDoesNotAbortTheRemoteTurn()
    {
        var bridge = new FixtureBridge()
            .WithSnapshot("/sessions/ses-busy?turns=25", "session-snapshot-paged.json");
        var observer = new RecordingObserver();
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();
        controller.Select("ses-busy");
        await controller.PollOnceAsync(default);

        controller.MarkOffline();

        Assert.Equal(ConnectionState.Disconnected, controller.ConnectionState);
        // Disconnect is separate from cancel: no abort was sent, the remote turn lives on.
        Assert.Equal(0, bridge.AbortCalls);
    }

    [Fact]
    public async Task SendWhileOfflineIsRefused()
    {
        var controller = MakeController(new FixtureBridge());
        // Never came online.
        await Assert.ThrowsAsync<PerchException>(() => controller.SendAsync("hi", default));
    }

    [Fact]
    public async Task SelectionThatDisappearsFromCatalogIsCleared()
    {
        // The catalog no longer contains the selected session (deleted on the host):
        // the selection and its transcript must be cleared, not left pointing at a ghost.
        var bridge = new EmptyCatalogBridge();
        var controller = new SessionController(new BridgeClient(bridge));
        controller.BeginOnlineSession();
        controller.Select("ses-busy");

        await controller.PollOnceAsync(default);

        Assert.Null(controller.SelectedId);
        Assert.Null(controller.Transcript);
        Assert.Null(controller.Snapshot);
    }

    [Fact]
    public async Task ConnectionConfigRejectsBadDestinationOrPort()
    {
        await Task.CompletedTask;
        Assert.Throws<PerchException>(() => new ConnectionConfig("-x", 1000).Validate());
        Assert.Throws<PerchException>(() => new ConnectionConfig("dev", 0).Validate());
        Assert.Throws<PerchException>(() => new ConnectionConfig("dev", 70000).Validate());
        new ConnectionConfig("dev", 41873).Validate(); // ok
    }

    private static string Epoch()
    {
        var snapshot = Fixtures.Read<BridgeSnapshot>("session-snapshot-paged.json");
        return snapshot.History!.Epoch;
    }

    /// The older-page route the client builds for `ses-long`: epoch, page size, cursor.
    private static string OlderPath(int before) =>
        "/sessions/ses-long?epoch=" + LongEpoch() + "&turns=50&before=" + before;

    private static string LongEpoch() =>
        Fixtures.Read<BridgeSnapshot>("session-snapshot-long-paged.json").History!.Epoch;

    /// The long session alongside the default catalog's sessions, so a test can switch
    /// away from it while an older page is in flight.
    private static string MergedCatalog()
    {
        var catalog = Fixtures.ReadNode("sessions-long.json").AsObject();
        var sessions = catalog["sessions"]!.AsArray();
        foreach (var session in Fixtures.ReadNode("sessions.json").AsObject()["sessions"]!.AsArray())
            sessions.Add(System.Text.Json.Nodes.JsonNode.Parse(session!.ToJsonString())!);
        return catalog.ToJsonString();
    }

    private static async Task WaitUntil(Func<bool> condition)
    {
        for (var attempt = 0; attempt < 200 && !condition(); attempt++) await Task.Delay(10);
        Assert.True(condition(), "条件在超时前没有成立。");
    }

    /// A bridge whose catalog is empty, to test the selection-vanished path.
    private sealed class EmptyCatalogBridge : IBridgeTransport
    {
        public Task<string> SendAsync(BridgeRequest request, CancellationToken cancellationToken)
        {
            if (request.PathAndQuery == "/sessions") return Task.FromResult("{\"sessions\":[]}");
            throw new BridgeException("未知路径") { StatusCode = 400 };
        }
    }

    /// A bridge serving one busy session whose `steer` capability is set by the test, so
    /// the send path can be exercised for a provider that does not accept steer.
    private sealed class StubSteerBridge : IBridgeTransport
    {
        private readonly bool _steer;
        public List<BridgeRequest> Requests { get; } = new();
        public StubSteerBridge(bool steer) => _steer = steer;

        public Task<string> SendAsync(BridgeRequest request, CancellationToken cancellationToken)
        {
            Requests.Add(request);
            switch (request.PathAndQuery)
            {
                case "/sessions":
                    return Task.FromResult("{\"sessions\":[{\"id\":\"ses-x\",\"provider\":\"codex\"," +
                        "\"title\":\"x\",\"cwd\":\"/tmp\",\"busy\":true,\"archived\":false,\"updated\":1," +
                        "\"revision\":0,\"completed\":0,\"model\":\"m\",\"error\":null,\"pending\":0," +
                        "\"turnId\":\"turn-1\",\"turnState\":\"running\",\"steer\":" +
                        (_steer ? "true" : "false") + "}]}");
                case "/sessions/ses-x?turns=25":
                    return Task.FromResult("{\"id\":\"ses-x\",\"provider\":\"codex\",\"title\":\"x\"," +
                        "\"cwd\":\"/tmp\",\"busy\":true,\"revision\":1,\"completed\":0,\"model\":\"m\"," +
                        "\"messages\":[],\"interactions\":[],\"error\":null,\"turnId\":\"turn-1\"," +
                        "\"turnState\":\"running\"}");
                default:
                    if (request.Method == "POST")
                        return Task.FromResult("{\"id\":\"r\",\"status\":\"accepted\"}");
                    throw new BridgeException("未知路径：" + request.PathAndQuery) { StatusCode = 400 };
            }
        }
    }
}

/// Wraps a FixtureBridge and holds every per-session snapshot GET until a gate opens, so
/// a test can switch selection (or disconnect) while a read is genuinely in flight and
/// assert the generation guard drops the late response.
public sealed class BlockingBridge : IBridgeTransport
{
    private readonly FixtureBridge _inner = new();
    private readonly Task _gate;

    public BlockingBridge(Task gate) => _gate = gate;

    public BlockingBridge WithSnapshot(string sessionPath, string fixture)
    {
        _inner.WithSnapshot(sessionPath, fixture);
        return this;
    }

    public List<BridgeRequest> Requests => _inner.Requests;

    public async Task<string> SendAsync(BridgeRequest request, CancellationToken cancellationToken)
    {
        // Block only the selected-session snapshot read; the catalog read proceeds so the
        // poll reaches the point where the in-flight snapshot is outstanding.
        var isSessionSnapshot = request.Method == "GET" && request.PathAndQuery.StartsWith("/sessions/", StringComparison.Ordinal);
        if (isSessionSnapshot) await _gate.ConfigureAwait(false);
        return await _inner.SendAsync(request, cancellationToken).ConfigureAwait(false);
    }
}
