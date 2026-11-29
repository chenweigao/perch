# Agent Workbench

Independent native macOS client for Kimi and native coding agents over the system
OpenSSH client. SwiftUI/AppKit and GhosttyTerminal. Appearance follows the system;
Settings offers light/dark overrides. Acceptance and preview fixtures stay pinned
to light.

- Do not copy code or assets from herdrm (PolyForm Noncommercial).
- The window is one system Liquid Glass backdrop (`WorkbenchWindowBackdropView`,
  `.regular` glass over a non-opaque window, shaped like the window corner), shared
  by navigation and the toolbar. The glass floats on `WorkbenchTheme.glassUnderlay`,
  whose strength is the reader's setting (Settings › 界面 › 窗口玻璃, four levels,
  default 标准) and whose tone follows Settings › 界面 › 界面质感
  (`WorkbenchSurfaceStyle`, default 厚重 since 2026-11-26, kept as a switch while
  both are compared on real windows). 厚重 (grounded) sets the frame a tone below
  the sheet (warm stone in light, deep graphite in dark), so tone rather than
  hairlines and soft shadows separates regions; 轻盈 (airy) keeps the white /
  blue-graphite underlay. Either way chrome stays calm instead of echoing the
  wallpaper (user direction of 2026-10-30).
  Fills, strokes and elevation are independent light/dark tokens
  (`WorkbenchTheme.Fill` / `Stroke` / `Elevation`), never one alpha shared by both
  appearances. The sidebar has no separate glass card, outline, or shadow in the
  wide layout. Its selection is a solid ink fill in 厚重 (`WorkbenchTheme.Selection`,
  after MailX; user direction of 2026-11-29) and a flat neutral wash in 轻盈 (Qoder
  alignment, 2026-11-11). Reply cards (code, Mermaid, tool details) carry no
  outline; their fill alone sets them apart.
  In the grounded style its two ends are anchor cards (`SidebarAnchorCard`):
  新建会话 at the top, the machine card at the foot.
- The opaque workspace sheet floats below the toolbar. The full-height inspector
  is an internal auxiliary lane separated by whitespace, without its own rounded
  card, vertical divider or shadow; opening it resizes the reader and composer together. Keep the
  outer sheet concentric with the window corner (`WorkbenchTheme.Radius.framePanel`)
  and its elevation light. Sidebar width remains user-adjustable and persisted;
  navigation uses compact, secondary controls. Preserve native Liquid Glass on the
  composer and controls. This follows the user's integrated-inspector direction
  of 2026-10-28.
- Keep credentials in the user's existing SSH configuration and agent.
- Disconnecting a client must not close a remote pane or stop an agent.
- Do not attach with --takeover or enable agent permission bypass implicitly.
- Keep build, UI interaction, remote compatibility, and performance evidence separate.
- Never develop in this primary checkout. For each task create a worktree at
  `../_worktrees/<task>/perch` on a dedicated branch (`feat/<task>`, `fix/<task>`,
  or `codex/<task>`) and make all commits there. This directory only tracks
  `main` and reviews others' work. Do not modify unrelated work.
- Build with scripts/build.sh; run swift run WorkbenchChecks for protocol and command contracts.
- The macOS functional `core` group includes synthetic math A/B measurements.
  `scripts/check-math-performance.sh <output>` uses the PR base (or `HEAD^` locally);
  set `WORKBENCH_MATH_BASELINE_REF` for another fixed baseline. Its timing gates
  fail only on a 2x blowout (3x for initial window layout); shared-runner noise
  below that is recorded, not judged. Keep real sessions
  out of CI fixtures and distinguish window scheduling from measured FPS.
  Native math cache admission estimates source and 2x raster capacity; it is not
  an exact display-list allocation or process RSS limit.

- New or migrated UI features follow `docs/architecture/state-and-effects.md`:
  Observation state owners, explicit dependencies, and `.task(id:)` for page-bound
  work. Keep remote connection lifetimes independent of page navigation.
