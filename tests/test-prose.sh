#!/usr/bin/env bash
# Prose budgets: instructions agents read every turn stay short. Enforceable rules belong in
# checks (/eng-prune-prose); this test fails when a prose file grows past its budget.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
for f in "$kit"/skills/*/SKILL.md; do
  n=$(wc -l < "$f"); c=$(wc -c < "$f"); s=$(basename "$(dirname "$f")")
  t "$s at most 90 lines (has $n)" test "$n" -le 90
  t "$s at most 9000 bytes (has $c)" test "$c" -le 9000
  t "$s has a description" grep -q '^description: ' "$f"
done
t "kit AGENTS.md at most 60 lines" test "$(wc -l < "$kit/AGENTS.md")" -le 60
t "project AGENTS block at most 20 lines" test "$(wc -l < "$kit/templates/AGENTS.project.md")" -le 20
t "eng-catchup skill exists" test -f "$kit/skills/eng-catchup/SKILL.md"
t "eng-prune-prose skill exists" test -f "$kit/skills/eng-prune-prose/SKILL.md"
G="$kit/docs/archive/GROK-BOT-AGENTS.md"
t "OpenBot is the primary adapter doc" test -f "$kit/docs/OPENBOT.md"
t "old Grok Bot paths are archive stubs" bash -c "grep -q 'Moved: docs/archive/GROK-BOT.md' '$kit/docs/GROK-BOT.md' && grep -q 'Moved: docs/archive/GROK-BOT-AGENTS.md' '$kit/docs/GROK-BOT-AGENTS.md' && grep -q 'Moved: docs/archive/GROK-BUILD.md' '$kit/docs/GROK-BUILD.md'"
t "AGENTS.md names OpenBot as primary" grep -q 'six OpenBot agents' "$kit/AGENTS.md"
t "README.md names OpenBot as primary" grep -q 'primary mode is OpenBot' "$kit/README.md"
blocks=$(python3 - "$G" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
bl = re.findall(r"^## Eng [^\n]*\n\n```\n(.*?)\n```", s, re.S | re.M)
print(len(bl), max(len(b) for b in bl) if bl else 0)
PY
)
t "six prompt blocks parsed (got $blocks)" test "${blocks%% *}" -eq 6
t "every prompt under 5000 chars (longest ${blocks#* })" test "${blocks#* }" -lt 5000
t "agent prompts say six-role" grep -q 'six-role' "$G"
t "no five-role wording outside the changelog" sh -c "! grep -rniE 'five[- ]role' '$kit' --exclude-dir=.git --exclude=CHANGELOG.md --exclude-dir=tests"
t "check.sh warns on a long AGENTS.md" grep -q 'max_agents_md_lines' "$kit/scripts/check.sh"
echo "prose tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
