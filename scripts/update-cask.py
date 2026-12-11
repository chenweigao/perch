#!/usr/bin/env python3
"""Fill packaging/homebrew/Casks/perch.rb from a published GitHub release.

The release asset name carries the build revision, so the cask cannot be
written by hand once per version. This reads the release's zip asset and its
checksum through `gh` and rewrites the three lines that change. It does not
push anything: submitting the cask to the tap stays a manual step, because that
needs write access to the tap repository.

`python3 scripts/update-cask.py --tag v<version>` on a machine with `gh`
signed in to the repository.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CASK = ROOT / "packaging" / "homebrew" / "Casks" / "perch.rb"
REPO = "chenweigao/perch"


def release_assets(tag: str) -> list[dict]:
    output = subprocess.run(["gh", "release", "view", tag, "--repo", REPO, "--json", "assets"],
                            capture_output=True, text=True, check=True).stdout
    return json.loads(output)["assets"]


def checksum(tag: str, name: str) -> str:
    with tempfile.TemporaryDirectory() as directory:
        subprocess.run(["gh", "release", "download", tag, "--repo", REPO, "--pattern", name,
                        "--dir", directory], check=True, capture_output=True)
        text = (Path(directory) / name).read_text(encoding="utf-8")
    return text.split()[0]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="Published release tag, for example v0.8.1")
    parser.add_argument("--repo", default=REPO)
    args = parser.parse_args()
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.tag):
        print(f"{args.tag} is not a v<version> release tag")
        return 2
    version = args.tag[1:]
    assets = release_assets(args.tag)
    zips = [asset["name"] for asset in assets if asset["name"].endswith(".zip")]
    sums = [name for name in zips if name.endswith(".zip.sha256")]
    if len(zips) != 1 or len(sums) != 1:
        print(f"expected one zip and one checksum asset on {args.tag}, found {zips}")
        return 1
    digest = checksum(args.tag, sums[0])
    text = CASK.read_text(encoding="utf-8")
    text = re.sub(r'^  version ".*"$', f'  version "{version}"', text, count=1, flags=re.M)
    text = re.sub(r'^  sha256 ".*"$', f'  sha256 "{digest}"', text, count=1, flags=re.M)
    text = re.sub(r'(/download/v#\{version\}/)[^"]+', rf'\g<1>{zips[0]}', text, count=1)
    CASK.write_text(text, encoding="utf-8")
    print(f"Updated {CASK.relative_to(ROOT)} for {args.tag} ({zips[0]}, sha256 {digest[:12]}…). "
          "Submitting it to the tap is still a manual step.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
