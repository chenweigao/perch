import AppKit
import Darwin
import QuartzCore
import SwiftUI
import ImageIO
import WorkbenchCore
import os

private let scrollProfileLog = OSLog(subsystem: "dev.agentworkbench.navigationqa", category: .pointsOfInterest)

// Isolated click-response and scroll fixture. It hosts the production
// ConversationScrollView/ConversationTranscript and the production
// SessionCatalog scoping. The list rows are a fixture: the real SessionSidebar
// depends on WorkbenchModel, which pulls in GhosttyTerminal and cannot be
// compiled standalone. Row geometry matches production (52 pt).
//
// Selection is invoked programmatically, so these timings exclude mouse event
// delivery and window-server presentation. They measure the application work
// between a selection and the content being laid out and submitted for display.

private let sessionCount = Int(ProcessInfo.processInfo.environment["NAVIGATION_SESSIONS"] ?? "500") ?? 500

private func fixtureSessions(_ count: Int) -> [WorkspaceSession] {
    let hosts = (0..<3).map { _ in UUID() }
    let sections: [WorkQueueSection] = [.attention, .review, .running, .other]
    return (0..<count).map { index in
        let kind: SessionKind = [.kimi, .omp, .qoder, .terminal][index % 4]
        return WorkspaceSession(
            reference: SessionReference(hostID: hosts[index % hosts.count], terminalID: "session-\(index)", kind: kind),
            title: "验收会话 \(index) · mixed Chinese and English title",
            directory: "/fixture/workspace/project-\(index % 37)/subdirectory",
            hostName: "fixture-host-\(index % hosts.count)",
            detail: "\(kind.label) · 结果待查看", online: index % 9 != 0,
            section: sections[index % sections.count], canMarkReviewed: index % 3 == 0,
            archived: index % 11 == 0, updatedAt: Double(count - index))
    }
}

final class NavigationMarker {
    var selectionID = ""
    // Identifies *which* conversation the transcript last rendered. A message
    // count would be equal for every fixture session, so the wait would pass on
    // the outgoing transcript and time nothing.
    var contentToken = ""
    // Scope and search changes are only observable once the list itself re-renders.
    var listToken = ""
}

@MainActor
final class NavigationModel: ObservableObject {
    @Published var selected: String = ""
    @Published var search = ""
    @Published var narrow = false
    @Published var showArchived = false
    @Published var inGroup = false
    @Published var conversation: KimiConversation?
    let all = fixtureSessions(sessionCount)
    let marker = NavigationMarker()
    weak var host: NSView?
    // Pre-decoded conversations: this measures a cache-hit switch, with no
    // network wait and no JSON decode on the click path. The bound mirrors
    // production's KimiConversationCache capacity; holding every salted
    // 200-turn conversation at once exhausts memory and measures swap instead.
    private var cache: [String: KimiConversation] = [:]
    private var cacheOrder: [String] = []
    static let cacheCapacity = 8
    private let workload = try! PerformanceWorkload(scenario: .assistant)
    private lazy var group = WorkItemGroup(name: "验收任务组", goal: "", nextStep: "",
                                           sessions: Array(all.prefix(all.count / 4).map(\.reference)))
    var scope: SessionScope {
        SessionCatalog.scope(all, starred: Array(all.prefix(12).map(\.reference)),
                             group: inGroup ? group : nil,
                             hostFilter: nil, search: search, onlyAttention: false,
                             showArchived: showArchived)
    }
    /// NAVIGATION_TURNS selects the heavier mixed-content history required for
    /// acceptance; unset keeps the streaming workload used by earlier runs.
    private static let historyTurns = Int(ProcessInfo.processInfo.environment["NAVIGATION_TURNS"] ?? "") ?? 0
    /// Salt by session id: production switches move between conversations with
    /// entirely different message IDs, so sharing one ID set across fixture
    /// sessions would let rows survive a switch that would rebuild in production.
    private func history(salt: String) throws -> KimiConversation {
        Self.historyTurns > 0 ? try NavigationHistory.conversation(turns: Self.historyTurns, salt: salt)
                              : try workload.conversation()
    }
    var historyTurnCount: Int { Self.historyTurns > 0 ? Self.historyTurns : PerformanceWorkload.historyTurns }
    var historySource: String { Self.historyTurns > 0 ? "navigation-mixed" : "streaming-workload" }
    func warm(_ ids: [String]) throws {
        guard ids.count <= Self.cacheCapacity else {
            throw NavigationError("cannot hold \(ids.count) conversations in a \(Self.cacheCapacity)-entry cache")
        }
        for id in ids where cache[id] == nil {
            cache[id] = try history(salt: id + ":")
            cacheOrder.append(id)
            while cacheOrder.count > Self.cacheCapacity { cache.removeValue(forKey: cacheOrder.removeFirst()) }
        }
    }
    /// Throws rather than silently showing an empty transcript: a miss here would
    /// otherwise be timed as an unusually fast switch.
    func select(_ id: String) throws {
        guard let hit = cache[id] else { throw NavigationError("select(\(id)) missed the conversation cache") }
        selected = id
        conversation = hit
    }
    static func token(_ conversation: KimiConversation?) -> String { conversation?.messages.last?.id ?? "" }
    /// The token the transcript must reach for `id` to count as rendered.
    func contentToken(_ id: String) throws -> String {
        guard let hit = cache[id] else { throw NavigationError("no warmed conversation for \(id)") }
        return Self.token(hit)
    }
    func streamingBase() throws -> KimiConversation { try workload.conversation() }
    var streamEvents: [Data] { workload.events }
    /// Identifies the scope the list last rendered, so a scope change can be awaited.
    var scopeToken: String { "\(showArchived)|\(inGroup)|\(search)|\(scope.sessions.count)" }
}

struct NavigationRoot: View {
    @ObservedObject var model: NavigationModel
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("搜索", text: $model.search).textFieldStyle(.roundedBorder).padding(10)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(model.scope.sessions) { item in
                            NavigationRow(item: item, selected: item.id == model.selected) { try? model.select(item.id) }
                        }
                    }.padding(.horizontal, 10)
                }
                SelectionMarker(id: model.selected, marker: model.marker).frame(height: 1)
                ListMarker(token: model.scopeToken, marker: model.marker).frame(height: 1)
            }.frame(width: 316)
            Divider()
            NavigationConversation(model: model)
                .frame(width: model.narrow ? 492 : nil)
                .id(ProcessInfo.processInfo.environment["NAVIGATION_RECREATE"] == "1" ? model.selected : "shared")
                .frame(maxWidth: .infinity)
        }.frame(maxHeight: .infinity).preferredColorScheme(.light)
    }
}

private struct NavigationConversation: View {
    static let foldsProcess = ProcessInfo.processInfo.environment["NAVIGATION_AUTORUN"] == "process-fold"
        || ProcessInfo.processInfo.environment["NAVIGATION_FOLDS_PROCESS"] == "1"
    @ObservedObject var model: NavigationModel
    @State private var conversationScroll = ConversationScrollController()
    var body: some View {
            Group {
                ConversationScrollView(controller: conversationScroll, onScroll: { ConversationReadingMemory.shared.following[model.selected] = $0 }, onContentSizeChange: {
                    if ConversationReadingMemory.shared.following[model.selected] == true { conversationScroll.scrollTo("bottom", anchor: .bottom) }
                }) {
                    if let conversation = model.conversation {
                        ConversationTranscript(messages: conversation.displayMessages,
                                               sessionId: model.selected, isRunning: conversation.snapshot.session.busy,
                                               foldsProcess: Self.foldsProcess)
                    }
                    Color.clear.frame(height: 1).conversationScrollAnchor("bottom")
                }.overlay(alignment: .topLeading) {
                    ContentMarker(token: NavigationModel.token(model.conversation), marker: model.marker)
                        .frame(width: 1, height: 1).allowsHitTesting(false)
                }
            }
    }
}

private struct NavigationRow: View {
    let item: WorkspaceSession
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: item.reference.kind.symbol).font(.system(size: 11))
                    .foregroundStyle(.secondary).frame(width: 15).padding(.top, 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).lineLimit(1).font(.system(size: 13))
                    Text(item.online ? item.detail : "状态未同步").lineLimit(1)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, 9).frame(height: 52)
            .background(selected ? .black.opacity(0.065) : hovered ? .black.opacity(0.03) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovered = $0 }
    }
}

private struct SelectionMarker: NSViewRepresentable {
    let id: String
    let marker: NavigationMarker
    func makeNSView(context: Context) -> NSView { marker.selectionID = id; return NSView() }
    func updateNSView(_ view: NSView, context: Context) { marker.selectionID = id }
}
private struct ListMarker: NSViewRepresentable {
    let token: String
    let marker: NavigationMarker
    func makeNSView(context: Context) -> NSView { marker.listToken = token; return NSView() }
    func updateNSView(_ view: NSView, context: Context) { marker.listToken = token }
}
private struct ContentMarker: NSViewRepresentable {
    let token: String
    let marker: NavigationMarker
    func makeNSView(context: Context) -> NSView { marker.contentToken = token; return NSView() }
    func updateNSView(_ view: NSView, context: Context) { marker.contentToken = token }
}

@MainActor
private func flushAndWait(_ host: NSView, until ready: @escaping () -> Bool, limit: Double = 5) async -> Double? {
    let start = CACurrentMediaTime()
    repeat {
        await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        CATransaction.flush()
        if ready() { return (CACurrentMediaTime() - start) * 1_000 }
    } while CACurrentMediaTime() - start < limit
    return nil
}

private func statistics(_ values: [Double]) -> [String: Double] {
    let sorted = values.sorted()
    return [
        "count": Double(sorted.count),
        "median_ms": sorted[sorted.count / 2],
        "p95_ms": sorted[Int(Double(sorted.count - 1) * 0.95)],
        "max_ms": sorted.last ?? 0,
        "over_100ms": Double(sorted.filter { $0 > 100 }.count),
        "over_16_7ms": Double(sorted.filter { $0 > 16.7 }.count)
    ]
}

private func writeNavigationArtifact(_ name: String, _ report: [String: Any]) throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NAVIGATION_RESULTS"] ?? NSTemporaryDirectory())
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(
        to: folder.appendingPathComponent(name), options: .atomic)
}

@MainActor
final class NavigationRunner {
    let model: NavigationModel
    init(model: NavigationModel) { self.model = model }

    /// Switches cycle round-robin through the warmed set. A cache-hit switch only
    /// exists inside the cache window, so the resident set is the population.
    private func warmedTargets() throws -> [String] {
        let ids = model.scope.sessions.prefix(NavigationModel.cacheCapacity).map(\.id)
        try model.warm(Array(ids))
        return ids
    }

    /// Runs one switch and returns (selection feedback, first content actionable).
    private func switchTo(_ id: String, host: NSView) async throws -> (Double, Double) {
        let token = try model.contentToken(id)
        let start = CACurrentMediaTime()
        try model.select(id)
        guard let feedback = await flushAndWait(host, until: { self.model.marker.selectionID == id })
        else { throw NavigationError("selection feedback timed out") }
        guard await flushAndWait(host, until: {
            guard self.model.marker.contentToken == token else { return false }
            // The legacy streaming fixture has shared IDs; the salted mixed
            // history used by navigation acceptance must prove the mounted row.
            if self.model.historySource != "navigation-mixed" { return true }
            var views = [host]
            while let view = views.popLast() {
                if view.identifier?.rawValue.contains(":" + id + ":") == true, !view.subviews.isEmpty { return true }
                views.append(contentsOf: view.subviews)
            }
            return false
        }) != nil
        else { throw NavigationError("content timed out: expected \(token), marker \(model.marker.contentToken)") }
        return (feedback, (CACurrentMediaTime() - start) * 1_000)
    }

    func clickLatency() async throws -> [String: Any] {
        let targets = try warmedTargets()
        guard let host = model.host else { throw NavigationError("missing host") }
        var selection: [Double] = [], content: [Double] = []
        // One untimed warm-up switch so first-run allocation is not counted as latency.
        _ = try await switchTo(targets[0], host: host)
        FileHandle.standardError.write(Data("PROFILE_SWITCHES\n".utf8))
        for index in 1...(Int(ProcessInfo.processInfo.environment["NAVIGATION_SWITCHES"] ?? "40") ?? 40) {
            let (feedback, actionable) = try await switchTo(targets[index % targets.count], host: host)
            selection.append(feedback)
            content.append(actionable)
        }
        return ["selection_feedback": statistics(selection), "first_content_actionable": statistics(content),
                "switches": selection.count, "sessions": model.all.count,
                "selection_ms": selection, "content_ms": content,
                "distinct_conversations": targets.count,
                "note": "cache-hit switches only, cycling round-robin through the \(NavigationModel.cacheCapacity)-conversation cache window (production's KimiConversationCache capacity); each session has its own message IDs; excludes mouse event delivery, network and JSON decode"]
    }

    func scrollFrames() async throws -> [String: Any] {
        let target = model.scope.sessions[0].id
        try model.warm([target])
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(target, host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("no transcript scroll view") }
        let document = scroll.documentView?.bounds.height ?? 0
        let visible = scroll.contentView.bounds.height
        guard document > visible + 10 else { throw NavigationError("content shorter than viewport") }
        var frames: [Double] = []
        NavigationRenderMetrics.stages = [:]
        let startUptime = CACurrentMediaTime()
        let reversal = ProcessInfo.processInfo.environment["NAVIGATION_SCROLL_REVERSAL"] == "1"
        let stepPoints = ProcessInfo.processInfo.environment["NAVIGATION_SCROLL_STEP_POINTS"].flatMap(Double.init)
        let steps = stepPoints == nil ? 240 : 1200
        for index in 0..<steps {
            // Triangle sweep top→bottom→top, emulating continuous reading.
            let phase = Double(index % 120) / 119
            let progress = index % 240 < 120 ? phase : 1 - phase
            let currentHeight = scroll.documentView?.bounds.height ?? document
            let offset: CGFloat
            if let stepPoints {
                // Small continuous deltas exercise repeated layout of the same
                // rows; the original triangle makes almost viewport-sized jumps.
                let sweep = reversal ? Double(index % 120 < 60 ? index % 120 : 120 - index % 120)
                    : Double(index < steps / 2 ? index : steps - 1 - index)
                offset = min(max(0, currentHeight - visible), sweep * stepPoints)
            } else {
                offset = max(0, currentHeight - visible) * progress
            }
            let start = CACurrentMediaTime()
            scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            CATransaction.flush()
            frames.append((CACurrentMediaTime() - start) * 1_000)
        }
        var result = statistics(frames)
        result["document_height"] = document
        result["viewport_height"] = visible
        result["final_document_height"] = scroll.documentView?.bounds.height ?? 0
        if let stepPoints { result["step_points"] = stepPoints }
        return ["scroll_step_ms": result, "samples_ms": frames, "steps": steps, "reversal": reversal, "render_stages": NavigationRenderMetrics.report,
                "start_uptime_s": startUptime, "end_uptime_s": CACurrentMediaTime(),
                "note": "programmatic scroll steps, each including layout, display and transaction flush; not a display-link frame rate"]
    }

    /// Paced main-actor work, not hardware event delivery or compositor FPS.
    func fastScroll() async throws -> [String: Any] {
        let target = model.scope.sessions[0].id
        try model.warm([target])
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(target, host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("missing scroll") }
        let hz = Double(ProcessInfo.processInfo.environment["NAVIGATION_SCROLL_HZ"] ?? "120") ?? 120
        let budget = 1000 / hz
        var phases: [[String: Any]] = []
        for phase in ["cold-down", "revisit-up", "hot-local"] {
            let phaseID = OSSignpostID(log: scrollProfileLog)
            os_signpost(.begin, log: scrollProfileLog, name: "TranscriptScrollPhase", signpostID: phaseID, "%{public}s", phase)
            defer { os_signpost(.end, log: scrollProfileLog, name: "TranscriptScrollPhase", signpostID: phaseID) }
            let phaseStart = CACurrentMediaTime()
            NavigationRenderMetrics.stages = [:]
            NavigationRenderMetrics.counters = [:]
            var times: [Double] = [], delays: [Double] = []
            var heightChanges = 0, corrections = 0, missingRows = 0, boundaryPasses = 0
            var nextTick = CACurrentMediaTime()
            var previousHeight = scroll.documentView?.bounds.height ?? 0
            for step in 0..<600 {
                let remaining = nextTick - CACurrentMediaTime()
                if remaining > 0 { try await Task.sleep(for: .seconds(remaining)) }
                let start = CACurrentMediaTime()
                delays.append(max(0, start - nextTick) * 1000)
                let end = max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)
                let y: CGFloat
                if phase == "cold-down" { y = min(end, scroll.contentView.bounds.minY + scroll.contentView.bounds.height) }
                else if phase == "revisit-up" { y = max(0, scroll.contentView.bounds.minY - scroll.contentView.bounds.height) }
                else { y = CGFloat(step % 24 < 12 ? step % 24 : 24 - step % 24) * 24 }
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                times.append((CACurrentMediaTime() - start) * 1000)
                if abs(scroll.contentView.bounds.minY - y) > 1 { corrections += 1 }
                let height = scroll.documentView?.bounds.height ?? 0
                let stableHeight = height == previousHeight
                if !stableHeight { heightChanges += 1 }; previousHeight = height
                if !ConversationTranscript.missingVisibleRows(in: scroll).isEmpty { missingRows += 1 }
                nextTick = start + 1 / hz
                if phase == "hot-local" && step == 239 { break }
                if phase == "cold-down" {
                    let committedEnd = max(0, height - scroll.contentView.bounds.height)
                    boundaryPasses = abs(scroll.contentView.bounds.minY - committedEnd) < 1 && stableHeight ? boundaryPasses + 1 : 0
                    if boundaryPasses == 3 { break }
                }
                if phase == "revisit-up" && scroll.contentView.bounds.minY <= 1 { break }
            }
            if phase == "cold-down" && boundaryPasses != 3 { throw NavigationError("fast scroll did not settle at the tail") }
            if phase == "revisit-up" && scroll.contentView.bounds.minY > 1 { throw NavigationError("fast scroll did not reach the top") }
            if missingRows != 0 { throw NavigationError("fast scroll left visible rows unmounted") }
            phases.append(["phase": phase, "work_ms": statistics(times), "schedule_delay_ms": statistics(delays),
                "start_uptime_s": phaseStart, "end_uptime_s": CACurrentMediaTime(),
                "over_budget": times.filter { $0 > budget }.count, "samples_ms": times,
                "height_changes": heightChanges, "position_corrections": corrections,
                "missing_visible_row_samples": missingRows, "render_stages": NavigationRenderMetrics.report,
                "render_counters": NavigationRenderMetrics.counterReport,
                "resident_mb": residentMB(), "final_y": scroll.contentView.bounds.minY,
                "final_document_height": scroll.documentView?.bounds.height ?? 0,
                "retained_hosts": ConversationTranscript.retainedHosts(in: scroll)?.retained ?? 0])
        }
        return ["cadence_hz": hz, "budget_ms": budget, "phases": phases, "folds_process": NavigationConversation.foldsProcess,
                "boundary": "paced programmatic main-actor scroll work; excludes hardware input and compositor presentation"]
    }

    /// Completed turns fold their process behind one row. The document keeps only
    /// prompts, final answers and fold rows; expansion and find-reveal restore the
    /// original rows in place without changing the top-level structure.
    func processFoldContracts() async throws -> [String: Any] {
        ConversationDisclosureFixture.enabled = true
        defer { ConversationDisclosureFixture.enabled = false }
        let target = model.scope.sessions[0].id
        try model.warm([target])
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(target, host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("missing scroll") }
        // Recompute the expected document from the same source messages.
        let messages = model.conversation!.displayMessages
        let entries = ConversationProjection().update(messages, isRunning: false).entries
        let source = entries.map { ConversationPresentationModel.Row(entry: $0, tools: [:], activity: nil) }
        let expected = ConversationProcessFold.fold(rows: source, isRunning: false)
        let foldGroups = expected.filter { $0.entry.presentation == .processFold }
        guard !foldGroups.isEmpty else { throw NavigationError("fixture history produced no process folds") }
        guard await flushAndWait(host, until: {
            ConversationTranscript.rowIdentifiers(in: host).count == expected.count
        }) != nil else { throw NavigationError("folded transcript did not settle") }
        let actual = ConversationTranscript.rowIdentifiers(in: host)
        guard actual.map(\.id) == expected.map(\.entry.id), actual.map(\.presentation) == expected.map({ "\($0.entry.presentation)" }) else {
            throw NavigationError("folded rows differ from the source projection")
        }
        guard !actual.contains(where: { ["activity", "thinkingDetails", "progress", "record"].contains($0.presentation) }) else {
            throw NavigationError("historical process rows stayed top-level")
        }
        // Expand the largest fold row through its remembered disclosure binding;
        // reveal scrolls it into the viewport first so its host actually mounts.
        guard let largest = foldGroups.max(by: { ($0.foldedRows?.count ?? 0) < ($1.foldedRows?.count ?? 0) }),
              (largest.foldedRows?.count ?? 0) > 0 else { throw NavigationError("fold groups carry no rows") }
        let foldID = largest.entry.id
        let key = "\(target):\(foldID):process-fold"
        NotificationCenter.default.post(name: .init("PerchRevealConversationHit"),
            object: ConversationFindTarget(session: target,
                hit: ConversationSearchHit(entryID: foldID, occurrence: 0, excerpt: ""), query: "fixture"))
        guard await flushAndWait(host, until: {
            ConversationDisclosureFixture.bindings[key] != nil
        }) != nil else {
            throw NavigationError("no fold disclosure mounted; fold: \(foldID); bindings: \(ConversationDisclosureFixture.bindings.keys.count)")
        }
        guard !ConversationDisclosureFixture.bindings[key]!.wrappedValue else {
            throw NavigationError("an untouched completed process must start collapsed")
        }
        guard let foldRow = findRow(foldID, in: host) else { throw NavigationError("collapsed fold row is not mounted") }
        let collapsedHeight = foldRow.frame.height
        let collapsedViews = countViews(foldRow)
        ConversationDisclosureFixture.bindings[key]!.wrappedValue = true
        guard await flushAndWait(host, until: {
            guard let row = self.findRow(foldID, in: host) else { return false }
            return self.countViews(row) > collapsedViews && row.frame.height > collapsedHeight + 1
        }) != nil else {
            let stored = ConversationReadingMemory.shared.expansions[key] as Any
            let row = findRow(foldID, in: host)
            throw NavigationError("fold row did not expand in place; stored: \(String(describing: stored)); height: \(String(describing: row?.frame.height)) vs \(collapsedHeight); views: \(row.map(countViews) ?? -1) vs \(collapsedViews)")
        }
        guard ConversationTranscript.rowIdentifiers(in: host).count == expected.count else {
            throw NavigationError("expansion changed the top-level row structure")
        }
        ConversationDisclosureFixture.bindings[key]!.wrappedValue = false
        guard await flushAndWait(host, until: {
            guard let row = self.findRow(foldID, in: host) else { return false }
            return abs(row.frame.height - collapsedHeight) < 1 && self.countViews(row) == collapsedViews
        }) != nil else { throw NavigationError("fold row did not collapse back") }
        // A find hit inside a still-folded group opens it and lands on the fold row.
        guard let other = foldGroups.last(where: {
            $0.entry.id != foldID
                && ConversationReadingMemory.shared.expansions["\(target):\($0.entry.id):process-fold"] != true
        }), let inner = other.foldedRows?.first else { throw NavigationError("missing second fold group") }
        let otherKey = "\(target):\(other.entry.id):process-fold"
        if let binding = ConversationDisclosureFixture.bindings[otherKey] { binding.wrappedValue = false }
        else { ConversationReadingMemory.shared.expansions[otherKey] = false }
        NotificationCenter.default.post(name: .init("PerchRevealConversationHit"),
            object: ConversationFindTarget(session: target,
                hit: ConversationSearchHit(entryID: inner.entry.id, occurrence: 0, excerpt: ""), query: "fixture"))
        guard await flushAndWait(host, until: {
            ConversationReadingMemory.shared.expansions[otherKey] == true
        }) != nil else { throw NavigationError("reveal did not open the folded group") }
        guard let revealed = findRow(other.entry.id, in: host) else { throw NavigationError("revealed fold row is not mounted") }
        let onScreen = revealed.convert(revealed.bounds, to: scroll.contentView).intersects(scroll.contentView.bounds)
        guard onScreen else { throw NavigationError("reveal left the fold row off screen") }
        return ["fold_groups": foldGroups.count, "top_level_rows": actual.count, "source_rows": source.count,
                "expanded_height_growth": "in-place", "reveal_opens_fold": true]
    }

    /// Traverse in half-viewport increments, so every turn must be observed in
    /// real mounted NSTextViews. Re-read document geometry as rows are measured.
    /// Timing is separate from the text traversal and coverage assertions.
    func readingCoverage() async throws -> [String: Any] {
        let target = model.scope.sessions[0].id
        try model.warm([target])
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(target, host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("no transcript scroll") }
        let initialRSS = residentMB()
        let expression = try NSRegularExpression(pattern: "第 ([0-9]+) 轮")
        let lastEntryID = model.conversation.map {
            ConversationProjection().update($0.displayMessages, isRunning: false).entries.last?.id
        } ?? nil
        var turns: Set<Int> = []
        var steps: [Double] = []
        var bottomPasses = 0
        var trace: [[String: Any]] = []
        var tailFound = false
        var offset: CGFloat = 0
        var imageWaitStarted: TimeInterval?
        for _ in 0..<2_000 {
            NavigationRenderMetrics.stages = [:]
            let started = CACurrentMediaTime()
            scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
            await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
            host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            steps.append((CACurrentMediaTime() - started) * 1_000)
            var views: [NSView] = [scroll]
            var nativeRows: [[String: Any]] = []
            var frameTurns: [Int] = []
            while let view = views.popLast() {
                if view.isHidden { continue }
                if let text = view as? NSTextView {
                    let value = text.string as NSString
                    for match in expression.matches(in: text.string, range: NSRange(location: 0, length: value.length)) {
                        if let turn = Int(value.substring(with: match.range(at: 1))) { turns.insert(turn); frameTurns.append(turn) }
                    }
                }
                if let id = view.identifier?.rawValue {
                    nativeRows.append(["id": id, "children": view.subviews.count,
                                       "y": view.frame.minY, "height": view.frame.height])
                }
                views.append(contentsOf: view.subviews)
            }
            if nativeRows.contains(where: { ($0["id"] as? String) == lastEntryID && ($0["children"] as? Int ?? 0) > 0 }) {
                tailFound = true
            }
            trace.append(["requested_y": offset, "position": scroll.contentView.bounds.minY,
                          "document_height": scroll.documentView?.bounds.height ?? 0,
                          "elapsed_ms": steps.last!, "render_stages": NavigationRenderMetrics.report,
                          "turns": frameTurns, "rows": nativeRows])
            let end = max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)
            let position = scroll.contentView.bounds.minY
            bottomPasses = abs(end - position) < 1 ? bottomPasses + 1 : 0
            if bottomPasses == 3 {
                #if TRANSCRIPT_CHECKS
                if ProcessInfo.processInfo.environment["NAVIGATION_IMAGE_FIXTURE"] != nil {
                    // The fixed 4:3 image fixture displays at 340pt tall. A 15pt
                    // name-only row is not image coverage, even after decode ends:
                    // its new SwiftUI geometry still has to reach the document.
                    let imageRow = nativeRows.first { ($0["id"] as? String) == lastEntryID }
                    if (imageRow?["height"] as? CGFloat ?? 0) < 340 {
                        if imageWaitStarted == nil { imageWaitStarted = CACurrentMediaTime() }
                        if CACurrentMediaTime() - imageWaitStarted! > 5 { throw NavigationError("image never reached the displayed row") }
                        try await Task.sleep(for: .milliseconds(10))
                        bottomPasses = 0
                        offset = end
                        continue
                    }
                }
                #endif
                break
            }
            offset = min(end, position + scroll.contentView.bounds.height / 2)
        }
        if let directory = ProcessInfo.processInfo.environment["NAVIGATION_RESULTS"] {
            let folder = URL(fileURLWithPath: directory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: trace, options: [.sortedKeys]).write(
                to: folder.appendingPathComponent("reading-trace.json"), options: .atomic)
        }
        let missing = Set(1...model.historyTurnCount).subtracting(turns).sorted()
        guard missing.isEmpty, tailFound, bottomPasses == 3 else {
            throw NavigationError("reading coverage missing turns \(missing), tail=\(tailFound), bottom=\(bottomPasses)")
        }
        let documentHeight = scroll.documentView?.bounds.height ?? 0
        let result: [String: Any] = ["observed_turns": turns.sorted(), "tail_found": tailFound,
                                   "reading_step_ms": statistics(steps), "document_height_after_reading": documentHeight]
        var report = result
        report["resident_mb_before_reading"] = initialRSS
        report["resident_mb_after_downward"] = residentMB()
        #if TRANSCRIPT_CHECKS
        // Reproduce reading upward after a long downward traversal. Inspect the
        // controller cache as well as mounted views; detached hosts used to grow
        // with every newly visited row. Timings are application work, not FPS.
        var upwardSteps: [Double] = []
        var upwardStages: [[String: Any]] = []
        var retention: [[String: Int]] = []
        var topPasses = 0
        for _ in 0..<2_000 {
            NavigationRenderMetrics.stages = [:]
            let started = CACurrentMediaTime()
            let y = max(0, scroll.contentView.bounds.minY - scroll.contentView.bounds.height / 2)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
            await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
            host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            upwardSteps.append((CACurrentMediaTime() - started) * 1_000)
            upwardStages.append(NavigationRenderMetrics.report)
            guard let counts = ConversationTranscript.retainedHosts(in: scroll), counts.mounted > 0 else {
                throw NavigationError("upward reading lost the transcript rows")
            }
            guard counts.retained <= counts.mounted + 24 else {
                throw NavigationError("history hosts accumulated: \(counts.retained), mounted: \(counts.mounted)")
            }
            retention.append(["retained": counts.retained, "mounted": counts.mounted])
            topPasses = scroll.contentView.bounds.minY <= 1 ? topPasses + 1 : 0
            if topPasses == 3 { break }
        }
        guard topPasses == 3 else { throw NavigationError("upward reading never reached the beginning") }
        report["upward_reading_step_ms"] = statistics(upwardSteps)
        report["upward_reading_samples_ms"] = upwardSteps
        report["upward_render_stages"] = upwardStages
        report["upward_host_counts"] = retention
        report["resident_mb_after_upward"] = residentMB()
        #endif
        report["warm_scroll"] = try await scrollFrames()
        report["switch_after_full_reading"] = try await clickLatency()
        var pulseDelay: [Double] = []
        let pulseStart = CACurrentMediaTime()
        while CACurrentMediaTime() - pulseStart < 3 {
            let scheduled = CACurrentMediaTime()
            try await Task.sleep(for: .milliseconds(16))
            pulseDelay.append(max(0, (CACurrentMediaTime() - scheduled) * 1_000 - 16))
        }
        report["cleanup_main_actor_delay_ms"] = statistics(pulseDelay)
        return report
    }

    #if TRANSCRIPT_CHECKS
    /// Check decoded pixel bounds and formats before the actual-window replay.
    func imageDecoding() async throws -> [String: Any] {
        let data = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/stutter-map-4k.png"))
        let image = try await AttachmentImageDecoder.shared.image(data: data, maxPixels: 1200)
        guard let large = image?.cgImage(forProposedRect: nil, context: nil, hints: nil), large.width == 1200, large.height == 900 else {
            throw NavigationError("4K image has unexpected size: \(String(describing: image?.size))")
        }
        let small = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 32, bitsPerPixel: 32)!
        memset(small.bitmapData!, 0, 128)
        let smallPNG = small.representation(using: .png, properties: [:])!
        let smallImage = try await AttachmentImageDecoder.shared.image(data: smallPNG, maxPixels: 1200)
        let smallBitmap = smallImage?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard smallBitmap?.width == 8, smallBitmap?.height == 4 else {
            throw NavigationError("small image was upscaled")
        }
        // Multi-frame data keeps the original NSImage representation.
        let gif = NSMutableData()
        let destination = CGImageDestinationCreateWithData(gif, "com.compuserve.gif" as CFString, 2, nil)!
        CGImageDestinationAddImage(destination, small.cgImage!, nil)
        small.bitmapData![0] = 255
        CGImageDestinationAddImage(destination, small.cgImage!, nil)
        guard CGImageDestinationFinalize(destination) else { throw NavigationError("GIF fixture generation failed") }
        let animated = try await AttachmentImageDecoder.shared.image(data: gif as Data, maxPixels: 1200)
        let frames = (animated?.representations.first as? NSBitmapImageRep)?.value(forProperty: .frameCount) as? Int
        guard frames == 2 else { throw NavigationError("multi-frame image lost frames") }
        let cancelled = Task { try await AttachmentImageDecoder.shared.image(data: data, maxPixels: 1200) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            throw NavigationError("cancelled decode continued")
        } catch is CancellationError { }
        return ["thumbnail_pixels": [large.width, large.height], "small_pixels": [8, 4],
                "preserved_frames": frames!, "cancelled_before_decode": true,
                "off_main_thread_precondition": "enabled for all fixture decodes"]
    }

    /// Exercise the same selection action as the rail against cold, virtualized
    /// rows. No search selection or full-history layout assists these jumps.
    func claudeNavigation() async throws -> [String: Any] {
        guard let host = model.host else { throw NavigationError("missing host") }
        model.selected = "claude-fixture"
        model.conversation = try NavigationHistory.claudeConversation()
        guard await flushAndWait(host, until: {
            ConversationTranscript.navigator(in: host)?.snapshot.session == "claude-fixture"
        }) != nil, let scroll = findScrollView(host),
              let navigator = ConversationTranscript.navigator(in: host),
              navigator.snapshot.turns.count == 4 else { throw NavigationError("Claude rail did not preserve four real turns") }
        func allTexts(_ view: NSView) -> [NSTextView] {
            (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap(allTexts)
        }
        var anchors: [String] = []
        for index in [0, 2, 1, 3, 0] {
            navigator.select(index)
            let id = navigator.snapshot.turns[index].id
            guard await flushAndWait(host, until: {
                ConversationTranscript.readingAnchor(in: scroll)?.entry == id
            }) != nil else { throw NavigationError("Claude turn selection failed at \(index)") }
            guard !allTexts(scroll).contains(where: { $0.string.contains("HIDDEN_SKILL_CONTEXT") }) else {
                throw NavigationError("Claude skill instructions mounted as visible prose")
            }
            guard let document = ConversationTranscript.document(in: scroll),
                  ConversationTranscript.missingVisibleRows(in: document).isEmpty else {
                throw NavigationError("Claude navigation left missing rows")
            }
            anchors.append(id)
        }
        let height = ConversationTranscript.document(in: scroll)?.bounds.height ?? 0
        guard height > 0, height < 12000 else { throw NavigationError("Collapsed Claude context inflated document height") }
        return ["turns": 4, "tool_results": 104, "skill_characters": model.conversation!.messages.first { $0.id == "claude-skill" }!.content[0].text!.count,
                "selected_anchors": anchors, "document_height": height, "context_prose_mounted": false]
    }

    func turnNavigation() async throws -> [String: Any] {
        let targets = try warmedTargets()
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(targets[0], host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("missing scroll") }
        func settle() async throws {
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(16))
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            }
        }
        try await settle()
        guard let navigator = ConversationTranscript.navigator(in: scroll), navigator.snapshot.turns.count == 200 else {
            throw NavigationError("missing 200-turn navigator")
        }
        let originalAnchor = ConversationTranscript.readingAnchor(in: scroll)
        let originalHosts = ConversationTranscript.retainedHosts(in: scroll)
        let railHeight = max(1, scroll.contentView.bounds.height - 32)
        let plain = ConversationTurnRailGeometry(count: 200, height: railHeight)
        navigator.hover.reset()
        try await settle()
        NavigationRenderMetrics.stages = [:]
        NavigationRenderMetrics.counters = [:]
        var animationSamples: [(CGFloat, CGFloat)] = []
        ConversationTurnRailProbe.sample = { animationSamples.append(($0, $1)) }
        defer { ConversationTurnRailProbe.sample = nil }
        navigator.hover.move(y: plain.y(for: 100), count: 200, height: railHeight)
        guard navigator.hover.previewY == nil else { throw NavigationError("preview opened without dwell") }
        guard await flushAndWait(host, until: {
            navigator.hover.focus?.index == 100 && navigator.hover.previewY != nil
        }) != nil, let cardY = navigator.hover.previewY else {
            throw NavigationError("dwell did not open local lens")
        }
        let lens = ConversationTurnRailGeometry(count: 200, height: railHeight, focus: navigator.hover.focus)
        var hoverFrames: [Double] = []
        for _ in 0..<4 {
            for index in lens.expanded {
                let start = CACurrentMediaTime()
                navigator.hover.move(y: lens.y(for: index), count: 200, height: railHeight)
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                hoverFrames.append((CACurrentMediaTime() - start) * 1_000)
                guard navigator.hover.index == index, navigator.hover.previewY == cardY else {
                    throw NavigationError("neighbor selection moved the preview card")
                }
            }
        }
        // Exercise motion in a native host whose preference does not depend on
        // the runner's system settings. Keep the production host for the
        // behavior and render-isolation assertions below.
        animationSamples = []
        let animatedHover = ConversationTurnHover()
        let animatedRoot = ConversationTurnRail(turns: navigator.snapshot.turns, current: 0,
            hasOlderHistory: false, selected: nil, hover: animatedHover, select: { _ in }, reduceMotionOverride: false)
            .environment(\.conversationReduceMotion, false)
        let animatedWindow = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 420, height: 500),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        animatedWindow.isReleasedWhenClosed = false
        animatedWindow.contentView = NSHostingView(rootView: animatedRoot)
        animatedWindow.orderFront(nil)
        animatedWindow.contentView?.layoutSubtreeIfNeeded(); animatedWindow.displayIfNeeded(); CATransaction.flush()
        let animatedHeight = max(1, animatedWindow.contentView!.bounds.height - 32)
        let animatedPlain = ConversationTurnRailGeometry(count: 200, height: animatedHeight)
        animatedHover.move(y: animatedPlain.y(for: 100), count: 200, height: animatedHeight)
        guard await flushAndWait(animatedWindow.contentView!, until: {
            animatedHover.focus?.index == 100 && animatedHover.previewY != nil
        }) != nil else { throw NavigationError("animated dwell did not open local lens") }
        let animatedLens = ConversationTurnRailGeometry(count: 200, height: animatedHeight, focus: animatedHover.focus)
        for index in animatedLens.expanded {
            animatedHover.move(y: animatedLens.y(for: index), count: 200, height: animatedHeight)
            animatedWindow.contentView?.layoutSubtreeIfNeeded(); animatedWindow.displayIfNeeded(); CATransaction.flush()
            try await Task.sleep(for: .milliseconds(16))
        }
        try await settle()
        animatedWindow.orderOut(nil)
        let intermediatePositions = Set(animationSamples.map { $0.1 }.filter { $0.rounded() != $0 }).count
        guard intermediatePositions >= 2 else {
            throw NavigationError("turn rail never drew intermediate animation values")
        }
        let hoverStages = NavigationRenderMetrics.report
        let hoverCounters = NavigationRenderMetrics.counterReport
        for stage in ["document_configure", "document_reconcile", "markdown_parse", "row_parse", "text_create", "host_create"] {
            guard (NavigationRenderMetrics.stages[stage]?.count ?? 0) == 0 else {
                throw NavigationError("hover triggered transcript work: \(stage)")
            }
        }
        let hoverHosts = ConversationTranscript.retainedHosts(in: scroll)
        guard hoverHosts?.retained == originalHosts?.retained, hoverHosts?.mounted == originalHosts?.mounted,
              ConversationTranscript.readingAnchor(in: scroll)?.entry == originalAnchor?.entry else {
            throw NavigationError("hover mounted or scrolled transcript rows")
        }
        // Hold the real window for visual inspection, without synthesizing
        // pointer events or including the pause in interaction timings.
        if ProcessInfo.processInfo.environment["NAVIGATION_INSPECT_HOVER"] == "1" {
            try await Task.sleep(for: .seconds(30))
        }
        navigator.hover.leave()
        try await Task.sleep(for: .milliseconds(35))
        navigator.hover.move(y: lens.y(for: 100), count: 200, height: railHeight)
        guard navigator.hover.previewY == cardY else { throw NavigationError("brief pointer exit collapsed the lens") }
        navigator.hover.leave()
        try await Task.sleep(for: .milliseconds(120))
        guard navigator.hover.previewY == nil, navigator.hover.focus == nil else { throw NavigationError("hover did not close") }

        // Leaving during dwell must not reopen a card. Session replacement
        // must also cancel both delayed open and pending selection.
        navigator.hover.move(y: plain.y(for: 30), count: 200, height: railHeight)
        navigator.hover.leave()
        try await Task.sleep(for: .milliseconds(170))
        guard navigator.hover.index == nil, navigator.hover.previewY == nil else {
            throw NavigationError("cancelled dwell reopened preview")
        }
        // Verify Reduce Motion in a native host, without touching the user's
        // system preference, and exercise short/long/attachment-only excerpts.
        let reducedHover = ConversationTurnHover()
        let reducedRoot = ConversationTurnRail(turns: navigator.snapshot.turns, current: 0,
            hasOlderHistory: false, selected: nil, hover: reducedHover, select: { _ in })
            .environment(\.conversationReduceMotion, true)
        let reducedWindow = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 420, height: 500),
                                     styleMask: [.titled], backing: .buffered, defer: false)
        reducedWindow.isReleasedWhenClosed = false
        reducedWindow.contentView = NSHostingView(rootView: reducedRoot)
        reducedWindow.orderFront(nil)
        try await settle()
        animationSamples = []
        reducedHover.move(y: 250, count: 200, height: 468)
        try await settle()
        reducedHover.leave()
        try await settle()
        reducedWindow.orderOut(nil)
        guard !animationSamples.isEmpty, animationSamples.allSatisfy({ $0.0 == 0 || $0.0 == 1 }) else {
            throw NavigationError("Reduce Motion interpolated rail highlights")
        }
        ConversationTurnRailProbe.sample = nil
        func cardHeight(_ turn: ConversationTurnSummary) -> CGFloat {
            let card = NSHostingView(rootView: ConversationTurnPreview(turn: turn)
                .frame(width: 340).fixedSize(horizontal: false, vertical: true))
            return card.fittingSize.height
        }
        let shortCard = cardHeight(navigator.snapshot.turns[2])
        let longCard = cardHeight(navigator.snapshot.turns[0])
        guard shortCard > 24, longCard > shortCard, longCard < 136 else {
            throw NavigationError("preview card does not follow its bounded content height")
        }

        let selection = ConversationTurnNavigation()
        selection.update(session: "coalescing", turns: navigator.snapshot.turns, current: 0)
        var revealed: [String] = []
        selection.reveal = { revealed.append($0) }
        selection.select(6); selection.select(100); selection.select(198)
        guard revealed.isEmpty, selection.selectedID == navigator.snapshot.turns[198].id else {
            throw NavigationError("selection did not publish before rendering")
        }
        try await Task.sleep(for: .milliseconds(10))
        guard revealed == [navigator.snapshot.turns[198].id] else { throw NavigationError("rapid selections rendered intermediate rows") }
        selection.select(50)
        selection.hover.move(y: plain.y(for: 50), count: 200, height: railHeight)
        selection.update(session: "replacement", turns: [], current: 0)
        try await Task.sleep(for: .milliseconds(160))
        guard revealed.count == 1, selection.selectedID == nil, selection.hover.previewY == nil else {
            throw NavigationError("pending jump or hover crossed sessions")
        }

        var jumps: [[String: Any]] = []
        for index in [199, 0, 100, 6, 198, 50] {
            NavigationRenderMetrics.stages = [:]
            let expected = navigator.snapshot.turns[index].id
            ConversationReadingMemory.shared.following[targets[0]] = true
            let start = CACurrentMediaTime()
            navigator.select(index)
            let handler = (CACurrentMediaTime() - start) * 1_000
            guard navigator.selectedID == expected else { throw NavigationError("missing immediate selection feedback") }
            host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            let initial = (CACurrentMediaTime() - start) * 1_000
            for _ in 0..<100 {
                if ConversationTranscript.readingAnchor(in: scroll)?.entry == expected && navigator.current == index { break }
                try await Task.sleep(for: .milliseconds(1))
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            }
            let ready = (CACurrentMediaTime() - start) * 1_000
            let stages = NavigationRenderMetrics.report
            try await settle()
            let anchor = ConversationTranscript.readingAnchor(in: scroll)
            let hosts = ConversationTranscript.retainedHosts(in: scroll)
            let passed = anchor?.entry == expected && abs(anchor?.offset ?? 100) <= 1
                && navigator.current == index && ConversationReadingMemory.shared.following[targets[0]] == false
            jumps.append(["turn": index + 1, "expected": expected, "actual": anchor?.entry ?? "",
                          "offset": anchor?.offset ?? -1, "initial_layout_ms": initial,
                          "selection_handler_ms": handler, "target_ready_ms": ready, "render_stages": stages,
                          "mounted": hosts?.mounted ?? 0, "retained": hosts?.retained ?? 0, "passed": passed])
            try writeNavigationArtifact("turn-navigation-detail.json", ["jumps": jumps])
            guard passed else { throw NavigationError("turn jump failed: \(jumps.last!)") }
            guard (hosts?.retained ?? 1000) < 40 else { throw NavigationError("jump retained distant hosts") }
        }
        // Add a live tail while the reader is parked at an earlier turn.
        let before = ConversationTranscript.readingAnchor(in: scroll)!
        let streaming = try NavigationHistory.conversation(turns: 200, salt: targets[0] + ":", streaming: true)
        model.conversation?.reconcile(streaming.snapshot)
        for tick in 0..<20 {
            let event: [String: Any] = ["type": "assistant.delta", "session_id": "navigation-fixture",
                "epoch": "navigation-epoch", "seq": 1, "volatile": true, "offset": tick * 6,
                "payload": ["turnId": 201, "delta": "Token "]]
            _ = model.conversation?.apply(try KimiWire.decodeEvent(from: JSONSerialization.data(withJSONObject: event)))
            try await Task.sleep(for: .milliseconds(16))
        }
        try await settle()
        let after = ConversationTranscript.readingAnchor(in: scroll)
        guard after?.entry == before.entry, abs((after?.offset ?? 100) - before.offset) <= 1 else {
            throw NavigationError("live tail moved navigation anchor")
        }
        let olderPage = try KimiWire.decoder().decode(KimiPage<KimiMessage>.self, from: Data("""
        {"items":[{"id":"older-user","role":"user","created_at":"0000","content":[{"type":"text","text":"Earlier question"}]},
        {"id":"older-answer","role":"assistant","created_at":"0001","content":[{"type":"text","text":"Earlier answer"}]}],"has_more":false}
        """.utf8))
        model.conversation?.prepend(olderPage)
        try await settle()
        guard navigator.snapshot.turns.count == 201, navigator.snapshot.turns[navigator.current].id == before.entry,
              ConversationTranscript.readingAnchor(in: scroll)?.entry == before.entry else {
            throw NavigationError("history prepend changed selected turn")
        }
        _ = try await switchTo(targets[1], host: host)
        try await settle()
        guard navigator.snapshot.session == targets[1], navigator.snapshot.turns.allSatisfy({ !$0.id.contains(targets[0]) }) else {
            throw NavigationError("navigator retained outgoing session")
        }
        model.conversation = nil
        try await settle()
        guard navigator.snapshot.turns.isEmpty else { throw NavigationError("empty conversation retained navigation") }
        return ["jumps": jumps, "streaming_anchor_preserved": true, "history_prepend": true,
                "session_switch": true, "empty_conversation": true, "hover_frames_ms": statistics(hoverFrames),
                "hover_preserves_hosts": true, "hover_dwell_and_exit": true, "rapid_selection_coalescing": true,
                "hover_render_stages": hoverStages, "hover_render_counters": hoverCounters,
                "canvas_intermediate_hover_positions": intermediatePositions, "reduce_motion": true,
                "preview_heights": [shortCard, longCard]]
    }

    /// Does an arriving older page preserve the exact row and intra-row offset?
    /// Use the production prepend and native document, with no remote state.
    func prependAnchor() async throws -> [String: Any] {
        let target = model.scope.sessions[0].id
        try model.warm([target])
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(target, host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("no transcript scroll") }
        func settle() async throws {
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(16))
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            }
        }
        let fromBottom = ProcessInfo.processInfo.environment["NAVIGATION_ANCHOR_FROM_BOTTOM"] == "1"
        if fromBottom {
            for _ in 0..<4 {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)))
                scroll.reflectScrolledClipView(scroll.contentView)
                try await settle()
            }
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: fromBottom ? scroll.contentView.bounds.minY - 1200 : 1800))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
        guard let before = ConversationTranscript.readingAnchor(in: scroll) else { throw NavigationError("missing initial anchor") }
        let records = (0..<20).map { index in
            ["id": "older-\(index)", "role": index % 2 == 0 ? "user" : "assistant", "created_at": String(format: "%04d", index),
             "content": [["type": "text", "text": "更早的消息 \(index)。保留当前正在阅读的内容和位置。"]]] as [String: Any]
        }
        let page = try KimiWire.decoder().decode(KimiPage<KimiMessage>.self, from: JSONSerialization.data(withJSONObject: ["items": records, "has_more": false]))
        ConversationReadingMemory.shared.following[target] = false
        model.conversation?.prepend(page)
        try await settle()
        guard let after = ConversationTranscript.readingAnchor(in: scroll) else { throw NavigationError("missing final anchor") }
        let passed = before.entry == after.entry && abs(before.offset - after.offset) <= 1
        let report: [String: Any] = ["before_entry": before.entry, "before_offset": before.offset,
            "after_entry": after.entry, "after_offset": after.offset, "preserved": passed,
            "message_count": model.conversation?.messages.count ?? 0, "added_messages": records.count]
        try writeNavigationArtifact("anchor-detail.json", report)
        guard passed else { throw NavigationError("prepend moved reading anchor: \(before) -> \(after)") }
        return report
    }
    #endif

    #if TRANSCRIPT_CHECKS
    /// Check actual native text selection and reading memory across layout and session changes.
    func readingInteractions(searchOnly: Bool = false) async throws -> [String: Any] {
        let targets = try warmedTargets()
        guard let host = model.host else { throw NavigationError("missing host") }
        _ = try await switchTo(targets[0], host: host)
        guard let scroll = findScrollView(host) else { throw NavigationError("missing scroll") }
        func settle() async throws {
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(16))
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
            }
        }
        var report: [String: Any] = [:]
        var failures: [String] = []
        func record(_ name: String, _ value: [String: Any]) throws {
            report[name] = value
            try writeNavigationArtifact("interaction-detail.json", report)
        }
        for query in ["fixture-195", "第 6 轮结果", "中文换行"] {
            guard let hit = ConversationSearch().hits(in: model.conversation!.displayMessages, query: query, running: false).hits.first else {
                throw NavigationError("fixture query has no hit: \(query)")
            }
            NotificationCenter.default.post(name: .init("PerchRevealConversationHit"), object: ConversationFindTarget(session: targets[0], hit: hit, query: query))
            try await settle()
            var stack = [scroll as NSView], selected: [String] = [], rows: [String] = []
            while let view = stack.popLast() {
                if let id = view.identifier?.rawValue { rows.append(id) }
                if let text = view as? ReplyTextView, text.selectedRange().length > 0 {
                    selected.append((text.string as NSString).substring(with: text.selectedRange()))
                }
                stack.append(contentsOf: view.subviews)
            }
            try record(query, ["selected": selected, "entry": hit.entryID, "mounted_rows": rows])
            if !selected.contains(query) { failures.append("search: " + query) }
        }
        if searchOnly {
            try record("failures", ["checks": failures])
            guard failures.isEmpty else { throw NavigationError("search failures: \(failures)") }
            return report
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 1800))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle()
        guard let before = ConversationTranscript.readingAnchor(in: scroll) else { throw NavigationError("missing anchor") }
        ConversationReadingMemory.shared.following[targets[0]] = false
        model.narrow = true
        try await settle()
        guard let narrow = ConversationTranscript.readingAnchor(in: scroll) else { throw NavigationError("missing resized anchor") }
        try record("resize", ["before_entry": before.entry, "after_entry": narrow.entry,
                              "before_offset": before.offset, "after_offset": narrow.offset])
        if before.entry != narrow.entry || abs(before.offset - narrow.offset) > 1 { failures.append("resize anchor") }
        ConversationReadingMemory.shared.following[targets[0]] = false
        _ = try await switchTo(targets[1], host: host)
        try await settle()
        _ = try await switchTo(targets[0], host: host)
        try await settle()
        guard let restored = ConversationTranscript.readingAnchor(in: scroll) else { throw NavigationError("missing restored anchor") }
        try record("session_return", ["before_entry": narrow.entry, "after_entry": restored.entry,
                                      "before_offset": narrow.offset, "after_offset": restored.offset])
        if narrow.entry != restored.entry || abs(narrow.offset - restored.offset) > 1 { failures.append("session return anchor") }
        // Verify the hosted native text, not just the provider snapshot/marker.
        let oldReply = "远端任务不受本地测试影响"
        guard let hit = ConversationSearch().hits(in: model.conversation!.displayMessages, query: oldReply, running: false).hits.last else {
            throw NavigationError("missing same-ID replacement target")
        }
        NotificationCenter.default.post(name: .init("PerchRevealConversationHit"), object: ConversationFindTarget(session: targets[0], hit: hit, query: oldReply))
        try await settle()
        func row(in view: NSView) -> NSView? {
            if view.identifier?.rawValue == hit.entryID { return view }
            return view.subviews.lazy.compactMap { row(in: $0) }.first
        }
        func contains(_ text: String, in view: NSView) -> Bool {
            if let reply = view as? ReplyTextView, reply.string.contains(text) { return true }
            return view.subviews.contains { contains(text, in: $0) }
        }
        guard let oldHost = row(in: scroll), contains(oldReply, in: oldHost) else { throw NavigationError("replacement target is not mounted") }
        let revisedReply = "同 ID 正文替换已到达原生行 · hosted replacement verified"
        let revised = try NavigationHistory.conversation(turns: 200, salt: targets[0] + ":", revisedReply: revisedReply)
        model.conversation?.reconcile(revised.snapshot)
        try await settle()
        guard let newHost = row(in: scroll), newHost === oldHost,
              contains(revisedReply, in: newHost), !contains(oldReply, in: newHost) else {
            throw NavigationError("same-ID update failed to replace mounted text or unnecessarily replaced its row host")
        }
        try record("same_id_native_text", ["updated": true, "host_reused": true])
        // Retained rows must follow content edits and wrapping widths, including
        // same-ID user messages whose native host remains mounted.
        let promptQuery = "第 1 轮："
        guard let promptHit = ConversationSearch().hits(in: model.conversation!.displayMessages, query: promptQuery, running: false).hits.first else {
            throw NavigationError("missing user bubble target")
        }
        NotificationCenter.default.post(name: .init("PerchRevealConversationHit"), object: ConversationFindTarget(session: targets[0], hit: promptHit, query: promptQuery))
        try await settle()
        func promptRow(in view: NSView) -> NSView? {
            if view.identifier?.rawValue == promptHit.entryID { return view }
            return view.subviews.lazy.compactMap { promptRow(in: $0) }.first
        }
        guard let promptHost = promptRow(in: scroll) else { throw NavigationError("user bubble is not mounted") }
        let shortHeight = promptHost.frame.height
        let longPrompt = Array(repeating: "更新后的问题包含中文、English wrapping and Unicode 👩🏽‍💻，需要保持完整内容。", count: 20).joined(separator: " ")
        func replacePrompt(_ value: String) throws {
            let updated = try NavigationHistory.conversation(turns: 200, salt: targets[0] + ":", revisedReply: revisedReply, revisedPrompt: value)
            model.conversation?.reconcile(updated.snapshot)
        }
        try replacePrompt(longPrompt)
        try await settle()
        let narrowHeight = promptHost.frame.height
        guard promptRow(in: scroll) === promptHost, contains(longPrompt, in: promptHost), narrowHeight > shortHeight + 100 else {
            throw NavigationError("User bubble retained short-content geometry")
        }
        model.narrow = false
        try await settle()
        let wideHeight = promptHost.frame.height
        guard wideHeight < narrowHeight - 20, contains(longPrompt, in: promptHost) else {
            throw NavigationError("User bubble retained narrow-width geometry")
        }
        try replacePrompt("更新后的短问题")
        try await settle()
        guard promptRow(in: scroll) === promptHost, contains("更新后的短问题", in: promptHost), promptHost.frame.height < wideHeight - 100 else {
            throw NavigationError("User bubble retained long-content geometry")
        }
        // Same-ID edits can enter and leave the native prose path without keeping
        // stale text or a duplicate mounted row. A renderer switch replaces the
        // root view: the direct native user root cannot adopt SwiftUI content.
        func promptRowCount(in view: NSView) -> Int {
            (view.identifier?.rawValue == promptHit.entryID ? 1 : 0) + view.subviews.reduce(0) { $0 + promptRowCount(in: $1) }
        }
        try replacePrompt("```swift\nlet fallbackMarker = 1\n```")
        try await settle()
        guard let markdownHost = promptRow(in: scroll), contains("fallbackMarker", in: markdownHost),
              promptRowCount(in: scroll) == 1 else { throw NavigationError("Native user failed to switch to complex Markdown") }
        try replacePrompt("恢复普通文本 native-again")
        try await settle()
        guard let plainHost = promptRow(in: scroll), contains("native-again", in: plainHost),
              !contains("fallbackMarker", in: plainHost),
              promptRowCount(in: scroll) == 1 else { throw NavigationError("User row kept obsolete complex content") }
        try record("user_bubble_resize", ["same_host": true, "short_height": shortHeight,
                                        "long_narrow_height": narrowHeight, "long_wide_height": wideHeight,
                                        "replacement_short_height": plainHost.frame.height])

        try record("failures", ["checks": failures])
        guard failures.isEmpty else { throw NavigationError("interaction failures: \(failures)") }
        return report
    }
    #endif

    /// Workbench → archive → task group → conversation round trips, plus search
    /// keystrokes issued *while* the transcript is being scrolled. The second part
    /// answers whether input still lands during scrolling, which a scroll-only or
    /// switch-only measurement cannot show.
    func roundTrips() async throws -> [String: Any] {
        guard let host = model.host else { throw NavigationError("missing host") }
        let initialRSS = residentMB()
        // Each cycle must enter a *different* session. Re-selecting the same one
        // leaves the marker already matching, which would time one flush pass
        // instead of an actual switch.
        let targets = try warmedTargets()
        let target = targets[0]

        func applyScope(_ change: () -> Void) async throws -> Double {
            let start = CACurrentMediaTime()
            change()
            let token = model.scopeToken
            guard await flushAndWait(host, until: { self.model.marker.listToken == token }) != nil
            else { throw NavigationError("scope change did not reach the list") }
            return (CACurrentMediaTime() - start) * 1_000
        }

        var archive: [Double] = [], group: [Double] = [], back: [Double] = [], toSession: [Double] = []
        // One untimed warm-up cycle so first-run allocation is not counted.
        _ = try await applyScope { self.model.showArchived = true }
        _ = try await applyScope { self.model.showArchived = false }
        for cycle in 0..<20 {
            archive.append(try await applyScope { self.model.showArchived = true })
            group.append(try await applyScope { self.model.showArchived = false; self.model.inGroup = true })
            back.append(try await applyScope { self.model.inGroup = false })
            let entering = targets[cycle % targets.count]
            toSession.append(try await switchTo(entering, host: host).1)
        }

        // Input during scroll: drive the transcript and type between scroll steps,
        // then require the list to reflect each keystroke.
        _ = try await switchTo(target, host: host)
        var keystrokes: [Double] = []
        var idleKeystrokes: [Double] = []
        var idleStages: [[String: Any]] = [], scrollingStages: [[String: Any]] = []
        var dropped = 0
        let terms = ["项", "项目", "项目 1", "项目", "项", ""]
        // Same list and search sequence without pending transcript movement.
        // This distinguishes list updates from the work overlapped by scrolling.
        host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
        for index in 0..<60 {
            NavigationRenderMetrics.stages = [:]
            idleKeystrokes.append(try await applyScope { self.model.search = terms[index % terms.count] })
            idleStages.append(NavigationRenderMetrics.report)
        }
        if let scroll = findScrollView(host) {
            let document = scroll.documentView?.bounds.height ?? 0
            let visible = scroll.contentView.bounds.height
            for index in 0..<60 where document > visible + 10 {
                NavigationRenderMetrics.stages = [:]
                let offset = (document - visible) * Double(index % 20) / 19
                scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
                scroll.reflectScrolledClipView(scroll.contentView)
                NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
                let term = terms[index % terms.count]
                let start = CACurrentMediaTime()
                model.search = term
                let token = model.scopeToken
                if await flushAndWait(host, until: { self.model.marker.listToken == token }) != nil {
                    keystrokes.append((CACurrentMediaTime() - start) * 1_000)
                } else {
                    dropped += 1
                }
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                scrollingStages.append(NavigationRenderMetrics.report)
            }
        }
        model.search = ""
        _ = await flushAndWait(host, until: { true })
        guard !keystrokes.isEmpty else { throw NavigationError("no keystrokes were measured") }
        guard dropped == 0 else { throw NavigationError("search updates did not reach the list: \(dropped)") }

        return [
            "to_archive_ms": statistics(archive), "to_task_group_ms": statistics(group),
            "back_to_workbench_ms": statistics(back), "to_conversation_ms": statistics(toSession),
            "search_during_scroll_ms": statistics(keystrokes),
            "search_without_scroll_ms": statistics(idleKeystrokes),
            "search_without_scroll_render_stages": idleStages,
            "search_during_scroll_render_stages": scrollingStages,
            "resident_mb_before": initialRSS, "resident_mb_after": residentMB(),
            "dropped_keystrokes": dropped, "cycles": archive.count,
            "note": "scope changes are timed until the list itself re-renders; search keystrokes are issued between scroll steps, so a dropped keystroke means input did not reach the list while scrolling"
        ]
    }

    /// Alternates cache-hit switching, search keystrokes and scrolling for a fixed
    /// wall-clock duration, sampling resident memory and live view/host counts so
    /// growth is visible rather than assumed.
    func soak(seconds: Double) async throws -> [String: Any] {
        guard let host = model.host else { throw NavigationError("missing host") }
        let ids = try warmedTargets()
        var switches = 0, scrollSteps = 0, searches = 0
        var switchMs: [Double] = [], scrollMs: [Double] = []
        var samples: [[String: Double]] = []
        let idleRSS = residentBytes()
        let start = CACurrentMediaTime()
        var nextSample = start
        while CACurrentMediaTime() - start < seconds {
            for id in ids {
                switchMs.append(try await switchTo(id, host: host).1)
                switches += 1
                if let scroll = findScrollView(host) {
                    let document = scroll.documentView?.bounds.height ?? 0
                    let visible = scroll.contentView.bounds.height
                    for step in 0..<12 where document > visible + 10 {
                        let offset = (document - visible) * Double(step) / 11
                        let stepStart = CACurrentMediaTime()
                        scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
                        scroll.reflectScrolledClipView(scroll.contentView)
                        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
                        await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
                        host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                        scrollMs.append((CACurrentMediaTime() - stepStart) * 1_000)
                        scrollSteps += 1
                    }
                }
                if CACurrentMediaTime() >= nextSample {
                    // Keep bounded two-minute checks observable as well as overnight runs.
                    nextSample = CACurrentMediaTime() + 10
                    var sample: [String: Double] = [
                        "elapsed_s": CACurrentMediaTime() - start,
                        "resident_mb": Double(residentBytes()) / 1_048_576,
                        "views": Double(countViews(host)),
                        "switches": Double(switches), "scroll_steps": Double(scrollSteps)
                    ]
                    #if TRANSCRIPT_CHECKS
                    if let counts = ConversationTranscript.retainedHosts(in: host) {
                        sample["retained_hosts"] = Double(counts.retained)
                        sample["mounted_hosts"] = Double(counts.mounted)
                        sample["retired_hosts"] = Double(counts.retired)
                    }
                    #endif
                    samples.append(sample)
                    try writeNavigationArtifact("progress.json", ["status": "running", "samples": samples,
                        "history_turns": model.historyTurnCount, "switches": switches, "scroll_steps": scrollSteps])
                }
                if CACurrentMediaTime() - start >= seconds { break }
            }
            model.search = searches % 2 == 0 ? "项目" : ""
            searches += 1
            _ = await flushAndWait(host, until: { true })
        }
        model.search = ""
        var result: [String: Any] = [
            "duration_s": CACurrentMediaTime() - start,
            "switches": switches, "scroll_steps": scrollSteps, "search_keystrokes": searches,
            "switch_ms": statistics(switchMs), "scroll_step_ms": statistics(scrollMs),
            "idle_resident_mb": Double(idleRSS) / 1_048_576,
            "final_resident_mb": Double(residentBytes()) / 1_048_576,
            "samples": samples,
            "note": "unattended soak on the isolated fixture; no remote agent, no production app state"
        ]
        #if TRANSCRIPT_CHECKS
        try await Task.sleep(for: .milliseconds(500))
        result["retired_hosts_after_settle"] = ConversationTranscript.retainedHosts(in: host)?.retired
        result["settled_resident_mb"] = residentMB()
        #endif
        return result
    }

    /// Compares an idle window with a sustained-streaming window on the same view,
    /// so CPU is attributable to streaming rather than to the fixture's own driver.
    func resourceComparison(seconds: Double) async throws -> [String: Any] {
        guard let host = model.host else { throw NavigationError("missing host") }
        let target = model.scope.sessions[0].id
        try model.warm([target])
        _ = try await switchTo(target, host: host)
        // Let the first layout settle so it belongs to neither window.
        try? await Task.sleep(for: .seconds(3))

        let idleBefore = processTime(), idleRSS = residentMB()
        let idleStart = CACurrentMediaTime()
        while CACurrentMediaTime() - idleStart < seconds { try? await Task.sleep(for: .milliseconds(100)) }
        let idleSeconds = CACurrentMediaTime() - idleStart
        let idleCPU = processTime() - idleBefore
        let idleAfterRSS = residentMB()

        var conversation = try model.streamingBase()
        let events = model.streamEvents
        var applied = 0
        let streamBefore = processTime(), streamRSS = residentMB()
        let streamStart = CACurrentMediaTime()
        while CACurrentMediaTime() - streamStart < seconds {
            for data in events {
                let event = try KimiWire.decoder().decode(KimiEvent.self, from: data)
                _ = conversation.apply(event)
                model.conversation = conversation
                await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
                host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                applied += 1
                if CACurrentMediaTime() - streamStart >= seconds { break }
            }
            conversation = try model.streamingBase()
        }
        let streamSeconds = CACurrentMediaTime() - streamStart
        let streamCPU = processTime() - streamBefore
        let streamAfterRSS = residentMB()
        try model.select(target)
        _ = await flushAndWait(host, until: { true })

        return [
            "idle": ["seconds": idleSeconds, "cpu_seconds": idleCPU,
                     "cpu_percent_of_one_core": idleCPU / idleSeconds * 100,
                     "resident_mb_start": idleRSS, "resident_mb_end": idleAfterRSS],
            "streaming": ["seconds": streamSeconds, "cpu_seconds": streamCPU,
                          "cpu_percent_of_one_core": streamCPU / streamSeconds * 100,
                          "resident_mb_start": streamRSS, "resident_mb_end": streamAfterRSS,
                          "events_applied": applied, "events_per_second": Double(applied) / streamSeconds],
            "note": "idle keeps the same laid-out transcript on screen with no input; streaming applies real JSON events through the production transcript and forces layout/display each event. CPU is process user+system time from getrusage, including the fixture's own driver loop, so it is an upper bound rather than the app's steady-state cost."
        ]
    }

    private func processTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
             + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
    }
    private func residentMB() -> Double { Double(residentBytes()) / 1_048_576 }

    private func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.resident_size : 0
    }
    private func countViews(_ view: NSView) -> Int {
        1 + view.subviews.reduce(0) { $0 + countViews($1) }
    }

    private func findRow(_ id: String, in root: NSView) -> NSView? {
        if root.identifier?.rawValue == id { return root }
        for subview in root.subviews {
            if let found = findRow(id, in: subview) { return found }
        }
        return nil
    }

    private func findScrollView(_ view: NSView) -> NSScrollView? {
        // The sidebar's own scroll view comes first in the hierarchy; take the widest.
        var found: [NSScrollView] = []
        var stack = [view]
        while let next = stack.popLast() {
            if let scroll = next as? NSScrollView { found.append(scroll) }
            stack.append(contentsOf: next.subviews)
        }
        return found.max { $0.bounds.width < $1.bounds.width }
    }
}

struct NavigationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct NavigationHost: NSViewRepresentable {
    let model: NavigationModel
    func makeNSView(context: Context) -> NSHostingView<NavigationRoot> {
        let host = NSHostingView(rootView: NavigationRoot(model: model))
        model.host = host
        return host
    }
    func updateNSView(_ view: NSHostingView<NavigationRoot>, context: Context) {}
}

@main
struct NavigationPreviewApp: App {
    @NSApplicationDelegateAdaptor(NavigationDelegate.self) private var delegate
    @StateObject private var model = NavigationModel()
    @State private var status = "点击响应与滚动长帧验收 fixture"
    var body: some Scene {
        WindowGroup(Bundle.main.object(forInfoDictionaryKey: "PerchLongOutputDemo") as? Bool == true ? "Perch · 长输出试用" : "导航与滚动验收") {
            if FeelBench.requested {
                FeelBenchView()
            } else if ProcessInfo.processInfo.environment["NAVIGATION_JOINT"] == "1" {
                JointInteractionPreview()
            } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(status).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                NavigationHost(model: model).frame(width: 1180, height: 600)
            }.padding(16).frame(minWidth: 1212, minHeight: 700)
                .task { await run() }
            }
        }.defaultSize(width: 1240, height: 800)
    }
    private func run() async {
        let demo = Bundle.main.object(forInfoDictionaryKey: "PerchLongOutputDemo") as? Bool == true
        guard let mode = ProcessInfo.processInfo.environment["NAVIGATION_AUTORUN"] ?? (demo ? "disclosure" : nil) else { return }
        while model.host?.window?.isVisible != true { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(3))
        let runner = NavigationRunner(model: model)
        do {
            var report: [String: Any] = [
                "mode": mode, "sessions": model.all.count,
                // Without this a report cannot be told apart from one taken on a
                // different history, and two runs share the same filename shape.
                "history_turns": model.historyTurnCount,
                "history_source": model.historySource,
                "recreates_timeline": ProcessInfo.processInfo.environment["NAVIGATION_RECREATE"] == "1",
                "commit": Bundle.main.object(forInfoDictionaryKey: "PerchSourceCommit") as? String ?? "unknown",
                "macos": ProcessInfo.processInfo.operatingSystemVersionString,
                "timestamp": ISO8601DateFormatter().string(from: Date())
            ]
            if let buildURL = Bundle.main.url(forResource: "build", withExtension: "json") {
                report["build"] = try JSONSerialization.jsonObject(with: Data(contentsOf: buildURL))
            }
            try writeNavigationArtifact("started.json", report.merging(["status": "running"]) { _, b in b })
            if mode == "claude" {
                report["history_source"] = "claude-synthetic"; report["history_turns"] = 4
                report.merge(try await runner.claudeNavigation()) { a, _ in a }
            }
            else if mode == "tool-card" { report.merge(try await runner.toolCardContracts()) { a, _ in a } }
            else if mode == "user-rows" {
                report.merge(try await runner.nativeUserRows()) { a, _ in a }
                report.merge(try await runner.nativeUserControllerContracts()) { a, _ in a }
            }
            else if mode == "assistant-rows" {
                report.merge(try await runner.nativeUserRows(assistant: true)) { a, _ in a }
                report.merge(try await runner.nativeAssistantContracts()) { a, _ in a }
            }
            else if mode == "streaming-rendering" {
                report.merge(try await runner.nativeAssistantContracts()) { a, _ in a }
                report.merge(try runner.streamingRenderingPerformance()) { a, _ in a }
            }
            else if mode == "paragraphs" { report.merge(try await runner.paragraphExperiment()) { a, _ in a } }
            else if mode == "disclosure" { report.merge(try await runner.disclosures()) { a, _ in a } }
            else if mode == "disclosure-animation" { report.merge(try await runner.disclosureAnimation()) { a, _ in a } }
            else if mode == "reading" { report.merge(try await runner.readingCoverage()) { a, _ in a } }
            else if mode == "image" { report.merge(try await runner.imageDecoding()) { a, _ in a } }
            else if mode == "turns" { report.merge(try await runner.turnNavigation()) { a, _ in a } }
            else if mode == "search" { report.merge(try await runner.readingInteractions(searchOnly: true)) { a, _ in a } }
            else if mode == "interactions" { report.merge(try await runner.readingInteractions()) { a, _ in a } }
            else if mode == "anchor" { report.merge(try await runner.prependAnchor()) { a, _ in a } }
            else if mode == "process-fold" { report.merge(try await runner.processFoldContracts()) { a, _ in a } }
            else if mode == "fast-scroll" { report.merge(try await runner.fastScroll()) { a, _ in a } }
            else if mode == "scroll" { report.merge(try await runner.scrollFrames()) { a, _ in a } }
            else if mode == "soak" {
                let seconds = Double(ProcessInfo.processInfo.environment["NAVIGATION_SOAK_SECONDS"] ?? "1260") ?? 1_260
                report.merge(try await runner.soak(seconds: seconds)) { a, _ in a }
            }
            else if mode == "roundtrip" { report.merge(try await runner.roundTrips()) { a, _ in a } }
            else if mode == "resource" {
                let seconds = Double(ProcessInfo.processInfo.environment["NAVIGATION_WINDOW_SECONDS"] ?? "120") ?? 120
                report.merge(try await runner.resourceComparison(seconds: seconds)) { a, _ in a }
            }
            else { report.merge(try await runner.clickLatency()) { a, _ in a } }
            if demo { status = "长输出试用：在正文内滚动、选择复制或点击“查找完整内容”；收起后保留对话位置。"; return }
            report["status"] = "passed"
            let file = "\(mode)-\(model.all.count)-\(Int(Date().timeIntervalSince1970)).json"
            try writeNavigationArtifact(file, report)
            try writeNavigationArtifact("result.json", report)
            status = "完成：\(file)"
        } catch {
            status = "失败：\(error.localizedDescription)"
            try? writeNavigationArtifact("result.json", ["status": "failed", "mode": mode,
                "error": error.localizedDescription, "history_turns": model.historyTurnCount])
            FileHandle.standardError.write(Data((status + "\n").utf8))
            if ProcessInfo.processInfo.environment["NAVIGATION_AUTOQUIT"] != nil { exit(1) }
            return
        }
        FileHandle.standardError.write(Data((status + "\n").utf8))
        if ProcessInfo.processInfo.environment["NAVIGATION_AUTOQUIT"] != nil { NSApp.terminate(nil) }
    }
}

final class NavigationDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if VirtualDisplayProbe.requested {
            if ProcessInfo.processInfo.environment["NAVIGATION_AUTORUN"] == nil { VirtualDisplayProbe.shared.start(); return }
            VirtualDisplayProbe.shared.host()
        }
        if FrameSampler.requested { FrameSampler.shared.start() }
        let memory = ConversationReadingMemory()
        for index in 0..<300 {
            let session = "fixture:\(index)"
            memory.visit(session)
            memory.savePosition(.init(entry: "row", index: 3, offset: 12), for: session)
            memory.following[session] = false
            memory.expansions[session + ":tool:details"] = true
            memory.saveHeights(["row": 40], for: session)
        }
        precondition(memory.positions.count == 256 && memory.measuredHeights.count == 16)
        precondition(memory.positions["fixture:0"] == nil && memory.expansions["fixture:0:tool:details"] == nil)
        precondition(memory.positions["fixture:299"]?.offset == 12)
        memory.remove("fixture:299")
        memory.savePosition(.init(entry: "late", index: 0, offset: 0), for: "fixture:299")
        memory.saveHeights(["late": 20], for: "fixture:299")
        precondition(memory.positions["fixture:299"] == nil && memory.measuredHeights["fixture:299"] == nil)
        precondition(memory.expansions["fixture:299:tool:details"] == nil)

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}


extension NavigationRunner {
    /// Exercise the production disclosure binding and measure layout/display submission.
    /// Mouse delivery and GPU presentation are outside this fixture.
    func disclosures() async throws -> [String: Any] {
        ConversationDisclosureFixture.enabled = true
        defer {
            ConversationDisclosureFixture.enabled = false
            ConversationDisclosureFixture.bindings.removeAll()
            ConversationDisclosureFixture.fullBindings.removeAll()
        }
        guard let host = model.host else { throw NavigationError("missing host") }
        var targetRowID = ""
        func binding(for kind: String) -> Binding<Bool>? {
            ConversationDisclosureFixture.bindings.sorted { $0.key.count > $1.key.count }.first { key, _ in
                key.hasPrefix("disclosure-" + kind + ":") &&
                    (kind == "Bash" ? key.contains(":tool:bash:") : key.hasSuffix(":thought"))
            }?.value
        }
        func rows() -> [NSView] {
            var pending = [host], result: [NSView] = []
            while let view = pending.popLast() {
                if view.identifier?.rawValue == targetRowID { result.append(view) }
                pending.append(contentsOf: view.subviews)
            }
            return result.sorted { $0.frame.minY < $1.frame.minY }
        }
        var revealTrace: [[String: Any]] = []
        func recordReveal(_ stage: String) throws {
            let scroll = findScrollView(host)
            let document = ConversationTranscript.document(in: host)
            let anchor = ConversationTranscript.readingAnchor(in: host)
            revealTrace.append(["stage": stage, "session": model.selected, "target": targetRowID,
                "navigator_session": ConversationTranscript.navigator(in: host)?.snapshot.session ?? "none",
                "origin": scroll?.contentView.bounds.minY ?? -1,
                "document_height": document?.bounds.height ?? -1,
                "scroll_height": scroll?.documentView?.bounds.height ?? -1,
                "rows": document?.subviews.compactMap { $0.identifier?.rawValue } ?? [],
                "target_y": rows().first?.frame.minY ?? -1,
                "anchor": anchor?.entry ?? "none", "anchor_offset": anchor?.offset ?? -1])
            try writeNavigationArtifact("disclosure-reveal.json", ["samples": revealTrace])
        }
        let demo = Bundle.main.object(forInfoDictionaryKey: "PerchLongOutputDemo") as? Bool == true
        let withContext = demo || ProcessInfo.processInfo.environment["NAVIGATION_DISCLOSURE_CONTEXT"] == "1"
        let full = demo || ProcessInfo.processInfo.environment["NAVIGATION_FULL_DISCLOSURE"] == "1"
        let viewport = ProcessInfo.processInfo.environment["NAVIGATION_LONG_OUTPUT_VARIANT"] != "inline"
        let lineCount = Int(ProcessInfo.processInfo.environment["NAVIGATION_OUTPUT_LINES"] ?? "2400")!
        let wrappedLine = ProcessInfo.processInfo.environment["NAVIGATION_OUTPUT_SHAPE"] == "wrapped-line"
        var samples: [[String: Any]] = []
        for kind in ["Bash", "Thoughts"] {
            let session = "disclosure-" + kind
            ConversationReadingMemory.shared.remove(session)
            ConversationDisclosureFixture.bindings.removeAll()
            ConversationDisclosureFixture.fullBindings.removeAll()
            let payload = (0..<lineCount).map { "Line \($0): 检查中文和 English 输出，保留完整内容用于选择复制。" }.joined(separator: wrappedLine ? "\\n" : "\n")
            let content: [[String: Any]] = kind == "Bash"
                ? [["type": "tool_use", "tool_call_id": "bash", "tool_name": "Bash", "input": ["command": "swift run"]]]
                : [["type": "thinking", "thinking": payload]]
            var messages: [[String: Any]] = [
                ["id": "disclosure-body", "role": "assistant", "created_at": "", "content": content]
            ]
            if kind == "Bash" {
                messages.append(["id": "disclosure-result", "role": "tool", "created_at": "", "content": [
                    ["type": "tool_result", "tool_call_id": "bash", "is_error": true, "output": payload]
                ]])
            }
            messages.append(["id": "disclosure-answer", "role": "assistant", "created_at": "",
                             "content": [["type": "text", "text": "Following reply remains readable."]]])
            if withContext {
                messages.insert(["id": "disclosure-prefix", "role": "user", "created_at": "",
                    "content": [["type": "text", "text": Array(repeating: "Earlier conversation remains above the clicked row.", count: 45).joined(separator: "\n")]]], at: 0)
                // Long user prompts collapse by default. Use reply prose here
                // so the tested header really stays away from the document's
                // bottom boundary when its process content collapses.
                messages.append(["id": "disclosure-tail", "role": "assistant", "created_at": "",
                    "content": [["type": "text", "text": Array(repeating: "Later conversation keeps the viewport away from the document boundary.", count: 45).joined(separator: "\n")]]])
            }
            let snapshot: [String: Any] = ["as_of_seq": 1, "epoch": "fixture",
                "session": ["id": session, "title": session, "updated_at": "", "busy": false,
                            "metadata": ["cwd": "/fixture"], "agent_config": ["model": "fixture"]],
                "messages": ["items": messages, "has_more": false], "pending_approvals": [], "pending_questions": []]
            model.selected = session
            model.conversation = KimiConversation(try KimiWire.decoder().decode(KimiSnapshot.self,
                from: JSONSerialization.data(withJSONObject: snapshot)))
            targetRowID = ConversationProjection().update(model.conversation!.displayMessages, isRunning: false).entries.first {
                $0.messages.flatMap(\.content).contains { $0.type == "tool_use" || $0.type == "thinking" }
            }!.id
            if withContext {
                guard await flushAndWait(host, until: {
                    self.model.marker.contentToken == NavigationModel.token(self.model.conversation)
                        && ConversationTranscript.navigator(in: host)?.snapshot.session == session
                }) != nil else {
                    throw NavigationError("context transcript navigator did not mount")
                }
                try recordReveal("before reveal")
                ConversationTranscript.navigator(in: host)?.reveal?(targetRowID)
                try recordReveal("after reveal")
            }
            guard await flushAndWait(host, until: { binding(for: kind) != nil }) != nil,
                  let scroll = findScrollView(host) else { throw NavigationError("missing \(kind) disclosure") }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: withContext ? max(0, scroll.contentView.bounds.minY - 80) : 0))
            try await Task.sleep(for: .milliseconds(350))
            // A returned error folds away with its stage: expand the enclosing
            // activity stage first so the tool card mounts and can be toggled.
            if kind == "Bash", let stage = ConversationDisclosureFixture.bindings
                .filter({ $0.key.hasPrefix("disclosure-Bash:activity:") && !$0.key.contains(":tool:bash:tool:") })
                .sorted(by: { $0.key.count < $1.key.count }).first?.value {
                stage.wrappedValue = true
                guard await flushAndWait(host, until: {
                    ConversationDisclosureFixture.bindings.keys.contains {
                        $0.hasPrefix("disclosure-Bash:activity:") && $0.contains(":tool:bash:tool:")
                    }
                }) != nil else { throw NavigationError("Bash tool card did not mount inside the expanded stage") }
                // The failed card is already mounted outside the collapsed
                // stage. Wait for the enclosing stage's 250 ms transition
                // before measuring the baseline for a separate tool toggle.
                try await Task.sleep(for: .milliseconds(350))
                host.layoutSubtreeIfNeeded()
            }
            var fullSource: String? = kind == "Thoughts" ? payload : nil
            if full && kind == "Bash" {
                binding(for: kind)!.wrappedValue = true
                guard await flushAndWait(host, until: { !ConversationDisclosureFixture.fullBindings.isEmpty }) != nil else {
                    throw NavigationError("full-content control did not mount")
                }
                fullSource = ConversationDisclosureFixture.fullBindings.keys.max { $0.count < $1.count }
                try await Task.sleep(for: .milliseconds(350))
            }
            if demo, let fullSource {
                ConversationDisclosureFixture.fullBindings[fullSource]!.wrappedValue = true
                guard await flushAndWait(host, until: { rows().first?.frame.height ?? 3_000 < 3_000 }) != nil else {
                    throw NavigationError("Demo viewport did not mount")
                }
                ConversationTranscript.navigator(in: host)?.reveal?(targetRowID)
                return ["demo": true]
            }
            // Thinking now starts expanded. This fixture measures repeated
            // collapse/expand transitions from a deliberately collapsed
            // baseline, independent of the production opening preference.
            if !full || kind == "Thoughts" {
                binding(for: kind)!.wrappedValue = false
                try await Task.sleep(for: .milliseconds(350))
                host.layoutSubtreeIfNeeded()
            }
            try recordReveal("before toggle")
            guard let collapsed = rows().first?.frame.height, collapsed > 0 else {
                throw NavigationError("Disclosure target was not mounted before toggling")
            }
            for iteration in 0..<6 {
                let outputControl = full && kind == "Bash" ? fullSource.flatMap({ ConversationDisclosureFixture.fullBindings[$0] }) : nil
                guard let control = outputControl ?? binding(for: kind) else { throw NavigationError("lost disclosure") }
                NavigationRenderMetrics.stages = [:]
                let headerY = rows().first?.convert(.zero, to: host).y ?? 0
                let start = CACurrentMediaTime()
                control.wrappedValue.toggle()
                var heights: [CGFloat] = [], gaps: [Double] = [], contentHeights: [CGFloat] = [], scrollOffsets: [CGFloat] = [], headerOffsets: [CGFloat] = []
                var geometry: [[String: CGFloat]] = []
                var previous = start, lastChange = start
                // Sample through the 250 ms transition and until the height has held
                // for 300 ms. A fixed half-second window failed on CI when the first
                // expansion stalled the main thread past it: one sample, still at the
                // collapsed height, read as a broken disclosure (2026-11-26).
                var now = start
                repeat {
                    try await Task.sleep(for: .milliseconds(8))
                    host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                    now = CACurrentMediaTime()
                    gaps.append((now - previous) * 1_000); previous = now
                    let height = rows().first?.frame.height ?? 0
                    if heights.last != height { lastChange = now }
                    heights.append(height)
                    contentHeights.append(rows().first?.subviews.first?.frame.height ?? 0)
                    scrollOffsets.append(scroll.contentView.bounds.minY)
                    headerOffsets.append((rows().first?.convert(.zero, to: host).y ?? 0) - headerY)
                    if let document = ConversationTranscript.document(in: host), let row = rows().first {
                        geometry.append(["document_height": document.bounds.height,
                            "document_origin_in_host": document.convert(.zero, to: host).y,
                            "row_y": row.frame.minY,
                            "scroll_document_height": scroll.documentView?.bounds.height ?? 0])
                    }
                } while now - start < 0.5 || (now - lastChange < 0.3 && now - start < 3)
                let expanded = iteration % 2 == 0
                let finalHeight = heights.last ?? 0
                let mismatches = zip(heights, contentHeights).filter { abs($0 - $1) > 1 }.count
                samples.append(["kind": kind, "iteration": iteration, "expanded": expanded, "header_offsets": headerOffsets,
                    "mismatched_frames": mismatches, "content_heights": contentHeights, "scroll_offsets": scrollOffsets,
                    "settled_ms": (lastChange - start) * 1_000, "main_loop_gaps": statistics(gaps),
                    "heights": heights, "geometry": geometry, "render_stages": NavigationRenderMetrics.report])
                // Preserve the failing sample too; assertions must not erase the
                // geometry needed to distinguish stale row height from scroll drift.
                try writeNavigationArtifact("disclosure-samples.json", ["disclosures": samples])
                let bounded = viewport && kind == "Bash"
                let correctHeight = expanded && full && bounded ? finalHeight < 3_000 : finalHeight > collapsed + (bounded ? 200 : 500)
                guard expanded ? correctHeight : abs(finalHeight - collapsed) < 1 else {
                    try writeNavigationArtifact("disclosure-failure.json", ["kind": kind, "iteration": iteration,
                        "heights": heights, "keys": Array(ConversationDisclosureFixture.bindings.keys)])
                    throw NavigationError("wrong final \(kind) height: \(finalHeight), collapsed \(collapsed)")
                }
                if ProcessInfo.processInfo.environment["NAVIGATION_ASSERT_ATOMIC_DISCLOSURE"] == "1" {
                    guard mismatches == 0 else { throw NavigationError("\(kind) had \(mismatches) frames with mismatched content and row heights") }
                }
                if withContext && headerOffsets.contains(where: { abs($0) > 1 }) {
                    throw NavigationError("\(kind) disclosure header moved during toggle: \(headerOffsets)")
                }
                if expanded, let fullSource {
                    var pending = rows(), textViews: [NSTextView] = []
                    while let view = pending.popLast() {
                        if let text = view as? NSTextView { textViews.append(text) }
                        pending.append(contentsOf: view.subviews)
                    }
                    guard let text = textViews.first(where: { $0.string == fullSource }) else {
                        throw NavigationError("Full output was truncated or missing")
                    }
                    let pasteboard = NSPasteboard.withUniqueName()
                    defer { pasteboard.releaseGlobally() }
                    text.window?.makeFirstResponder(text)
                    text.setSelectedRange(NSRange(location: 0, length: (fullSource as NSString).length))
                    let types = text.writablePasteboardTypes
                    guard let stringType = types.first(where: { $0 == .string || $0.rawValue == "NSStringPboardType" }),
                          text.writeSelection(to: pasteboard, types: types), pasteboard.string(forType: stringType) == fullSource else {
                        throw NavigationError("Full Unicode selection/copy lost content: selected=\(text.selectedRange()), copied=\(pasteboard.string(forType: .string)?.utf16.count ?? -1), expected=\(fullSource.utf16.count), types=\(text.writablePasteboardTypes)")
                    }
                    text.setSelectedRange(NSRange(location: 0, length: 0))
                    if kind == "Thoughts" {
                        guard text.enclosingScrollView?.identifier?.rawValue != "perch-long-output", text.bounds.height > 500 else {
                            throw NavigationError("Thoughts must flow fully in the conversation without an inner output viewport")
                        }
                    }
                    if viewport && kind == "Bash" {
                        guard text.textLayoutManager != nil, let inner = text.enclosingScrollView,
                              inner.identifier?.rawValue == "perch-long-output", abs(inner.bounds.height - 360) < 1 else {
                            throw NavigationError("Missing bounded TextKit 2 viewport")
                        }
                        let outerOffset = scroll.contentView.bounds.minY
                        let handle = LongOutputReaderHandle(); handle.textView = text
                        let needle = "Line \(lineCount - 1):"
                        handle.query = needle
                        handle.find()
                        guard await flushAndWait(host, until: {
                            let selection = text.selectedRange()
                            return selection.length > 0 && (text.string as NSString).substring(with: selection) == needle
                        }) != nil else { throw NavigationError("Find did not select the final line") }
                        guard abs(scroll.contentView.bounds.minY - outerOffset) < 1 else {
                            throw NavigationError("Inner find moved the conversation")
                        }
                        let matched = text.selectedRange()
                        handle.find(backwards: true)
                        guard text.selectedRange() == matched else { throw NavigationError("Backward find failed to wrap") }
                        handle.query = "absent-output-fixture-token"
                        handle.find()
                        guard handle.found == false, text.selectedRange() == matched else {
                            throw NavigationError("Missing query changed the selection")
                        }
                        text.setSelectedRange(NSRange(location: 0, length: 0))
                        handle.query = "中文"
                        handle.find()
                        guard (text.string as NSString).substring(with: text.selectedRange()) == "中文" else {
                            throw NavigationError("Unicode find selected the wrong UTF-16 range")
                        }
                        text.scrollRangeToVisible(NSRange(location: 0, length: 1))
                        host.layoutSubtreeIfNeeded(); host.displayIfNeeded(); CATransaction.flush()
                        guard text.textLayoutManager != nil else { throw NavigationError("Find forced TextKit 1 fallback") }
                    }
                }
            }
        }
        if full && viewport { try await longOutputLifecycle() }
        return ["lifecycle_checked": full && viewport, "disclosures": samples, "full_content": full, "output_lines": lineCount, "output_shape": wrappedLine ? "wrapped-line" : "lines", "variant": viewport ? "viewport" : "inline", "rss_final_mb": residentMB()]
    }
}


extension NavigationRunner {
    /// Mounted lifecycle checks use the production representable and update path.
    private func longOutputLifecycle() async throws {
        let handle = LongOutputReaderHandle()
        let source = (0..<1000).map { "Live output \($0) 中文 emoji 👩🏽‍💻 é" }.joined(separator: "\n")
        let root = NSHostingView(rootView: LongOutputReader(text: source, attributes: nil, handle: handle))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = root
        window.orderFront(nil)
        defer { window.close() }
        guard await flushAndWait(root, until: { handle.textView?.string == source }) != nil,
              let text = handle.textView, let scroll = text.enclosingScrollView else {
            throw NavigationError("Lifecycle reader did not mount")
        }
        text.scrollRangeToVisible((source as NSString).range(of: "Live output 100"))
        window.makeFirstResponder(text)
        let selection = (source as NSString).range(of: "中文 emoji 👩🏽‍💻 é")
        text.setSelectedRange(selection)
        root.layoutSubtreeIfNeeded(); root.displayIfNeeded(); CATransaction.flush()
        let offset = scroll.contentView.bounds.minY
        if let findKey = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                         timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                         characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3) {
            guard text.performKeyEquivalent(with: findKey), handle.searchVisible else {
                throw NavigationError("Focused output did not handle local find")
            }
            handle.searchVisible = false
            window.makeFirstResponder(nil)
            _ = text.performKeyEquivalent(with: findKey)
            guard !handle.searchVisible else { throw NavigationError("Unfocused output intercepted find") }
            window.makeFirstResponder(text)
        } else { throw NavigationError("Could not construct local find event") }
        let appended = source + "\nA newly streamed line"
        root.rootView = LongOutputReader(text: appended, attributes: nil, handle: handle)
        guard await flushAndWait(root, until: { text.string == appended }) != nil,
              handle.textView === text, text.selectedRange() == selection,
              abs(scroll.contentView.bounds.minY - offset) <= 1 else {
            throw NavigationError("Streaming append reset selection or reading position")
        }
        window.setContentSize(NSSize(width: 420, height: 360))
        guard await flushAndWait(root, until: { abs(text.frame.width - scroll.contentView.bounds.width) < 1 }) != nil,
              text.string == appended else { throw NavigationError("Resizing lost width tracking or content") }
        root.rootView = LongOutputReader(text: "Replacement output", attributes: nil, handle: handle)
        guard await flushAndWait(root, until: { text.string == "Replacement output" }) != nil,
              text.selectedRange().length == 0, scroll.contentView.bounds.minY <= 1 else {
            throw NavigationError("Replacement output retained old selection or offset")
        }
    }
}
