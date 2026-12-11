#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-composer-toolbar-preview.sh
output="$PWD/.local/composer-toolbar-checks"
mkdir -p "$output"
for agent in kimi omp dsh codex qoder qoderintl claude; do
    result="$output/$agent.json"
    rm -f "$result" "$output/$agent.log" "$output/$agent-error.log"
    open -n -W --env COMPOSER_TOOLBAR_CHECKS=1 --env "COMPOSER_PREVIEW_AGENT=$agent" \
        --env "COMPOSER_TOOLBAR_RESULT=$result" --stdout "$output/$agent.log" \
        --stderr "$output/$agent-error.log" "build/Composer Toolbar Preview.app"
    python3 - "$result" <<'PY'
import json
import sys
from pathlib import Path
result = json.loads(Path(sys.argv[1]).read_text())
print(result)
assert result['status'] == 'passed', result
PY
done

result="$output/claude-new-task.json"
rm -f "$result" "$output/claude-new-task.log" "$output/claude-new-task-error.log"
open -n -W --env COMPOSER_TOOLBAR_CHECKS=1 --env COMPOSER_PREVIEW_AGENT=claude \
    --env COMPOSER_PREVIEW_NEW_TASK=1 --env "COMPOSER_TOOLBAR_RESULT=$result" \
    --stdout "$output/claude-new-task.log" --stderr "$output/claude-new-task-error.log" \
    "build/Composer Toolbar Preview.app"
python3 - "$result" <<'PY'
import json
import sys
from pathlib import Path
result = json.loads(Path(sys.argv[1]).read_text())
print(result)
assert result['status'] == 'passed', result
PY

# No native agent is read-only any more; this run keeps the picker's unavailable state covered.
result="$output/unavailable.json"
rm -f "$result" "$output/unavailable.log" "$output/unavailable-error.log"
open -n -W --env COMPOSER_TOOLBAR_CHECKS=1 --env COMPOSER_PREVIEW_AGENT=claude \
    --env COMPOSER_PREVIEW_UNAVAILABLE=1 --env "COMPOSER_TOOLBAR_RESULT=$result" \
    --stdout "$output/unavailable.log" --stderr "$output/unavailable-error.log" \
    "build/Composer Toolbar Preview.app"
python3 - "$result" <<'PY'
import json
import sys
from pathlib import Path
result = json.loads(Path(sys.argv[1]).read_text())
print(result)
assert result['status'] == 'passed', result
PY
