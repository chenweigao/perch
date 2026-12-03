import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("census_summary", ROOT / "scripts/feel-loop/census-summary.py")
SUMMARY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SUMMARY)


class ReadableClassNameTests(unittest.TestCase):
    def test_hosting_views_reported_by_kvo_subclasses(self):
        name = "NSKVONotifying__TtGC7SwiftUI13NSHostingViewV17NavigationPreviewP10$102a9f1d822NativeAssistantActions_"
        self.assertEqual(SUMMARY.readable(name), "NSHostingView<NativeAssistantActions>")

    def test_plain_objc_and_swift_names_pass_through(self):
        for name in ["ReplyTextView", "ContentLayer", "NSHostingView<HostedConversationEntry>"]:
            self.assertEqual(SUMMARY.readable(name), name)


if __name__ == "__main__":
    unittest.main()
