#!/bin/bash
# Dispatch a Time Profiler attribution job on origin/main (PLAYBOOK DISCOVER).
#
#   attribution.sh S1 [S2 ...]
#
# Prints "JOB <name>" and "DISPATCHED_AT <time>". When ab-status.sh reports
# done, the report is in LOOP/evidence/attribution-<yyyymmdd>.json: per
# scenario, main-thread CPU inside the scenario window by first-match bucket,
# the product functions with the most inclusive time, and unattributed_ms
# (samples with no product frame in the stack).
set -euo pipefail
[ $# -gt 0 ] || { echo "usage: attribution.sh S1 [S2 ...]" >&2; exit 1; }
git fetch -q origin
exec "$(dirname "$0")/ab-dispatch.sh" --attribution "$(git rev-parse origin/main)" "$@"
