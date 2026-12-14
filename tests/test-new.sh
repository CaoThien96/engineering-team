#!/usr/bin/env bash
# Tests for scripts/new-project.sh (eng-new): node, python and none, plus refusals.
set -u
here=$(cd "$(dirname "$0")" && pwd)
newp="$here/../scripts/new-project.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; : > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0; skipn=0
ok() { # description, condition-exit-code
  if [ "$2" -eq 0 ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $1"; fi
}
t() { desc=$1; shift; "$@" >/dev/null 2>&1; ok "$desc" $?; }
has() { grep -q -- "$2" "$1"; }

common() { # dir stack
  d=$tmp/$1
  t "$1: dir created" test -d "$d"
  t "$1: on main with one commit" test "$(git -C "$d" rev-parse --abbrev-ref HEAD)" = main -a "$(git -C "$d" rev-list --count HEAD)" = 1
  t "$1: tree clean after first commit" test -z "$(git -C "$d" status --porcelain)"
  for f in intent spec plan; do t "$1: docs/$f.md is a draft" has "$d/docs/$f.md" '^Status: draft'; done
  t "$1: intent.md titled with the name" has "$d/docs/intent.md" "^# Intent: $1"
  t "$1: decisions.tsv has a stage 0 row" has "$d/docs/decisions.tsv" '0-intent'
  t "$1: project.yaml greenfield + intent gate" sh -c "grep -q '^phase: greenfield' '$d/.engineering/project.yaml' && grep -q 'intent_approval: human' '$d/.engineering/project.yaml'"
  t "$1: merge gate still human" has "$d/.engineering/project.yaml" 'merge: human'
  t "$1: 6 roles for cursor and claude" test "$(find "$d/.cursor/agents" -name "eng-*.md" | wc -l)" -eq 6 -a "$(find "$d/.claude/agents" -name "eng-*.md" | wc -l)" -eq 6
  t "$1: verify stub" test -f "$d/.cursor/skills/verify-$1/SKILL.md"
  t "$1: CI workflow" has "$d/.github/workflows/eng-checks.yml" 'check.sh --ci'
  t "$1: pre-commit hook" test -x "$d/.git/hooks/pre-commit"
  t "$1: guard in cursor hooks" has "$d/.cursor/hooks.json" guard-shell.sh
  t "$1: AGENTS.md has greenfield rule" has "$d/AGENTS.md" 'phase: greenfield'
  t "$1: .env ignored" has "$d/.gitignore" '^\.env$'
  t "$1: intent is the short greenfield one" sh -c "grep -q '^## Who it is for' '$d/docs/intent.md' && grep -q '^## Top 3 features' '$d/docs/intent.md' && grep -q '^## Done means' '$d/docs/intent.md'"
  t "$1: intent fits half a page" test "$(wc -l < "$d/docs/intent.md")" -le 40
  t "$1: intent says merging its PR approves it" has "$d/docs/intent.md" 'merging it is the approval'
  t "$1: plan unit 1 is the walking skeleton" grep -q '^1\. Walking skeleton' "$d/docs/plan.md"
  t "$1: skeleton needs check.sh and the verify skill" sh -c "grep -q 'check.sh' '$d/docs/plan.md' && grep -q 'eng-create-verify-skill' '$d/docs/plan.md'"
  t "$1: prototypes log" has "$d/docs/prototypes.md" 'eng/proto-<topic>'
  t "$1: spec waits for the skeleton and prototypes" has "$d/docs/spec.md" 'Written after the walking skeleton and the prototypes'
  t "$1: CI job is the eng-checks context" grep -q '^  eng-checks:' "$d/.github/workflows/eng-checks.yml"
  t "$1: drafts are not approvable" sh -c "cd '$d' && ! python3 .engineering/hooks/guard.py approval . intent"
}

# --- none: no language assumed ---
"$newp" proj-none --stack none --dir "$tmp" >"$tmp/none.log" 2>&1; ok "none: exit 0" $?
common proj-none
d=$tmp/proj-none
t "none: no manifests or source" sh -c "! ls '$d' '$d'/src 2>/dev/null | grep -E '^(package.json|pyproject.toml|go.mod|Cargo.toml|Gemfile|pom.xml|src|app|lib)\$'"
t "none: stack unknown, test command empty" sh -c "grep -q '^stacks: unknown' '$d/.engineering/project.yaml' && grep -q '^  test: \"\"' '$d/.engineering/project.yaml'"
t "none: check.sh passes" "$d/.engineering/check.sh"
# omitting --stack behaves like none
"$newp" proj-default --dir "$tmp" >/dev/null 2>&1; ok "default stack: exit 0" $?
t "default stack: no skeleton" test ! -e "$tmp/proj-default/package.json" -a ! -e "$tmp/proj-default/pyproject.toml"

# --- node ---
if command -v node >/dev/null 2>&1; then
  "$newp" proj-node --stack node --dir "$tmp" --risk high >"$tmp/node.log" 2>&1; ok "node: exit 0" $?
  common proj-node
  d=$tmp/proj-node
  t "node: test and lint detected" sh -c "grep -q 'test: \"npm run test\"' '$d/.engineering/project.yaml' && grep -q 'lint: \"npm run lint\"' '$d/.engineering/project.yaml'"
  t "node: check.sh passes" "$d/.engineering/check.sh"
  t "node: --risk high turns on spec gate" has "$d/.engineering/project.yaml" 'spec_approval: true'
  t "node: CI has setup-node" has "$d/.github/workflows/eng-checks.yml" setup-node
else skipn=$((skipn+1)); echo "SKIP node (not installed)"; fi

# --- python ---
if command -v python3 >/dev/null 2>&1 && python3 -c 'import pytest' >/dev/null 2>&1; then
  "$newp" proj-py --stack python --dir "$tmp" >"$tmp/py.log" 2>&1; ok "python: exit 0" $?
  common proj-py
  d=$tmp/proj-py
  t "python: pytest detected" has "$d/.engineering/project.yaml" 'test: "pytest"'
  t "python: check.sh passes" "$d/.engineering/check.sh"
  t "python: CI has setup-python" has "$d/.github/workflows/eng-checks.yml" setup-python
else skipn=$((skipn+1)); echo "SKIP python (python3 with pytest not installed)"; fi

# --- refusals ---
mkdir -p "$tmp/full" && echo x > "$tmp/full/f"
"$newp" full --dir "$tmp" >/dev/null 2>&1; ok "refuses a non-empty directory" $((! $? ))
"$newp" x --stack cobol --dir "$tmp" >/dev/null 2>&1; ok "rejects unknown stack" $((! $? ))
"$newp" "Bad Name" --dir "$tmp" >/dev/null 2>&1; ok "rejects bad name" $((! $? ))
"$newp" y --dir "$tmp/missing" >/dev/null 2>&1; ok "rejects missing parent" $((! $? ))
"$newp" proj-nocommit --dir "$tmp" --no-commit >/dev/null 2>&1; ok "no-commit: exit 0" $?
t "no-commit: no commits" test "$(git -C "$tmp/proj-nocommit" rev-list --all --count)" = 0

# --- registry went to the test file, not the kit ---
t "registry written to ENG_REGISTRY" has "$ENG_REGISTRY" 'name: proj-none'
t "kit registry untouched" sh -c "! grep -q 'proj-none' '$here/../projects.yaml'"

# --prune-registry drops /tmp entries and duplicate paths, keeps the rest
# (test repos live under /tmp, so their own entries drop too; assert on /srv paths)
printf '  - name: keepme\n    path: /srv/keepme\n    stacks: unknown\n    risk_tier: medium\n    onboarded: 2026-12-14\n  - name: dup-a\n    path: /srv/proj-none\n    stacks: unknown\n    risk_tier: medium\n    onboarded: 2026-12-14\n  - name: dup-b\n    path: /srv/proj-none\n    stacks: unknown\n    risk_tier: medium\n    onboarded: 2026-12-14\n  - name: tmpjunk\n    path: /tmp/tmp.junk/proj\n    stacks: unknown\n    risk_tier: medium\n    onboarded: 2026-12-14\n' >> "$ENG_REGISTRY"
"$here/../scripts/onboard-project.sh" --prune-registry >/dev/null 2>&1; ok "prune-registry: exit 0" $?
t "prune drops /tmp entries" sh -c "! grep -q '/tmp/' '$ENG_REGISTRY'"
t "prune dedupes duplicate paths" test "$(grep -c 'path: /srv/proj-none' "$ENG_REGISTRY")" = 1
t "prune keeps non-tmp entries" has "$ENG_REGISTRY" 'name: keepme'

# --owner writes CODEOWNERS through onboarding
"$newp" proj-owner --dir "$tmp" --owner thien >/dev/null 2>&1; ok "owner: exit 0" $?
t "owner: CODEOWNERS" grep -qx '\* @thien' "$tmp/proj-owner/.github/CODEOWNERS"
echo "new-project tests: $pass passed, $failn failed, $skipn skipped"
[ $failn -eq 0 ]
