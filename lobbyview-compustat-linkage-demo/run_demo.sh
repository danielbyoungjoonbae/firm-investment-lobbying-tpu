#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
python_bin="${PYTHON_BIN:-python3}"
stata_bin="${STATA_BIN:-stata-se}"
mkdir -p outputs

run_stata() {
    local source="$1"
    local log="${source%.do}.log"
    local stata_status=0
    "$stata_bin" -b do "$source" || stata_status=$?
    if [[ -f "$log" ]]; then
        mv "$log" "outputs/$log"
        if grep -Eq '^r\([0-9]+\);[[:space:]]*$' "outputs/$log"; then
            stata_status=1
        fi
    fi
    if (( stata_status != 0 )); then
        printf 'Stata failed on %s. See outputs/%s.\n' "$source" "$log" >&2
        return "$stata_status"
    fi
}

"$python_bin" clean_issue_text.py
run_stata combine.do
run_stata prepare_names.do
"$python_bin" exact_matching.py
"$python_bin" matching.py
run_stata concordance.do
printf '\nCrosswalk written to outputs/final_crosswalk.csv\n'
