#!/usr/bin/env python3
"""Feel-loop job driver. Runs on the measurement Mac inside the PerfRunner GUI
session (launchd starts the runner in the user's Aqua session; SSH sessions
cannot open windows). Python 3.9, standard library only.

  feel-job.py ab --job NAME --base SHA --cand SHA --target S2 [--guards S1] [--pairs 8] --out DIR
  feel-job.py baseline --job NAME --sha SHA --scenarios S1 S2 S3 S4 S5 [--runs 8] --out DIR
  feel-job.py attribution --job NAME --sha SHA --scenarios S1 S2 --out DIR

Each arm is built from its own worktree of ~/feel-loop/repo (separate .build
scratch directories, release configuration) and copied into the job directory,
so a later dispatch cannot change binaries under a running job. Every run is a
fresh process of the navigation fixture in FeelBench mode on the 2x 120 Hz
virtual display. Outputs in --out: job.json, runs.jsonl, gates.json,
status.json, per-run directories and logs. Nothing here reads a real session.
"""
import argparse
import datetime
import hashlib
import json
import os
import plistlib
import re
import shutil
import signal
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

HOME = Path.home()
ROOT = HOME / "feel-loop"
REPO = ROOT / "repo"
REMOTE = "https://github.com/chenweigao/perch.git"
APP = "build/Navigation Preview.app"
BINARY = "Contents/MacOS/NavigationPreview"
SCENARIOS = ["S1", "S2", "S3", "S4", "S5"]
RUN_TIMEOUT = 300
ENV_BASE = {
    "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin",
    "HOME": str(HOME),
    "LANG": "en_US.UTF-8",
}


def now():
    return datetime.datetime.now().astimezone().isoformat(timespec="seconds")


def write_json(path, value):
    path = Path(path)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, indent=2, sort_keys=True, allow_nan=False, default=str) + "\n")
    temporary.replace(path)


class Job:
    def __init__(self, out, name, kind):
        self.out = Path(out)
        self.out.mkdir(parents=True, exist_ok=True)
        self.name = name
        self.kind = kind
        self.log = open(self.out / "job.log", "a", buffering=1)
        self.started = time.time()

    def say(self, message):
        line = "[%s] %s" % (time.strftime("%H:%M:%S"), message)
        self.log.write(line + "\n")
        print(line, flush=True)

    def status(self, state, **extra):
        value = {"job": self.name, "kind": self.kind, "state": state, "updated": now(),
                 "elapsed_s": round(time.time() - self.started, 1)}
        value.update(extra)
        write_json(self.out / "status.json", value)

    def sh(self, command, cwd=None, log_name=None, env=None, timeout=3600):
        merged = dict(ENV_BASE)
        merged.update(env or {})
        target = open(self.out / log_name, "a") if log_name else subprocess.DEVNULL
        try:
            result = subprocess.run(command, cwd=cwd, stdout=target, stderr=subprocess.STDOUT, env=merged,
                                    timeout=timeout)
            return result.returncode
        except subprocess.TimeoutExpired:
            return 124
        finally:
            if log_name:
                target.close()


def git(*args, cwd=REPO):
    return subprocess.run(["git"] + list(args), cwd=cwd, capture_output=True, text=True, env=ENV_BASE)


def fetch(job, shas):
    missing = [sha for sha in shas if git("cat-file", "-e", sha + "^{commit}").returncode != 0]
    if missing:
        job.sh(["git", "fetch", "-q", REMOTE, "+refs/heads/*:refs/remotes/origin/*"], cwd=REPO, log_name="git.log")
    for sha in shas:
        if git("cat-file", "-e", sha + "^{commit}").returncode != 0:
            job.sh(["git", "fetch", "-q", REMOTE, sha], cwd=REPO, log_name="git.log")
        if git("cat-file", "-e", sha + "^{commit}").returncode != 0:
            raise RuntimeError("commit %s is not fetchable from %s" % (sha, REMOTE))


def build_arm(job, arm, sha):
    """Check out `sha` in this arm's worktree, build the fixture, copy the app into the job."""
    tree = ROOT / "arms" / arm
    if not (tree / ".git").exists():
        result = git("worktree", "add", "-q", "--detach", str(tree), sha)
        if result.returncode != 0:
            raise RuntimeError("worktree add failed: " + result.stderr.strip())
    for command in (["reset", "-q", "--hard"], ["checkout", "-q", "--detach", sha], ["clean", "-fdq"]):
        result = git(*command, cwd=tree)
        if result.returncode != 0:
            raise RuntimeError("git %s failed in %s: %s" % (command[0], arm, result.stderr.strip()))
    app = tree / APP
    if app.exists():
        subprocess.run(["chmod", "-R", "u+w", str(app)])
        shutil.rmtree(app)
    started = time.time()
    rc = job.sh(["bash", "scripts/build-navigation-preview.sh"], cwd=tree, log_name="build-%s.log" % arm, timeout=5400)
    info = {"arm": arm, "sha": sha, "rc": rc, "seconds": round(time.time() - started, 1), "passed": False}
    if rc != 0 or not (app / BINARY).exists():
        return info
    with open(app / "Contents/Info.plist", "rb") as handle:
        commit = plistlib.load(handle).get("PerchSourceCommit")
    build = json.loads((app / "Contents/Resources/build.json").read_text())
    copy = job.out / "apps" / ("%s.app" % arm)
    if copy.exists():
        subprocess.run(["chmod", "-R", "u+w", str(copy)])
        shutil.rmtree(copy)
    copy.parent.mkdir(exist_ok=True)
    subprocess.run(["cp", "-R", str(app), str(copy)], check=True)
    info.update(passed=commit == sha, commit=commit, app=str(copy), fixture_sha256=build.get("fixture_sha256"),
                source_sha256=build.get("source_sha256"), compiler=build.get("compiler", "").splitlines()[:1])
    if commit != sha:
        info["error"] = "built commit %s differs from %s" % (commit, sha)
    return info


def kill_strays():
    subprocess.run(["pkill", "-f", "Navigation Preview.app/Contents/MacOS/NavigationPreview"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def run_app(job, app, scenario, directory, extra=None, timeout=RUN_TIMEOUT, profile=False):
    """One fresh fixture process; returns feel.json (or a failure record). With
    profile=True the fixture stops before its scenario (FEEL_PROFILE_HANDSHAKE),
    Time Profiler attaches to it, and the scenario starts once recording runs.
    (A process that xctrace launches itself is SIGKILLed after about 11 s here.)"""
    kill_strays()
    time.sleep(1.0)
    directory = Path(directory)
    if directory.exists():
        shutil.rmtree(directory)
    directory.mkdir(parents=True)
    env = dict(ENV_BASE)
    env.update({"NAVIGATION_AUTORUN": "feel", "FEEL_SCENARIO": scenario, "FEEL_REQUIRE_RIG": "1",
                "NAVIGATION_VIRTUAL_DISPLAY": "1", "NAVIGATION_AUTOQUIT": "1", "NAVIGATION_RESULTS": str(directory)})
    env.update(extra or {})
    if profile:
        env["FEEL_PROFILE_HANDSHAKE"] = "1"
    command = [str(Path(app) / BINARY)]
    started = time.time()
    recorder = None
    with open(directory / "process.log", "w") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, env=env, start_new_session=True)
        if profile:
            deadline = time.time() + 150
            while not (directory / "ready").exists() and process.poll() is None and time.time() < deadline:
                time.sleep(0.2)
            if process.poll() is None and (directory / "ready").exists():
                recorder = subprocess.Popen(["xcrun", "xctrace", "record", "--template", "Time Profiler", "--attach",
                                             str(process.pid), "--time-limit", "%ds" % timeout,
                                             "--output", str(directory / "run.trace")],
                                            stdout=open(directory / "xctrace.log", "w"), stderr=subprocess.STDOUT,
                                            env=ENV_BASE, start_new_session=True)
                deadline = time.time() + 45
                while time.time() < deadline and recorder.poll() is None:
                    if "Ctrl-C to stop" in (directory / "xctrace.log").read_text(errors="replace"):
                        break
                    time.sleep(0.2)
                time.sleep(1.0)
                (directory / "go").write_text("go\n")
        try:
            rc = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            rc = "timeout"
        if recorder is not None:
            try:
                recorder.wait(timeout=120)
            except subprocess.TimeoutExpired:
                recorder.send_signal(signal.SIGINT)
                try:
                    recorder.wait(timeout=60)
                except subprocess.TimeoutExpired:
                    recorder.kill()
    seconds = round(time.time() - started, 1)
    if rc == -9:
        # Record who killed it: the unified log is only readable from this GUI session.
        logs = subprocess.run(["log", "show", "--last", "3m", "--style", "compact", "--predicate",
                               'eventMessage CONTAINS "%d" OR eventMessage CONTAINS[c] "NavigationPreview"' % process.pid],
                              capture_output=True, text=True, env=ENV_BASE)
        (directory / "kill-log.txt").write_text((logs.stdout + logs.stderr)[-300000:])
    try:
        result = json.loads((directory / "feel.json").read_text())
    except (OSError, ValueError):
        result = {"status": "failed", "error": "no feel.json (rc=%s)" % rc}
    result["process_rc"] = rc
    result["process_seconds"] = seconds
    return result


def compact(result):
    detail = result.get("detail") or {}
    keep = ["frames", "hitches", "interval_ms", "refresh_hz", "window_s", "busy_ms", "backing_scale", "turns",
            "travel_points", "switches", "doc_height_before", "settled_after"]
    small = {key: detail.get(key) for key in keep if key in detail}
    small["input_mode"] = ((detail.get("input") or {}).get("calibration") or {}).get("mode")
    small["momentum"] = (detail.get("input") or {}).get("momentum")
    small["blame_top"] = (detail.get("blame") or [])[:5]
    return small


# ---------------------------------------------------------------- gates

def layout_compare(base, cand):
    """Row heights from the full-document walk must match exactly (0.5 pt grid)."""
    try:
        b, c = base["layout"], cand["layout"]
    except (KeyError, TypeError):
        return {"identical": False, "reason": "layout walk failed: base=%s cand=%s" % (
            base.get("error") if isinstance(base, dict) else base, cand.get("error") if isinstance(cand, dict) else cand)}
    rows_b = {row[0]: row[1] for row in b.get("row_heights", [])}
    rows_c = {row[0]: row[1] for row in c.get("row_heights", [])}
    differing = [{"row": key, "base": rows_b.get(key), "cand": rows_c.get(key)}
                 for key in sorted(set(rows_b) | set(rows_c)) if rows_b.get(key) != rows_c.get(key)]
    unmeasured = b.get("rows_total", 0) - b.get("rows_measured", 0) + c.get("rows_total", 0) - c.get("rows_measured", 0)
    identical = (not differing and abs(b.get("document_height", 0) - c.get("document_height", 0)) <= 0.5
                 and unmeasured == 0 and b.get("missing_visible_samples", 1) == 0 and c.get("missing_visible_samples", 1) == 0)
    return {"identical": identical, "rows": b.get("rows_total"), "differing_rows": len(differing),
            "first_differences": differing[:10], "base_document_height": b.get("document_height"),
            "cand_document_height": c.get("document_height"), "unmeasured_rows": unmeasured,
            "missing_visible_samples": [b.get("missing_visible_samples"), c.get("missing_visible_samples")]}


def png_pixels(path):
    """Decode an 8-bit RGB/RGBA non-interlaced PNG into (width, height, channels, bytes)."""
    data = Path(path).read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    position, chunks, header = 8, [], None
    while position < len(data):
        length, kind = struct.unpack(">I4s", data[position:position + 8])
        body = data[position + 8:position + 8 + length]
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            chunks.append(body)
        position += 12 + length
    width, height, depth, color, _, _, interlace = header
    if depth != 8 or interlace != 0 or color not in (2, 6):
        raise ValueError("unsupported PNG layout depth=%d color=%d interlace=%d" % (depth, color, interlace))
    channels = 4 if color == 6 else 3
    raw = zlib.decompress(b"".join(chunks))
    stride = width * channels
    out = bytearray(height * stride)
    previous = bytearray(stride)
    offset = 0
    for row in range(height):
        kind = raw[offset]
        line = bytearray(raw[offset + 1:offset + 1 + stride])
        offset += 1 + stride
        for i in range(stride):
            left = line[i - channels] if i >= channels else 0
            up = previous[i]
            corner = previous[i - channels] if i >= channels else 0
            if kind == 1:
                line[i] = (line[i] + left) & 255
            elif kind == 2:
                line[i] = (line[i] + up) & 255
            elif kind == 3:
                line[i] = (line[i] + ((left + up) >> 1)) & 255
            elif kind == 4:
                estimate = left + up - corner
                pa, pb, pc = abs(estimate - left), abs(estimate - up), abs(estimate - corner)
                predictor = left if pa <= pb and pa <= pc else (up if pb <= pc else corner)
                line[i] = (line[i] + predictor) & 255
        out[row * stride:(row + 1) * stride] = line
        previous = line
    return width, height, channels, bytes(out)


def differing_pixels(first, second):
    try:
        w1, h1, c1, a = png_pixels(first)
        w2, h2, c2, b = png_pixels(second)
    except Exception as error:  # noqa: BLE001 - reported, not fatal
        return {"error": str(error)}
    if (w1, h1, c1) != (w2, h2, c2):
        return {"size": ["%dx%d" % (w1, h1), "%dx%d" % (w2, h2)]}
    count = sum(1 for i in range(0, len(a), c1) if a[i:i + c1] != b[i:i + c1])
    return {"pixels": count, "of": w1 * h1}


def visual_compare(job, runs):
    """runs[arm][appearance] = (feel.json result, run directory)."""
    differing, checked = [], 0
    reasons = []
    for appearance in ("light", "dark"):
        (b, base_dir), (c, cand_dir) = runs["base"][appearance], runs["cand"][appearance]
        if b.get("status") != "passed" or c.get("status") != "passed":
            reasons.append("%s capture failed: base=%s cand=%s" % (appearance, b.get("error"), c.get("error")))
            continue
        captures_b = {item["anchor"]: item for item in b["visual"]["captures"]}
        captures_c = {item["anchor"]: item for item in c["visual"]["captures"]}
        for anchor in sorted(set(captures_b) | set(captures_c)):
            checked += 1
            first, second = captures_b.get(anchor), captures_c.get(anchor)
            if not first or not second or first["sha256"] != second["sha256"]:
                entry = {"appearance": appearance, "anchor": anchor}
                if first and second:
                    entry.update(differing_pixels(base_dir / first["file"], cand_dir / second["file"]))
                differing.append(entry)
    return {"identical": not differing and not reasons and checked > 0, "anchors_checked": checked,
            "differing": differing[:20], "differing_pixels": sum(item.get("pixels", 0) for item in differing),
            "reasons": reasons}


def checks_gate(job, base, cand):
    """WorkbenchChecks on the candidate when it touches WorkbenchCore; otherwise the
    fixture's macOS release build of the changed product files is the check."""
    changed = git("diff", "--name-only", base, cand).stdout.split()
    core = [path for path in changed if path.startswith("Sources/WorkbenchCore/")]
    if not core:
        return {"passed": True, "ran": "macOS release build of the fixture's product sources",
                "changed_files": changed[:20]}
    tree = ROOT / "arms" / "cand"
    rc = job.sh(["swift", "run", "-c", "release", "WorkbenchChecks"], cwd=tree, log_name="workbench-checks.log", timeout=5400)
    return {"passed": rc == 0, "ran": "swift run -c release WorkbenchChecks", "rc": rc, "changed_files": changed[:20]}


# ---------------------------------------------------------------- job kinds

def ab(args):
    job = Job(args.out, args.job, "ab")
    guards = [s for s in (args.guards or []) if s != args.target]
    scenarios = [args.target] + guards
    meta = {"job": args.job, "kind": "ab", "base_sha": args.base, "cand_sha": args.cand, "target": args.target,
            "guards": guards, "pairs": args.pairs, "order": "ABBA: pair 2k runs base then cand, 2k+1 cand then base",
            "dispatched": args.dispatched, "started": now(), "host": os.uname().nodename}
    write_json(job.out / "job.json", meta)
    gates = {}
    try:
        job.status("building")
        fetch(job, [args.base, args.cand])
        builds = {arm: build_arm(job, arm, sha) for arm, sha in (("base", args.base), ("cand", args.cand))}
        same_fixture = builds["base"].get("fixture_sha256") == builds["cand"].get("fixture_sha256")
        gates["build"] = {"passed": all(b["passed"] for b in builds.values()) and same_fixture,
                          "arms": builds, "same_fixture": same_fixture}
        write_json(job.out / "gates.json", gates)
        if not gates["build"]["passed"]:
            job.say("build gate failed")
            job.status("done", result="gate_fail")
            return
        job.status("checks")
        gates["checks"] = checks_gate(job, args.base, args.cand)
        write_json(job.out / "gates.json", gates)
        apps = {arm: builds[arm]["app"] for arm in builds}

        job.status("layout")
        layout = {arm: run_app(job, apps[arm], "layout", job.out / "layout" / arm) for arm in ("base", "cand")}
        gates["layout"] = layout_compare(layout["base"], layout["cand"])
        job.status("visual")
        visual = {"base": {}, "cand": {}}
        for arm in ("base", "cand"):
            for appearance in ("light", "dark"):
                directory = job.out / "visual" / ("%s-%s" % (arm, appearance))
                visual[arm][appearance] = (run_app(job, apps[arm], "visual", directory,
                                                   extra={"FEEL_APPEARANCE": appearance}), directory)
        gates["visual"] = visual_compare(job, visual)
        write_json(job.out / "gates.json", gates)

        job.status("warmup")
        for arm in ("base", "cand"):
            warm = run_app(job, apps[arm], args.target, job.out / "warmup" / arm)
            job.say("warmup %s %s %s" % (arm, warm.get("status"), (warm.get("metrics") or {}).get("hitch_ms_per_s")))

        runs_path = job.out / "runs.jsonl"
        runs_path.write_text("")
        order = 0
        for pair in range(args.pairs):
            arms = ("base", "cand") if pair % 2 == 0 else ("cand", "base")
            for arm in arms:
                for scenario in scenarios:
                    job.status("measuring", pair=pair, arm=arm, scenario=scenario)
                    directory = job.out / "runs" / ("p%02d-%s-%s" % (pair, arm, scenario))
                    result = run_app(job, apps[arm], scenario, directory)
                    retried = False
                    if result.get("status") != "passed":
                        job.say("retry p%d %s %s: %s" % (pair, arm, scenario, result.get("error")))
                        result = run_app(job, apps[arm], scenario, Path(str(directory) + "-retry"))
                        retried = True
                    line = {"pair": pair, "arm": arm, "scenario": scenario, "order": order,
                            "status": result.get("status"), "error": result.get("error"), "retried": retried,
                            "metrics": result.get("metrics"), "detail": compact(result),
                            "process_seconds": result.get("process_seconds")}
                    with open(runs_path, "a") as handle:
                        handle.write(json.dumps(line, sort_keys=True, allow_nan=False, default=str) + "\n")
                    order += 1
                    job.say("p%d %s %s %s hitch=%s" % (pair, arm, scenario, line["status"],
                                                       (line["metrics"] or {}).get("hitch_ms_per_s")))
        write_json(job.out / "gates.json", gates)
        job.status("done")
    except Exception as error:  # noqa: BLE001 - the job must always end with a status
        job.say("job failed: %r" % (error,))
        gates.setdefault("build", {"passed": False, "error": str(error)})
        write_json(job.out / "gates.json", gates)
        job.status("failed", error=str(error))
    finally:
        kill_strays()


def baseline(args):
    job = Job(args.out, args.job, "baseline")
    meta = {"job": args.job, "kind": "baseline", "sha": args.sha, "scenarios": args.scenarios, "runs": args.runs,
            "dispatched": args.dispatched, "started": now(), "host": os.uname().nodename}
    write_json(job.out / "job.json", meta)
    try:
        job.status("building")
        fetch(job, [args.sha])
        build = build_arm(job, "base", args.sha)
        write_json(job.out / "build.json", build)
        if not build["passed"]:
            job.status("failed", error="build failed")
            return
        runs_path = job.out / "runs.jsonl"
        runs_path.write_text("")
        warm = run_app(job, build["app"], args.scenarios[0], job.out / "warmup")
        job.say("warmup %s" % warm.get("status"))
        for index in range(args.runs):
            for scenario in args.scenarios:
                job.status("measuring", run=index, scenario=scenario)
                result = run_app(job, build["app"], scenario, job.out / "runs" / ("r%02d-%s" % (index, scenario)))
                line = {"pair": index, "arm": "base", "scenario": scenario, "status": result.get("status"),
                        "error": result.get("error"), "metrics": result.get("metrics"), "detail": compact(result),
                        "rig": result.get("rig"), "process_seconds": result.get("process_seconds")}
                with open(runs_path, "a") as handle:
                    handle.write(json.dumps(line, sort_keys=True, allow_nan=False, default=str) + "\n")
                job.say("r%d %s %s hitch=%s" % (index, scenario, line["status"], (line["metrics"] or {}).get("hitch_ms_per_s")))
        for name, extra in (("layout", {}), ("visual", {"FEEL_APPEARANCE": "light"})):
            result = run_app(job, build["app"], name, job.out / name, extra=extra)
            write_json(job.out / ("%s.json" % name), result)
        job.status("done")
    except Exception as error:  # noqa: BLE001
        job.say("job failed: %r" % (error,))
        job.status("failed", error=str(error))
    finally:
        kill_strays()


# ---------------------------------------------------------------- attribution

def export_table(job, trace, schema, output):
    rc = job.sh(["xcrun", "xctrace", "export", "--input", str(trace), "--xpath",
                 '/trace-toc/run[@number="1"]/data/table[@schema="%s"]' % schema, "--output", str(output)],
                log_name="xctrace-export.log", timeout=1200)
    return rc == 0 and Path(output).exists()


BUCKETS = [
    # First match wins; ordered from specific transcript work to generic framework work.
    ("transcript.row_measure", ("ConversationEntryController.measure(", "HostedConversationEntry", "measure(width:")),
    ("transcript.row_create", ("ConversationEntryController.init(", "ConversationEntryContainer.init(")),
    ("transcript.refresh", ("refreshVisibleRows", "ConversationDocumentView.layout", "ConversationDocumentView.")),
    ("transcript.text", ("ReplyTextView.", "ReplyDocument.", "NativeAssistant", "ReplyMarkdown", "KimiMarkdown")),
    ("transcript.code", ("CodeHighlight", "CodeBlock", "Highlight")),
    ("transcript.math", ("ReplyMath", "MTMathUI", "SwiftMath")),
    ("transcript.image", ("AttachmentImage", "KimiAttachment", "ImagePreview")),
    ("transcript.projection", ("ConversationPresentation", "ConversationProjection", "ConversationTimeline",
                               "ToolVisibilityProjection", "ConversationProcessFold")),
    ("transcript.scroll_observer", ("ConversationScrollObserver", "ConversationViewport", "ConversationTurnNavigat")),
    ("framework.text_layout", ("NSTextLayoutManager", "NSLayoutManager", "CTFramesetter", "CTLine", "CTRun", "TextKit")),
    ("framework.swiftui_graph", ("AG::Graph", "AttributeGraph", "GraphHost", "ViewGraph")),
    ("framework.appkit_layout", ("_layoutSubtreeWithOldSize", "layoutSubtreeIfNeeded", "NSView layout", "updateConstraints")),
    ("framework.display", ("displayIfNeeded", "_recursiveDisplay", "drawRect", "CA::Layer::display", "draw(_:)")),
    ("framework.ca_commit", ("CA::Transaction::commit", "CA::Context::commit", "CA::Layer::commit")),
    ("framework.events", ("NSScrollView scrollWheel", "scrollWheel", "sendEvent")),
]


GENERIC_FRAMES = ("main", "<deduplicated_symbol>", "thunk for", "reabstraction thunk", "partial apply for thunk",
                  "specialized static MainActor.assumeIsolated", "static MainActor.assumeIsolated", "merged ")
# Whole type names of the fixture and its probes. A bare "Navigation" substring would
# also drop product types such as ConversationTurnNavigation.
FIXTURE_TYPES = re.compile(
    r"\b(Feel[A-Z]\w*|Navigation(Runner|Model|PreviewApp|Delegate|Root|Host|Conversation|Row|History|Marker|"
    r"Error|RenderMetrics)|VirtualDisplayProbe|FrameSampler|JointInteractionPreview|SelectionMarker|ListMarker|"
    r"ContentMarker|ParagraphExperiment\w*|ToolCardExperiment\w*|DisclosureAnimationProbe)\b")


def product_frame(name):
    """A frame from product code: not the fixture, not a compiler thunk or the entry point."""
    if name.startswith(GENERIC_FRAMES) or name in ("main", "start"):
        return False
    return FIXTURE_TYPES.search(name) is None


def attribute(xml_path, window):
    """Main-thread Time Profiler samples inside the FeelWindow signpost, by first-match
    bucket; `unattributed_ms` counts samples whose stack has no product frame."""
    import xml.etree.ElementTree as ET
    root = ET.parse(str(xml_path)).getroot()
    refs = {node.attrib["id"]: node for node in root.iter() if "id" in node.attrib}

    def resolve(node):
        return refs[node.attrib["ref"]] if "ref" in node.attrib else node

    buckets, app_inclusive, leaves = {}, {}, {}
    frame_weight, bucket_frames = {}, {}
    main_ms = unattributed = 0.0
    samples = 0
    for row in root.iter("row"):
        cells = list(row)
        if len(cells) < 7:
            continue
        stamp = int(resolve(cells[0]).text) / 1e9
        if window and not (window[0] <= stamp <= window[1]):
            continue
        thread = resolve(cells[1]).attrib.get("fmt", "")
        if "Main Thread" not in thread:
            continue
        weight = int(resolve(cells[5]).text) / 1e6
        frames = [resolve(frame) for frame in resolve(cells[6])]
        names = [frame.attrib.get("name", "?") for frame in frames]
        own = []
        for frame in frames:
            binary = frame.find("binary")
            if binary is not None and resolve(binary).attrib.get("name") == "NavigationPreview":
                name = frame.attrib.get("name", "?")
                if product_frame(name):
                    own.append(name)
        samples += 1
        main_ms += weight
        if not own:
            unattributed += weight
        for name in set(own):
            app_inclusive[name] = app_inclusive.get(name, 0) + weight
        if names:
            leaves[names[0]] = leaves.get(names[0], 0) + weight
        label = "other"
        for bucket, patterns in BUCKETS:
            if any(pattern in name for name in names for pattern in patterns):
                label = bucket
                break
        buckets[label] = buckets.get(label, 0) + weight
        table = bucket_frames.setdefault(label, {})
        for name in set(names):
            frame_weight[name] = frame_weight.get(name, 0) + weight
            table[name] = table.get(name, 0) + weight

    def top(table, count):
        return [[name, round(ms, 2)] for name, ms in sorted(table.items(), key=lambda kv: -kv[1])[:count]]

    # Inside each bucket, the frames that tell its samples apart: drop the run-loop
    # and dispatch frames that sit under half or more of all main-thread samples.
    common = {name for name, ms in frame_weight.items() if main_ms and ms >= 0.5 * main_ms}
    distinguishing = {label: top({n: ms for n, ms in table.items() if n not in common}, 10)
                      for label, table in bucket_frames.items() if buckets.get(label, 0) >= 0.02 * main_ms}

    return {"window_s": window, "main_samples": samples, "main_cpu_ms": round(main_ms, 2),
            "buckets_ms": {k: round(v, 2) for k, v in sorted(buckets.items(), key=lambda kv: -kv[1])},
            "unattributed_ms": round(unattributed, 2),
            "unattributed_share": round(unattributed / main_ms, 4) if main_ms else None,
            "app_inclusive_top": top(app_inclusive, 30), "leaf_top": top(leaves, 25),
            "bucket_frames_top": distinguishing,
            "note": "Sampled on-CPU time of the main thread inside the scenario window. Buckets: first matching pattern "
                    "in the stack, so they sum to main_cpu_ms. app_inclusive_top: product functions (fixture code and "
                    "compiler thunks excluded) by inclusive time; entries overlap. unattributed_ms: samples with no "
                    "product frame in the stack (framework, run-loop or fixture work)."}


def signpost_window(xml_path):
    import xml.etree.ElementTree as ET
    root = ET.parse(str(xml_path)).getroot()
    refs = {node.attrib["id"]: node for node in root.iter() if "id" in node.attrib}

    def resolve(node):
        return refs[node.attrib["ref"]] if "ref" in node.attrib else node

    begin = end = None
    for row in root.iter("row"):
        texts = {}
        for cell in row:
            node = resolve(cell)
            texts[cell.tag] = (node.text or "", node.attrib.get("fmt", ""))
        joined = " ".join(value[0] + " " + value[1] for value in texts.values())
        if "FeelWindow" not in joined:
            continue
        stamp_cell = next((resolve(cell) for cell in row if cell.tag in ("event-time", "start-time", "time")), None)
        if stamp_cell is None or stamp_cell.text is None:
            continue
        stamp = int(stamp_cell.text) / 1e9
        if "Begin" in joined and begin is None:
            begin = stamp
        elif "End" in joined:
            end = stamp
    return [begin, end] if begin is not None and end is not None else None


def attribution(args):
    job = Job(args.out, args.job, "attribution")
    meta = {"job": args.job, "kind": "attribution", "sha": args.sha, "scenarios": args.scenarios,
            "dispatched": args.dispatched, "started": now(), "host": os.uname().nodename}
    write_json(job.out / "job.json", meta)
    try:
        job.status("building")
        fetch(job, [args.sha])
        build = build_arm(job, "base", args.sha)
        write_json(job.out / "build.json", build)
        if not build["passed"]:
            job.status("failed", error="build failed")
            return
        report = {"job": args.job, "sha": args.sha, "scenarios": {}}
        for scenario in args.scenarios:
            job.status("profiling", scenario=scenario)
            directory = job.out / ("profile-%s" % scenario)
            result = run_app(job, build["app"], scenario, directory, profile=True, timeout=300)
            entry = {"status": result.get("status"), "error": result.get("error"), "metrics_under_profiler": result.get("metrics"),
                     "blame_probes": (result.get("detail") or {}).get("blame")}
            trace = directory / "run.trace"
            if trace.exists() and export_table(job, trace, "time-profile", directory / "cpu.xml"):
                window = None
                if export_table(job, trace, "os-signpost", directory / "signpost.xml"):
                    window = signpost_window(directory / "signpost.xml")
                entry["profile"] = attribute(directory / "cpu.xml", window)
                entry["window_found"] = window is not None
                for name in ("cpu.xml", "signpost.xml"):
                    (directory / name).unlink(missing_ok=True)
            else:
                entry["profile_error"] = "no trace or export failed (see xctrace-export.log)"
            report["scenarios"][scenario] = entry
            write_json(job.out / "attribution.json", report)
        job.status("done")
    except Exception as error:  # noqa: BLE001
        job.say("job failed: %r" % (error,))
        job.status("failed", error=str(error))
    finally:
        kill_strays()


def census(args):
    """Audit probe: one run per scenario with FEEL_CENSUS=1, which hooks AppKit and
    Core Animation to count redraws, layout passes, frame changes and the stacks
    that mark views dirty (Tests/NavigationPreview/FeelCensus.swift). The hooks
    slow every call they wrap, so these runs never feed an A/B or a baseline."""
    job = Job(args.out, args.job, "census")
    meta = {"job": args.job, "kind": "census", "sha": args.sha, "scenarios": args.scenarios,
            "dispatched": args.dispatched, "started": now(), "host": os.uname().nodename}
    write_json(job.out / "job.json", meta)
    try:
        job.status("building")
        fetch(job, [args.sha])
        build = build_arm(job, "base", args.sha)
        write_json(job.out / "build.json", build)
        if not build["passed"]:
            job.status("failed", error="build failed")
            return
        report = {"job": args.job, "sha": args.sha, "scenarios": {}}
        for scenario in args.scenarios:
            job.status("census", scenario=scenario)
            result = run_app(job, build["app"], scenario, job.out / ("census-%s" % scenario), extra={"FEEL_CENSUS": "1"})
            detail = result.get("detail") or {}
            report["scenarios"][scenario] = {"status": result.get("status"), "error": result.get("error"),
                                             "metrics_with_hooks": result.get("metrics"), "census": detail.get("census"),
                                             "blame_probes": detail.get("blame")}
            write_json(job.out / "census.json", report)
            job.say("census %s %s" % (scenario, result.get("status")))
        job.status("done")
    except Exception as error:  # noqa: BLE001
        job.say("job failed: %r" % (error,))
        job.status("failed", error=str(error))
    finally:
        kill_strays()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="kind", required=True)
    one = sub.add_parser("ab")
    one.add_argument("--base", required=True)
    one.add_argument("--cand", required=True)
    one.add_argument("--target", required=True, choices=SCENARIOS)
    one.add_argument("--guards", nargs="*", default=[])
    one.add_argument("--pairs", type=int, default=8)
    two = sub.add_parser("baseline")
    two.add_argument("--sha", required=True)
    two.add_argument("--scenarios", nargs="+", default=SCENARIOS)
    two.add_argument("--runs", type=int, default=8)
    three = sub.add_parser("attribution")
    three.add_argument("--sha", required=True)
    three.add_argument("--scenarios", nargs="+", default=["S1", "S2"])
    four = sub.add_parser("census")
    four.add_argument("--sha", required=True)
    four.add_argument("--scenarios", nargs="+", default=["S1", "S2"])
    for each in (one, two, three, four):
        each.add_argument("--job", required=True)
        each.add_argument("--out", required=True)
        each.add_argument("--dispatched", default="")
    args = parser.parse_args(argv)
    {"ab": ab, "baseline": baseline, "attribution": attribution, "census": census}[args.kind](args)


if __name__ == "__main__":
    main()
