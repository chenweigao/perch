import Foundation
import WorkbenchCore

@MainActor
private final class TransportFixture {
    var sessions: [String: [String: Any]] = [:]
    var receipts: [String: String] = [:]
    var requestTurns: [String: String] = [:]
    var requestModes: [String: String] = [:]
    var promptReceivedAt: [String: Date] = [:]
    var promoteSteer = false
    var promptReceiptStatus = "accepted"
    var prompts: [String] = []
    var promptAttachments: [String: [[String: String]]] = [:]
    var steers: [String] = []
    var creates: [(SessionKind, String, String, String?)] = []
    var permissionChanges: [(String, String)] = []
    var modelChanges: [(String, String, String)] = []
    var thinkingChanges: [(String, String)] = []
    var holdModelResponse = false
    var pendingModel: CheckedContinuation<Void, Error>?
    var losePromptResponse = false
    var holdPromptResponse = false
    var pendingPrompt: CheckedContinuation<Void, Error>?
    var failCatalog = false
    var modelsCatalog: [[String: Any]] = [["agent": "codex", "id": "gpt-codex", "provider": "codex", "name": "GPT Codex",
                                        "thinking": ["low", "medium", "ultra"], "defaultThinking": "medium"]]
    var failModels = false
    var modelRequests = 0
    var archives = 0
    var abortedTurns: [(String, String?)] = []
    var holdSnapshots = false
    var failSnapshot = false
    /// The `/health` answer of the process currently "serving" this fixture, and
    /// the endpoint the `--ensure` probe returns; both flip to model the staged
    /// component taking over once running work drains.
    var healthVersion = RemoteSetup.bridgeServiceVersion
    var healthImplementation = "fixture-implementation"
    var healthRequests = 0
    var ensureEndpoint: [String: Any] = ["port": 43210, "token": "fixture-token", "pid": 1234]
    var ensureProbes = 0
    /// Models the bridge's `unchanged` delta answer: delta reads carry no payload.
    var unchangedSnapshots = false
    var snapshotRequests: [String] = []
    var pendingSnapshots: [(CheckedContinuation<Data, Error>, Data)] = []
    var returnedSnapshots = 0
    /// Prompts the bridge already recorded, surfaced through the snapshot.
    var recordedMessages: [String: [[String: Any]]] = [:]

    /// The `--ensure` probe a connection's `ensureOverride` serves from.
    func ensureData() throws -> Data {
        ensureProbes += 1
        return try JSONSerialization.data(withJSONObject: ensureEndpoint)
    }

    private func receipt(_ key: String) -> [String: Any] {
        var result: [String: Any] = ["id": key, "status": receipts[key] ?? "notFound"]
        if let mode = requestModes[key] { result["mode"] = mode }
        if let turn = requestTurns[key] {
            if requestModes[key] == "steer" { result["turnId"] = turn }
            else if turn != key { result["runtimeTurnId"] = turn }
        }
        return result
    }

    private static func permission(_ provider: SessionKind, _ mode: String) -> [String: Any] {
        let capability = PermissionCatalog.capability(for: provider, selected: mode)
        return ["selected": capability.selected ?? mode, "options": capability.options, "scope": capability.scope.rawValue]
    }

    init() {
        for id in ["a", "b"] {
            sessions[id] = ["id": id, "provider": "omp", "title": id, "cwd": "/fixture",
                            "busy": false, "archived": false, "updated": 1.0, "completed": 0,
                            "pending": 0, "model": "fixture", "cancelled": false, "steer": true,
                            "permission": Self.permission(.omp, "always-ask")]
        }
    }
    func request(_ path: String, _ body: JSONValue?) async throws -> Data {
        let parts = path.split(separator: "?")[0].split(separator: "/").map(String.init)
        var result: [String: Any] = [:]
        if path == "/health" {
            healthRequests += 1
            return try JSONSerialization.data(withJSONObject: ["version": healthVersion,
                "implementation": healthImplementation, "startedAt": "2026-11-04T00:00:00+08:00"])
        }
        if path == "/models" {
            modelRequests += 1
            if failModels { throw WorkbenchError("catalog unavailable") }
            result = ["models": modelsCatalog]
        } else if path == "/sessions", let body {
            let provider = SessionKind(rawValue: body["provider"].string ?? "")!
            let id = provider == .codex ? "native-codex-thread" : "created"
            let permissionMode = body["permissionMode"].string!
            let thinking = body["thinking"].string
            creates.append((provider, body["model"].string ?? "", permissionMode, thinking))
            var created: [String: Any] = [
                "id": id, "provider": provider.rawValue, "title": "created", "cwd": body["cwd"].string ?? "/fixture",
                "busy": false, "archived": false, "updated": 2.0, "completed": 0,
                "pending": 0, "model": body["model"].string ?? "", "cancelled": false, "steer": provider == .codex,
                "permission": Self.permission(provider, permissionMode)
            ]
            if let thinking { created["thinking"] = thinking }
            sessions[id] = created
            result = created
        } else if parts.count == 3 && parts[2] == "permission", let body {
            let id = parts[1], mode = body["mode"].string!
            guard let raw = sessions[id]?["provider"] as? String,
                  let provider = SessionKind(rawValue: raw),
                  [.kimi, .qoder, .qoderintl, .claude].contains(provider) else {
                throw WorkbenchError("permission is fixed")
            }
            sessions[id]?["permission"] = Self.permission(provider, mode)
            permissionChanges.append((id, mode))
            result = ["ok": true, "permission": Self.permission(provider, mode)]
        } else if path == "/sessions" {
            if failCatalog { throw WorkbenchError("catalog unavailable") }
            result = ["sessions": sessions.keys.sorted().compactMap { sessions[$0] }]
        } else if parts.count == 4 && parts[2] == "requests" {
            let key = parts[3]
            result = receipt(key)
        } else if parts.count == 2 {
            let id = parts[1]
            snapshotRequests.append(id)
            if failSnapshot { throw WorkbenchError("snapshot unavailable") }
            if unchangedSnapshots && path.contains("revision=") {
                return try JSONSerialization.data(withJSONObject: ["unchanged": true])
            }
            result = sessions[id]!
            result["revision"] = snapshotRequests.count
            result["messages"] = recordedMessages[id] ?? []; result["interactions"] = []
            let data = try JSONSerialization.data(withJSONObject: result)
            defer { returnedSnapshots += 1 }
            if holdSnapshots {
                return try await withCheckedThrowingContinuation { pendingSnapshots.append(($0, data)) }
            }
            return data
        } else if parts.count == 3 {
            let id = parts[1]
            switch parts[2] {
            case "prompt":
                let key = body!["requestId"].string!
                let items = body!["attachments"].array
                if !items.isEmpty {
                    promptAttachments[key] = items.map {
                        ["name": $0["name"].string ?? "", "mediaType": $0["mediaType"].string ?? "",
                         "data": $0["data"].string ?? ""]
                    }
                }
                if receipts[key] == nil {
                    let turn = sessions[id]?["provider"] as? String == SessionKind.codex.rawValue ? "runtime-\(key)" : key
                    promptReceivedAt[key] = Date()
                    prompts.append(id); receipts[key] = promptReceiptStatus; requestTurns[key] = turn
                    sessions[id]?["busy"] = !["completed", "stopped"].contains(promptReceiptStatus)
                    sessions[id]?["turnId"] = turn
                    sessions[id]?["turnState"] = promptReceiptStatus
                }
                if holdPromptResponse { try await withCheckedThrowingContinuation { pendingPrompt = $0 } }
                if losePromptResponse { losePromptResponse = false; throw WorkbenchError("response lost") }
                result = receipt(key)
            case "steer":
                let key = body!["requestId"].string!
                steers.append(key)
                if promoteSteer {
                    for (previous, turn) in requestTurns where turn == sessions[id]?["turnId"] as? String {
                        receipts[previous] = requestModes[previous] == "steer" ? "consumed" : "completed"
                    }
                    sessions[id]?["busy"] = false; sessions[id]?["pending"] = 0
                    return try await request("/sessions/\(id)/prompt", body)
                }
                receipts[key] = "accepted"; requestModes[key] = "steer"
                requestTurns[key] = sessions[id]?["turnId"] as? String
                result = receipt(key)
            case "model":
                if holdModelResponse { try await withCheckedThrowingContinuation { pendingModel = $0 } }
                let provider = body?["provider"].string ?? "", model = body?["model"].string ?? ""
                modelChanges.append((id, provider, model)); sessions[id]?["model"] = model
                result = ["ok": true]
            case "thinking":
                let level = body?["level"].string ?? ""
                thinkingChanges.append((id, level)); sessions[id]?["thinking"] = level
                result = ["ok": true]
            case "abort":
                abortedTurns.append((id, body?["turnId"].string))
                // An old optimistic cancellation flag is still not terminal evidence.
                sessions[id]?["cancelled"] = true
                result = ["ok": true]
            case "archive": archives += 1; result = ["ok": true]
            default: throw WorkbenchError("Unexpected route: \(path)")
            }
        } else { throw WorkbenchError("Unexpected route: \(path)") }
        return try JSONSerialization.data(withJSONObject: result)
    }
}

@main
struct ConnectionChecks {
    /// The newest bridge this build still reads while an upgrade waits for a safe
    /// window. The transition checks play that process, so they follow
    /// `SERVICE_VERSION` instead of naming a version that a later bump refuses:
    /// a v15 client reads v14, a v18 client reads v17, and nothing older.
    static let previousBridgeVersion: Int = {
        let expected = RemoteSetup.bridgeServiceVersion
        guard let serving = (1..<expected).last(where: { RemoteSetup.bridgeTransitionCompatible(serving: $0) }) else {
            let message = "No bridge older than v\(expected) stays readable during an upgrade window"
            FileHandle.standardError.write(Data((message + "\n").utf8))
            preconditionFailure(message)
        }
        return serving
    }()

    @MainActor
    static func settle(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async {
        // A yield count is not a timeout: it can expire before off-actor decoding
        // or a delayed transport gets CPU time on a loaded runner.
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            if ContinuousClock.now >= deadline {
                let message = "Connection did not settle within 5s at \(file):\(line)"
                // Optimized preconditions may trap without printing their message.
                FileHandle.standardError.write(Data((message + "\n").utf8))
                preconditionFailure(message, file: file, line: line)
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }
    @MainActor
    static func checkIdleSnapshotPolling() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Polling", destination: "fixture"), transport: fixture.request)
        try await client.refresh()
        client.select("a")
        await settle { client.snapshot?.id == "a" }
        let started = Date()
        let before = fixture.snapshotRequests.count
        for tick in 0..<20 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        precondition(fixture.snapshotRequests.count - before == 4, "Idle snapshots should be checked every two seconds")
        fixture.sessions["a"]?["busy"] = true
        try await client.refresh()
        let runningBefore = fixture.snapshotRequests.count
        for tick in 0..<10 { try await client.poll(now: started.addingTimeInterval(8 + Double(tick) * 0.4)) }
        precondition(fixture.snapshotRequests.count - runningBefore == 10, "Running replies retain every polling tick")
        fixture.sessions["a"]?["busy"] = false
        fixture.sessions["a"]?["pending"] = 1
        try await client.refresh()
        let approvalBefore = fixture.snapshotRequests.count
        for tick in 0..<5 { try await client.poll(now: started.addingTimeInterval(12 + Double(tick) * 0.4)) }
        precondition(fixture.snapshotRequests.count - approvalBefore == 5, "Pending approvals must not be throttled")
        client.select("b")
        await settle { client.snapshot?.id == "b" }
        let reference = client.reference("b")!
        client.queue.enqueue("Failed send", for: reference, mode: .nextTurn, id: "failed-idle")
        client.queue.markFailed("failed-idle", "Rejected")
        client.queue.enqueue("Paused send", for: reference, mode: .nextTurn, id: "paused-idle")
        client.queue.pauseForStop(reference)
        let retainedBefore = fixture.snapshotRequests.count
        for tick in 0..<20 { try await client.poll(now: started.addingTimeInterval(16 + Double(tick) * 0.4)) }
        precondition(fixture.snapshotRequests.count - retainedBefore == 4, "Failed and paused sends must not keep an idle transcript polling rapidly")
        precondition(client.queue.message("failed-idle")?.state == .failed("Rejected"))
        precondition(client.queue.message("paused-idle")?.state == .stoppedBeforeDelivery && fixture.prompts.isEmpty)
        client.disconnect()
        print("PASS: idle snapshot requests 20 → 4 including failed/paused sends, running and approvals stay responsive, selection loads immediately")
    }

    @MainActor
    static func checkIdleSnapshotBackoff() async throws {
        let fixture = TransportFixture()
        fixture.unchangedSnapshots = true
        let client = NativeAgentConnection(host: SSHHost(name: "Backoff", destination: "fixture"), transport: fixture.request)
        try await client.refresh()
        client.select("a")
        await settle { client.snapshot?.id == "a" }
        let started = Date()
        let before = fixture.snapshotRequests.count
        // 24s of unchanged delta reads: t=0 catches up the selection, then +2s, +4s,
        // then +8s — reads land at 0, 2, 6, 14, 22.
        for tick in 0..<60 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        FileHandle.standardError.write(Data("phase1 count=\(fixture.snapshotRequests.count - before)\n".utf8))
        precondition(fixture.snapshotRequests.count - before == 5,
                     "Unchanged idle reads should back off 2s/4s/8s, got \(fixture.snapshotRequests.count - before)")
        // A changed answer resets the cadence to 2s: reads at 30, 32, 34.
        fixture.unchangedSnapshots = false
        for tick in 60..<90 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        let afterChange = fixture.snapshotRequests.count - before
        FileHandle.standardError.write(Data("phase2 count=\(afterChange)\n".utf8))
        precondition(afterChange == 8, "A changed snapshot must reset the idle interval, got \(afterChange)")
        // A busy session never backs off.
        fixture.sessions["a"]?["busy"] = true
        try await client.refresh()
        let busyBefore = fixture.snapshotRequests.count
        for tick in 90..<100 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        FileHandle.standardError.write(Data("phase3 count=\(fixture.snapshotRequests.count - busyBefore)\n".utf8))
        precondition(fixture.snapshotRequests.count - busyBefore == 10, "Busy sessions keep every tick")
        client.disconnect()
        print("PASS: idle unchanged reads back off 2s/4s/8s; change and busy reset to full cadence")
    }

    /// Bridge upgrade transition: a staged component update must not take the
    /// native catalog down while the serving process is protected by running
    /// work. The fixture plays both the old and the staged bridge; the drives are
    /// the connection's own establish/poll paths, with `ensureOverride` standing
    /// in for the SSH `--ensure` probe.
    @MainActor
    private static func transitionClient(_ fixture: TransportFixture, _ name: String) -> NativeAgentConnection {
        let client = NativeAgentConnection(host: SSHHost(name: name, destination: "fixture"), transport: fixture.request)
        client.ensureOverride = { try fixture.ensureData() }
        client.bridgeRecheckInterval = 0.8
        return client
    }

    /// A current client meets the newest bridge it still reads, and that process
    /// still runs a Codex task. The
    /// connection comes up through the old bridge, the
    /// catalog loads on a cold start, selection and a steering write work, and the
    /// transition names the protecting task.
    @MainActor
    static func checkBridgeTransitionKeepsCatalogLive() async throws {
        let fixture = TransportFixture()
        fixture.healthVersion = previousBridgeVersion
        fixture.sessions["a"]?["busy"] = true
        fixture.ensureEndpoint = ["port": 43210, "token": "fixture-token", "pid": 1234, "restartPending": 1]
        let client = transitionClient(fixture, "Transition")
        await client.connectOnceForCheck()
        precondition(client.online && client.error == nil,
                     "A compatible old bridge keeps the connection up during the upgrade window")
        precondition(client.bridgeTransition == BridgeTransition(serving: previousBridgeVersion, activeTasks: 1))
        precondition(!client.needsBridgeUpdate, "A staged update is not a missing update")
        precondition(client.runtime.version == "fixture-implementation",
                     "The serving process identity is still reported")
        // Cold start inside the window: the first catalog read goes through the old bridge.
        try await client.refresh()
        precondition(client.catalogSynced && client.sessions.count == 2)
        precondition(client.sessions.contains { $0.id == "a" && $0.busy },
                     "The running task stays listed during the window")
        client.select("a")
        await settle { client.snapshot?.id == "a" }
        // The old write path is identical for a steering message; it must flow.
        precondition(client.modes(for: "a").contains(.steer))
        client.drafts["a"] = "继续处理这个子任务"
        client.send(mode: .steer)
        await settle { fixture.steers.count == 1 && !client.sending }
        client.disconnect()
        print("PASS: bridge transition keeps the catalog live on a cold start, with reads and a steering write through the old bridge")
    }

    /// While work still protects the old process, rechecks only refresh the task
    /// count; once everything drains, the staged service has taken over and the
    /// connection switches without losing the catalog, the selection or the
    /// transcript.
    @MainActor
    static func checkBridgeTransitionSwitchesWhenIdle() async throws {
        let fixture = TransportFixture()
        fixture.healthVersion = previousBridgeVersion
        fixture.sessions["a"]?["busy"] = true
        fixture.ensureEndpoint = ["port": 43210, "token": "fixture-token", "pid": 1234, "restartPending": 2]
        let client = transitionClient(fixture, "Switch")
        await client.connectOnceForCheck()
        try await client.refresh()
        client.select("a")
        await settle { client.snapshot?.id == "a" }
        precondition(client.bridgeTransition?.activeTasks == 2)
        let healthReadsBefore = fixture.healthRequests
        let started = Date()
        // The first recheck still finds two active sessions: only the count moves.
        for tick in 0..<4 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        precondition(client.bridgeTransition == BridgeTransition(serving: previousBridgeVersion, activeTasks: 2),
                     "A busy window rechecks without switching")
        precondition(fixture.ensureProbes >= 2, "The window re-probes the endpoint")
        // The tasks finish and the staged service has replaced the old process.
        fixture.sessions["a"]?["busy"] = false
        fixture.healthVersion = RemoteSetup.bridgeServiceVersion
        fixture.healthImplementation = "staged-implementation"
        fixture.ensureEndpoint = ["port": 43211, "token": "new-token", "pid": 5678]
        for tick in 4..<12 { try await client.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        precondition(client.bridgeTransition == nil, "The switch clears the transition")
        precondition(fixture.healthRequests > healthReadsBefore, "The switch re-gates on the new process")
        precondition(client.runtime.version == "staged-implementation")
        precondition(client.online && client.error == nil)
        precondition(client.sessions.count == 2 && client.selectedID == "a",
                     "The catalog and the selection survive the switch")
        await settle { client.snapshot?.id == "a" }
        client.disconnect()
        print("PASS: transition rechecks keep the protecting count, then switch once without losing catalog or selection")
    }

    /// A staged update whose serving process is too old to read: the connection
    /// refuses it, the last good catalog stays listed offline, and no write can
    /// pass. The unverifiable (-1) answer is refused before any bridge read.
    @MainActor
    static func checkBridgeTransitionRejectsIncompatibleBridge() async throws {
        let fixture = TransportFixture()
        let client = transitionClient(fixture, "Gate")
        await client.connectOnceForCheck()
        try await client.refresh()
        precondition(client.online && client.sessions.count == 2 && client.bridgeTransition == nil)
        // The component is updated while a v11 process still serves a task.
        precondition(!RemoteSetup.bridgeTransitionCompatible(serving: 11),
                     "The gate case needs a bridge this build no longer reads")
        fixture.healthVersion = 11
        fixture.ensureEndpoint = ["port": 43210, "token": "fixture-token", "pid": 1234, "restartPending": 1]
        await client.connectOnceForCheck()
        precondition(!client.online && client.bridgeTransition == nil && client.error != nil,
                     "An incompatible old bridge stays gated")
        precondition(client.sessions.count == 2, "The last good catalog stays listed")
        // No write may pass while the gate is closed.
        client.select("a")
        client.drafts["a"] = "不应发出"
        client.send()
        try? await Task.sleep(for: .milliseconds(200))
        precondition(fixture.prompts.isEmpty && fixture.steers.isEmpty,
                     "Offline by the version gate, no prompt or steer may leave")
        precondition(!client.needsBridgeUpdate,
                     "The update is already installed; the gate is the running task, not a missing component")
        // A bridge newer than this build is refused as well.
        fixture.healthVersion = RemoteSetup.bridgeServiceVersion + 1
        await client.connectOnceForCheck()
        precondition(!client.online && client.bridgeTransition == nil && !client.needsBridgeUpdate)
        // Idleness that cannot be confirmed is refused before any bridge read. The
        // serving version is one this build reads, so only the -1 answer can gate it.
        fixture.healthVersion = previousBridgeVersion
        let healthBefore = fixture.healthRequests
        fixture.ensureEndpoint = ["port": 43210, "token": "fixture-token", "pid": 1234, "restartPending": -1]
        await client.connectOnceForCheck()
        precondition(!client.online && client.error != nil && fixture.healthRequests == healthBefore,
                     "Unverifiable idleness never reaches the serving process")
        client.disconnect()
        print("PASS: incompatible, newer and unverifiable bridges stay gated; the last catalog persists and no write passes")
    }

    /// One host's transition must not leak into another host's connection.
    @MainActor
    static func checkBridgeTransitionIsolationAcrossHosts() async throws {
        let upgrading = TransportFixture()
        upgrading.healthVersion = previousBridgeVersion
        upgrading.ensureEndpoint = ["port": 43210, "token": "fixture-token", "pid": 1234, "restartPending": 1]
        let steady = TransportFixture()
        let upgradingClient = transitionClient(upgrading, "Upgrading")
        let steadyClient = transitionClient(steady, "Steady")
        await upgradingClient.connectOnceForCheck()
        await steadyClient.connectOnceForCheck()
        try await upgradingClient.refresh()
        try await steadyClient.refresh()
        precondition(upgradingClient.bridgeTransition != nil && steadyClient.bridgeTransition == nil)
        precondition(upgradingClient.sessions.count == 2 && steadyClient.sessions.count == 2)
        // The steady host never probes for a window it does not have.
        let steadyProbes = steady.ensureProbes
        let started = Date()
        for tick in 0..<6 { try await steadyClient.poll(now: started.addingTimeInterval(Double(tick) * 0.4)) }
        precondition(steady.ensureProbes == steadyProbes, "No transition, no recheck probes")
        upgradingClient.disconnect()
        steadyClient.disconnect()
        print("PASS: a bridge transition stays local to its host")
    }

    @MainActor
    static func main() async throws {
        setbuf(stdout, nil)
        try await checkIdleSnapshotPolling()
        try await checkIdleSnapshotBackoff()
        try await checkBridgeTransitionKeepsCatalogLive()
        try await checkBridgeTransitionSwitchesWhenIdle()
        try await checkBridgeTransitionRejectsIncompatibleBridge()
        try await checkBridgeTransitionIsolationAcrossHosts()
        try await checkNativeLoading()
        try await checkNativeObservation()
        try await checkNativeSubagentConnection()
        try await checkKimiTaskLaunch()
        try await checkKimiSteering()
        try await checkKimiPendingSettle()
        try await checkKimiPromptHistory()
        try await checkKimiSelectionIsolation()
        try await checkKimiTaskContext()
        try await checkKimiObservation()
        try await checkSendFailureIsolation()
        try await checkFailedTurnUnblocksQueue()
        try await checkInterruptedReceiptUnblocksQueue()
        try await checkMissingPromptReceipt()
        try await checkCodexQueueRestart()
        try await checkImmediateSelection()
        try await checkSelectionRetry()
        try await checkNativeModelCatalog()
        try await checkModelSettingsSerialization()
        try await checkPromotedSteerTiming()
        try await checkKimiNativeBridge()
        let unsupportedFixture = TransportFixture()
        let unsupportedClient = NativeAgentConnection(host: SSHHost(name: "Commands", destination: "fixture"), transport: unsupportedFixture.request)
        try await unsupportedClient.refresh(); unsupportedClient.select("a")
        await settle { unsupportedClient.snapshot?.id == "a" }
        unsupportedClient.drafts["a"] = "/goal fix scrolling"
        unsupportedClient.send()
        precondition(unsupportedClient.drafts["a"] == "/goal fix scrolling" && unsupportedClient.actionError != nil)
        precondition(unsupportedFixture.prompts.isEmpty, "An unavailable goal command must not become a literal model prompt")
        unsupportedClient.disconnect()
        let fixture = TransportFixture()
        let steeringFixture = TransportFixture()
        let steeringClient = NativeAgentConnection(host: SSHHost(name: "Steer", destination: "fixture"), transport: steeringFixture.request)
        try await steeringClient.refresh(); steeringClient.select("a")
        steeringClient.drafts["a"] = "original"; steeringClient.send()
        await settle { !steeringClient.sending }
        try await steeringClient.refresh()
        let originalTurn = steeringFixture.sessions["a"]?["turnId"] as? String
        precondition(steeringClient.modes(for: "a") == [.steer, .nextTurn])
        steeringClient.drafts["a"] = "guide now"; steeringClient.send(mode: .steer)
        await settle { steeringFixture.steers.count == 1 && !steeringClient.sending }
        precondition(steeringFixture.prompts.count == 1)
        precondition(steeringFixture.sessions["a"]?["turnId"] as? String == originalTurn)
        steeringClient.drafts["a"] = "guide again"; steeringClient.send(mode: .steer)
        await settle { steeringFixture.steers.count == 2 && !steeringClient.sending }
        steeringClient.drafts["a"] = "next turn"; steeringClient.send(mode: .nextTurn)
        precondition(steeringFixture.prompts.count == 1)
        let consumedID = steeringFixture.steers[0]
        steeringFixture.receipts[consumedID] = "consumed"
        steeringClient.select("b")
        try await steeringClient.refresh()
        precondition(steeringClient.queue.message(consumedID) == nil, "Consumed guidance in a background session must not block queued work")
        steeringClient.disconnect()
        print("PASS: native steering during accepted turn, repeated guidance, next-turn queue")
        let connection = NativeAgentConnection(host: SSHHost(name: "Fixture", destination: "fixture"), transport: fixture.request)
        try await connection.refresh()
        connection.select("a")
        let a = connection.reference("a")!, b = connection.reference("b")!
        precondition(!connection.canStop && !connection.isStopping)
        connection.stop()
        precondition(fixture.abortedTurns.isEmpty, "Idle composer must not send an abort")

        // Resume must dispatch even if the catalog has not changed at all.
        connection.queue.enqueue("暂停中的中文", for: a, mode: .nextTurn, id: "resume-a")
        connection.queue.pauseForStop(a)
        connection.resumeQueue(a)
        await settle { connection.queue.message("resume-a")?.state == .accepted }
        precondition(fixture.prompts == ["a"])

        // Another idle session must not starve behind the first one.
        connection.select("b"); connection.drafts["b"] = "另一个会话"
        connection.send()
        await settle { fixture.prompts.count == 2 && !connection.sending }
        precondition(fixture.prompts == ["a", "b"])

        // An accepted mutation followed by read failure must remain a success.
        fixture.failCatalog = true
        try await connection.action("a", "archive", ["archived": .bool(true)])
        precondition(fixture.archives == 1 && connection.actionError?.contains("同步失败") == true)
        fixture.failCatalog = false

        connection.select("a"); try await connection.refresh()
        precondition(connection.canStop)
        connection.stop(); connection.stop()
        precondition(connection.isStopping && !connection.canStop, "Disable repeated stop clicks immediately")
        await settle { connection.stops.phase(for: a) == .stopping }
        precondition(fixture.abortedTurns.count == 1 && fixture.abortedTurns[0].0 == "a" && fixture.abortedTurns[0].1 == "resume-a")
        precondition(connection.isStopping && !connection.canStop, "Acknowledgement is not a stopped turn")
        connection.select("b")
        precondition(!connection.isStopping && connection.canStop, "Stop UI state belongs to the selected session")
        connection.select("a")
        precondition(connection.queue.isPaused(a))
        fixture.sessions["a"]?["busy"] = false
        fixture.sessions["a"]?["turnState"] = "stopped"
        fixture.receipts["resume-a"] = "stopped"
        try await connection.refresh()
        precondition(connection.stops.phase(for: a) == .stopped)
        precondition(!connection.isStopping && !connection.canStop)

        // A new send after the settled stop lifts the pause and delivers, while a
        // parked draft still waits for an explicit resume.
        connection.queue.enqueue("被停止挡住的草稿", for: a, mode: .nextTurn, id: "parked-a")
        connection.queue.pauseForStop(a)
        connection.drafts["a"] = "停止后再发"
        connection.send()
        await settle { fixture.prompts.count == 3 && !connection.sending }
        precondition(!connection.queue.isPaused(a))
        precondition(fixture.prompts == ["a", "b", "a"])
        precondition(connection.queue.message("parked-a")?.state == .stoppedBeforeDelivery)
        fixture.sessions["a"]?["busy"] = true
        fixture.sessions["a"]?["turnId"] = "new-turn"
        try await connection.refresh()
        precondition(connection.stops.phase(for: a) == .idle && connection.canStop)

        // The detail stream can report termination before the next catalog poll.
        // That evidence must clear the composer immediately, without a click,
        // a session switch or waiting for the stop timeout.
        let snapshotFixture = TransportFixture()
        snapshotFixture.sessions["a"]?["busy"] = true
        snapshotFixture.sessions["a"]?["turnId"] = "snapshot-stop"
        snapshotFixture.sessions["a"]?["turnState"] = "running"
        let snapshotClient = NativeAgentConnection(host: SSHHost(name: "Snapshot stop", destination: "fixture"), transport: snapshotFixture.request)
        try await snapshotClient.refresh(); snapshotClient.select("a")
        await settle { snapshotClient.snapshot?.id == "a" }
        let snapshotReference = snapshotClient.reference("a")!
        snapshotClient.stop()
        await settle { snapshotClient.stops.phase(for: snapshotReference) == .stopping }
        snapshotFixture.sessions["a"]?["busy"] = false
        snapshotFixture.sessions["a"]?["turnState"] = "completed"
        snapshotFixture.sessions["a"]?["revision"] = 2
        try await snapshotClient.poll(now: Date())
        precondition(snapshotClient.snapshot?.busy == false)
        precondition(snapshotClient.sessions.first { $0.id == "a" }?.busy == true,
                     "This regression exercises snapshot evidence before a catalog update")
        precondition(!snapshotClient.isStopping && snapshotClient.stops.phase(for: snapshotReference) == .completedBeforeStop,
                     "A terminal detail snapshot must release the stopping composer")
        snapshotClient.disconnect()

        // A lost response is reconciled by receipt, never automatically replayed.
        let lost = TransportFixture(); lost.losePromptResponse = true
        let client = NativeAgentConnection(host: SSHHost(name: "Lost", destination: "fixture"), transport: lost.request)
        try await client.refresh(); client.select("a"); client.drafts["a"] = "仅执行一次"
        client.send()
        await settle { !client.queue.allItems.isEmpty && !client.sending }
        let pending = client.queue.allItems[0]
        if case .unknown = pending.state {} else { preconditionFailure("must preserve uncertainty") }
        precondition(client.queue.exitWarningCount == 1)
        try await client.refresh()
        precondition(client.queue.message(pending.id)?.state == .accepted)
        precondition(lost.prompts.count == 1 && client.queue.exitWarningCount == 0)
        lost.sessions["a"]?["busy"] = false; lost.receipts[pending.id] = "completed"
        try await client.refresh()
        precondition(client.queue.allItems.isEmpty && lost.prompts.count == 1)
        precondition(connection.queue.items(for: b).count == 1)
        try await checkCodexConnection()
        try await checkQoderPermission()
        try await checkClaudePermission()
        try await checkClaudeAttachments()
        try await checkOmpAttachments()
        try await checkDshAttachments()
        try await checkQoderAttachments()
        try await checkCodexAttachments()
        print("PASS: actual connection resume, cross-session dispatch, receipt recovery, stop evidence and mutation/read separation")
    }

    /// The new-task sheet reads the catalog before any session exists, so the split
    /// per runtime and the failure path are checked away from a live conversation.
    @MainActor
    static func checkNativeModelCatalog() async throws {
        let fixture = TransportFixture()
        fixture.modelsCatalog = [
            ["agent": "omp", "provider": "openai-codex", "id": "gpt-5.4-mini", "name": "GPT-5.4 mini"],
            ["agent": "qoder", "provider": "qoder-cn", "id": "qoder-cn-pro", "name": "Qoder CN Pro",
             "thinking": ["low", "medium", "high"], "defaultThinking": "medium", "reasoning": true],
            ["agent": "qoderintl", "provider": "qoder-global", "id": "qoder-global-pro", "name": "Qoder Global Pro",
             "thinking": ["off", "high"], "defaultThinking": "high", "reasoning": true],
            ["agent": "dsh", "provider": "deepseek-official", "id": "deepseek-v4-flash", "name": "DeepSeek-V4-Flash"],
            ["agent": "claude", "provider": "claude", "id": "opus", "name": "Claude Opus",
             "thinking": ["low", "high"], "resolvedModel": "claude-opus-5-5"]]
        let client = NativeAgentConnection(host: SSHHost(name: "Catalog", destination: "fixture"), transport: fixture.request)
        await client.loadModels()
        precondition(fixture.modelRequests == 1)
        precondition(client.models(for: .omp).map(\.id) == ["gpt-5.4-mini"])
        precondition(client.models(for: .dsh).map(\.id) == ["deepseek-v4-flash"])
        let qoderCN = client.models(for: .qoder)
        precondition(qoderCN.map(\.id) == ["qoder-cn-pro"] && qoderCN[0].defaultThinking == .medium)
        precondition(qoderCN[0].thinking == [.low, .medium, .high] && qoderCN[0].resolve(.off) == .medium)
        precondition(client.models(for: .qoderintl).map(\.id) == ["qoder-global-pro"])
        precondition(client.models(for: .codex).isEmpty, "Qoder models must not leak into Codex")
        let claude = client.models(for: .claude)
        precondition(claude.map(\.id) == ["opus"] && claude[0].thinking == [.low, .high],
                     "Claude's own official catalog and effort levels must survive routing")
        precondition(client.modelsError == nil && client.actionError == nil)
        // A failed read keeps the last good list and reports to the model control,
        // not as a conversation banner nobody asked for.
        fixture.failModels = true
        await client.loadModels()
        precondition(client.modelsError != nil && client.actionError == nil)
        precondition(client.models(for: .qoder).map(\.id) == ["qoder-cn-pro"], "A failed catalog read must not empty the picker")
        // A bridge that predates tagging still lists everything it knows.
        fixture.failModels = false
        fixture.modelsCatalog = [["provider": "bailian", "id": "kimi-k3", "name": "Kimi K3"]]
        await client.loadModels()
        precondition(client.modelsError == nil)
        precondition(client.models(for: .omp).map(\.id) == ["kimi-k3"] && client.models(for: .dsh).map(\.id) == ["kimi-k3"])
        client.disconnect()
        print("PASS: native model catalog split across both Qoder regions and other runtimes, last good list kept on failure, untagged bridge tolerated")
    }

    @MainActor
    static func checkCodexConnection() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Codex", destination: "fixture"), transport: fixture.request)
        await client.loadModels()
        guard let model = client.models.first(where: { $0.provider == "codex" }) else {
            preconditionFailure("Codex model catalog was not decoded")
        }
        precondition(model.defaultThinking == .medium && model.thinking.last == .ultra)
        let session = try await client.create(provider: .codex, cwd: "/fixture", model: model.id,
                                              thinking: .ultra, permissionMode: "workspace-auto")
        precondition(session.permission?.selected == "workspace-auto" && session.permission?.scope == .newSession)
        precondition(session.id == "native-codex-thread" && session.provider == .codex)
        precondition(fixture.creates.count == 1 && fixture.creates[0].0 == .codex
                     && fixture.creates[0].1 == model.id && fixture.creates[0].2 == "workspace-auto"
                     && fixture.creates[0].3 == "ultra")
        client.setPermission("full-access", for: session.id)
        precondition(client.actionError != nil && fixture.permissionChanges.isEmpty,
                     "Codex permissions are fixed when the session is created")
        await settle { client.snapshot?.id == session.id }

        fixture.sessions[session.id]?["thinking"] = "high"
        try await client.refresh()
        client.setModel(model, for: session.id)
        await settle { fixture.modelChanges.count == 1 && fixture.thinkingChanges.count == 1 }
        precondition(fixture.modelChanges[0].1 == "codex" && fixture.modelChanges[0].2 == model.id)
        precondition(fixture.thinkingChanges[0].1 == "medium")

        client.drafts[session.id] = "start native turn"; client.send()
        await settle { fixture.prompts.last == session.id && !client.sending }
        try await client.refresh()
        guard let request = client.queue.allItems.first(where: { $0.session.terminalID == session.id }),
              let runtimeTurn = fixture.requestTurns[request.id],
              let startedAt = client.timings.turns[session.id]?.startedAt else {
            preconditionFailure("Codex prompt timing was not started")
        }
        precondition(runtimeTurn != request.id && client.timings.turns[session.id]?.turnID == runtimeTurn)
        precondition(client.timings.turns[session.id]?.observedOnly == false)
        precondition(client.modes(for: session.id) == [.steer, .nextTurn])
        client.drafts[session.id] = "guide native turn"; client.send(mode: .steer)
        await settle { fixture.steers.count == 1 && !client.sending }
        precondition(client.timings.turns[session.id]?.turnID == runtimeTurn
                     && client.timings.turns[session.id]?.startedAt == startedAt,
                     "Steering must not reset the active turn clock")
        fixture.receipts[request.id] = "completed"
        fixture.sessions[session.id]?["busy"] = false
        fixture.sessions[session.id]?["turnState"] = "completed"
        try await client.poll()
        precondition(client.timings.turns[session.id]?.endedAt != nil,
                     "A completion receipt must freeze the runtime turn clock")
        client.disconnect()
        print("PASS: Codex native identity, settings, steering and request/runtime turn timing")
    }

    @MainActor
    static func checkPromotedSteerTiming() async throws {
        for provider in [SessionKind.codex, .omp] {
            for status in ["accepted", "completed", "stopped"] {
                let fixture = TransportFixture()
                fixture.sessions["a"]?["provider"] = provider.rawValue
                let client = NativeAgentConnection(host: SSHHost(name: "Promoted steer", destination: "fixture"), transport: fixture.request)
                try await client.refresh(); client.select("a")
                await settle { client.snapshot?.id == "a" }
                client.drafts["a"] = "previous turn"; client.send()
                await settle { fixture.prompts.count == 1 && !client.sending }
                fixture.sessions["a"]?["pending"] = 1
                try await client.refresh()
                let previous = client.timings.turns["a"]!
                precondition(previous.waitingSince != nil)

                fixture.promoteSteer = true; fixture.promptReceiptStatus = status
                // Inspect the receipt's effect without a later catalog correcting it.
                fixture.failCatalog = true
                client.drafts["a"] = "racing guidance"; client.send(mode: .steer)
                await settle { fixture.steers.count == 1 && !client.sending }
                let key = fixture.steers[0]
                guard let timing = client.timings.turns["a"], let received = fixture.promptReceivedAt[key] else {
                    preconditionFailure("Promoted steer did not establish a clock")
                }
                precondition(timing.turnID == fixture.requestTurns[key] && timing.turnID != previous.turnID)
                precondition(!timing.observedOnly && timing.startedAt <= received && timing.startedAt > previous.startedAt,
                             "A promoted prompt must retain its local submission timestamp")
                precondition(timing.waitingSince == nil && timing.waitingSeconds == 0,
                             "The prior turn's approval wait must not carry into a new prompt")
                precondition((timing.endedAt != nil) == (status != "accepted"),
                             "Immediate completion or stop must freeze the promoted turn without a catalog")
                client.disconnect()
            }
        }
        print("PASS: server-promoted Codex/OMP steer receipts bind submission time, including immediate completion/stop")
    }

    @MainActor
    static func checkModelSettingsSerialization() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Model settings", destination: "fixture"), transport: fixture.request)
        try await client.refresh()
        let target = AgentModel(id: "new-model", provider: "fixture", name: "New model",
                                thinking: [.low, .high], defaultThinking: .high)
        fixture.holdModelResponse = true
        client.setModel(target, for: "a")
        await settle { fixture.pendingModel != nil }
        precondition(client.configuringSessions.contains("a"))
        client.setThinking(.low, for: "a")
        client.setModel(target, for: "a")
        precondition(fixture.thinkingChanges.isEmpty && fixture.modelChanges.isEmpty)
        fixture.holdModelResponse = false
        fixture.pendingModel?.resume(); fixture.pendingModel = nil
        await settle { !client.configuringSessions.contains("a") }
        precondition(fixture.modelChanges.count == 1 && fixture.modelChanges[0].1 == "fixture")
        precondition(fixture.thinkingChanges.count == 1 && fixture.thinkingChanges[0].1 == "high")
        precondition(client.sessions.first { $0.id == "a" }?.model == "new-model")
        client.setThinking(.low, for: "a")
        await settle { !client.configuringSessions.contains("a") }
        precondition(client.sessions.first { $0.id == "a" }?.thinking == "low")

        fixture.holdModelResponse = true
        client.setModel(target, for: "a")
        await settle { fixture.pendingModel != nil }
        fixture.pendingModel?.resume(throwing: WorkbenchError("setting failed")); fixture.pendingModel = nil
        await settle { !client.configuringSessions.contains("a") }
        precondition(client.actionError == "setting failed" && fixture.modelChanges.count == 1)
        precondition(fixture.thinkingChanges.count == 2)
        fixture.holdModelResponse = false
        client.setThinking(.high, for: "a")
        await settle { !client.configuringSessions.contains("a") }
        precondition(client.sessions.first { $0.id == "a" }?.thinking == "high")
        print("PASS: model and thinking changes are serialized, refreshed and unlocked after errors")
    }

    @MainActor
    static func checkQoderPermission() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Qoder", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .qoder, cwd: "/fixture", model: "qoder-cn-pro",
                                              thinking: .high, permissionMode: "acceptEdits")
        precondition(session.permission?.selected == "acceptEdits" && session.permission?.scope == .nextTurn)
        precondition(fixture.creates.first?.1 == "qoder-cn-pro" && fixture.creates.first?.2 == "acceptEdits"
                     && fixture.creates.first?.3 == "high")
        client.useDefaultModel(for: session.id)
        await settle { !client.configuringSessions.contains(session.id) && fixture.modelChanges.count == 1 }
        precondition(fixture.modelChanges[0].1.isEmpty && fixture.modelChanges[0].2.isEmpty)
        precondition(fixture.thinkingChanges.isEmpty && client.sessions.first { $0.id == session.id }?.model == "",
                     "Restoring the Qoder SDK default must clear the model without sending a stale effort")
        fixture.sessions[session.id]?["busy"] = true
        try await client.refresh()
        client.setPermission("bypassPermissions", for: session.id)
        await settle {
            fixture.permissionChanges.count == 1
                && fixture.permissionChanges[0].0 == session.id
                && fixture.permissionChanges[0].1 == "bypassPermissions"
                && client.sessions.first { $0.id == session.id }?.permission?.selected == "bypassPermissions"
        }
        precondition(client.sessions.first { $0.id == session.id }?.permission?.selected == "bypassPermissions",
                     "Qoder permission changes must be saved while the current turn is busy")
        client.disconnect()
        print("PASS: Qoder SDK-default model restoration and next-turn permission selection")
    }

    @MainActor
    static func checkClaudePermission() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Claude", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .claude, cwd: "/fixture", model: "opus", thinking: .high, permissionMode: "acceptEdits")
        precondition(session.permission?.selected == "acceptEdits" && session.permission?.scope == .nextTurn)
        precondition(fixture.creates.first?.2 == "acceptEdits")
        precondition(fixture.creates.first?.1 == "opus" && fixture.creates.first?.3 == "high",
                     "Claude model and effort must reach the bridge at session creation")
        fixture.sessions[session.id]?["busy"] = true
        try await client.refresh()
        client.setPermission("plan", for: session.id)
        await settle {
            fixture.permissionChanges.count == 1
                && fixture.permissionChanges[0].0 == session.id
                && fixture.permissionChanges[0].1 == "plan"
                && client.sessions.first { $0.id == session.id }?.permission?.selected == "plan"
        }
        precondition(client.sessions.first { $0.id == session.id }?.permission?.selected == "plan",
                     "Claude permission changes must be saved while the current turn is busy")
        // Qoder-only modes must not validate against the Claude catalog.
        client.setPermission("dontAsk", for: session.id)
        precondition(client.actionError != nil && fixture.permissionChanges.count == 1)
        client.disconnect()
        print("PASS: Claude permission selection applies to the next turn while busy")
    }

    @MainActor
    static func checkClaudeAttachments() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Claude", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .claude, cwd: "/fixture", model: "", permissionMode: "default")
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-check-\(UUID().uuidString.prefix(8)).png")
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        client.attachments[session.id] = [file]
        client.send()
        await settle { !client.sending && fixture.promptAttachments.count == 1 }
        let sent = fixture.promptAttachments.values.first
        precondition(sent?.count == 1 && sent?[0]["name"] == file.lastPathComponent
                     && sent?[0]["mediaType"] == "image/png"
                     && sent?[0]["data"] == bytes.base64EncodedString(),
                     "The bridge must receive attachment names, media types and bytes")
        precondition(client.attachments[session.id] == nil, "Staged attachments clear once the message is queued")
        // A runtime Perch does not carry attachments for still refuses before anything
        // is sent. Every native runtime carries them now, so the legacy terminal kind
        // stands in for one that does not.
        fixture.sessions["a"]?["provider"] = SessionKind.terminal.rawValue
        try await client.refresh()
        client.attachments["a"] = [file]
        client.drafts["a"] = "not for a runtime without attachments"
        client.select("a")
        client.send()
        precondition(client.actionError == L("当前 Agent 不支持发送附件") && !fixture.prompts.contains("a"),
                     "A runtime without attachment support must refuse before anything is sent")
        client.disconnect()
        print("PASS: Claude attachments reach the bridge with bytes, and an unsupported runtime still refuses")
    }

    @MainActor
    static func checkOmpAttachments() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "OMP", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .omp, cwd: "/fixture", model: "gpt-5.4-mini",
                                              permissionMode: "always-ask")
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-omp-check-\(UUID().uuidString.prefix(8)).png")
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        client.attachments[session.id] = [file]
        client.send()
        await settle { !client.sending && fixture.promptAttachments.count == 1 }
        let sent = fixture.promptAttachments.values.first
        precondition(sent?.count == 1 && sent?[0]["name"] == file.lastPathComponent
                     && sent?[0]["mediaType"] == "image/png"
                     && sent?[0]["data"] == bytes.base64EncodedString(),
                     "OMP attachments must reach the bridge with names, media types and bytes")
        precondition(client.attachments[session.id] == nil, "Staged attachments clear once the message is queued")
        client.disconnect()
        print("PASS: OMP attachments reach the bridge with bytes")
    }

    @MainActor
    static func checkDshAttachments() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "DeepSeek", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .dsh, cwd: "/fixture", model: "deepseek-v4-flash",
                                              permissionMode: PermissionCatalog.runtimeManaged)
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-dsh-check-\(UUID().uuidString.prefix(8)).png")
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        client.attachments[session.id] = [file]
        client.send()
        await settle { !client.sending && fixture.promptAttachments.count == 1 }
        let sent = fixture.promptAttachments.values.first
        precondition(sent?.count == 1 && sent?[0]["name"] == file.lastPathComponent
                     && sent?[0]["mediaType"] == "image/png"
                     && sent?[0]["data"] == bytes.base64EncodedString(),
                     "DeepSeek attachments must reach the bridge with names, media types and bytes")
        precondition(client.attachments[session.id] == nil, "Staged attachments clear once the message is queued")
        client.disconnect()
        print("PASS: DeepSeek attachments reach the bridge with bytes")
    }

    @MainActor
    static func checkQoderAttachments() async throws {
        for provider in [SessionKind.qoder, .qoderintl] {
            let fixture = TransportFixture()
            let client = NativeAgentConnection(host: SSHHost(name: "Qoder", destination: "fixture"), transport: fixture.request)
            let session = try await client.create(provider: provider, cwd: "/fixture", model: "qoder-pro",
                                                  permissionMode: "default")
            let bytes = Data([0x89, 0x50, 0x4E, 0x47])
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-qoder-check-\(UUID().uuidString.prefix(8)).png")
            try bytes.write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            client.attachments[session.id] = [file]
            client.send()
            await settle { !client.sending && fixture.promptAttachments.count == 1 }
            let sent = fixture.promptAttachments.values.first
            precondition(sent?.count == 1 && sent?[0]["name"] == file.lastPathComponent
                         && sent?[0]["mediaType"] == "image/png"
                         && sent?[0]["data"] == bytes.base64EncodedString(),
                         "Qoder attachments must reach the bridge with names, media types and bytes")
            precondition(client.attachments[session.id] == nil, "Staged attachments clear once the message is queued")
            client.disconnect()
        }
        print("PASS: Qoder attachments reach the bridge with bytes in both regions")
    }

    @MainActor
    static func checkCodexAttachments() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Codex", destination: "fixture"), transport: fixture.request)
        let session = try await client.create(provider: .codex, cwd: "/fixture", model: "gpt-codex",
                                              permissionMode: "workspace-ask")
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("perch-check-\(UUID().uuidString.prefix(8)).png")
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        client.attachments[session.id] = [file]
        client.send()
        await settle { !client.sending && fixture.promptAttachments.count == 1 }
        let sent = fixture.promptAttachments.values.first
        precondition(sent?.count == 1 && sent?[0]["name"] == file.lastPathComponent
                     && sent?[0]["mediaType"] == "image/png"
                     && sent?[0]["data"] == bytes.base64EncodedString(),
                     "Codex attachments must reach the bridge with names, media types and bytes")
        precondition(client.attachments[session.id] == nil, "Staged attachments clear once the message is queued")
        // A running turn offers steer, but attachments must wait for the next turn.
        fixture.sessions[session.id]?["busy"] = true
        try await client.refresh()
        client.attachments[session.id] = [file]
        client.send(mode: .steer)
        precondition(client.queue.allItems.contains { $0.mode == .nextTurn && $0.attachments.count == 1 },
                     "Attachments must downgrade steer to next-turn queueing")
        precondition(fixture.promptAttachments.count == 1, "Queued attachments must not steer the running turn")
        client.disconnect()
        print("PASS: Codex attachments reach the bridge and queue instead of steering")
    }

    @MainActor
    static func checkCodexQueueRestart() async throws {
        let fixture = TransportFixture()
        let host = SSHHost(name: "Codex queue restart", destination: "fixture")
        let client = NativeAgentConnection(host: host, transport: fixture.request)
        let session = try await client.create(provider: .codex, cwd: "/fixture", model: "gpt-codex", permissionMode: "workspace-ask")
        await settle { client.snapshot?.id == session.id }
        let reference = client.reference(session.id)!
        client.drafts[session.id] = "重启前已经发送"; client.send()
        await settle { fixture.prompts.count == 1 && !client.sending }
        let sent = client.queue.items(for: reference)[0]
        let file = DraftFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("perch-codex-restart-\(UUID()).json"))
        defer { try? FileManager.default.removeItem(at: file.url) }
        try file.flush(SavedDrafts(outbox: client.queue))
        client.disconnect()

        let restored = NativeAgentConnection(host: host, transport: fixture.request)
        defer { restored.disconnect() }
        restored.queue = try file.load().outbox
        guard case .unknown = restored.queue.message(sent.id)?.state else { preconditionFailure("Restart must preserve receipt uncertainty") }
        precondition(restored.queue.isPaused(reference) && !restored.queue.hasResumableMessages(for: reference))
        fixture.receipts[sent.id] = "running"
        try await restored.refresh()
        precondition(restored.queue.message(sent.id)?.state == .running && !restored.queue.hasResumableMessages(for: reference))
        fixture.receipts[sent.id] = "completed"
        fixture.sessions[session.id]?["busy"] = false
        fixture.sessions[session.id]?["turnState"] = "completed"
        try await restored.refresh()
        precondition(restored.queue.items(for: reference).isEmpty && restored.queue.isPaused(reference))
        precondition(!restored.queue.hasResumableMessages(for: reference) && fixture.prompts.count == 1)
        for _ in 0..<3 {
            try file.flush(SavedDrafts(outbox: restored.queue))
            restored.queue = try file.load().outbox
            try await restored.refresh()
            precondition(restored.queue.items(for: reference).isEmpty && !restored.queue.hasResumableMessages(for: reference))
            precondition(fixture.prompts.count == 1, "Repeated restart must not replay a completed request")
        }

        restored.queue.enqueue("重启前尚未发送", for: reference, mode: .nextTurn, id: "codex-parked-restart")
        try file.flush(SavedDrafts(outbox: restored.queue))
        restored.queue = try file.load().outbox
        try await restored.refresh()
        precondition(restored.queue.message("codex-parked-restart")?.state == .stoppedBeforeDelivery)
        precondition(restored.queue.hasResumableMessages(for: reference) && fixture.prompts.count == 1)
        restored.resumeQueue(reference); restored.resumeQueue(reference)
        await settle { fixture.prompts.count == 2 && restored.queue.message("codex-parked-restart")?.state == .accepted }
        precondition(!restored.queue.hasResumableMessages(for: reference))
        try await restored.refresh()
        precondition(fixture.prompts == [session.id, session.id] && fixture.receipts[sent.id] == "completed")
        print("PASS: Codex restart reconciles completed receipts without empty resume or replay; parked drafts resume exactly once")
    }

    @MainActor
    static func checkSendFailureIsolation() async throws {
        let fixture = TransportFixture(); fixture.holdPromptResponse = true
        let client = NativeAgentConnection(host: SSHHost(name: "Send fixture", destination: "fixture"), transport: fixture.request)
        try await client.refresh(); client.select("a")
        client.drafts["a"] = "Keep this instruction"; client.send()
        await settle { fixture.pendingPrompt != nil }
        let message = client.queue.allItems[0]
        client.select("b"); client.actionError = "B's own message"
        fixture.pendingPrompt?.resume(throwing: WorkbenchError("A's send failed"))
        await settle { if case .unknown = client.queue.message(message.id)?.state { return true }; return false }
        precondition(client.actionError == "B's own message", "A send failure must not replace B's feedback")
        precondition(client.queue.message(message.id)?.text == "Keep this instruction")
        print("PASS: native send failure stays with its queued message across selection changes")
    }

    @MainActor
    static func checkMissingPromptReceipt() async throws {
        let fixture = TransportFixture()
        fixture.sessions["a"]?["provider"] = "codex"
        var posts: [String] = [], queries: [String] = []
        var dropPromptResponses = true
        let client = NativeAgentConnection(host: SSHHost(name: "Missing receipt", destination: "fixture")) { path, body in
            // The original POST can reach the bridge after several receipt reads.
            if path.hasSuffix("/prompt") {
                posts.append(body!["requestId"].string!)
                if dropPromptResponses { throw WorkbenchError("response lost") }
            }
            if path.contains("/requests/") { queries.append(path) }
            return try await fixture.request(path, body)
        }
        defer { client.disconnect() }
        try await client.refresh(); client.select("a")
        await settle { client.snapshot?.id == "a" }
        client.drafts["a"] = "Only once"; client.send()
        await settle { !client.sending && posts.count == 1 }
        let id = posts[0]
        for _ in 0..<3 {
            try await client.refresh()
            guard let pending = client.queue.message(id), case .unknown = pending.state else {
                preconditionFailure("A missing receipt cannot establish rejection")
            }
            client.restoreFailed(pending)
            precondition(client.drafts["a"] == "" && client.queue.exitWarningCount == 1)
        }
        precondition(queries == Array(repeating: "/sessions/a/requests/\(id)", count: 3))
        fixture.receipts[id] = "running"
        try await client.refresh()
        client.dismissUnconfirmedPrompt(id)
        precondition(client.queue.message(id)?.state == .running)
        fixture.receipts[id] = "completed"
        try await client.refresh()
        precondition(client.queue.allItems.isEmpty && posts == [id])

        // A permanently missing receipt can be dismissed without sending a
        // later draft. Retrying instead must keep the original request key.
        client.drafts["a"] = "Another prompt"; client.send()
        await settle { !client.sending && posts.count == 2 }
        let missing = posts[1]
        try await client.refresh()
        client.retry(missing)
        await settle { !client.sending && posts.count == 3 }
        precondition(posts[2] == missing)
        try await client.refresh()
        let session = client.reference("a")!
        client.queue.enqueue("Later", for: session, mode: .nextTurn, id: "later")
        client.dismissUnconfirmedPrompt(missing)
        try await client.refresh()
        precondition(client.queue.message(missing) == nil && client.queue.hasResumableMessages(for: session))
        precondition(client.queue.message("later")?.state == .stoppedBeforeDelivery && posts.count == 3)

        // A new send after reconnect only authorizes the new prompt.
        client.disconnect()
        client.ensureOverride = fixture.ensureData
        await client.connectOnceForCheck()
        try await client.refresh()
        precondition(client.online && posts.count == 3)
        dropPromptResponses = false
        fixture.promptReceiptStatus = "completed"
        client.drafts["a"] = "Independent"; client.send()
        let fresh = client.queue.items(for: session).last!.id
        await settle { !client.sending }
        precondition(posts.count == 4 && posts.last == fresh && fresh != "later")
        precondition(client.queue.message("later")?.state == .stoppedBeforeDelivery)
        precondition(client.queue.hasResumableMessages(for: session))
        client.resumeQueue(session)
        await settle { !client.sending }
        precondition(posts.count == 5 && posts.last == "later" && client.queue.allItems.isEmpty)
        print("PASS: missing prompt receipts keep the original request queryable without replay or draft restoration")
    }

    /// A turn that fails after the prompt was recorded must not leave the queue
    /// blocked behind an entry nobody can see.
    @MainActor
    static func checkFailedTurnUnblocksQueue() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Failure", destination: "fixture"), transport: fixture.request)
        try await client.refresh(); client.select("a")
        await settle { client.snapshot?.id == "a" }
        let a = client.reference("a")!
        let body: [[String: Any]] = [["type": "text", "text": "会失败的一轮"]]

        // Failure arrives while the prompt is already on screen: the local copy
        // leaves the queue and the queue pauses instead of blocking invisibly.
        fixture.recordedMessages["a"] = [["id": "fail-a", "role": "user", "content": body, "created_at": ""]]
        client.select("b"); client.select("a")
        await settle { client.snapshot?.messages.contains { $0.id == "fail-a" } == true }
        client.queue.enqueue("会失败的一轮", for: a, mode: .now, id: "fail-a")
        client.resumeQueue(a)
        await settle { fixture.prompts == ["a"] && !client.sending }
        fixture.sessions["a"]?["busy"] = false
        fixture.sessions["a"]?["turnState"] = "failed"
        fixture.receipts["fail-a"] = "failed"
        try await client.refresh()
        precondition(client.queue.message("fail-a") == nil, "Recorded failure must leave the queue")
        precondition(client.queue.isPaused(a), "A failed turn pauses queued work")

        // Failure arrives before the transcript records the prompt: the entry
        // stays visible as failed and blocks later drafts until the catch-up.
        client.queue.enqueue("晚些失败的一轮", for: a, mode: .now, id: "fail-b")
        client.resumeQueue(a)
        await settle { fixture.prompts.count == 2 && !client.sending }
        fixture.sessions["a"]?["busy"] = false
        fixture.sessions["a"]?["turnState"] = "failed"
        fixture.receipts["fail-b"] = "failed"
        try await client.refresh()
        if case .failed = client.queue.message("fail-b")?.state {} else { preconditionFailure("Unrecorded failure stays queued") }
        client.queue.enqueue("排在失败后面", for: a, mode: .nextTurn, id: "after-failure")
        client.resumeQueue(a)
        try? await Task.sleep(for: .milliseconds(200))
        precondition(fixture.prompts.count == 2, "A failed entry blocks later drafts")

        // Once the transcript records the prompt the blocker is purged, and an
        // explicit resume delivers what was queued behind it.
        fixture.recordedMessages["a"]?.append(["id": "fail-b", "role": "user", "content": body, "created_at": ""])
        client.select("b"); client.select("a")
        await settle { client.snapshot?.messages.contains { $0.id == "fail-b" } == true }
        precondition(client.queue.message("fail-b") == nil, "Transcript-recorded failure is purged")
        client.resumeQueue(a)
        await settle { fixture.prompts.count == 3 && !client.sending }
        precondition(client.queue.message("after-failure")?.state == .accepted)
        client.disconnect()
        print("PASS: failed turn pauses the queue, recorded failures are purged, explicit resume delivers parked drafts")
    }

    /// An interrupted turn keeps its receipt unknown forever; once the transcript
    /// records the prompt, the entry must not invisibly block everything behind it.
    @MainActor
    static func checkInterruptedReceiptUnblocksQueue() async throws {
        let fixture = TransportFixture()
        let client = NativeAgentConnection(host: SSHHost(name: "Interrupt", destination: "fixture"), transport: fixture.request)
        try await client.refresh(); client.select("a")
        await settle { client.snapshot?.id == "a" }
        let a = client.reference("a")!
        let body: [[String: Any]] = [["type": "text", "text": "被打断的一轮"]]

        // The bridge restarts mid-turn: the receipt never resolves past unknown,
        // and a later draft must not bypass the unconfirmed instruction.
        client.queue.enqueue("被打断的一轮", for: a, mode: .now, id: "int-a")
        client.resumeQueue(a)
        await settle { fixture.prompts == ["a"] && !client.sending }
        fixture.sessions["a"]?["busy"] = false
        fixture.receipts["int-a"] = "unknown"
        try await client.refresh()
        if case .unknown = client.queue.message("int-a")?.state {} else { preconditionFailure("Interrupted receipt stays unknown") }
        client.queue.enqueue("继续", for: a, mode: .now, id: "after-int")
        client.resumeQueue(a)
        try? await Task.sleep(for: .milliseconds(200))
        precondition(fixture.prompts.count == 1, "An unconfirmed entry blocks later drafts")

        // Once the transcript records the prompt, the entry is purged and the
        // queued follow-up delivers without any manual retry.
        fixture.recordedMessages["a"] = [["id": "int-a", "role": "user", "content": body, "created_at": ""]]
        client.select("b"); client.select("a")
        await settle { client.snapshot?.messages.contains { $0.id == "int-a" } == true }
        precondition(client.queue.message("int-a") == nil, "Transcript-recorded interruption is purged")
        await settle { fixture.prompts.count == 2 && !client.sending }
        client.disconnect()
        print("PASS: interrupted turn stays unknown until the transcript records the prompt, then the queue unblocks itself")
    }

    @MainActor
    static func checkSelectionRetry() async throws {
        let fixture = TransportFixture(); fixture.failSnapshot = true
        let client = NativeAgentConnection(host: SSHHost(name: "Retry", destination: "fixture"), transport: fixture.request)
        try await client.refresh()
        client.select("a")
        await settle { client.actionError != nil }
        precondition(client.snapshot == nil && client.selectedID == "a")
        fixture.failSnapshot = false
        client.select("a")
        await settle { client.snapshot?.id == "a" }
        precondition(client.actionError == nil && fixture.snapshotRequests == ["a", "a"])
        client.select("a")
        await Task.yield()
        precondition(fixture.snapshotRequests.count == 2, "Selecting a loaded session must not refetch it")
        print("PASS: failed conversation load can retry the same session without creating a new task")
    }

    @MainActor
    static func checkImmediateSelection() async throws {
        let fixture = TransportFixture(); fixture.holdSnapshots = true
        let client = NativeAgentConnection(host: SSHHost(name: "Selection", destination: "fixture"), transport: fixture.request)
        try await client.refresh()
        client.select("a")
        await settle { fixture.snapshotRequests == ["a"] }
        client.select("b")
        await settle { fixture.snapshotRequests == ["a", "b"] }
        client.select("a")
        await settle { fixture.pendingSnapshots.count == 3 }
        // Transport deliberately ignores cancellation and completes out of order.
        fixture.pendingSnapshots[2].0.resume(returning: fixture.pendingSnapshots[2].1)
        await settle { client.snapshot?.revision == 3 }
        fixture.pendingSnapshots[0].0.resume(returning: fixture.pendingSnapshots[0].1)
        fixture.pendingSnapshots[1].0.resume(returning: fixture.pendingSnapshots[1].1)
        await settle { fixture.returnedSnapshots == 3 }
        precondition(client.snapshot?.id == "a" && client.snapshot?.revision == 3)
        precondition(client.conversation.presentationSnapshot?.id == "a" && client.conversation.presentationSnapshot?.revision == 3,
                     "late replies must not replace the retained presentation")
        precondition(client.actionError == nil)
        client.select("b")
        await settle { fixture.pendingSnapshots.count == 4 }
        precondition(client.snapshot == nil && client.conversation.presentationSnapshot?.id == "a",
                     "an uncached target must not expose the outgoing snapshot as authoritative")
        fixture.pendingSnapshots[3].0.resume(returning: fixture.pendingSnapshots[3].1)
        await settle { client.snapshot?.id == "b" }
        client.select("a")
        precondition(client.snapshot == nil && client.conversation.presentationSnapshot?.id == "a"
                     && client.conversation.presentationSnapshot?.revision == 3,
                     "A-B-A must restore A from the bounded presentation cache before its read returns")
        await settle { fixture.pendingSnapshots.count == 5 }
        client.disconnect()
        fixture.pendingSnapshots[4].0.resume(returning: fixture.pendingSnapshots[4].1)
        await settle { fixture.returnedSnapshots == 5 }
        precondition(client.snapshot == nil && !client.online)
        print("PASS: immediate selection reads, cached A-B-A presentation, stale response isolation and disconnect cancellation")
    }

    @MainActor
    static func checkKimiNativeBridge() async throws {
        let fixture = TransportFixture()
        fixture.modelsCatalog = [
            ["agent": "kimi", "id": "bailian/kimi-k3", "provider": "bailian", "name": "kimi-k3",
             "thinking": ["off", "low", "high"], "defaultThinking": "high"],
            ["agent": "kimi", "id": "kimi-for-coding", "provider": "kimi", "name": "Kimi for Coding",
             "thinking": ["off", "on"]]
        ]
        let client = NativeAgentConnection(host: SSHHost(name: "Kimi ACP", destination: "fixture"), transport: fixture.request)
        await client.loadModels()
        let kimiModels = client.models(for: .kimi)
        precondition(kimiModels.count == 2 && kimiModels[1].thinking == [.off, .on])
        let created = try await client.create(provider: .kimi, cwd: "/fixture", model: "bailian/kimi-k3",
                                              thinking: .low, permissionMode: "default")
        await settle { client.snapshot?.id == created.id }
        precondition(fixture.creates.last?.0 == .kimi && fixture.creates.last?.2 == "default" && fixture.creates.last?.3 == "low")
        client.setPermission("yolo", for: created.id)
        await settle { fixture.permissionChanges.last?.1 == "yolo" }
        client.setModel(kimiModels[1], for: created.id)
        await settle { fixture.modelChanges.last?.2 == "kimi-for-coding" }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("kimi-acp-\(UUID().uuidString).png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: temp)
        defer { try? FileManager.default.removeItem(at: temp) }
        client.drafts[created.id] = "检查图片"
        client.attachments[created.id] = [temp]
        client.send()
        await settle { fixture.prompts.contains(created.id) && !client.sending }
        precondition(fixture.promptAttachments.values.first?.first?["name"] == temp.lastPathComponent)
        client.disconnect()
        print("PASS: Kimi native ACP bridge catalog, boolean thinking, dynamic permission, model switch and inline attachments")
    }
}
