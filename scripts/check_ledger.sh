#!/usr/bin/env bash
# Keep going after each failure so the log shows all problems in one run.
failures=0
shopt -s nullglob

check_structure() {
    local dir file
    for dir in batches scripts tests/sample_batches; do
        if [[ ! -d "$dir" ]]; then
            echo "[FAIL] Missing directory: $dir" >&2
            (( ++failures ))
        fi
    done
    for file in tests/expected_output.txt scripts/generate_ledger.sh; do
        if [[ ! -f "$file" ]]; then
            echo "[FAIL] Missing file: $file" >&2
            (( ++failures ))
        fi
    done
}

check_scripts() {
    local script first
    for script in scripts/*.sh; do
        first=$(head -n 1 "$script")
        if [[ "$first" != '#!/usr/bin/env bash' && "$first" != '#!/bin/bash' ]]; then
            echo "[FAIL] Invalid Bash shebang: $script" >&2
            (( ++failures ))
        fi
        if [[ ! -x "$script" ]]; then
            echo "[FAIL] Not executable: $script" >&2
            (( ++failures ))
        fi
        if ! bash -n "$script"; then
            echo "[FAIL] Bash syntax error: $script" >&2
            (( ++failures ))
        fi
    done
}

check_secrets() {
    local matches code
    # Never print the matched values in public CI logs.
    matches=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/)
    code=$?
    if (( code == 0 )); then
        printf '[FAIL] Possible secret at %s\n' "$(cut -d: -f1,2 <<< "$matches")" >&2
        (( ++failures ))
    elif (( code != 1 )); then
        echo "[FAIL] Could not complete secret scan" >&2
        (( ++failures ))
    fi
}

check_batches() {
    local file row line commas tx_id category status amount extra
    local files=(batches/*.csv)
    if (( ${#files[@]} == 0 )); then
        echo "[FAIL] No production CSV files" >&2
        (( ++failures ))
    fi
    for file in "${files[@]}"; do
        if [[ ! -f "$file" || ! -s "$file" || ! -r "$file" ]]; then
            echo "[FAIL] Empty or unreadable batch: $file" >&2
            (( ++failures ))
            continue
        fi
        line=0
        while IFS= read -r row || [[ -n "$row" ]]; do
            (( ++line ))
            row=${row%$'\r'}
            # Count delimiters too: read alone misses an empty fifth field.
            commas=${row//[^,]/}
            IFS=, read -r tx_id category status amount extra <<< "$row"
            if [[ ${#commas} != 3 || -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] $file:$line expected four columns with ID and category" >&2
                (( ++failures ))
            fi
            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] $file:$line invalid status" >&2
                (( ++failures ))
            fi
            if [[ ! "$amount" =~ ^[0-9]+$ || "$amount" =~ ^0+$ ]]; then
                echo "[FAIL] $file:$line amount must be a positive integer" >&2
                (( ++failures ))
            fi
        done < "$file"
    done
}

check_functional_test() {
    local expected=tests/expected_output.txt
    if ! diff -u <(./scripts/generate_ledger.sh tests/sample_batches) "$expected"; then
        echo "[FAIL] Sample report differs from expected output" >&2
        (( ++failures ))
    fi
}

echo "[1/5] Repository structure"
check_structure
echo "[2/5] Bash scripts"
check_scripts
echo "[3/5] Secret scan"
check_secrets
echo "[4/5] CSV validation"
check_batches
echo "[5/5] Functional test"
check_functional_test

if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
fi
echo "RESULT: $failures CHECK(S) FAILED!" >&2
exit 1
