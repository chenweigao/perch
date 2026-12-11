#!/usr/bin/env python3
"""Check release notes against the versions they claim to describe.

Every `docs/release-notes/v<version>.md` must name the same version in its file
name, its title and its download line, must describe an ad-hoc signed build, and
must match the `CFBundleShortVersionString` of the commit it documents. Notes for
a release that is not tagged yet are additionally checked against the working
tree: when the bridge protocol version changed since the previous tag, the notes
have to say so, because an older app and a newer broker cannot serve each other.

Runs offline against git history:
`python3 scripts/check-release-notes.py [--tag v<version>] [--require-current]`.
"""
from __future__ import annotations

import argparse
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NOTES = ROOT / "docs" / "release-notes"
NAME = re.compile(r"^v(\d+\.\d+\.\d+)\.md$")
SERVICE = re.compile(r"^SERVICE_VERSION = (\d+)$", re.M)
BRIDGE_WORDS = ("桥接", "协议", "bridge", "protocol")


def git(*arguments: str) -> str | None:
    result = subprocess.run(["git", *arguments], cwd=ROOT, capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def tags() -> list[tuple[tuple[int, ...], str]]:
    listed = git("tag", "--list", "v*") or ""
    found = []
    for name in listed.split():
        match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)", name)
        if match:
            found.append((tuple(int(part) for part in match.groups()), name))
    return sorted(found)


def version_tuple(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def app_version(revision: str | None) -> str | None:
    if revision:
        raw = subprocess.run(["git", "show", f"{revision}:Resources/Info.plist"], cwd=ROOT,
                             capture_output=True).stdout
        if not raw:
            return None
        source = plistlib.loads(raw)
    else:
        source = plistlib.loads((ROOT / "Resources" / "Info.plist").read_bytes())
    return source.get("CFBundleShortVersionString")


def service_version(revision: str | None) -> int | None:
    text = git("show", f"{revision}:remote/native-agent-service.py") if revision else \
        (ROOT / "remote" / "native-agent-service.py").read_text(encoding="utf-8")
    if not text:
        return None
    found = SERVICE.findall(text)
    return int(found[0]) if found else None


def structural_problems(version: str, text: str) -> list[str]:
    problems = []
    title = text.splitlines()[0] if text.splitlines() else ""
    if title != f"# Perch v{version}":
        problems.append(f"title is {title!r}; expected '# Perch v{version}'")
    if f"Perch-{version}-" not in text:
        problems.append(f"no download line names the Perch-{version}-*.zip artifact")
    if "ad-hoc" not in text:
        problems.append("notes do not say the build is ad-hoc signed")
    return problems


def bridge_problems(version: str, text: str) -> list[str]:
    """Notes for an untagged release must mention a bridge protocol change."""
    previous = [tag for tag in tags() if tag[0] < version_tuple(version)]
    if not previous:
        return []
    current, before = service_version(None), service_version(previous[-1][1])
    if current is None or before is None or current == before:
        return []
    if not any(word in text for word in BRIDGE_WORDS):
        return [f"the bridge protocol version changed from {before} to {current} since {previous[-1][1]}, "
                "but the notes never mention the bridge or the protocol — an older app and a newer broker "
                "cannot serve each other, so readers must be told"]
    return []


def note_problems(path: Path, tagged: set[str]) -> list[str]:
    match = NAME.fullmatch(path.name)
    if not match:
        return [f"{path.name} is not named v<version>.md"]
    version = match.group(1)
    text = path.read_text(encoding="utf-8")
    problems = [f"{path.name}: {problem}" for problem in structural_problems(version, text)]
    revision = f"v{version}" if f"v{version}" in tagged else None
    declared = app_version(revision)
    if declared is None:
        problems.append(f"{path.name}: cannot read Resources/Info.plist at {'v' + version if revision else 'HEAD'}")
    elif declared != version:
        problems.append(f"{path.name}: Resources/Info.plist at {'v' + version if revision else 'HEAD'} declares "
                        f"{declared}")
    if revision is None:
        problems += [f"{path.name}: {problem}" for problem in bridge_problems(version, text)]
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="Check only the notes for this tag")
    parser.add_argument("--require-current", action="store_true",
                        help="Fail when the working tree version has no notes yet")
    args = parser.parse_args()
    tagged = {name for _, name in tags()}
    paths = [NOTES / f"{args.tag}.md"] if args.tag else sorted(NOTES.glob("v*.md"))
    problems = []
    for path in paths:
        if not path.exists():
            problems.append(f"missing {path.relative_to(ROOT)}")
            continue
        problems += note_problems(path, tagged)
    if args.require_current:
        current = app_version(None)
        if current and f"v{current}" not in tagged and not (NOTES / f"v{current}.md").exists():
            problems.append(f"Resources/Info.plist declares {current} but docs/release-notes/v{current}.md "
                            "does not exist — write the notes before tagging")
    if problems:
        print("\n".join(problems))
        return 1
    print(f"OK: {len(paths)} release notes match their declared versions")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
