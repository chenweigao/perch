#!/bin/bash
# Standalone native visual fixture. No hosts, workspace state, or remote agents are loaded.
set -euo pipefail
cd "$(dirname "$0")/.."
# The compiled list is explicit, so a file that moved or was renamed has to fail here
# with its name, not deep inside swiftc. scripts/check-preview-sources.py covers the
# sources this list needs; this guard covers the list itself.
app_files=(
    Sources/AgentWorkbench/UILocalization.swift
    Sources/AgentWorkbench/PerchMark.swift
    Sources/AgentWorkbench/AgentMark.swift
    Sources/AgentWorkbench/AgentMarkArtwork.swift
    Sources/AgentWorkbench/WorkbenchDashboard.swift
    Sources/AgentWorkbench/WorkbenchPage.swift
    Sources/AgentWorkbench/WorkbenchTheme.swift
    Sources/AgentWorkbench/SessionStatusIndicator.swift
    Sources/AgentWorkbench/ConversationActivityBar.swift
    Sources/AgentWorkbench/PerchBusyIndicator.swift
    Sources/AgentWorkbench/ActivitySummaryController.swift
    Sources/AgentWorkbench/ActivitySummarySettings.swift
    Sources/AgentWorkbench/HostIdentityIcon.swift
    Sources/AgentWorkbench/BatchArchiveControls.swift
    Sources/AgentWorkbench/WorkbenchGlass.swift
    Sources/AgentWorkbench/ConversationReadingMemory.swift
    Sources/AgentWorkbench/WorkbenchWindowBackdrop.swift
    Sources/AgentWorkbench/WorkspaceSplitView.swift
    Sources/AgentWorkbench/WorkspaceSidebarShell.swift
    Sources/AgentWorkbench/SidebarMetrics.swift
    Tests/WorkbenchPreview/App.swift
)
missing=()
for file in "${app_files[@]}"; do
    [ -f "$file" ] || missing+=("$file")
done
if [ "${#missing[@]}" -gt 0 ]; then
    printf 'Missing preview source files:\n' >&2
    printf '  %s\n' "${missing[@]}" >&2
    exit 1
fi
build_root="${WORKBENCH_PREVIEW_BUILD_ROOT:-$PWD}"
bin_dir="$(swift build --build-system native --package-path "$build_root" -c release --show-bin-path)"
app_dir="$PWD/build/Workbench Preview.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
objects=()
# find, not ripgrep: the fixture has to build on a Mac without developer extras installed.
for target in WorkbenchCore Markdown CAtomic cmark_gfm cmark_gfm_extensions; do
    while IFS= read -r file; do if [ "$target" != WorkbenchCore ] || [ -f "Sources/WorkbenchCore/$(basename "$file" .o)" ]; then objects+=("$file"); fi; done < <(find "$bin_dir/$target.build" -type f -name '*.o' | sort)
done
swiftc -target "$(uname -m)-apple-macosx26.0" -O -swift-version 5 -parse-as-library -I "$bin_dir/Modules" \
    -I "$build_root"/.build/checkouts/swift-markdown/Sources/CAtomic/include \
    -I "$build_root"/.build/checkouts/swift-cmark/src/include -I "$build_root"/.build/checkouts/swift-cmark/extensions/include \
    "${app_files[@]}" \
    "${objects[@]}" -o "$app_dir/Contents/MacOS/WorkbenchPreview"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.agentworkbench.dashboardpreview</string>
<key>CFBundleName</key><string>Workbench Preview</string>
<key>CFBundleExecutable</key><string>WorkbenchPreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp Sources/AgentWorkbench/Resources/Perch-mark.png "$app_dir/Contents/Resources/"
cp -R Resources/Localization/*.lproj "$app_dir/Contents/Resources/"
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
