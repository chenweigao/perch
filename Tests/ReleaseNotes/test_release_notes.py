import importlib.util
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('check_release_notes', root / 'scripts/check-release-notes.py')
check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check)

GOOD = """# Perch v1.2.3

一句话。

## 下载与升级

- 从本页下载 `Perch-1.2.3-*.zip`，解压后替换应用。
- 应用为 ad-hoc 签名，未经过 Apple 公证。
"""


class StructuralChecks(unittest.TestCase):
    def test_complete_notes_pass(self):
        self.assertEqual(check.structural_problems('1.2.3', GOOD), [])

    def test_title_must_name_the_version(self):
        problems = check.structural_problems('1.2.3', GOOD.replace('# Perch v1.2.3', '# Perch v1.2.4'))
        self.assertEqual(len(problems), 1)
        self.assertIn('# Perch v1.2.3', problems[0])

    def test_download_line_must_name_the_artifact(self):
        problems = check.structural_problems('1.2.3', GOOD.replace('Perch-1.2.3-*.zip', 'Perch-*.zip'))
        self.assertEqual(len(problems), 1)
        self.assertIn('Perch-1.2.3-*.zip', problems[0])

    def test_notes_must_say_the_build_is_ad_hoc_signed(self):
        problems = check.structural_problems('1.2.3', GOOD.replace('ad-hoc', '正式'))
        self.assertEqual(len(problems), 1)
        self.assertIn('ad-hoc', problems[0])


class BridgeChangeChecks(unittest.TestCase):
    """A protocol bump since the previous tag has to reach the reader."""

    def setUp(self):
        self.original = check.service_version
        check.service_version = lambda revision: 18 if revision is None else 15

    def tearDown(self):
        check.service_version = self.original

    def test_silent_protocol_bump_fails(self):
        problems = check.bridge_problems('99.0.0', GOOD)
        self.assertEqual(len(problems), 1)
        self.assertIn('15', problems[0])
        self.assertIn('18', problems[0])

    def test_mentioning_the_bridge_passes(self):
        self.assertEqual(check.bridge_problems('99.0.0', GOOD + '\n桥接协议升级到 18。\n'), [])


class RepositoryChecks(unittest.TestCase):
    def test_shipped_notes_match_their_versions(self):
        tagged = {name for _, name in check.tags()}
        for path in sorted(check.NOTES.glob('v*.md')):
            self.assertEqual(check.note_problems(path, tagged), [], path.name)


if __name__ == '__main__':
    unittest.main()
