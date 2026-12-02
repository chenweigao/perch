#!/usr/bin/env python3
"""Write LOOP/evidence/baseline.json from a fetched baseline job (Phase 0 and the
fortnightly re-baseline in AUDIT.md).

  baseline.py JOB [--aa JOB ...] [--out PATH]

Reads LOOP/evidence/jobs/<JOB>/{job.json,runs.jsonl}: per scenario and metric the
median, min, max and noise band (max - min) over the runs, the rig as measured
by the runs themselves (backing scale, display-link refresh rate, input path),
the scenario definitions, and the monthly targets from PLAYBOOK section 3:
S1 and S2 hitch_ms_per_s down to max(5, baseline median / 4). --aa adds the
decisions of A/A calibration jobs (each must not be adopt).
"""
import argparse
import datetime
import json
import os
import statistics
import sys
from pathlib import Path

LOOP = Path(os.path.expanduser(os.environ.get("FEEL_LOOP_DIR", "~/code/docs/2026-12-02-perch-feel-loop")))
METRICS = ["hitch_ms_per_s", "p99_gap_ms", "worst_gap_ms", "main_ms_per_frame", "rss_mb"]
DEFINITIONS = {
    "S1": "drag-rich: 28 two-finger drags without momentum (peak 1.6k-3k pt/s, 0.7-1.6k pt each), mostly upward "
          "from the tail of a 500-turn history into rows not yet measured, with reversals; about 24 s",
    "S2": "fling-rich: 6 flings (0.1 s touch, then a glide decaying with tau 0.5 s from 5k-9k pt/s) upward from the "
          "tail of a 2000-turn history through unmeasured rows, one downward; about 21 s",
    "S3": "scroll-while-streaming: 500-turn history, a reply streams 8 characters every 40 ms; the reader follows the "
          "tail, drags up two to three screens and back three times; about 22 s",
    "S4": "jump: 2000-turn history; scroller-knob drags from the tail to 30% and 5%, then 8 turn-rail jumps; about 9 s",
    "S5": "switch: 6 switches between two pre-decoded 2000-turn sessions, 2.5 s apart; hitch time per second of the "
          "switching window",
}


def load(job):
    directory = LOOP / "evidence" / "jobs" / job
    meta = json.loads((directory / "job.json").read_text())
    runs = [json.loads(line) for line in (directory / "runs.jsonl").read_text().splitlines() if line.strip()]
    return meta, runs


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("job")
    parser.add_argument("--aa", nargs="*", default=[], help="A/A job names with a verdict.json in their job directory")
    parser.add_argument("--out", default=str(LOOP / "evidence" / "baseline.json"))
    args = parser.parse_args(argv)
    meta, runs = load(args.job)
    failed = [run for run in runs if run.get("status") != "passed"]
    if failed:
        sys.exit("baseline job has %d failed runs; re-run it" % len(failed))
    scenarios = sorted({run["scenario"] for run in runs})
    metrics, rigs, paths = {}, set(), set()
    for scenario in scenarios:
        rows = [run for run in runs if run["scenario"] == scenario]
        metrics[scenario] = {}
        for name in METRICS:
            values = [run["metrics"][name] for run in rows]
            median = statistics.median(values)
            band = max(values) - min(values)
            metrics[scenario][name] = {"median": round(median, 3), "min": round(min(values), 3), "max": round(max(values), 3),
                                       "band": round(band, 3), "band_pct": round(100 * band / median, 1) if median else None,
                                       "runs": len(values)}
        for run in rows:
            detail = run.get("detail") or {}
            rigs.add((detail.get("backing_scale"), round(detail.get("refresh_hz") or 0, 2)))
            paths.add("%s/%s" % (detail.get("input_mode"), detail.get("momentum")))
    if len(rigs) != 1 or len(paths) != 1:
        sys.exit("runs disagree on rig %s or input path %s" % (sorted(rigs), sorted(paths)))
    backing, refresh = next(iter(rigs))
    aa = []
    for job in args.aa:
        verdict = json.loads((LOOP / "evidence" / "jobs" / job / "verdict.json").read_text())
        aa.append({"job": job, "decision": verdict["decision"], "reason": verdict["reason"]})
    targets = {}
    for scenario in ("S1", "S2"):
        if scenario in metrics:
            median = metrics[scenario]["hitch_ms_per_s"]["median"]
            targets[scenario] = {"hitch_ms_per_s": round(max(5.0, median / 4), 2)}
    for scenario in ("S3", "S4", "S5"):
        if scenario in metrics:
            targets[scenario] = {"hitch_ms_per_s": "no regression from %.2f" % metrics[scenario]["hitch_ms_per_s"]["median"]}
    baseline = {
        "generated": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
        "source_job": args.job, "sha": meta.get("sha"),
        "rig": {"backing_scale": backing, "refresh_hz": refresh, "input_path": next(iter(paths)),
                "display": "CGVirtualDisplay 3024x1964 px HiDPI at 120 Hz, looks like 1512x982 pt (14-inch MacBook Pro)",
                "machine": "measurement Mac mini (M4, 16 GB); physical screen 1920x1080 at 60 Hz is not used",
                "window_points": "1400x860",
                "limitations": [
                    "No physical panel: WindowServer and GPU cost on the virtual display is not proven equal to a "
                    "built-in ProMotion screen. Main-thread work at 2x backing and the 8.33 ms budget are real.",
                    "Hitches are display-link gaps seen by the main thread; render-server hitches are not measured.",
                    "Posted momentum-phase scroll events do not scroll; a fling's glide is delivered as the tail of "
                    "the touch gesture (same deltas, drag phase).",
                    "Synthetic history (FeelHistory), not a real session. Mermaid renders as a code card because the "
                    "fixture bundles no mermaid.js.",
                    "The pointer is warped over the transcript without moving it, so hover tracking sees scrolling "
                    "content, not pointer motion.",
                ]},
        "scenarios": {scenario: {"definition": DEFINITIONS.get(scenario, ""),
                                 "turns": (runs[[r["scenario"] for r in runs].index(scenario)].get("detail") or {}).get("turns")}
                      for scenario in scenarios},
        "metrics": metrics,
        "aa_calibration": aa,
        "targets": targets,
        "notes": "Medians and bands over %d runs per scenario on one build; an A/B job compares its own base arm, "
                 "not these numbers." % (len(runs) // max(1, len(scenarios))),
    }
    Path(args.out).write_text(json.dumps(baseline, indent=2, sort_keys=True) + "\n")
    print("wrote %s" % args.out)


if __name__ == "__main__":
    main()
