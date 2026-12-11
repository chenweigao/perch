#!/usr/bin/env python3
"""Run offline functional checks with bounded commands and retained failure logs."""
import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]


HOST_PHASES = [
    "startup", "seed", "restart", "removal", "connection-controls", "connection-restart",
    "architecture", "interactions", "streaming-rendering", "streaming-cadence", "git-write",
    "reading-design", "reading-controls", "goal-header", "reading-canvas", "sidebar-scroll",
    "activity-bar", "reply-selection", "frame-hitch", "workspace-upgrade", "file-reader",
    "code-reader", "workflow-polish", "document-reading", "task-context", "task-detail",
    "task-summary", "native-design",
]
HOST_PHASE_GROUPS = {
    "host-state": {
        "startup", "seed", "restart", "removal", "connection-controls", "connection-restart",
        "architecture", "interactions", "streaming-rendering", "streaming-cadence", "git-write",
        "reading-design", "reading-controls", "goal-header", "reading-canvas", "sidebar-scroll",
        "reply-selection", "frame-hitch", "code-reader",
    },
    "host-workspace": {
        "activity-bar", "workspace-upgrade", "file-reader", "workflow-polish", "document-reading",
        "task-context", "task-detail", "task-summary", "native-design",
    },
}
NATIVE_MODES = [
    "all", "switching", "detail-lifecycle", "inspector", "sidebar-invalidation", "sidebar-structure",
    "sidebar-layout-order", "sidebar-layout-pins", "sidebar-layout-height", "dashboard", "joint",
    "workspace", "review", "branch-review", "paging", "invalidation", "subagents", "input",
]
NATIVE_MODE_GROUPS = {
    "native-streaming": {"all", "switching", "dashboard", "joint"},
    "native-session": set(NATIVE_MODES) - {"all", "switching", "dashboard", "joint"},
}
NAVIGATION_MODES = [
    "reading", "interactions", "paragraphs", "claude", "user-rows", "assistant-rows",
    "streaming-rendering", "tool-card", "fast-scroll", "turns", "roundtrip",
]
NAVIGATION_MODE_GROUPS = {
    "navigation-reading": {"reading", "interactions", "paragraphs", "claude", "user-rows", "assistant-rows"},
    "navigation-interaction": set(NAVIGATION_MODES) - {
        "reading", "interactions", "paragraphs", "claude", "user-rows", "assistant-rows",
    },
}
HOST_FIXTURE_APP = ROOT / ".local/host-fixture/HostLifecycleChecks.app"


def native_commands(out):
    python = sys.executable
    commands = [("native-" + mode, [python, "scripts/run-native-acceptance.py",
        "--mode", mode, "--seconds", "60", "--output", str(out / ("native-" + mode))], 150)
        for mode in NATIVE_MODES]
    commands.append(("native-sidebar-projects", [python, "scripts/run-native-acceptance.py",
        "--mode", "sidebar-projects", "--sidebar-variant", "projects", "--output", str(out / "native-sidebar-projects")], 150))
    commands.append(("native-input-control", [python, "scripts/run-native-acceptance.py",
        "--mode", "input", "--input-positive-control", "--output", str(out / "native-input-control")], 150))
    return commands


def navigation_commands(out):
    python = sys.executable
    commands = [("navigation-" + mode, [python, "scripts/run-navigation-check.py",
        mode, "--output", str(out / ("navigation-" + mode))], 150) for mode in NAVIGATION_MODES]
    for label, extra in [("disclosure", []), ("disclosure-full", ["--full-content"])]:
        commands.append(("navigation-" + label, [python, "scripts/run-navigation-check.py", "disclosure",
            "--disclosure-context", "--assert-atomic-disclosure", "--output", str(out / ("navigation-" + label))] + extra, 150))
    return commands


def macos_commands(group, out):
    python = sys.executable
    commands = []
    if group in ("all", "build"):
        commands.append(("build", ["bash", "scripts/build.sh"], 1200))
    if group in ("all", "core", "core-regression"):
        commands += [
            ("app-launch", [python, "scripts/check-app-launch.py", "--output", str(out / "app-launch")], 90),
            ("signature", ["codesign", "--verify", "--deep", "--strict", "build/Perch.app"], 60),
            ("version", [python, "scripts/check-version.py", "--app", "build/Perch.app"], 60),
            ("workbench", ["swift", "run", "--build-system", "native", "-c", "release", "--skip-build", "WorkbenchChecks"], 120),
            ("connections", ["swift", "run", "--build-system", "native", "-c", "release", "--skip-build", "ConnectionChecks"], 120),
            ("naming-lifecycle", [python, "scripts/check-naming-lifecycle.py"], 600),
            ("composer", ["bash", "scripts/check-composer.sh"], 120),
        ]
    if group in ("all", "core", "core-math"):
        commands.append(("math-performance", ["bash", "scripts/check-math-performance.sh", str(out / "math-performance")], 600))
    if group == "core-regression":
        commands.append(("scroll-following", [python, "scripts/check-scroll-following.py"], 120))
    if group in ("all", "host"):
        commands += [
            # Compiles the whole app before the isolated UI phases.
            ("host-lifecycle", [python, "scripts/check-host-lifecycle.py"], 900),
            ("scroll-following", [python, "scripts/check-scroll-following.py"], 120),
        ]
    if group == "host-build":
        commands.append(("host-build", [python, "scripts/check-host-lifecycle.py",
            "--app", str(HOST_FIXTURE_APP), "--build-only"], 900))
    if group in HOST_PHASE_GROUPS:
        phase_command = [python, "scripts/check-host-lifecycle.py", "--app", str(HOST_FIXTURE_APP)]
        for phase in HOST_PHASES:
            if phase in HOST_PHASE_GROUPS[group]:
                phase_command += ["--phase", phase]
        commands.append(("host-lifecycle", phase_command, 900))
    if group in ("all", "native", "native-build"):
        commands.append(("native-build", ["bash", "scripts/build-native-acceptance.sh"], 600))
    if group in ("all", "native"):
        commands += native_commands(out)
    if group in NATIVE_MODE_GROUPS:
        selected = {"native-" + mode for mode in NATIVE_MODE_GROUPS[group]}
        if group == "native-session":
            selected |= {"native-sidebar-projects", "native-input-control"}
        commands += [command for command in native_commands(out) if command[0] in selected]
    if group in ("all", "navigation", "navigation-build"):
        commands.append(("navigation-build", ["bash", "scripts/build-navigation-preview.sh"], 600))
    if group in ("all", "navigation"):
        commands += navigation_commands(out)
    if group in NAVIGATION_MODE_GROUPS:
        selected = {"navigation-" + mode for mode in NAVIGATION_MODE_GROUPS[group]}
        if group == "navigation-interaction":
            selected |= {"navigation-disclosure", "navigation-disclosure-full"}
        commands += [command for command in navigation_commands(out) if command[0] in selected]
    return commands


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=["portable", "macos"])
    parser.add_argument("--output", type=Path, required=True, help="New directory for this run")
    parser.add_argument("--group", choices=[
        "all", "build", "core", "core-regression", "core-math", "host", "host-build",
        *HOST_PHASE_GROUPS, "native", "native-build", *NATIVE_MODE_GROUPS,
        "navigation", "navigation-build", *NAVIGATION_MODE_GROUPS,
    ], default="all")
    args = parser.parse_args()
    if args.suite == "portable" and args.group != "all":
        parser.error("--group is only supported by the macos suite")
    if args.suite == "macos" and sys.platform != "darwin":
        parser.error("macos checks require a Mac with Xcode and an active GUI session")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    python = sys.executable
    if args.suite == "portable":
        commands = [
            ("version", [python, "scripts/check-version.py"], 60),
            ("bridge", [python, "-m", "unittest", "discover", "-s", "remote", "-p", "test_*.py"], 180),
            # Skips cleanly on hosts without a codex CLI.
            ("codex-schema", [python, "scripts/check-codex-schema.py"], 150),
            ("installer", [python, "-m", "unittest", "discover", "-s", "Tests/RemoteSetup"], 60),
            ("model-metadata", [python, "-m", "unittest", "discover", "-s", "Tests/ModelMetadata"], 60),
            ("localization", [python, "scripts/check-localization.py"], 60),
            ("localization-tests", [python, "-m", "unittest", "discover", "-s", "Tests/Localization"], 60),
            # Keeps a killed check from ever being recorded as a pass.
            ("check-run-outcome", [python, "-m", "unittest", "discover", "-s", "Tests/CheckRunOutcome"], 60),
            # The Windows acceptance script must drive every step the README lists.
            ("windows-acceptance", [python, "-m", "unittest", "discover", "-s", "Tests/WindowsAcceptance"], 60),
            # Offline: compares the pins and the used surface with the verified manifest.
            ("provider-versions", [python, "scripts/check-provider-versions.py"], 60),
            ("provider-version-tests", [python, "-m", "unittest", "discover", "-s", "Tests/ProviderVersions"], 60),
            ("release-notes", [python, "scripts/check-release-notes.py"], 60),
            ("release-notes-tests", [python, "-m", "unittest", "discover", "-s", "Tests/ReleaseNotes"], 60),
            ("radius", [python, "scripts/check-radius-tokens.py"], 60),
            ("colors", [python, "scripts/check-color-tokens.py"], 60),
            ("fonts", [python, "scripts/check-font-tokens.py"], 60),
            # Preview apps compile explicit source lists that CI never builds.
            ("preview-sources", [python, "scripts/check-preview-sources.py"], 60),
            ("acceptance-supervisor", [python, "-m", "unittest", "discover", "-s", "Tests/Performance"], 60),
        ]
    else:
        commands = macos_commands(args.group, out)
    report = {"suite": args.suite, "group": args.group,
              "scope": "offline synthetic checks; no SSH, real models or frame-rate certification",
              "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
              "dirty": bool(subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT)), "checks": []}
    env = dict(os.environ)
    env.pop("PERCH_CADENCE_ALLOW_BASELINE_FAILURE", None)
    # A developer's optional live SSH target must never turn these into online checks.
    env.pop("WORKBENCH_LIVE_HOST", None)
    env.pop("WORKBENCH_GIT_WRITE_HOST", None)
    env.pop("PERCH_ACCEPTANCE_ALLOW_INVALIDATION", None)
    if args.suite == "macos" and args.group in ("all", "host", "host-workspace"):
        # Retain the native design phase's geometry and window captures with the logs.
        captures = out / "native-design"
        captures.mkdir()
        env["PERCH_DESIGN_CAPTURES"] = str(captures)
    suite_started = time.monotonic()
    for name, command, timeout in commands:
        print("Running " + name, flush=True)
        started = time.monotonic()
        entry = {"name": name, "command": command, "log": name + ".log"}
        with (out / entry["log"]).open("w") as log:
            process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=log,
                                       stderr=subprocess.STDOUT, start_new_session=True)
            try:
                entry["exit_code"] = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
                entry.update(exit_code=process.returncode, timed_out=True)
        entry["seconds"] = round(time.monotonic() - started, 2)
        entry["passed"] = entry["exit_code"] == 0 and not entry.get("timed_out")
        report["checks"].append(entry)
        report["status"] = "running" if entry["passed"] else "failed"
        (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
        if not entry["passed"]:
            reason = f"timed out after {timeout} s" if entry.get("timed_out") else f"exited with code {entry['exit_code']}"
            print(f"Failed {name}: {reason}", flush=True)
            print((out / entry["log"]).read_text()[-12000:])
            report["seconds"] = round(time.monotonic() - suite_started, 2)
            (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
            return 1
    report["status"] = "passed"
    report["seconds"] = round(time.monotonic() - suite_started, 2)
    (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    print("Passed: " + str(out / "results.json"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
