#!/usr/bin/env bash
# Run every kit self-test. Usage: tests/run-all.sh
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
rc=0
if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck "$kit"/install.sh "$kit"/scripts/*.sh "$kit"/hooks/*.sh "$kit"/evals/run.sh "$kit"/tests/*.sh; then echo "shellcheck: clean"; else rc=1; fi
else echo "shellcheck: not installed, skipped"; fi
"$here/test-guard.sh" || rc=1
"$here/test-detect.sh" || rc=1
"$here/test-new.sh" || rc=1
"$here/test-roles.sh" || rc=1
for t in bypass gates rounds runlog tokens quality scope watch autonomy approval github prose; do "$here/test-$t.sh" || rc=1; done
for j in "$kit"/hooks/*.json; do
  if command -v jq >/dev/null 2>&1; then jq -e . "$j" >/dev/null || { echo "bad json: $j"; rc=1; }; fi
done
[ $rc -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit $rc
