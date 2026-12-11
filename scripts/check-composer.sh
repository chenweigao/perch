#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local
work="$(mktemp -d "$PWD/.local/composer-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT
swiftc -j "$(sysctl -n hw.ncpu 2>/dev/null || echo 4)" -target "$(uname -m)-apple-macosx26.0" -swift-version 5 Sources/AgentWorkbench/MessageComposer.swift Sources/AgentWorkbench/ComposerCitation.swift Sources/AgentWorkbench/WorkbenchTheme.swift Sources/AgentWorkbench/ComposerRecall.swift Sources/AgentWorkbench/AttachmentImageDecoder.swift Tests/ComposerChecks/main.swift -o "$work/compiled"
# Match the isolated app launch used by the host lifecycle checks.
# Require both normal process exit and the receipt written after all assertions.
app="$work/ComposerChecks.app"
mkdir -p "$app/Contents/MacOS"
cp "$work/compiled" "$app/Contents/MacOS/ComposerChecks"
python3 - "$app" <<'PY'
from pathlib import Path
import plistlib
import sys
import uuid
app = Path(sys.argv[1])
(app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
    'CFBundleIdentifier': 'dev.perch.composerchecks.' + uuid.uuid4().hex,
    'CFBundleName': 'Composer Checks', 'CFBundleExecutable': 'ComposerChecks',
    'CFBundlePackageType': 'APPL', 'LSUIElement': True,
}))
PY
codesign --force --sign - "$app"
# A host that kills the binary must not read as a pass: the runner separates a real
# failure (1) from a run that never reached a verdict (3).
COMPOSER_CHECK_RESULT="$work/result.json" python3 scripts/check-run-outcome.py \
    --label "ComposerChecks" --receipt "$work/result.json" --timeout 30 \
    -- "$app/Contents/MacOS/ComposerChecks"
