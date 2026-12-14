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
# the guard keeps agents off --reset and the state files
j() { jq -n --arg c "$1" --arg d "$r" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1; }
if j '.engineering/round.sh demo --reset'; then failn=$((failn+1)); echo "FAIL guard denies --reset"; else pass=$((pass+1)); fi
if j '.engineering/round.sh demo'; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard allows a normal round"; fi
echo "round tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
