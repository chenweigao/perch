# B23 原型：正文滚动容器从 SwiftUI ScrollView 换成原生 NSScrollView

状态：原型（owner 2026-12-07 授权，循环线程在 tick 循环之外推进）。
分支：`exp/appkit-transcript-scroll-20261207`（基于 main `284ef0be`）。
工作树：`~/code/_worktrees/appkit-transcript-scroll/perch`。
约束继承 feel-loop：外观和功能不变、不碰敏感路径、测量只走 `scripts/feel-loop/`；
与 tick 不同的是不受 120 行限额（结构性改造，最终由 owner 审 PR 落地）。

## 1. 问题与证据

窗口根 hosting view 几乎每帧布局一次，来源是 SwiftUI ScrollView 把滚动位置放进图状态：

- census（job feel-census-20261203-111804）：S1 根 hosting 布局 3,758 次/28s、S3 2,226 次/22s，
  S3 里其独占布局时间约占窗口 24%；调用链 `ScrollViewHelper.updateGraphState` → `requestImmediateUpdate`、
  各 representable 的 `AppKitPlatformViewHost.invalidateLayout`。
- attribution-20261204-3.json（sha d2ac187b）：S1 `framework.swiftui_graph` 桶约占主线程 18%。
- 已排除：把 `onScrollGeometryChange` 换成 AppKit 观察，根布局次数不变
  （census job feel-census-20261203-111949）——触发源是 ScrollView 自身，不是某个可摘的修饰符。

文档本体 `ConversationDocumentView` 已是原生 NSView，行挂载/虚拟化/reveal/锚点恢复全部原生；
SwiftUI ScrollView 只贡献滚动偏移的图状态往返。换成自有的 NSScrollView 后，滚动步进完全不进 SwiftUI 图。

## 2. 现有承载链（main 284ef0be）

```
ConversationScrollView (ConversationScrollControls.swift:156)
└─ GeometryReader
   └─ ScrollView                          ← 要替换的对象
      └─ VStack(spacing: entrySpacing) { content }   ← content 为调用方 ViewBuilder（含 transcript 前后附加视图）
         .environment(\.conversationViewport, …)
         .padding(.vertical, 12).frame(readingWidth).padding(.horizontal, …).frame(center)
         .coordinateSpace("conversation-content")
         .background { ConversationScrollObserver }  ← 滚轮监视器 + live-scroll 通知
      .scrollIndicators(showsScrollIndicator ? .automatic : .hidden, .vertical)
      .scrollEdgeEffectHidden(.top)
      .background(ConversationViewportView)          ← MarkerView setFrame* → viewport.refresh()
      .overlay(.trailing) { ConversationTurnNavigator }
      .modifier(ConversationBottomBar(bar:controls:)) ← safeAreaBar(composer) + 自绘渐隐 + 浮动控件
   .onScrollGeometryChange(contentSize) → onContentSizeChange
```

`ConversationTranscript` 在 content 内：投影行 → `ConversationRows`（引用传递，#401）→
`ConversationDocumentSizingHost`（@State measured 高度）→ `ConversationDocumentHost`
（NSViewRepresentable，sizeThatFits = document.measure(width:)）→ `ConversationDocumentView`。
文档在内容坐标系的 minY 经 `onGeometryChange`(conversation-content) → `ConversationDocumentLayout.updateOrigin`。

## 3. 耦合点清单（替换必须逐项给等价物）

| # | 耦合 | 消费方 | 原生等价物 |
| --- | --- | --- | --- |
| C1 | `proxy.scrollTo("bottom", anchor:.bottom)` | Kimi/NativeAgentView + 夹具 FeelBench:99/103、App:149、JointInteraction:54 | 新命令式 API `viewport.scrollToEnd()`：`clip.scroll(to: contentHeight - visibleHeight)`；落点与 anchor .bottom 相同 |
| C2 | `proxy.scrollTo("pending-interactions", anchor:.top)` | Kimi:502、NativeAgent:159（仅生产代码） | 按锚点视图在文档中的 frame 滚动（锚点是 content 内 1pt Color.clear；用 hosting 文档内 geometry 或改为传 y 偏移的 API） |
| C3 | `onScrollGeometryChange(contentSize)` → `onContentSizeChange` | ConversationScrollView 自己 | 文档 frame 变化通知（boundsDidChange / frameDidChange）→ 回调 |
| C4 | `safeAreaBar(bar:)`（composer 浮于底部、内容下衬） | ConversationBottomBar | 外层 ZStack 放 bar + `NSScrollView.contentInsets.bottom = bar 高度`（autoadjust 关）；渐隐/浮动控件已是自绘，平移即可 |
| C5 | `.scrollIndicators(!follow ? .automatic : .hidden)` | 阅读时显示knob | `hasVerticalScroller` + overlay + `autohidesScrollers`；运行中切换可见性 |
| C6 | `.scrollEdgeEffectHidden(.top/.bottom)` | 设计决定（系统口袋难看） | macOS 26 NSScrollView 默认是否画边缘效果待实测；若有，找 AppKit 开关（存在性未验证，见 R3） |
| C7 | `coordinateSpace("conversation-content")` + `onGeometryChange(minY)` → contentOrigin | 文档定位锚点恢复 | `ConversationDocumentView` 在 hosting 文档里的 frame 由 AppKit 布局给出：在 setFrameOrigin/viewDidMoveToSuperview 里直接推 `updateOrigin`，去掉图往返 |
| C8 | `ConversationScrollObserver.enclosingScrollView`、live-scroll 通知 | 跟随模式 | 原生 NSScrollView 同样满足（现在拿到的本来就是 SwiftUI 内部的 NSScrollView）；通知由真 clip view 发出，行为只会更直接 |
| C9 | 滚轮监视器 `visibleRect.contains(event 位置)` | 意图探测 | 不变（窗口坐标命中判断与滚动容器实现无关） |
| C10 | 键盘滚动/VoiceOver（方向键、翻页、scroll accessibility） | §12 要求保留 | NSScrollView 原生 keyViewLoop + accessibility；逐项对照验收（R4） |
| C11 | `showsScrollIndicator`、`hasOlderHistory`、topGutter、turn rail overlay、书签菜单 | 视觉构成 | rail/书签/浮动控件留在 SwiftUI overlay 层（不随滚动，无需进文档）；topGutter 变为文档容器 padding |

## 4. 方案

新增 `NativeTranscriptScrollContainer: NSViewRepresentable`（ConversationScrollControls.swift 内部实现）：

- `NSScrollView`：仅纵向、`borderType .noBorder`、`drawsBackground false`、overlay scrollers、
  `verticalScrollElasticity .allowed`（对齐 SwiftUI 默认，实测校准）、`contentInsets` 承载 C4。
- `documentView = NSHostingView(rootView: 原 VStack+padding+frame+coordinateSpace 链)`：
  调用方 content 不改结构，SwiftUI 布局数学不变（列宽、行距、内边距全保留）；
  hosting view 用 `sizingOptions = [.intrinsicContentSize]` 或以 fittingSize 驱动 document frame，
  宽度钉住 clip 宽度（纵向单轴滚动）。
- `ConversationScrollView` 公共 API 不变（content/bar 两个 ViewBuilder、全部回调），
  仅 body 内部把 ScrollView 子树换成容器；C1/C2 通过 `ConversationViewport` 增加
  `scrollToEnd()` / `scrollTo(y:)`（viewport 本来就贯穿 environment，生产调用方改为用它）。
- SizingHost 的 `@State measured` 高度回路保留（文档高仍由 `measure(width:)` 单一来源），
  但不再经由 SwiftUI ScrollView 的 contentSize 图状态。

**夹具 delta（需 owner 单独批准，先不提交）**：FeelBench/App/JointInteraction 三处
`proxy.scrollTo("bottom")` → `viewport.scrollToEnd()`。语义逐像素等价（都落到内容底），
A/B 两臂各用自己的夹具构建，layout/visual/输入路径门禁比较的是输出，仍然成立；
FeelBench 的校准步（拖动必须精确移动指定距离）会机械验证滚动物理等价。

## 5. 阶段

- **P1 骨架**：容器 + C3/C5/C7/C11；C1（scrollToEnd）+ 生产调用方切换；先不管 C4（bar 用 overlay 近似）。
  编译验证：本地无法编 AppKit（Linux），走 feel-loop A/B 作业的构建段或 CI fixture build 拿错误。
- **P2 等价**：C4 contentInsets、C6 边缘效果、C10 键盘/VoiceOver；跑 HostLifecycleChecks 四套
  （StreamingCadence/ReadingDesign/ReadingCanvas/StreamingRendering）+ local-gates + CI navigation fixture build。
- **P3 测量**：`ab-dispatch.sh 284ef0be <cand> S1`（守护默认）→ 视结果加 S2/S3；
  另投 attribution 对比 `framework.swiftui_graph` 与根布局次数（census 口径）。
  预期收益上限：S1 主线程的 swiftui_graph 大部分（≈18%）+ appkit_layout 一部分；按 §11.4 不当真，交判决。
- **P4 落地**：owner 审 PR；夹具 delta 单独 PR 或与主 PR 同批（owner 定）；AGENTS.md/docs/architecture 相应更新。

## 6. 风险登记

- R1 滚动物理差异（惯性/回弹/像素响应）：FeelBench 校准步兜底，不过校准=方案失败，早暴露。
- R2 knob 视觉不一致：SwiftUI 与 AppKit 用的是同一系统 scroller，预期一致；深色/浅色截图对比。
- R3 macOS 26 NSScrollView 边缘效果无公开关闭 API（B25 同款问题）：若默认就画口袋且关不掉 → 方案降级
  （只在正文容器上试 `layer` 级遮罩属于改外观，不可接受）→ 及时止损，报告 owner。
- R4 键盘/VoiceOver 回归：逐项对照清单验收；发现不可等价项即记录并停下来问 owner。
- R5 首帧/尺寸变化时 hosting 文档高度回路（fittingSize → document frame → clip）出现一帧空窗：
  用 `NSHostingView` 的 intrinsic 失效回调同步设 frame；对照 StreamingCadence 检查。
- R6 与每小时 tick 共用 mac-mini：PerfRunner 队列串行，冲突时 tick 作业优先；原型构建失败信息从作业日志取。
- R7 夹具 delta 未获批前，S3 的跟随滚动在原型分支上不工作 → P3 的 S3 测量必须在夹具 delta 就位后做。

## 7. owner 决定（2026-12-07）

1. 夹具 delta：**批准**（FeelBench/App/JointInteraction 的 proxy.scrollTo → 新 API）。
2. 落地形态：**一个大 PR**。
3. `pending-interactions`：**走新 viewport/controller API**，不保留 SwiftUI 锚点通道。
