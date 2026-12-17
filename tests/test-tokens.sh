#!/usr/bin/env bash
# Token economy: stage-by-stage skill loading, capped briefs, verify-on-diff briefs, YAML state,
# budgets counted by script, model tiers per role.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }

# stage-by-stage loading
O="$kit/skills/eng-orchestrate"
for s in intake design build verify release greenfield; do
  t "stage file $s.md exists" test -s "$O/stages/$s.md"
  t "index points to stages/$s.md" grep -qF "stages/$s.md" "$O/SKILL.md"
done
t "index is short (at most 5000 bytes)" test "$(wc -c < "$O/SKILL.md")" -le 5000
t "index says read one stage file at a time" grep -q 'read one file at a time' "$O/SKILL.md"
t "lead reads only the current stage file" grep -q 'only the stage file' "$kit/roles/lead.md"

# model tiers
"$kit/scripts/gen-agents.sh" claude "$tmp/k" && "$kit/scripts/gen-agents.sh" cursor "$tmp/c"
t "claude ba is fast (haiku)" grep -q '^model: haiku' "$tmp/k/eng-ba.md"
t "claude lead is fast (haiku)" grep -q '^model: haiku' "$tmp/k/eng-lead.md"
t "claude builder is medium (sonnet)" grep -q '^model: sonnet' "$tmp/k/eng-builder.md"
t "claude architect is strong (opus)" grep -q '^model: opus' "$tmp/k/eng-architect.md"
t "claude verifier is strong (opus)" grep -q '^model: opus' "$tmp/k/eng-verifier.md"
t "cursor ba uses the fast model" grep -q '^model: fast' "$tmp/c/eng-ba.md"
t "cursor verifier inherits" grep -q '^model: inherit' "$tmp/c/eng-verifier.md"
t "model_tier is not leaked into generated files" sh -c "! grep -rq model_tier '$tmp/k' '$tmp/c'"

# repo with scripts
r=$tmp/repo; mkdir -p "$r/.engineering/hooks"; git -C "$r" init -q -b main
for s in runlog round budget; do cp "$kit/scripts/$s.sh" "$r/.engineering/"; done
cp "$kit/hooks/guard.py" "$r/.engineering/hooks/"
printf 'name: shop\nrisk_tier: medium\ncaps:\n  max_brief_chars: 1200\nbudgets:\n  build_tokens: 1000\n  total_tokens: 5000\n' > "$r/.engineering/project.yaml"
echo a > "$r/a.txt"; git -C "$r" add -A; git -C "$r" commit -qm init
git -C "$r" checkout -qb eng/cart; echo b > "$r/b.txt"; echo c > "$r/a.txt"; git -C "$r" add -A; git -C "$r" commit -qm change
cd "$r" || exit 1
L=.engineering/runlog.sh B=.engineering/budget.sh

# YAML state
$L add cart BUILD 'done' --from eng-builder --to eng-lead >/dev/null
Y=.engineering/state/cart.yaml
t "add writes state yaml" test -f "$Y"
t "state has node and status" sh -c "grep -q '^node: BUILD' $Y && grep -q '^status: done' $Y"
t "state names the next step" grep -q '^next: "SIMPLIFY' "$Y"
t "state names the stage file" grep -q '^stage_file: ".cursor/skills/eng-orchestrate/stages/build.md"' "$Y"
t "state has run id and round" sh -c "grep -q '^run_id: cart-' $Y && grep -q '^round: 0' $Y"
t "runlog.sh state prints it" sh -c "$L state cart | grep -q '^slug: cart'"
t "resume names the stage file" sh -c "$L resume cart | grep -q 'Stage file: .cursor/skills/eng-orchestrate/stages/build.md'"
$L add cart VERIFY ISSUES >/dev/null
t "after VERIFY ISSUES the stage is verify" grep -q 'stages/verify.md' "$Y"

# brief cap and the verify package (a BUILD brief after VERIFY ISSUES needs the round counted first)
.engineering/round.sh cart >/dev/null
t "short brief accepted" $L brief cart --node BUILD --unit main --from eng-lead --to eng-builder --input "plan.md" --done "check.sh PASS"
long=$(head -c 1500 /dev/zero | tr '\0' x)
nb=$(find .engineering/work/cart/briefs -name '*.md' | wc -l)
nt "brief over max_brief_chars refused" $L brief cart --node BUILD --unit main --from eng-lead --to eng-builder --input "plan.md" --done "ok" --note "$long"
t "refused brief left no file" test "$(find .engineering/work/cart/briefs -name '*.md' | wc -l)" -eq "$nb"
t "refused brief was not logged" bash -c "[ \$(grep -c \$'\tBRIEF\t' .engineering/work/cart/run.log) -eq $nb ]"
git update-ref refs/remotes/origin/main main
v=$($L brief cart --node VERIFY --from eng-lead --to eng-verifier --input "verify skill" --done "verify-report.md" 2>&1)
t "verify brief lists changed files" sh -c "printf '%s' \"\$0\" | grep -q 'Changed files (2)' && printf '%s' \"\$0\" | grep -q '  b.txt'" "$v"
t "verify brief has the diff command" grep -q 'Diff: git diff [0-9a-f]*\.\.\.' <<< "$v"
t "verify brief says run checks yourself" grep -q 'Run them yourself' <<< "$v"

# budgets
t "spend within budget exits 0" $B cart spend BUILD 600 --by eng-builder
t "spend is reflected in state" grep -q '^tokens_spent: 600' "$Y"
$B cart spend BUILD 500 --by eng-builder >/dev/null 2>&1; rc=$?
t "stage over budget exits 6 (got $rc)" test "$rc" -eq 6
t "over budget is logged" grep -q $'\tBUDGET\t.*\tover\t' .engineering/work/cart/run.log
t "status lists stage and total" sh -c "$B cart --status | grep -q 'build *1100 / 1000' && $B cart --status | grep -q 'total *1100 / 5000'"
$B cart spend VERIFY 4000 >/dev/null 2>&1; rc=$?
t "task total over budget exits 6 (got $rc)" test "$rc" -eq 6
nt "unknown stage refused" $B cart spend DEPLOY 10
nt "non-numeric tokens refused" $B cart spend BUILD lots
t "guard blocks an agent resetting a budget" sh -c "python3 .engineering/hooks/guard.py check-command '$r' '.engineering/budget.sh cart --reset' | grep -qi deny"
cd "$kit" || exit 1

# onboarding installs the pieces
o=$tmp/proj; mkdir -p "$o"; git -C "$o" init -q -b main; echo x > "$o/README.md"; git -C "$o" add -A; git -C "$o" commit -qm init
"$kit/scripts/onboard-project.sh" "$o" --no-git-hook >/dev/null 2>&1
t "onboard installs budget.sh" test -x "$o/.engineering/budget.sh"
t "onboard installs orchestrate stages" test -f "$o/.cursor/skills/eng-orchestrate/stages/verify.md"
t "project.yaml has budgets" grep -q '^  total_tokens: ' "$o/.engineering/project.yaml"
t "project.yaml has max_brief_chars" grep -q '^  max_brief_chars: 2000' "$o/.engineering/project.yaml"
t "project.yaml has model tiers" sh -c "grep -q '^  ba: fast' '$o/.engineering/project.yaml' && grep -q '^  verifier: strong' '$o/.engineering/project.yaml'"

echo "token tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
