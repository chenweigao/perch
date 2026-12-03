#!/bin/bash
# Report a feel-loop job's state; once it has finished, fetch its results into
# LOOP/evidence/jobs/<job>/ (attribution and census reports also to LOOP/evidence/<kind>-<date>.json).
#
#   ab-status.sh JOB
#
# Prints exactly one line:
#   queued | running <step> | done | failed: <reason>
# Exit status: 0 done, 3 queued or running, 1 failed or unknown.
set -uo pipefail
LOOP="${FEEL_LOOP_DIR:-$HOME/code/docs/2026-12-02-perch-feel-loop}"
MAC="${FEEL_LOOP_MAC:-mac-mini}"
# Remote scripts run under bash -s: the Mac's login shell is zsh, whose
# unmatched globs abort a command.
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=15 "$MAC" bash -s)
job="${1:?usage: ab-status.sh JOB}"
[[ "$job" =~ ^feel-[a-z0-9-]+$ ]] || { echo "failed: bad job name $job"; exit 1; }

state="$("${SSH[@]}" 2>/dev/null <<EOF
j=~/feel-loop/jobs/$job
if [ -e ~/Library/PerfRunner/results/$job.done ]; then
    if [ -e "\$j/status.json" ]; then echo finished; else echo finished-no-status; fi
elif [ -e "\$j/status.json" ]; then echo running
elif [ -e ~/Library/PerfRunner/jobs/$job.job ]; then echo queued
else echo unknown; fi
EOF
)" || { echo "failed: ssh to $MAC failed"; exit 1; }

field() { python3 -I -c "import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ''))" "$1" "$2" 2>/dev/null; }

case "$state" in
    queued) echo "queued"; exit 3 ;;
    running)
        step="$(echo "cat ~/feel-loop/jobs/$job/status.json" | "${SSH[@]}" 2>/dev/null | python3 -I -c "import json,sys; s=json.load(sys.stdin); print(' '.join(str(s[k]) for k in ('state','pair','arm','scenario') if k in s))" 2>/dev/null)"
        echo "running ${step:-?}"; exit 3 ;;
    finished|finished-no-status) ;;
    *) echo "failed: no such job on $MAC"; exit 1 ;;
esac

out="$LOOP/evidence/jobs/$job"
mkdir -p "$out"
# Small files only: per-run directories, app copies, traces and screenshots stay on the Mac.
"${SSH[@]}" <<EOF | tar xzf - -C "$out" 2>/dev/null
cd ~/feel-loop/jobs/$job 2>/dev/null || exit 0
shopt -s nullglob
for f in build-*.log workbench-checks.log; do [ -e "\$f" ] && tail -n 120 "\$f" > "\$f.tail"; done
tail -n 3 ~/Library/PerfRunner/results/$job.log > runner.tail 2>/dev/null
files=()
for f in job.json runs.jsonl gates.json status.json job.log attribution.json census.json build.json layout.json runner.tail *.log.tail; do
    [ -e "\$f" ] && files+=("\$f")
done
tar czf - "\${files[@]}"
EOF

if [ "$state" = finished-no-status ] || [ ! -e "$out/status.json" ]; then
    echo "failed: job ended without a status (see $out/runner.tail)"; exit 1
fi
result="$(field "$out/status.json" state)"
for report in attribution census; do
    [ -e "$out/$report.json" ] || continue
    dest="$LOOP/evidence/$report-$(date +%Y%m%d).json"; n=2
    while [ -e "$dest" ] && ! cmp -s "$dest" "$out/$report.json"; do
        dest="$LOOP/evidence/$report-$(date +%Y%m%d)-$n.json"; n=$((n + 1))
    done
    cp "$out/$report.json" "$dest"
done
if [ "$result" = done ]; then echo "done"; exit 0; fi
echo "failed: $(field "$out/status.json" error)"
exit 1
