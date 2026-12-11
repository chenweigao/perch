# Remote agent setup

The entry point is **Environment → +**, the first-run home action, or `⌘N` with
no saved machines. Existing machines use the same flow from their gear button or
Settings. The three steps are Connect machine, Prepare agent, and Start task.

The design follows the task order: connection identity first, selected runtime
next, then the project and first prompt. SSH aliases are discoverable, technical
settings are disclosed only when relevant, and errors appear beside repair
controls. This takes inspiration from [Codex's SSH connection workflow](https://learn.chatgpt.com/docs/remote-connections#connect-to-an-ssh-host), while using Perch's existing adapters.

## Contracts

- A fresh workspace has no preset host and starts no SSH processes. Old saved
  endpoint IDs and their session/draft associations are retained. An old implicit
  `dev-env` with a saved open session is restored as an existing environment.
- New hosts enable only the chosen agent. Kimi setup does not require the
  native bridge. OMP installation does not require the Qoder SDK or npm.
- Kimi routing settings contain only a port and a remote token-file path. The
  token is still read over SSH and retained only in memory.
- Setup connections do not load drafts or outboxes. A probe cannot drain an
  existing user's queued messages or replace their selected conversation.
- Checking a service does not invoke model inference. Qoder setup reads the
  selected regional SDK's model catalog to verify CLI login without sending a
  prompt. dsh's model handshake remains a first-session check.
- Failed/cancelled checks cannot save a host or open a task. Remote installation
  and service startup are explicit buttons; cancellation does not undo them.
- Kimi detection first uses the non-interactive SSH `PATH`, then checks
  `npm prefix -g` for the installed executable. It does not modify remote shell
  startup files. After an external Terminal installation, the setup button makes
  the required recheck explicit.
- Starting Kimi Web makes the host managed: Perch streams
  `remote/local-agent-service.py` over SSH (`python3 -c`, no installed file),
  which starts `kimi web --host 127.0.0.1` with the saved launch environment and
  records the instance it started. The check then waits for the service
  connection and continues through the model check in the same action.
- The installed package and the process serving the connection are read
  separately: `kimi --version` (or the npm prefix) against `/api/v1/meta` for
  Kimi, the deployed bridge file against `/health` for the native agents. A
  mismatch is reported in the informational `Running process` row and, for Kimi,
  in the conversation as well. It never blocks the wizard. Perch does not
  restart or stop a service the user is running; it restarts only the managed
  Kimi Web it started, once every session is idle (see `docs/KIMI.md`).
- A staged native bridge update whose old process is still protected by running
  work does not fail the wizard either: when the serving protocol is one this
  build can safely speak (see `RemoteSetup.bridgeTransitionCompatible`), the
  check passes through the old process and an informational row names the
  pending switch and the task count protecting it.
- The same machine UUID, agent, checked project path and selected model are
  passed to the existing task composer. No duplicate task-creation path is added.
- Removing a machine only disconnects the Mac and removes the local entry. The
  final machine can be removed. Remote tasks and task-group references remain.

## Validation

Portable checks:

```sh
python3 -m unittest discover -s remote -p 'test_native_service.py'
python3 -m unittest discover -s Tests/RemoteSetup -p 'test*.py'
python3 -m unittest discover -s Tests/Localization -p 'test*.py'
python3 -m unittest discover -s Tests/Publication -p 'test*.py'
python3 scripts/check-localization.py
python3 scripts/check-provider-versions.py
python3 scripts/check-public-source.py
bash -n scripts/build.sh scripts/install-native-service.sh
```

`scripts/check-provider-versions.py` runs offline and fails when a pinned SDK
(`remote/package.json`, the dsh wheel in `scripts/install-native-service.sh`) or
the surface the workers and bridge use no longer matches
`remote/provider-manifests.json`; every message names the package to bump.
`python3 scripts/generate-provider-manifests.py` re-verifies that surface
against the published npm and PyPI artifacts (no credentials) and rewrites the
manifest; run it after any pin change or provider CLI upgrade.

Required on macOS:

```sh
./scripts/build.sh
swift run WorkbenchChecks
python3 scripts/check-host-lifecycle.py
```

WorkbenchChecks covers endpoint migration, shell quoting, SSH validation,
Kimi discovery through both `PATH` and the npm global prefix, safe startup using
the discovered path, whitespace in remote directory names, check cancellation
and timeouts. The host lifecycle executable uses isolated preferences and checks empty first run, setup
handoff, endpoint/draft persistence, probe isolation and last-host removal.

Manual interaction checks on macOS: start with isolated preferences; connect a
Kimi-only server; repair an untrusted SSH key and a missing Kimi
service; choose a custom Kimi port/token path; browse a directory containing
spaces; begin a task and confirm its machine/model/directory. Check OMP without
Node/npm and Qoder without OMP. Cancel a check and retry on a different host;
reopen Settings; remove the last host. Verify English and Chinese layouts and
Terminal automation permission handling.

Linux validation does not establish macOS compilation, SwiftUI layout, Terminal
Apple events or a complete first-task SSH round trip. Those remain separate
acceptance checks.

On 2026-09-22, the Linux checks passed: 49 bridge tests, 5 installer tests,
4 localization tests and 17 publication tests. The live OMP 18.1.16 setup probe
read 15 configured models after normalizing its `{ "models": [...] }` response;
it did not send a prompt. Its first sandboxed attempt failed with a read-only
CLI database, and the original check was replayed with normal user permissions.
The macOS build and WorkbenchChecks could not run on that host (`swift` absent).

On 2026-09-28, the runtime-version work was checked on Linux: the whole
`check-functional.py portable` suite, 107 bridge tests (including source-digest
reuse, idle replacement, active preservation, the local Codex binary match and
the end-to-end `--ensure` handover), 6 installer tests, 4 localization tests,
17 publication tests and `check-public-source.py`.
The `server_version` / `started_at` fields were captured from a live
`kimi web` 2.0.2 `GET /api/v1/meta` and are pinned in a decoding check.
Swift was absent on that host; the macOS suite then ran on Xcode 27 through
`check-functional.py macos`, where the build, WorkbenchChecks, ConnectionChecks,
the composer, host-lifecycle, scroll and native/navigation acceptance runs all
passed with the same compiler warnings as `main`. The setup `Running process`
row and the conversation notice compile and are covered by checks, but have not
been looked at on screen.

The review reproduced installer cancellation waiting for a local SSH child to
exit. The installer now handles cancellation while waiting, terminates that local
client and closes its output pipes; a regression check verifies this without SSH.
The initial service probes also use the cancellable command runner. Choosing a
default Kimi model remains valid, a failed directory recheck revokes its previous
validation, and the in-composer repair flow offers conversation agents only.
