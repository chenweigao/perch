import AppKit
import SwiftUI
import WorkbenchCore

/// Running in session lists: the Perch sun chasing on its own. CoreAnimation
/// only; the transcript graph is never invalidated.
struct ConversationBusyIndicator: View {
    /// The arc's ink; the sidebar's ink-filled selection passes its own quiet tone.
    var ink: NSColor = WorkbenchTheme.quietNS
    var body: some View { PerchBusyIndicator(ink: ink) }
}

/// One independent work line outside the input surface. Real action summaries
/// change on events; Core Animation owns the mark and only the clock ticks.
struct ConversationLiveStatus: View, Equatable {
    let phase: ConversationRunPhase?
    var summary: String? = nil
    var timing: ConversationTiming? = nil
    var reduceMotionOverride: Bool? = nil
    @State private var clockVisible = false
    @UILocalization private var L
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    static let height: CGFloat = 26

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.phase == rhs.phase && lhs.summary == rhs.summary && lhs.timing == rhs.timing
            && lhs.reduceMotionOverride == rhs.reduceMotionOverride
    }

    var body: some View {
        let _ = countBody()
        if let phase {
            let title = phase.animates ? (summary ?? L(key: phase.titleKey)) : L(key: phase.titleKey)
            HStack(spacing: 8) {
                ConversationWorkIndicator(phase: phase, animated: !reduceMotion) { clockVisible = $0 }
                    .frame(width: 13, height: 13).accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.system(size: WorkbenchTheme.Typography.label, weight: phase.needsInput ? .medium : .regular))
                    .foregroundStyle(phase.needsInput ? WorkbenchTheme.Status.attention : WorkbenchTheme.quiet)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(Text(verbatim: title))
                if let timing {
                    Text(verbatim: "·").font(.system(size: WorkbenchTheme.Typography.caption)).foregroundStyle(WorkbenchTheme.quiet.opacity(0.45))
                    ConversationWorkClock(timing: timing, visible: clockVisible)
                        .fixedSize(horizontal: true, vertical: false).accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }.frame(height: Self.height)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: title))
                .accessibilityIdentifier("conversation-live-status")
        }
    }

    private func countBody() {
        #if TRANSCRIPT_CHECKS
        NavigationRenderMetrics.count("live_status_body")
        #endif
    }
}

private struct ConversationWorkClock: View {
    let timing: ConversationTiming
    let visible: Bool
    @Environment(\.locale) private var locale
    var body: some View {
        TimelineView(ConversationWorkClockSchedule(active: visible)) { context in
            let isZh = locale.language.languageCode?.identifier.hasPrefix("zh") ?? true
            let duration = ConversationTiming.duration(timing.elapsed(at: context.date), chinese: isZh)
            Text(verbatim: duration)
                .font(.system(size: WorkbenchTheme.Typography.caption)).monospacedDigit().foregroundStyle(WorkbenchTheme.quiet.opacity(0.75))
                .help(timing.observedOnly
                      ? Text("从客户端首次观察到本轮开始计时，包含等待；此前用时未知。")
                      : Text("从提交本轮请求到现在的经过时间，包含通信、工具调用和等待。"))
        }.id(visible)
    }
}
private struct ConversationWorkClockSchedule: TimelineSchedule {
    let active: Bool
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = startDate
        return AnyIterator {
            defer { next = active ? next?.addingTimeInterval(1) : nil }
            return next
        }
    }
}

/// Read only existing provider facts. No extra summary request, private-thought
/// excerpt, or fabricated stage text is needed for the work line.
enum ConversationWorkSummary {
    static func current(messages: [KimiMessage], running: Set<String>, live: [KimiLiveTool] = []) -> String? {
        let start = messages.lastIndex(where: \.isUserPrompt) ?? 0
        for message in messages[start...].reversed() where message.role == "assistant" {
            for part in message.content.reversed() where part.type == "tool_use" {
                if let id = part.toolCallId, running.contains(id) {
                    return tool(name: part.toolName ?? "Tool", input: part.input)
                }
            }
        }
        if let active = live.last { return tool(name: active.name, input: active.args) }
        guard let part = messages.last(where: { $0.role == "assistant" })?.content.last,
              let summary = ConversationThinkingSummary.publicSummary(of: part) else { return nil }
        return firstLine(summary)
    }
    private static func tool(name: String, input: JSONValue?) -> String {
        if let description = input?["description"].string.flatMap(firstLine) { return description }
        let visible = VisibleTool(id: "live", name: name, input: input, status: .running)
        let action = ToolPresentation.action(name)
        if let path = ToolPresentation.path(visible).flatMap(firstLine) {
            return "\(action) \((path as NSString).lastPathComponent)"
        }
        if let command = (input?["command"].string ?? input?["cmd"].string) {
            let cleaned = firstLine(ToolPresentation.cleanShellCommand(command))
            let compact = ToolPresentation.compactTarget(visible)
            if !compact.isEmpty, compact != L("执行命令"), compact != name {
                return compact
            }
            if let cleaned { return "\(action) · \(cleaned)" }
        }
        if let detail = firstLine(ToolPresentation.rowSummary(visible)), detail != action {
            return "\(action) · \(detail)"
        }
        return action
    }
    private static func firstLine(_ source: String) -> String? {
        guard let line = source.split(whereSeparator: \.isNewline).first?
            .trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty else { return nil }
        return String(line.prefix(160))
    }
}

/// Results the reader has moved on from, by session and end time. In memory only:
/// a relaunch starts with no results, because it watched no turn end.
@MainActor enum TurnResultMemory {
    private static var dismissed: Set<String> = []
    private static var order: [String] = []
    static func contains(_ key: String) -> Bool { dismissed.contains(key) }
    static func dismiss(_ key: String) {
        guard dismissed.insert(key).inserted else { return }
        order.append(key)
        if order.count > 500 { dismissed.remove(order.removeFirst()) }
    }
}

/// The status line between the transcript and the composer. It answers three
/// questions only (`TurnStatus`): is the turn alive, what is it doing, what does
/// it need from the reader. It has no leading mark: a running turn's title
/// shimmers (`ShimmerGlint`), and everything that needs the reader is orange text
/// with its own button. A click on the line opens the task panel's 本轮 section
/// (plan, edits by file, timing, subagents and background tasks), shown by a
/// trailing chevron; the turn's +a −d on the right opens the changes page.
/// Every visible state shares one transparent row height, so a run starting,
/// waiting or failing never resizes the transcript; an idle session takes no
/// space. The clock moves on its own; the shimmer only when output arrives.
struct ConversationActivityBar: View {
    static let height: CGFloat = 32
    let activity: ConversationActivity
    /// The session's turn facts, built by the constructors the sidebar and
    /// notifications use, so all of them agree on running, waiting and failed.
    let turn: SessionTurn
    var timing: ConversationTiming? = nil
    var online = true
    /// Last connection error; the reconnect tooltip shows it.
    var offlineDetail: String? = nil
    var pendingCount = 0
    /// What the agent waits for, in its own words.
    var request: TurnRequest? = nil
    /// The session's reading key: its narratives and its remembered result.
    var narrativeSession: String? = nil
    var narrativeOverride: ActivityNarrative? = nil
    var recapKey: String? = nil
    var recapMessages: (@MainActor () async throws -> [KimiMessage])? = nil
    var recapStateOverride: TaskRecapState? = nil
    var recapConfiguredOverride: Bool? = nil
    var onRecapGenerateOverride: ((Bool) -> Void)? = nil
    var onReview: () -> Void = {}
    var onReconnect: () -> Void = {}
    /// Opens this turn in the task panel.
    var onDetails: () -> Void = {}
    /// Opens the working-tree changes; nil hides 查看改动.
    var onChanges: (() -> Void)? = nil
    /// Once per quiet stretch past the stall threshold, with its minutes.
    var onStall: (Int) -> Void = { _ in }
    @UILocalization private var L
    @State private var recapPresented = false
    @State private var progress = TurnProgressClock()
    /// How long the running turn has been quiet, past `TurnStatus.quietThreshold`.
    @State private var quiet: TurnStatus.Quiet?
    @State private var highlight = false
    @ObservedObject var narrativeStore = ActivityNarrativeStore.shared
    /// Checks pin motion on or off; the app follows the system setting.
    var reduceMotionOverride: Bool? = nil
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.locale) private var locale
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private var narrative: ActivityNarrative? {
        narrativeOverride ?? narrativeSession.flatMap { narrativeStore.narrative(session: $0) }
    }
    /// The result this line shows once the turn ends, by session and end time.
    private var resultKey: String? {
        guard let narrativeSession, let end = timing?.endedAt else { return nil }
        return "\(narrativeSession):\(end.timeIntervalSinceReferenceDate)"
    }
    private var status: TurnStatus {
        TurnStatus(activity: activity, turn: turn, online: online, pendingCount: pendingCount,
                   request: request, timing: timing, narrativeHeadline: turn.running ? narrative?.headline : nil,
                   quiet: activity.animates ? quiet : nil,
                   resultDismissed: resultKey.map { TurnResultMemory.contains($0) } ?? false, locale: locale)
    }
    private var progressKey: TurnProgressClock.Key {
        TurnProgressClock.Key(signature: activity.progressSignature, tool: activity.activeTools.first?.id)
    }

    var body: some View {
        let status = self.status
        ZStack {
            if status.state != .hidden {
                line(status).font(.system(size: WorkbenchTheme.Reading.labelSize))
                    .foregroundStyle(WorkbenchTheme.quiet)
                    .padding(.horizontal, 2).frame(height: Self.height)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: status.state == .hidden)
        // A reference write per update: progress never invalidates this body.
        .onChange(of: progressKey, initial: true) { _, key in
            progress.mark(key)
            if quiet != nil { quiet = nil }
        }
        .task(id: activity.animates) { await watchQuiet(running: activity.animates) }
        .onChange(of: status.state) { old, new in
            // One soft emphasis when a watched turn ends, never a loop.
            guard new == .done, old == .running, !reduceMotion else { return }
            highlight = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.easeOut(duration: 0.9)) { highlight = false }
            }
        }
        // Switching away is moving on: the result collapses until the next turn.
        .onDisappear {
            if status.state == .done, let resultKey { TurnResultMemory.dismiss(resultKey) }
        }
    }

    /// Checks every 15 s while the turn runs; progress resets the clock. Past a
    /// minute the line says what it waits on; past the stall threshold it
    /// reports a suspected stall once.
    private func watchQuiet(running: Bool) async {
        guard running else {
            if quiet != nil { quiet = nil }
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            let next = progress.quiet(now: Date())
            if next != quiet { quiet = next }
            if let next, !progress.reported,
               let minutes = TurnStatus.stalledMinutes(quietFor: next.seconds, toolRunning: next.toolSeconds != nil) {
                progress.reported = true
                onStall(minutes)
            }
        }
    }

    /// The line is a button behind the row: the task panel, or the pending card
    /// while waiting. The turn's edits, Recap and the state's own action are
    /// buttons on top; text and facts let clicks through to the line.
    private func line(_ status: TurnStatus) -> some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                headline(status, level: 1)
                headline(status, level: 0)
            }.layoutPriority(1).allowsHitTesting(false)
            if status.state == .running && status.attention > 0 {
                // A running agent may still recover: a count, not a new color for the action.
                Text("\(status.attention) 项需关注").foregroundStyle(WorkbenchTheme.Status.attention).fixedSize().allowsHitTesting(false)
            }
            Spacer(minLength: 6).layoutPriority(-2)
            trailing(status)
        }.padding(.horizontal, 8).frame(height: 28)
            .background { lineButton(status) }
    }

    private func lineButton(_ status: TurnStatus) -> some View {
        Button { status.state == .waiting ? onReview() : onDetails() } label: {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }.buttonStyle(WorkbenchDisclosureButtonStyle())
            .accessibilityLabel(Text("本轮状态"))
            .accessibilityValue(Text(verbatim: accessibilityValue(status)))
            .accessibilityHint(status.state == .waiting ? Text("查看等待你确认的事项") : Text("在任务面板查看本轮详情"))
            .help(status.state == .waiting ? Text(verbatim: status.headline) : Text("在任务面板查看本轮详情"))
    }

    /// Level 1 says everything; level 0 is the title alone, which truncates last.
    private func headline(_ status: TurnStatus, level: Int) -> some View {
        HStack(spacing: status.result == nil ? 6 : 4) {
            title(status).layoutPriority(1)
            if let detail = status.detail, level > 0 {
                Text(verbatim: detail).foregroundStyle(WorkbenchTheme.quiet)
                    .lineLimit(1).truncationMode(.middle)
            }
            if let result = status.result, let duration = result.duration, level > 0 {
                let value = TurnStatus.clock(duration, chinese: chinese)
                Group {
                    if result.observedOnly { Text("· 观察时长 \(value)") } else { Text("· 用时 \(value)") }
                }.fixedSize()
            }
        }.accessibilityHidden(true)
    }

    /// Every title is plain text in its tone. A running one shimmers: an ink copy
    /// over it, shown through a moving band (`ShimmerGlint`).
    private func title(_ status: TurnStatus) -> some View {
        Text(verbatim: status.headline).fontWeight(status.needsReader ? .medium : .regular)
            .foregroundStyle(status.needsReader ? WorkbenchTheme.Status.attention : highlight ? Color.primary : WorkbenchTheme.quiet)
            .lineLimit(1).truncationMode(.tail)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: status.headline)
            .overlay {
                if status.shimmers && !reduceMotion {
                    ShimmerGlint(text: status.headline, size: WorkbenchTheme.Reading.labelSize, pulse: activity.progressSignature)
                }
            }
    }

    /// Plan steps, what the turn produced, its edits and the clock, then the
    /// state's own buttons and the chevron. The output and tool-call counts grow
    /// only when something arrives: a number going up is the agent working. In a
    /// narrow window plan steps fold first, then tool calls, then edits; the
    /// output count stays beside the clock longest.
    @ViewBuilder private func trailing(_ status: TurnStatus) -> some View {
        let clock = status.state == .running || status.state == .stopping ? timing : nil
        let progress = [.running, .stopping, .plan].contains(status.state) ? status.progress : nil
        let changes = onChanges == nil ? nil : status.changes
        let output = status.output?.charactersLabel, calls = status.output?.toolCallsLabel
        if progress != nil || output != nil || calls != nil || changes != nil || clock != nil {
            ViewThatFits(in: .horizontal) {
                facts(progress, output, calls, changes, clock)
                facts(nil, output, calls, changes, clock)
                facts(nil, output, nil, changes, clock)
                // The output count is the proof of work: it outlasts the edits.
                facts(nil, output, nil, nil, clock)
                facts(nil, nil, nil, changes, clock)
                facts(nil, nil, nil, nil, clock)
                Color.clear.frame(width: 0, height: 0)
            }.font(.system(size: WorkbenchTheme.Reading.captionSize)).foregroundStyle(WorkbenchTheme.quiet)
                .layoutPriority(-1)
        }
        // The state's own buttons keep their size; the title yields first.
        actions(status).fixedSize()
        if status.opensDetails {
            Image(systemName: "chevron.right").font(.system(size: WorkbenchTheme.Reading.captionSize - 1, weight: .semibold))
                .foregroundStyle(WorkbenchTheme.quiet).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    private func facts(_ progress: TurnStatus.Progress?, _ output: String?, _ calls: String?,
                       _ changes: TurnStatus.Changes?, _ clock: ConversationTiming?) -> some View {
        HStack(spacing: 10) {
            Group {
                if let progress { Text(verbatim: "\(progress.done) / \(progress.total)") }
                if let output { Text(verbatim: output).contentTransition(.numericText()) }
                if let calls { Text(verbatim: calls).contentTransition(.numericText()) }
            }.allowsHitTesting(false).accessibilityHidden(true)
            if let changes, let onChanges {
                Button(action: onChanges) {
                    EditStatText(stat: SessionEditStat(additions: changes.additions, deletions: changes.deletions))
                        .padding(.horizontal, 4).frame(height: 22).contentShape(Rectangle())
                }.buttonStyle(WorkbenchDisclosureButtonStyle())
                    .help(Text("查看改动：本轮改了 \(changes.files) 个文件"))
                    .accessibilityLabel(Text("查看改动"))
                    .accessibilityValue(Text(verbatim: L("本轮改了 \(changes.files) 个文件") + " +\(changes.additions) −\(changes.deletions)"))
            }
            if let clock { TurnClock(timing: clock).allowsHitTesting(false) }
        }.fixedSize().monospacedDigit()
    }

    private var chinese: Bool { locale.language.languageCode?.identifier == "zh" }

    private func accessibilityValue(_ status: TurnStatus) -> String {
        var parts = [status.headline]
        if let detail = status.detail { parts.append(detail) }
        if status.state == .running && status.attention > 0 { parts.append(L("\(status.attention) 项需关注")) }
        if let progress = status.progress { parts.append(L("\(progress.done)/\(progress.total) 步")) }
        if let output = status.output?.charactersLabel { parts.append(output) }
        if let calls = status.output?.toolCallsLabel { parts.append(calls) }
        if let changes = status.changes {
            parts.append(L("本轮改了 \(changes.files) 个文件") + " +\(changes.additions) −\(changes.deletions)")
        }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder private func actions(_ status: TurnStatus) -> some View {
        switch status.state {
        case .offline:
            Button("重新连接", action: onReconnect).buttonStyle(.bordered).controlSize(.small).tint(WorkbenchTheme.Status.attention)
                .help(offlineDetail.map { Text(verbatim: $0) } ?? Text("重新连接"))
        case .waiting:
            Button("查看") { onReview() }.buttonStyle(.borderedProminent).controlSize(.small).tint(WorkbenchTheme.Status.attention)
                .help("查看等待你确认的事项").accessibilityHint(Text("查看等待你确认的事项"))
        case .review:
            Button("查看", action: onDetails).buttonStyle(.bordered).controlSize(.small).tint(WorkbenchTheme.Status.attention)
                .help("在任务面板查看需要关注的工具结果").accessibilityHint(Text("在任务面板查看需要关注的工具结果"))
        case .failed:
            Button("查看", action: onDetails).buttonStyle(.bordered).controlSize(.small).tint(WorkbenchTheme.Status.attention)
                .help("在任务面板查看失败原因").accessibilityHint(Text("在任务面板查看失败原因"))
        case .done:
            if let recapKey {
                Button { recapPresented = true } label: {
                    Label("Recap", systemImage: "sparkles")
                }.buttonStyle(.borderless).controlSize(.small)
                    .help("总结本次任务，不会向 Agent 发送消息")
                    .popover(isPresented: $recapPresented, arrowEdge: .top) {
                        TaskRecapPopover(key: recapKey, messages: recapMessages,
                                         stateOverride: recapStateOverride,
                                         configuredOverride: recapConfiguredOverride,
                                         onGenerateOverride: onRecapGenerateOverride)
                    }
            }
        case .running, .stopping, .plan, .hidden:
            EmptyView()
        }
    }
}

/// The shimmer over a running turn's title, the way Codex's status line does it
/// (codex-rs/tui/src/shimmer.rs), but driven by the turn rather than a timer:
/// each progress event (`pulse`, the activity's progress signature) sends one
/// band of ink across the title in 1.6 s, and a burst of events sweeps at most
/// once per 2.4 s. No events, no motion, so a still title means nothing arrived.
/// The ink copy is the same SwiftUI text rendered once to an image at the
/// title's own frame, so it lines up glyph for glyph and truncates the same way;
/// CoreAnimation moves the band's gradient mask, so nothing is laid out or
/// drawn per frame.
struct ShimmerGlint: NSViewRepresentable {
    let text: String
    let size: CGFloat
    let pulse: Int
    func makeNSView(context: Context) -> ShimmerGlintView { ShimmerGlintView() }
    func updateNSView(_ view: ShimmerGlintView, context: Context) { view.configure(text: text, size: size, pulse: pulse) }
    static func dismantleNSView(_ view: ShimmerGlintView, coordinator: ()) { view.cancelPending() }
}

final class ShimmerGlintView: NSView {
    static let sweep: CFTimeInterval = 1.6
    /// The shortest gap from one sweep's start to the next.
    static let spacing: CFTimeInterval = 2.4
    /// The band's peak: nearly the body ink, as Codex blends 90%.
    static let peak: CGFloat = 0.9
    private let copy = CALayer()
    private let band = CAGradientLayer()
    private var text = ""
    private var size: CGFloat = 0
    private var pulse: Int?
    private var rendered: (text: String, size: CGFloat, bounds: CGSize, scale: CGFloat, dark: Bool)?
    /// When the next sweep may start, and a sweep owed to events that came sooner.
    private var nextSweep: CFTimeInterval = 0
    private var pending: DispatchWorkItem?
    /// Sweeps started, for checks.
    private(set) var sweeps = 0

    override var isFlipped: Bool { true }
    /// Clicks reach the status line behind the title.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(copy)
        copy.contentsGravity = .topLeft
        band.startPoint = CGPoint(x: 0, y: 0.5)
        band.endPoint = CGPoint(x: 1, y: 0.5)
        band.colors = [NSColor(white: 1, alpha: 0).cgColor, NSColor(white: 1, alpha: Self.peak).cgColor,
                       NSColor(white: 1, alpha: 0).cgColor]
        copy.mask = band
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A new `pulse` is a progress event; the first one only sets the baseline,
    /// so mounting the title on a quiet turn does not sweep.
    func configure(text: String, size: CGFloat, pulse: Int) {
        if text != self.text || size != self.size {
            self.text = text; self.size = size
            render()
        }
        defer { self.pulse = pulse }
        guard let previous = self.pulse, previous != pulse else { return }
        request()
    }

    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    override func layout() {
        super.layout()
        render()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rendered = nil
        render()
        if window == nil { cancelPending() }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        render()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        render()
    }

    /// Sweeps now, or once when the current spacing ends.
    private func request() {
        let now = CACurrentMediaTime()
        if now >= nextSweep { sweepNow(); return }
        guard pending == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.sweepNow()
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (nextSweep - now), execute: item)
    }

    private func sweepNow() {
        guard window != nil, bounds.width > 0, copy.contents != nil else { return }
        let width = band.bounds.width
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -width / 2
        move.toValue = bounds.width + width / 2
        move.duration = Self.sweep
        band.add(move, forKey: "sweep")
        nextSweep = CACurrentMediaTime() + Self.spacing
        sweeps += 1
    }

    /// Renders the ink copy when the text, its frame, the scale or the
    /// appearance changed. The band rests just off the left edge between sweeps.
    private func render() {
        guard let window, bounds.width > 0, bounds.height > 0, !text.isEmpty else {
            copy.contents = nil
            rendered = nil
            return
        }
        let scale = window.backingScaleFactor
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if let rendered, rendered.text == text, rendered.size == size, rendered.bounds == bounds.size,
           rendered.scale == scale, rendered.dark == dark { return }
        var ink = WorkbenchTheme.inkNS
        effectiveAppearance.performAsCurrentDrawingAppearance { ink = WorkbenchTheme.inkNS.usingColorSpace(.sRGB) ?? WorkbenchTheme.inkNS }
        let renderer = ImageRenderer(content: Text(verbatim: text).font(.system(size: size)).foregroundStyle(Color(nsColor: ink))
            .lineLimit(1).truncationMode(.tail)
            .frame(width: bounds.width, height: bounds.height, alignment: .leading))
        renderer.scale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        copy.frame = bounds
        copy.contentsScale = scale
        copy.contents = renderer.cgImage
        let width = max(24, bounds.height * 2.4)
        band.frame = CGRect(x: -width, y: 0, width: width, height: bounds.height)
        CATransaction.commit()
        rendered = (text, size, bounds.size, scale, dark)
    }
}

/// When the turn last showed progress. The status line writes it on every
/// change without invalidating its body; only the stall check reads it.
final class TurnProgressClock {
    struct Key: Equatable {
        let signature: Int
        /// The first running tool's id, so its own running time can be told.
        let tool: String?
    }
    private var key: Key?
    private var since = Date()
    private var toolSince = Date()
    /// The current quiet stretch was already reported.
    var reported = false
    func mark(_ next: Key) {
        guard next != key else { return }
        if next.tool != key?.tool { toolSince = Date() }
        key = next; since = Date(); reported = false
    }
    /// nil until the turn has been quiet for `TurnStatus.quietThreshold`. Whole
    /// 15 s steps, so the line redraws once per check at most.
    func quiet(now: Date) -> TurnStatus.Quiet? {
        let seconds = (now.timeIntervalSince(since) / 15).rounded(.down) * 15
        guard seconds >= TurnStatus.quietThreshold else { return nil }
        let tool = key?.tool == nil ? nil : (now.timeIntervalSince(toolSince) / 15).rounded(.down) * 15
        return TurnStatus.Quiet(seconds: seconds, toolSeconds: tool)
    }
}

/// The running turn's clock: seconds for the first minute, then minutes, and it
/// redraws only when the reading changes.
struct TurnClock: View {
    let timing: ConversationTiming
    @Environment(\.locale) private var locale
    var body: some View {
        TimelineView(TurnClockSchedule(start: timing.startedAt)) { context in
            Text(verbatim: TurnStatus.clock(timing.elapsed(at: context.date),
                                            chinese: locale.language.languageCode?.identifier == "zh"))
        }.monospacedDigit().fixedSize()
            .help(timing.observedOnly
                  ? Text("从客户端首次观察到本轮开始计时，包含等待；此前用时未知。")
                  : Text("从提交本轮请求到现在的经过时间，包含通信、工具调用和等待。"))
    }
}

/// Watches a running turn's progress without rendering a bottom status bar,
/// reporting once per quiet stretch past the stall threshold.
struct TurnStallMonitor: View {
    let animates: Bool
    let signature: Int
    let activeToolID: String?
    let onStall: (Int) -> Void
    @State private var progress = TurnProgressClock()
    private var progressKey: TurnProgressClock.Key {
        TurnProgressClock.Key(signature: signature, tool: activeToolID)
    }
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: progressKey, initial: true) { _, key in progress.mark(key) }
            .task(id: animates) {
                guard animates else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(15))
                    guard !Task.isCancelled else { return }
                    if let next = progress.quiet(now: Date()), !progress.reported,
                       let minutes = TurnStatus.stalledMinutes(quietFor: next.seconds, toolRunning: next.toolSeconds != nil) {
                        progress.reported = true
                        onStall(minutes)
                    }
                }
            }
    }
}

/// Pure-text Recap action placed alongside Copy in a settled reply's footer.
struct RecapActionButton: View {
    let key: String
    var messages: (@MainActor () async throws -> [KimiMessage])? = nil
    @State private var presented = false
    var body: some View {
        Button { presented = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                Text("Recap")
            }.font(.system(size: WorkbenchTheme.Reading.captionSize, weight: .medium))
                .padding(.horizontal, 6).frame(height: 24).contentShape(Rectangle())
        }.buttonStyle(WorkbenchDisclosureButtonStyle())
            .foregroundStyle(WorkbenchTheme.quiet)
            .help("总结本次任务，不会向 Agent 发送消息")
            .accessibilityLabel(Text("Recap"))
            .popover(isPresented: $presented, arrowEdge: .top) {
                TaskRecapPopover(key: key, messages: messages, stateOverride: nil,
                                 configuredOverride: nil, onGenerateOverride: nil)
            }
    }
}

struct TurnClockSchedule: TimelineSchedule {
    let start: Date
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next = startDate
        return AnyIterator {
            let current = next
            next = current.addingTimeInterval(max(0.05, TurnStatus.nextClockChange(after: current.timeIntervalSince(start))))
            return current
        }
    }
}

/// +/− tally in the quiet palette; shared by the result line and the task panel.
struct EditStatText: View {
    let stat: SessionEditStat
    var body: some View {
        HStack(spacing: 4) {
            Text("+\(stat.additions)").foregroundStyle(WorkbenchTheme.Status.success.opacity(0.9))
            Text("−\(stat.deletions)").foregroundStyle(WorkbenchTheme.Status.danger.opacity(0.9))
        }.monospacedDigit()
    }
}

struct TaskRecapPopover: View {
    let key: String
    let messages: (@MainActor () async throws -> [KimiMessage])?
    let stateOverride: TaskRecapState?
    let configuredOverride: Bool?
    let onGenerateOverride: ((Bool) -> Void)?
    @ObservedObject private var store = TaskRecapStore.shared
    @ObservedObject private var settings = ActivitySummarySettings.shared
    @State private var showSettings = false
    @State private var copied = false
    @UILocalization private var L

    private var state: TaskRecapState { stateOverride ?? store.state(for: key) }
    private var configured: Bool {
        configuredOverride ?? (settings.configuration.enabled && settings.configuration.isValid)
    }
    private var warning: String? { stateOverride == nil ? store.warning(for: key) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Task Recap", systemImage: "sparkles").font(.system(size: WorkbenchTheme.Reading.secondarySize, weight: .semibold))
                Spacer()
                if configured {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .buttonStyle(.plain).help("配置 Recap 服务").accessibilityLabel(Text("配置 Recap 服务"))
                }
            }
            content
            if let warning {
                Text(warning).font(.system(size: WorkbenchTheme.Reading.captionSize)).foregroundStyle(WorkbenchTheme.Status.attention).textSelection(.enabled)
            }
        }.font(.system(size: WorkbenchTheme.Reading.labelSize)).padding(16).frame(width: 420)
            .task(id: key) {
                if configured, case .idle = state { generate(force: false) }
            }
            .onChange(of: settings.revision) { _, _ in
                if configured, case .idle = state { generate(force: false) }
            }
            .sheet(isPresented: $showSettings) { ActivitySummarySettingsSheet() }
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .result(let result):
            resultView(result)
        case .loading:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在读取任务记录并生成 Recap…").foregroundStyle(WorkbenchTheme.quiet)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
        case .failed(let error):
            if configured {
                VStack(alignment: .leading, spacing: 10) {
                    Text(error).foregroundStyle(WorkbenchTheme.Status.attention).textSelection(.enabled)
                    Button("重试") { generate(force: true) }.buttonStyle(.bordered)
                }
            } else { configurationPrompt }
        case .idle:
            if configured {
                Button("生成 Recap") { generate(force: false) }.buttonStyle(.borderedProminent)
            } else { configurationPrompt }
        }
    }

    private var configurationPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recap 使用可选的外部摘要服务。配置前不会联网，也不会向原 Agent 发送消息。")
                .foregroundStyle(WorkbenchTheme.quiet)
            Button("配置活动叙事与 Recap…") { showSettings = true }.buttonStyle(.borderedProminent)
        }
    }

    private func resultView(_ result: TaskRecapResult) -> some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(result.outcome).font(.system(size: WorkbenchTheme.Reading.labelSize, weight: .medium)).textSelection(.enabled)
                    recapSection("主要改动", items: result.changes)
                    recapSection("验证", items: result.validation)
                    recapSection("遗留", items: result.remaining)
                    recapSection("下一步", items: result.nextSteps)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
            }.frame(height: 360)
            Divider()
            HStack(spacing: 14) {
                Button(copied ? "已复制" : "复制") { copy(result) }.buttonStyle(.borderless)
                Spacer()
                if configured {
                    Button("重新生成") { generate(force: true) }.buttonStyle(.borderless)
                } else {
                    Button("配置后重新生成") { showSettings = true }.buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder private func recapSection(_ title: LocalizedStringKey, items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).fontWeight(.semibold)
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•").foregroundStyle(WorkbenchTheme.quiet)
                        Text(item).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func generate(force: Bool) {
        copied = false
        if let onGenerateOverride { onGenerateOverride(force); return }
        guard let messages = messages ?? store.messages(for: key) else { return }
        store.generate(key: key, force: force, messages: messages, settings: settings)
    }

    private func copy(_ result: TaskRecapResult) {
        var blocks = [result.outcome]
        // The copied headings match the section titles shown above.
        for (title, items) in [(L("主要改动"), result.changes), (L("验证"), result.validation),
                               (L("遗留"), result.remaining), (L("下一步"), result.nextSteps)] where !items.isEmpty {
            blocks.append(title + "\n" + items.map { "- " + $0 }.joined(separator: "\n"))
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        copied = pasteboard.setString(blocks.joined(separator: "\n\n"), forType: .string)
    }
}

/// A finished turn's wall time with its breakdown, for the task panel's 本轮
/// section. Static: the running clock lives on the status line.
struct TurnTimingDetails: View {
    let timing: ConversationTiming
    @Environment(\.locale) private var locale
    var body: some View {
        let end = timing.endedAt ?? timing.startedAt
        let total = timing.elapsed(at: end), waiting = timing.waiting(at: end)
        VStack(alignment: .leading, spacing: 4) {
            if timing.observedOnly { Text("观察时长 \(duration(total))") } else { Text("用时 \(duration(total))") }
            Text("处理与工具调用：\(duration(total - waiting))").foregroundStyle(WorkbenchTheme.quiet)
            Text("等待确认：\(duration(waiting))").foregroundStyle(WorkbenchTheme.quiet)
            Text("阶段时长按客户端收到的状态估算，包含通信与调度。")
                .font(.system(size: WorkbenchTheme.Typography.caption)).foregroundStyle(WorkbenchTheme.quiet)
        }.monospacedDigit()
            .help(timing.observedOnly
                  ? Text("从客户端首次观察到本轮开始计时，包含等待；此前用时未知。")
                  : Text("从提交本轮请求到收到结束状态的经过时间，包含通信、工具调用和等待。"))
    }
    private func duration(_ value: TimeInterval) -> String {
        ConversationTiming.duration(value, chinese: locale.language.languageCode?.identifier == "zh")
    }
}

/// A finished task's duration, for the task panel. Running time is not shown
/// there; callers pass finished tasks and set the font and color.
struct KimiTaskClock: View {
    let task: KimiTask
    @Environment(\.locale) private var locale
    var body: some View {
        if let started = task.startedDate, let ended = task.completedDate {
            Text(ConversationTiming.duration(max(0, ended.timeIntervalSince(started)),
                                             chinese: locale.language.languageCode?.identifier == "zh"))
                .monospacedDigit().fixedSize()
        }
    }
}

/// The top edge of a paged transcript (conversations and subagent sheets): a
/// quiet capsule on a hairline rule that loads the previous page. Scrolling near
/// the top already loads, so the capsule is there for keyboard and VoiceOver and
/// to mark where loaded history begins. While a page loads it carries the Perch
/// sun instead of the system spinner; offline it stays in place, dimmed.
struct ConversationOlderHistoryControl: View {
    let loading: Bool
    var enabled = true
    var title: LocalizedStringKey = "加载更早消息"
    var loadingTitle: LocalizedStringKey = "正在加载更早消息…"
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 12) {
            rule
            Button(action: action) {
                HStack(spacing: 6) {
                    if loading {
                        PerchBusyIndicator(size: WorkbenchTheme.Reading.captionSize)
                        Text(loadingTitle)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: WorkbenchTheme.Reading.captionSize - 1, weight: .medium))
                        Text(title)
                    }
                }
                .font(.system(size: WorkbenchTheme.Reading.captionSize))
                .foregroundStyle(WorkbenchTheme.quiet)
                .lineLimit(1)
                .padding(.horizontal, 12).frame(height: 26)
                .background(Capsule().fill(hovered && enabled && !loading ? WorkbenchTheme.Fill.hover : WorkbenchTheme.Fill.surface))
                .overlay(Capsule().strokeBorder(WorkbenchTheme.Stroke.hairline, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(loading || !enabled)
            .opacity(enabled || loading ? 1 : 0.5)
            .onHover { hovered = $0 }
            .fixedSize()
            rule
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var rule: some View {
        Rectangle().fill(WorkbenchTheme.Stroke.hairline).frame(height: 1).frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}
