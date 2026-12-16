#!/usr/bin/env bash
set -eo pipefail
export LC_ALL=C

target_dir="${1:-batches}"
maintainer_id="242008536"
high_value_limit=800

if [[ ! -d "$target_dir" ]]; then
    echo "Error: directory not found: $target_dir" >&2
    exit 1
fi
shopt -s nullglob
csv_files=("$target_dir"/*.csv)
if (( ${#csv_files[@]} == 0 )); then
    echo "Error: no CSV files in $target_dir" >&2
    exit 1
fi

total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0
declare -A cat_tx cat_approved cat_issues

for filepath in "${csv_files[@]}"; do
    if [[ ! -f "$filepath" || ! -r "$filepath" ]]; then
        echo "Error: cannot read $filepath" >&2
        exit 1
    fi
    while IFS=, read -r tx_id category status amount || [[ -n "$tx_id$category$status$amount" ]]; do
        amount=${amount%$'\r'}
        if [[ -z "$tx_id" || -z "$category" || ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ||
              ! "$amount" =~ ^[0-9]+$ || "$amount" =~ ^0+$ ]]; then
            echo "Error: invalid transaction in $filepath" >&2
            exit 1
        fi
        # Treat leading zeroes as decimal, e.g. 008 is eight dollars.
        amount=$((10#$amount))
        (( ++total_tx ))
        cat_tx["$category"]=$(( ${cat_tx["$category"]:-0} + 1 ))
        if [[ "$status" == "APPROVED" ]]; then
            (( approved_volume += amount ))
            cat_approved["$category"]=$(( ${cat_approved["$category"]:-0} + amount ))
        else
            (( ++total_issues ))
            cat_issues["$category"]=$(( ${cat_issues["$category"]:-0} + 1 ))
        fi
        # High value is independent of approval status.
        if (( amount > high_value_limit )); then
            (( ++high_value_tx ))
        fi
    done < "$filepath"
done

printf '# Payment Ledger Audit Report\n'
printf '%s\n' "-Maintainer ID: $maintainer_id" \
    "-Total Transactions: $total_tx" \
    "-Approved Volume: \$$approved_volume" \
    "-Flagged or Declined: $total_issues" \
    "-High-Value Transactions (>$high_value_limit): $high_value_tx"
printf '\n## Breakdown by Category\n'
for category in "${!cat_tx[@]}"; do
    issues=${cat_issues["$category"]:-0}
    label=CLEAR
    if (( issues > 0 )); then
        label=REVIEW
    fi
    printf -- '-%s: %d transactions ($%d approved, %d issues) [%s]\n' \
        "$category" "${cat_tx["$category"]}" "${cat_approved["$category"]:-0}" "$issues" "$label"
done | sort
CARD_NUMBER=4111-2222-3333-4444
