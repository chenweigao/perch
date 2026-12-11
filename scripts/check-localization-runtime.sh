#!/bin/bash
# Isolated app bundle: never reads/writes Perch's preferences or connects agents.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/.local/LocalizationChecks.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -R Resources/Localization/*.lproj "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.perch.localization-checks</string>
<key>CFBundleExecutable</key><string>LocalizationChecks</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
</dict></plist>
PLIST
swiftc -target "$(uname -m)-apple-macosx26.0" -swift-version 5 Sources/WorkbenchCore/Localization.swift Tests/LocalizationChecks/main.swift -o "$app/Contents/MacOS/LocalizationChecks"
# The bundle is launched as an app, so it needs a signature like every other launch here.
codesign --force --sign - "$app"
# LocalizationChecks traps on a failed precondition, and a host kill leaves no verdict:
# the runner keeps those apart (1 = failed, 3 = never ran) so a kill is never a pass.
python3 scripts/check-run-outcome.py --label "LocalizationChecks" --timeout 60 \
    -- "$app/Contents/MacOS/LocalizationChecks"
