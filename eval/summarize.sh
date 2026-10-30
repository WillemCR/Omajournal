#!/usr/bin/env bash
# Verify every run and print one comparison table. Usage: eval/summarize.sh [names...]
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT/eval/runs" || exit 1
names=("$@"); (( ${#names[@]} )) || names=( $(ls -d */ | tr -d / | grep -v '^dryrun$') )
for n in "${names[@]}"; do "$ROOT/eval/verify.sh" "$n" > "$n/verify.txt" 2>&1; done
{
  echo "agent | exit | min | objective | review agent | setup | docs | custom | errors | confidence | overall"
  echo "--- | --- | --- | --- | --- | --- | --- | --- | --- | --- | ---"
  for n in "${names[@]}"; do
    jq -r '[.agent, (.meta.exit // "?"), ((.meta.seconds // 0) / 60 | round), "\(.pass)/\(.total)", (.review_agent // "-"),
            (.ratings.setup_ease // "-"), (.ratings.docs_clarity // "-"), (.ratings.customization_ease // "-"),
            (.ratings.error_messages // "-"), (.ratings.confidence_all_done // "-"), (.ratings.overall // "-")] | join(" | ")' "$n/verify.json"
  done
} | column -t -s'|'
echo
for n in "${names[@]}"; do
  fails=$(jq -r '.checks[] | select(.pass|not) | .name' "$n/verify.json" | paste -sd';' -)
  [[ -n "$fails" ]] && echo "$n failed: $fails"
done
exit 0
