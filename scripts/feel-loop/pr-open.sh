#!/bin/bash
# Open the feel-loop PR for a round, or update its body (PLAYBOOK PR_OPEN).
#
#   pr-open.sh ROUND
#
# Reads LOOP/STATE.md (candidate, hypothesis, target_scenario, tier_guess,
# branch, base_sha, cand_sha, job, pr) and LOOP/evidence/round-<ROUND>/verdict.json.
# Refuses unless the verdict is adopt and cand_sha is the pushed branch head.
# Every number in the body comes from verdict.json via verdict.py --markdown.
# Prints "PR <number> <url>".
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
LOOP="${FEEL_LOOP_DIR:-$HOME/code/docs/2026-12-02-perch-feel-loop}"
round="${1:?usage: pr-open.sh ROUND}"
die() { echo "PR FAIL: $*" >&2; exit 1; }
state="$LOOP/STATE.md"
verdict="$LOOP/evidence/round-$round/verdict.json"
[ -f "$verdict" ] || die "missing $verdict"
get() { sed -n "s/^$1: *//p" "$state" | head -1; }
candidate="$(get candidate)"; hypothesis="$(get hypothesis)"; target="$(get target_scenario)"
tier="$(get tier_guess)"; branch="$(get branch)"; base="$(get base_sha)"; cand="$(get cand_sha)"
job="$(get job)"; pr="$(get pr)"
[ "$(get round)" = "$round" ] || die "STATE.md is on round $(get round), not $round"
for name in candidate hypothesis target branch base cand job; do
    [ -n "${!name}" ] && [ "${!name}" != "-" ] || die "STATE.md has no $name"
done
decision="$(python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))['decision'])" "$verdict")"
[ "$decision" = adopt ] || die "verdict is $decision, not adopt"
git fetch -q origin
[ "$(git rev-parse "origin/$branch" 2>/dev/null)" = "$cand" ] || die "origin/$branch is not cand_sha $cand"
python3 -I -c "import json,sys; v=json.load(open(sys.argv[1])); sys.exit(0 if v.get('cand_sha')==sys.argv[2] and v.get('base_sha')==sys.argv[3] else 1)" \
    "$verdict" "$cand" "$base" || die "verdict.json was measured on other commits"

subject="$(git log -1 --format=%s "$cand")"
title="[feel-loop] $subject"
body="$(mktemp)"
trap 'rm -f "$body"' EXIT
{
    echo "## Hypothesis"
    echo
    echo "$hypothesis"
    echo
    echo "Backlog item \`$candidate\`, feel-loop round $round, pre-registered target scenario $target."
    echo
    echo "## Change"
    echo
    echo '```'
    git diff --stat "$base" "$cand" -- Sources Tests
    echo '```'
    echo
    echo "## Measurement"
    echo
    echo "FeelBench on the measurement Mac: production transcript views on a 2x, 120 Hz virtual display,"
    echo "display-link-paced synthetic trackpad input, alternating A/B pairs (ABBA), one fresh process per run."
    echo
    python3 -I "$here/verdict.py" --markdown "$verdict"
    echo
    echo "Tier: $tier (feel-loop PLAYBOOK section 5). Rollback: \`git revert -m 1 <merge commit>\`."
    echo "Evidence: job \`$job\`; verdict \`evidence/round-$round/verdict.json\` in the feel-loop control repository."
    echo
    echo "Opened by the feel loop (\`scripts/feel-loop/pr-open.sh\`)."
} > "$body"

if [ -n "$pr" ] && [ "$pr" != "-" ]; then
    gh pr edit "$pr" --body-file "$body" > /dev/null || die "gh pr edit $pr failed"
    url="$(gh pr view "$pr" --json url --jq .url)"
    echo "PR $pr $url"
else
    url="$(gh pr create --base main --head "$branch" --title "$title" --body-file "$body")" || die "gh pr create failed"
    echo "PR ${url##*/} $url"
fi
