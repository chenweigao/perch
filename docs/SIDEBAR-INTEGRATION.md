# Floating sidebar integration

> Status: current for the sidebar layout. The performance round it refers to is
> history; see the cross-reference under "Integration constraints".

> Current layout (2026-11-12): 260 pt default width (220–400 pt), 32 pt rows,
> vertical page entries at the top and dated recents; the rules live in
> [ui-spec 侧栏](design/ui-spec.md#侧栏). Figures below that differ are history.

This integration brings Goal A (`352b66c`), Goal B correctness fixes
(`1399902`), and tool visibility (`c7e3192`) onto one local baseline.

## Sidebar behavior

- Host the sidebar independently above the full conversation canvas: native
  floating glass, persisted visibility, and a draggable 220–480 pt width.
- Fixed top: Perch, new session (⌘N), task search (⌘K), workbench, attention inbox,
  all sessions. Shortcuts appear in tooltips, not as row text.
- The sidebar sits below the unified toolbar with 12-point left, top, and bottom
  margins. Wide layouts reserve content space beside it; narrow layouts let it
  overlay the safe-area-constrained conversation instead of shrinking the canvas.
- The default toolbar has three navigation buttons: sidebar toggle, back and
  forward. They use 28 × 28 pt controls and 13 pt regular symbols. Each can be
  removed or restored through Customize Toolbar; the layout is saved. New task
  stays in the menu (⌘N) and is an optional toolbar item. Back/forward follow
  session history, disable at its boundaries, and retain ⌘[ / ⌘] shortcuts.
- Scrollable middle: pins, task groups, projects or recent sessions.
- Fixed bottom: add machine (first run only) and the settings popover with
  environments, archive and the native Settings entry (⌘,). No rule above it.
- Workbench/group/archive selection changes the main page, not the sidebar's
  daily session scope. Recent filters (all/running) affect recents only. There is no
  local filter while local execution is not wired, because no session would match it.
- Attention counts only online sessions needing intervention. Unread results
  remain in the workbench review section.
- Pins, task groups and recent-session headings align with the row icons' left
  edge. Group creation and the recent filter use matching 24 pt action areas.
- Native conversation blue dots mean an unseen completed result. Kimi, OMP and
  Qoder acknowledge the result loaded into the visible, active conversation when
  following the latest content. A cached Kimi transcript awaiting refresh, an
  inactive app, an older scroll position or a pending/error state does not count
  as a read. The stored cursor comes from the displayed snapshot, not a newer
  catalog entry. Explicit workbench review controls remain available.
- Search uses a sheet and its own query. All sessions uses the main area. Both
  search active sessions; archived sessions have their separate page.
- Environment controls operate on their own connections without changing the
  selected conversation, host scope, or task group.
- Settings reuses the existing local Agent and SSH configuration dialogs.

## Integration constraints

The native conversation viewport from A remains in place. Tool visibility feeds
its stable row projection; Kimi retains its timeline across selection changes.
No remote protocol deployment, real session operations, app replacement, or
publication is part of this change.

Goal A performance acceptance remains partial and paused. The round that recorded it
is history ([PERFORMANCE-VIEWPORT-PROBE.md](PERFORMANCE-VIEWPORT-PROBE.md), closed
2026-09-21); the current acceptance entry is
[原生交互性能验收](performance/NATIVE-PERFORMANCE.md). This sidebar integration does
not establish a 3× end-to-end improvement or a new long-run result.

## Validation

`scripts/build.sh` packages a local release app. `WorkbenchChecks` covers
protocols, task controls, file operations, tool visibility, and sidebar scoping.
`scripts/build-sidebar-preview.sh` builds a separate app using the production
sidebar shell and floating workspace container with fictional rows; it never loads
the workspace model or connects to agents. This fixture checks presentation and
shell interactions, not live-provider behavior.

In the sidebar preview, compare all three titlebar buttons at normal and narrow
window widths, with the sidebar shown and hidden. Check the panel's outer margins,
rounded adaptive glass, wide-layout content avoidance, narrow-layout overlay, and
full-canvas centering after hiding it. Verify sidebar toggling and resizing,
back/forward history and disabled boundaries, plus removing and restoring toolbar
items. Button centers, spacing, tooltips and keyboard focus stay aligned;
conversation actions stay at the right.

For automatic read-state acceptance on macOS: open an unread completed conversation
and confirm its dot clears after loading. Switch away, complete another turn and
confirm its dot returns. Repeat with a failed load, with the app inactive, and
while scrolled to older content; those must not acknowledge the latest result.
Confirm approvals/errors remain actionable and read state survives an app restart.

### Checked on 2026-09-21

- Release app compiled, packaged and ad-hoc signed successfully.
- WorkbenchChecks exited 0, including the added sidebar projection checks.
  Live SSH checks were intentionally skipped.
- Sidebar fixture: inbox/archive selection, middle-only scrolling, retained list
  position, anchored environment popover, ⌘K search sheet, native Settings window,
  and divider drag from 278 to 355 pt verified via UI.
- Tool fixture: live-to-history deduplication and expanded state, completed tool
  output including its final line, and a separately visible overview verified.
- Both fixture apps were closed after the checks. The normal Perch app was not
  launched or replaced.

## Compact session rows

Ordinary sessions use a 34 pt, single-title-line row. Only attention and offline
states add an explanation line (48 pt row). Leading status icons identify running,
actionable, unread, disconnected and ordinary sessions; hover help retains the
full title, Agent, host, directory and status.

Pin and archive appear on hover, selection or keyboard focus. Restore remains
visible in archived rows. Hidden actions occupy no width, so the title uses the
available row space. Revealing actions temporarily narrows the title by 24 pt per
visible button: 24 pt for pin/restore alone, 48 pt for pin and archive together.
Running sessions have no quick archive
action. Archived rows expose restore instead of pin/archive. Other actions are
available in the row context menu; destructive actions retain the existing
provider-specific confirmation. There is no separate ellipsis button per row.

For visual acceptance, hover the fixture's long running and completed titles:
the running row reveals one button, the completed row two. Move away from an
unselected row and confirm its title expands again. Selection and keyboard focus
keep actions visible. Repeat with Reduce Motion enabled and ensure clicking a
quick action does not also open the session.

Rename stores a local Perch display name keyed by the complete session reference.
It applies to the catalog, header and saved open-view titles and survives reload;
it does not rename a session in the remote provider. Older workspaces load with
no overrides, and deleting a session removes its override.

Compact-row validation (2026-09-21): release build and WorkbenchChecks passed,
including local-title round-trip, legacy workspace decoding, cross-host identity
and deletion cleanup. The shared row component was checked in the isolated
sidebar fixture at 355 and 270 pt sidebar widths: selected-row actions, pin/unpin,
no quick archive for running rows, archive/restore, and the right-click menu.
The fixture uses in-memory actions; no real sessions were changed. The preview
was closed after verification. Hover-only reveal and live-provider operations
were not separately exercised by the automated UI checks.
