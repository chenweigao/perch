#!/bin/bash
# Isolated click-response and scroll fixture. Own bundle ID and results directory;
# it never launches Perch, reads saved hosts or contacts a remote agent.
set -euo pipefail
cd "$(dirname "$0")/.."
app_dir="$PWD/build/Navigation Preview.app"
# This fixture links SwiftPM object files directly. Use the native layout;
# Xcode 27 defaults to Swift Build, whose Products directory has no .build objects.
bin_dir="$(swift build --build-system native -c release --show-bin-path)"
if [ "${PERCH_REUSE_PREBUILT:-0}" != "1" ] || [ ! -e "$bin_dir/Modules/WorkbenchCore.swiftmodule" ] || [ ! -e "$bin_dir/Modules/SwiftMath.swiftmodule" ] || [ ! -d "$bin_dir/WorkbenchCore.build" ] || [ ! -d "$bin_dir/SwiftMath.build" ]; then
    swift build --build-system native -c release --target WorkbenchCore
    swift build --build-system native -c release --target SwiftMath
    bin_dir="$(swift build --build-system native -c release --show-bin-path)"
fi
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
scripts/prepare-highlight.sh "$app_dir/Contents/Resources"
app_files=(
    Sources/AgentWorkbench/WorkbenchTheme.swift
    Sources/AgentWorkbench/ToolActivityView.swift Sources/AgentWorkbench/EditStepRow.swift Sources/AgentWorkbench/ReplyProcessStyle.swift
     Sources/AgentWorkbench/ConversationPresentationEnvironment.swift Sources/AgentWorkbench/ConversationTranscriptView.swift Sources/AgentWorkbench/ConversationReadingMemory.swift Sources/AgentWorkbench/ConversationActions.swift Sources/AgentWorkbench/ConversationBookmarksStore.swift Sources/AgentWorkbench/ImagePreviewPanel.swift Sources/AgentWorkbench/ActivitySummarySettings.swift Sources/AgentWorkbench/ActivitySummaryController.swift
    Sources/AgentWorkbench/ConversationScrollControls.swift
    Sources/AgentWorkbench/CodeHighlighting.swift Sources/AgentWorkbench/ReplyMarkdownView.swift Sources/AgentWorkbench/ReplySelection.swift
    Sources/AgentWorkbench/ReplyMathView.swift Sources/AgentWorkbench/ReplyMermaid.swift Sources/AgentWorkbench/PerfDiagnostics.swift
    Sources/AgentWorkbench/ReplyAlertBlock.swift
    Sources/AgentWorkbench/NativeAssistantBlocks.swift
    Sources/AgentWorkbench/KimiAttachmentView.swift
    Sources/AgentWorkbench/ConversationActivityBar.swift Sources/AgentWorkbench/PerchBusyIndicator.swift
    Sources/AgentWorkbench/UILocalization.swift
    Sources/AgentWorkbench/WorkbenchGlass.swift

    Sources/AgentWorkbench/MessageComposer.swift
    Sources/AgentWorkbench/ComposerCitation.swift
    Sources/AgentWorkbench/AttachmentImageDecoder.swift
)
includes=( -I "$bin_dir/Modules" -I .build/checkouts/swift-markdown/Sources/CAtomic/include
           -I .build/checkouts/swift-cmark/src/include -I .build/checkouts/swift-cmark/extensions/include )
objects=()
for target in WorkbenchCore Markdown CAtomic cmark_gfm cmark_gfm_extensions SwiftMath; do
    while IFS= read -r file; do objects+=("$file"); done < <(find "$bin_dir/$target.build" -type f -name '*.o' | sort)
done
time swiftc -j "$(sysctl -n hw.ncpu 2>/dev/null || echo 4)" -target "$(uname -m)-apple-macosx26.0" -O -swift-version 5 -D TRANSCRIPT_CHECKS -parse-as-library "${includes[@]}" \
    "${app_files[@]}" Tests/PerformancePreview/Workload.swift \
    Tests/NavigationPreview/ToolCardExperiment.swift Tests/NavigationPreview/History.swift Tests/NavigationPreview/ParagraphExperiment.swift Tests/NavigationPreview/JointInteraction.swift Tests/NavigationPreview/DisclosureAnimationProbe.swift Tests/NavigationPreview/VirtualDisplayProbe.swift Tests/NavigationPreview/FeelHistory.swift Tests/NavigationPreview/FeelCensus.swift Tests/NavigationPreview/FeelBench.swift Tests/NavigationPreview/App.swift \
    "${objects[@]}" -o "$app_dir/Contents/MacOS/NavigationPreview"
cp -R "$bin_dir/SwiftMath_SwiftMath.bundle" "$app_dir/Contents/Resources/"
commit="$(git rev-parse HEAD)"
cat > "$app_dir/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.agentworkbench.navigationqa</string>
<key>CFBundleName</key><string>Navigation Preview</string>
<key>CFBundleExecutable</key><string>NavigationPreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>PerchSourceCommit</key><string>$commit</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
python3 - "$app_dir/Contents/Resources/build.json" "${app_files[@]}" <<'PYMETA'
import hashlib, json, pathlib, subprocess, sys

def digest(paths):
    result = hashlib.sha256()
    for path in sorted(paths):
        result.update(str(path).encode()); result.update(path.read_bytes())
    return result.hexdigest()

sources = [pathlib.Path(p) for p in sys.argv[2:]] + list(pathlib.Path('Sources/WorkbenchCore').glob('*.swift'))
fixtures = list(pathlib.Path('Tests/NavigationPreview').glob('*.swift')) + [pathlib.Path('Tests/PerformancePreview/Workload.swift')]
pathlib.Path(sys.argv[1]).write_text(json.dumps({
    'source_commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
    'source_sha256': digest(sources), 'fixture_sha256': digest(fixtures),
    'package_resolved_sha256': digest([pathlib.Path('Package.resolved')]),
    'compiler': subprocess.check_output(['swift', '--version'], text=True).strip(),
}, indent=2))
PYMETA
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
