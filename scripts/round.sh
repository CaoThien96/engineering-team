#!/usr/bin/env bash
# Count fix rounds for a task, force one re-plan, then escalate. A script counts, not the model.
# Usage: .engineering/round.sh <task-slug> [--unit <id>]              a Verifier ISSUES came back and you want to retry
#        .engineering/round.sh <task-slug> [--unit <id>] --replanned  the architect wrote a new plan.md after REPLAN
#        .engineering/round.sh <task-slug> [--unit <id>] --status     print the state
#        .engineering/round.sh <task-slug> [--unit <id>] --reset      human only (the guard blocks agents)
#        .engineering/round.sh <task-slug> [--unit <id>] --check-fail the Builder's counter: check.sh --unit calls this when lint, typecheck, test or build fails
#                              (separate from the Verifier-ISSUES counter; cap caps.max_check_fail_rounds, default 3 per BUILD attempt, and
#                              caps.max_total_check_fails, default 9 per task). Under the cap: CHECK line, exit 0. The next failure behaves
#                              like a fix-round overflow: REPLAN (exit 4, shares the replan budget) or ESCALATE (exit 3).
#        --check-reset        internal: runlog.sh brief --node BUILD calls it (ENG_ROUND_SH=1) so each BUILD attempt starts at 0
# Counting is per unit: state file .engineering/state/<slug>.<unit>.rounds. Without --unit the unit is
# `main` and the legacy file .engineering/state/<slug>.rounds is used (bare-number v0.3 files still read).
# Flow per unit: rounds 1..max_fix_rounds are fixes. One more failure prints REPLAN (exit 4): stop patching,
# eng-architect attacks the premise and rewrites plan.md, then `--replanned` (refused, exit 5, while
# plan.md is unchanged). After the re-plan, max_fix_rounds_after_replan more fixes; the next failure
# prints ESCALATE (exit 3) and the unit goes to the human. Exit 0 = go ahead and retry.
# REPLAN/ESCALATE phase, replan count and plan hash are PER UNIT: one unit's REPLAN does not block another unit.
# Per-task total cap: caps.max_total_fix_rounds (default 4) successful fixes summed over all units of the
# slug; the fix that would exceed it returns ESCALATE (exit 3) even if its unit is under its own cap.
# Every exit 0 (fix allowed) appends one ROUND line to the run log (note: unit=<id> n=<n>).
# `--reset` without --unit clears every unit of the slug (human only).
set -u
usage="usage: round.sh <task-slug> [--unit <id>] [--replanned|--status|--reset|--check-fail]"
task=${1:?$usage}
shift
case "$task" in *[!A-Za-z0-9._-]*) echo "round.sh: task slug may use letters, digits, . _ - only" >&2; exit 64;; esac
unit="" action=""
while [ $# -gt 0 ]; do
  case $1 in
    --unit) [ $# -ge 2 ] || { echo "$usage" >&2; exit 64; }; unit=$2; shift 2 ;;
    --replanned|--status|--reset|--check-fail|--check-reset) [ -z "$action" ] || { echo "$usage" >&2; exit 64; }; action=$1; shift ;;
    *) echo "$usage" >&2; exit 64 ;;
  esac
done
[ "$unit" = main ] && unit=""   # `main` is the default unit: same state file as a call without --unit
case "$unit" in *[!A-Za-z0-9_-]*) echo "round.sh: unit id may use letters, digits, _ - only" >&2; exit 64;; esac
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cfg="$root/.engineering/project.yaml"
state="$root/.engineering/state"
mkdir -p "$state"
if [ -n "$unit" ]; then f="$state/$task.$unit.rounds"; else f="$state/$task.rounds"; fi
ulabel=${unit:-main}
cap() { v=$(sed -n "s/^  $1: *\([0-9][0-9]*\).*/\1/p" "$cfg" 2>/dev/null | head -1); echo "${v:-$2}"; }
max=$(cap max_fix_rounds 2)
max_after=$(cap max_fix_rounds_after_replan 1)
max_replans=$(cap max_replans 1)
max_total=$(cap max_total_fix_rounds 4)
max_check=$(cap max_check_fail_rounds 3)
max_total_check=$(cap max_total_check_fails 9)

# per-unit state: phase, n (fixes in the current phase), total (all fixes, survives a re-plan), replans, plan_sha
phase=build n=0 total=0 replans=0 plan_sha=none checks=0 checks_total=0
kv_of() { v=$(sed -n "s/^$2=\([A-Za-z0-9_]*\)$/\1/p" "$1" | head -1); echo "${v:-$3}"; }
if [ -f "$f" ]; then
  if grep -q '^[0-9][0-9]*$' "$f"; then n=$(cat "$f"); total=$n          # v0.3 state file: a bare count
  else
    phase=$(kv_of "$f" phase build); n=$(kv_of "$f" n 0); total=$(kv_of "$f" total "$n")
    replans=$(kv_of "$f" replans 0); plan_sha=$(kv_of "$f" plan_sha none)
    checks=$(kv_of "$f" checks 0); checks_total=$(kv_of "$f" checks_total 0)
  fi
fi
save() { printf 'phase=%s\nn=%s\ntotal=%s\nreplans=%s\nplan_sha=%s\nchecks=%s\nchecks_total=%s\n' "$phase" "$n" "$total" "$replans" "$plan_sha" "$checks" "$checks_total" > "$f"; }
unit_files() { # every state file of this slug: <slug>.rounds and <slug>.<unit>.rounds
  [ -f "$state/$task.rounds" ] && echo "$state/$task.rounds"
  for g in "$state/$task".*.rounds; do [ -f "$g" ] && echo "$g"; done
}
task_total() { # sum of successful fixes over all units, using the stored state (this unit's file included)
  s=0
  for g in $(unit_files); do
    if grep -q '^[0-9][0-9]*$' "$g"; then t=$(cat "$g"); else t=$(kv_of "$g" total "$(kv_of "$g" n 0)"); fi
    s=$((s + t))
  done
  echo "$s"
}
task_checks() { # sum of counted check failures over all units (all BUILD attempts)
  s=0
  for g in $(unit_files); do
    grep -q '^[0-9][0-9]*$' "$g" && continue
    s=$((s + $(kv_of "$g" checks_total 0)))
  done
  echo "$s"
}
plan_file() {
  for p in "$root/.engineering/work/$task/plan.md" "$root/docs/plan.md"; do [ -f "$p" ] && { echo "$p"; return; }; done
}
hash() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
log() { # node status note [unit]
  if [ -x "$root/.engineering/runlog.sh" ] && [ -d "$root/.engineering/work/$task" ]; then
    ENG_ROUND_SH=1 "$root/.engineering/runlog.sh" add "$task" "$1" "$2" --note "$3" --unit "${4:-$ulabel}" >/dev/null 2>&1 || true
  fi
}
limit() { if [ "$phase" = after_replan ]; then echo "$max_after"; else echo "$max"; fi; }

case "$action" in
  --status)
    echo "$task/$ulabel: $n/$(limit) fix rounds (phase $phase, replans $replans/$max_replans); task total $(task_total)/$max_total; check failures $checks/$max_check this attempt, task total $(task_checks)/$max_total_check"
    exit 0 ;;
  --check-reset)
    [ "${ENG_ROUND_SH:-}" = 1 ] || { echo "round.sh: --check-reset is internal (runlog.sh brief --node BUILD calls it)" >&2; exit 64; }
    if [ -f "$f" ] && ! grep -q '^[0-9][0-9]*$' "$f"; then checks=0; save; fi
    exit 0 ;;
  --reset)
    # a REPLAN reset line per unit tells the BUILD brief gate and ci-rounds that a human restarted the counters
    if [ -n "$unit" ]; then rm -f "$f"; log REPLAN reset "unit=$ulabel human reset"
    else for g in $(unit_files); do b=$(basename "$g" .rounds); u=${b#"$task"}; u=${u#.}; rm -f "$g"; log REPLAN reset "unit=${u:-main} human reset" "${u:-main}"; done; fi
    echo "$task${unit:+/$unit}: reset"; exit 0 ;;
  --replanned)
    if [ "$phase" != replan_pending ]; then echo "round.sh: $task/$ulabel is not waiting for a re-plan (phase $phase)" >&2; exit 64; fi
    p=$(plan_file)
    if [ -z "$p" ] || [ "$(hash "$p")" = "$plan_sha" ]; then
      echo "REFUSED: plan.md is unchanged. The architect must attack the premise and rewrite the plan first." >&2
      exit 5
    fi
    phase=after_replan; n=0; checks=0; replans=$((replans + 1)); save
    log REPLAN "done" "unit=$ulabel new plan accepted; $max_after fix round(s) left"
    echo "$task/$ulabel: re-planned. $max_after fix round(s) left, then ESCALATE."
    exit 0 ;;
esac

case $phase in
  escalated) echo "ESCALATE: $task/$ulabel is with the human. Stop."; exit 3 ;;
  replan_pending) echo "REPLAN: $task/$ulabel waits for eng-architect to re-plan, then round.sh $task${unit:+ --unit $unit} --replanned."; exit 4 ;;
esac
if [ "$action" = --check-fail ]; then # the Builder's separate counter: check.sh --unit reports a lint/typecheck/test/build failure
  c=$((checks + 1))
  if [ "$c" -gt "$max_check" ]; then
    if [ "$phase" = build ] && [ "$replans" -lt "$max_replans" ]; then
      phase=replan_pending
      p=$(plan_file); if [ -n "$p" ]; then plan_sha=$(hash "$p"); else plan_sha=none; fi
      save
      log REPLAN start "unit=$ulabel check failures used: $max_check"
      echo "REPLAN: $task/$ulabel failed check.sh $max_check times in this attempt. Stop patching and report BLOCKED. Eng-architect attacks the premise and rewrites plan.md,"
      echo "then run: round.sh $task${unit:+ --unit $unit} --replanned"
      exit 4
    fi
    phase=escalated; save
    log ESCALATE escalated "unit=$ulabel check failures after re-plan"
    echo "ESCALATE: $task/$ulabel keeps failing check.sh after the re-plan. Stop and report BLOCKED; the human decides."
    exit 3
  fi
  tsum=$(task_checks)
  if [ $((tsum + 1)) -gt "$max_total_check" ]; then
    log ESCALATE escalated "unit=$ulabel per-task check-failure cap reached ($tsum/$max_total_check)"
    echo "ESCALATE: $task counted $tsum of $max_total_check check failures in total (max_total_check_fails) across all units and attempts. Stop and report BLOCKED."
    exit 3
  fi
  checks=$c; checks_total=$((checks_total + 1)); save
  log CHECK fail "unit=$ulabel c=$c"
  echo "$task/$ulabel: check failure $c of $max_check in this attempt (task total $((tsum + 1))/$max_total_check). Fix it and run check.sh again."
  exit 0
fi
n=$((n + 1))
if [ "$n" -gt "$(limit)" ]; then
  if [ "$phase" = build ] && [ "$replans" -lt "$max_replans" ]; then
    phase=replan_pending
    p=$(plan_file); if [ -n "$p" ]; then plan_sha=$(hash "$p"); else plan_sha=none; fi
    n=$((n - 1)); save
    log REPLAN start "unit=$ulabel fix rounds used: $max"
    echo "REPLAN: $task/$ulabel used $max fix rounds. Stop patching. Hand eng-architect the evidence to attack the premise"
    echo "(requirement, data model, plan assumptions) and rewrite plan.md, then run: round.sh $task${unit:+ --unit $unit} --replanned"
    exit 4
  fi
  phase=escalated; n=$((n - 1)); save
  log ESCALATE escalated "unit=$ulabel failed after re-plan"
  echo "ESCALATE: $task/$ulabel still fails after the re-plan. Stop, write what you know to decisions.tsv, and hand back to the human with the evidence."
  exit 3
fi
sum=$(task_total)
if [ $((sum + 1)) -gt "$max_total" ]; then
  log ESCALATE escalated "unit=$ulabel per-task total cap reached ($sum/$max_total fix rounds)"
  echo "ESCALATE: $task used $sum of $max_total fix rounds in total (max_total_fix_rounds) across all units. Stop and hand back to the human with the evidence."
  exit 3
fi
total=$((total + 1)); save
log ROUND "done" "unit=$ulabel n=$n"
echo "$task/$ulabel: fix round $n of $(limit) (phase $phase); task total $((sum + 1))/$max_total"
