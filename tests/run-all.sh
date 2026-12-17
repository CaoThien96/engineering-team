#!/usr/bin/env bash
# Run every kit self-test. Usage: tests/run-all.sh
# Preflight: jq, python3 and git are required (suites build guard payloads with jq).
# Missing required tool -> exit 2 before running anything. Missing optional tools
# (shellcheck, node) are reported as SKIPPED at the end, never as ALL PASS.
# Isolation: ENG_REGISTRY and GIT_CONFIG_GLOBAL default to a temp dir here, so a
# suite that forgets to set them cannot touch the kit registry or the user gitconfig.
# After the run the kit projects.yaml hash is compared; a change is a failure.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."

missing=""
for c in jq python3 git; do
  command -v "$c" >/dev/null 2>&1 || missing="$missing $c"
done
if [ -n "$missing" ]; then
  echo "MISSING REQUIRED TOOL(S):$missing" >&2
  echo "Install them, then re-run tests/run-all.sh. Without jq the guard suites" >&2
  echo "receive empty payloads and report meaningless failures." >&2
  exit 2
fi

skipped=""
command -v shellcheck >/dev/null 2>&1 || skipped="$skipped shellcheck"
command -v node >/dev/null 2>&1 || skipped="$skipped node(test-new)"

iso=$(mktemp -d); trap 'rm -rf "$iso"' EXIT
if [ -z "${ENG_REGISTRY:-}" ]; then export ENG_REGISTRY="$iso/registry.yaml"; fi
if [ -z "${GIT_CONFIG_GLOBAL:-}" ]; then
  export GIT_CONFIG_GLOBAL="$iso/gitconfig"
  printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
fi

reg_before=""
[ -f "$kit/projects.yaml" ] && reg_before=$(cksum "$kit/projects.yaml")

rc=0
if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck "$kit"/install.sh "$kit"/scripts/*.sh "$kit"/hooks/*.sh "$kit"/evals/run.sh "$kit"/tests/*.sh; then echo "shellcheck: clean"; else rc=1; fi
else echo "shellcheck: not installed, skipped"; fi
"$here/test-guard.sh" || rc=1
"$here/test-detect.sh" || rc=1
"$here/test-new.sh" || rc=1
"$here/test-roles.sh" || rc=1
for t in bypass gates rounds ci-rounds runlog tokens quality scope watch autonomy approval github prose upgrade; do "$here/test-$t.sh" || rc=1; done
for j in "$kit"/hooks/*.json; do
  jq -e . "$j" >/dev/null || { echo "bad json: $j"; rc=1; }
done

reg_after=""
[ -f "$kit/projects.yaml" ] && reg_after=$(cksum "$kit/projects.yaml")
if [ "$reg_after" != "$reg_before" ]; then
  echo "FAIL kit projects.yaml changed during tests (a suite wrote to the real registry; set ENG_REGISTRY)"
  rc=1
fi

if [ $rc -eq 0 ] && [ -z "$skipped" ]; then echo "ALL PASS";
elif [ $rc -eq 0 ]; then echo "PASS WITH SKIPS:$skipped";
else echo "FAILURES"; fi
exit $rc
