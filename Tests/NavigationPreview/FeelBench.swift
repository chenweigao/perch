import AppKit
import CryptoKit
import QuartzCore
import SwiftUI
import WorkbenchCore
import os

// Feel-loop FeelBench (tests-only). One scenario per process:
//   NAVIGATION_AUTORUN=feel FEEL_SCENARIO=S1|S2|S3|S4|S5|layout|visual
// It hosts the production ConversationScrollView and ConversationTranscript in
// a window the size of a maximized Perch window on a 14-inch MacBook Pro, and
// paces input with the window's display link: synthetic trackpad scroll events
// (phased drags, momentum flings) delivered through NSApp.sendEvent, scroller
// drags and turn jumps (S4), session switches (S5). The scenario window's
// display-link gaps, main-thread busy time and render probes go to feel.json in
// NAVIGATION_RESULTS. With NAVIGATION_VIRTUAL_DISPLAY=1 the window runs on the
// 2x 120 Hz virtual display; FEEL_REQUIRE_RIG=1 fails the run without it.
// Product code never reads any of these variables.

private let feelSignposts = OSLog(subsystem: "dev.agentworkbench.navigationqa", category: .pointsOfInterest)

enum FeelBench {
    static let environment = ProcessInfo.processInfo.environment
    static let requested = environment["NAVIGATION_AUTORUN"] == "feel"
    static let scenario = environment["FEEL_SCENARIO"] ?? "S1"
    static let dark = environment["FEEL_APPEARANCE"] == "dark"
    static let requireRig = environment["FEEL_REQUIRE_RIG"] == "1"
    static let directInput = environment["FEEL_INPUT"] == "direct"
    static let warpsCursor = environment["FEEL_CURSOR"] != "0"
    /// A maximized Perch window on a 14-inch MacBook Pro ("looks like 1512 x 982").
    static let contentSize = CGSize(width: 1400, height: 860)
    static let version = "feelbench-1"

    struct Definition {
        let turns: Int
        let summary: String
    }
    static let definitions: [String: Definition] = [
        "S1": .init(turns: 500, summary: "drag-rich: 28 two-finger drags without momentum (peak 1.6k-3k pt/s, 0.7-1.6k pt each), "
                    + "mostly upward from the tail into rows not yet measured, with reversals; about 24 s"),
        "S2": .init(turns: 2000, summary: "fling-rich: 6 flings (0.1 s touch then momentum, release 5k-9k pt/s, tau 0.5 s) "
                    + "upward from the tail through unmeasured rows, one downward; about 21 s"),
        "S3": .init(turns: 500, summary: "scroll-while-streaming: a reply streams 8 characters every 40 ms while the reader "
                    + "follows the tail, drags up two to three screens and back; about 22 s"),
        "S4": .init(turns: 2000, summary: "jump: scroller-knob drags from the tail to 30% and 5%, then 8 turn-rail jumps across "
                    + "the history; about 9 s"),
        "S5": .init(turns: 2000, summary: "switch: 6 switches between two pre-decoded 2000-turn sessions, 2.5 s apart; "
                    + "hitch time per second of the switching window"),
        "layout": .init(turns: 200, summary: "walk the whole document top to bottom and record every row height"),
        "visual": .init(turns: 500, summary: "capture the document at 2x on fixed turn anchors once the bitmap is stable"),
    ]
}

@MainActor
final class FeelModel: ObservableObject {
    @Published var conversation: KimiConversation?
    @Published var session = "feel-a"
    @Published var follow = true
}

struct FeelBenchView: View {
    @StateObject private var model = FeelModel()
    var body: some View {
        HStack(spacing: 0) {
            FeelSidebar()
            FeelTranscript(model: model)
        }
        .frame(width: FeelBench.contentSize.width, height: FeelBench.contentSize.height)
        .preferredColorScheme(FeelBench.dark ? .dark : .light)
        .task { await FeelRunner(model: model).run() }
    }
}

/// A static stand-in for the sidebar, so the transcript gets a real window's width.
private struct FeelSidebar: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<14, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    Text("长会话 \(index + 1) · FeelBench").font(.system(size: 13)).lineLimit(1)
                    Text("Kimi · 合成夹具").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }.padding(.horizontal, 12).frame(height: 52, alignment: .leading)
            }
            Spacer(minLength: 0)
        }.padding(.top, 12).frame(width: 260).frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Mirrors the production Kimi workspace transcript: process folds, follow
/// mode, the return-to-latest control and the scroll indicator while reading.
private struct FeelTranscript: View {
    @ObservedObject var model: FeelModel
    @State private var conversationScroll = ConversationScrollController()
    var body: some View {
        Group {
            ConversationScrollView(showsScrollIndicator: !model.follow, controller: conversationScroll, onScroll: { following in
                if model.follow != following { model.follow = following }
                ConversationReadingMemory.shared.following[model.session] = following
            }, onContentSizeChange: {
                if ConversationReadingMemory.shared.following[model.session] ?? true { conversationScroll.scrollTo("bottom", anchor: .bottom) }
            }, showsReturnToLatest: !model.follow, onReturnToLatest: {
                model.follow = true
                ConversationReadingMemory.shared.following[model.session] = true
                conversationScroll.scrollTo("bottom", anchor: .bottom)
            }) {
                if let conversation = model.conversation {
                    ConversationTranscript(messages: conversation.displayMessages, sessionId: model.session,
                                           isRunning: conversation.snapshot.session.busy,
                                           followsLatest: model.follow, foldsProcess: true)
                }
                Color.clear.frame(height: 1).conversationScrollAnchor("bottom")
            }
        }
    }
}

/// Display-link callbacks: vsync timestamps, target timestamps and the time the
/// callback ran. Not actor-isolated; it forwards each frame to the runner.
private final class FeelFrameClock: NSObject {
    var stamps: [Double] = [], targets: [Double] = [], called: [Double] = []
    var onFrame: (@MainActor (Double) -> Void)?
    @objc func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        stamps.append(link.timestamp); targets.append(link.targetTimestamp); called.append(now)
        MainActor.assumeIsolated { onFrame?(now) }
    }
}

/// Main-thread busy time: from each run-loop wake-up to the next wait, after
/// Core Animation's commit observer (order Int.max runs last).
private final class FeelBusyMeter {
    private(set) var intervals: [(Double, Double)] = []
    private var wake: Double?
    private var observer: CFRunLoopObserver?
    func start() {
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { [weak self] _, activity in
            guard let self else { return }
            let now = CACurrentMediaTime()
            if activity == .afterWaiting { self.wake = now }
            else if let wake = self.wake { self.intervals.append((wake, now)); self.wake = nil }
        }
        wake = CACurrentMediaTime()
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
    func stop() {
        if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
        if let wake { intervals.append((wake, CACurrentMediaTime())) }
        observer = nil; wake = nil
    }
    func busy(from start: Double, to end: Double) -> Double {
        intervals.reduce(0) { $0 + max(0, min($1.1, end) - max($1.0, start)) }
    }
}

/// +[NSEvent eventWithCGEvent:] leaves `window` nil, and AppKit drops a
/// window-less scroll event (WebKit's test EventSender works around the same
/// thing). For events this fixture creates, and only those, `window`,
/// `windowNumber` and `locationInWindow` answer the fixture window and the
/// pointer's window position, so dispatch, hit testing and the transcript's own
/// local scroll monitor treat them like trackpad events. Every other event goes
/// to the original implementation.
private enum FeelEventPatch {
    private static let lock = NSLock()
    private static var marked: [(id: ObjectIdentifier, frame: Int)] = []
    private static weak var window: NSWindow?
    private static var point = NSPoint.zero
    private static var patched: Set<ObjectIdentifier> = []

    /// Patch the class that actually implements each getter for `cls` (the
    /// event's concrete class may override NSEvent's); idempotent per class.
    static func install(for cls: AnyClass) {
        guard !patched.contains(ObjectIdentifier(cls)) else { return }
        patched.insert(ObjectIdentifier(cls))
        let windowSelector = #selector(getter: NSEvent.window)
        if let method = class_getInstanceMethod(cls, windowSelector) {
            typealias Getter = @convention(c) (AnyObject, Selector) -> Unmanaged<NSWindow>?
            let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
            let block: @convention(block) (AnyObject) -> Unmanaged<NSWindow>? = { event in
                if isMarked(event), let window = currentWindow() { return Unmanaged.passUnretained(window) }
                return original(event, windowSelector)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
        let numberSelector = #selector(getter: NSEvent.windowNumber)
        if let method = class_getInstanceMethod(cls, numberSelector) {
            typealias Getter = @convention(c) (AnyObject, Selector) -> Int
            let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
            let block: @convention(block) (AnyObject) -> Int = { event in
                if isMarked(event), let window = currentWindow() { return window.windowNumber }
                return original(event, numberSelector)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
        let locationSelector = #selector(getter: NSEvent.locationInWindow)
        if let method = class_getInstanceMethod(cls, locationSelector) {
            typealias Getter = @convention(c) (AnyObject, Selector) -> NSPoint
            let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
            let block: @convention(block) (AnyObject) -> NSPoint = { event in
                if isMarked(event) { return currentPoint() }
                return original(event, locationSelector)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }

    private static func isMarked(_ event: AnyObject) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !marked.isEmpty && marked.contains { $0.id == ObjectIdentifier(event) }
    }
    private static func currentWindow() -> NSWindow? { lock.lock(); defer { lock.unlock() }; return window }
    private static func currentPoint() -> NSPoint { lock.lock(); defer { lock.unlock() }; return point }

    static func mark(_ event: NSEvent, window target: NSWindow, point location: NSPoint, frame: Int) {
        lock.lock(); defer { lock.unlock() }
        window = target
        point = location
        marked.append((ObjectIdentifier(event), frame))
    }
    static func unmark(_ event: NSEvent) {
        lock.lock(); defer { lock.unlock() }
        marked.removeAll { $0.id == ObjectIdentifier(event) }
    }
    /// Posted events are dequeued within a frame or two; forget older marks.
    static func prune(before frame: Int) {
        lock.lock(); defer { lock.unlock() }
        marked.removeAll { $0.frame < frame }
    }
}

/// Synthetic trackpad input: continuous (pixel) scroll-wheel events with
/// gesture and momentum phases. `points` > 0 moves toward older content (up).
/// Delivery modes, most faithful first; calibration keeps the first that moves
/// the transcript by exactly the requested distance. (NSApp.postEvent is not
/// offered: queue coalescing replaces the event object, so the window patch
/// loses it and the mode would be chosen differently from run to run.)
///   send        NSApp.sendEvent: local monitors, then the window
///   view        hit test and scrollWheel(with:) on the view (no monitors)
///   direct      FEEL_INPUT=direct: move the clip view (no event at all)
@MainActor
private final class FeelInput {
    enum Phase { case began, changed, ended, momentumBegan, momentumChanged, momentumEnded }
    static let modes = FeelBench.directInput ? ["direct"] : ["send", "send", "view"]
    weak var window: NSWindow?
    weak var scroll: NSScrollView?
    var sign: CGFloat = 1
    var mode = "send"
    /// Set by calibration when posted momentum-phase events do not scroll: the
    /// momentum curve is then delivered as the tail of the touch gesture.
    var momentumAsDrag = false
    var frame = 0
    var posted = 0, monitored = 0
    private var monitor: Any?
    private var requested: CGFloat = 0
    private(set) var requestedAbs: CGFloat = 0

    func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.monitored += 1 }
            return event
        }
    }

    func remove() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

    /// The pointer: the middle of the transcript, in window coordinates.
    func windowPoint() -> NSPoint {
        guard let scroll else { return .zero }
        return scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
    }

    /// The same point in global display coordinates (origin at the top left of the primary screen).
    func point() -> CGPoint {
        guard let window else { return .zero }
        let onScreen = window.convertPoint(toScreen: windowPoint())
        return CGPoint(x: onScreen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - onScreen.y)
    }

    func tick() {
        frame += 1
        FeelEventPatch.prune(before: frame - 3)
    }

    func send(_ points: CGFloat, _ phase: Phase) {
        let delta = Int32((points * sign).rounded())
        requested += points
        requestedAbs += abs(points)
        posted += 1
        if mode == "direct" { direct(CGFloat(delta), phase); return }
        guard let window, let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                               wheel1: delta, wheel2: 0, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(delta))
        switch phase {
        case .began: event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        case .changed: event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        case .ended: event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)
        case .momentumBegan: event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        case .momentumChanged: event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        case .momentumEnded: event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 3)
        }
        event.location = point()
        guard let ns = NSEvent(cgEvent: event) else { return }
        if let cls = object_getClass(ns) { FeelEventPatch.install(for: cls) }
        let location = windowPoint()
        FeelEventPatch.mark(ns, window: window, point: location, frame: frame)
        switch mode {
        case "send":
            NSApp.sendEvent(ns)
        default:
            if let target = window.contentView?.hitTest(location) { target.scrollWheel(with: ns) }
        }
        FeelEventPatch.unmark(ns)
    }

    /// FEEL_INPUT=direct: move the clip view as AppKit's live scroll would,
    /// without the event path (no local monitors, no hit testing).
    private func direct(_ delta: CGFloat, _ phase: Phase) {
        guard let scroll else { return }
        if phase == .began { NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll) }
        if delta != 0 {
            let clip = scroll.contentView
            var bounds = clip.bounds
            bounds.origin.y -= delta * (scroll.documentView?.isFlipped == false ? -1 : 1)
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        }
        if phase == .ended || phase == .momentumEnded {
            NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll)
        }
    }

    var report: [String: Any] {
        ["mode": mode, "posted": posted, "seen_by_local_monitor": monitored, "sign": sign, "requested_points": requested,
         "requested_abs_points": requestedAbs, "momentum": momentumAsDrag ? "emulated-as-drag" : "momentum-phase-events"]
    }
}

/// One step of a scenario script, advanced once per display-link frame with
/// the seconds since it started; returns true when finished.
@MainActor
private final class FeelStep {
    let name: String
    let body: (Double) -> Bool
    init(_ name: String, _ body: @escaping (Double) -> Bool) { self.name = name; self.body = body }
}

@MainActor
final class FeelRunner: NSObject {
    private let model: FeelModel
    private var window: NSWindow?
    private var scroll: NSScrollView?
    private var document: NSView?
    private let clock = FeelFrameClock()
    private let meter = FeelBusyMeter()
    private let input = FeelInput()
    private var link: CADisplayLink?
    private var steps: [FeelStep] = []
    private var stepIndex = 0
    private var stepStart: Double?
    private var windowStart: Double?
    private var windowEnd: Double?
    private var finished: CheckedContinuation<Void, Never>?
    private var perFrame: [(Double) -> Void] = []
    private var stages: [String: Any] = [:]
    private var counters: [String: Any] = [:]
    private var notes: [String: Any] = [:]
    private var signpost = OSSignpostID(log: feelSignposts)
    private var lastTop: CGFloat?
    private var travel: [String: CGFloat] = [:]

    init(model: FeelModel) { self.model = model }

    func run() async {
        var result: [String: Any] = ["scenario": FeelBench.scenario, "version": FeelBench.version,
                                     "commit": Bundle.main.object(forInfoDictionaryKey: "PerchSourceCommit") as? String ?? "unknown",
                                     "macos": ProcessInfo.processInfo.operatingSystemVersionString,
                                     "definition": FeelBench.definitions[FeelBench.scenario]?.summary ?? ""]
        if let url = Bundle.main.url(forResource: "build", withExtension: "json"), let data = try? Data(contentsOf: url),
           let build = try? JSONSerialization.jsonObject(with: data) { result["build"] = build }
        if FeelBench.dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        do {
            try await prepareWindow()
            result["rig"] = rig()
            switch FeelBench.scenario {
            case "S1", "S2", "S3", "S4", "S5": result.merge(try await measure(FeelBench.scenario)) { a, _ in a }
            case "layout": result.merge(try await layoutWalk()) { a, _ in a }
            case "visual": result.merge(try await visualCapture()) { a, _ in a }
            default: throw NavigationError("unknown FEEL_SCENARIO \(FeelBench.scenario)")
            }
            result["status"] = "passed"
        } catch {
            result["status"] = "failed"
            result["error"] = error.localizedDescription
        }
        result["rss_mb_at_exit"] = Self.residentMB()
        if let folder = FeelBench.environment["NAVIGATION_RESULTS"] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("feel.json"), options: .atomic)
            }
        }
        FileHandle.standardError.write(Data("FEEL \(FeelBench.scenario) \(result["status"] ?? "?") \(result["error"] ?? "")\n".utf8))
        if FeelBench.environment["NAVIGATION_AUTOQUIT"] != nil { exit(result["status"] as? String == "passed" ? 0 : 1) }
    }

    // MARK: Rig and mounting

    private func prepareWindow() async throws {
        let deadline = CACurrentMediaTime() + 30
        var ready: Double?
        while CACurrentMediaTime() < deadline {
            if let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
                self.window = window
                let onRig = window.backingScaleFactor >= 2 && (window.screen?.maximumFramesPerSecond ?? 0) >= 120
                if onRig || !(FeelBench.requireRig || VirtualDisplayProbe.requested) {
                    // Let the move to the new screen and its backing change settle.
                    if let ready, CACurrentMediaTime() - ready > 1.5 { return }
                    if ready == nil { ready = CACurrentMediaTime() }
                } else { ready = nil }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw NavigationError("rig not ready: backing \(window?.backingScaleFactor ?? 0), screen fps \(window?.screen?.maximumFramesPerSecond ?? 0)")
    }

    private func rig() -> [String: Any] {
        let screen = window?.screen
        return ["backing_scale": window?.backingScaleFactor ?? 0, "screen_max_fps": screen?.maximumFramesPerSecond ?? 0,
                "screen_points": screen.map { "\(Int($0.frame.width))x\(Int($0.frame.height))" } ?? "",
                "virtual_display": VirtualDisplayProbe.requested,
                "window_content_points": "\(Int(FeelBench.contentSize.width))x\(Int(FeelBench.contentSize.height))"]
    }

    private func pump() async {
        try? await Task.sleep(for: .milliseconds(8))
        guard let content = window?.contentView else { return }
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        CATransaction.flush()
    }

    private func locate() -> Bool {
        guard let content = window?.contentView, let document = ConversationTranscript.document(in: content),
              let scroll = document.enclosingScrollView else { return false }
        self.document = document
        self.scroll = scroll
        input.window = window
        input.scroll = scroll
        return true
    }

    private var documentHeight: CGFloat { scroll?.documentView?.frame.height ?? 0 }
    private var viewportHeight: CGFloat { scroll?.contentView.bounds.height ?? 0 }
    private var maxTop: CGFloat { max(0, documentHeight - viewportHeight) }

    /// Distance from the document's top edge to the viewport's top edge.
    private var top: CGFloat {
        guard let scroll else { return 0 }
        let y = scroll.contentView.bounds.minY
        return scroll.documentView?.isFlipped == false ? maxTop - y : y
    }

    private func setTop(_ value: CGFloat) {
        guard let scroll else { return }
        let target = min(max(0, value), maxTop)
        let clip = scroll.contentView
        let y = scroll.documentView?.isFlipped == false ? maxTop - target : target
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scroll.reflectScrolledClipView(clip)
    }

    /// Waits until the document exists, its height has not changed for
    /// `frames` pumps and no visible row is unmounted.
    private func settle(timeout: Double, frames: Int = 20) async -> Bool {
        var last: CGFloat = -1, stable = 0
        let deadline = CACurrentMediaTime() + timeout
        while CACurrentMediaTime() < deadline {
            await pump()
            guard locate(), let document else { stable = 0; continue }
            let height = documentHeight
            if height == last, ConversationTranscript.missingVisibleRows(in: document).isEmpty {
                stable += 1
                if stable >= frames { return true }
            } else { stable = 0 }
            last = height
        }
        return false
    }

    private func mount(_ conversation: KimiConversation, session: String) async throws {
        ConversationReadingMemory.shared.following[session] = true
        model.follow = true
        model.session = session
        model.conversation = conversation
        guard await settle(timeout: 60) else { throw NavigationError("transcript did not settle after mounting \(session)") }
    }

    private func toTail() async throws {
        setTop(maxTop)
        guard await settle(timeout: 10, frames: 10) else { throw NavigationError("tail did not settle") }
        guard maxTop - top <= 1 else { throw NavigationError("not at the tail: top \(top) of \(maxTop)") }
    }

    // MARK: Display-link script engine

    private func play(_ script: [FeelStep], measured: Bool) async {
        steps = script
        stepIndex = 0
        stepStart = nil
        clock.onFrame = { [weak self] now in self?.frame(now, measured: measured) }
        if link == nil, let scroll {
            let link = scroll.displayLink(target: clock, selector: #selector(FeelFrameClock.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        lastTop = nil
        travel = [:]
        await withCheckedContinuation { finished = $0 }
        clock.onFrame = nil
    }

    private func stopLink() { link?.invalidate(); link = nil }

    private func frame(_ now: Double, measured: Bool) {
        input.tick()
        let position = top
        if let lastTop, stepIndex < steps.count {
            travel[steps[stepIndex].name, default: 0] += abs(position - lastTop)
        }
        lastTop = position
        for driver in perFrame { driver(now) }
        guard stepIndex < steps.count else { return }
        if stepStart == nil {
            stepStart = now
            if measured, windowStart == nil { beginWindow(now) }
        }
        guard steps[stepIndex].body(now - stepStart!) else { return }
        stepIndex += 1
        stepStart = nil
        if stepIndex == steps.count {
            if measured { endWindow(now) }
            finished?.resume()
            finished = nil
        }
    }

    private func beginWindow(_ now: Double) {
        windowStart = now
        NavigationRenderMetrics.stages = [:]
        NavigationRenderMetrics.counters = [:]
        meter.start()
        FeelCensus.start()
        os_signpost(.begin, log: feelSignposts, name: "FeelWindow", signpostID: signpost, "%{public}s", FeelBench.scenario)
    }

    private func endWindow(_ now: Double) {
        windowEnd = now
        meter.stop()
        FeelCensus.stop()
        os_signpost(.end, log: feelSignposts, name: "FeelWindow", signpostID: signpost)
        stages = NavigationRenderMetrics.report
        counters = NavigationRenderMetrics.counterReport
    }

    private func pause(_ seconds: Double) -> FeelStep { FeelStep("pause") { $0 >= seconds } }

    private func action(_ name: String, _ body: @escaping () -> Void) -> FeelStep {
        FeelStep(name) { _ in body(); return true }
    }

    /// A finger drag without momentum: position follows (1 - cos(pi t / T)) / 2,
    /// so velocity rises and falls smoothly and peaks at `peak` pt/s.
    private func drag(_ distance: CGFloat, peak: CGFloat) -> FeelStep {
        let duration = Double(.pi * abs(distance) / (2 * peak))
        var sent: CGFloat = 0
        var began = false
        return FeelStep("drag") { [unowned self] elapsed in
            let progress = min(1, elapsed / duration)
            let position = (distance * CGFloat(1 - cos(.pi * progress)) / 2).rounded(.towardZero)
            let delta = position - sent
            if !began { input.send(delta, .began); began = true; sent += delta }
            else if delta != 0 { input.send(delta, .changed); sent += delta }
            guard progress >= 1 else { return false }
            if distance - sent != 0 { input.send(distance - sent, .changed); sent = distance }
            input.send(0, .ended)
            return true
        }
    }

    /// A flick: 0.1 s of touch while velocity ramps to `release`, then momentum
    /// events whose velocity decays as exp(-t / tau) until it drops below 15 pt/s.
    private func fling(_ direction: CGFloat, release: CGFloat, tau: Double = 0.5) -> [FeelStep] {
        let ramp = 0.1
        let touch = (direction * release * CGFloat(ramp) / 2).rounded()
        var sent: CGFloat = 0
        var began = false
        let press = FeelStep("fling-touch") { [unowned self] elapsed in
            let t = min(ramp, elapsed)
            let position = (direction * release * CGFloat(t * t / (2 * ramp))).rounded(.towardZero)
            let delta = position - sent
            if !began { input.send(delta, .began); began = true; sent += delta }
            else if delta != 0 { input.send(delta, .changed); sent += delta }
            guard elapsed >= ramp else { return false }
            if touch - sent != 0 { input.send(touch - sent, .changed); sent = touch }
            if !input.momentumAsDrag { input.send(0, .ended) }
            return true
        }
        let duration = tau * log(Double(release) / 15)
        let glide = (direction * release * CGFloat(tau * (1 - exp(-duration / tau)))).rounded()
        var glided: CGFloat = 0
        var started = false
        let momentum = FeelStep("fling-momentum") { [unowned self] elapsed in
            let t = min(duration, elapsed)
            let position = (direction * release * CGFloat(tau * (1 - exp(-t / tau)))).rounded(.towardZero)
            let delta = position - glided
            let asDrag = input.momentumAsDrag
            if !started { input.send(delta, asDrag ? .changed : .momentumBegan); started = true; glided += delta }
            else if delta != 0 { input.send(delta, asDrag ? .changed : .momentumChanged); glided += delta }
            guard elapsed >= duration else { return false }
            if glide - glided != 0 { input.send(glide - glided, asDrag ? .changed : .momentumChanged); glided = glide }
            input.send(0, asDrag ? .ended : .momentumEnded)
            return true
        }
        return [press, momentum]
    }

    /// A scroller-knob drag: the clip view follows the knob each frame and the
    /// live-scroll notifications bracket it, as NSScroller tracking posts them.
    private func knob(to fraction: CGFloat, over seconds: Double) -> FeelStep {
        var from: CGFloat?
        return FeelStep("knob") { [unowned self] elapsed in
            guard let scroll else { return true }
            if from == nil {
                from = top
                NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scroll)
            }
            let p = min(1, elapsed / seconds)
            let eased = CGFloat(p * p * (3 - 2 * p))
            setTop(from! + (fraction * maxTop - from!) * eased)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            guard p >= 1 else { return false }
            NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: scroll)
            return true
        }
    }

    // MARK: Input check

    /// Before measuring, prove that a synthetic drag moves the transcript by the
    /// requested distance, pick the most faithful delivery mode that does (send
    /// is tried twice before view), and learn the sign. Every move is a drag, as
    /// a reader would make it: a programmatic jump leaves the transcript's
    /// reading anchor behind, and the next gesture snaps back to it.
    private func calibrate() async throws -> [String: Any] {
        input.install()
        var attempts: [[String: Any]] = []
        for mode in FeelInput.modes {
            input.mode = mode
            input.sign = 1
            // Leave the tail by 600 pt; this also ends follow mode as a reader's drag does.
            await play([drag(600, peak: 1500), pause(0.4)], measured: false)
            _ = await settle(timeout: 5, frames: 6)
            let before = top
            let seenBefore = input.monitored
            await play([drag(240, peak: 1200), pause(0.4)], measured: false)
            _ = await settle(timeout: 5, frames: 6)
            let moved = top - before
            attempts.append(["mode": mode, "moved": moved, "monitor_events": input.monitored - seenBefore,
                             "start_above_tail": maxTop - before])
            let verified = abs(abs(moved) - 240) <= 6
            if verified, moved > 0 { input.sign = -1 }
            var momentum: [String: Any] = [:]
            if verified { momentum = try await calibrateMomentum() }
            // Back to the tail with a drag that overshoots it, so follow mode resumes as it would for a reader.
            await play([drag(-(maxTop - top + 300), peak: 2500), pause(0.5)], measured: false)
            _ = await settle(timeout: 5, frames: 10)
            if verified {
                return ["verified": true, "mode": mode, "sign": input.sign, "attempts": attempts,
                        "monitor_saw_events": input.monitored - seenBefore > 0, "momentum": momentum]
            }
        }
        throw NavigationError("synthetic scroll did not move the transcript by 240 pt in any mode: \(attempts)")
    }

    /// AppKit applies the momentum-phase events a trackpad's system momentum
    /// produces; it may ignore synthetic ones. Check with a short fling: if the
    /// momentum step moves the transcript less than 80% of its glide, deliver the
    /// momentum curve as the tail of the touch gesture (the drag path, whose
    /// deltas calibration has just verified) and record that in the report.
    private func calibrateMomentum() async throws -> [String: Any] {
        input.momentumAsDrag = false
        _ = await settle(timeout: 5, frames: 6)
        await play(fling(-1, release: 2000, tau: 0.15) + [pause(0.4)], measured: false)
        let glide = (2000 * 0.15 * (1 - 15.0 / 2000)).rounded()
        let moved = Double(travel["fling-momentum"] ?? 0)
        input.momentumAsDrag = moved < 0.8 * glide
        return ["momentum_step_travel": moved, "expected_glide": glide, "momentum_as_drag": input.momentumAsDrag]
    }

    /// FEEL_PROFILE_HANDSHAKE=1 (attribution jobs): write `ready`, then wait up to
    /// 90 s for the job to attach Time Profiler and create `go`.
    private func profilerHandshake() async throws {
        guard FeelBench.environment["FEEL_PROFILE_HANDSHAKE"] == "1",
              let folder = FeelBench.environment["NAVIGATION_RESULTS"] else { return }
        let ready = URL(fileURLWithPath: folder).appendingPathComponent("ready")
        let go = URL(fileURLWithPath: folder).appendingPathComponent("go")
        try Data("\(ProcessInfo.processInfo.processIdentifier)\n".utf8).write(to: ready)
        let deadline = CACurrentMediaTime() + 90
        while !FileManager.default.fileExists(atPath: go.path) {
            guard CACurrentMediaTime() < deadline else { throw NavigationError("profiler handshake timed out") }
            try await Task.sleep(for: .milliseconds(100))
        }
        _ = await settle(timeout: 5, frames: 10)
    }

    // MARK: Scenarios

    private func measure(_ id: String) async throws -> [String: Any] {
        let definition = FeelBench.definitions[id]!
        let turns = Int(FeelBench.environment["FEEL_TURNS"] ?? "") ?? definition.turns
        let started = CACurrentMediaTime()
        let a = try FeelHistory.conversation(turns: turns, salt: "feel-a:", session: "feel-a", streaming: id == "S3")
        FeelHistory.seedExpansions(turns: turns, salt: "feel-a:", session: "feel-a")
        var b: KimiConversation?
        if id == "S5" {
            b = try FeelHistory.conversation(turns: turns, salt: "feel-b:", session: "feel-b")
            FeelHistory.seedExpansions(turns: turns, salt: "feel-b:", session: "feel-b")
        }
        notes["fixture_build_ms"] = (CACurrentMediaTime() - started) * 1000
        let mountStart = CACurrentMediaTime()
        try await mount(a, session: "feel-a")
        notes["mount_ms"] = (CACurrentMediaTime() - mountStart) * 1000
        try await toTail()
        var cursor = false
        if FeelBench.warpsCursor { cursor = CGWarpMouseCursorPosition(input.point()) == .success }
        let calibration = try await calibrate()
        try await toTail()
        ConversationReadingMemory.shared.following[model.session] = true
        if !model.follow { model.follow = true }
        _ = await settle(timeout: 5, frames: 10)
        try await profilerHandshake()
        let heightBefore = documentHeight
        var script: [FeelStep] = []
        switch id {
        case "S1": script = scriptS1()
        case "S2": script = scriptS2()
        case "S3": script = scriptS3()
        case "S4": script = try scriptS4(turns: turns)
        default: script = scriptS5(a: a, b: b!)
        }
        script.append(pause(0.5))
        await play(script, measured: true)
        stopLink()
        perFrame = []
        input.remove()
        let settled = await settle(timeout: 8, frames: 10)
        var detail = frameMetrics()
        detail["turns"] = turns
        detail["input"] = input.report.merging(["calibration": calibration, "cursor_warped": cursor]) { a, _ in a }
        detail["blame"] = blame()
        detail["counters_top"] = topCounters()
        if FeelCensus.enabled { detail["census"] = FeelCensus.report() }
        detail["doc_height_before"] = heightBefore
        detail["travel_points_by_step"] = travel.mapValues { Double($0) }
        detail["travel_points"] = Double(travel.values.reduce(0, +))
        detail["settled_after"] = settled
        detail["notes"] = notes
        guard let metrics = detail.removeValue(forKey: "metrics") as? [String: Double] else {
            throw NavigationError("scenario window recorded no frames")
        }
        var all = metrics
        all["rss_mb"] = Self.residentMB()
        all["doc_height_settled"] = documentHeight
        return ["metrics": all, "detail": detail]
    }

    /// S1: 28 drags, mostly upward, with reversals every few strokes.
    private func scriptS1() -> [FeelStep] {
        let distances: [CGFloat] = [900, 1300, 700, 1100, 1600, 800, 1200, 1000]
        let peaks: [CGFloat] = [1600, 2400, 2000, 3000]
        let pauses = [0.12, 0.25, 0.18, 0.3]
        var script: [FeelStep] = []
        for index in 0..<28 {
            let down = index % 4 == 3 || index % 10 == 9
            script.append(drag((down ? -1 : 1) * distances[index % 8], peak: peaks[index % 4]))
            script.append(pause(pauses[index % 4]))
        }
        return script
    }

    /// S2: flings from the tail into rows that have never been measured.
    private func scriptS2() -> [FeelStep] {
        let releases: [CGFloat] = [5000, 8000, 6500, 9000, 7000, 5500]
        var script: [FeelStep] = []
        for (index, release) in releases.enumerated() {
            script += fling(index == 4 ? -1 : 1, release: release)
            script.append(pause(0.35))
        }
        return script
    }

    /// S3: the reply streams for the whole window; the reader follows, scrolls
    /// back two or three screens, returns to the tail and follows again.
    private func scriptS3() -> [FeelStep] {
        let chunks = FeelHistory.streamChunks()
        var applied = 0
        perFrame.append { [unowned self] now in
            guard let start = windowStart else { return }
            let due = min(chunks.count, Int((now - start) / 0.04) + 1)
            while applied < due {
                if let event = try? FeelHistory.deltaEvent(session: "feel-a", offset: chunks[applied].offset, text: chunks[applied].text) {
                    _ = model.conversation?.apply(event)
                }
                applied += 1
            }
            notes["stream_chunks_applied"] = applied
        }
        var script: [FeelStep] = [pause(3)]
        for cycle in 0..<3 {
            let up: CGFloat = [1400, 1900, 1100][cycle]
            script += [drag(up * 0.6, peak: 2000), pause(0.6), drag(up * 0.4, peak: 1600), pause(1.2),
                       drag(-(up + 400), peak: 2400), pause(2.2)]
        }
        return script
    }

    /// S4: scroller-knob drags, then jumps through the turn rail.
    private func scriptS4(turns: Int) throws -> [FeelStep] {
        guard let document, let navigator = ConversationTranscript.navigator(in: document) else {
            throw NavigationError("missing turn navigator")
        }
        var script: [FeelStep] = [knob(to: 0.3, over: 0.9), pause(0.5), knob(to: 0.05, over: 0.6), pause(0.5)]
        let targets = [0.95, 0.06, 0.75, 0.3, 0.5, 0.02, 0.88, 0.15].map { Int(Double(turns - 1) * $0) }
        notes["jump_turns"] = targets
        for turn in targets {
            script.append(action("jump") { navigator.select(turn) })
            script.append(pause(0.7))
        }
        return script
    }

    /// S5: alternate between two long sessions; every switch lands at the tail.
    private func scriptS5(a: KimiConversation, b: KimiConversation) -> [FeelStep] {
        var script: [FeelStep] = []
        var switches: [Double] = []
        for index in 0..<6 {
            let (session, conversation) = index % 2 == 0 ? ("feel-b", b) : ("feel-a", a)
            script.append(action("switch") { [unowned self] in
                switches.append(CACurrentMediaTime())
                notes["switch_times"] = switches
                ConversationReadingMemory.shared.following[session] = true
                model.follow = true
                model.session = session
                model.conversation = conversation
            })
            script.append(pause(2.5))
        }
        return script
    }

    // MARK: Metrics

    private func frameMetrics() -> [String: Any] {
        guard let start = windowStart, let end = windowEnd else { return [:] }
        var stamps: [Double] = [], intervals: [Double] = [], calledInWindow: [Double] = []
        for index in clock.called.indices where clock.called[index] >= start && clock.called[index] <= end {
            stamps.append(clock.stamps[index])
            calledInWindow.append(clock.called[index])
            intervals.append((clock.targets[index] - clock.stamps[index]) * 1000)
        }
        guard stamps.count > 2 else { return [:] }
        let interval = intervals.sorted()[intervals.count / 2]
        let gaps = zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }
        let hitches = gaps.filter { $0 > 1.5 * interval }
        let seconds = end - start
        let busy = meter.busy(from: start, to: end) * 1000
        let refresh = interval > 0 ? 1000 / interval : 0
        let sorted = gaps.sorted()
        let metrics: [String: Double] = [
            "hitch_ms_per_s": hitches.reduce(0) { $0 + $1 - interval } / seconds,
            "p99_gap_ms": sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))],
            "worst_gap_ms": sorted.last ?? 0,
            "main_ms_per_frame": busy / max(1, seconds * refresh),
        ]
        var switches: [[String: Any]] = []
        if let times = notes["switch_times"] as? [Double] {
            // From a switch to the first frame that closes three consecutive non-hitch gaps.
            for time in times {
                var settledAt: Double?
                var calm = 0
                var previous: Double?
                for (index, stamp) in stamps.enumerated() where calledInWindow[index] >= time {
                    if let previous, (stamp - previous) * 1000 <= 1.5 * interval { calm += 1 } else { calm = 0 }
                    if calm == 3 { settledAt = calledInWindow[index]; break }
                    previous = stamp
                }
                switches.append(["switch_to_calm_ms": settledAt.map { ($0 - time) * 1000 } ?? -1])
            }
        }
        return ["metrics": metrics, "frames": stamps.count, "hitches": hitches.count, "interval_ms": interval,
                "refresh_hz": refresh, "window_s": seconds, "busy_ms": busy,
                "backing_scale": window?.backingScaleFactor ?? 0, "switches": switches]
    }

    private func blame() -> [[String: Any]] {
        stages.compactMap { key, value -> [String: Any]? in
            guard let entry = value as? [String: Any], let ms = entry["ms"] as? Double else { return nil }
            return ["stage": key, "ms": ms, "count": entry["count"] ?? 0]
        }.sorted { ($0["ms"] as? Double ?? 0) > ($1["ms"] as? Double ?? 0) }.prefix(12).map { $0 }
    }

    private func topCounters() -> [[String: Any]] {
        counters.compactMap { key, value -> [String: Any]? in
            guard let count = value as? Int else { return nil }
            return ["counter": key, "count": count]
        }.sorted { ($0["count"] as? Int ?? 0) > ($1["count"] as? Int ?? 0) }.prefix(15).map { $0 }
    }

    static func residentMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
    }

    // MARK: Layout gate

    /// Visit the whole document so every row is measured; record each row's
    /// height. Two builds with identical output lay the document out identically.
    private func layoutWalk() async throws -> [String: Any] {
        let turns = Int(FeelBench.environment["FEEL_TURNS"] ?? "") ?? FeelBench.definitions["layout"]!.turns
        let conversation = try FeelHistory.conversation(turns: turns, salt: "feel-a:", session: "feel-a")
        FeelHistory.seedExpansions(turns: turns, salt: "feel-a:", session: "feel-a")
        try await mount(conversation, session: "feel-a")
        guard let document else { throw NavigationError("missing document") }
        ConversationReadingMemory.shared.following["feel-a"] = false
        model.follow = false
        setTop(0)
        var heights: [String: CGFloat] = [:]
        var missing = 0, steps = 0, endPasses = 0
        while steps < 50_000 {
            var previous: [String: CGFloat] = [:], stable = 0
            for _ in 0..<60 {
                await pump()
                var current: [String: CGFloat] = [:]
                for row in document.subviews where !row.isHidden {
                    if let id = row.identifier?.rawValue { current[id] = (row.frame.height * 2).rounded() / 2 }
                }
                stable = current == previous ? stable + 1 : 0
                previous = current
                if stable >= 3 { break }
            }
            heights.merge(previous) { _, new in new }
            missing += ConversationTranscript.missingVisibleRows(in: document).count
            if maxTop - top <= 1 {
                endPasses += 1
                if endPasses >= 3 { break }
            } else { endPasses = 0 }
            setTop(top + viewportHeight * 0.9)
            steps += 1
        }
        let rows = ConversationTranscript.rowIdentifiers(in: document)
        let ordered = rows.map { ($0.id, heights[$0.id] ?? -1) }
        let digest = SHA256.hash(data: Data(ordered.map { "\($0.0)\t\($0.1)\n" }.joined().utf8))
            .map { String(format: "%02x", $0) }.joined()
        return ["layout": ["rows_total": rows.count, "rows_measured": ordered.filter { $0.1 >= 0 }.count,
                           "document_height": documentHeight, "heights_sha256": digest, "walk_steps": steps,
                           "missing_visible_samples": missing, "turns": turns,
                           "row_heights": ordered.map { [$0.0, $0.1] as [Any] }]]
    }

    // MARK: Visual gate

    private func capture() -> (NSBitmapImageRep, String)? {
        guard let document else { return nil }
        let rect = document.visibleRect.integral
        guard rect.width > 0, rect.height > 0, let rep = document.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        document.cacheDisplay(in: rect, to: rep)
        guard let bytes = rep.bitmapData else { return nil }
        let data = Data(bytes: bytes, count: rep.bytesPerRow * rep.pixelsHigh)
        return (rep, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    private func visualCapture() async throws -> [String: Any] {
        let turns = Int(FeelBench.environment["FEEL_TURNS"] ?? "") ?? FeelBench.definitions["visual"]!.turns
        let conversation = try FeelHistory.conversation(turns: turns, salt: "feel-a:", session: "feel-a")
        FeelHistory.seedExpansions(turns: turns, salt: "feel-a:", session: "feel-a")
        try await mount(conversation, session: "feel-a")
        guard let document, let navigator = ConversationTranscript.navigator(in: document) else {
            throw NavigationError("missing turn navigator")
        }
        let appearance = FeelBench.dark ? "dark" : "light"
        let folder = URL(fileURLWithPath: FeelBench.environment["NAVIGATION_RESULTS"] ?? NSTemporaryDirectory())
            .appendingPathComponent("visual-\(appearance)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var captures: [[String: Any]] = []
        for anchor in FeelHistory.visualAnchors(turns: turns) {
            navigator.select(anchor.turn)
            _ = await settle(timeout: 10, frames: 10)
            var last = "", repeats = 0, attempts = 0
            var image: NSBitmapImageRep?
            while attempts < 80 {
                attempts += 1
                await pump()
                try await Task.sleep(for: .milliseconds(100))
                guard let (rep, sha) = capture() else { continue }
                repeats = sha == last ? repeats + 1 : 0
                last = sha
                image = rep
                if repeats >= 2 { break }
            }
            guard let image, repeats >= 2 else { throw NavigationError("anchor \(anchor.label) never rendered a stable bitmap") }
            let name = "\(anchor.label).png"
            try image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name))
            captures.append(["anchor": anchor.label, "turn": anchor.turn, "sha256": last, "file": "visual-\(appearance)/\(name)",
                             "pixels": "\(image.pixelsWide)x\(image.pixelsHigh)", "captures_until_stable": attempts])
        }
        return ["visual": ["appearance": appearance, "turns": turns, "captures": captures]]
    }
}
