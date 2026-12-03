#!/bin/bash
# Dispatch a feel-loop job to the measurement Mac (PLAYBOOK section 4).
#
#   ab-dispatch.sh BASE CAND SCENARIO [--pairs N] [--guards "S1 ..."]   A/B job (MEASURE)
#   ab-dispatch.sh --baseline SHA [--runs N] [--scenarios "S1 S2 S3 S4 S5"]
#   ab-dispatch.sh --attribution SHA S1 [S2 ...]                       (attribution.sh uses this)
#   ab-dispatch.sh --census SHA S1 [S2 ...]                            (audit: who redraws and why)
#
# Prints two lines, "JOB <name>" and "DISPATCHED_AT <ISO time>", and records the
# request in LOOP/evidence/jobs/<name>/dispatch.json. Then poll with
# ab-status.sh <name>. The job itself (scripts/feel-loop/feel-job.py) builds
# both arms on the Mac, alternates them ABBA, one fresh process per run, and
# writes job.json, runs.jsonl and gates.json for verdict.py.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
LOOP="${FEEL_LOOP_DIR:-$HOME/code/docs/2026-12-02-perch-feel-loop}"
MAC="${FEEL_LOOP_MAC:-mac-mini}"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=15 "$MAC")
SCP=(scp -q -o BatchMode=yes -o ConnectTimeout=15)
REMOTE_URL="https://github.com/chenweigao/perch.git"
die() { echo "DISPATCH FAIL: $*" >&2; exit 1; }

kind=ab pairs=8 runs=8 guards="" scenarios="S1 S2 S3 S4 S5"
case "${1:-}" in
    --baseline) kind=baseline; base="${2:?sha}"; shift 2 ;;
    --attribution) kind=attribution; base="${2:?sha}"; shift 2; scenarios="$*"; set -- ;;
    --census) kind=census; base="${2:?sha}"; shift 2; scenarios="$*"; set -- ;;
    -*|"") die "usage: ab-dispatch.sh BASE CAND SCENARIO [--pairs N] [--guards \"S1\"]" ;;
    *) base="$1"; cand="${2:?candidate sha}"; target="${3:?scenario}"; shift 3; guards="S1" ;;
esac
while [ $# -gt 0 ]; do
    case "$1" in
        --pairs) pairs="$2"; shift 2 ;;
        --guards) guards="$2"; shift 2 ;;
        --runs) runs="$2"; shift 2 ;;
        --scenarios) scenarios="$2"; shift 2 ;;
        *) die "unknown argument $1" ;;
    esac
done

git fetch -q origin || die "git fetch origin failed"
resolve() { git rev-parse --verify --quiet "$1^{commit}" || die "unknown commit $1"; }
base="$(resolve "$base")"
# FEEL_ALLOW_ANY_BASE=1 is for Phase 0 and the weekly audit only (measuring an unmerged rig).
[ "${FEEL_ALLOW_ANY_BASE:-0}" = 1 ] || git merge-base --is-ancestor "$base" origin/main || die "base $base is not on origin/main"
if [ "$kind" = ab ]; then
    cand="$(resolve "$cand")"
    [ -n "$(git branch -r --contains "$cand" 2>/dev/null)" ] || die "candidate $cand is not pushed to origin"
    case "$target" in S1|S2|S3|S4|S5) ;; *) die "scenario must be S1..S5, got $target" ;; esac
    [[ "$pairs" =~ ^[0-9]+$ ]] && [ "$pairs" -ge 2 ] && [ "$pairs" -le 24 ] || die "pairs must be 2..24"
    guards="$(for g in $guards; do if [ "$g" != "$target" ]; then echo "$g"; fi; done | tr '\n' ' ')"
    guards="${guards% }"
fi
for s in $scenarios; do case "$s" in S1|S2|S3|S4|S5) ;; *) die "bad scenario $s" ;; esac; done

round="$(sed -n 's/^round: *\([0-9][0-9]*\).*/\1/p' "$LOOP/STATE.md" 2>/dev/null | head -1)"
stamp="$(date +%Y%m%d-%H%M%S)"
case "$kind" in
    ab) job="feel-r${round:-0}-$(echo "$target" | tr 'A-Z' 'a-z')-$stamp" ;;
    baseline) job="feel-baseline-$stamp" ;;
    attribution) job="feel-attr-$stamp" ;;
    census) job="feel-census-$stamp" ;;
esac
dispatched="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
remote_dir="feel-loop/jobs/$job"

# Pre-check on the Mac before queueing: a unique job name, and every commit fetchable
# into the loop's own clone, so the job cannot race a missing ref.
shas="$base ${cand:-}"
"${SSH[@]}" bash -s <<EOF || die "pre-check on $MAC failed (ssh, unique job name or fetch)"
set -e
test ! -e ~/Library/PerfRunner/results/$job.log && test ! -e ~/$remote_dir
test -d ~/feel-loop/repo/.git || git clone -q $REMOTE_URL ~/feel-loop/repo
cd ~/feel-loop/repo
git fetch -q $REMOTE_URL '+refs/heads/*:refs/remotes/origin/*'
for sha in $shas; do
    git cat-file -e "\$sha^{commit}" 2>/dev/null || git fetch -q $REMOTE_URL "\$sha"
    git cat-file -e "\$sha^{commit}"
done
mkdir -p ~/$remote_dir
EOF
"${SCP[@]}" "$here/feel-job.py" "$MAC:$remote_dir/feel-job.py" || die "copy feel-job.py failed"

case "$kind" in
    ab) args="ab --base $base --cand $cand --target $target --pairs $pairs${guards:+ --guards $guards}" ;;
    baseline) args="baseline --sha $base --runs $runs --scenarios $scenarios" ;;
    attribution) args="attribution --sha $base --scenarios $scenarios" ;;
    census) args="census --sha $base --scenarios $scenarios" ;;
esac
jobfile="$(mktemp)"
trap 'rm -f "$jobfile"' EXIT
cat > "$jobfile" <<EOF
#!/bin/bash
exec /usr/bin/python3 "\$HOME/$remote_dir/feel-job.py" $args --job $job --out "\$HOME/$remote_dir" --dispatched $dispatched
EOF
"${SCP[@]}" "$jobfile" "$MAC:Library/PerfRunner/jobs/.$job.tmp" || die "copy job file failed"
echo "cd ~/Library/PerfRunner/jobs && mv .$job.tmp $job.job" | "${SSH[@]}" bash -s || die "enqueue failed"

mkdir -p "$LOOP/evidence/jobs/$job"
python3 - "$LOOP/evidence/jobs/$job/dispatch.json" <<EOF
import json, sys
json.dump({"job": "$job", "kind": "$kind", "base_sha": "$base", "cand_sha": "${cand:-}", "target": "${target:-}",
           "guards": "${guards:-}".split(), "pairs": $pairs, "runs": $runs, "scenarios": "$scenarios".split(),
           "dispatched_at": "$dispatched", "mac": "$MAC"}, open(sys.argv[1], "w"), indent=2, sort_keys=True)
EOF
echo "JOB $job"
echo "DISPATCHED_AT $dispatched"
