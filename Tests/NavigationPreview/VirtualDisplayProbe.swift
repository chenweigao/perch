// Feel-loop Phase 0 probe (tests-only): can this Mac host a 2x, 120 Hz
// virtual display whose display link a benchmark can measure? Uses the private
// CoreGraphics CGVirtualDisplay classes through the Objective-C runtime.
// Runs only when NAVIGATION_VIRTUAL_DISPLAY=1; writes virtual-display.json.
import AppKit
import CoreGraphics
import QuartzCore

final class VirtualDisplayProbe: NSObject {
    static let requested = ProcessInfo.processInfo.environment["NAVIGATION_VIRTUAL_DISPLAY"] == "1"
    static let shared = VirtualDisplayProbe()

    private typealias SendAlloc = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias SendObj = @convention(c) (AnyObject, Selector, AnyObject) -> Unmanaged<AnyObject>?
    private typealias SendBoolObj = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
    private typealias SendModeInit = @convention(c) (AnyObject, Selector, UInt32, UInt32, Double) -> Unmanaged<AnyObject>?

    private let environment = ProcessInfo.processInfo.environment
    private lazy var pixelWidth = UInt32(environment["VD_PW"] ?? "") ?? 3024
    private lazy var pixelHeight = UInt32(environment["VD_PH"] ?? "") ?? 1964
    private lazy var refreshHz = Double(environment["VD_HZ"] ?? "") ?? 120
    private var msgSend: UnsafeMutableRawPointer?
    private var display: AnyObject?
    private var displayID: CGDirectDisplayID = 0
    private var screen: NSScreen?
    private var window: NSWindow?
    private var scrollView: NSScrollView?
    private var link: CADisplayLink?
    private var samples: [(stamp: CFTimeInterval, target: CFTimeInterval, scrolling: Bool)] = []
    private var scrolling = false
    private var offset: CGFloat = 0
    private var modeChangeTried = false
    private var finished = false
    private var lines: [String] = []

    private func note(_ line: String) {
        lines.append(line)
        FileHandle.standardError.write(Data(("VDPROBE " + line + "\n").utf8))
    }

    /// Host mode: keep the virtual display for the whole run and move the
    /// fixture's window onto it, so an autorun scenario renders at 2x/120 Hz.
    private var hosting = false
    func host() {
        hosting = true
        note("screens_before \(describeScreens())")
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "objc_msgSend") else { return note("no_objc_msgSend") }
        msgSend = symbol
        guard createDisplay() else { return note("create_failed") }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for delay in [0.3, 1.0, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.screensChanged() }
        }
    }

    private var adopted = false
    private func adoptFixtureWindows(on screen: NSScreen) {
        guard !adopted else { return }
        let windows = NSApp.windows.filter { $0.isVisible && !($0 is NSPanel) }
        guard !windows.isEmpty else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.adoptFixtureWindows(on: screen) }
            return
        }
        adopted = true
        for window in windows {
            let size = window.frame.size
            let origin = NSPoint(x: screen.frame.minX + max(0, (screen.frame.width - size.width) / 2),
                                 y: screen.frame.minY + max(0, (screen.frame.height - size.height) / 2))
            window.setFrame(NSRect(origin: origin, size: size), display: true)
            note("hosted window=\(Int(size.width))x\(Int(size.height)) screen=\(window.screen.flatMap(screenNumber) ?? 0) backing=\(window.backingScaleFactor)")
        }
        writeRig(status: "hosted")
    }

    private func writeRig(status: String) {
        let rig: [String: Any] = ["status": status, "display_id": displayID, "backing_scale": screen?.backingScaleFactor ?? 0,
                                  "max_fps": screen?.maximumFramesPerSecond ?? 0, "requested_pixels": "\(pixelWidth)x\(pixelHeight)",
                                  "requested_hz": refreshHz, "notes": lines]
        guard let folder = environment["NAVIGATION_RESULTS"],
              let data = try? JSONSerialization.data(withJSONObject: rig, options: [.sortedKeys]) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("virtual-display.json"))
    }

    func start() {
        note("screens_before \(describeScreens())")
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.0) { [weak self] in self?.finish(status: "timeout") }
        guard let handle = dlopen(nil, RTLD_NOW), let symbol = dlsym(handle, "objc_msgSend") else {
            return finish(status: "no_objc_msgSend")
        }
        msgSend = symbol
        guard createDisplay() else { return finish(status: "create_failed") }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.screensChanged() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in self?.screensChanged() }
    }

    private func set(_ object: NSObject, _ key: String, _ value: Any) -> Bool {
        let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
        guard object.responds(to: NSSelectorFromString(setter)) else { note("missing_setter \(setter)"); return false }
        object.setValue(value, forKey: key)
        return true
    }

    private func selectors(of cls: AnyClass) -> String {
        var count: UInt32 = 0
        guard let list = class_copyMethodList(cls, &count) else { return "" }
        defer { free(list) }
        return (0..<Int(count)).map { NSStringFromSelector(method_getName(list[$0])) }.sorted().joined(separator: ",")
    }

    private func createDisplay() -> Bool {
        guard let msgSend else { return false }
        let names = ["CGVirtualDisplayDescriptor", "CGVirtualDisplayMode", "CGVirtualDisplaySettings", "CGVirtualDisplay"]
        let classes = names.map { NSClassFromString($0) }
        guard let descClass = classes[0] as? NSObject.Type, let modeClass = classes[1],
              let settingsClass = classes[2] as? NSObject.Type, let displayClass = classes[3] else {
            note("classes_missing \(zip(names, classes).map { "\($0)=\($1 != nil)" }.joined(separator: ","))")
            return false
        }
        let descriptor = descClass.init()
        var ok = set(descriptor, "name", "Perch FeelBench")
        ok = set(descriptor, "maxPixelsWide", NSNumber(value: pixelWidth)) && ok
        ok = set(descriptor, "maxPixelsHigh", NSNumber(value: pixelHeight)) && ok
        ok = set(descriptor, "sizeInMillimeters", NSValue(size: NSSize(width: 302, height: 196))) && ok
        ok = set(descriptor, "productID", NSNumber(value: UInt32(0xF33B))) && ok
        ok = set(descriptor, "vendorID", NSNumber(value: UInt32(0x3A1B))) && ok
        ok = set(descriptor, "serialNum", NSNumber(value: UInt32(1))) && ok
        ok = set(descriptor, "queue", DispatchQueue.main) && ok
        if !ok { note("descriptor_selectors \(selectors(of: descClass))") }

        let sendAlloc = unsafeBitCast(msgSend, to: SendAlloc.self)
        let alloc = NSSelectorFromString("alloc")
        guard let rawDisplay = sendAlloc(displayClass, alloc)?.takeUnretainedValue(),
              let created = unsafeBitCast(msgSend, to: SendObj.self)(rawDisplay, NSSelectorFromString("initWithDescriptor:"), descriptor)?.takeRetainedValue() else {
            note("init_display_failed"); return false
        }
        display = created
        if let number = (created as? NSObject)?.value(forKey: "displayID") as? NSNumber { displayID = number.uint32Value }
        note("virtual_display_id \(displayID)")

        let modeInit = NSSelectorFromString("initWithWidth:height:refreshRate:")
        var modes: [AnyObject] = []
        for (width, height) in [(pixelWidth, pixelHeight), (pixelWidth / 2, pixelHeight / 2)] {
            guard let rawMode = sendAlloc(modeClass, alloc)?.takeUnretainedValue(),
                  let mode = unsafeBitCast(msgSend, to: SendModeInit.self)(rawMode, modeInit, width, height, refreshHz)?.takeRetainedValue() else {
                note("init_mode_failed \(width)x\(height)"); return false
            }
            modes.append(mode)
        }
        let settings = settingsClass.init()
        guard set(settings, "hiDPI", NSNumber(value: UInt32(1))), set(settings, "modes", modes as NSArray) else {
            note("settings_selectors \(selectors(of: settingsClass))"); return false
        }
        let applied = unsafeBitCast(msgSend, to: SendBoolObj.self)(created, NSSelectorFromString("applySettings:"), settings)
        note("apply_settings \(applied)")
        return applied
    }

    private func screenNumber(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func describeScreens() -> String {
        NSScreen.screens.map { screen in
            "[id=\(screenNumber(screen) ?? 0) name=\(screen.localizedName) scale=\(screen.backingScaleFactor) maxfps=\(screen.maximumFramesPerSecond) frame=\(Int(screen.frame.width))x\(Int(screen.frame.height))]"
        }.joined(separator: " ")
    }

    private func allModes() -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]) ?? []
    }

    @objc private func screensChanged() {
        guard !finished, window == nil, displayID != 0 else { return }
        guard let target = NSScreen.screens.first(where: { screenNumber($0) == displayID }) else { return }
        note("screens_after \(describeScreens())")
        let current = CGDisplayCopyDisplayMode(displayID)
        note("current_mode \(current.map { "\($0.width)x\($0.height) px=\($0.pixelWidth)x\($0.pixelHeight) hz=\($0.refreshRate)" } ?? "nil")")
        for mode in allModes() {
            note("mode \(mode.width)x\(mode.height) px=\(mode.pixelWidth)x\(mode.pixelHeight) hz=\(mode.refreshRate) gui=\(mode.isUsableForDesktopGUI())")
        }
        if target.backingScaleFactor < 2, !modeChangeTried {
            modeChangeTried = true
            let candidates = allModes().filter { $0.pixelWidth == 2 * $0.width && $0.isUsableForDesktopGUI() }
            guard let best = candidates.max(by: { ($0.refreshRate, Double($0.width)) < ($1.refreshRate, Double($1.width)) }) else {
                return finish(status: "no_hidpi_mode")
            }
            let error = CGDisplaySetDisplayMode(displayID, best, nil)
            note("set_mode \(best.width)x\(best.height) px=\(best.pixelWidth)x\(best.pixelHeight) hz=\(best.refreshRate) err=\(error.rawValue)")
            if error != .success { return finish(status: "set_mode_failed") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.screensChanged() }
            return
        }
        screen = target
        if hosting { adoptFixtureWindows(on: target) } else { measure(on: target) }
    }

    private func measure(on screen: NSScreen) {
        let size = NSSize(width: min(1200, screen.frame.width - 120), height: screen.frame.height - 160)
        let frame = NSRect(x: screen.frame.minX + 60, y: screen.frame.minY + 60, width: size.width, height: size.height)
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.title = "FeelBench probe"
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
        scroll.hasVerticalScroller = true
        let text = NSTextView(frame: NSRect(origin: .zero, size: size))
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        let body = NSMutableAttributedString()
        let prose = NSFont.systemFont(ofSize: 14), code = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for index in 0..<3000 {
            let isCode = index % 7 < 3
            let line = isCode ? "    let value\(index) = transcript.rows[\(index)].measure(width: 720) // \(index)\n"
                              : "Paragraph \(index): The quick brown fox jumps over the lazy dog while the reader scrolls the transcript.\n"
            body.append(NSAttributedString(string: line, attributes: [.font: isCode ? code : prose,
                                                                      .foregroundColor: isCode ? NSColor.systemPurple : NSColor.labelColor]))
        }
        text.textStorage?.setAttributedString(body)
        scroll.documentView = text
        window.contentView = scroll
        window.contentView?.wantsLayer = true
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
        self.window = window
        self.scrollView = scroll
        note("window screen=\(window.screen.flatMap(screenNumber) ?? 0) backing=\(window.backingScaleFactor)")

        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.scrolling = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in self?.finish(status: "ok") }
    }

    @objc private func tick(_ link: CADisplayLink) {
        if scrolling, let scroll = scrollView, let document = scroll.documentView {
            offset += 14
            if offset > document.frame.height - scroll.contentView.bounds.height { offset = 0 }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        samples.append((link.timestamp, link.targetTimestamp, scrolling))
    }

    private func stats(_ part: [(stamp: CFTimeInterval, target: CFTimeInterval, scrolling: Bool)]) -> [String: Any] {
        guard part.count > 2 else { return ["frames": part.count] }
        let intervals = part.map { ($0.target - $0.stamp) * 1000 }.sorted()
        let interval = intervals[intervals.count / 2]
        let gaps = zip(part.dropFirst(), part).map { ($0.stamp - $1.stamp) * 1000 }.sorted()
        let hitches = gaps.filter { $0 > 1.5 * interval }
        let seconds = part.last!.stamp - part.first!.stamp
        func quantile(_ p: Double) -> Double { gaps[min(gaps.count - 1, Int(Double(gaps.count) * p))] }
        return ["frames": part.count, "interval_ms": interval, "gap_median_ms": quantile(0.5), "gap_p95_ms": quantile(0.95),
                "gap_max_ms": gaps.last!, "hitches": hitches.count,
                "hitch_ms_per_s": seconds > 0 ? hitches.reduce(0) { $0 + ($1 - interval) } / seconds : 0, "seconds": seconds]
    }

    private func finish(status: String) {
        guard !finished else { return }
        finished = true
        link?.invalidate()
        let result: [String: Any] = [
            "status": status, "display_id": displayID, "requested_pixels": "\(pixelWidth)x\(pixelHeight)", "requested_hz": refreshHz,
            "backing_scale": screen?.backingScaleFactor ?? 0, "max_fps": screen?.maximumFramesPerSecond ?? 0,
            "window_backing": window?.backingScaleFactor ?? 0,
            "idle": stats(samples.filter { !$0.scrolling }), "scrolling": stats(samples.filter { $0.scrolling }), "notes": lines,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) {
            FileHandle.standardError.write(Data(("VDPROBE RESULT ").utf8) + data + Data("\n".utf8))
            if let folder = environment["NAVIGATION_RESULTS"] {
                try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                try? data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("virtual-display.json"))
            }
        }
        window?.close()
        display = nil
        exit(status == "ok" ? 0 : 1)
    }
}

/// Records display-link callbacks on the screen that currently shows the
/// fixture window (NAVIGATION_FRAME_SAMPLER=1). Timestamps share the
/// CACurrentMediaTime base with the scenario's phase boundaries, so phases can
/// be cut out afterwards. Writes display-link.json when the app terminates.
final class FrameSampler: NSObject {
    static let requested = ProcessInfo.processInfo.environment["NAVIGATION_FRAME_SAMPLER"] == "1"
    static let shared = FrameSampler()
    private var link: CADisplayLink?
    private var linkedScreen: CGDirectDisplayID = 0
    private var stamps: [Double] = [], targets: [Double] = [], screens: [UInt32] = []

    func start() {
        // Failing scenarios leave through exit(1), which skips willTerminate.
        atexit { FrameSampler.shared.write() }
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.follow() }
    }

    private func follow() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }), let screen = window.screen,
              let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
              id != linkedScreen else { return }
        link?.invalidate()
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        linkedScreen = id
    }

    @objc private func tick(_ link: CADisplayLink) {
        stamps.append(link.timestamp); targets.append(link.targetTimestamp); screens.append(linkedScreen)
    }

    @objc private func write() {
        guard let folder = ProcessInfo.processInfo.environment["NAVIGATION_RESULTS"] else { return }
        let body: [String: Any] = ["timestamp": stamps, "target": targets, "screen": screens]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("display-link.json"))
    }
}
