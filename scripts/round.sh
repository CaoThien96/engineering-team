#!/usr/bin/env bash
# Count fix rounds for a task, force one re-plan, then escalate. A script counts, not the model.
# Usage:
#   round.sh <task-slug>                                           show help/exit 64
#   round.sh <task-slug> [--unit <id>]                           per-unit round counting
#   round.sh <task-slug> --status                                  print the state, exit 0
#   round.sh <task-slug> --reset                                   human only (the guard blocks agents), exit 0
#   round.sh <task-slug> --replanned                               after architect rewrites plan.md, exit 5 if unchanged, exit 0 if changed
# Flow: rounds 1..max_fix_rounds are fixes. One more failure prints REPLAN (exit 4): stop patching,
# eng-architect attacks the premise and rewrites plan.md, then `--replanned` (refused, exit 5, while
# plan.md is unchanged). After the re-plan, max_fix_rounds_after_replan more fixes; the next failure
# prints ESCALATE (exit 3) and the task goes to the human. Exit 0 = go ahead and retry.
# When --unit is given, round counts are per-unit under .engineering/state/<slug>.<unit>.rounds.
# Per-unit: REPLAN/ESCALATE state is independent per unit; one unit's REPLAN does not block others.
set -u
task=${1:?usage: round.sh <task-slug> [--unit <id>] [--replanned|--status|--reset]}
case "$task" in *[!A-Za-z0-9._-]*) echo "round.sh: task slug may use letters, digits, . _ - only" >&2; exit 64;; esac
# Parse optional --unit <id>; if $2 is --unit, treat as no flag for case block
unit=""
if [ $# -ge 3 ] && [ "$2" = "--unit" ]; then
  unit=$3
fi
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cfg="$root/.engineering/project.yaml"
state="$root/.engineering/state"
mkdir -p "$state"
# Per-unit state file: .engineering/state/<task>.<unit>.rounds; legacy: .engineering/state/<task>.rounds
if [ -n "$unit" ]; then
  f="$state/$task.$unit.rounds"
else
  f="$state/$task.rounds"
fi
cap() { v=$(sed -n "s/^  $1: *\([0-9][0-9]*\).*/\1/p" "$cfg" 2>/dev/null | head -1); echo "${v:-$2}"; }
max=$(cap max_fix_rounds 2)
max_after=$(cap max_fix_rounds_after_replan 1)
max_replans=$(cap max_replans 1)

phase=build n=0 replans=0 plan_sha=none
if [ -f "$f" ]; then
  if grep -q '^[0-9][0-9]*$' "$f"; then n=$(cat "$f")          # v0.3 state file: a bare count
  else
    kv() { v=$(sed -n "s/^$1=\([A-Za-z0-9_]*\)$/\1/p" "$f" | head -1); echo "${v:-$2}"; }
    phase=$(kv phase build); n=$(kv n 0); replans=$(kv replans 0); plan_sha=$(kv plan_sha none)
  fi
fi
# Always save in key-value format so phase is preserved for future case $phase check
save() { printf 'phase=%s\nn=%s\nreplans=%s\nplan_sha=%s\n' "$phase" "$n" "$replans" "$plan_sha" > "$f"; }
log() { # node status note
  if [ -x "$root/.engineering/runlog.sh" ] && [ -d "$root/.engineering/work/$task" ]; then
    "$root/.engineering/runlog.sh" add "$task" "$1" "$2" --note "$3" >/dev/null 2>&1 || true
  fi
}
plan_file() {
  for p in "$root/.engineering/work/$task/plan.md" "$root/docs/plan.md"; do [ -f "$p" ] && { echo "$p"; return; }; done
}
hash() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

case "${2:-}" in
  --status)
    if [ -n "$unit" ]; then
      u_l=$(if [ "$phase" = after_replan ]; then echo "$max_after"; else echo "$max"; fi)
      u_mr=$(cap max_replans)
      u_n=0
      if [ -f "$f" ]; then
        if grep -q '^[0-9][0-9]*$' "$f"; then u_n=$(cat "$f")
        else u_n=$(sed -n 's/^n=//p' "$f" | head -1); fi
      fi
      echo "$task/$unit: $u_n/$u_l fix rounds (phase $phase, replans $replans/$u_mr)"
    else
      echo "$task: $n/$(limit) fix rounds (phase $phase, replans $replans/$(cap max_replans))"
    fi
    exit 0 ;;
  --reset)
    if [ -n "$unit" ]; then
      rm -f "$state/$task.$unit.rounds"
    else
      rm -f "$f"
    fi
    echo "$task${unit:+/$unit}: reset"
    exit 0 ;;
  --replanned)
    if [ -n "$unit" ]; then
      if [ "$phase" != "replan_pending" ]; then
        echo "round.sh: $task${unit:+/$unit} is not waiting for a re-plan (phase $phase)" >&2
        exit 64
      fi
      p=$(plan_file)
      if [ -z "$p" ] || [ "$(hash "$p")" = "$plan_sha" ]; then
        echo "REFUSED: plan.md is unchanged. The architect must attack the premise and rewrite the plan first." >&2
        exit 5
      fi
      phase=after_replan; n=0; replans=$((replans + 1)); save
      log REPLAN "done" "new plan accepted; $max_after fix round(s) left per unit"
      echo "$task${unit:+/$unit}: re-planned. $max_after fix round(s) left, then ESCALATE."
      exit 0
    fi
    if [ "$phase" != "replan_pending" ]; then
      echo "round.sh: $task is not waiting for a re-plan (phase $phase)" >&2
      exit 64
    fi
    p=$(plan_file)
    if [ -z "$p" ] || [ "$(hash "$p")" = "$plan_sha" ]; then
      echo "REFUSED: plan.md is unchanged. The architect must attack the premise and rewrite the plan first." >&2
      exit 5
    fi
    phase=after_replan; n=0; replans=$((replans + 1)); save
    log REPLAN "done" "new plan accepted; $max_after fix round(s) left"
    echo "$task: re-planned. $max_after fix round(s) left, then ESCALATE."
    exit 0 ;;
  "") ;;
  "--unit") ;;
  *) echo "usage: round.sh <task-slug> [--unit <id>] [--replanned|--status|--reset]" >&2; exit 64 ;;
esac

# --- Phase check: if saved phase is escalated or replan_pending, exit immediately ---
case "$phase" in
  escalated) echo "ESCALATE: $task is with the human. Stop."; exit 3 ;;
  replan_pending) echo "REPLAN: $task waits for eng-architect to re-plan, then round.sh $task --replanned."; exit 4 ;;
esac

# --- Core increment logic ---

# Determine counter and state file based on --unit
if [ -n "$unit" ]; then
  # Per-unit mode: increment the per-unit counter
  target_n=$n
  target_f="$f"
  # Per-unit limit: max_fix_rounds unless after_replan, then max_fix_rounds_after_replan
  if [ "$phase" = "after_replan" ]; then
    u_limit=$max_after
  else
    u_limit=$max
  fi
  # Increment the per-unit counter
  n=$((target_n + 1))
else
  # Global mode: increment the global counter
  target_n=$n
  target_f="$f"
  # Global limit: max_fix_rounds unless after_replan, then max_fix_rounds_after_replan
  if [ "$phase" = "after_replan" ]; then
    u_limit=$max_after
  else
    u_limit=$max
  fi
  # Increment the global counter
  n=$((target_n + 1))
fi

# Determine limit value
if [ "$phase" = "after_replan" ]; then
  u_limit_val=$max_after
else
  u_limit_val=$max
fi

# Check the limit
if [ "$phase" = "build" ] && [ "$n" -gt "$u_limit_val" ]; then
  if [ "$replans" -lt "$max_replans" ]; then
    phase="replan_pending"
    p=$(plan_file); if [ -n "$p" ]; then plan_sha=$(hash "$p"); else plan_sha=none; fi
    save
    log REPLAN start "fix rounds used: $max"
    echo "REPLAN: $task${unit:+/$unit} used $u_limit_val fix rounds. Stop patching. Hand eng-architect the evidence to attack the premise"
    echo "(requirement, data model, plan assumptions) and rewrite plan.md, then run: round.sh $task${unit:+/$unit} --replanned"
    exit 4
  fi
  phase=escalated
  save
  log ESCALATE escalated "failed after re-plan"
  echo "ESCALATE: $task${unit:+/$unit} still fails after the re-plan. Stop, write what you know to decisions.tsv, and hand back to the human with the evidence."
  exit 3
elif [ "$phase" = "after_replan" ] && [ "$n" -gt "$u_limit_val" ]; then
  phase=escalated
  save
  log ESCALATE escalated "failed after re-plan"
  echo "ESCALATE: $task${unit:+/$unit} still fails after the re-plan. Stop, write what you know to decisions.tsv, and hand back to the human with the evidence."
  exit 3
fi

# Within limit: save the incremented round count and exit 0
log ROUND done "round=$n"
if [ -n "$unit" ]; then
  printf 'phase=%s\nn=%s\n' "$phase" "$n" > "$f"
else
  save
fi
echo "$task${unit:+/$unit}: fix round $n of $u_limit_val (phase $phase)"
exit 0