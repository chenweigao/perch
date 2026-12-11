"""The check runner must never let a run that did not reach a verdict look like a pass."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

root = Path(__file__).resolve().parents[2]
RUNNER = root / "scripts/check-run-outcome.py"


class RunOutcomeChecks(unittest.TestCase):
    def run_check(self, command, receipt=None, timeout=30):
        arguments = [sys.executable, str(RUNNER), "--label", "Demo", "--timeout", str(timeout)]
        if receipt is not None:
            arguments += ["--receipt", str(receipt)]
        completed = subprocess.run(arguments + ["--", *command], capture_output=True, text=True, timeout=120)
        return completed.returncode, completed.stdout

    def test_a_clean_run_passes(self):
        code, output = self.run_check([sys.executable, "-c", "print('ok')"])
        self.assertEqual(code, 0, output)
        self.assertIn("PASS: Demo", output)

    def test_a_nonzero_exit_is_a_failure(self):
        code, output = self.run_check([sys.executable, "-c", "raise SystemExit(7)"])
        self.assertEqual(code, 1, output)
        self.assertIn("FAIL: Demo exited with status 7", output)

    def test_a_trapped_precondition_is_a_failure(self):
        code, output = self.run_check([sys.executable, "-c", "import os, signal; os.kill(os.getpid(), signal.SIGILL)"])
        self.assertEqual(code, 1, output)
        self.assertIn("SIGILL", output)

    def test_a_host_kill_is_not_a_pass_and_not_a_failure(self):
        code, output = self.run_check([sys.executable, "-c", "import os, signal; os.kill(os.getpid(), signal.SIGKILL)"])
        self.assertEqual(code, 3, output)
        self.assertIn("NOT VERIFIED", output)
        self.assertIn("SIGKILL", output)
        self.assertIn("must not be counted as passing", output)

    def test_a_shell_style_kill_status_is_not_a_pass(self):
        code, output = self.run_check([sys.executable, "-c", "raise SystemExit(137)"])
        self.assertEqual(code, 3, output)
        self.assertIn("NOT VERIFIED", output)

    def test_a_timeout_is_not_a_pass(self):
        code, output = self.run_check([sys.executable, "-c", "import time; time.sleep(30)"], timeout=0.5)
        self.assertEqual(code, 3, output)
        self.assertIn("NOT VERIFIED", output)
        self.assertIn("did not finish", output)

    def test_a_missing_binary_is_not_a_pass(self):
        code, output = self.run_check(["/nonexistent/perch-check-binary"])
        self.assertEqual(code, 3, output)
        self.assertIn("could not start", output)

    def test_a_passing_receipt_is_required_when_asked(self):
        with tempfile.TemporaryDirectory() as directory:
            receipt = Path(directory) / "result.json"
            writer = "import json, sys; json.dump({'status': 'passed'}, open(sys.argv[1], 'w'))"
            code, output = self.run_check([sys.executable, "-c", writer, str(receipt)], receipt=receipt)
            self.assertEqual(code, 0, output)
            self.assertIn("PASS: Demo", output)

    def test_a_clean_exit_without_a_receipt_is_a_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            receipt = Path(directory) / "result.json"
            code, output = self.run_check([sys.executable, "-c", "pass"], receipt=receipt)
            self.assertEqual(code, 1, output)
            self.assertIn("no readable receipt", output)

    def test_a_receipt_that_reports_failure_is_a_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            receipt = Path(directory) / "result.json"
            writer = "import json, sys; json.dump({'status': 'failed'}, open(sys.argv[1], 'w'))"
            code, output = self.run_check([sys.executable, "-c", writer, str(receipt)], receipt=receipt)
            self.assertEqual(code, 1, output)
            self.assertIn("does not report a pass", output)

    def test_an_unreadable_receipt_is_a_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            receipt = Path(directory) / "result.json"
            receipt.write_text("not json")
            code, output = self.run_check([sys.executable, "-c", "pass"], receipt=receipt)
            self.assertEqual(code, 1, output)
            self.assertIn("no readable receipt", output)

    def test_the_child_output_reaches_the_caller(self):
        completed = subprocess.run(
            [sys.executable, str(RUNNER), "--label", "Demo", "--", sys.executable, "-c", "print('child line')"],
            capture_output=True, text=True, timeout=60)
        self.assertEqual(completed.returncode, 0, completed.stdout)
        self.assertIn("child line", completed.stdout)


class ScriptWiringChecks(unittest.TestCase):
    """Both formerly killed checks must run through the classifier."""

    def test_composer_and_localization_use_the_runner(self):
        composer = (root / "scripts/check-composer.sh").read_text()
        localization = (root / "scripts/check-localization-runtime.sh").read_text()
        self.assertIn("scripts/check-run-outcome.py", composer)
        self.assertIn("scripts/check-run-outcome.py", localization)
        self.assertIn("codesign --force --sign -", localization)

    def test_no_script_uses_check_true_on_a_built_check(self):
        composer = (root / "scripts/check-composer.sh").read_text()
        self.assertNotIn("check=True", composer)


if __name__ == "__main__":
    unittest.main()
