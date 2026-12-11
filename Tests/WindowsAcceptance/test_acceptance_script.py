"""The Windows acceptance script must never let a README step go undriven.

`windows/scripts/acceptance.py` walks the manual steps of `windows/README.md`. The
README gained a history-paging step after the script was written, and the script
kept walking its own nine steps: a record could read as a full pass without paging
ever having been asked about. These tests pin the agreement in both directions.
"""
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

root = Path(__file__).resolve().parents[2]
SCRIPT = root / "windows" / "scripts" / "acceptance.py"
README = root / "windows" / "README.md"


def load_script():
    spec = importlib.util.spec_from_file_location("windows_acceptance", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class StepAgreementChecks(unittest.TestCase):
    def setUp(self):
        self.module = load_script()
        self.readme = README.read_text(encoding="utf-8")
        self.titles = [title for title, _ in self.module.STEPS]

    def render(self, titles):
        return "\n".join(f"{number}. **{title}.** instruction" for number, title in enumerate(titles, 1))

    def test_the_readme_numbers_every_step_the_script_drives(self):
        listed = self.module.readme_steps(self.readme)
        self.assertEqual([number for number, _ in listed], list(range(1, len(self.titles) + 1)))
        self.assertEqual([title for _, title in listed], self.titles)

    def test_the_shipped_readme_and_script_agree(self):
        numbers, problems = self.module.step_check(self.readme)
        self.assertEqual(problems, [])
        self.assertEqual(sorted(numbers), sorted(self.titles))
        self.assertEqual(numbers["Send"], 6, "the record must carry the README's own step number")

    def test_a_readme_step_the_script_does_not_drive_is_reported(self):
        _, problems = self.module.step_check(self.render(self.titles + ["Brand new"]))
        self.assertTrue(any("Brand new" in problem for problem in problems), problems)

    def test_a_step_the_readme_dropped_is_reported(self):
        _, problems = self.module.step_check(self.render([t for t in self.titles if t != "Send"]))
        self.assertTrue(problems)

    def test_a_reordered_readme_is_reported(self):
        swapped = list(self.titles)
        swapped[0], swapped[1] = swapped[1], swapped[0]
        _, problems = self.module.step_check(self.render(swapped))
        self.assertTrue(problems)

    def test_a_duplicated_step_is_reported(self):
        _, problems = self.module.step_check(self.render(self.titles + [self.titles[0]]))
        self.assertTrue(problems)

    def test_an_unnumbered_step_is_not_counted(self):
        _, problems = self.module.step_check(self.render(self.titles) + "\n- **Send.** not a step\n")
        self.assertEqual(problems, [])


class RunChecks(unittest.TestCase):
    def setUp(self):
        self.module = load_script()
        self.readme = README.read_text(encoding="utf-8")
        self.titles = [title for title, _ in self.module.STEPS]

    def run_main(self, readme_text, record):
        readme = record.parent / "README.md"
        readme.write_text(readme_text, encoding="utf-8")
        argv = ["acceptance.py", "--non-interactive", "--record", str(record)]
        with mock.patch.object(self.module, "README", readme), \
                mock.patch.object(sys, "argv", argv), \
                mock.patch.object(self.module.platform, "system", return_value="Linux"):
            return self.module.main()

    def test_a_readme_step_the_script_does_not_drive_stops_the_run(self):
        with tempfile.TemporaryDirectory() as work:
            record = Path(work) / "record.md"
            code = self.run_main(self.readme + "\n11. **Brand new.** instruction\n", record)
            self.assertEqual(code, 2)
            self.assertFalse(record.exists(), "no record may be written for a run that never started")

    def test_a_non_interactive_run_records_every_step_as_unverified(self):
        with tempfile.TemporaryDirectory() as work:
            record = Path(work) / "record.md"
            code = self.run_main(self.readme, record)
            self.assertEqual(code, 3, "an unverified step is never a pass")
            text = record.read_text(encoding="utf-8")
            for title in self.titles:
                self.assertIn(f"| {title} | unverified |", text)
            self.assertIn("| 5 | Page backwards | unverified |", text)
            self.assertIn("| 6 | Send | unverified |", text)
            self.assertIn("| P1 | Protocol constants | pass |", text)
            self.assertIn("unverified is not a pass", text)

    def test_the_record_carries_the_readme_numbers_for_every_step(self):
        with tempfile.TemporaryDirectory() as work:
            record = Path(work) / "record.md"
            self.run_main(self.readme, record)
            numbers = {title: number for number, title in self.module.readme_steps(self.readme)}
            text = record.read_text(encoding="utf-8")
            for title in self.titles:
                self.assertIn(f"| {numbers[title]} | {title} |", text)


if __name__ == "__main__":
    unittest.main()
