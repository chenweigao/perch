using System.Text.Json;
using Perch.Core.Bridge;
using Perch.Core.Protocol;
using Perch.Core.State;
using Perch.Core.Transport;

namespace Perch.Core.Tests;

/// The bridge's own next-turn queue (v18): what this client reads, what the reader may
/// ask for, and what must never happen on its own. Every wire shape comes from the
/// fixtures the real bridge produced, so a bridge change shows up as a fixture diff.
public class QueueTests
{
    private const string QueueSessionPath = "/sessions/ses-queue?turns=25";
    private const string QueueText = "排队消息：中文 🚀 & \"引号\"";

    private static SessionController MakeController(IBridgeTransport bridge, RecordingObserver? observer = null)
        => new(new BridgeClient(bridge), observer ?? new RecordingObserver());

    private static FixtureBridge QueueBridge(string snapshot = "session-snapshot-queue.json") =>
        new FixtureBridge()
            .WithCatalog("sessions-queue.json")
            .WithSnapshot(QueueSessionPath, snapshot);

    private static async Task<SessionController> OnlineQueueController(IBridgeTransport bridge,
        RecordingObserver? observer = null)
    {
        var controller = MakeController(bridge, observer);
        controller.BeginOnlineSession();
        controller.Select("ses-queue");
        await controller.PollOnceAsync(default);
        return controller;
    }

    [Fact]
    public void ASnapshotDecodesTheWaitingMessagesAndTheParkedFlag()
    {
        var waiting = Fixtures.Read<BridgeSnapshot>("session-snapshot-queue.json");
        var entry = Assert.Single(waiting.QueueOrEmpty);
        Assert.Equal("req-queue-1", entry.Id);
        Assert.Equal(QueueText, entry.Text);
        Assert.False(entry.IsParked);
        Assert.False(waiting.QueuePaused);

        // A stop parks the queue: the text is preserved and nothing is sent.
        var parked = Fixtures.Read<BridgeSnapshot>("session-snapshot-queue-parked.json");
        Assert.True(Assert.Single(parked.QueueOrEmpty).IsParked);
        Assert.True(parked.QueuePaused);

        // Cancelling drops the entry, so the queue this client reads is empty again.
        Assert.Empty(Fixtures.Read<BridgeSnapshot>("session-snapshot-queue-cancelled.json").QueueOrEmpty);
    }

    [Fact]
    public void TheCatalogDecodesTheQueuedCountAndTheParkedFlag()
    {
        var session = Assert.Single(Fixtures.Read<SessionCatalog>("sessions-queue.json").Sessions);
        Assert.Equal(1, session.Queued ?? -1);
        Assert.False(session.QueuePaused ?? true);
    }

    [Fact]
    public void ASnapshotWithoutQueueMembersReadsAsNoQueue()
    {
        // An older bridge sends neither member; that must read as "no queue here" rather
        // than fail to decode.
        var snapshot = BridgeJson.Read<BridgeSnapshot>(
            "{\"id\":\"ses-x\",\"provider\":\"codex\",\"title\":\"x\",\"cwd\":\"/tmp\",\"busy\":false," +
            "\"revision\":1,\"completed\":0,\"model\":\"m\",\"messages\":[],\"interactions\":[]}");
        Assert.Empty(snapshot.QueueOrEmpty);
        Assert.Null(snapshot.QueuePaused);
    }

    [Fact]
    public async Task PollingReadsTheQueueAndNeverActsOnIt()
    {
        var bridge = QueueBridge("session-snapshot-queue-parked.json");
        var controller = await OnlineQueueController(bridge);

        Assert.True(controller.QueuePaused);
        Assert.Equal("req-queue-1", Assert.Single(controller.QueuedMessages).Id);

        await controller.PollOnceAsync(default);

        // Reading a parked queue resumes nothing, pauses nothing and cancels nothing.
        Assert.Equal(0, bridge.QueueCalls);
        Assert.DoesNotContain(bridge.Requests, r => r.Method == "POST");
    }

    [Fact]
    public async Task AQueuedSendWaitsInTheBridgesQueueInsteadOfSteering()
    {
        var bridge = QueueBridge();
        bridge.NextReceipt = Fixtures.Read<RequestReceipt>("queue-receipt.json");
        var controller = await OnlineQueueController(bridge);
        Assert.True(controller.Snapshot!.Busy);

        var requestId = await controller.SendAsync(QueueText, default, queue: true);

        var prompt = bridge.Requests.Single(r => r.Method == "POST" && r.PathAndQuery.EndsWith("/prompt"));
        Assert.Equal("/sessions/ses-queue/prompt", prompt.PathAndQuery);
        using var document = JsonDocument.Parse(BridgeJson.Write(prompt.Body!));
        Assert.True(document.RootElement.GetProperty("queue").GetBoolean());
        Assert.Equal(QueueText, document.RootElement.GetProperty("text").GetString());
        Assert.Equal(requestId, document.RootElement.GetProperty("requestId").GetString());
        // The session declares steer; choosing to wait must not steer the live turn.
        Assert.DoesNotContain(bridge.Requests, r => r.PathAndQuery.EndsWith("/steer"));
        // The message is persisted on the bridge, not delivered: the outbox says so.
        Assert.Equal(OutboxState.Queued, controller.Outbox.Find(requestId)!.State);
    }

    [Fact]
    public async Task AWaitingMessageStaysWaitingUntilTheBridgeSendsIt()
    {
        var bridge = QueueBridge();
        bridge.NextReceipt = Fixtures.Read<RequestReceipt>("queue-receipt.json");
        var controller = await OnlineQueueController(bridge);
        var requestId = await controller.SendAsync("排队", default, queue: true);
        var receiptPath = $"/sessions/ses-queue/requests/{requestId}";

        bridge.WithJson(receiptPath, Fixtures.Raw("queue-receipt.json"));
        await controller.PollOnceAsync(default);
        Assert.Equal(OutboxState.Queued, controller.Outbox.Find(requestId)!.State);

        // A stop parks the queue: still not delivered, and the receipt says why.
        bridge.WithJson(receiptPath, Fixtures.Raw("queue-receipt-parked.json"));
        await controller.PollOnceAsync(default);
        var parked = controller.Outbox.Find(requestId)!;
        Assert.Equal(OutboxState.Queued, parked.State);
        Assert.Equal("已停止，排队消息未发送", parked.Error);
    }

    [Fact]
    public async Task ACancelledMessageLeavesTheOutboxInsteadOfWaitingForever()
    {
        var bridge = QueueBridge();
        bridge.NextReceipt = Fixtures.Read<RequestReceipt>("queue-receipt.json");
        var controller = await OnlineQueueController(bridge);
        var requestId = await controller.SendAsync("排队", default, queue: true);

        bridge.WithJson($"/sessions/ses-queue/requests/{requestId}", Fixtures.Raw("queue-receipt-cancelled.json"));
        await controller.PollOnceAsync(default);

        // Nothing will ever deliver it, so it must not sit in the outbox as waiting.
        Assert.Null(controller.Outbox.Find(requestId));
    }

    [Fact]
    public async Task CancellingAnEntryThisClientHoldsPostsThatEntrysId()
    {
        var bridge = QueueBridge();
        var controller = await OnlineQueueController(bridge);

        await controller.QueueActionAsync(QueueAction.Cancel, "req-queue-1", default);

        var request = bridge.Requests.Single(r => r.PathAndQuery.EndsWith("/queue"));
        Assert.Equal("POST", request.Method);
        Assert.Equal("/sessions/ses-queue/queue", request.PathAndQuery);
        using var document = JsonDocument.Parse(BridgeJson.Write(request.Body!));
        Assert.Equal("cancel", document.RootElement.GetProperty("action").GetString());
        Assert.Equal("req-queue-1", document.RootElement.GetProperty("requestId").GetString());
        Assert.Equal(1, bridge.QueueCalls);
    }

    [Fact]
    public async Task CancellingAnEntryThisClientDoesNotHoldSendsNothing()
    {
        var bridge = QueueBridge("session-snapshot-queue-cancelled.json");
        var controller = await OnlineQueueController(bridge);
        Assert.Empty(controller.QueuedMessages);

        // The queue belongs to the bridge and another client may have changed it: a blind
        // cancel would drop a message the reader can no longer see.
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.Cancel, "req-queue-1", default));
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.Cancel, cancellationToken: default));

        Assert.Equal(0, bridge.QueueCalls);
        Assert.DoesNotContain(bridge.Requests, r => r.PathAndQuery.EndsWith("/queue"));
    }

    [Fact]
    public async Task OnlyAnExplicitReviewCanDismissAnUncertainHead()
    {
        var bridge = QueueBridge("session-snapshot-queue-uncertain.json");
        var controller = await OnlineQueueController(bridge);
        var reviewed = controller.Snapshot!;
        Assert.True(reviewed.QueueOrEmpty[0].DeliveryUncertain);
        Assert.False(reviewed.QueueOrEmpty[1].DeliveryUncertain);
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.Resume));
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.Cancel, "B"));
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.DismissUncertain, "B"));
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.DismissUncertain, "C", reviewed: reviewed));
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.DismissUncertain,
            "B", reviewed: reviewed with { Revision = reviewed.Revision - 1 }));
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.DismissUncertain,
            "B", reviewed: reviewed with { Id = "other-session" }));
        Assert.Equal(0, bridge.QueueCalls);

        await controller.QueueActionAsync(QueueAction.DismissUncertain, "B", reviewed: reviewed);
        Assert.Equal(1, bridge.QueueCalls);
        using var document = JsonDocument.Parse(BridgeJson.Write(bridge.LastQueueBody!));
        Assert.Equal("dismissUncertain", document.RootElement.GetProperty("action").GetString());
        Assert.Equal("B", document.RootElement.GetProperty("requestId").GetString());
        Assert.Equal(reviewed.Revision, document.RootElement.GetProperty("revision").GetInt64());

        controller.MarkOffline();
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.DismissUncertain, "B", reviewed: reviewed));
        Assert.Equal(1, bridge.QueueCalls);
    }

    [Fact]
    public async Task AnOlderCodexBridgeDoesNotReceiveUnsafeQueueActions()
    {
        var legacy = System.Text.Json.Nodes.JsonNode.Parse(Fixtures.Raw("session-snapshot-queue-parked.json"))!;
        legacy["queue"]![0]!.AsObject().Remove("deliveryUncertain");
        var bridge = QueueBridge().WithJson(QueueSessionPath, legacy.ToJsonString());
        var controller = await OnlineQueueController(bridge);
        var id = Assert.Single(controller.QueuedMessages).Id;
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.Resume));
        await Assert.ThrowsAsync<PerchException>(() => controller.QueueActionAsync(QueueAction.Cancel, id));
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.DismissUncertain, id, reviewed: controller.Snapshot));
        Assert.Equal(0, bridge.QueueCalls);
    }

    [Fact]
    public async Task PauseAndResumeCarryOnlyTheirOwnAction()
    {
        var bridge = QueueBridge("session-snapshot-queue-parked.json");
        var controller = await OnlineQueueController(bridge);

        await controller.QueueActionAsync(QueueAction.Resume, cancellationToken: default);
        await controller.QueueActionAsync(QueueAction.Pause, cancellationToken: default);

        var actions = new List<string>();
        var named = new List<bool>();
        foreach (var request in bridge.Requests.Where(r => r.PathAndQuery.EndsWith("/queue")))
        {
            using var document = JsonDocument.Parse(BridgeJson.Write(request.Body!));
            actions.Add(document.RootElement.GetProperty("action").GetString()!);
            named.Add(document.RootElement.TryGetProperty("requestId", out _));
        }
        // Neither names an entry: the bridge settles the whole queue, and nothing else
        // rides along on the wire.
        Assert.Equal(new[] { "resume", "pause" }, actions);
        Assert.All(named, Assert.False);
    }

    [Fact]
    public async Task AQueueActionWhileOfflineIsRefusedAndNothingIsSent()
    {
        var bridge = QueueBridge();
        var controller = await OnlineQueueController(bridge);

        controller.MarkOffline();

        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.Resume, cancellationToken: default));
        await Assert.ThrowsAsync<PerchException>(() =>
            controller.QueueActionAsync(QueueAction.Cancel, "req-queue-1", default));
        // An offline client never holds a queue decision for later.
        Assert.Equal(0, bridge.QueueCalls);
    }

    [Fact]
    public async Task ABridgeRefusalOnAQueueActionIsSurfacedAndNotRetried()
    {
        var bridge = QueueBridge();
        bridge.QueueError = "该消息不在排队中";
        var observer = new RecordingObserver();
        var controller = await OnlineQueueController(bridge, observer);

        var refused = await Assert.ThrowsAsync<BridgeException>(() =>
            controller.QueueActionAsync(QueueAction.Cancel, "req-queue-1", default));

        Assert.Equal("该消息不在排队中", refused.Message);
        Assert.Equal(1, bridge.QueueCalls); // one attempt, no retry
        Assert.Contains(observer.Errors, message => message.Contains("该消息不在排队中"));
    }
}
