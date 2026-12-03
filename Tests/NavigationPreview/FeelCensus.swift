import AppKit
import Darwin
import ObjectiveC
import QuartzCore

@_silgen_name("swift_demangle")
private func feelSwiftDemangle(_ mangledName: UnsafePointer<CChar>?, _ mangledNameLength: Int,
                               _ outputBuffer: UnsafeMutablePointer<CChar>?, _ outputBufferSize: UnsafeMutablePointer<Int>?,
                               _ flags: UInt32) -> UnsafeMutablePointer<CChar>?

// Feel-loop audit probe (tests-only). FEEL_CENSUS=1 is set only by census jobs,
// never in A/B or baseline runs: the hooks cost time on every call they wrap.
// Time Profiler samples show that most main-thread time during a scroll is spent
// inside AppKit, Core Animation and SwiftUI. This census says on whose behalf:
// during the measured window it counts, per concrete class, layer redraws
// (with their duration and pixel area), layout passes (inclusive and exclusive
// time), updateLayer calls, frame changes, and the requests that mark views
// dirty, keeping the call stacks behind those requests.
enum FeelCensus {
    static let enabled = FeelBench.environment["FEEL_CENSUS"] == "1"

    private enum Table: Int, CaseIterable {
        case display, layout, updateLayer, needsDisplay, layerNeedsDisplay, needsLayout,
             frameSizeChanged, frameSizeSame, frameOriginChanged, frameOriginSame,
             layerDirtyFullyVisible, layerDirtyPartlyVisible, layerDirtyOffscreen, layerDirtyHidden,
             displayFullyVisible, displayPartlyVisible, displayOffscreen, displayHidden,
             invalidateIntrinsic

        var key: String {
            ["display", "layout", "update_layer", "needs_display", "layer_needs_display", "needs_layout",
             "frame_size_changed", "frame_size_same", "frame_origin_changed", "frame_origin_same",
             "layer_dirty_fully_visible", "layer_dirty_partly_visible", "layer_dirty_offscreen", "layer_dirty_hidden",
             "display_fully_visible", "display_partly_visible", "display_offscreen", "display_hidden",
             "invalidate_intrinsic"][rawValue]
        }
        /// Name of the second number a table accumulates, if any.
        var other: String? {
            switch self {
            case .display: "megapixels"
            case .layout: "ms_exclusive"
            case .layerDirtyFullyVisible, .layerDirtyPartlyVisible, .layerDirtyOffscreen, .layerDirtyHidden: "dirty_fraction_sum"
            default: nil
            }
        }
    }

    private struct Stat { var count = 0; var ms = 0.0; var other = 0.0 }
    private struct StackKey: Hashable { let event: Int; let cls: ObjectIdentifier; let frames: [UInt] }

    private typealias Plain = @convention(c) (AnyObject, Selector) -> Void
    private typealias WithSize = @convention(c) (AnyObject, Selector, NSSize) -> Void
    private typealias WithPoint = @convention(c) (AnyObject, Selector, NSPoint) -> Void
    private typealias WithRect = @convention(c) (AnyObject, Selector, NSRect) -> Void
    private typealias WithFlag = @convention(c) (AnyObject, Selector, Bool) -> Void

    private static var installed = false
    private static var recording = false
    private static var hooked: Set<OpaquePointer> = []
    private static var hookedClasses = 0
    private static var classes: [ObjectIdentifier: AnyClass] = [:]
    private static var tables = Array(repeating: [ObjectIdentifier: Stat](), count: Table.allCases.count)
    private static var stacks: [StackKey: Int] = [:]
    private static var droppedStacks = 0
    private static var layoutStack: [(id: ObjectIdentifier, children: Double)] = []
    private static var displaying: ObjectIdentifier?
    private static var updating: ObjectIdentifier?
    private static var sizing: ObjectIdentifier?
    private static var moving: ObjectIdentifier?
    private static var marking = 0
    private static var started = 0.0
    private static var stopped = 0.0

    /// Called when the measured window opens. Hooks go in on first use, after the
    /// transcript is mounted, so the row classes it uses are already realized.
    static func start() {
        guard enabled else { return }
        if !installed { install(); installed = true }
        classes = [:]
        tables = Array(repeating: [:], count: Table.allCases.count)
        stacks = [:]
        droppedStacks = 0
        layoutStack = []
        started = CACurrentMediaTime()
        recording = true
    }

    static func stop() {
        guard enabled, recording else { return }
        recording = false
        stopped = CACurrentMediaTime()
    }

    // MARK: Recording

    @inline(__always) private static func record(_ table: Table, _ cls: AnyClass, ms: Double = 0, other: Double = 0) {
        let id = ObjectIdentifier(cls)
        if classes[id] == nil { classes[id] = cls }
        tables[table.rawValue][id, default: Stat()].count += 1
        if ms != 0 { tables[table.rawValue][id, default: Stat()].ms += ms }
        if other != 0 { tables[table.rawValue][id, default: Stat()].other += other }
    }

    private static func stack(_ table: Table, _ cls: AnyClass) {
        var buffer = [UnsafeMutableRawPointer?](repeating: nil, count: 20)
        let depth = Int(backtrace(&buffer, 20))
        let frames = buffer[min(2, depth)..<depth].map { UInt(bitPattern: $0) }
        let key = StackKey(event: table.rawValue, cls: ObjectIdentifier(cls), frames: frames)
        if stacks[key] == nil, stacks.count >= 20_000 { droppedStacks += 1; return }
        stacks[key, default: 0] += 1
    }

    private enum Visibility { case fully, partly, offscreen, hidden, unknown }

    /// Where `view` sits against the outermost scroll view's clip. Not
    /// `visibleRect`: AppKit asserts if that is computed while it is invalidating
    /// visible rects, which is exactly when layers get marked here.
    private static func visibility(_ view: NSView) -> Visibility {
        var scroll = view.enclosingScrollView
        while let outer = scroll?.enclosingScrollView { scroll = outer }
        guard let clip = scroll?.contentView, view.bounds.width > 0, view.bounds.height > 0 else { return .unknown }
        if view.isHiddenOrHasHiddenAncestor { return .hidden }
        let rect = view.convert(view.bounds, to: clip)
        if clip.bounds.contains(rect) { return .fully }
        return clip.bounds.intersects(rect) ? .partly : .offscreen
    }

    /// Is the layer's view entirely on screen, at the edge, offscreen or hidden,
    /// and what fraction of the layer was marked (1 for a whole-layer request)?
    private static func classifyDirty(_ layer: AnyObject, _ cls: AnyClass, fraction: Double) {
        guard let each = layer as? CALayer, let view = each.delegate as? NSView else { return }
        switch visibility(view) {
        case .fully: record(.layerDirtyFullyVisible, cls, other: fraction)
        case .partly: record(.layerDirtyPartlyVisible, cls, other: fraction)
        case .offscreen: record(.layerDirtyOffscreen, cls, other: fraction)
        case .hidden: record(.layerDirtyHidden, cls, other: fraction)
        case .unknown: break
        }
    }

    private static func owner(ofLayer object: AnyObject) -> AnyClass {
        if let layer = object as? CALayer, let delegate = layer.delegate, let cls = object_getClass(delegate as AnyObject) {
            return cls
        }
        return object_getClass(object) ?? CALayer.self
    }

    // MARK: Hooks

    private static func install() {
        let view: AnyClass = NSView.self
        let layer: AnyClass = CALayer.self
        let viewHooks: [Selector: (AnyClass, Method) -> Void] = [
            NSSelectorFromString("layout"): hookLayout,
            NSSelectorFromString("setFrameSize:"): hookFrameSize,
            NSSelectorFromString("setFrameOrigin:"): hookFrameOrigin,
            NSSelectorFromString("updateLayer"): hookUpdateLayer,
            NSSelectorFromString("invalidateIntrinsicContentSize"): hookInvalidateIntrinsic,
        ]
        let layerHooks: [Selector: (AnyClass, Method) -> Void] = [NSSelectorFromString("display"): hookDisplay]
        // Marking dirty: only the base implementations, so a request counts once.
        hookDirect(view, [
            NSSelectorFromString("setNeedsDisplay:"): hookNeedsDisplayFlag,
            NSSelectorFromString("setNeedsDisplayInRect:"): hookNeedsDisplayRect,
            NSSelectorFromString("setNeedsLayout:"): hookNeedsLayout,
        ])
        hookDirect(layer, [
            NSSelectorFromString("setNeedsDisplay"): hookLayerNeedsDisplay,
            NSSelectorFromString("setNeedsDisplayInRect:"): hookLayerNeedsDisplayRect,
        ])
        let total = Int(objc_getClassList(nil, 0))
        let buffer = UnsafeMutablePointer<AnyClass>.allocate(capacity: total)
        defer { buffer.deallocate() }
        let count = Int(objc_getClassList(AutoreleasingUnsafeMutablePointer(buffer), Int32(total)))
        for index in 0..<count {
            let cls: AnyClass = buffer[index]
            if inherits(cls, from: view) { hookDirect(cls, viewHooks) }
            else if inherits(cls, from: layer) { hookDirect(cls, layerHooks) }
        }
    }

    private static func inherits(_ cls: AnyClass, from root: AnyClass) -> Bool {
        var current: AnyClass? = cls
        while let each = current {
            if ObjectIdentifier(each) == ObjectIdentifier(root) { return true }
            current = class_getSuperclass(each)
        }
        return false
    }

    /// Replace the methods `cls` implements itself (not inherited ones), once per method.
    private static func hookDirect(_ cls: AnyClass, _ handlers: [Selector: (AnyClass, Method) -> Void]) {
        var count: UInt32 = 0
        guard let list = class_copyMethodList(cls, &count) else { return }
        defer { free(list) }
        var any = false
        for index in 0..<Int(count) {
            let method = list[index]
            guard let handler = handlers[method_getName(method)], !hooked.contains(method) else { continue }
            hooked.insert(method)
            handler(cls, method)
            any = true
        }
        if any { hookedClasses += 1 }
    }

    private static func hookLayout(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { view in
            guard recording, Thread.isMainThread else { return original(view, selector) }
            let id = ObjectIdentifier(view)
            // super.layout() inside an override: the outer call accounts for it.
            if layoutStack.last?.id == id { return original(view, selector) }
            layoutStack.append((id, 0))
            let start = CACurrentMediaTime()
            original(view, selector)
            let total = CACurrentMediaTime() - start
            let children = layoutStack.removeLast().children
            if !layoutStack.isEmpty { layoutStack[layoutStack.count - 1].children += total }
            if let concrete = object_getClass(view) {
                record(.layout, concrete, ms: total * 1000, other: max(0, total - children) * 1000)
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookFrameSize(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithSize.self)
        let block: @convention(block) (AnyObject, NSSize) -> Void = { object, size in
            guard recording, Thread.isMainThread, let view = object as? NSView else { return original(object, selector, size) }
            let id = ObjectIdentifier(view)
            if sizing == id { return original(object, selector, size) }
            let previous = sizing
            sizing = id
            let changed = view.frame.size != size
            original(object, selector, size)
            sizing = previous
            guard let concrete = object_getClass(view) else { return }
            record(changed ? .frameSizeChanged : .frameSizeSame, concrete)
            if changed { stack(.frameSizeChanged, concrete) }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookFrameOrigin(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithPoint.self)
        let block: @convention(block) (AnyObject, NSPoint) -> Void = { object, origin in
            guard recording, Thread.isMainThread, let view = object as? NSView else { return original(object, selector, origin) }
            let id = ObjectIdentifier(view)
            if moving == id { return original(object, selector, origin) }
            let previous = moving
            moving = id
            let changed = view.frame.origin != origin
            original(object, selector, origin)
            moving = previous
            guard let concrete = object_getClass(view) else { return }
            record(changed ? .frameOriginChanged : .frameOriginSame, concrete)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookUpdateLayer(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { view in
            guard recording, Thread.isMainThread else { return original(view, selector) }
            let id = ObjectIdentifier(view)
            if updating == id { return original(view, selector) }
            let previous = updating
            updating = id
            let start = CACurrentMediaTime()
            original(view, selector)
            updating = previous
            if let concrete = object_getClass(view) { record(.updateLayer, concrete, ms: (CACurrentMediaTime() - start) * 1000) }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// SwiftUI relays layout when a hosted platform view invalidates its intrinsic size.
    private static func hookInvalidateIntrinsic(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { view in
            original(view, selector)
            guard recording, Thread.isMainThread, let concrete = object_getClass(view) else { return }
            record(.invalidateIntrinsic, concrete)
            stack(.invalidateIntrinsic, concrete)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookDisplay(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { layer in
            guard recording, Thread.isMainThread else { return original(layer, selector) }
            let id = ObjectIdentifier(layer)
            if displaying == id { return original(layer, selector) }
            let previous = displaying
            displaying = id
            let start = CACurrentMediaTime()
            original(layer, selector)
            let ms = (CACurrentMediaTime() - start) * 1000
            displaying = previous
            var area = 0.0
            if let each = layer as? CALayer {
                area = Double(each.bounds.width * each.bounds.height * each.contentsScale * each.contentsScale) / 1_000_000
            }
            let cls = owner(ofLayer: layer)
            record(.display, cls, ms: ms, other: area)
            if let each = layer as? CALayer, let view = each.delegate as? NSView {
                switch visibility(view) {
                case .fully: record(.displayFullyVisible, cls, ms: ms)
                case .partly: record(.displayPartlyVisible, cls, ms: ms)
                case .offscreen: record(.displayOffscreen, cls, ms: ms)
                case .hidden: record(.displayHidden, cls, ms: ms)
                case .unknown: break
                }
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookNeedsDisplayFlag(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithFlag.self)
        let block: @convention(block) (AnyObject, Bool) -> Void = { view, flag in
            guard recording, flag, Thread.isMainThread else { return original(view, selector, flag) }
            let outer = marking == 0
            marking += 1
            original(view, selector, flag)
            marking -= 1
            if outer, let concrete = object_getClass(view) { record(.needsDisplay, concrete); stack(.needsDisplay, concrete) }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookNeedsDisplayRect(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithRect.self)
        let block: @convention(block) (AnyObject, NSRect) -> Void = { view, rect in
            guard recording, Thread.isMainThread else { return original(view, selector, rect) }
            let outer = marking == 0
            marking += 1
            original(view, selector, rect)
            marking -= 1
            if outer, let concrete = object_getClass(view) { record(.needsDisplay, concrete); stack(.needsDisplay, concrete) }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookNeedsLayout(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithFlag.self)
        let block: @convention(block) (AnyObject, Bool) -> Void = { view, flag in
            original(view, selector, flag)
            guard recording, flag, Thread.isMainThread, let concrete = object_getClass(view) else { return }
            record(.needsLayout, concrete)
            stack(.needsLayout, concrete)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// Layers AppKit or Core Animation mark directly, not through an NSView request.
    private static func hookLayerNeedsDisplay(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { layer in
            guard recording, marking == 0, Thread.isMainThread else { return original(layer, selector) }
            marking += 1
            original(layer, selector)
            marking -= 1
            let cls = owner(ofLayer: layer)
            record(.layerNeedsDisplay, cls)
            stack(.layerNeedsDisplay, cls)
            classifyDirty(layer, cls, fraction: 1)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookLayerNeedsDisplayRect(_ cls: AnyClass, _ method: Method) {
        let selector = method_getName(method)
        let original = unsafeBitCast(method_getImplementation(method), to: WithRect.self)
        let block: @convention(block) (AnyObject, NSRect) -> Void = { layer, rect in
            guard recording, marking == 0, Thread.isMainThread else { return original(layer, selector, rect) }
            marking += 1
            original(layer, selector, rect)
            marking -= 1
            let cls = owner(ofLayer: layer)
            record(.layerNeedsDisplay, cls)
            stack(.layerNeedsDisplay, cls)
            if let each = layer as? CALayer {
                let area = each.bounds.width * each.bounds.height
                let dirty = rect.intersection(each.bounds)
                classifyDirty(layer, cls, fraction: area > 0 && !dirty.isNull ? Double(dirty.width * dirty.height / area) : 0)
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    // MARK: Report

    static func report() -> [String: Any] {
        func name(_ id: ObjectIdentifier) -> String {
            guard let cls = classes[id] else { return "?" }
            return String(_typeName(cls, qualified: false).prefix(160))
        }
        func round3(_ value: Double) -> Double { (value * 1000).rounded() / 1000 }
        var result: [String: Any] = ["window_s": round3(stopped - started), "hooked_classes": hookedClasses,
                                     "hooked_methods": hooked.count, "dropped_stacks": droppedStacks]
        for table in Table.allCases {
            let entries = tables[table.rawValue]
            let rows = entries.map { id, stat -> (row: [String: Any], ms: Double, count: Int) in
                var row: [String: Any] = ["class": name(id), "count": stat.count]
                if stat.ms != 0 { row["ms"] = round3(stat.ms) }
                if let other = table.other, stat.other != 0 { row[other] = round3(stat.other) }
                return (row, table == .layout ? stat.other : stat.ms, stat.count)
            }
            .sorted { ($0.ms, $0.count) > ($1.ms, $1.count) }
            result[table.key] = rows.prefix(40).map { $0.row }
            result[table.key + "_total"] = ["count": entries.values.reduce(0) { $0 + $1.count },
                                            "ms": round3(entries.values.reduce(0) { $0 + $1.ms }),
                                            "classes": entries.count] as [String: Any]
        }
        // The call stacks behind the most frequent dirty-marking requests.
        let top = stacks.sorted { $0.value > $1.value }.prefix(80)
        result["stacks"] = top.map { key, count -> [String: Any] in
            let frames = key.frames.map(symbol).filter { !$0.contains("FeelCensus") }.prefix(14)
            return ["event": Table(rawValue: key.event)!.key, "class": name(key.cls), "count": count, "frames": Array(frames)]
        }
        result["stacks_unique"] = stacks.count
        return result
    }

    private static func symbol(_ address: UInt) -> String {
        var info = Dl_info()
        guard let pointer = UnsafeRawPointer(bitPattern: address), dladdr(pointer, &info) != 0 else {
            return String(format: "0x%lx", address)
        }
        let image = info.dli_fname.map { URL(fileURLWithPath: String(cString: $0)).lastPathComponent } ?? "?"
        guard let raw = info.dli_sname else { return image + " ?" }
        let offset = address &- UInt(bitPattern: info.dli_saddr)
        return String("\(image) \(demangle(String(cString: raw)))+\(offset)".prefix(240))
    }

    private static func demangle(_ name: String) -> String {
        guard name.hasPrefix("$s") || name.hasPrefix("_$s") else { return name }
        return name.withCString { pointer in
            guard let output = feelSwiftDemangle(pointer, strlen(pointer), nil, nil, 0) else { return name }
            defer { free(output) }
            return String(cString: output)
        }
    }
}
