import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("feel_job", ROOT / "scripts/feel-loop/feel-job.py")
JOB = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(JOB)


class ProductFrameTests(unittest.TestCase):
    def test_product_frames_are_kept(self):
        for name in ["ConversationTurnNavigation.update(session:turns:current:)",
                     "static ConversationTurnNavigation.Snapshot.== infix(_:_:)",
                     "ConversationDocumentView.refreshVisibleRows(source:)",
                     "@objc ReplyTextView.draw(_:)",
                     "partial apply for closure #1 in ConversationScrollObserver.ObserverView.viewDidMoveToWindow()"]:
            self.assertTrue(JOB.product_frame(name), name)

    def test_fixture_and_generic_frames_are_dropped(self):
        for name in ["main", "<deduplicated_symbol>", "@objc FeelFrameClock.tick(_:)",
                     "partial apply for closure #1 in FeelRunner.play(_:measured:)",
                     "closure #1 in NavigationRunner.fastScroll()", "static NavigationRenderMetrics.record(_:since:)",
                     "specialized static MainActor.assumeIsolated<A>(_:file:line:)",
                     "thunk for @escaping @callee_guaranteed () -> ()", "VirtualDisplayProbe.host()"]:
            self.assertFalse(JOB.product_frame(name), name)


if __name__ == "__main__":
    unittest.main()
