#!/usr/bin/env python3
"""Mechanical A/B verdict for the feel loop (PLAYBOOK section 6).

The loop's executor never judges a measurement by hand: it runs this script on
a fetched job directory and acts on the "decision" field only.

Job directory layout (written by the A/B job on the measurement Mac):

  job.json    {"job", "base_sha", "cand_sha", "target": "S1", "guards": ["S1"], "pairs": 8}
  runs.jsonl  one line per run:
              {"pair": 0, "arm": "base" | "cand", "scenario": "S1", "status": "passed",
               "metrics": {"hitch_ms_per_s": 12.3, "p99_gap_ms": 17.1, ...},
               "detail": {"input_mode": "send", "momentum": "emulated-as-drag", ...}}
  gates.json  {"build": {"passed": true}, "checks": {"passed": true},
               "layout": {"identical": true, "rows": 480},
               "visual": {"identical": true, "differing_pixels": 0}}

A run's final document height depends on which rows its trajectory happened to
measure, so it is not compared run by run; the layout gate walks the whole
document once per arm and compares every row height instead.

Every metric is lower-is-better. The noise band is the base arm's interquartile
range: unlike max - min it does not widen as pairs are added, so a 16-pair
retest is not judged against a wider band than the 8-pair run. Simulated with
the S1 baseline's run-to-run spread (sd 4.8%), this rule adopts 1.4% of A/A
jobs and 66% / 86% of true 8% / 10% improvements. Decisions:

  adopt         either path below, with no established guard regression, the
                layout, visual and input gates passed and build and checks passed.
    by hitch    target primary metric: median paired delta <= -3% of the base
                median, |median delta| > base noise band (interquartile range of
                the base arm), and at least 7 of 8 pairs improved (14 of 16).
    by work     the same three tests on main_ms_per_frame (main-thread busy time
                per frame, run-to-run sd about 0.5%), and the primary metric's
                median paired delta is not worse. Hitch time per second varies
                about 8% run to run on S1 and S2, so a 3% cut in main-thread work
                is visible here long before it is in the hitch count.
                A guard regression is the mirror of the three tests.
  inconclusive  a median delta (hitch or work) is an improvement but a test above fails.
  reject        no improvement, or an established guard regression.
  gate_fail     missing or failed runs, a layout or visual difference, runs on
                different input paths, or a failed build or check.

Usage:
  verdict.py <job-dir | job-name> --out verdict.json
  verdict.py --markdown verdict.json        # table for the PR body
"""
import argparse
import json
import math
import os
import statistics
import sys
from pathlib import Path

PRIMARY = "hitch_ms_per_s"
WORK = "main_ms_per_frame"
TARGET_GUARDS = ["p99_gap_ms", "worst_gap_ms", "main_ms_per_frame", "rss_mb"]
SCENARIO_GUARDS = [PRIMARY, "p99_gap_ms"]
MIN_RELATIVE = 0.03
MIN_SHARE = 0.875
DEFAULT_JOBS = "~/code/docs/2026-12-02-perch-feel-loop/evidence/jobs"


class JobError(Exception):
    pass


def load_job(directory):
    directory = Path(directory)
    try:
        job = json.loads((directory / "job.json").read_text())
        runs = [json.loads(line) for line in (directory / "runs.jsonl").read_text().splitlines() if line.strip()]
    except (OSError, ValueError) as error:
        raise JobError(f"unreadable job directory: {error}")
    try:
        gates = json.loads((directory / "gates.json").read_text())
    except (OSError, ValueError):
        gates = {}
    return job, runs, gates


def finite(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def paired(runs, scenario, metric, pairs):
    """Return (base, cand) lists in pair order, or raise JobError."""
    table = {}
    for run in runs:
        if run.get("scenario") != scenario:
            continue
        key = (run.get("pair"), run.get("arm"))
        if key in table:
            raise JobError(f"duplicate run {scenario} pair={key[0]} arm={key[1]}")
        table[key] = run
    base, cand = [], []
    for index in range(pairs):
        for arm, into in (("base", base), ("cand", cand)):
            run = table.get((index, arm))
            if run is None:
                raise JobError(f"missing run {scenario} pair={index} arm={arm}")
            if run.get("status") != "passed":
                raise JobError(f"run {scenario} pair={index} arm={arm} status={run.get('status')}")
            value = (run.get("metrics") or {}).get(metric)
            if not finite(value):
                raise JobError(f"run {scenario} pair={index} arm={arm} has no finite {metric}")
            into.append(float(value))
    return base, cand


def compare(base, cand):
    deltas = [c - b for b, c in zip(base, cand)]
    base_median = statistics.median(base)
    median_delta = statistics.median(deltas)
    quartiles = statistics.quantiles(base, n=4, method="inclusive")
    band = quartiles[2] - quartiles[0]
    relative = median_delta / base_median if base_median > 0 else (0.0 if median_delta == 0 else math.copysign(math.inf, median_delta))
    return {
        "base_median": base_median,
        "cand_median": statistics.median(cand),
        "median_delta": median_delta,
        "relative_change": relative,
        "pairs": len(deltas),
        "improved_pairs": sum(1 for d in deltas if d < 0),
        "worse_pairs": sum(1 for d in deltas if d > 0),
        "band": band,
        "band_multiple": abs(median_delta) / band if band > 0 else (math.inf if median_delta else 0.0),
    }


def established(stats, direction):
    """direction -1: established improvement; +1: established regression."""
    count = stats["improved_pairs"] if direction < 0 else stats["worse_pairs"]
    return (direction * stats["relative_change"] >= MIN_RELATIVE
            and abs(stats["median_delta"]) > stats["band"]
            and count >= math.ceil(MIN_SHARE * stats["pairs"]))


def input_gate(runs, scenarios):
    """Every measured run must have reached the transcript through the same input path."""
    paths = {(((run.get("detail") or {}).get("input_mode")), ((run.get("detail") or {}).get("momentum")))
             for run in runs if run.get("scenario") in scenarios}
    return {"passed": len(paths) == 1 and None not in next(iter(paths), (None,)),
            "paths": sorted("%s/%s" % path for path in paths)}


def decide(job, runs, gates):
    target = job.get("target")
    pairs = job.get("pairs")
    if not target or not isinstance(pairs, int) or pairs < 2:
        raise JobError("job.json needs a target scenario and pairs >= 2")
    scenarios = [target] + [s for s in job.get("guards", []) if s != target]
    result = {"job": job.get("job"), "base_sha": job.get("base_sha"), "cand_sha": job.get("cand_sha"),
              "target": {"scenario": target, "metric": PRIMARY}, "pairs": pairs,
              "thresholds": {"min_relative": MIN_RELATIVE, "min_share": MIN_SHARE, "band": "interquartile range of base arm"}}

    failed = []
    for name in ("build", "checks"):
        if (gates.get(name) or {}).get("passed") is not True:
            failed.append(f"{name} did not pass")
    if (gates.get("layout") or {}).get("identical") is not True:
        failed.append("document layout differs or was not checked")
    if (gates.get("visual") or {}).get("identical") is not True:
        failed.append("visual output differs or was not checked")
    result["gates"] = {"build": gates.get("build"), "checks": gates.get("checks"),
                       "layout": gates.get("layout"), "visual": gates.get("visual")}
    try:
        path = input_gate(runs, scenarios)
        result["gates"]["input"] = path
        if not path["passed"]:
            failed.append("runs used different input paths: " + ", ".join(path["paths"]))
        primary = compare(*paired(runs, target, PRIMARY, pairs))
        work = compare(*paired(runs, target, WORK, pairs))
        guards = []
        for scenario in scenarios:
            metrics = TARGET_GUARDS if scenario == target else SCENARIO_GUARDS
            for metric in metrics:
                stats = compare(*paired(runs, scenario, metric, pairs))
                stats.update(scenario=scenario, metric=metric, regression_established=established(stats, +1))
                guards.append(stats)
    except JobError as error:
        failed.append(str(error))
        primary, work, guards = None, None, []
    result["primary"], result["work"], result["guards"] = primary, work, guards

    if failed:
        result.update(decision="gate_fail", reason="; ".join(failed))
    elif primary["base_median"] <= 0:
        result.update(decision="reject", reason=f"base arm has no hitches in {target}; it cannot show an improvement")
    elif any(g["regression_established"] for g in guards):
        worst = [f"{g['scenario']}.{g['metric']} {g['relative_change']:+.1%}" for g in guards if g["regression_established"]]
        result.update(decision="reject", reason="established guard regression: " + ", ".join(worst))
    elif established(primary, -1):
        result.update(decision="adopt", adopted_by="hitch", reason=(
            f"{target} {PRIMARY} {primary['relative_change']:+.2%}, {primary['improved_pairs']}/{pairs} pairs improved, "
            f"{primary['band_multiple']:.2f}x noise band"))
    elif established(work, -1) and primary["median_delta"] <= 0:
        result.update(decision="adopt", adopted_by="work", reason=(
            f"{target} {WORK} {work['relative_change']:+.2%}, {work['improved_pairs']}/{pairs} pairs improved, "
            f"{work['band_multiple']:.2f}x noise band; {PRIMARY} {primary['relative_change']:+.2%} (not worse)"))
    elif primary["median_delta"] < 0 or work["median_delta"] < 0:
        result.update(decision="inconclusive", reason=(
            f"{PRIMARY} {primary['relative_change']:+.2%} ({primary['improved_pairs']}/{pairs} pairs, "
            f"{primary['band_multiple']:.2f}x band), {WORK} {work['relative_change']:+.2%} ({work['improved_pairs']}/{pairs} "
            f"pairs, {work['band_multiple']:.2f}x band): neither meets all adopt tests"))
    else:
        result.update(decision="reject", reason=(
            f"no improvement: {target} {PRIMARY} {primary['relative_change']:+.2%}, {WORK} {work['relative_change']:+.2%}"))
    return result


def markdown(verdict):
    def number(value):
        return "n/a" if value is None else (f"{value:.3f}" if finite(value) else str(value))
    by = f", adopted by {verdict['adopted_by']}" if verdict.get("adopted_by") else ""
    lines = [f"**Verdict: {verdict['decision']}{by}** ({verdict['reason']})", "",
             f"Job `{verdict.get('job')}`, base `{(verdict.get('base_sha') or '')[:10]}`, "
             f"candidate `{(verdict.get('cand_sha') or '')[:10]}`, {verdict.get('pairs')} alternating pairs.", "",
             "| scenario | metric | base median | cand median | change | improved / worse | x band |",
             "| --- | --- | --- | --- | --- | --- | --- |"]
    rows = []
    if verdict.get("primary"):
        rows.append(dict(verdict["primary"], scenario=verdict["target"]["scenario"], metric=PRIMARY + " (primary)"))
    rows.extend(verdict.get("guards") or [])
    for row in rows:
        change = row["relative_change"]
        lines.append(f"| {row['scenario']} | {row['metric']} | {number(row['base_median'])} | {number(row['cand_median'])} | "
                     f"{change:+.2%} | {row['improved_pairs']} / {row['worse_pairs']} | {number(row['band_multiple'])} |")
    gates = verdict.get("gates") or {}
    lines += ["", "Gates: " + ", ".join(
        f"{name} {'pass' if (gates.get(name) or {}).get(key) is True else 'FAIL'}"
        for name, key in (("build", "passed"), ("checks", "passed"), ("layout", "identical"), ("visual", "identical"),
                          ("input", "passed")))]
    return "\n".join(lines)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("job", nargs="?", help="job directory, or a job name under $FEEL_LOOP_JOBS")
    parser.add_argument("--out", help="where to write verdict.json")
    parser.add_argument("--markdown", metavar="VERDICT", help="print a PR table for an existing verdict.json")
    args = parser.parse_args(argv)
    if args.markdown:
        print(markdown(json.loads(Path(args.markdown).read_text())))
        return 0
    if not args.job or not args.out:
        parser.error("job and --out are required")
    directory = Path(args.job)
    if not directory.is_dir():
        directory = Path(os.path.expanduser(os.environ.get("FEEL_LOOP_JOBS", DEFAULT_JOBS))) / args.job
    try:
        verdict = decide(*load_job(directory))
    except JobError as error:
        verdict = {"decision": "gate_fail", "reason": str(error), "job": args.job}
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(verdict, indent=2, sort_keys=True, allow_nan=False, default=str) + "\n")
    print(f"{verdict['decision']}: {verdict['reason']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
