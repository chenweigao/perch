import contextlib
import importlib.util
import io
import json
import math
from pathlib import Path
import random
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("feel_verdict", ROOT / "scripts/feel-loop/verdict.py")
VERDICT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERDICT)

METRICS = ["hitch_ms_per_s", "p99_gap_ms", "worst_gap_ms", "main_ms_per_frame", "rss_mb"]


def job_dir(root, base, cand, *, target="S1", guards=("S1",), pairs=8, gates=None, edit=None, seed=7):
    """base/cand map a metric to its centre; each run adds reproducible noise of +-1.5%."""
    rng = random.Random(seed)
    root = Path(root)
    scenarios = [target] + [s for s in guards if s != target]
    runs = []
    for pair in range(pairs):
        for arm, centres in (("base", base), ("cand", cand)):
            for scenario in scenarios:
                metrics = {name: centres.get(name, 10.0) * (1 + rng.uniform(-0.015, 0.015)) for name in METRICS}
                metrics["doc_height_settled"] = 812345.0 + rng.uniform(0, 200)
                runs.append({"pair": pair, "arm": arm, "scenario": scenario, "status": "passed", "metrics": metrics,
                             "detail": {"input_mode": "send", "momentum": "emulated-as-drag"}})
    if edit:
        edit(runs)
    (root / "job.json").write_text(json.dumps({"job": "feel-test", "base_sha": "a" * 40, "cand_sha": "b" * 40,
                                               "target": target, "guards": list(guards), "pairs": pairs}))
    (root / "runs.jsonl").write_text("\n".join(json.dumps(run) for run in runs) + "\n")
    (root / "gates.json").write_text(json.dumps(gates if gates is not None else
                                                {"build": {"passed": True}, "checks": {"passed": True},
                                                 "layout": {"identical": True, "rows": 480},
                                                 "visual": {"identical": True, "differing_pixels": 0}}))
    return root


def decide(directory):
    return VERDICT.decide(*VERDICT.load_job(directory))


class FeelVerdictTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def test_identical_arms_are_rarely_adopted(self):
        # A/A with independent run noise: the adopt rate is the false-positive rate.
        adopted = 0
        for seed in range(300):
            directory = self.root / f"aa-{seed}"
            directory.mkdir()
            centres = {"hitch_ms_per_s": 12.0}
            adopted += decide(job_dir(directory, centres, centres, seed=seed))["decision"] == "adopt"
        self.assertLessEqual(adopted, 6, f"{adopted} of 300 A/A jobs adopted")

    def test_band_does_not_widen_with_more_pairs(self):
        eight = VERDICT.compare([10, 11, 12, 13, 14, 15, 16, 17], [10] * 8)["band"]
        sixteen = VERDICT.compare([10, 11, 12, 13, 14, 15, 16, 17] * 2, [10] * 16)["band"]
        self.assertEqual(eight, sixteen)

    def test_clear_improvement_is_adopted(self):
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}))
        self.assertEqual(verdict["decision"], "adopt", verdict["reason"])
        self.assertEqual(verdict["primary"]["improved_pairs"], 8)
        self.assertLess(verdict["primary"]["relative_change"], -0.25)
        self.assertGreater(verdict["primary"]["band_multiple"], 1)

    def test_less_main_thread_work_adopts_when_hitches_are_not_worse(self):
        def flat_hitches(runs):
            for run in runs:
                run["metrics"]["hitch_ms_per_s"] = 20.0 + (run["pair"] % 4) * 0.5
        verdict = decide(job_dir(self.root, {"main_ms_per_frame": 4.2}, {"main_ms_per_frame": 3.9}, edit=flat_hitches))
        self.assertEqual(verdict["decision"], "adopt", verdict["reason"])
        self.assertEqual(verdict["adopted_by"], "work")

    def test_less_work_with_more_hitches_is_not_adopted(self):
        def worse_hitches(runs):
            for run in runs:
                run["metrics"]["hitch_ms_per_s"] = (21.0 if run["arm"] == "cand" else 20.0) + (run["pair"] % 4) * 0.5
        verdict = decide(job_dir(self.root, {"main_ms_per_frame": 4.2}, {"main_ms_per_frame": 3.9}, edit=worse_hitches))
        self.assertNotEqual(verdict["decision"], "adopt", verdict["reason"])

    def test_tail_regression_vetoes_a_better_median(self):
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0, "p99_gap_ms": 17.0},
                                 {"hitch_ms_per_s": 14.0, "p99_gap_ms": 25.0}))
        self.assertEqual(verdict["decision"], "reject")
        self.assertIn("S1.p99_gap_ms", verdict["reason"])

    def test_guard_scenario_regression_vetoes(self):
        def worse_s1(runs):
            # The target (S2) improves; the guard scenario S1 gets 40% worse.
            for run in runs:
                if run["scenario"] == "S1":
                    run["metrics"]["hitch_ms_per_s"] = (28.0 if run["arm"] == "cand" else 20.0) + run["pair"] * 0.01
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0},
                                 target="S2", guards=("S1",), edit=worse_s1))
        self.assertEqual(verdict["decision"], "reject")
        self.assertIn("S1.hitch_ms_per_s", verdict["reason"])

    def test_small_or_noisy_improvement_is_inconclusive(self):
        def two_worse(runs):
            # Six of eight pairs improve: the direction is right, the share is not enough.
            for run in runs:
                if run["arm"] == "cand" and run["pair"] in (2, 5):
                    run["metrics"]["hitch_ms_per_s"] = 21.0
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 17.0}, edit=two_worse))
        self.assertEqual(verdict["decision"], "inconclusive", verdict["reason"])
        self.assertEqual(verdict["primary"]["improved_pairs"], 6)

    def test_improvement_inside_the_noise_band_is_inconclusive(self):
        def spread(runs):
            for run in runs:
                if run["arm"] == "base":
                    run["metrics"]["hitch_ms_per_s"] = 20.0 + (run["pair"] % 4 - 1.5) * 2
                else:
                    run["metrics"]["hitch_ms_per_s"] = 20.0 + (run["pair"] % 4 - 1.5) * 2 - 1.0
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 19.0}, edit=spread))
        self.assertEqual(verdict["decision"], "inconclusive", verdict["reason"])
        self.assertLess(verdict["primary"]["band_multiple"], 1)

    def test_visual_difference_fails_the_gate(self):
        gates = {"build": {"passed": True}, "checks": {"passed": True}, "layout": {"identical": True},
                 "visual": {"identical": False, "differing_pixels": 42}}
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, gates=gates))
        self.assertEqual(verdict["decision"], "gate_fail")
        self.assertIn("visual", verdict["reason"])

    def test_missing_gates_file_fails_closed(self):
        directory = job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0})
        (directory / "gates.json").unlink()
        self.assertEqual(decide(directory)["decision"], "gate_fail")

    def test_failed_or_missing_runs_fail_the_gate(self):
        def fail_one(runs):
            runs[3]["status"] = "failed"
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, edit=fail_one))
        self.assertEqual(verdict["decision"], "gate_fail")

        other = self.root / "short"
        other.mkdir()
        verdict = decide(job_dir(other, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0},
                                 edit=lambda runs: runs.pop()))
        self.assertEqual(verdict["decision"], "gate_fail")
        self.assertIn("missing run", verdict["reason"])

    def test_non_finite_metric_fails_the_gate(self):
        def poison(runs):
            runs[0]["metrics"]["hitch_ms_per_s"] = math.nan
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, edit=poison))
        self.assertEqual(verdict["decision"], "gate_fail")

    def test_layout_difference_fails_the_gate(self):
        gates = {"build": {"passed": True}, "checks": {"passed": True}, "visual": {"identical": True},
                 "layout": {"identical": False, "differing_rows": 3}}
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, gates=gates))
        self.assertEqual(verdict["decision"], "gate_fail")
        self.assertIn("layout", verdict["reason"])

    def test_run_doc_heights_do_not_gate(self):
        # Trajectories measure different rows, so final heights vary run to run.
        def grow(runs):
            for run in runs:
                if run["arm"] == "cand":
                    run["metrics"]["doc_height_settled"] += 90
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, edit=grow))
        self.assertEqual(verdict["decision"], "adopt", verdict["reason"])

    def test_mixed_input_paths_fail_the_gate(self):
        def mix(runs):
            runs[5]["detail"]["input_mode"] = "view"
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0}, edit=mix))
        self.assertEqual(verdict["decision"], "gate_fail")
        self.assertIn("input paths", verdict["reason"])

    def test_scenario_without_hitches_cannot_be_adopted(self):
        verdict = decide(job_dir(self.root, {"hitch_ms_per_s": 0.0}, {"hitch_ms_per_s": 0.0}))
        self.assertEqual(verdict["decision"], "reject")
        self.assertIn("no hitches", verdict["reason"])

    def test_cli_writes_json_and_markdown(self):
        (self.root / "job").mkdir()
        directory = job_dir(self.root / "job", {"hitch_ms_per_s": 20.0}, {"hitch_ms_per_s": 14.0})
        out = self.root / "out" / "verdict.json"
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(VERDICT.main([str(directory), "--out", str(out)]), 0)
        verdict = json.loads(out.read_text())
        self.assertEqual(verdict["decision"], "adopt")
        table = VERDICT.markdown(verdict)
        self.assertIn("**Verdict: adopt, adopted by hitch**", table)
        self.assertIn("hitch_ms_per_s (primary)", table)
        self.assertIn("Gates: build pass, checks pass, layout pass, visual pass, input pass", table)

    def test_unreadable_job_becomes_gate_fail(self):
        out = self.root / "verdict.json"
        with contextlib.redirect_stdout(io.StringIO()):
            VERDICT.main([str(self.root / "nowhere"), "--out", str(out)])
        self.assertEqual(json.loads(out.read_text())["decision"], "gate_fail")


if __name__ == "__main__":
    unittest.main()
