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
cd "$r" || exit 1
# the guard keeps agents off --reset and the state files
j() { jq -n --arg c "$1" --arg d "$r" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1; }
if j '.engineering/round.sh demo --reset'; then failn=$((failn+1)); echo "FAIL guard denies --reset"; else pass=$((pass+1)); fi
for c in '.engineering/runlog.sh add demo ROUND done --unit a' '.engineering/runlog.sh add demo REPLAN start' 'bash .engineering/runlog.sh add demo ESCALATE escalated' \
         'ENG_ROUND_SH=1 .engineering/runlog.sh add demo NOTE done' 'export ENG_ROUND_SH=1; .engineering/runlog.sh add demo NOTE done' "bash -c 'ENG_ROUND_SH=1 true'"; do
  if j "$c"; then failn=$((failn+1)); echo "FAIL guard denies: $c"; else pass=$((pass+1)); fi
done
if j '.engineering/runlog.sh add demo VERIFY ISSUES --unit a'; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard allows VERIFY ISSUES"; fi
if j '.engineering/round.sh demo'; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard allows a normal round"; fi
echo "round tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
