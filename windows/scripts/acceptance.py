#!/usr/bin/env python3
"""Drive the nine Windows acceptance steps and write a record of what was checked.

The steps are the manual ones in windows/README.md; this script keeps them in
order, asks for a verdict per step, and writes a record that says exactly which
steps were verified. A step that was not run is recorded as `unverified` and the
run exits 3: an unverified step is never reported as a pass.

Without a Windows host every manual step is recorded as `unverified` with the
reason, so running this on a build machine produces an honest "nothing was
verified" record instead of a green result.

    python3 windows/scripts/acceptance.py --operator "name" [--record PATH]
    python3 windows/scripts/acceptance.py --non-interactive   # everything manual = unverified

Exit codes: 0 every step passed, 1 at least one step failed, 3 no failure but at
least one step is unverified, 2 the steps and windows/README.md disagree.
"""
from __future__ import annotations

import argparse
import platform
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
README = ROOT / "windows" / "README.md"
TEMPLATE = ROOT / "windows" / "acceptance" / "RECORD-TEMPLATE.md"
CLIENT = ROOT / "windows" / "src" / "Perch.Core" / "Protocol" / "Models.cs"
BRIDGE = ROOT / "remote" / "native-agent-service.py"
WPF_TESTS = ["dotnet", "test", "tests/Perch.App.Tests/Perch.App.Tests.csproj", "-c", "Release"]

# The nine steps of windows/README.md, in order. The titles are checked against
# the README so the two cannot drift apart silently.
STEPS = [
    ("Connect", "Enter the SSH alias, remote port and token; confirm the sidebar lists the host's sessions "
                "and the SSH child binds only 127.0.0.1 (netstat -ano)."),
    ("Host key", "Point at a host with an unknown key: the connect must fail with the host-key hint and no "
                 "known_hosts entry may be added."),
    ("Open + stream", "Select a busy codex session and watch a live reply grow in place; it must not "
                      "duplicate or re-append text across polls."),
    ("Switch sessions", "While a reply streams, switch to another session and back; the old session's "
                        "content must never appear under the new selection."),
    ("Send", "Send a message with Chinese, emoji, spaces, quotes and shell metacharacters; it must arrive "
             "verbatim and the user bubble must show it unchanged."),
    ("Cancel vs disconnect", "With a turn running, click 取消回合: the turn stops and the connection stays. "
                             "Then click 断开: ssh.exe exits and the UI goes offline while the remote "
                             "bridge and agent keep running (verify on the host)."),
    ("Approval", "Trigger a command that needs approval; the banner must show it as pending and Perch must "
                 "not approve or deny it."),
    ("Failure paths", "Kill the SSH connection (drop the VPN): the UI reports a fault and offers reconnect "
                      "without crashing or leaking the token."),
    ("Token file ACL", "A token file readable by Users must be refused; one readable only by you must load."),
]


def declared_version(path: Path, pattern: str) -> int | None:
    found = re.findall(pattern, path.read_text(encoding="utf-8"), re.M)
    return int(found[0]) if found else None


def protocol_check() -> tuple[str, str]:
    client = declared_version(CLIENT, r"public const int ServiceVersion = (\d+);")
    bridge = declared_version(BRIDGE, r"^SERVICE_VERSION = (\d+)$")
    if client is None or bridge is None:
        return "fail", "cannot read the client or bridge protocol version"
    if client != bridge:
        return "fail", f"client expects v{client}, bridge declares v{bridge}"
    return "pass", f"client and bridge agree on v{client}"


def test_check() -> tuple[str, str]:
    if platform.system() != "Windows" or not shutil.which("dotnet"):
        return "unverified", "no Windows host with dotnet on PATH"
    result = subprocess.run(WPF_TESTS, cwd=ROOT / "windows", capture_output=True, text=True)
    tail = (result.stdout + result.stderr).strip().splitlines()[-1:] or [""]
    return ("pass" if result.returncode == 0 else "fail"), f"dotnet test exited {result.returncode}: {tail[0]}"


def ask(title: str, instruction: str) -> tuple[str, str]:
    print(f"\n{title}\n  {instruction}")
    answer = input("  [p]ass / [f]ail / [u]nverified (default unverified): ").strip().lower()
    note = input("  note (optional): ").strip()
    if answer.startswith("p"):
        return "pass", note
    if answer.startswith("f"):
        return "fail", note
    return "unverified", note or "not run"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--operator", default=platform.node(), help="Who ran the acceptance")
    parser.add_argument("--record", type=Path, help="Where to write the record (default windows/acceptance/)")
    parser.add_argument("--non-interactive", action="store_true",
                        help="Do not ask; every manual step is recorded as unverified")
    args = parser.parse_args()

    readme = README.read_text(encoding="utf-8")
    missing = [title for title, _ in STEPS if f"**{title}.**" not in readme]
    if missing:
        print(f"windows/README.md no longer lists these steps: {', '.join(missing)}")
        return 2

    rows = [("P1", "Protocol constants", *protocol_check()), ("P2", "WPF lifecycle tests", *test_check())]
    for number, (title, instruction) in enumerate(STEPS, start=1):
        if args.non_interactive or platform.system() != "Windows":
            reason = "not run (--non-interactive)" if args.non_interactive else "no Windows host"
            rows.append((str(number), title, "unverified", reason))
            continue
        result, note = ask(title, instruction)
        rows.append((str(number), title, result, note))

    counts = {result: sum(1 for row in rows if row[2] == result) for result in ("pass", "fail", "unverified")}
    if counts["fail"]:
        summary = f"Result: {counts['fail']} failed, {counts['unverified']} unverified — not acceptable."
    elif counts["unverified"]:
        summary = (f"Result: {counts['pass']} passed, {counts['unverified']} unverified — "
                   "unverified is not a pass.")
    else:
        summary = f"Result: all {counts['pass']} checks passed on this host."
    record = TEMPLATE.read_text(encoding="utf-8")
    for key, value in {
        "date": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        "host": platform.node(),
        "os": f"{platform.system()} {platform.release()}",
        "commit": subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True,
                                 text=True).stdout.strip() or "unknown",
        "operator": args.operator,
        "client_version": declared_version(CLIENT, r"public const int ServiceVersion = (\d+);"),
        "bridge_version": declared_version(BRIDGE, r"^SERVICE_VERSION = (\d+)$"),
        "rows": "\n".join(f"| {number} | {title} | {result} | {note} |" for number, title, result, note in rows),
        "summary": summary,
    }.items():
        record = record.replace("{{" + key + "}}", str(value))
    target = args.record or ROOT / "windows" / "acceptance" / f"{datetime.now(timezone.utc):%Y-%m-%d}.md"
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(record, encoding="utf-8")
    shown = target.relative_to(ROOT) if target.is_relative_to(ROOT) else target
    print(f"\n{summary}\nRecord: {shown}")
    return 1 if counts["fail"] else 3 if counts["unverified"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
