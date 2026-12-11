#!/usr/bin/env python3
"""Fail when a provider pin, or the surface the bridge uses, drifts from the manifest.

`scripts/generate-provider-manifests.py` verifies what the workers and the
bridge require against the published artifacts and records the result in
`remote/provider-manifests.json`. This check re-reads the sources offline and
fails on any drift: a changed pin, an option or method the verified version was
never checked for, a surface the source no longer uses, an ACP method outside
the recorded protocol version, or a package name the bridge mentions that the
manifest does not verify. Every message names the package to bump.

Runs without network access, credentials or a provider CLI:
`python3 scripts/check-provider-versions.py`.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import provider_surface as surface  # noqa: E402

ROOT = surface.ROOT
REGENERATE = "re-run python3 scripts/generate-provider-manifests.py"
GROUPS = (("exports", "export"), ("handleMethods", "handle method"), ("options", "option"))


def pin_problem(key: str, entry: dict, pins: dict[str, str]) -> str | None:
    package = entry.get("package")
    if not package or not entry.get("pin"):
        return None
    pinned = pins.get(package)
    if pinned is None:
        return (f"{entry['pin']} no longer pins {package}, which remote/provider-manifests.json verified at "
                f"{entry['version']} — restore the pin or drop {key} from the manifest")
    if pinned != entry["version"]:
        return (f"{entry['pin']} pins {package} {pinned} but remote/provider-manifests.json verified "
                f"{entry['version']} — bump {package} and {REGENERATE}")
    return None


def surface_problems(key: str, entry: dict, source: str) -> list[str]:
    package, version = entry["package"], entry["version"]
    name = Path(surface.PROVIDERS[key]["source"]).name
    required = surface.worker_surface(source)
    extras = surface.extras_used(source, surface.EXTRAS.get(key, {}))
    problems = []
    for group, label in GROUPS:
        for missing in sorted(set(required[group]) - set(entry["surface"].get(group, []))):
            problems.append(f"remote/{name} uses {label} \"{missing}\", which was not verified against "
                            f"{package}@{version} — bump {package} (or fix the call) and {REGENERATE}")
        for stale in sorted(set(entry["surface"].get(group, [])) - set(required[group])):
            problems.append(f"remote/provider-manifests.json lists {label} \"{stale}\" for {package}@{version} "
                            f"but remote/{name} no longer uses it — {REGENERATE}")
    for group, names in entry.get("extras", {}).items():
        for missing in sorted(set(extras.get(group, [])) - set(names)):
            problems.append(f"remote/{name} builds {group} field \"{missing}\", which was not verified against "
                            f"{package}@{version} — bump {package} (or fix the call) and {REGENERATE}")
        for stale in sorted(set(names) - set(extras.get(group, []))):
            problems.append(f"remote/provider-manifests.json lists {group} field \"{stale}\" for "
                            f"{package}@{version} but remote/{name} no longer builds it — {REGENERATE}")
    return problems


def acp_problems(key: str, entry: dict, methods: list[str], acp: dict) -> list[str]:
    problems = []
    verified = entry.get("acpMethods")
    label = entry.get("package") or "the Antigravity CLI"
    for missing in sorted(set(methods) - set(verified or [])):
        problems.append(f"remote/{Path(surface.BRIDGE).name} uses ACP method \"{missing}\", which was not verified "
                        f"against {label} — bump {label} and {REGENERATE}")
    for stale in sorted(set(verified or []) - set(methods)):
        problems.append(f"remote/provider-manifests.json lists ACP method \"{stale}\" for {label} but the bridge "
                        f"no longer uses it — {REGENERATE}")
    known = set(acp["stable"]) | set(acp["unstable"])
    for unknown in sorted(set(methods) - known):
        problems.append(f"remote/{Path(surface.BRIDGE).name} uses ACP method \"{unknown}\", which "
                        f"{acp['package']}@{acp['version']} ({acp['schema']}) does not declare — bump "
                        f"{acp['package']} in scripts/generate-provider-manifests.py and re-verify dsh, kimi and agy")
    return problems


def installer_problems(entry: dict, installer: str) -> list[str]:
    runtime = entry.get("runtime")
    if not runtime:
        return [f"remote/provider-manifests.json records no runtime for {entry['package']}@{entry['version']} — "
                f"bump {entry['package']} in {surface.INSTALLER} and {REGENERATE}"]
    problems = []
    if runtime["module"] not in installer or runtime["attribute"] not in installer:
        problems.append(f"{surface.INSTALLER} no longer imports {runtime['module']}.{runtime['attribute']}, which "
                        f"remote/provider-manifests.json verified for {entry['package']}@{entry['version']} — "
                        f"bump {entry['package']} and {REGENERATE}")
    if runtime["version"] != entry["requires"].get(runtime["package"]):
        problems.append(f"{entry['package']}@{entry['version']} requires {runtime['package']} "
                        f"{entry['requires'].get(runtime['package'])}, not the verified {runtime['version']} — "
                        f"bump {entry['package']} and {REGENERATE}")
    return problems


def name_problems(names: set[str], manifest: dict) -> list[str]:
    verified = {entry["package"] for entry in manifest["providers"].values() if entry.get("package")}
    return [f"remote/{Path(surface.BRIDGE).name} names {name}, which remote/provider-manifests.json does not "
            f"verify — bump {name} and {REGENERATE}" for name in sorted(names - verified)]


def problems(manifest: dict, pins: dict[str, str], sources: dict[str, str]) -> list[str]:
    found: list[str] = []
    methods = surface.acp_methods(sources[surface.BRIDGE])
    for key, entry in manifest["providers"].items():
        pin = pin_problem(key, entry, pins)
        if pin:
            found.append(pin)
        if entry.get("surface") is not None and surface.PROVIDERS[key]["source"]:
            found += surface_problems(key, entry, sources[surface.PROVIDERS[key]["source"]])
        if key in surface.ACP_PROVIDERS:
            found += acp_problems(key, entry, methods, manifest["acp"])
        if key == "dsh":
            found += installer_problems(entry, sources[surface.INSTALLER])
    found += name_problems(surface.bridge_package_names(), manifest)
    return found


def main() -> int:
    if not surface.MANIFEST.exists():
        print(f"missing {surface.MANIFEST.relative_to(ROOT)} — {REGENERATE}")
        return 1
    manifest = json.loads(surface.MANIFEST.read_text(encoding="utf-8"))
    sources = {relative: (ROOT / relative).read_text(encoding="utf-8")
               for relative in {surface.BRIDGE, surface.INSTALLER,
                                *(entry["source"] for entry in surface.PROVIDERS.values() if entry["source"])}}
    found = problems(manifest, surface.package_pins(), sources)
    if found:
        print("\n".join(found))
        return 1
    providers = ", ".join(f"{key}@{entry.get('version') or 'manual'}"
                          for key, entry in sorted(manifest["providers"].items()))
    print(f"OK: {len(manifest['providers'])} providers verified ({providers}); "
          f"ACP {manifest['acp']['package']}@{manifest['acp']['version']} {manifest['acp']['schema']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
