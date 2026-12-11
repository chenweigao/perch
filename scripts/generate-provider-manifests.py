#!/usr/bin/env python3
"""Regenerate remote/provider-manifests.json from the published provider artifacts.

For every provider the bridge talks to this records what the source requires and
checks it against the package the installer actually pins (or, for a host CLI
that is not pinned, against the CLI release the surface was last verified on).
A missing export, option, handle method or ACP method fails the run and names
the package to bump, so the committed manifest is always a verified surface.

Needs network access to the public npm and PyPI registries and no credentials:
`python3 scripts/generate-provider-manifests.py`. It reads the dsh runtime
wheel's module over HTTP ranges rather than downloading it. The check itself
(scripts/check-provider-versions.py) runs offline.
"""
from __future__ import annotations

import argparse
import io
import json
import re
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import provider_surface as surface  # noqa: E402

ROOT = surface.ROOT
USER_AGENT = {"User-Agent": "perch-provider-manifests"}
TEXT_SUFFIXES = (".d.ts", ".d.mts")


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers=USER_AGENT)
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


class RangeFile(io.RawIOBase):
    """A seekable view over a large URL, so a wheel member can be read without
    downloading the whole runtime (tens of megabytes)."""

    def __init__(self, url: str):
        request = urllib.request.Request(url, headers={**USER_AGENT, "Range": "bytes=0-0"})
        with urllib.request.urlopen(request, timeout=120) as response:
            self.size = int(response.headers["Content-Range"].split("/")[1])
        self.url = url
        self.position = 0

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return True

    def tell(self) -> int:
        return self.position

    def seek(self, offset: int, whence: int = 0) -> int:
        self.position = offset if whence == 0 else self.size + offset if whence == 2 else self.position + offset
        return self.position

    def read(self, count: int = -1) -> bytes:
        if count < 0:
            count = self.size - self.position
        count = max(0, min(count, self.size - self.position))
        if not count:
            return b""
        request = urllib.request.Request(self.url, headers={
            **USER_AGENT, "Range": f"bytes={self.position}-{self.position + count - 1}"})
        with urllib.request.urlopen(request, timeout=120) as response:
            data = response.read()
        self.position += len(data)
        return data


def npm_release(package: str, version: str | None) -> dict:
    data = json.loads(fetch(f"https://registry.npmjs.org/{package.replace('/', '%2f')}"))
    resolved = version or data["dist-tags"]["latest"]
    if resolved not in data["versions"]:
        raise SystemExit(f"{package} has no published version {resolved}; "
                         f"latest is {data['dist-tags']['latest']}")
    return {"version": resolved, **data["versions"][resolved]["dist"]}


def npm_texts(package: str, version: str | None, suffixes: tuple[str, ...]) -> tuple[dict, str]:
    release = npm_release(package, version)
    archive = tarfile.open(fileobj=io.BytesIO(fetch(release["tarball"])), mode="r:gz")
    texts = []
    for member in archive.getmembers():
        if member.isfile() and member.name.endswith(suffixes):
            texts.append(archive.extractfile(member).read().decode("utf-8", "ignore"))
    return release, "\n".join(texts)


def pypi_release(package: str, version: str) -> dict:
    data = json.loads(fetch(f"https://pypi.org/pypi/{package}/{version}/json"))
    return data


def missing_names(names: list[str], text: str, quoted: bool = False) -> list[str]:
    absent = []
    for name in names:
        pattern = rf"['\"]{re.escape(name)}['\"]" if quoted else rf"\b{re.escape(name)}\b"
        if not re.search(pattern, text):
            absent.append(name)
    return absent


def sdk_entry(key: str, package: str, version: str, text: str) -> tuple[dict, list[str]]:
    source = (ROOT / surface.PROVIDERS[key]["source"]).read_text(encoding="utf-8")
    required = surface.worker_surface(source)
    extras = surface.extras_used(source, surface.EXTRAS.get(key, {}))
    names = [name for group in required.values() for name in group]
    names += [name for group in extras.values() for name in group]
    absent = missing_names(sorted(set(names)), text)
    return {"package": package, "version": version, "pin": surface.PROVIDERS[key]["pin"],
            "surface": required, "extras": extras}, absent


def acp_entry() -> dict:
    release = npm_release("@agentclientprotocol/sdk", None)
    archive = tarfile.open(fileobj=io.BytesIO(fetch(release["tarball"])), mode="r:gz")
    methods = {}
    for name in ("schema/v1/schema.json", "schema/v1/schema.unstable.json"):
        text = archive.extractfile(f"package/{name}").read().decode("utf-8")
        methods[name] = sorted(set(re.findall(
            r'"((?:session|fs|terminal)/[a-z_]+|initialize|authenticate)"', text)))
    return {"package": "@agentclientprotocol/sdk", "version": release["version"], "schema": "v1",
            "stable": methods["schema/v1/schema.json"],
            "unstable": methods["schema/v1/schema.unstable.json"]}


def dsh_entry(version: str) -> tuple[dict, list[str]]:
    data = pypi_release("deepseek-harness-sdk", version)
    requires = {}
    for requirement in data["info"].get("requires_dist") or []:
        match = re.match(r"([A-Za-z0-9._-]+)==([^\s;]+)", requirement)
        if match:
            requires[match.group(1)] = match.group(2)
    runtime = requires.get("deepseek-harness-runtime-bin")
    problems = []
    entry = {"package": "deepseek-harness-sdk", "version": version, "pin": surface.INSTALLER,
             "requires": requires, "runtime": None}
    if not runtime:
        problems.append(f"deepseek-harness-sdk=={version} no longer requires deepseek-harness-runtime-bin; "
                        "the installer imports deepseek_harness_runtime — bump the pin in "
                        f"{surface.INSTALLER} and re-run this script")
        return entry, problems
    wheels = [file for file in pypi_release("deepseek-harness-runtime-bin", runtime)["urls"]
              if file["packagetype"] == "bdist_wheel"]
    if not wheels:
        problems.append(f"deepseek-harness-runtime-bin=={runtime} publishes no wheel; "
                        "bump deepseek-harness-sdk in " + surface.INSTALLER)
        return entry, problems
    entry["runtime"] = {"package": "deepseek-harness-runtime-bin", "version": runtime,
                        "module": "deepseek_harness_runtime", "attribute": "bundled_runtime_path",
                        "wheel": min(wheels, key=lambda file: file["size"])["filename"]}
    wheel = min(wheels, key=lambda file: file["size"])
    archive = zipfile.ZipFile(RangeFile(wheel["url"]))
    module = archive.read("deepseek_harness_runtime/__init__.py").decode("utf-8", "ignore")
    if entry["runtime"]["attribute"] not in module:
        problems.append(f"{wheel['filename']} does not define "
                        f"{entry['runtime']['attribute']}; bump deepseek-harness-sdk in {surface.INSTALLER}")
    return entry, problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()

    pins = surface.package_pins()
    bridge = (ROOT / surface.BRIDGE).read_text(encoding="utf-8")
    methods = surface.acp_methods(bridge)
    manifest = {"generator": "scripts/generate-provider-manifests.py",
                "acp": acp_entry(), "providers": {}}
    problems: list[str] = []

    for key in ("claude", "qodercn", "qoder"):
        package = surface.PROVIDERS[key]["package"]
        version = pins.get(package)
        if not version:
            problems.append(f"{surface.PACKAGE_JSON} does not pin {package}; add the pin or drop the provider")
            continue
        release, text = npm_texts(package, version, TEXT_SUFFIXES)
        entry, absent = sdk_entry(key, package, version, text)
        entry["integrity"] = release.get("integrity")
        manifest["providers"][key] = entry
        if absent:
            problems.append(f"remote/{Path(surface.PROVIDERS[key]['source']).name} requires "
                            f"{', '.join(absent)}, which {package}@{version} does not declare — "
                            f"bump {package} in {surface.PACKAGE_JSON}")

    dsh_version = pins.get("deepseek-harness-sdk")
    if dsh_version:
        entry, dsh_problems = dsh_entry(dsh_version)
        entry["acpMethods"] = methods
        manifest["providers"]["dsh"] = entry
        problems += dsh_problems

    kimi_release, kimi_text = npm_texts("@moonshot-ai/kimi-code", None, (".js", ".mjs", ".cjs", ".json"))
    absent = missing_names(methods, kimi_text, quoted=True)
    manifest["providers"]["kimi"] = {"package": "@moonshot-ai/kimi-code", "version": kimi_release["version"],
                                     "pin": None, "integrity": kimi_release.get("integrity"),
                                     "acpMethods": methods}
    if absent:
        problems.append(f"remote/{Path(surface.BRIDGE).name} uses ACP methods {', '.join(absent)}, which "
                        f"@moonshot-ai/kimi-code@{kimi_release['version']} does not speak — "
                        "bump the CLI the host installs and re-run this script")

    # Antigravity ships no public package, so its manifest entry is the ACP
    # surface plus a note that the CLI must be re-verified by hand.
    manifest["providers"]["agy"] = {"package": None, "version": None, "pin": None, "source": "manual",
                                    "acpMethods": methods}

    unknown = sorted(set(methods) - set(manifest["acp"]["stable"]) - set(manifest["acp"]["unstable"]))
    if unknown:
        problems.append(f"remote/{Path(surface.BRIDGE).name} uses ACP methods {', '.join(unknown)}, which "
                        f"{manifest['acp']['package']}@{manifest['acp']['version']} does not declare — "
                        "bump the ACP schema version this script reads and re-check the provider CLIs")

    if problems:
        print("\n".join(problems))
        return 1
    surface.MANIFEST.write_text(json.dumps(manifest, indent=2, ensure_ascii=False, sort_keys=True) + "\n",
                                encoding="utf-8")
    print(f"Wrote {surface.MANIFEST.relative_to(ROOT)}: " + ", ".join(
        f"{key}@{entry.get('version') or 'manual'}" for key, entry in manifest["providers"].items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
