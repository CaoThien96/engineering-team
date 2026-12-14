#!/usr/bin/env bash
# shellcheck disable=SC1010  # "done" is a run-log status word here
# runlog.sh: append-only log, six-field briefs, resume, incidents (drop to L0), stats from logs only.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
r=$tmp/repo; mkdir -p "$r/.engineering/hooks"; git -C "$r" init -q -b main
cp "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" "$r/.engineering/"; cp "$kit/hooks/guard.py" "$r/.engineering/hooks/"
printf 'name: shop\nrisk_tier: medium\n' > "$r/.engineering/project.yaml"
sed "s|__SINCE__|2026-01-01|; s|^level: L0|level: L1|" "$kit/templates/autonomy.yaml" > "$r/.engineering/autonomy.yaml"
git -C "$r" add -A; git -C "$r" commit -qm init
cd "$r" || exit 1
L=.engineering/runlog.sh
t "add creates the log" $L add cart INTAKE done --from human --to eng-lead
t "header has run id and project" grep -q "run_id=cart-[0-9]\{8\}.*project=shop" .engineering/work/cart/run.log
t "columns line" grep -q $'^ts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote$' .engineering/work/cart/run.log
nt "unknown node refused" $L add cart DEPLOY done
nt "two-word status refused" $L add cart BUILD "all good"
nt "bad slug refused" $L add 'x/y' BUILD done
t "tabs in notes are flattened" $L add cart NOTE done --note $'a\tb'
t "note stayed one field" bash -c "[ \$(grep \$'\tNOTE\t' .engineering/work/cart/run.log | awk -F'\t' '{print NF}') -eq 9 ]"
out=$($L brief cart --node BUILD --from eng-lead --to eng-builder --input ".engineering/work/cart/plan.md" --done ".engineering/check.sh PASS" 2>&1)
for f in "PROJECT_ID: shop" "RUN_ID: cart-" "NODE: BUILD" "FROM → TO: eng-lead → eng-builder" "INPUT: .engineering/work/cart/plan.md" "DONE WHEN: .engineering/check.sh PASS"; do
  t "brief has '$f'" grep -qF "$f" <<< "$out"
done
t "brief saved as 01-BUILD.md" test -f .engineering/work/cart/briefs/01-BUILD.md
t "brief logged" grep -q $'\tBRIEF\t' .engineering/work/cart/run.log
nt "brief without --done refused" $L brief cart --node BUILD --from a --to b --input x
t "resume after BUILD points to SIMPLIFY" bash -c "$L add cart BUILD done >/dev/null && $L resume cart | grep -q 'Next: SIMPLIFY'"
t "resume after VERIFY ISSUES points to round.sh" bash -c "$L add cart VERIFY ISSUES >/dev/null && $L resume cart | grep -q 'Next: round.sh cart'"
t "resume shows the last brief" bash -c "$L resume cart | grep -q 'Last brief: .engineering/work/cart/briefs/01-BUILD.md'"
# v0.4.1 intake: BA logs INTAKE, the skip path logs INTAKE skipped
t "BA intake line is accepted" $L add dark-mode INTAKE done --from eng-ba --to eng-lead --artifact .engineering/work/dark-mode/intent.md
t "BA intake line records from and to" grep -q $'INTAKE\teng-ba\teng-lead\tdone' .engineering/work/dark-mode/run.log
t "resume after BA intake points to H1" bash -c "$L resume dark-mode | grep -q 'Next: H1: the human approves intent.md: merges the intent-only PR on GitHub (default), or eng-approve intent dark-mode'"
t "resume while the BA is still asking says wait" bash -c "$L add wip INTAKE start --from human --to eng-ba >/dev/null && $L resume wip | grep -q 'Next: INTAKE: eng-ba is still clarifying'"
t "resume after a skipped intake points to the Lead's minimal intent" bash -c "$L add small INTAKE skipped --from human --to eng-lead --note 'one-line fix' >/dev/null && $L resume small | grep -q 'Next: INTENT: eng-lead writes the minimal intent.md'"
rm -rf .engineering/work/dark-mode .engineering/work/wip .engineering/work/small
# stats: three crafted tasks, numbers must come out exactly
echo 'evidence' > ev.md
mk() { $L add "$1" INTAKE done >/dev/null; shift; for e in "$@"; do $L add "${e%%:*}" "$(cut -d: -f2 <<< "$e")" "$(cut -d: -f3 <<< "$e")" --artifact ev.md >/dev/null; done; }
rm -rf .engineering/work/cart
mk a a:VERIFY:PASS a:MERGE:auto
mk b b:VERIFY:ISSUES b:VERIFY:ISSUES b:REPLAN:start b:VERIFY:PASS b:MERGE:human
mk c c:VERIFY:ISSUES c:ESCALATE:escalated
s=$($L stats)
t "3 tasks verified" grep -q 'tasks verified: *3' <<< "$s"
t "1 first-pass PASS (33%)" grep -q 'PASS on first verify: *1 (33%)' <<< "$s"
t "3 fix rounds avg 1.0" grep -q 'fix rounds (verify ISSUES): 3 (avg 1.0 per task)' <<< "$s"
t "1 re-plan, 1 escalation" bash -c "grep -q 're-plans: *1' <<< \"\$0\" && grep -q 'escalations: *1' <<< \"\$0\"" "$s"
t "2 merged, 1 auto" grep -q 'merged: *2 (auto: 1)' <<< "$s"
t "promotion check uses L1->L2 thresholds and says stay" bash -c "grep -q 'L1 -> L2' <<< \"\$0\" && grep -q 'Stay at L1' <<< \"\$0\"" "$s"
# incident: logged in run.log and in the common dir, and the guard drops to L0
t "incident logged" $L incident a "500s on /cart after merge"
t "incident in run.log after the merge" grep -q $'\tINCIDENT\t' .engineering/work/a/run.log
t "incident in git common dir" grep -q $'\ta\t500s' .git/eng-incidents.log
t "stats count the incident" bash -c "$L stats | grep -q 'incidents after merge: *1'"
t "guard level drops to L0" bash -c "python3 .engineering/hooks/guard.py level . | grep -q '^effective: L0'"
t "guard says why" bash -c "python3 .engineering/hooks/guard.py level . | grep -q 'incident'"
# the human sets the level again: since moves past the incident
sed -i "s|^since:.*|since: 2999-01-01|" .engineering/autonomy.yaml; git commit -qam relevel
t "new since restores the configured level" bash -c "python3 .engineering/hooks/guard.py level . | grep -q '^effective: L1'"
t "stats with no logs in window" bash -c "$L stats | grep -q 'tasks verified: *0'"
# v0.5: done means runtime evidence; reverts count; morning catch-up
nt "VERIFY PASS without an evidence report is refused" $L add zz VERIFY PASS
nt "VERIFY PASS with a missing evidence file is refused" $L add zz VERIFY PASS --artifact nope.md
t "VERIFY ISSUES needs no evidence file" $L add zz VERIFY ISSUES
rm -rf .engineering/work/*
mk m1 m1:VERIFY:PASS m1:MERGE:human
mk m2 m2:VERIFY:PASS m2:MERGE:human
t "revert is logged" $L revert m1 abc1234 "broke the cart"
t "revert line in run.log" grep -q $'\tREVERT\t.*\tabc1234\tbroke the cart$' .engineering/work/m1/run.log
nt "revert without a SHA or PR is refused" $L revert m1
s=$($L stats --since 2000-01-01)
t "stats count reverts and the rate" grep -q 'reverted after merge: *1 (50% of merged)' <<< "$s"
t "promotion checks the revert rate" grep -q 'not met\] revert rate at most 5% of merged (have 50%)' <<< "$s"
t "resume after a revert points to LEARN" bash -c "$L resume m1 | grep -q 'Next: LEARN'"
t "RESTATE is a node" $L add m2 RESTATE done --artifact .engineering/work/m2/run.log
mk p p:VERIFY:PASS p:PR:done
$L add q INTAKE done --from eng-ba --to eng-lead >/dev/null
$L add e INTAKE done >/dev/null; $L add e ESCALATE escalated >/dev/null
c=$($L catchup --since 2000-01-01)
t "catch-up lists tasks that moved" grep -q '^  m1 ' <<< "$c"
t "catch-up: a PR waits for the human" grep -q 'p .*review and merge the PR' <<< "$c"
t "catch-up: an intent waits for approval" grep -q 'q .*approve the intent' <<< "$c"
t "catch-up: an escalation needs the human" grep -q 'e .*escalated' <<< "$c"
t "catch-up totals" grep -q 'Totals since: merged 2, reverted 1' <<< "$c"
t "catch-up counts commits on main" grep -q '^Commits on main since' <<< "$c"
echo "runlog tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
