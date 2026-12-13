import AppKit
import SwiftUI
import Observation

@MainActor @Observable private final class CanvasNavigationState {
    var visible = false
    var newContent = false
    var returned = 0
    var tail = CGRect.zero
    var bar = CGRect.zero
}
private struct CanvasNavigationFixture: View {
    let state: CanvasNavigationState
    /// A stand-in for the activity bar and composer floating over the transcript.
    var barHeight: CGFloat?
    @State private var conversationScroll = ConversationScrollController()
    private var transcript: some View {
        Group {
            KimiMarkdown(text: String(repeating: "正文阅读位置不会因导航按钮出现而改变。\n\n", count: 50))
            Color.clear.frame(height: 1).conversationScrollAnchor("canvas-tail")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.tail = $0 }
        }
    }
    var body: some View {
        Group {
            let returnToLatest = {
                state.returned += 1
                state.visible = false
                conversationScroll.scrollTo("canvas-tail", anchor: .bottom)
            }
            if let barHeight {
                ConversationScrollView(controller: conversationScroll, showsReturnToLatest: state.visible, hasNewReply: state.newContent,
                                       onReturnToLatest: returnToLatest) {
                    transcript
                } bar: {
                    Color.clear.frame(height: barHeight)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.bar = $0 }
                }
            } else {
                ConversationScrollView(controller: conversationScroll, showsReturnToLatest: state.visible, hasNewReply: state.newContent,
                                       onReturnToLatest: returnToLatest) { transcript }
            }
        }
    }
}
/// The first horizontal rule between `top` and `bottom` (host coordinates from
/// the top), or nil: one pixel row darker than the rows 3 pt above and below it
/// across most of `xRange`. Text never darkens a whole row this way.
@MainActor func horizontalRule(in host: NSView, from top: CGFloat, to bottom: CGFloat,
                               xRange: ClosedRange<CGFloat>? = nil) -> CGFloat? {
    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsHigh) / max(1, host.bounds.height)
    func luminance(_ x: Int, _ row: Int) -> CGFloat {
        guard row >= 0, row < bitmap.pixelsHigh,
              let color = bitmap.colorAt(x: x, y: row)?.usingColorSpace(.sRGB) else { return 1 }
        let a = color.alphaComponent
        // Over white, as the card draws it.
        return 0.2126 * (color.redComponent * a + 1 - a) + 0.7152 * (color.greenComponent * a + 1 - a)
            + 0.0722 * (color.blueComponent * a + 1 - a)
    }
    let span = xRange ?? (host.bounds.width * 0.1)...(host.bounds.width * 0.9)
    let columns = Array(stride(from: Int(span.lowerBound * scale), to: Int(span.upperBound * scale), by: 4))
    guard !columns.isEmpty else { return nil }
    let reach = Int((3 * scale).rounded())
    for row in Int(top * scale)...Int(bottom * scale) {
        let darker = columns.filter { x in
            let value = luminance(x, row)
            return value < luminance(x, row - reach) - 0.03 && value < luminance(x, row + reach) - 0.03
        }.count
        if Double(darker) / Double(columns.count) > 0.8 { return CGFloat(row) / scale }
    }
    return nil
}

@MainActor func checkReadingCanvas() async throws {
    func scrollViews(_ view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
    }
    let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 900, height: 600),
                          styleMask: [.titled], backing: .buffered, defer: false)
    defer { window.orderOut(nil) }
    for (width, barHeight, appearance) in [(900.0, nil, .aqua), (480.0, nil, .aqua),
                                           (900.0, 120.0, .aqua), (900.0, 120.0, .darkAqua)] as [(CGFloat, CGFloat?, NSAppearance.Name)] {
        let state = CanvasNavigationState()
        let host = NSHostingView(rootView: CanvasNavigationFixture(state: state, barHeight: barHeight)
            .background(WorkbenchTheme.contentBackground))
        window.contentView = host
        window.appearance = NSAppearance(named: appearance)
        window.setContentSize(NSSize(width: width, height: 600))
        window.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(250))
        guard let scroll = scrollViews(host).first else { preconditionFailure("Missing conversation scroll view") }
        let scrollFrame = scroll.convert(scroll.bounds, to: host)
        let top = host.isFlipped ? scrollFrame.minY : host.bounds.maxY - scrollFrame.maxY
        precondition(abs(top - WorkbenchTheme.Reading.topGutter) < 1 &&
                     abs(scrollFrame.height - host.bounds.height + WorkbenchTheme.Reading.topGutter) < 1,
                     "Only the fixed top gutter reduces the reader; the composer still overlays its bottom: scroll=\(scrollFrame), host=\(host.bounds)")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 220))
        scroll.reflectScrolledClipView(scroll.contentView)
        if let folder = ProcessInfo.processInfo.environment["PERCH_DESIGN_CAPTURES"],
           let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let name = "reading-gutter-\(Int(width))-\(appearance == .aqua ? "light" : "dark").png"
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
        }
        let before = scroll.contentView.bounds
        for newContent in [false, true] {
            state.visible = true
            state.newContent = newContent
            try await Task.sleep(for: .milliseconds(100))
            precondition(scroll.contentView.bounds == before, "Showing navigation or changing its label must not move or resize the viewport")
        }
        let fromBottom = 24 + (barHeight ?? 0)
        let point = host.convert(NSPoint(x: width / 2, y: host.isFlipped ? 600 - fromBottom : fromBottom), to: nil)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!)
        }
        try await Task.sleep(for: .milliseconds(200))
        precondition(state.returned == 1 && !state.visible, "A centered click above the input area returns to latest")
        if barHeight != nil {
            // The transcript runs beneath the bar, but its tail stops on the bar's top edge.
            precondition(state.bar.height > 1 && state.tail.maxY <= state.bar.minY + 1 && state.tail.minY >= state.bar.minY - 40,
                         "Return must land the tail just above the composer bar, not beneath it: tail=\(state.tail), bar=\(state.bar)")
            // The reply fades into the bar; no hard scroll-edge divider crosses the transcript.
            let rule = horizontalRule(in: host, from: state.bar.minY - 4, to: state.bar.minY + 4)
            precondition(rule == nil, "The composer bar must not draw a divider across the transcript: y=\(String(describing: rule))")
        } else {
            // The bottom marker precedes ConversationScrollView's 12pt outer padding.
            precondition(abs(scroll.documentView!.bounds.maxY - scroll.documentVisibleRect.maxY - 12) < 1,
                         "Return reaches the latest anchor, with only the outer padding beyond it")
        }
        precondition(scroll.contentView.bounds.size == before.size, "Hiding the button preserves the viewport")
        precondition(scroll.convert(scroll.bounds, to: host) == scrollFrame,
                     "The top gutter stays fixed after scrolling and returning to latest")
    }
    print("PASS: fixed reader top gutter in light/dark, floating return-to-latest, wide/narrow clicks and tail navigation above the composer")
}
