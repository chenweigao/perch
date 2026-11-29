# Native reply reading

Kimi, OMP and Qoder use the same native Markdown renderer. Swift Markdown 0.8.0
parses CommonMark/GFM into `ReplyDocument`; SwiftUI renders the document without
HTML execution or a WebView. Remote image references inside Markdown show their
alt text; dedicated conversation attachments keep their existing renderer.

> Current reading metrics come from `ReadingScale` / `ReplyStyle` and are
> specified in [ui-spec 正文刻度](design/ui-spec.md#正文刻度). The sections after
> this introduction are dated feature records; sizes they quote may be historical.

The reading column (680 pt) and composer (704 pt shell, 12 pt inner inset) share
one centered rail. Short replies stay
left-aligned within that column. Body text uses the macOS system font at the
reader's size (14–18 pt, default 14) on a constant-leading line (size + 10, so
14/24); H1, H2 and H3 step up 7, 5 and 4 pt and H4–H6 stay at the body size (see
[ui-spec 正文刻度](design/ui-spec.md#正文刻度)). H1–H3 are bold and H4–H6 semibold
(the document reader keeps medium headings); strong text is at least semibold,
including strong text nested inside a heading or inline code, and table headers
are medium. H1–H3 have 32 pt of leading space and H4–H6 16 pt (16 / 8 pt in
compact lists/quotes), and 16 pt (compact 8 pt) before their
following content; the first block has no leading space. Section spacing carries
the hierarchy without large, heavy titles. List markers use regular weight.
Inline code is set at 0.875 em in monospace on an opaque neutral chip
(`WorkbenchTheme.inlineCodeTintNS`), so paths and hashes read as chips in prose.
Fenced code retains its separate container, set apart by its fill alone (no
outline or banner rule since 2026-11-29). Tables draw only the header rule (12%)
and a closing rule (10%); a thematic break is a short centered stroke. Body paragraphs have 16 pt
between them; paragraphs within a list item or quote have 8 pt. Compact block
transitions, such as a paragraph followed by a nested list, have 4 pt of space.
List items sit a uniform 6 pt apart (`ReplyStyle.ListLayout.itemSpacing`). Nested list
continuations align with the text, ordered lists preserve their starting number,
and task markers are read-only. Quotes use a fine left rule. Code uses the system
monospace font, a quiet header, horizontal scrolling, and a right-aligned line-number
gutter for multi-line blocks in both the SwiftUI card and the native fast path. Body text, inline paths
and links use native word wrapping, including oversized unbroken tokens, without
inserting characters into selectable text. Text and link colors are unchanged.
Tables render as native grids sized to their viewport. Column widths follow
content: an ordinary column keeps a 124 pt total, a column whose every cell is
narrow shrinks toward 44 pt, and the leftover width goes to the columns whose
content still needs room, capped at 320 pt of content so one long cell cannot
eat the table. Cells wrap within their column and keep 16 pt horizontal padding;
only tables whose minimum column widths exceed the viewport scroll horizontally.
Widths are arithmetic over estimated content widths, so cells are measured for
row height only, no width probe reaches TextKit, and no geometry feedback enters
the transcript.

Copy controls preserve the original reply Markdown or the fenced code content.
Only http, https and mailto Markdown links become clickable. Static text uses
SwiftUI equality to avoid reparsing history on unrelated streaming updates.
Collapsed execution groups instantiate their transcript only when expanded.
The timeline uses stable lazy rows after the native split's intrinsic-size loop
was removed. Historical turns are cached; only visible content is laid out.
Collapsed activity stays uninstantiated; Kimi history is still paged.

## Local visual check

After `scripts/build.sh`, run `scripts/build-reading-preview.sh` and open
`build/Reply Reading Preview.app`. It compiles the actual shared renderer into a
separate fixture app; it never loads saved hosts or contacts remote agents.
`Tests/Fixtures/reply-reading.md` covers Chinese/English prose, nested lists,
non-one starting numbers, tasks, quotes, a table, links and long code. The preview
adds a wide numeric table, a narrow-column toggle and streaming simulation.

`WorkbenchChecks` covers document structure, escaped table pipes, inline styles,
link schemes, unclosed fences and each prefix of a streamed Markdown document.
Visual checks remain separate from protocol checks and remote compatibility.

For a focused typography check, build with `scripts/build.sh`, then run
`scripts/build-reply-typography-preview.sh` and open
`build/Reply Typography Preview.app`. The fixture includes a long H1, H2–H6,
an entirely strong paragraph, mixed Chinese/English, code inside headings,
links, lists and tables. The width picker compares 420, 700 and 760 pt columns;
the window can also be resized. Samples include single- and multi-line list
items, multi-paragraph items, nested lists, long paths/URLs, a three-column table
with long cells, and a seven-column table that scrolls independently.
Inspect it at both normal and narrow window widths:
emphasis should remain distinguishable, headings should wrap without crowding,
and inline code should blend into prose. Check selection and copying separately;
the renderer preserves the original Markdown and parsed document structure.
Copy a wrapped path/URL to check it contains no extra line breaks or invisible
characters, and confirm column alignment and horizontal scrolling in the tables.

## Turn visibility and compact chrome

Completed turns fold their process (tools, reasoning, intermediate text) behind
one quiet “过程记录” disclosure, so a session reads as prompts and final answers;
expansion remounts the original rows in place and is remembered per fold. The
running turn keeps its live process visible. A find hit inside a fold opens it
and lands on the fold row.

Assistant progress stays visible in chronological order, interleaved with each
reasoning phase. New reasoning and new overviews append below prior output rather
than replacing a turn-wide slot. Completed reasoning phases have independent
disclosures, titled 已思考 N秒 when this app watched the phase stream. The phase
that is still streaming reads in place as 思考中 · N秒, open at four lines that
follow the stream; the status line names only the phase. Kimi volatile deltas and native
agent snapshots use the same policy. A volatile Kimi message is deduplicated only
against messages in the current turn.

After the turn ends, a text-only answer following the last tool call is treated
as the final reply. Otherwise all assistant process text remains available inside
the turn's process fold under “过程记录 · 未返回最终回复”; a tool-only turn keeps an
explicit no-text notice outside the fold. These labels never
invent a summary or claim that the requested task succeeded. Runtime notifications
and injected skill context remain separately collapsible at their source positions
instead of becoming user message bubbles.

The system unified toolbar holds the session title, directory, status and
stop/menu controls in one line; sync and lifecycle operations live in the session
menu. Native and terminal detail views do not add another header.

Kimi model choices use the server's explicit provider field, not the model ID
prefix (for example `demo-a-proxy` can contain `demo-a/claude-example`). The popover
supports case-insensitive model/provider search and keeps provider identity in the
composer label. A choice applies to the next prompt; opening or searching the
picker does not change the remote session. New Kimi conversations share this
picker and apply the selected model and catalog-declared thinking effort to the
first prompt. Models without declared effort keep an explicit model-default or
not-adjustable state; the client never invents levels. OMP and DeepSeek read the
same popover from the bridge catalog, where each entry names the runtime that can
route it, so neither is offered the other's models; the new-task page uses it too
and keeps a typed id for models the catalog does not list. Qoder's SDK reports no
catalog, so it stays with a typed model id and no runtime switching capability is
inferred for it.

## Reading hierarchy

The answer keeps its existing plain 14 pt reading surface. Tool summaries use
compact secondary text; completed and returned tools retain distinct status
symbols, with the status also available in help and accessibility labels. Running,
failed, missing, disconnected and approval states keep explicit status text.
Expanded input/progress/output share a quiet solid background and stay selectable.

The activity summary above the composer is a plain 28 pt row, with 11 pt counts
and elapsed time. Attention states use a 36 pt row with a soft orange background;
review and reconnect actions remain visible. The task panel's 本轮 section holds the
full plan, this turn's edits by file and the timing breakdown (2026-11-02: the
activity popover was removed). Model selection uses secondary text while
preserving the provider identity and existing interaction.

`Tool Visibility Preview` includes a final answer, a finished-turn clock and a
local approval-entry alert. Check completed, running, failed and disconnected
states and expansion/collapse. Reduce Motion is read from
the system rather than overriding a read-only SwiftUI environment value.

## Input and floating activity

The shared AppKit composer keeps marked text inside NSTextView until the input
method commits it. SwiftUI refreshes cannot replace an active marked range.
Each conversation owns a stable editor identity and draft binding. Return sends;
Shift-Return adds a newline; candidate-confirmation Return stays with the input
method. The editor grows from 40 to 180 pt and then scrolls internally.

Kimi supports file selection, file drop, file/image paste, attachment thumbnails
and attachment-only prompts. Upload still uses the existing Kimi multipart API;
OMP/Qoder attachments are not inferred from that capability.

The plain-text input advertises file URL, PNG and TIFF pasteboard types only when
an attachment handler is connected. AppKit can therefore enable its standard Paste
command for an image-only clipboard; the native `readSelection(from:type:)` path
converts image data into a PNG attachment without replacing the text draft.
`scripts/check-composer.sh` checks PNG/TIFF type negotiation and file URLs using
private pasteboards. On macOS, also copy a screenshot and press ⌘V in a loaded
Kimi conversation (and use Edit → Paste): confirm one thumbnail appears and the
existing draft remains. Send it to verify upload separately. OMP/Qoder text-only
inputs do not advertise image paste support.

Streaming thinking had no transcript row from 2026-10-28 to 2026-11-02; it now reads
in place as 思考中 · N秒, and the settled thought appears as 已思考 N秒 with its full text in
upright secondary-size type. The activity
bar stays above the composer, showing a quiet three-dot opacity pulse while busy,
paused under Reduce Motion. Approval/question waits do not animate as active work.
The Kimi TodoList schema was checked against installed Kimi 2.0.2 source: successful
`TodoList` calls replace `todos: [{title, status}]`, where status is `pending`,
`in_progress` or `done`; missing todos means query and an empty array clears.
The status line shows the step in progress and `c / n`; the task panel lists the plan.
It does not infer a plan from prose or guess other agents' tool schemas.
The floating list is scoped to the latest real user turn; injected runtime context
does not start a new turn. A fully completed list remains while the turn is running
and disappears when it ends. Incomplete lists remain marked “未完成” while paused
or ended. Starting a new user turn clears the old floating list until the agent
successfully writes a new plan. Historical tool records are never removed.

User-initiated upward scrolling pauses automatic following. A centered down-arrow
appears only while away from the bottom; clicking it resumes following. AppKit's
[didLiveScrollNotification](https://developer.apple.com/documentation/appkit/nsscrollview/didlivescrollnotification)
distinguishes user scrolling from programmatic stream updates.

The sidebar is independently hosted above the full detail canvas with persisted
visibility and a saved width between 220 and 400 pt. It and the floating controls
use the public macOS 26
[Liquid Glass modifier](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views),
available on every supported macOS version (26+). Reduce Transparency keeps its
accessible opaque surface; transcript text does not use glass.

`scripts/check-composer.sh` runs actual AppKit marked-text, Unicode, Return and
draft synchronization checks. `scripts/build-composer-preview.sh` builds an
isolated input window with a 100 ms refresh, two drafts and local-only submissions.

The detail canvas extends under the unified titlebar. Its hosted content remains
inside the safe area and uses one dynamic leading inset to avoid the glass sidebar
when space permits. The panel itself begins 12 points inside the safe area; no fixed
negative offsets or manual titlebar padding are added.

## Independent transcript channels

Tool summaries remain visible in source order alongside public progress and
individual thinking phases, including after completion. Only tool arguments,
progress and output fold inside each tool row; there is no outer execution group.
Tool-call IDs preserve row identity across live/history handoff. Runtime context
has its own disclosure.
Only the latest phase can show “思考中”; prior reasoning collapses to “思考记录”.
Source message and part offset identify each row, independent of its live/completed
presentation. Repeated thinking/text parts within one message therefore stay unique,
and completing a turn does not recreate its rows. Thinking-only turns retain the
readable fallback and never invent a final summary.

The composer reuses the shared native macOS 26 regular glass surface (system material
on older macOS; opaque system background with Reduce Transparency). No extra white
card is layered underneath; a 1 pt hairline and `Elevation.composerShadow` set it on
the page (ui-spec 画面分量). Keyboard shortcuts stay in the
send-button tooltip rather than occupying a permanent footer. Sidebar row titles
use 14 pt and details 12 pt (`SidebarMetrics`, `WorkbenchTheme.Typography`).
AppKit's spinning progress indicator supplies visible motion in the activity bar and
running sidebar rows without a SwiftUI animation timer. Reduce Motion shows a static
hourglass; sidebar attention/review/idle states also have distinct visual indicators.

Since 2026-11-02 the status line has no popover: a click opens the task panel's 本轮
section (see `docs/design/ui-spec.md` 状态条).

The bar uses the active tool's description when available, otherwise a localized
operation label. Approval, disconnection and stopping states take precedence over
tool descriptions. Pending input shows its count and a direct review button;
attention colors apply to the status and action, leaving elapsed time neutral.
Details show tools needing attention, current operations and then the plan. An
absent plan has no placeholder; a turn without tools shows its current status.

The activity clock belongs to the connection and is keyed by session and turn;
switching views does not restart it. A request submitted by this client displays
elapsed time from submission until the client receives its ending state, including
transport, tool calls and waits. A turn discovered midway displays observed time
instead. Completed clocks remain fixed, and a new turn replaces the previous one.
The expanded view estimates processing and input-wait intervals from received
status updates; these are client wall times, not model-only execution measurements.
An app restart loses the local observation history and starts an observed clock.


## Scroll layout contract

The scroll view directly owns one LazyVStack. `ConversationTranscript` supplies its
rows without another layout container; parent views also place pagination, live tools,
interaction cards and the bottom marker in that same stack. A nested eager parent
around the lazy transcript can lose viewport geometry for unusually tall messages.
Selectable transcript text uses AppKit NSTextView with explicit attributed fonts,
links, colors and paragraph metrics. There is no SwiftUI text-selection overlay.
Sizing probes use an independent attributed-string measurement, cache by width and
invalidate on content changes. They must not mutate the live text container.
The reading fixture checks Chinese wrapping, remeasurement after a zero-width Grid
probe, unchanged drawing geometry, and streaming height invalidation at startup.
List baselines and secondary quote colors are supplied explicitly across the bridge.

The reading fixture includes **富文本历史**:20 turns, a very tall first message,
Chinese paragraphs, mixed fonts, lists, tables, code and links; prepend twice for60
turns. Build a local read-only replay with
`READING_SNAPSHOT=/absolute/path/to/snapshot.json scripts/build-reading-preview.sh`.
The optional **本地快照** scene uses no API or transport; the private snapshot is copied
only into ignored build output. A normal fixture build removes that optional resource.

### 滚动与自动跟随

向上滚动立即暂停跟随，不等待离开底部一定距离，避免流式输出与用户滚动争抢位置。
鼠标滚轮没有触控板滚动阶段时也遵循同一规则；文本增长、布局测量不恢复跟随。
主动向下滚回底部、拖动滚动条到底部，或点击右下角的“返回最新回复”按钮才恢复。
已暂停跟随时，无论滚轮、触控板、键盘还是程序化滚动，接近顶部一个视口高度内会自动加载更早历史；
顶部仍保留一个轻量按钮作为键盘与 VoiceOver 的回退入口。
`python3 scripts/check-scroll-following.py` 在构建后验证原生观察器的暂停、持续输出、方向反转和恢复规则；这不是实际设备滚轮输入的端到端性能测试。


固定高度的实时思考是自动更新的预览，不再作为第二层滚动阅读区。
鼠标位于思考文字上时，滚轮和触控板事件交给外层正文；“完整思考”弹窗仍可独立滚动。
这避免整页已暂停跟随、但滚动量仍被内层思考窗口消耗的情况。

回归：运行 `scripts/build-reading-preview.sh`，选择“只有思考”，打开“模拟流式回复”。
在思考文字上向上滚动，应立即进入上方历史且停留位置不被后续输出拉回；
点击“返回最新回复”后预览继续显示最新思考；展开完整思考，确认弹窗可独立滚动。

隔离实测（同一正文组件，20 轮历史，每 100 ms 追加思考，鼠标位于预览文字上）：
相同的向上 376 pt 滚动，修复前整页位置为 9470 → 9470，修复后为 9470 → 9094。
普通流式正文的向上滚动与暂停跟随亦已单独检查。此结果不替代正式远端会话的验收。
