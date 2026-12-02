#!/bin/bash
# Linux-side gate for a feel-loop candidate (PLAYBOOK sections 5 and 8).
# Run inside the loop worktree before committing. Compares the working tree,
# including untracked files, with the merge base of origin/main.
#   PASS: prints "GATE PASS tier_hint=A|B" and exits 0.
#   FAIL: prints "GATE FAIL: <reason>" and exits 1.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1
base_ref="${1:-origin/main}"
merge_base="$(git merge-base "$base_ref" HEAD)" || { echo "GATE FAIL: no merge base with $base_ref"; exit 1; }
fail() { echo "GATE FAIL: $*"; exit 1; }

changed="$( { git diff --name-only "$merge_base"; git ls-files --others --exclude-standard; } | sort -u | grep . )"
[ -n "$changed" ] || fail "no changes against $base_ref"

# Paths a candidate may never touch: connection and credential code, theme
# tokens, the measurement harness, fixtures, loop scripts and CI.
forbidden='^(remote/|\.github/|scripts/|Tests/(NavigationPreview|PerformancePreview|Performance|Fixtures)/|Sources/AgentWorkbench/(HostConnection|KimiConnection|NativeAgentConnection|Remote[A-Za-z]*|WorkbenchTheme)\.swift$)'
hit="$(printf '%s\n' "$changed" | grep -E "$forbidden" | head -5)"
[ -z "$hit" ] || fail "touches protected paths: $(echo $hit)"
outside="$(printf '%s\n' "$changed" | grep -vE '^(Sources/|Tests/)' | head -5)"
[ -z "$outside" ] || fail "changes outside Sources/ and Tests/: $(echo $outside)"

new_sources="$(git ls-files --others --exclude-standard -- Sources/ | head -3)"
[ -z "$new_sources" ] || fail "adds new source files (preview build lists would need edits): $(echo $new_sources)"

# FeelBench only measures what the navigation fixture compiles: WorkbenchCore and
# the AgentWorkbench files listed in scripts/build-navigation-preview.sh.
compiled="$(grep -oE 'Sources/AgentWorkbench/[A-Za-z0-9_]+\.swift' scripts/build-navigation-preview.sh | sort -u)"
unmeasured="$(printf '%s\n' "$changed" | grep '^Sources/' | grep -v '^Sources/WorkbenchCore/' | grep -vxF "$compiled" | head -5)"
[ -z "$unmeasured" ] || fail "FeelBench does not compile these files, so an A/B cannot measure them: $(echo $unmeasured)"

# Product code must not read the environment: no benchmark detection, no new switches.
if git diff "$merge_base" -- Sources/ | grep -E '^\+[^+]' | grep -qE 'processInfo\.environment|getenv\(|NAVIGATION_|WORKBENCH_BENCH|FEELBENCH|PERCH_[A-Z_]*BENCH'; then
    fail "product code reads the environment or a benchmark variable"
fi

files="$(printf '%s\n' "$changed" | grep -c '^Sources/')"
lines="$(git diff --numstat "$merge_base" -- Sources/ | awk '{s += $1 + $2} END {print s + 0}')"
[ "$files" -le 5 ] && [ "$lines" -le 300 ] || fail "Sources/ change too large: $files files, $lines lines (hard cap 5 files, 300 lines)"
tier=A
if [ "$files" -gt 3 ] || [ "$lines" -gt 120 ]; then tier=B; fi
echo "diff: $files source files, $lines changed lines in Sources/"

out=".local/feel-gates-$(date +%Y%m%d-%H%M%S)"
mkdir -p .local
python3 scripts/check-functional.py portable --output "$out" > "$out.log" 2>&1 || fail "portable checks failed (see $out.log)"
if printf '%s\n' "$changed" | grep -q '^Sources/WorkbenchCore/'; then
    export PATH="$HOME/.local/swift/6.3.3/usr/bin:$PATH"
    swift run -c debug WorkbenchChecks > "$out.workbenchchecks.log" 2>&1 || fail "WorkbenchChecks failed on Linux (see $out.workbenchchecks.log)"
fi
echo "GATE PASS tier_hint=$tier"
