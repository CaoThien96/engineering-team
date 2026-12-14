#!/usr/bin/env bash
# scope.sh (best-effort write scope per role) and check.sh's ENG_ROLE step.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
ok() { desc=$1 want=$2; shift 2; "$@" >/dev/null 2>&1; got=$?; if [ "$got" = "$want" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc (exit $got, want $want)"; fi; }
r=$tmp/repo; mkdir -p "$r/.engineering/work/pay" "$r/src"; git -C "$r" init -q -b main
cp "$kit/scripts/scope.sh" "$r/.engineering/"; echo 'name: r' > "$r/.engineering/project.yaml"; echo a > "$r/src/a.js"
git -C "$r" add -A; git -C "$r" commit -qm init; git -C "$r" checkout -qb eng/pay
base=$(git -C "$r" rev-parse HEAD)
cd "$r" || exit 1
S=".engineering/scope.sh"
reset() { git checkout -q -- . 2>/dev/null; git clean -qfd -e .engineering/scope.sh >/dev/null; git reset -q --hard "$base"; mkdir -p .engineering/work/pay; }
echo i > .engineering/work/pay/intent.md
ok "lead may write intent.md" 0 $S lead --base "$base" --slug pay
ok "architect may not write intent.md" 1 $S architect --base "$base"
reset; echo s > .engineering/work/pay/spec.md; echo l > .engineering/work/pay/simplify.md
ok "architect may write spec.md and simplify.md" 0 $S architect --base "$base"
echo b >> src/a.js
ok "architect may not touch source" 1 $S architect --base "$base"
ok "builder may not write spec.md" 1 $S builder --base "$base"
reset; echo b >> src/a.js; git commit -qam code
ok "builder committed source: in scope" 0 $S builder --base "$base" --slug pay
ok "verifier changed nothing? no: a commit happened" 1 $S verifier --base "$base"
ok "verifier with no changes since its base" 0 $S verifier --base HEAD
echo y > .engineering/project.yaml
ok "builder may not touch project.yaml" 1 $S builder --base "$base"
reset; mkdir -p .engineering/work/other; echo x > .engineering/work/other/notes.md
ok "builder limited to its slug" 1 $S builder --base "$base" --slug pay
reset; echo p > .engineering/work/pay/pr.md
ok "release-ops may write pr.md" 0 $S release-ops --base "$base"
echo x >> src/a.js
ok "release-ops may not touch source" 1 $S release-ops --base "$base"
reset
# --- BA (v0.4.1): writes only the intent file; Lead's intent write is the skip path ---
reset; echo i > .engineering/work/pay/intent.md
ok "ba may write intent.md" 0 $S ba --base "$base" --slug pay
reset; mkdir -p docs; echo i > docs/intent.md
ok "ba may write docs/intent.md (greenfield)" 0 $S ba --base "$base" --slug pay
reset; echo i > .engineering/work/pay/intent.md; git add -A >/dev/null; git commit -qm "intent" >/dev/null
ok "ba committed intent.md: in scope" 0 $S ba --base "$base" --slug pay
reset; printf 'ts\n' > .engineering/work/pay/run.log; echo i > .engineering/work/pay/intent.md
ok "ba may add run-log lines (via runlog.sh)" 0 $S ba --base "$base" --slug pay
for f in spec.md plan.md simplify.md decisions.tsv pr.md watch.md intent-draft.md briefs/01-DESIGN.md; do
  reset; mkdir -p ".engineering/work/pay/$(dirname "$f")"; echo x > ".engineering/work/pay/$f"
  ok "ba may not write $f" 1 $S ba --base "$base" --slug pay
done
reset; echo b >> src/a.js
ok "ba may not touch source" 1 $S ba --base "$base" --slug pay
reset; echo i > .engineering/work/pay/intent.md; echo y > .engineering/project.yaml
ok "ba may not touch project.yaml even with an intent" 1 $S ba --base "$base" --slug pay
reset; echo y > .engineering/autonomy.yaml
ok "ba may not touch autonomy.yaml" 1 $S ba --base "$base" --slug pay
reset; mkdir -p .engineering/work/other; echo i > .engineering/work/other/intent.md
ok "ba limited to its slug" 1 $S ba --base "$base" --slug pay
reset; echo r > README.md
ok "ba may not touch README.md" 1 $S ba --base "$base" --slug pay
reset
ok "ba with no changes passes" 0 $S ba --base "$base" --slug pay
# Lead: skip path (no BA line in the run log) may write the minimal intent, nothing else of the BA/Architect's
reset; echo i > .engineering/work/pay/intent.md
ok "lead skip path: may write intent.md" 0 $S lead --base "$base" --slug pay
printf '# run-log v1\nts\tnode\tfrom\tto\tstatus\n2026-12-03T00:00:00+0700\tINTAKE\thuman\teng-lead\tdone\n' > .engineering/work/pay/run.log
ok "lead skip path: INTAKE from human is not a BA run" 0 $S lead --base "$base" --slug pay
printf '2026-12-03T00:00:01+0700\tINTAKE\teng-lead\thuman\tskipped\n' >> .engineering/work/pay/run.log
ok "lead skip path: INTAKE skipped keeps the skip path" 0 $S lead --base "$base" --slug pay
echo s > .engineering/work/pay/spec.md
ok "lead may not write spec.md" 1 $S lead --base "$base" --slug pay
reset; echo b >> src/a.js
ok "lead may not touch source" 1 $S lead --base "$base" --slug pay
reset; echo p > .engineering/work/pay/plan.md; mkdir -p .engineering/work/pay/briefs; echo b > .engineering/work/pay/briefs/01-BUILD.md
ok "lead may write plan.md and briefs" 0 $S lead --base "$base" --slug pay
# Lead after the BA ran: the intent must be the human-approved one
ba_log() { printf '# run-log v1\nts\tnode\tfrom\tto\tstatus\n2026-12-03T00:00:00+0700\tINTAKE\teng-ba\teng-lead\tdone\n' > .engineering/work/pay/run.log; }
sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
appr() { mkdir -p .git/eng-approvals; printf 'kind: intent\nsha256: %s\n' "$(sha "$2")" > ".git/eng-approvals/$1"; }
reset; ba_log; echo i > .engineering/work/pay/intent.md
ok "lead after BA: unapproved intent.md is out of scope" 1 $S lead --base "$base" --slug pay
appr pay.intent .engineering/work/pay/intent.md
ok "lead after BA: intent.md matching the human's approval is in scope" 0 $S lead --base "$base" --slug pay
echo more >> .engineering/work/pay/intent.md
ok "lead after BA: intent.md edited after approval is out of scope" 1 $S lead --base "$base" --slug pay
reset; ba_log; echo p > .engineering/work/pay/plan.md
ok "lead after BA: still may write plan.md and the run log" 0 $S lead --base "$base" --slug pay
reset; ba_log; mkdir -p docs; echo i > docs/intent.md
ok "lead after BA: unapproved docs/intent.md is out of scope" 1 $S lead --base "$base" --slug pay
appr project.intent docs/intent.md
ok "lead after BA: approved docs/intent.md is in scope" 0 $S lead --base "$base" --slug pay
rm -rf .git/eng-approvals
reset
ok "unknown role" 64 $S tester
ok "unknown base" 64 $S builder --base nope
out=$($S architect --base "$base" 2>&1; echo x > src/new.js; $S architect --base "$base" 2>&1)
if grep -q 'src/new.js' <<< "$out"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL untracked files are counted"; fi
echo "scope tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
