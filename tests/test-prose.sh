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
# fix-round prose (v0.7.2): the Builder never counts, the Lead records ISSUES in one step per unit
t "builder.md has no line telling the Builder to run round.sh" sh -c "! grep 'round\.sh' '$kit/roles/builder.md' | grep -vi 'never'"
t "builder.md names check.sh --unit" grep -q 'check.sh --unit' "$kit/roles/builder.md"
t "builder.md says never call round.sh by hand" grep -q 'Never call .round.sh. by hand' "$kit/roles/builder.md"
t "builder.md says the Builder counter is separate" grep -q 'separate from the Verifier fix rounds' "$kit/roles/builder.md"
t "builder.md says never write CHECK or ROUND lines" grep -q 'never write CHECK, ROUND, REPLAN or ESCALATE lines' "$kit/roles/builder.md"
t "builder.md says stop with BLOCKED on REPLAN or ESCALATE" grep -q 'REPLAN or ESCALATE, stop and report BLOCKED' "$kit/roles/builder.md"
t "lead.md records ISSUES with VERIFY ISSUES --unit" grep -q 'VERIFY ISSUES --unit' "$kit/roles/lead.md"
t "verify stage records ISSUES with VERIFY ISSUES --unit" grep -q 'VERIFY ISSUES --unit' "$kit/skills/eng-orchestrate/stages/verify.md"
t "lead.md forbids counting by hand and hand-written ROUND lines" grep -q 'by hand to count and never write ROUND' "$kit/roles/lead.md"
t "lead.md and verify stage name the per-unit PASS rule (R4) and the post-PASS rule (R5)" bash -c "grep -q 'R4' '$kit/roles/lead.md' && grep -q 'R5' '$kit/roles/lead.md' && grep -q 'R4' '$kit/skills/eng-orchestrate/stages/verify.md' && grep -q 'R5' '$kit/skills/eng-orchestrate/stages/verify.md'"
t "build stage briefs BUILD with --unit and warns about --reset (R2)" bash -c "grep -q 'brief <slug> --node BUILD --unit <u>' '$kit/skills/eng-orchestrate/stages/build.md' && grep -q 'R2' '$kit/skills/eng-orchestrate/stages/build.md' && grep -q 'max_total_fix_rounds' '$kit/skills/eng-orchestrate/stages/build.md'"
t "no role or stage file uses round.sh <slug> without --unit" sh -c "! grep -rn 'round\.sh <slug>' '$kit/roles' '$kit/skills' | grep -v -- '--unit'"
t "ARCHITECTURE.md describes the three locks and re-onboard upgrade" bash -c "grep -q 'three locks' '$kit/docs/ARCHITECTURE.md' && grep -q 'Fix-round proof' '$kit/docs/ARCHITECTURE.md' && grep -q 'Re-running onboard' '$kit/docs/ARCHITECTURE.md' && grep -q 'kit-upgrade' '$kit/docs/ARCHITECTURE.md'"
t "GUARD.md lists the round log line block" grep -q 'ENG_ROUND_SH' "$kit/docs/GUARD.md"
echo "prose tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
