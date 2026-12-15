# Perch for Windows (experimental MVP)

A standalone **C# / .NET 8 / WPF** client for viewing and driving existing **Perch native
Agent sessions** on a remote Linux dev machine, from Windows 10/11 x64.

This is an independent client added under `windows/`. It does **not** port the macOS
SwiftUI UI, does **not** modify any Swift or `remote/` source, and copies nothing from
herdrm. It talks to the same remote bridge as the macOS client —
`remote/native-agent-service.py` (bridge protocol **v20**) — over an SSH loopback forward.

> **Scope of this MVP.** Connect to an already-running bridge, list sessions, open a
> session, load and incrementally stream its messages, page back through older history,
> send a message, queue a message behind a running turn (and resume, pause or cancel the
> bridge's next-turn queue), answer a pending
> approval or question, and cancel the current turn. It supports the existing `codex`
> sessions the bridge already serves. It does **not** install or start the remote service
> or create sessions. A pending approval is answered **only** by an explicit click:
> polling never answers, an offline client refuses instead of queueing, and nothing is
> ever auto-approved or auto-denied. The same holds for the queue: reading it never
> resumes, pauses or cancels anything.

---

## What was actually verified, and what was not

This MVP was developed and checked on a **Linux** host with .NET 8 SDK and PowerShell 7.
There is **no Windows GUI, no real `ssh.exe`, and no remote bridge** on that host.

**Actually run and passing (this host, Linux):**

- `windows/scripts/Test.ps1` — the core suite passes (`dotnet test`); CI reports **185 core
  tests** (`Perch.Core.Tests`, net8.0) on both its Linux and its Windows job. The core library
  has no WPF/Windows dependency, so the protocol, SSH-argument, transcript-merge,
  session-state, and secret-handling tests run natively on Linux.
- `windows/scripts/Build.ps1` — the whole solution builds clean (0 warnings, `TreatWarningsAsErrors`
  on the core), including the **WPF app cross-built for `net8.0-windows`** via
  `EnableWindowsTargeting`.
- `windows/scripts/Publish.ps1` — publishes `Perch.exe` for **win-x64** from Linux.
- `windows/tools/generate-fixtures.py` — regenerates every fixture from the **real**
  bridge code (imports `remote/native-agent-service.py`, replaces only the Codex
  app-server with an in-process fake). The tests decode that real JSON.
- Exit-code propagation: a failing native command makes the script exit with that
  command's own code (verified: native `42` → script `42`; a broken build → `1`).
- Chinese + space working path: build and test both run when the repo is copied to
  `…/中文 路径 test/`.

**NOT verified — requires a real Windows machine (see “Windows acceptance” below):**

- Launching the WPF window and any on-screen layout/interaction.
- A real end-to-end `ssh.exe` loopback forward to a live remote bridge.
- The Windows ACL audit of a token file (`WindowsTokenFilePermissionChecker`) against a
  real NTFS DACL.
- Real OpenSSH discovery under `%ProgramFiles%\OpenSSH\ssh.exe` and the system SSH agent.
- Actual streaming of a live model turn, and a real cancel/abort round trip.

The CI workflow (`.github/workflows/windows-client.yml`) has two jobs:

- `ubuntu-24.04` regenerates the Unix bridge fixtures, checks for drift, runs the core
  tests and cross-builds/publishes win-x64.
- `windows-2022` runs those core tests plus WPF ViewModel regressions on a real STA
  dispatcher (CI reports **15** `Perch.App.Tests`), then builds and publishes a
  self-contained win-x64 client.

The WPF tests control HTTP/SSH dependencies. They cover edits during a pending send,
unchanged/failed sends, switching/disconnecting before a reply, cleanup before
reconnecting, and disconnecting while a connection is starting. They do not render
or click the window, start real SSH, inspect a real token-file ACL, or use live agents.
CI results are recorded on the PR; the manual acceptance below remains pending.

**History paging and the next-turn queue were added later, on a Linux host.** The whole
`Perch.Core.Tests` suite — paging and queue included — was run there with a locally
installed .NET 8 SDK (`dotnet test`: 185 tests, 0 failures) and the WPF app was
cross-built for `net8.0-windows` (0 warnings, 0 errors). PowerShell is not installed on
that host, so `scripts/Test.ps1`, `Build.ps1` and `Publish.ps1` themselves were not
executed for these changes; CI runs them. The **加载更早的记录** button, its scroll
anchoring and the queue panel have **no automated coverage of the rendered window** — they
need the manual acceptance steps below on a real Windows machine.

---

## Layout

```
windows/
  Perch.Windows.sln
  global.json                      # pins the SDK band (.NET 8)
  src/Perch.Core/                  # portable: protocol, SSH argv, transport, state, secrets
    Protocol/Models.cs             #   wire records for bridge v20 + JSON options
    Bridge/BridgeClient.cs         #   route builders + typed calls
    Ssh/SshCommand.cs              #   argv builder, POSIX quoting, ssh locator
    Ssh/SshTunnel.cs               #   loopback-forward lifecycle (kill = local only)
    Transport/BridgeTransport.cs   #   HTTP bearer transport + fake for tests
    State/Transcript.cs            #   index-based delta merge (no duplicate appends)
    State/SessionController.cs     #   connection + selection generation guards
    State/MessageProjection.cs     #   wire parts -> display blocks
    State/InteractionAnswer.cs     #   request shape -> the one body its decision allows
    State/Outbox.cs                #   send-state tracking
    Secrets/BridgeToken.cs         #   in-memory token, secure input + file providers
    ConnectionCoordinator.cs       #   handshake -> health gate -> poll loop
  src/Perch.App/                   # WPF UI (thin; binds to the controller)
  tests/Perch.App.Tests/           # WPF dispatcher regressions; Windows only
  tests/Perch.Core.Tests/          # xunit; runs on Linux and Windows
    fixtures/*.json                # real bridge output (regenerate, don't hand-edit)
  tools/generate-fixtures.py       # derives fixtures from remote/native-agent-service.py
  scripts/{Common,Build,Test,Publish}.ps1
  scripts/acceptance.py            # walks the manual acceptance steps, writes a record
  acceptance/RECORD-TEMPLATE.md    # record skeleton; runs land in acceptance/<date>.md
```

`Perch.Core` is deliberately WPF-free and Windows-API-free except behind interfaces
(`ISshProcessLauncher`, `ITokenFilePermissionChecker`, `ILocalPortAllocator`), so all
core logic is testable headless on Linux. `Perch.App` holds only XAML + a view model that
marshals controller callbacks onto the WPF dispatcher.

---

## Protocol mapping (bridge v20 → client)

Every route below is what `remote/native-agent-service.py` actually serves; the response
shapes are the ones in `windows/tests/.../fixtures/`, generated from that file.

| Client action | HTTP | Notes |
|---|---|---|
| Verify connection | `GET /health` | `version` must equal `SERVICE_VERSION` (20) — the gate is **exact equality**, not a minimum: older → “update the bridge”, newer → “update Perch”. Also reads `implementation`/`startedAt`/`pid`; `watch` and the optional `local*Binary` fields are ignored. |
| List sessions | `GET /sessions` | `SessionSummary[]`; sorted newest-`updated` first for the sidebar. |
| Open a session | `GET /sessions/{id}?turns=25` | First paged read establishes `history.epoch/start/total`. |
| Load an older page | `GET /sessions/{id}?epoch={e}&turns=50&before={n}` | `before` is the held `history.start`; the bridge refuses a stale `epoch` with 400. The page is **prepended only** when its `history.end` equals the held `start` and its message count fills exactly that gap — otherwise nothing is appended and the first page is re-read. |
| Poll for updates | `GET /sessions/{id}?revision={r}&start={s}&epoch={e}` | Streaming is **revision polling with deltas**, not SSE/WebSocket. Returns `{"unchanged":true}` when `revision` matches, else a snapshot whose `history.indices` name the changed message positions. |
| Send (idle) | `POST /sessions/{id}/prompt` `{requestId,text}` | `requestId` makes a resend idempotent; the bridge echoes the user message under that id. |
| Send (busy) | `POST /sessions/{id}/steer` `{requestId,text}` | Codex running guidance; only when the snapshot says the turn is live. |
| Send (queue) | `POST /sessions/{id}/prompt` `{requestId,text,queue:true}` | The reader's own choice to wait instead of steering: the bridge persists the message in this session's next-turn queue and sends it in order when the turn settles — even after this client has exited. The receipt answers `queued` (or `parked` with the reason), and the outbox entry stays until the message lands in the transcript. |
| Act on the queue | `POST /sessions/{id}/queue` `{action,requestId?,revision?}` | `resume` and `pause` control delivery. `cancel` removes a waiting message by ID. `dismissUncertain` requires confirmation of the current head ID and revision. The client surfaces refusals without retrying. |
| Reconcile a send | `GET /sessions/{id}/requests/{requestId}` | Pending outbox entries poll their receipt; terminal failures are surfaced and unknown outcomes are never inferred as delivered. |
| Cancel turn | `POST /sessions/{id}/abort` `{turnId}` | `turnId` must match the live turn or the bridge answers “轮次已变化”. **Distinct from disconnect.** |
| Answer a pending request | `POST /sessions/{id}/answer` | Body is derived from the request's own shape (`allow` / `value` / `cancelled` / `answers` / `planRevision`+`decision`); a decision that does not belong to that shape is refused before anything is sent. |

That is the whole surface the MVP uses. The bridge also serves `GET /setup`, `GET /watch`
(a long poll this client does not need — it polls `revision` itself), `GET /models`,
`POST /sessions` (create), `GET /sessions/{id}/subagents/{id}`,
`POST /sessions/{id}/subagents/{id}/stop`, and the actions `model`, `permission`,
`thinking`, `command`, `archive` and `delete`. This client deliberately calls none of them,
so it carries no route builders or decoders for them.

**Payload members this client does not model are ignored, not rejected.** `System.Text.Json`
skips unknown members, so a v20 bridge passes the version gate while these stay invisible to
the UI: `stalled`/`stalledSince` (a silent ACP runtime, v16), `commands[]`/`commandResult`
(runtime slash commands, v19), and the snapshot's `subagents[]`. “Known gaps” says what that
costs the reader.

**Auth.** `Authorization: Bearer <token>` on every request. The bridge compares it in
constant time (`hmac.compare_digest`) and answers **401** otherwise. The client treats 401
as “credential invalid, reconnect” and does not retry.

**Streaming model.** The bridge does not push. It replaces whole message positions and
bumps `revision`. A growing reply arrives as the *full* text at one index each tick; the
delta names only changed indices. `State/Transcript.cs` merges by index — so repeated
polls replace the streaming reply in place instead of re-appending it. The
`epoch` / `baseRevision` / `start` guards force a clean full re-read when history was
replaced, a tick was missed, or the window moved, instead of corrupting the transcript.

**Paging backwards.** **加载更早的记录** reads one older page and prepends it; the reader's
scroll position is restored so the text they were looking at stays put. Paging keeps the
held `revision` and `total` (an older page only widens the window backwards) and records
that the window grew. A delta that was already in flight names positions of the *narrower*
window, so it is dropped rather than merged — and dropping it costs nothing, because the
next poll asks for the widened window at the same base revision. A refused read (a stale
epoch, a page that does not end exactly where the held window starts, or a page whose
count does not fill the gap) appends **nothing**: the client falls back to a clean
first-page re-read. A page that arrives after the selection changed is discarded, so an
older session's history can never appear under the new one.

**Approvals.** `snapshot.interactions[]` carries pending approvals/questions (e.g.
`name: "shell"`, `input.command`). `State/InteractionAnswer.cs` derives from each
request's own shape which decisions it accepts — allow/deny for a tool approval, one of
the offered options (or cancel) for an ACP permission, every question answered for
`AskUserQuestion`, free text for an OMP input, and approve / request-changes / defer /
resume for a Claude plan review. The row keeps what the reader typed across polls, a
second answer for the same request while one is in flight is refused, an offline client
refuses rather than queueing, and a refusal from the bridge is shown rather than retried.
Nothing is ever approved or denied without a click.

**Next-turn queue.** `snapshot.queue[]` (`{id,text,queuedAt,state,deliveryUncertain?}`) plus `queuePaused` are
the bridge's own queue (v18); `summary().queued`/`queuePaused` are read for the sidebar. The
queue belongs to the bridge, not to this client: it survives the client that queued it, and
every client reading the session sees the same entries. This client only reads it — a parked
queue stays parked, a stop parks it, and a message that fails to start parks it at the front
and pauses it, so a failure is never retried in a loop. **排队发送** posts `prompt` with
`queue:true` (only offered while a turn runs, because that is the only time the bridge queues
instead of starting a turn); **恢复队列** / **暂停队列** / **取消这条** post the one action the
reader chose. An offline client refuses instead of holding a queue decision for later.

Codex queue entries carry `deliveryUncertain`. When the head may already have been
delivered, check the original conversation before choosing **移除排队记录…**. The
confirmation posts `dismissUncertain` with the displayed head's request ID and snapshot
revision. It removes only the queue entry, leaves the outcome unknown and does not
cancel remote work. An unsent message will be skipped. Resume the remaining queue
separately. If a Codex bridge lacks this field, upgrade it before resuming or removing
messages. Older bridges cannot check the confirmation.

---

## Security rules this client enforces

- **SSH argv is structured, never a shell string.** `SshCommand.TunnelArguments` returns
  an argv array; `SshTunnel` starts `ssh.exe` with `ProcessStartInfo.ArgumentList` and
  `UseShellExecute=false`. Message text travels as **JSON in the HTTP body**, never
  interpolated into any shell.
- **Host keys strictly checked.** `StrictHostKeyChecking=yes`, `BatchMode=yes`,
  `ExitOnForwardFailure=yes`. Unknown or changed host keys fail the connect; Perch never
  auto-accepts and never stores a password.
- **Loopback only.** The forward spec is `127.0.0.1:{local}:127.0.0.1:{remote}` on both
  ends, so the bridge is never exposed to the LAN.
- **No takeover.** No `-tt`, no `ControlMaster`, no remote command. This client attaches
  to sessions; it does not seize or terminate remote panes or agents.
- **Disconnect = local only.** `SshTunnel.KillTunnel()` kills just the local `ssh.exe`
  forward and `ConnectionCoordinator.DisconnectAsync()` stops polling and closes the
  transport. The remote bridge and any running turn keep going.
- **Token handling.** The token comes from a WPF `PasswordBox` (`SecureString`) or from a
  file the user points at. `BridgeToken.ToString()` is redacted; the value is held in
  memory only and never written to disk or logs. A token file whose ACL lets other local
  users read it is **refused before being opened**.

---

## Run it (Windows 10/11 x64)

Prerequisites: **.NET 8 Desktop Runtime** (for the framework-dependent build) and the
Windows **OpenSSH client** (`ssh.exe`, normally `%SystemRoot%\System32\OpenSSH\`). Your
existing `~/.ssh/config`, keys and SSH agent are used as-is — the SSH alias you type must
already be configured to log in non-interactively (BatchMode cannot prompt).

Build and publish from PowerShell 7 (works on Windows, or cross-builds on Linux/macOS):

```powershell
cd windows
./scripts/Build.ps1                 # build core + WPF app
./scripts/Test.ps1                  # core tests (also runs on Linux)
./scripts/Publish.ps1               # -> windows/dist/win-x64/Perch.exe
./scripts/Publish.ps1 -SelfContained  # bundle the runtime (no .NET install needed)
```

Then run `dist\win-x64\Perch.exe`. In the connect panel enter:

1. your **SSH alias** (or `user@host`) — ports/identity/jump hosts live in `~/.ssh/config`;
2. the **remote bridge loopback port** (from the host's `…/agent-workbench/native/endpoint.json`,
   which the macOS client or `--ensure` produces — this client does not start it);
3. the **token**, either pasted into the secure field or loaded from a restricted file.

The bridge must already be running on the remote host.

### Regenerate fixtures after a bridge change

```bash
python3 windows/tools/generate-fixtures.py
```

This re-derives `windows/tests/Perch.Core.Tests/fixtures/*.json` from the real bridge.
Run generation on Linux: the bridge imports Unix-only fcntl. Linux CI fails if the
committed fixtures drift from the current bridge output. Windows tests use the
committed fixtures.

---

### WPF lifecycle regression tests (Windows only)

From the Windows module directory (so its global.json selects the .NET 8 SDK):

```powershell
cd windows
dotnet test tests/Perch.App.Tests/Perch.App.Tests.csproj -c Release
```

## Windows acceptance (manual — pending)

On a real Windows 10/11 x64 machine with a reachable Linux dev host that has a running
bridge:

`windows/scripts/acceptance.py` drives the eleven steps below in order, asks for a verdict per
step, and writes a record to `windows/acceptance/<date>.md` from
`windows/acceptance/RECORD-TEMPLATE.md`. It first runs two pre-flight checks: the client
and bridge protocol constants must agree, and the WPF lifecycle tests must pass. A step
that was not run is recorded as `unverified` and the run exits 3 — an unverified step is
never reported as a pass, and on a machine without Windows every manual step comes back
`unverified`. Exit 0 means every step it drove passed, 1 means something failed, and 2 means
the README no longer lists a step title the script drives.

The script parses the numbered list above before it starts and carries the README's own step
numbers into the record. A step the README lists that the script does not drive, a step the
script drives that the README no longer lists, or a different order stops the run with exit 2
rather than producing a record that quietly omits it.

```powershell
python windows/scripts/acceptance.py --operator "your name"
```

1. **Connect.** Enter the SSH alias, remote port, and token. Confirm the sidebar lists the
   host's sessions. Check the SSH child binds only `127.0.0.1` (e.g. `netstat -ano`).
2. **Host key.** Point at a host with an unknown key: the connect must **fail** with the
   host-key hint, and no `known_hosts` entry may be added automatically.
3. **Open + stream.** Select a busy `codex` session. Watch a live reply grow in place —
   it must not duplicate or re-append text across polls.
4. **Switch sessions.** While a reply streams, switch to another session and back. The old
   session's content must never appear under the new selection.
5. **Page backwards.** In a session longer than one page, click **加载更早的记录**: older
   messages appear **above** the current ones with no duplicates and no gap, and the line
   you were reading stays where it was. Click again until the button disappears (start of
   history). While a reply streams, page back and forth — nothing may be re-appended. Then
   switch sessions while a page loads: the other session must not gain the older messages.
   Restart/compact the session on the host (new `epoch`) and click again: it must re-read
   cleanly rather than mixing two histories.
6. **Send.** Send a message containing Chinese, emoji, spaces, quotes and shell
   metacharacters (e.g. `中文 🚀 C:\路径 空格 "引号" && \`whoami\``). Confirm it is delivered
   verbatim and the user bubble shows it unchanged.
7. **Cancel vs disconnect.** With a turn running, click **取消回合** — the turn stops but
   the connection stays. Then click **断开** — the local `ssh.exe` exits, the UI goes
   offline, but the remote bridge/agent is untouched (verify on the host).
8. **Approval.** Trigger a command that needs approval. The card must show the request and
   its own decisions; nothing may happen until you click. Click **拒绝** — the agent must
   be denied, and clicking again must show the bridge's refusal rather than a second
   answer. Reconnect while a request is pending: it must still be pending afterwards, never
   answered on its own.
9. **Failure paths.** Kill the SSH connection (drop VPN): the UI reports a fault and offers
   reconnect without crashing or leaking the token.
10. **Token file ACL.** Point at a token file readable by `Users`: it must be refused. Point
    at one readable only by you: it loads.
11. **Queue.** With a turn running, send a message with **排队发送**: it must appear in the
    queue panel and wait — it must not steer the live turn. Click **取消回合**: the queue
    must park (text kept, nothing sent) and stay parked until you click **恢复队列**. Open
    the same session from a second client: it must show the same entries. Click **取消这条**
    on one entry: only that message may leave the queue. Queue a message while offline: it
    must be refused rather than held. With a synthetic lost Codex acknowledgement,
    verify that the head offers **移除排队记录…** only. Decline to keep both entries.
    Confirm to drop just the head. The tail must still wait for **恢复队列**.

---

## Known gaps / limitations

- **No session creation, model or effort switch, permission-mode change, slash command,
  archive, delete, subagents, or attachments** — the bridge serves all of
  them (`POST /sessions`, `…/model`, `…/thinking`, `…/permission`, `…/command`,
  `…/archive`, `…/delete`, `…/subagents/{id}/stop`, and attachments on `prompt`); this MVP
  intentionally surfaces none of them.
- **The queue is the bridge's; this client only reads it and nudges it.** Entries go out in
  the order the bridge holds them — there is no reordering here. **取消这条** only works for
  an entry this client currently reads (another client may have dropped or drained it), and
  a refusal from the bridge is shown rather than retried. Queued attachments are not shown,
  only the text: the bridge never sends the stored paths.
- **A stalled runtime looks merely busy.** The bridge reports a silent ACP runtime as
  `stalled`/`stalledSince` (v16) and bumps the revision so a poller notices; this client
  decodes neither field, so such a session shows no sign of it. **取消回合** still stops it —
  the bridge settles a stalled turn locally — as long as the held `turnId` still matches, as
  for any abort.
- **Paging backwards is manual, one page per click.** **加载更早的记录** appears only while
  `history.start > 0`; there is no infinite scroll and no page-size control, and the
  transcript holds every page it has read (the bridge caps a single older page at 500
  messages).
- `codex` sessions only; other providers are listed if the bridge returns them but the
  send path assumes Codex steering semantics (steer is gated on the session's declared
  `steer` capability, else it falls back to `prompt`).
- Local port allocation binds-then-releases an ephemeral port; a narrow race with another
  process grabbing it before `ssh` rebinds is possible (same approach as the macOS client).
- The WPF UI has never been rendered or clicked on Windows in this environment.
