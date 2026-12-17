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
t "columns line" grep -q $'^ts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit$' .engineering/work/cart/run.log
nt "unknown node refused" $L add cart DEPLOY done
nt "two-word status refused" $L add cart BUILD "all good"
nt "bad slug refused" $L add 'x/y' BUILD done
t "tabs in notes are flattened" $L add cart NOTE done --note $'a\tb'
t "note stayed one field" bash -c "[ \$(grep \$'\tNOTE\t' .engineering/work/cart/run.log | awk -F'\t' '{print NF}') -eq 10 ]"
out=$($L brief cart --node BUILD --unit main --from eng-lead --to eng-builder --input ".engineering/work/cart/plan.md" --done ".engineering/check.sh PASS" 2>&1)
for f in "PROJECT_ID: shop" "RUN_ID: cart-" "NODE: BUILD" "FROM → TO: eng-lead → eng-builder" "INPUT: .engineering/work/cart/plan.md" "DONE WHEN: .engineering/check.sh PASS"; do
  t "brief has '$f'" grep -qF "$f" <<< "$out"
done
t "brief saved as 01-BUILD.md" test -f .engineering/work/cart/briefs/01-BUILD.md
t "brief logged" grep -q $'\tBRIEF\t' .engineering/work/cart/run.log
nt "brief without --done refused" $L brief cart --node BUILD --unit main --from a --to b --input x
t "resume after BUILD points to SIMPLIFY" bash -c "$L add cart BUILD done >/dev/null && $L resume cart | grep -q 'Next: SIMPLIFY'"
t "resume after VERIFY ISSUES says BUILD again (round.sh already counted it)" bash -c "$L add cart VERIFY ISSUES >/dev/null && $L resume cart | grep -q 'Next: BUILD again for unit main .*round.sh already counted'"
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
# ROUND / REPLAN / ESCALATE lines now come only from round.sh: b's 3rd round call forces the re-plan, and c runs with
# max_fix_rounds 0 / max_replans 0 so its first ISSUES escalates.
mk b b:VERIFY:ISSUES b:VERIFY:ISSUES
.engineering/round.sh b >/dev/null
mk_tail() { for e in "$@"; do $L add "${e%%:*}" "$(cut -d: -f2 <<< "$e")" "$(cut -d: -f3 <<< "$e")" --artifact ev.md >/dev/null; done; }
mk_tail b:VERIFY:PASS b:MERGE:human
cp .engineering/project.yaml "$tmp/project.yaml.keep"
printf 'name: shop\nrisk_tier: medium\ncaps:\n  max_fix_rounds: 0\n  max_replans: 0\n' > .engineering/project.yaml
mk c c:VERIFY:ISSUES
cp "$tmp/project.yaml.keep" .engineering/project.yaml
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
t "revert line in run.log" grep -q $'\tREVERT\t.*\tabc1234\tbroke the cart\tmain$' .engineering/work/m1/run.log
nt "revert without a SHA or PR is refused" $L revert m1
s=$($L stats --since 2000-01-01)
t "stats count reverts and the rate" grep -q 'reverted after merge: *1 (50% of merged)' <<< "$s"
t "promotion checks the revert rate" grep -q 'not met\] revert rate at most 5% of merged (have 50%)' <<< "$s"
t "resume after a revert points to LEARN" bash -c "$L resume m1 | grep -q 'Next: LEARN'"
t "RESTATE is a node" $L add m2 RESTATE done --artifact .engineering/work/m2/run.log
mk p p:VERIFY:PASS p:PR:done
$L add q INTAKE done --from eng-ba --to eng-lead >/dev/null
$L add e INTAKE done >/dev/null; printf 'name: shop\nrisk_tier: medium\ncaps:\n  max_fix_rounds: 0\n  max_replans: 0\n' > .engineering/project.yaml
$L add e VERIFY ISSUES >/dev/null; cp "$tmp/project.yaml.keep" .engineering/project.yaml
c=$($L catchup --since 2000-01-01)
t "catch-up lists tasks that moved" grep -q '^  m1 ' <<< "$c"
t "catch-up: a PR waits for the human" grep -q 'p .*review and merge the PR' <<< "$c"
t "catch-up: an intent waits for approval" grep -q 'q .*approve the intent' <<< "$c"
t "catch-up: an escalation needs the human" grep -q 'e .*escalated' <<< "$c"
t "catch-up totals" grep -q 'Totals since: merged 2, reverted 1' <<< "$c"
t "catch-up counts commits on main" grep -q '^Commits on main since' <<< "$c"
# --- v0.7.2 part 2: unit column, VERIFY ISSUES runs round.sh, BUILD brief gate ---
cd "$tmp" || exit 1
r2=$tmp/repo2; mkdir -p "$r2/.engineering/work/demo"; git -C "$r2" init -q -b main
cp "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" "$r2/.engineering/"
printf 'name: demo\ncaps:\n  max_fix_rounds: 2\n  max_replans: 1\n  max_fix_rounds_after_replan: 1\n' > "$r2/.engineering/project.yaml"
echo "plan 1" > "$r2/.engineering/work/demo/plan.md"
cd "$r2" || exit 1
rc_is() { desc=$1 want=$2; shift 2; out=$("$@" 2>&1); got=$?; if [ "$got" = "$want" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc: exit $got, want $want: $out"; fi; }
B() { $L brief demo --node BUILD --from eng-lead --to eng-builder --input plan.md --done "check.sh PASS" "$@"; }
LOG=.engineering/work/demo/run.log
nrows() { grep -c "$1" "$LOG"; }
t "unit column is written" bash -c "$L add demo NOTE done --unit a && tail -1 $LOG | awk -F'\t' '{exit !(NF==10 && \$10==\"a\")}'"
t "unit defaults to main" bash -c "$L add demo NOTE done && tail -1 $LOG | awk -F'\t' '{exit !(NF==10 && \$10==\"main\")}'"
nt "bad unit id refused" $L add demo NOTE done --unit 'a/b'
# an old 9-column log stays readable and is not rewritten
mkdir -p .engineering/work/old
printf '# run-log v1\trun_id=old-20260101\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\n2026-01-01T10:00:00+0700\tBUILD\teng-builder\t\tdone\t0\tabc\t\t\n' > .engineering/work/old/run.log
cp .engineering/work/old/run.log "$tmp/old.before"
t "resume reads an old 9-column log" bash -c "$L resume old | grep -q 'Next: SIMPLIFY'"
t "resume leaves the old log untouched" cmp -s .engineering/work/old/run.log "$tmp/old.before"
t "an old log gets 10-column lines appended" bash -c "$L add old NOTE done --unit x && $L resume old | grep -q 'Task old'"
# VERIFY ISSUES is one step with round.sh
rc_is "first BUILD brief of a unit is allowed" 0 B --unit a
t "brief file shows the unit" grep -q '^Unit: a$' .engineering/work/demo/briefs/01-BUILD.md
t "brief file shows that unit's round status" grep -q 'Rounds: demo/a: 0/2' .engineering/work/demo/briefs/01-BUILD.md
t "BRIEF line records the unit" bash -c "grep \$'\tBRIEF\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$10==\"a\" && \$9==\"BUILD\")}'"
rc_is "VERIFY ISSUES 1 on unit a returns 0" 0 $L add demo VERIFY ISSUES --from eng-verifier --unit a
t "ROUND line 1 written with unit a" bash -c "grep \$'\tROUND\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$10==\"a\" && \$9==\"unit=a n=1\")}'"
rc_is "BUILD brief after ISSUES with ROUND is allowed" 0 B --unit a
rc_is "repeat BUILD brief with no VERIFY between is refused" 1 B --unit a
rc_is "VERIFY ISSUES 2 on unit a returns 0" 0 $L add demo VERIFY ISSUES --from eng-verifier --unit a
t "two ROUND lines for unit a" bash -c "[ \$(grep \$'\tROUND\t' $LOG | awk -F'\t' '\$10==\"a\"' | wc -l) -eq 2 ]"
briefs=$(find .engineering/work/demo/briefs -name '*.md' | wc -l); brows=$(nrows $'\tBRIEF\t')
rc_is "third VERIFY ISSUES on unit a returns 4 (REPLAN)" 4 $L add demo VERIFY ISSUES --from eng-verifier --unit a
t "REPLAN start line carries the unit" bash -c "grep \$'\tREPLAN\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$5==\"start\" && \$10==\"a\")}'"
rc_is "BUILD brief at REPLAN pending is refused" 1 B --unit a
t "refused brief wrote no file and no BRIEF line" bash -c "[ \$(find .engineering/work/demo/briefs -name '*.md' | wc -l) -eq $briefs ] && [ \$(grep -c \$'\tBRIEF\t' $LOG) -eq $brows ]"
rc_is "unit b brief is unaffected by unit a" 0 B --unit b
rc_is "BUILD brief without --unit is refused" 64 B
echo "plan 2: attacked the premise" > .engineering/work/demo/plan.md
rc_is "round.sh --replanned accepted" 0 .engineering/round.sh demo --unit a --replanned
t "REPLAN done line carries the unit" bash -c "grep \$'\tREPLAN\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$5==\"done\" && \$10==\"a\")}'"
rc_is "BUILD brief after REPLAN done is allowed" 0 B --unit a
rc_is "VERIFY ISSUES after the re-plan returns 0" 0 $L add demo VERIFY ISSUES --from eng-verifier --unit a
rc_is "next VERIFY ISSUES escalates (3)" 3 $L add demo VERIFY ISSUES --from eng-verifier --unit a
t "ESCALATE line carries the unit" bash -c "grep \$'\tESCALATE\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$10==\"a\")}'"
rc_is "BUILD brief at ESCALATE is refused" 1 B --unit a
rc_is "VERIFY BLOCKED does not call round.sh" 0 $L add demo VERIFY BLOCKED --from eng-verifier --unit b
t "VERIFY BLOCKED wrote no ROUND line for unit b" bash -c "[ \$(grep \$'\tROUND\t' $LOG | awk -F'\t' '\$10==\"b\"' | wc -l) -eq 0 ]"
t "resume names the unit" bash -c "$L resume demo | grep -q 'unit a'"
t "state file has the unit" bash -c "$L state demo | grep -q '^unit: '"
# a Builder check.sh failure is not a round: no VERIFY ISSUES, no ROUND
t "BUILD done adds no ROUND line" bash -c "n=\$(grep -c \$'\tROUND\t' $LOG); $L add demo BUILD done --from eng-builder --unit b >/dev/null; [ \$(grep -c \$'\tROUND\t' $LOG) -eq \$n ]"
# --- part 2b: no loopholes: unit-less ISSUES counts as main, hand-written ROUND/REPLAN/ESCALATE lines are refused ---
rows_before=$(wc -l < "$LOG")
rc_is "manual ROUND line refused (64)" 64 $L add demo ROUND done --unit z --note "unit=z n=1"
rc_is "manual REPLAN line refused (64)" 64 $L add demo REPLAN start --unit z
rc_is "manual ESCALATE line refused (64)" 64 $L add demo ESCALATE escalated --unit z
t "refused manual lines wrote nothing" bash -c "[ \$(wc -l < $LOG) -eq $rows_before ]"
t "refusal message names round.sh" bash -c "$L add demo ROUND done 2>&1 | grep -q 'written by round.sh only'"
rc_is "a forged ENG_ROUND_SH is only the guard's job: runlog accepts it from round.sh's environment" 0 env ENG_ROUND_SH=1 $L add demo NOTE done
rc_is "no-unit VERIFY ISSUES 1 returns 0 (counts unit main)" 0 $L add demo2 VERIFY ISSUES --from eng-verifier
t "no-unit ISSUES incremented main's counter" bash -c ".engineering/round.sh demo2 --status | grep -q '^demo2/main: 1/2'"
rc_is "no-unit VERIFY ISSUES 2 returns 0" 0 $L add demo2 VERIFY ISSUES --from eng-verifier
rc_is "no-unit VERIFY ISSUES 3 returns 4 (REPLAN)" 4 $L add demo2 VERIFY ISSUES --from eng-verifier
t "main has 2 ROUND lines, written by round.sh" bash -c "[ \$(grep \$'\tROUND\t' .engineering/work/demo2/run.log | awk -F'\t' '\$10==\"main\"' | wc -l) -eq 2 ]"
rc_is "BUILD brief for main refused at REPLAN pending" 1 $L brief demo2 --node BUILD --from eng-lead --to eng-builder --input plan.md --done check --unit main
mv .engineering/round.sh "$tmp/round.sh.away"; rows_before=$(wc -l < .engineering/work/demo2/run.log)
rc_is "VERIFY ISSUES without round.sh is refused (64)" 64 $L add demo2 VERIFY ISSUES --unit q
t "and nothing was logged" bash -c "[ \$(wc -l < .engineering/work/demo2/run.log) -eq $rows_before ]"
mv "$tmp/round.sh.away" .engineering/round.sh
echo "runlog tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
