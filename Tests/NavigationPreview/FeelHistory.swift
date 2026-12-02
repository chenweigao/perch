import AppKit
import Foundation
import WorkbenchCore

// Feel-loop fixture (tests-only): a synthetic, deterministic conversation whose
// content mix resembles a long coding session. Every ten turns: five replies
// with code blocks (20 to 70 lines, four languages), two tables, one display
// and inline math block, one Mermaid block (no mermaid.js is bundled in this
// fixture, so it renders as a code card), three tool-step groups, one long
// prompt left collapsed and one expanded; every twentieth turn adds an image.
// Text is unique per turn so content-keyed caches see distinct rows, as in a
// real history. No real session, file or remote host is read.
enum FeelHistory {
    static let sessionTitle = "FeelBench 长会话"
    static let epoch = "feel-epoch"
    static let liveTurnID = 9_001

    /// What each turn of the ten-turn cycle shows; the visual gate anchors on these.
    static let kinds = ["tools-swift", "table", "collapsed-prompt-python", "tools-math", "typescript",
                        "mermaid", "thinking-prose", "expanded-prompt-swift-table", "long-prose", "shell"]

    static func messageID(_ salt: String, _ turn: Int, _ suffix: String) -> String {
        salt + String(format: "%05d", turn) + suffix
    }

    /// Long prompts on turns 2 mod 10 stay collapsed; those on 7 mod 10 start
    /// expanded, through the same remembered-expansion record a reader's click writes.
    static func seedExpansions(turns: Int, salt: String, session: String) {
        for turn in stride(from: 7, to: turns, by: 10) {
            ConversationReadingMemory.shared.expansions["\(session):\(messageID(salt, turn, "u")):user-prompt"] = true
        }
    }

    /// Turn indices for the visual gate: one of each kind plus an image turn.
    static func visualAnchors(turns: Int) -> [(turn: Int, label: String)] {
        let base = (turns / 2 / 20) * 20
        return kinds.enumerated().map { (base + $0.offset, $0.element) } + [(base + 19, "image")]
    }

    static func conversation(turns: Int, salt: String, session: String, streaming: Bool = false) throws -> KimiConversation {
        var messages: [[String: Any]] = []
        func add(_ turn: Int, _ suffix: String, _ role: String, _ content: [[String: Any]]) {
            let id = messageID(salt, turn, suffix)
            messages.append(["id": id, "role": role, "created_at": id, "content": content])
        }
        func text(_ value: String) -> [String: Any] { ["type": "text", "text": value] }
        func tools(_ turn: Int, _ names: [(String, [String: Any], Any)], thinking: String? = nil) {
            for (index, tool) in names.enumerated() {
                let call = "\(salt)call-\(turn)-\(index)"
                var parts: [[String: Any]] = []
                if index == 0, let thinking { parts.append(["type": "thinking", "thinking": thinking]) }
                parts.append(["type": "tool_use", "tool_call_id": call, "tool_name": tool.0, "input": tool.1])
                add(turn, "t\(index)", "assistant", parts)
                add(turn, "r\(index)", "tool", [["type": "tool_result", "tool_call_id": call, "is_error": false, "output": tool.2]])
            }
        }
        for turn in 0..<turns {
            let n = turn + 1
            switch turn % 10 {
            case 0:
                add(turn, "u", "user", [text("第 \(n) 轮：检查 RowGeometry\(n) 在窄窗口下为什么会重新测量，给出修复。")])
                tools(turn, [("Read", ["path": "/fixture/Sources/RowGeometry\(n).swift"], ["summary": "读取 \(40 + n % 30) 行", "rows": rows(n, 6)]),
                             ("Bash", ["command": "swift test --filter RowGeometry\(n)"], ["stdout": testLog(n)])],
                      thinking: thinking(n))
                add(turn, "a", "assistant", [text(heading(n, "修复方案") + prose(n, 2) + fence("swift", swift(n, 40)) + prose(n + 1, 1))])
            case 1:
                add(turn, "u", "user", [text("第 \(n) 轮：把这几个模块的耗时整理成表。")])
                add(turn, "a", "assistant", [text(heading(n, "耗时汇总") + prose(n, 1) + table(n, rows: 7) + prose(n + 2, 1))])
            case 2:
                add(turn, "u", "user", [text(longPrompt(n))])
                add(turn, "a", "assistant", [text(heading(n, "脚本") + prose(n, 1) + fence("python", python(n, 25)) + list(n))])
            case 3:
                add(turn, "u", "user", [text("第 \(n) 轮：推导惯性滚动的位移，并改一下参数。")])
                tools(turn, [("Edit", ["path": "/fixture/Sources/Momentum\(n).swift", "old": "tau = 0.32", "new": "tau = 0.5"], ["summary": "1 处修改"]),
                             ("Bash", ["command": "swift build -c release"], ["stdout": buildLog(n)]),
                             ("Grep", ["pattern": "decelerationRate", "path": "/fixture"], ["matches": rows(n, 4)])])
                add(turn, "a", "assistant", [text(heading(n, "推导") + math(n) + prose(n, 1))])
            case 4:
                add(turn, "u", "user", [text("第 \(n) 轮：前端那边的虚拟列表也要同样处理。")])
                add(turn, "a", "assistant", [text(heading(n, "TypeScript 实现") + prose(n, 1) + fence("typescript", typescript(n, 70)))])
            case 5:
                add(turn, "u", "user", [text("第 \(n) 轮：画一下滚动时的处理流程。")])
                add(turn, "a", "assistant", [text(heading(n, "流程") + fence("mermaid", mermaid(n)) + prose(n, 2))])
            case 6:
                add(turn, "u", "user", [text("第 \(n) 轮：先查一下哪些地方调用了 refreshVisibleRows。")])
                tools(turn, [("Grep", ["pattern": "refreshVisibleRows", "path": "/fixture/Sources"], ["matches": rows(n, 8)]),
                             ("Read", ["path": "/fixture/Sources/Document\(n).swift"], ["summary": "读取 120 行", "rows": rows(n + 3, 10)])],
                      thinking: thinking(n + 1))
                add(turn, "a", "assistant", [text(heading(n, "调用点") + prose(n, 2) + list(n) + "> 这些调用都在主线程上，滚动时每帧最多一次。\n\n" + prose(n + 4, 1))])
            case 7:
                add(turn, "u", "user", [text(longPrompt(n))])
                add(turn, "a", "assistant", [text(heading(n, "结论") + prose(n, 1) + fence("swift", swift(n, 20)) + table(n, rows: 4))])
            case 8:
                add(turn, "u", "user", [text("第 \(n) 轮：详细解释一下为什么快速滚动时会掉帧。")])
                add(turn, "a", "assistant", [text(heading(n, "原因") + prose(n, 3) + "### 细节\n\n" + prose(n + 7, 3))])
            default:
                add(turn, "u", "user", [text("第 \(n) 轮：给一个可以复现的命令序列。")])
                add(turn, "a", "assistant", [text(heading(n, "复现步骤") + prose(n, 1) + fence("bash", shell(n, 30)) + prose(n + 5, 1))])
            }
            if turn % 20 == 19 {
                add(turn, "i", "assistant", [text("对比截图如下："),
                                             ["type": "image", "name": "feel-\(turn / 20 % 4).png",
                                              "source": ["kind": "base64", "data": image(turn / 20 % 4)]]])
            }
        }
        if streaming {
            messages.append(["id": salt + "live-user", "role": "user", "created_at": salt + "live-user",
                             "content": [text("请继续分析，并给出完整的改造方案。")]])
        }
        let sessionObject: [String: Any] = ["id": session, "title": sessionTitle, "updated_at": "2026-12-02", "busy": streaming,
                                            "metadata": ["cwd": "/fixture"], "agent_config": ["model": "fixture/deterministic"]]
        var snapshot: [String: Any] = ["as_of_seq": 1, "epoch": epoch, "session": sessionObject,
                                       "messages": ["items": messages, "has_more": false],
                                       "pending_approvals": [], "pending_questions": []]
        if streaming {
            snapshot["in_flight_turn"] = ["turn_id": liveTurnID, "assistant_text": "", "thinking_text": "", "running_tools": []]
        }
        let data = try JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])
        return KimiConversation(try KimiWire.decoder().decode(KimiSnapshot.self, from: data))
    }

    /// The streamed reply for S3, cut into chunks of eight characters (graphemes,
    /// so no chunk splits a surrogate pair). Offsets are UTF-16, as on the wire.
    static func streamChunks() -> [(offset: Int, text: String)] {
        var reply = ""
        for part in 0..<6 {
            reply += heading(900 + part, "改造步骤 \(part + 1)") + prose(900 + part, 2)
            reply += part % 2 == 0 ? fence("swift", swift(900 + part, 24)) : list(900 + part)
            if part == 3 { reply += table(900 + part, rows: 5) }
        }
        var chunks: [(Int, String)] = []
        var offset = 0
        var current = ""
        for character in reply {
            current.append(character)
            if current.count == 8 {
                chunks.append((offset, current)); offset += current.utf16.count; current = ""
            }
        }
        if !current.isEmpty { chunks.append((offset, current)) }
        return chunks
    }

    static func deltaEvent(session: String, offset: Int, text: String) throws -> KimiEvent {
        let event: [String: Any] = ["type": "assistant.delta", "session_id": session, "epoch": epoch, "seq": 1, "volatile": true,
                                    "offset": offset, "payload": ["agentId": "main", "turnId": liveTurnID, "delta": text]]
        return try KimiWire.decodeEvent(from: JSONSerialization.data(withJSONObject: event))
    }

    // MARK: Content generators

    private static let sentences = [
        "滚动路径上的每一帧都要在 8.33ms 内完成布局、绘制和提交，", "estimated rows are replaced by measured heights as they enter the viewport, ",
        "所以锚点必须保持在同一行的同一偏移上，", "and a revisit should reuse the cached `NSTextLayoutManager` fragments, ",
        "否则重新测量会把主线程占满，", "which is exactly where **trackpad drags** start to lag behind the finger. ",
        "这里的数字只来自合成夹具，", "not from any real session, so the comparison stays reproducible. ",
        "代码块的语法高亮在后台完成，", "while `ReplyTextView` draws the attributed string it already prepared. ",
        "表格的列宽按内容测量一次，", "then reused for every redraw until the reading width changes. ",
    ]

    private static func prose(_ seed: Int, _ paragraphs: Int) -> String {
        (0..<paragraphs).map { paragraph in
            let start = (seed * 5 + paragraph * 3) % sentences.count
            let body = (0..<6).map { sentences[(start + $0) % sentences.count] }.joined()
            return "第 \(seed) 组第 \(paragraph + 1) 段：" + body + "（编号 \(seed * 31 + paragraph)）"
        }.joined(separator: "\n\n") + "\n\n"
    }

    private static func heading(_ seed: Int, _ title: String) -> String { "## \(title) · \(seed)\n\n" }

    private static func fence(_ language: String, _ body: String) -> String { "```\(language)\n\(body)\n```\n\n" }

    private static func list(_ seed: Int) -> String {
        """
        - 第一步：确认第 \(seed) 轮的行高缓存命中，`hit_rate` 不低于 0.9。
        - 第二步：只在宽度变化时失效，**不要**在每次滚动时清空。
          - 嵌套项：图片和公式的尺寸同样缓存。
          - 嵌套项：流式输出只更新最后一行。
        - 第三步：用同机交替 A/B 验证，记录 p99 和最坏的一帧。

        """ + "\n"
    }

    private static func table(_ seed: Int, rows count: Int) -> String {
        var lines = ["| 模块 | 状态 | 耗时 (ms) | 说明 |", "| --- | --- | ---: | --- |"]
        let names = ["row geometry", "text layout", "syntax highlight", "image decode", "table measure", "math render", "fold rows"]
        for index in 0..<count {
            let value = Double((seed * 13 + index * 7) % 400) / 10
            lines.append("| \(names[index % names.count]) | \(index % 3 == 0 ? "通过" : "待查") | \(value) | 第 \(seed) 轮 · \(index + 1) |")
        }
        return lines.joined(separator: "\n") + "\n\n"
    }

    private static func math(_ seed: Int) -> String {
        """
        设松手时的速度为 \\(v_0 = \(4000 + seed % 9 * 500)\\) pt/s，衰减时间常数为 \\(\\tau\\)，速度按 \\(v(t) = v_0 e^{-t/\\tau}\\) 衰减。

        $$
        s = \\int_0^{\\infty} v_0 e^{-t/\\tau}\\,dt = v_0 \\tau
        $$

        取 \\(\\tau = 0.5\\) s 时，位移约为 \\(s = \(2000 + seed % 9 * 250)\\) pt，大约要滚过 \\(\\lceil s / 860 \\rceil\\) 屏。


        """
    }

    private static func mermaid(_ seed: Int) -> String {
        """
        flowchart LR
            A[滚动事件 \(seed)] --> B{已测高度?}
            B -- 是 --> C[复用行]
            B -- 否 --> D[测量并挂载]
            D --> E[更新偏移与锚点]
            C --> F[提交这一帧]
            E --> F
        """
    }

    private static func swift(_ seed: Int, _ count: Int) -> String {
        var lines = ["import AppKit", "", "/// Row geometry for fixture turn \(seed).", "struct RowGeometry\(seed): Equatable {"]
        var index = 0
        while lines.count < count - 1 {
            switch index % 6 {
            case 0: lines.append("    let offset\(index): CGFloat = \(Double(seed * 7 + index) / 4)")
            case 1: lines.append("    // Keeps measured height \(index) stable across revisits; see #\(seed + index).")
            case 2: lines.append("    func height\(index)(width: CGFloat) -> CGFloat { width > \(320 + index) ? \(index * 3 + 18) : \(index * 2 + 24) }")
            case 3: lines.append("    var label\(index): String { \"row-\" + String(\(seed)) + \"-\(index) 中文标签\" }")
            case 4: lines.append("    static let thresholds\(index) = [\(index), \(seed % 97), \(index * seed % 13)]")
            default: lines.append("    mutating func reset\(index)() { if offset0 < \(index) { cache.removeAll(keepingCapacity: true) } }")
            }
            index += 1
        }
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    private static func python(_ seed: Int, _ count: Int) -> String {
        var lines = ["import json", "import statistics", "", "def summarize_\(seed)(runs):", "    \"\"\"Median and spread for turn \(seed).\"\"\""]
        var index = 0
        while lines.count < count {
            switch index % 4 {
            case 0: lines.append("    values_\(index) = [run[\"hitch_ms_per_s\"] for run in runs if run[\"pair\"] % \(index % 5 + 2) == 0]")
            case 1: lines.append("    # spread \(index): max minus min of the base arm, turn \(seed)")
            case 2: lines.append("    band_\(index) = max(values_\(index - 2), default=0) - min(values_\(index - 2), default=0)")
            default: lines.append("    print(json.dumps({\"turn\": \(seed), \"median\": statistics.median(values_\(index - 3) or [0])}))")
            }
            index += 1
        }
        return lines.joined(separator: "\n")
    }

    private static func typescript(_ seed: Int, _ count: Int) -> String {
        var lines = ["import { useLayoutEffect, useRef } from \"react\";", "", "export interface Row\(seed) { id: string; height?: number }", ""]
        var index = 0
        while lines.count < count {
            switch index % 5 {
            case 0: lines.append("export function measure\(index)(rows: Row\(seed)[], width: number): number {")
            case 1: lines.append("  const estimate = rows.length * \(140 + index % 40); // fixture \(seed)")
            case 2: lines.append("  return rows.reduce((sum, row) => sum + (row.height ?? estimate / rows.length), \(index));")
            case 3: lines.append("}")
            default: lines.append("")
            }
            index += 1
        }
        return lines.joined(separator: "\n")
    }

    private static func shell(_ seed: Int, _ count: Int) -> String {
        var lines = ["#!/bin/bash", "set -euo pipefail", "# Reproduce fixture turn \(seed) on a clean checkout."]
        var index = 0
        while lines.count < count {
            switch index % 3 {
            case 0: lines.append("git switch -C perf/feel-\(seed)-\(index) origin/main")
            case 1: lines.append("scripts/build-navigation-preview.sh > \"build-\(seed)-\(index).log\" 2>&1")
            default: lines.append("grep -E 'hitch|error' \"build-\(seed)-\(index - 1).log\" | head -\(index % 9 + 3) || true")
            }
            index += 1
        }
        return lines.joined(separator: "\n")
    }

    private static func longPrompt(_ seed: Int) -> String {
        "第 \(seed) 轮：下面是背景，请先通读再回答。\n\n" + (0..<10).map { index in
            "背景 \(index + 1)：" + (0..<4).map { sentences[(seed + index * 2 + $0) % sentences.count] }.joined()
        }.joined(separator: "\n\n")
    }

    private static func thinking(_ seed: Int) -> String {
        "先确认第 \(seed) 轮的问题是不是每帧都会触发。\n" + prose(seed + 11, 1)
    }

    private static func rows(_ seed: Int, _ count: Int) -> [String] {
        (0..<count).map { "Sources/Fixture\(seed % 17)/File\($0).swift:\(seed * 3 + $0 * 11): let value = cache[\(seed + $0)]" }
    }

    private static func testLog(_ seed: Int) -> String {
        (0..<8).map { "Test Case 'RowGeometry\(seed)Tests.test\($0)' passed (0.\(String(format: "%03d", (seed * 7 + $0) % 1000)) seconds)." }
            .joined(separator: "\n")
    }

    private static func buildLog(_ seed: Int) -> String {
        "Compiling AgentWorkbench Momentum\(seed).swift\nBuild complete! (\(seed % 40 + 10).\(seed % 10)s)"
    }

    private static var images: [Int: String] = [:]

    /// A 1200x800 PNG drawn in-process (four variants), standing in for a screenshot.
    private static func image(_ variant: Int) -> String {
        if let cached = images[variant] { return cached }
        let width = 1200, height = 800
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return "" }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let hues: [CGFloat] = [0.58, 0.08, 0.33, 0.75]
        NSGradient(starting: NSColor(hue: hues[variant], saturation: 0.35, brightness: 0.95, alpha: 1),
                   ending: NSColor(hue: hues[variant], saturation: 0.6, brightness: 0.55, alpha: 1))?
            .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 35)
        for index in 0..<24 {
            NSColor(white: 1, alpha: 0.18 + CGFloat(index % 4) * 0.08).setFill()
            NSBezierPath(roundedRect: NSRect(x: 40 + (index % 6) * 190, y: 60 + (index / 6) * 180, width: 160, height: 140),
                         xRadius: 14, yRadius: 14).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let encoded = rep.representation(using: .png, properties: [:])?.base64EncodedString() ?? ""
        images[variant] = encoded
        return encoded
    }
}
