import AppKit
import SwiftUI
import WorkbenchCore

@main
struct ReadingPreviewApp: App {
    @NSApplicationDelegateAdaptor(PreviewDelegate.self) private var delegate
    init() {
        if CommandLine.arguments.contains("--check-user-bubbles") {
            NSApplication.shared.appearance = NSAppearance(named: CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
        }
    }
    var body: some Scene {
        WindowGroup("回复阅读验收") { ReadingPreview().preferredColorScheme(.light) }
            .defaultSize(width: 920, height: 850)
    }
}
private struct ReadingPreview: View {
    @State private var follow = true
    @State private var conversationScroll = ConversationScrollController()
    @State private var scenario = 0
    @State private var model = ""
    @State private var narrow = false
    @State private var streaming = false
    @State private var prefixLength = 0
    @State private var historyPages = 0
    @State private var thoughtSteps = 0
    @State private var showImage = false
    private static let sampleImage: String = {
        let image = NSImage(size: NSSize(width: 240, height: 120))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 240, height: 120).fill()
        image.unlockFocus()
        return image.tiffRepresentation!.base64EncodedString()
    }()
    @State private var phaseSteps = 0
    @State private var todoCompleted = false
    @State private var turnEnded = false
    @State private var nextTurn = false
    // Optional local replay supplied only by the fixture build; no API or remote actions.
    private let replay: KimiConversation? = {
        guard let url = Bundle.main.url(forResource: "scroll-snapshot", withExtension: "json") else { return nil }
        return KimiConversation(try! KimiWire.decode(KimiSnapshot.self, from: Data(contentsOf: url)))
    }()
    private let source = try! String(contentsOf: Bundle.main.url(forResource: "reply-reading", withExtension: "md")!, encoding: .utf8)
    private let wide = "| 内容 | A | B | C | D | E | F |\n| --- | ---: | ---: | ---: | ---: | ---: | ---: |\n| 很长的项目说明 | 10 | 20 | 30 | 40 | 50 | 60 |"
    private var historyMessages: [KimiMessage] {
        var records: [[String: Any]] = []
        for index in (41 - historyPages * 20)...60 {
            records.append(["id": "history-user-\(index)", "role": "user", "created_at": "\(index)-a",
                            "content": [["type": "text", "text": "历史任务 \(index)" + (scenario == 8 && index == 41 ? "\n\n" + String(repeating: source + "\n\n", count: 20) : "")]]])
            let text = "第 \(index) 轮历史回复。\n\n" + (scenario == 8 ? source + "\n\n" : "") + String(repeating: "中文与 English 内容应保持完整，加载更早消息不会卡住，也不会丢失滚动中的历史。", count: 5)
            records.append(["id": "history-answer-\(index)", "role": "assistant", "created_at": "\(index)-b",
                            "content": [["type": "text", "text": text]]])
        }
        return try! KimiWire.decoder().decode([KimiMessage].self, from: JSONSerialization.data(withJSONObject: records))
    }
    private var scenarioMessages: [KimiMessage] {
        if scenario == 10 { return UserBubbleFixture.messages }
        if scenario == 6 {
            let json = """
            [{"id":"earlier","role":"assistant","created_at":"1","content":[{"type":"thinking","thinking":"先检查工作目录"},{"type":"text","text":"开始检查目录。"}]},
             {"id":"overview","role":"assistant","created_at":"2","content":[{"type":"text","text":"两个仓库已核实，接着检查 MR 状态。"},{"type":"tool_use","tool_call_id":"check","tool_name":"Bash"}]},
             {"id":"thought","role":"assistant","created_at":"3","content":[{"type":"thinking","thinking":"这里是独立的思考内容。English reasoning keeps the same light italic style. 收起这段思考后，上方的进度概要仍然可见。"}]}]
            """
            var messages = try! KimiWire.decoder().decode([KimiMessage].self, from: Data(json.utf8))
            for step in 0..<phaseSteps {
                let records: [[String: Any]] = [
                    ["id": "overview-\(step)", "role": "assistant", "created_at": "phase-\(step)-a",
                     "content": [["type": "text", "text": "第 \(step + 1) 阶段概要：这段文字应一直保留，不被下一阶段替换。"]]],
                    ["id": "thought-\(step)", "role": "assistant", "created_at": "phase-\(step)-b",
                     "content": [["type": "thinking", "thinking": "第 \(step + 1) 阶段的新思考出现在概要下方。此前的思考仍可单独展开阅读。"]]]
                ]
                messages += try! KimiWire.decoder().decode([KimiMessage].self, from: JSONSerialization.data(withJSONObject: records))
            }
            return messages
        }
        let content: [[String: String]]
        if scenario == 3 || scenario == 4 {
            let additions = (0..<thoughtSteps).map { "\n追加思考 \($0 + 1)：这段新增内容应该在固定高度窗口内自动跟随。鼠标放在预览文字上滚动时应移动整页；完整思考在弹窗内阅读。" }.joined()
            content = [["type": "thinking", "thinking": "正在检查模型返回的内容。即使模型只输出思考过程，界面也应该自然换行，保留完整句子。较长的中文与 English reasoning text 应该在固定宽度内换行，不应横向截断，也不应该推着整页不断增长。预览自动显示最新内容，用户可以展开完整思考阅读。结束后没有正文时，这份思考记录仍然可读。" + additions]]
        }
        else if scenario == 5 { content = [["type": "tool_use", "tool_call_id": "t", "tool_name": "read"]] }
        else { content = [["type": "text", "text": "已找到原因：前一版把工具调用前的说明全部折叠了。这段过程说明现在会保留在页面上。"], ["type": "tool_use", "tool_call_id": "t", "tool_name": "read"]] }
        var records: [[String: Any]] = [["id": "fixture", "role": "assistant", "created_at": "1", "content": content]]
        if scenario == 3 && showImage {
            records.insert(["id": "local-image", "role": "assistant", "created_at": "0",
                            "content": [["type": "image", "name": "local-fixture.tiff",
                                         "source": ["kind": "base64", "data": Self.sampleImage]]]], at: 0)
        }
        let data = try! JSONSerialization.data(withJSONObject: records)
        return try! KimiWire.decoder().decode([KimiMessage].self, from: data)
    }
    private var todoMessages: [KimiMessage] {
        let json = """
        [{"id":"todo","role":"assistant","created_at":"1","content":[{"type":"tool_use","tool_call_id":"plan","tool_name":"TodoList","input":{"todos":[{"title":"定位中文输入问题","status":"done"},{"title":"验收输入与阅读体验","status":"in_progress"},{"title":"完成提交","status":"pending"}]}}]},
         {"id":"result","role":"tool","created_at":"2","content":[{"type":"tool_result","tool_call_id":"plan","is_error":false,"output":"Todo list updated."}]}]
        """
        let state = todoCompleted ? json.replacingOccurrences(of: "in_progress", with: "done").replacingOccurrences(of: "pending", with: "done") : json
        var messages = try! KimiWire.decoder().decode([KimiMessage].self, from: Data(state.utf8))
        if nextTurn {
            messages += try! KimiWire.decoder().decode([KimiMessage].self, from: Data("""
            [{"id":"next-user","role":"user","created_at":"3","content":[{"type":"text","text":"下一轮任务"}]}]
            """.utf8))
        }
        return messages
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("回复阅读验收").font(.headline)
                Spacer()
                Toggle("窄列", isOn: $narrow)
                Toggle("模拟流式回复", isOn: $streaming)
            }.padding(20)
            Picker("场景", selection: $scenario) {
                Text("正文排版").tag(0); Text("运行中").tag(1); Text("没有概要").tag(2)
                Text("只有思考").tag(3); Text("思考结束").tag(4); Text("只有工具").tag(5); Text("概要与思考").tag(6)
                Text("历史分页").tag(7); Text("富文本历史").tag(8); Text("用户气泡").tag(10)
                if replay != nil { Text("本地快照").tag(9) }
            }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 12)
            if scenario == 6 { Button("追加下一阶段") { phaseSteps += 1 }.padding(.bottom, 8) }
            if scenario == 3 {
                HStack {
                    Button("追加思考") { thoughtSteps += 1 }
                    Toggle("本地图片加载", isOn: $showImage)
                }.padding(.bottom, 8)
            }
            if scenario == 1 {
                HStack {
                    Toggle("清单全部完成", isOn: $todoCompleted)
                    Toggle("本轮结束", isOn: $turnEnded)
                    Toggle("开始下一轮", isOn: $nextTurn)
                }.padding(.bottom, 8)
            }
            ModelPicker(models: ModelCatalog.options([
                .object(["provider": .string("demo-a-proxy"), "model": .string("demo-a/claude-example")]),
                .object(["provider": .string("demo-c"), "model": .string("demo-c/claude-example")]),
                .object(["provider": .string("demo-b"), "model": .string("demo-b/kimi-example")])]), selection: $model)
                .padding(.bottom, 12)
            Divider()
            Group {
            ConversationScrollView(showsScrollIndicator: !follow, controller: conversationScroll, onScroll: { follow = $0 }, onContentSizeChange: {
                if follow { conversationScroll.scrollTo("bottom", anchor: .bottom) }
            }, onNearTop: {
                if !follow, historyPages < 2, scenario == 7 || scenario == 8 { historyPages += 1 }
            }) {
                    if scenario == 0 {
                        KimiMarkdown(text: streaming ? String(source.prefix(prefixLength)) : source)
                        ReplyCopyButton(text: source)
                        KimiMarkdown(text: wide)
                    } else if scenario == 9, let replay {
                        ConversationTranscript(messages: replay.displayMessages, sessionId: "offline-replay", isRunning: replay.snapshot.session.busy)
                    } else if scenario == 7 || scenario == 8 {
                        if historyPages < 2 {
                            Text("上滑自动加载更早消息").font(.system(size: 11)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 2)
                        }
                        ConversationTranscript(messages: historyMessages, sessionId: "history-fixture")
                    } else {
                        if scenario == 3 {
                            ConversationTranscript(messages: historyMessages, sessionId: "thought-scroll-history")
                        }
                        ConversationTranscript(messages: scenarioMessages, sessionId: "fixture", isRunning: scenario == 1 || scenario == 3 || scenario == 6)
                    }
                    Color.clear.frame(height: 1).conversationScrollAnchor("bottom")
            }.frame(maxWidth: narrow ? 492 : .infinity)
                .task(id: scenario) { await Task.yield(); conversationScroll.scrollTo("bottom", anchor: .bottom) }
                .overlay(alignment: .bottomTrailing) {
                    ReturnToLatestButton(isVisible: !follow) { follow = true; conversationScroll.scrollTo("bottom", anchor: .bottom) }
                        .padding(.trailing, 40).padding(.bottom, 10)
                }
            }
            ConversationActivityBar(activity: ConversationActivity(
                messages: scenario == 1 || scenario == 6 ? todoMessages : [],
                isRunning: (scenario == 1 && !turnEnded) || scenario == 3, isThinking: scenario == 3),
                turn: SessionTurn(running: (scenario == 1 && !turnEnded) || scenario == 3))
                .padding(.horizontal, 32).padding(.bottom, 12)
        }.frame(minWidth: 540, minHeight: 500)
            .task(id: streaming) {
                guard streaming else { return }
                if scenario == 3 {
                    thoughtSteps = 0
                    while thoughtSteps < 300 && scenario == 3 && !Task.isCancelled {
                        thoughtSteps += 1
                        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    }
                    streaming = false
                    return
                }
                prefixLength = 0
                while prefixLength < source.count && !Task.isCancelled {
                    prefixLength += 35
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                }
                streaming = false
            }
    }
}
private final class PreviewDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        checkNativeTextLayout()
        if CommandLine.arguments.contains("--chip-probe") {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                await chipProbe()
                NSApp.terminate(nil)
            }
            return
        }
        if let captureIndex = CommandLine.arguments.firstIndex(of: "--capture") {
            NSApp.setActivationPolicy(.accessory)
            let directory = CommandLine.arguments[CommandLine.arguments.index(after: captureIndex)]
            Task { @MainActor in
                await runCapture(directory: directory)
                NSApp.terminate(nil)
            }
            return
        }
        if CommandLine.arguments.contains("--check-user-bubbles") {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                await checkUserMessageLayout()
                NSApp.terminate(nil)
            }
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !CommandLine.arguments.contains("--check-user-bubbles")
    }
}

/// Real onscreen window probe for chip rendering: the offscreen --capture path
/// (layer render) proved the fill paints, but the shipping app showed
/// border-only chips. This reproduces the real window compositing path.
@MainActor private func chipProbe() async {
    let text = "chip 填充本来就是不透明的 `#FAFAFA`，我多此一举用了 alpha。已改成不透明色值（浅 `#FAFAFA` / 深 `#292929`，与 DSH token 一致），`mention` 底色（`@\"…\"` 引用）同样处理。"
    let host = NSHostingView(rootView: KimiMarkdown(text: text).padding(24).background(Color(nsColor: .textBackgroundColor)))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    window.orderFront(nil)
    window.setContentSize(NSSize(width: 700, height: 200))
    host.layoutSubtreeIfNeeded()
    try? await Task.sleep(for: .milliseconds(600))
    host.display()
    CATransaction.flush()
    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let png = bitmap.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "/tmp/perch-chip-probe.png"))
    // Report the fill pixel under the chip's center.
    let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
    let midY = Int(host.bounds.height / 2 * scale)
    var samples: [String] = []
    for x in stride(from: 300, to: min(500, bitmap.pixelsWide), by: 20) {
        let c = bitmap.colorAt(x: x, y: midY)!.usingColorSpace(.deviceRGB)!
        samples.append(String(format: "%d:%02x%02x%02x", x, Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255)))
    }
    print("CHIP-PROBE midline:", samples.joined(separator: " "))
    // Dump chip-carrying ranges: any plain-text subrange with a chip is the bug.
    for view in chipProbeTextViews(host) {
        guard let storage = view.textStorage else { continue }
        storage.enumerateAttribute(.replyChip, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value != nil {
                let text = (storage.string as NSString).substring(with: range)
                let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
                print("CHIP-RANGE [\(range.location)+\(range.length)] '\(text)' font=\(font?.pointSize ?? 0)")
            }
        }
    }
}
@MainActor private func chipProbeTextViews(_ root: NSView) -> [ReplyTextView] {
    ([root] + root.subviews.flatMap(chipProbeTextViews)).compactMap { $0 as? ReplyTextView }
}

/// Regression checks for the sizing boundary used by Grid and scrolling text.
@MainActor private func checkNativeTextLayout() {
    let view = ReplyTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
    let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 6
    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15), .paragraphStyle: paragraph]
    let text = String(repeating: "中文与 English 应该自然换行，宽度探测不能改变正在显示的文字。", count: 8)
    view.update(NSAttributedString(string: text, attributes: attributes))
    let containerBefore = view.textContainer!.containerSize
    let wide = view.measure(width: 760)
    let narrow = view.measure(width: 220)
    precondition(narrow.height > wide.height && narrow.width <= 220)
    precondition(view.measure(width: 760) == wide)
    precondition(view.textContainer!.containerSize == containerBefore, "Sizing must not mutate drawing geometry")
    view.update(NSAttributedString(string: "表格列", attributes: attributes))
    let ideal = view.measure(width: nil)
    _ = view.measure(width: 0)
    precondition(view.measure(width: nil) == ideal && ideal.width < 100, "Grid probes must preserve natural column width")
    view.update(NSAttributedString(string: text + "\n追加的一行", attributes: attributes))
    precondition(view.measure(width: 220).height > narrow.height, "Streaming text must invalidate cached height")
}

/// Offscreen capture matrix for visual review: renders real transcripts at
/// fixed widths in both appearances and writes 2x PNGs. No hosts, no network.
@MainActor private func runCapture(directory: String) async {
    setbuf(stdout, nil)
    let dir = URL(fileURLWithPath: directory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let source = try! String(contentsOf: Bundle.main.url(forResource: "reply-reading", withExtension: "md")!, encoding: .utf8)
    func message(_ id: String, role: String = "assistant", content: [[String: Any]]) -> KimiMessage {
        try! KimiWire.decoder().decode(KimiMessage.self, from: JSONSerialization.data(withJSONObject: [
            "id": id, "role": role, "created_at": id, "content": content]))
    }
    let thought = (1...8).map { "第 \($0) 行思考：检查排版 token 与渲染路径，确认增量解析只处理尾部块。" }.joined(separator: "\n")
    let completed: [KimiMessage] = [
        message("cap-user", role: "user", content: [["type": "text", "text": "把正文排版调成 DSH 那样的阅读节奏，中文长文要好读，代码和表格别挤。"]]),
        message("cap-thought", content: [["type": "thinking", "thinking": thought]]),
        message("cap-tool", content: [["type": "tool_use", "tool_call_id": "cap-read", "tool_name": "read", "input": ["path": "Sources/AgentWorkbench/ReplyMarkdownView.swift"]]]),
        message("cap-result", role: "tool", content: [["type": "tool_result", "tool_call_id": "cap-read", "is_error": false, "output": "ok"]]),
        message("cap-answer", content: [["type": "text", "text": source]]),
    ]
    let running: [KimiMessage] = [
        message("run-user", role: "user", content: [["type": "text", "text": "读一下排版改造，再说说结论。"]]),
        message("run-thought", content: [["type": "thinking", "thinking": thought]]),
    ]
    let runningAnswer: [KimiMessage] = [
        message("runa-user", role: "user", content: [["type": "text", "text": "读一下排版改造，再说说结论。"]]),
        message("runa-thought", content: [["type": "thinking", "thinking": thought]]),
        message("runa-answer", content: [["type": "text", "text": "正在检查实现：已确认标题阶梯、列表缩进与代码卡片，\n\n```swift\nlet partial = streaming.tail"]]),
    ]
    let runningTool: [KimiMessage] = [
        message("runt-user", role: "user", content: [["type": "text", "text": "继续，把渲染入口的代码读完。"]]),
        message("runt-note", content: [["type": "text", "text": "先看渲染入口文件的结构。"]]),
        message("runt-tool", content: [["type": "tool_use", "tool_call_id": "runt-read", "tool_name": "read", "input": ["path": "Sources/AgentWorkbench/ReplyMarkdownView.swift"]]]),
    ]
    let previousTurn: [KimiMessage] = [
        message("seq-old-user", role: "user", content: [["type": "text", "text": "检查第一轮。"]]),
        message("seq-old-thought", content: [["type": "thinking", "thinking": "第一轮先读取文件，再记录结论。"]]),
        message("seq-old-read", content: [["type": "tool_use", "tool_call_id": "seq-old-read", "tool_name": "read", "input": ["path": "a.swift"]]]),
        message("seq-old-result", role: "tool", content: [["type": "tool_result", "tool_call_id": "seq-old-read", "is_error": false, "output": "ok"]]),
        message("seq-old-answer", content: [["type": "text", "text": "第一轮已完成。"]]),
    ]
    let continuation: [KimiMessage] = previousTurn + [
        message("seq-user", role: "user", content: [["type": "text", "text": "继续检查，工具之间会插入进展文字。"]]),
        message("seq-thought", content: [["type": "thinking", "thinking": "本轮检查过程应始终只有一个执行中折叠头。"]]),
        message("seq-goal", content: [["type": "tool_use", "tool_call_id": "seq-goal", "tool_name": "CreateGoal", "input": [:]]]),
        message("seq-goal-result", role: "tool", content: [["type": "tool_result", "tool_call_id": "seq-goal", "is_error": false, "output": "ok"]]),
        message("seq-progress", content: [["type": "text", "text": "目标已记录，接着更新清单并执行检查。"]]),
        message("seq-todo", content: [["type": "tool_use", "tool_call_id": "seq-todo", "tool_name": "TodoList", "input": [:]]]),
        message("seq-todo-result", role: "tool", content: [["type": "tool_result", "tool_call_id": "seq-todo", "is_error": false, "output": "ok"]]),
        message("seq-progress-next", content: [["type": "text", "text": "清单已更新，开始验证。"]]),
        message("seq-check", content: [["type": "tool_use", "tool_call_id": "seq-check", "tool_name": "bash", "input": ["command": "swift test"]]]),
    ]
    struct Scene {
        let name: String
        let width: CGFloat
        let dark: Bool
        let running: Bool
        let messages: [KimiMessage]
    }
    let scenes: [Scene]
    if ProcessInfo.processInfo.environment["CHIP_SOLO"] != nil {
        // Isolate one paragraph: a long inline-code span that wraps.
        scenes = [Scene(name: "chip-solo", width: 900, dark: false, running: false, messages: [
            message("solo-user", role: "user", content: [["type": "text", "text": "chip 隔离"]]),
            message("solo-answer", content: [["type": "text", "text": "跨行长 chip 折行时应该像一条连续的带子，不是两个独立胶囊：`Worktree/Perch/Sources/AgentWorkbench/ConversationTranscriptView.swift 里的 ProcessFoldRow 负责折叠头的状态文案与脉冲点`，折行处不断开。"]]),
        ])]
    } else {
    scenes = [
        Scene(name: "completed-wide-light", width: 900, dark: false, running: false, messages: completed),
        Scene(name: "completed-narrow-light", width: 560, dark: false, running: false, messages: completed),
        Scene(name: "completed-dark", width: 900, dark: true, running: false, messages: completed),
        Scene(name: "running-light", width: 900, dark: false, running: true, messages: running),
        Scene(name: "running-dark", width: 900, dark: true, running: true, messages: running),
        Scene(name: "running-answer-light", width: 900, dark: false, running: true, messages: runningAnswer),
        Scene(name: "running-tool-light", width: 900, dark: false, running: true, messages: runningTool),
        Scene(name: "running-continuation-light", width: 900, dark: false, running: true, messages: continuation),
        Scene(name: "running-continuation-dark", width: 900, dark: true, running: true, messages: continuation),
        Scene(name: "completed-continuation-light", width: 900, dark: false, running: false,
              messages: continuation + [message("seq-check-result", role: "tool", content: [["type": "tool_result", "tool_call_id": "seq-check", "is_error": false, "output": "ok"]]),
                                        message("seq-answer", content: [["type": "text", "text": "第二轮也已完成，折叠头原地变为运行完成。"]])]),
    ]
    }
    for scene in scenes {
        // Wrap the transcript like ConversationScrollControls does: the 680 pt
        // reading column plus 24 pt insets, centered in the window.
        let root = VStack(spacing: 0) {
            ConversationTranscript(messages: scene.messages, sessionId: "capture-" + scene.name, isRunning: scene.running)
                .frame(width: min(ReplyStyle.readingWidth, max(1, scene.width - 2 * ReplyStyle.horizontalPadding)), alignment: .leading)
                .padding(.horizontal, ReplyStyle.horizontalPadding)
                .frame(width: scene.width, alignment: .center)
        }
        let host = NSHostingController(rootView: AnyView(root.fixedSize(horizontal: false, vertical: true)
            .background(Color(nsColor: .textBackgroundColor))))
        host.sizingOptions = []
        host.safeAreaRegions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: scene.width, height: 1200), styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scene.dark ? .darkAqua : .aqua)
        window.contentViewController = host
        window.orderFront(nil)
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(80))
            let size = host.sizeThatFits(in: CGSize(width: scene.width, height: 1_000_000))
            window.setContentSize(NSSize(width: scene.width, height: min(ceil(size.height), 4200)))
            host.view.layoutSubtreeIfNeeded()
        }
        let view = host.view
        for text in captureDescendants(view).compactMap({ $0 as? ReplyTextView }) {
            text.layoutManager?.ensureLayout(for: text.textContainer!)
            text.needsDisplay = true
            if ProcessInfo.processInfo.environment["CHIP_NO_SPELL"] != nil {
                text.isContinuousSpellCheckingEnabled = false
                text.isGrammarCheckingEnabled = false
            }
        }
        if ProcessInfo.processInfo.environment["CHIP_DUMP"] != nil {
            for text in captureDescendants(view).compactMap({ $0 as? ReplyTextView }) {
                guard let storage = text.textStorage else { continue }
                let frame = text.convert(text.bounds, to: nil)
                storage.enumerateAttribute(.replyChip, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                    guard value != nil else { return }
                    let snippet = (storage.string as NSString).substring(with: range)
                    print("CHIP-RUN [\(scene.name)] frame=\(NSStringFromRect(frame)) range={\(range.location),\(range.length)} «\(snippet.prefix(40))»")
                }
            }
        }
        window.displayIfNeeded()
        let scale: CGFloat = 2
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        context.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        context.scaleBy(x: scale, y: -scale)
        view.effectiveAppearance.performAsCurrentDrawingAppearance { view.layer!.render(in: context) }
        let file = dir.appendingPathComponent(scene.name + ".png")
        try! bitmap.representation(using: .png, properties: [:])!.write(to: file)
        let projection = ConversationPresentationModel(key: "capture-" + scene.name)
            .update(.init(messages: scene.messages, isRunning: scene.running, language: "zh-Hans"))
            .presented(activity: [:], foldsProcess: true, isRunning: scene.running)
        let folds = projection.rows.filter { $0.foldedRows != nil }.map { row in
            ["id": row.entry.id, "live": row.live, "children": row.foldedRows!.map(\.entry.id)] as [String: Any]
        }
        try! JSONSerialization.data(withJSONObject: ["folds": folds], options: [.prettyPrinted, .sortedKeys])
            .write(to: dir.appendingPathComponent(scene.name + ".projection.json"))
        print("CAPTURE: \(scene.name) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
        window.close()
    }
    print("PASS: capture matrix written to \(directory)")
}
@MainActor private func captureDescendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(captureDescendants) }

private enum UserBubbleFixture {
    static let shortText = "Superpowers 太重了，再调研一下"
    static let longText = String(repeating: "请检查用户消息在窄窗口中的布局，保留中文与 English 自然换行、原生文字选择和完整内容，不要横向撑开阅读区。", count: 5)
        + "\n\n只调整宽度、圆角与间距，不增加头像、时间戳或常驻按钮。"
    static let image: String = {
        let image = NSImage(size: NSSize(width: 480, height: 240))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 480, height: 240).fill()
        image.unlockFocus()
        return image.tiffRepresentation!.base64EncodedString()
    }()
    static func message(_ id: String, role: String = "user", content: [[String: Any]]) -> KimiMessage {
        try! KimiWire.decoder().decode(KimiMessage.self, from: JSONSerialization.data(withJSONObject: [
            "id": id, "role": role, "created_at": id, "content": content
        ]))
    }
    static let users: [KimiMessage] = [
        message("bubble-short", content: [["type": "text", "text": shortText]]),
        message("bubble-long", content: [["type": "text", "text": longText]]),
        message("bubble-markdown", content: [["type": "text", "text": "请检查这条路径：\n\n/workspace/fixtures/" + String(repeating: "long-directory-name/", count: 12) + "ConversationTranscriptView.swift\n\n- 保留 **原生选择**\n- 不裁切多行文本\n\n```swift\nlet message = \"" + String(repeating: "long source line ", count: 10) + "\"\n```"]]),
        message("bubble-attachments", content: [
            ["type": "text", "text": "请参考附件调整布局。"],
            ["type": "image", "name": "layout-reference.tiff", "source": ["kind": "base64", "data": image]],
            ["type": "file", "name": "layout-requirements.txt"]
        ])
    ]
    static let firstTurn: [KimiMessage] = [users[0],
        message("bubble-tools", role: "assistant", content: [
            ["type": "tool_use", "tool_call_id": "bubble-which", "tool_name": "Bash", "input": ["command": "which superpowers"]],
            ["type": "tool_use", "tool_call_id": "bubble-fetch", "tool_name": "FetchURL", "input": ["url": "https://example.com/skills"]]
        ]),
        message("bubble-results", role: "tool", content: [
            ["type": "tool_result", "tool_call_id": "bubble-which", "output": "Not installed.", "is_error": false],
            ["type": "tool_result", "tool_call_id": "bubble-fetch", "output": "Offline preview fixture.", "is_error": false]
        ]),
        message("bubble-answer", role: "assistant", content: [["type": "text", "text": "我会继续调研更轻量的方案。"]])
    ]
    static var messages: [KimiMessage] { firstTurn + users.dropFirst() }
}

@MainActor private func checkUserMessageLayout() async {
    setbuf(stdout, nil)
    func require(_ condition: Bool, _ message: String, line: UInt = #line) {
        if !condition { fputs("FAIL: \(message) (line \(line))\n", stderr); exit(1) }
    }
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    func render<Content: View>(_ content: Content, width: CGFloat, scheme: ColorScheme) async -> (host: NSHostingController<AnyView>, window: NSWindow) {
        let host = NSHostingController(rootView: AnyView(content
            .environment(\.colorScheme, scheme).fixedSize(horizontal: false, vertical: true)
            .background(Color(nsColor: .textBackgroundColor))))
        host.sizingOptions = []
        host.safeAreaRegions = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 1_200), styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentViewController = host
        window.orderFront(nil)
        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(50))
            let size = host.sizeThatFits(in: CGSize(width: width, height: 1_000_000))
            window.setContentSize(NSSize(width: width, height: ceil(size.height)))
            host.view.layoutSubtreeIfNeeded()
        }
        return (host, window)
    }
    func snapshot(_ view: NSView, name: String) -> NSBitmapImageRep {
        for text in descendants(view).compactMap({ $0 as? ReplyTextView }) {
            text.layoutManager!.ensureLayout(for: text.textContainer!)
            text.needsDisplay = true
        }
        view.window!.displayIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        context.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        context.scaleBy(x: 2, y: -2)
        view.effectiveAppearance.performAsCurrentDrawingAppearance { view.layer!.render(in: context) }
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name).png"))
        return bitmap
    }
    func rect(_ view: NSView, in root: NSView) -> CGRect {
        let frame = view.convert(view.bounds, to: root)
        return root.isFlipped ? frame : CGRect(x: frame.minX, y: root.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }
    for scheme in [CommandLine.arguments.contains("--dark") ? ColorScheme.dark : .light] {
        var longHeights: [CGFloat: CGFloat] = [:]
        for width: CGFloat in [700, 420] {
            for (index, message) in UserBubbleFixture.users.enumerated() {
                let rendered = await render(KimiMessageView(message: message, tools: [:], api: nil, sessionId: "bubble-check"), width: width, scheme: scheme)
                let root = rendered.host.view
                let textViews = descendants(root).compactMap { $0 as? ReplyTextView }
                require(!textViews.isEmpty, "User message must render native text")
                for text in textViews {
                    let frame = rect(text, in: root)
                    require(text.isSelectable && !text.isEditable, "Native selection must remain available")
                    require(frame.height >= text.measure(width: frame.width).height - 1, "\(message.id) text must not be clipped: frame \(frame), measured \(text.measure(width: frame.width))")
                    if text.enclosingScrollView == nil {
                        require(frame.minX >= width * 0.15 + 14 - 1 && frame.maxX <= width - 14 + 1, "\(message.id) text must stay inside the 72% bubble and padding: \(frame)")
                    }
                }
                if index == 0 {
                    let text = textViews[0], frame = rect(textViews[0], in: root)
                    let ideal = text.measure(width: nil)
                    require(abs(frame.width - ideal.width) <= 1, "Short messages must use their natural width")
                    require(abs(frame.maxX - (width - UserMessageStyle.horizontalPadding)) <= 1, "Bubble must be right aligned")
                    require(abs(frame.minY - (UserMessageStyle.topSpacing + UserMessageStyle.topPadding)) <= 1
                        && abs(root.bounds.height - frame.maxY - UserMessageStyle.bottomPadding) <= 1,
                        "Bubble must keep its token vertical padding without extra bottom margin: minY \(frame.minY), bottom \(root.bounds.height - frame.maxY)")
                    text.setSelectedRange(NSRange(location: 0, length: (text.string as NSString).length))
                    require((text.string as NSString).substring(with: text.selectedRange()) == UserBubbleFixture.shortText, "Native selection must preserve the complete message")
                    text.setSelectedRange(NSRange(location: 0, length: 0))
                }
                if index == 1 { longHeights[width] = root.bounds.height }
                let bitmap = snapshot(root, name: "\(message.id)-\(Int(width))-\(scheme)")
                let scale = CGFloat(bitmap.pixelsWide) / width
                let textFrame = rect(textViews[0], in: root).intersection(root.bounds)
                var darkest: CGFloat = 1, lightest: CGFloat = 0
                for y in stride(from: Int(textFrame.minY * scale), to: Int(textFrame.maxY * scale), by: 2) {
                    for x in stride(from: Int(textFrame.minX * scale), to: Int(textFrame.maxX * scale), by: 2) {
                        let shade = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent
                        darkest = min(darkest, shade); lightest = max(lightest, shade)
                    }
                }
                require(lightest - darkest > 0.45, "Native text must be visible in the rendered \(scheme) snapshot")
                // Scan at the text's own midline: near the top edge the rounded
                // corner (radius 20) clips the first fully-paper pixels by up to
                // a point per side and the width comparison lies.
                let scanY = Int(rect(textViews[0], in: root).midY * scale)
                let paper = bitmap.colorAt(x: bitmap.pixelsWide - Int(7 * scale), y: scanY)!.usingColorSpace(.deviceRGB)!
                let background = bitmap.colorAt(x: 0, y: scanY)!.usingColorSpace(.deviceRGB)!
                require(abs(paper.redComponent - background.redComponent) > 0.015, "Bubble background must remain visible")
                let paperPixels = (0..<bitmap.pixelsWide).filter { x in
                    let color = bitmap.colorAt(x: x, y: scanY)!.usingColorSpace(.deviceRGB)!
                    return abs(color.redComponent - paper.redComponent) < 0.003
                        && abs(color.greenComponent - paper.greenComponent) < 0.003
                        && abs(color.blueComponent - paper.blueComponent) < 0.003
                }
                let bubbleWidth = CGFloat(paperPixels.last! - paperPixels.first! + 1) / scale
                require(bubbleWidth <= width * 0.72 + 1, "Rendered bubble must not exceed 72%: \(bubbleWidth)")
                require(abs(CGFloat(paperPixels.last! + 1) / scale - width) <= 1, "Rendered bubble must be right aligned")
                if index == 0 {
                    require(abs(bubbleWidth - textViews[0].measure(width: nil).width - UserMessageStyle.horizontalPadding * 2) <= 1, "Short bubble must hug its text and padding: bubble \(bubbleWidth), text \(textViews[0].measure(width: nil).width)")
                }
                if index == 3 {
                    var left = bitmap.pixelsWide, right = 0, pixels = 0
                    for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
                        for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                            let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!
                            if color.blueComponent > 0.8 && color.redComponent < 0.2 && color.greenComponent > 0.3 && color.greenComponent < 0.7 {
                                left = min(left, x); right = max(right, x); pixels += 1
                            }
                        }
                    }
                    require(pixels > 1_000, "Image attachment must finish decoding and render")
                    require(CGFloat(left) / scale >= width * 0.15 + 14 - 1 && CGFloat(right) / scale <= width - 14 + 1, "Image must fit inside the bubble")
                }
                print("PASS: \(message.id), \(Int(width)) pt, \(scheme), height \(root.bounds.height)")
                rendered.window.close()
            }
            let rendered = await render(ConversationTranscript(messages: UserBubbleFixture.firstTurn, sessionId: "bubble-spacing-\(width)-\(scheme)", foldsProcess: false), width: width, scheme: scheme)
            let root = rendered.host.view
            let entries = ConversationTimelineEntry.make(UserBubbleFixture.firstTurn)
            let rows = descendants(root)
            let user = rows.first { $0.identifier?.rawValue == entries[0].id }!
            let process = rows.first { $0.identifier?.rawValue == entries[1].id }!
            // User row (message) to the following process record: exactly the
            // entry spacing (the historical "+2" inset no longer exists).
            let measuredGap = rect(process, in: root).minY - rect(user, in: root).maxY
            let expectedGap = ReplyStyle.entrySpacing
            require(abs(measuredGap - expectedGap) <= 1, "Process records must be \(Int(expectedGap)) pt below the user bubble (measured \(measuredGap))")
            let answer = rows.compactMap { $0 as? ReplyTextView }.first { $0.string == "我会继续调研更轻量的方案。" }!
            require(abs(rect(answer, in: root).minX) <= 1, "Assistant replies must keep their existing left alignment")
            _ = snapshot(root, name: "bubble-transcript-\(Int(width))-\(scheme)")
            rendered.window.close()
        }
        require(longHeights[420]! > longHeights[700]!, "Narrow columns must reflow long prompts")
    }
    print("PASS: user bubble layout, native selection, attachments, process spacing and light/dark snapshots")
}
