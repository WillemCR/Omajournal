#!/usr/bin/env bash
# Runs the whole suite. Usage: tests/run.sh [--trace]
cd "$(dirname "$0")" || exit 1
rm -rf .tmp; mkdir -p .tmp
rc=0
bash ./unit.sh || rc=1
bash ./integration.sh || rc=1
bash ./manifest.sh || rc=1
[[ "${1:-}" == "--trace" ]] && { bash ./trace-writes.sh || rc=1; }
rm -rf .tmp
exit $rc
