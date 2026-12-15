#!/usr/bin/env bash

failures=0

check_structure() {
    echo "=== Phase 1: Structure ==="

    local directories=("batches" "scripts" "tests/sample_batches")

    for dir in "${directories[@]}"; do
        if [[ -d "$dir" ]]; then
            echo "[PASS] Directory exists: $dir"
        else
            echo "[FAIL] Missing directory: $dir"
            ((failures++))
        fi
    done

    if [[ -f "tests/expected_output.txt" ]]; then
        echo "[PASS] Expected output exists"
    else
        echo "[FAIL] Missing tests/expected_output.txt"
        ((failures++))
    fi
}

check_scripts() {
    echo "=== Phase 2: Script Hygiene & Syntax ==="

    local scripts_found=0

    for script in scripts/*.sh; do
        [[ -f "$script" ]] || continue
        scripts_found=1

        local first_line
        first_line=$(head -n 1 "$script")

        if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
            echo "[PASS] Shebang: $script"
        else
            echo "[FAIL] Invalid shebang: $script"
            ((failures++))
        fi

        if [[ -x "$script" ]]; then
            echo "[PASS] Executable: $script"
        else
            echo "[FAIL] Not executable: $script"
            ((failures++))
        fi

        if bash -n "$script"; then
            echo "[PASS] Syntax: $script"
        else
            echo "[FAIL] Syntax error: $script"
            ((failures++))
        fi
    done

    if (( scripts_found == 0 )); then
        echo "[FAIL] No shell scripts found"
        ((failures++))
    fi
}

check_secrets() {
    echo "=== Phase 3: Secret Scan ==="

    if grep -rnE --exclude="check_ledger.sh" \
        'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/; then
        echo "[FAIL] Potential secret detected"
        ((failures++))
    else
        echo "[PASS] No secrets detected"
    fi
}

check_batches() {
    echo "=== Phase 4: CSV Schema Validation ==="

    shopt -s nullglob
    local csv_files=(batches/*.csv)

    if (( ${#csv_files[@]} == 0 )); then
        echo "[FAIL] No batch CSV files found"
        ((failures++))
        return
    fi

    for filepath in "${csv_files[@]}"; do
        if [[ ! -s "$filepath" ]]; then
            echo "[FAIL] Empty CSV: $filepath"
            ((failures++))
            continue
        fi

        local line_number=0

        while IFS=, read -r tx_id category status amount extra || [[ -n "$tx_id$category$status$amount$extra" ]]; do
            ((line_number++))

            if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
                echo "[FAIL] Invalid columns in $filepath, line $line_number"
                ((failures++))
                continue
            fi

            if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
                echo "[FAIL] Invalid status in $filepath, line $line_number"
                ((failures++))
            fi

            if [[ ! "$amount" =~ ^[0-9]+$ ]] || (( 10#$amount <= 0 )); then
                echo "[FAIL] Invalid amount in $filepath, line $line_number"
                ((failures++))
            fi

        done < "$filepath"

        echo "[INFO] Checked $filepath"
    done
}

check_functional_test() {
    echo "=== Phase 5: Functional Test ==="

    if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
        echo "[PASS] Functional test"
    else
        echo "[FAIL] Functional test"
        ((failures++))
    fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
    echo "RESULT: ALL CHECKS PASSED!"
    exit 0
else
    echo "RESULT: $failures CHECK(S) FAILED!" >&2
    exit 1
fi
