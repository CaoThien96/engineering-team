#!/usr/bin/env bash
# round.sh: 2 fix rounds, forced re-plan (refused while plan.md is unchanged), 1 more round, ESCALATE.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; : > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
rc_is() { desc=$1 want=$2; shift 2; out=$("$@" 2>&1); got=$?; if [ "$got" = "$want" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc: exit $got, want $want: $out"; fi; }
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
r=$tmp/repo; mkdir -p "$r/.engineering/work/demo"; git -C "$r" init -q -b main
cp "$kit/scripts/round.sh" "$kit/scripts/runlog.sh" "$r/.engineering/"
printf 'name: demo\ncaps:\n  max_fix_rounds: 2\n  max_replans: 1\n  max_fix_rounds_after_replan: 1\n' > "$r/.engineering/project.yaml"
echo "1. first plan" > "$r/.engineering/work/demo/plan.md"
cd "$r" || exit 1
R=.engineering/round.sh
rc_is "round 1 ok" 0 $R demo
rc_is "round 2 ok" 0 $R demo
rc_is "round 3 forces REPLAN" 4 $R demo
t "REPLAN text names the architect" sh -c "$R demo | grep -q 'REPLAN'"
rc_is "still waiting for the re-plan" 4 $R demo
rc_is "--replanned refused while plan.md is unchanged" 5 $R demo --replanned
echo "2. new plan after attacking the premise" > .engineering/work/demo/plan.md
rc_is "--replanned accepted after the plan changed" 0 $R demo --replanned
t "status shows after_replan" sh -c "$R demo --status | grep -q 'phase after_replan, replans 1/1'"
rc_is "one round after the re-plan" 0 $R demo
rc_is "next failure escalates" 3 $R demo
rc_is "stays escalated" 3 $R demo
t "run log has REPLAN start, REPLAN done, ESCALATE" bash -c "grep -q \$'\tREPLAN\t.*\tstart\t' .engineering/work/demo/run.log && grep -q \$'\tREPLAN\t.*\tdone\t' .engineering/work/demo/run.log && grep -q \$'\tESCALATE\t' .engineering/work/demo/run.log"
rc_is "reset (human) clears" 0 $R demo --reset
rc_is "after reset round 1 again" 0 $R demo
# v0.3 state file (a bare number) still read
echo 2 > .engineering/state/old.rounds
rc_is "v0.3 count 2 then REPLAN" 4 $R old
rc_is "bad slug refused" 64 $R 'a/b'
# --- per unit counting (v0.7.2): units are independent, ROUND lines carry the unit, a per-task total cap ---
cd "$tmp" || exit 1
r2=$tmp/repo2; mkdir -p "$r2/.engineering/work/demo"; git -C "$r2" init -q -b main
cp "$kit/scripts/round.sh" "$kit/scripts/runlog.sh" "$r2/.engineering/"
printf 'name: demo\ncaps:\n  max_fix_rounds: 2\n  max_replans: 1\n  max_fix_rounds_after_replan: 1\n' > "$r2/.engineering/project.yaml"
echo "plan" > "$r2/.engineering/work/demo/plan.md"
cd "$r2" || exit 1
rc_is "unit a round 1" 0 $R demo --unit a
rc_is "unit a round 2" 0 $R demo --unit a
rc_is "unit a third call is REPLAN" 4 $R demo --unit a
rc_is "unit b is independent of a's REPLAN" 0 $R demo --unit b
rc_is "unit a still waits for its re-plan" 4 $R demo --unit a
t "state is per unit" sh -c "[ -f .engineering/state/demo.a.rounds ] && [ -f .engineering/state/demo.b.rounds ] && [ ! -f .engineering/state/demo.rounds ]"
t "status is per unit" sh -c "$R demo --unit b --status | grep -q '^demo/b: 1/2 fix rounds'"
t "ROUND line carries unit and n" bash -c "grep -q \$'\tROUND\t.*unit=a n=2' .engineering/work/demo/run.log && grep -q \$'\tROUND\t.*unit=b n=1' .engineering/work/demo/run.log"
t "one ROUND line per exit 0 (3 so far)" bash -c "[ \$(grep -c \$'\tROUND\t' .engineering/work/demo/run.log) = 3 ]"
rc_is "unit b round 2 (4th fix in total)" 0 $R demo --unit b
rc_is "5th fix in total returns ESCALATE (unit c is under its own cap)" 3 $R demo --unit c
t "total cap message names max_total_fix_rounds" sh -c "$R demo --unit c | grep -q max_total_fix_rounds"
t "refused call writes no ROUND line (4 total)" bash -c "[ \$(grep -c \$'\tROUND\t' .engineering/work/demo/run.log) = 4 ]"
rc_is "legacy slug-only call after total cap still counts as total" 3 $R demo
cd "$tmp" || exit 1
r3=$tmp/repo3; mkdir -p "$r3/.engineering/work/demo"; git -C "$r3" init -q -b main
cp "$kit/scripts/round.sh" "$kit/scripts/runlog.sh" "$r3/.engineering/"
printf 'name: demo\ncaps:\n  max_fix_rounds: 2\n  max_total_fix_rounds: 3\n' > "$r3/.engineering/project.yaml"
cd "$r3" || exit 1
rc_is "total cap key: fix 1" 0 $R demo --unit a
rc_is "total cap key: fix 2" 0 $R demo --unit b
rc_is "total cap key: fix 3" 0 $R demo --unit c
rc_is "total cap key: 4th fix escalates" 3 $R demo --unit d
rc_is "legacy slug-only call works without --unit" 0 $R demo2
t "legacy call uses the old state file" test -f .engineering/state/demo2.rounds
rc_is "--unit without an id is a usage error" 64 $R demo --unit
rc_is "bad unit id refused" 64 $R demo --unit 'a/b'
# --- v0.7.3: the Builder's separate check-failure counter (round.sh --check-fail, check.sh --unit) ---
cd "$tmp" || exit 1
mk4() { # dir max_total_check_fails: a project with a failing lint command, on branch eng/demo
  d=$1; mkdir -p "$d/.engineering/work/demo"; git -C "$d" init -q -b main
  cp "$kit/scripts/round.sh" "$kit/scripts/runlog.sh" "$kit/scripts/check.sh" "$d/.engineering/"
  printf 'name: demo\ncommands:\n  lint: "false"\n  test: "true"\ncaps:\n  max_fix_rounds: 2\n  max_replans: 1\n  max_fix_rounds_after_replan: 1\n  max_check_fail_rounds: 3\n  max_total_check_fails: %s\n' "${2:-9}" > "$d/.engineering/project.yaml"
  echo "plan 1" > "$d/.engineering/work/demo/plan.md"; printf 'state/\n' > "$d/.engineering/.gitignore"
  git -C "$d" add -A; git -C "$d" -c user.name=t -c user.email=t@t commit -qm init; git -C "$d" checkout -q -b eng/demo
}
r4=$tmp/repo4; mk4 "$r4"; cd "$r4" || exit 1
LOG=.engineering/work/demo/run.log; RL=.engineering/runlog.sh; CK=.engineering/check.sh
rc_is "check-fail 1 on unit a: exit 0 (retry allowed)" 0 $R demo --unit a --check-fail
t "CHECK line carries unit and c" bash -c "grep \$'\tCHECK\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$5==\"fail\" && \$9==\"unit=a c=1\" && \$10==\"a\")}'"
rc_is "check-fail 2 on unit a" 0 $R demo --unit a --check-fail
rc_is "check-fail 3 on unit a (the cap)" 0 $R demo --unit a --check-fail
rc_is "unit b counts separately: its 1st failure is ok" 0 $R demo --unit b --check-fail
t "unit b's CHECK line says c=1" bash -c "grep \$'\tCHECK\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$9==\"unit=b c=1\" && \$10==\"b\")}'"
t "check failures did not touch the Verifier counters" bash -c "$R demo --unit a --status | grep -q 'a: 0/2 fix rounds' && $R demo --unit a --status | grep -q 'task total 0/4'"
t "status shows the check counter" bash -c "$R demo --unit a --status | grep -q 'check failures 3/3 this attempt, task total 4/9'"
rc_is "4th failure of unit a is a REPLAN (exit 4)" 4 $R demo --unit a --check-fail
t "REPLAN start line carries unit a" bash -c "grep \$'\tREPLAN\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$5==\"start\" && \$10==\"a\")}'"
t "overflow is not a CHECK line (3 for a)" bash -c "[ \$(grep \$'\tCHECK\t' $LOG | awk -F'\t' '\$10==\"a\"' | wc -l) -eq 3 ]"
rc_is "still waiting for the re-plan (exit 4)" 4 $R demo --unit a --check-fail
rc_is "BUILD brief for a is refused while REPLAN is pending after check failures" 1 $RL brief demo --node BUILD --unit a --from eng-lead --to eng-builder --input p --done d
rc_is "unit b is unaffected by a's REPLAN" 0 $R demo --unit b --check-fail
echo "plan 2" > .engineering/work/demo/plan.md
rc_is "--replanned accepted after check-failure REPLAN" 0 $R demo --unit a --replanned
rc_is "after the re-plan the counter starts again: failure 1 ok" 0 $R demo --unit a --check-fail
rc_is "failure 2" 0 $R demo --unit a --check-fail
rc_is "failure 3" 0 $R demo --unit a --check-fail
rc_is "after the re-plan the next overflow is ESCALATE (exit 3)" 3 $R demo --unit a --check-fail
rc_is "stays escalated" 3 $R demo --unit a --check-fail
rc_is "BUILD brief for a is refused after ESCALATE from check failures" 1 $RL brief demo --node BUILD --unit a --from eng-lead --to eng-builder --input p --done d
rc_is "a human reset lets the unit start over" 0 $R demo --unit a --reset
t "reset wrote a REPLAN reset line for the unit" bash -c "grep \$'\tREPLAN\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$5==\"reset\" && \$10==\"a\")}'"
rc_is "BUILD brief for a is allowed again after the reset" 0 $RL brief demo --node BUILD --unit a --from eng-lead --to eng-builder --input p --done d
# a BUILD brief resets the counter
t "unit b has 2 failures" bash -c "$R demo --unit b --status | grep -q 'check failures 2/3 this attempt'"
rc_is "BUILD brief for unit b" 0 $RL brief demo --node BUILD --unit b --from eng-lead --to eng-builder --input p --done d
t "the BUILD brief reset unit b's counter to 0" bash -c "$R demo --unit b --status | grep -q 'check failures 0/3 this attempt'"
t "the brief file shows the check counter" grep -q 'check failures 0/3' "$(find .engineering/work/demo/briefs -name '*-BUILD.md' | sort | tail -1)"
t "the reset did not shrink the task total" bash -c "$R demo --unit b --status | grep -qE 'task total [0-9]+/9'"
rc_is "unit b: failure 1 of the new attempt" 0 $R demo --unit b --check-fail
t "numbering restarted: c=1 after the brief" bash -c "grep \$'\tCHECK\t' $LOG | tail -1 | awk -F'\t' '{exit !(\$9==\"unit=b c=1\")}'"
rc_is "round.sh --check-reset by hand is refused (64)" 64 $R demo --unit b --check-reset
rc_is "hand-written CHECK line refused (64)" 64 $RL add demo CHECK fail --unit b --note "unit=b c=1"
rows=$(wc -l < "$LOG"); $RL add demo CHECK fail --unit b >/dev/null 2>&1; t "and nothing was written" bash -c "[ \$(wc -l < $LOG) -eq $rows ]"
t "resume and state mention the check counter" bash -c "$RL resume demo | grep -q 'check failures' && $RL state demo | grep -q '^check_fails: '"
# check.sh --unit
cd "$tmp" || exit 1; r5=$tmp/repo5; mk4 "$r5"; cd "$r5" || exit 1
rc_is "check.sh --unit: lint fails, 1st failure exits 1" 1 $CK --unit u
t "check.sh --unit wrote a CHECK line with the unit and c=1" bash -c "grep \$'\tCHECK\t' $LOG | awk -F'\t' '{exit !(\$9==\"unit=u c=1\" && \$10==\"u\")}'"
rc_is "2nd failure exits 1" 1 $CK --unit u
rc_is "3rd failure exits 1" 1 $CK --unit u
rc_is "4th failure exits 4 (REPLAN)" 4 $CK --unit u
t "check.sh printed the REPLAN message" bash -c "$CK --unit u 2>&1 | grep -q '^REPLAN: demo/u'"
t "exactly 3 CHECK lines" bash -c "[ \$(grep -c \$'\tCHECK\t' $LOG) -eq 3 ]"
cd "$tmp" || exit 1; r6=$tmp/repo6; mk4 "$r6"; cd "$r6" || exit 1
rc_is "check.sh without --unit is unchanged: exit 1" 1 $CK
t "...and counts nothing" bash -c "[ ! -f $LOG ] || [ \$(grep -c \$'\tCHECK\t' $LOG) -eq 0 ]"
rc_is "check.sh --ci --unit never counts (exit 1)" 1 $CK --ci --unit u
rc_is "check.sh --secrets-only --unit never counts (exit 0)" 0 $CK --secrets-only --unit u
t "no CHECK line from --ci or --secrets-only" bash -c "[ ! -f $LOG ] || [ \$(grep -c \$'\tCHECK\t' $LOG) -eq 0 ]"
rc_is "check.sh --unit without a slug is a usage error (64)" 64 bash -c "git checkout -q main && $CK --unit u"
git checkout -q eng/demo
rc_is "check.sh --slug works off a task branch" 1 bash -c "git checkout -q main && $CK --unit u --slug demo"
git checkout -q eng/demo
cd "$tmp" || exit 1; r7=$tmp/repo7; mk4 "$r7"; cd "$r7" || exit 1
sed -i 's/lint: "false"/lint: "true"/' .engineering/project.yaml
printf 'password = "abcdefghijkl1234567"\n' > leak.txt; git add leak.txt # eng-allow-secret (test fixture)
rc_is "a failing secrets stage fails check.sh --unit (exit 1)" 1 $CK --unit u
t "...but is not a Builder failure: no CHECK line, no counter" bash -c "[ ! -f $LOG ] || [ \$(grep -c \$'\tCHECK\t' $LOG) -eq 0 ]"
t "the state file has no check count" bash -c "! [ -f .engineering/state/demo.u.rounds ] || grep -q '^checks=0' .engineering/state/demo.u.rounds"
git rm -q -f --cached leak.txt; rm leak.txt
rc_is "a passing check.sh --unit exits 0" 0 $CK --unit u
# per-task check cap
cd "$tmp" || exit 1; r8=$tmp/repo8; mk4 "$r8" 4; cd "$r8" || exit 1
for _ in 1 2 3; do $R demo --unit a --check-fail >/dev/null; done
rc_is "total check cap: 4th counted failure (unit b) is still ok" 0 $R demo --unit b --check-fail
rc_is "total check cap: the 5th over all units exits 3" 3 $R demo --unit b --check-fail
t "the total-cap message names max_total_check_fails" bash -c "$R demo --unit c --check-fail | grep -q max_total_check_fails"
t "check failures never use caps.max_total_fix_rounds" bash -c "$R demo --unit a --status | grep -q 'task total 0/4'"
cd "$r" || exit 1
# the guard keeps agents off --reset and the state files
j() { jq -n --arg c "$1" --arg d "$r" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1; }
if j '.engineering/round.sh demo --reset'; then failn=$((failn+1)); echo "FAIL guard denies --reset"; else pass=$((pass+1)); fi
for c in '.engineering/runlog.sh add demo CHECK fail --unit a' '.engineering/round.sh demo --unit a --check-reset' '.engineering/runlog.sh add demo ROUND done --unit a' '.engineering/runlog.sh add demo REPLAN start' 'bash .engineering/runlog.sh add demo ESCALATE escalated' \
         'ENG_ROUND_SH=1 .engineering/runlog.sh add demo NOTE done' 'export ENG_ROUND_SH=1; .engineering/runlog.sh add demo NOTE done' "bash -c 'ENG_ROUND_SH=1 true'"; do
  if j "$c"; then failn=$((failn+1)); echo "FAIL guard denies: $c"; else pass=$((pass+1)); fi
done
if j '.engineering/runlog.sh add demo VERIFY ISSUES --unit a'; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard allows VERIFY ISSUES"; fi
if j '.engineering/round.sh demo'; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard allows a normal round"; fi
echo "round tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
