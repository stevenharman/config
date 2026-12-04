#!/usr/bin/env bash
# Runs every test/*_test.sh; each exits non-zero on failure.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

shopt -s nullglob
tests=(test/*_test.sh)

if [[ ${#tests[@]} -eq 0 ]]; then
  echo "no shell tests"
  exit 0
fi

failed=0
for t in "${tests[@]}"; do
  if bash "$t"; then
    echo "PASS $t"
  else
    echo "FAIL $t"
    failed=1
  fi
done
exit "$failed"
