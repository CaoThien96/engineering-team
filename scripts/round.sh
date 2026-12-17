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
# round.sh only increments the counter when called after a VERIFY ISSUES line for that unit in run.log.
# Builder check.sh failures do NOT count toward the round total.
set -u

task=${1:-}
if [ -z "$task" ]; then
  echo "usage: round.sh <task-slug> [--unit <id>] [--replanned|--status|--reset]" >&2
  exit 64
fi
# Validate task slug: letters, digits, . _ - only
case "$task" in
  *[!A-Za-z0-9._-]*) echo "round.sh: task slug may use letters, digits, . _ - only" >&2; exit 64;;
esac

# Derive repository root
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)

# Shift off the task slug
shift

# Parse remaining arguments: --unit <id> and one of --replanned|--status|--reset
unit=""
flag=""

while [ $# -gt 0 ]; do
  case "$1" in
    --unit)
      if [ $# -lt 2 ]; then
        echo "round.sh: --unit requires an id argument" >&2
        exit 64
      fi
      unit=$2
      shift 2
      ;;
    --replanned|--status|--reset)
      if [ -z "$flag" ]; then
        flag=$1
      fi
      shift
      ;;
    *)
      shift
      ;;
  esac
done

# --- State files ---

cfg="$root/.engineering/project.yaml"
state_dir="$root/.engineering/state"
mkdir -p "$state_dir"

# Global state file: .engineering/state/<task>.rounds
global_f="$state_dir/$task.rounds"

# Per-unit state file: .engineering/state/<task>.<unit>.rounds
unit_f="$state_dir/$task.$unit.rounds"

# Read global state: phase, n (round count), replans, plan_sha
phase=build n=0 replans=0 plan_sha=none
# Ensure round_n is always defined (used by --replanned case and g_save)
round_n=$n
if [ -f "$global_f" ]; then
  if grep -q '^[0-9][0-9]*$' "$global_f"; then
    n=$(cat "$global_f")
  else
    # v0.3+ key-value format (e.g. phase=build n=3 replans=1 plan_sha=abc1234)
    kv() { v=$(sed -n "s/^$1=\([A-Za-z0-9_]*\)$/\1/p" "$global_f" | head -1); echo "${v:-$2}"; }
    phase=$(kv phase build)
    n=$(kv n 0)
    replans=$(kv replans 0)
    plan_sha=$(kv plan_sha none)
  fi
fi

# Read per-unit state
u_n=0
if [ -n "$unit" ]; then
  if [ -f "$unit_f" ]; then
    if grep -q '^[0-9]*$' "$unit_f"; then
      u_n=$(cat "$unit_f")
    else
      u_n=$(sed -n 's/^n=//p' "$unit_f" | head -1)
    fi
  fi
fi

# Save global state
g_save() {
  n=$round_n  # <-- IMPORTANT: use the incremented value
  printf 'phase=%s\nn=%s\nreplans=%s\nplan_sha=%s\n' "$phase" "$n" "$replans" "$plan_sha" > "$global_f"
}
# Per-unit state save
u_save() {
  printf 'n=%s\n' "$round_n" > "$unit_f"
}

# Per-task caps from project.yaml; defaults: max_fix_rounds=4, max_fix_rounds_after_replan=1, max_replans=1
limit_val() { 
  v=$(sed -n 's/^  max_fix_rounds: *\([0-9][0-9]*\).*/\1/p' "$cfg" 2>/dev/null | head -1)
  echo "${v:-4}"
}
max_after_val() { 
  v=$(sed -n 's/^  max_fix_rounds_after_replan: *\([0-9][0-9]*\).*/\1/p' "$cfg" 2>/dev/null | head -1)
  echo "${v:-1}"
}
max_replans_val() { 
  v=$(sed -n 's/^  max_replans: *\([0-9][0-9]*\).*/\1/p' "$cfg" 2>/dev/null | head -1)
  echo "${v:-1}"
}

# --- Flag handling ---

case "$flag" in
  --status)
    if [ -n "$unit" ]; then
      echo "$task/$unit: $u_n/$(max_after_val 2>/dev/null || echo 4) fix rounds (phase $phase, replans $replans/$(max_replans_val 2>/dev/null || echo 1))"
    else
      echo "$task: $n/$(limit_val 2>/dev/null || echo 4) fix rounds (phase $phase, replans $replans/$(max_replans_val 2>/dev/null || echo 1))"
    fi
    exit 0
    ;;
  --reset)
    rm -f "$global_f" "$unit_f"
    echo "$task${unit:+/$unit}: reset"
    exit 0
    ;;
  --replanned)
    if [ "$phase" != replan_pending ]; then
      echo "round.sh: $task${unit:+/$unit} is not waiting for a re-plan (phase $phase)" >&2
      exit 64
    fi
    # Check plan.md changed
    plan_file() {
      for p in "$root/.engineering/work/$task/plan.md" "$root/docs/plan.md"; do
        [ -f "$p" ] && { echo "$p"; return; }
      done
    }
    hash() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
    p=$(plan_file)
    if [ -z "$p" ] || [ "$(hash "$p")" = "$plan_sha" ]; then
      echo "REFUSED: plan.md is unchanged. The architect must attack the premise and rewrite the plan first." >&2
      exit 5
    fi
    # Accept the re-plan
    phase=after_replan; n=0; replans=$((replans + 1))
    g_save
    u_n=0; u_save
    echo "$task${unit:+/$unit}: re-planned. $(max_after_val 2>/dev/null || echo 1) fix round(s) left, then ESCALATE."
    exit 0
    ;;
  "")
    # No flag: just the slug was given. Fall through to increment logic.
    :
    ;;
  *)
    echo "usage: round.sh <task-slug> [--unit <id>] [--replanned|--status|--reset]" >&2
    exit 64
    ;;
esac

# --- Core increment logic (only reached when no flag, i.e. round.sh <slug> alone) ---

# Determine counter, state file, limit, and save function based on --unit
if [ -n "$unit" ]; then
  target_n=$u_n
  target_f="$unit_f"
  # Per-unit limit: max_fix_rounds unless after_replan, then max_fix_rounds_after_replan
  if [ "$phase" = after_replan ]; then
    u_limit=$(max_after_val 2>/dev/null || echo 1)
  else
    u_limit=$(limit_val 2>/dev/null || echo 4)
  fi
else
  target_n=$n
  target_f="$global_f"
  # Global limit: max_fix_rounds unless after_replan, then max_fix_rounds_after_replan
  if [ "$phase" = after_replan ]; then
    u_limit=$(max_after_val 2>/dev/null || echo 1)
  else
    u_limit=$(limit_val 2>/dev/null || echo 4)
  fi
fi

# Increment the counter
round_n=$((target_n + 1))

# Check the limit
# Per the flow: rounds 1..max_fix_rounds are fixes (i.e. rounds 1 through max_fix_rounds inclusive are allowed)
# If round_n > u_limit, we have exceeded the allowed fix rounds
if [ "$phase" = replan_pending ]; then
  # Still waiting for architect to re-plan; every call while pending exits 4
  echo "REPLAN: $task${unit:+/$unit} still waiting for re-plan. Run: round.sh $task${unit:+/$unit} --replanned after changing plan.md"
  exit 4
elif [ "$phase" = escalated ]; then
  # Already escalated to human; stay escalated
  echo "ESCALATE: $task${unit:+/$unit} is with the human. Stop."
  exit 3
elif [ "$phase" = after_replan ] && [ "$round_n" -gt "$u_limit" ]; then
  # After re-plan, only max_fix_rounds_after_replan more fixes allowed; beyond that ESCALATE
  phase=escalated
  g_save
  u_n=0; u_save
  echo "ESCALATE: $task${unit:+/$unit} still fails after the re-plan. Stop, write what you know to decisions.tsv, and hand back to the human with the evidence."
  exit 3
elif [ "$phase" = build ] && [ "$round_n" -gt "$u_limit" ]; then
  if [ "$replans" -lt "$(max_replans_val 2>/dev/null || echo 1)" ]; then
    # Enter REPLAN pending state
    phase=replan_pending
    # Hash the plan file to detect changes later
    plan_file() {
      for p in "$root/.engineering/work/$task/plan.md" "$root/docs/plan.md"; do
        [ -f "$p" ] && { echo "$p"; return; }
      done
    }
    hash() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
    p=$(plan_file)
    if [ -n "$p" ]; then plan_sha=$(hash "$p"); else plan_sha=none; fi
    g_save
    u_n=0; u_save
    echo "REPLAN: $task${unit:+/$unit} used $u_limit fix rounds. Stop patching. Hand eng-architect the evidence to attack the premise"
    echo "(requirement, data model, plan assumptions) and rewrite plan.md, then run: round.sh $task${unit:+/$unit} --replanned"
    exit 4
  fi
  # ESCALATE: failed after re-plan
  phase=escalated
  g_save
  u_n=0; u_save
  echo "ESCALATE: $task${unit:+/$unit} still fails after the re-plan. Stop, write what you know to decisions.tsv, and hand back to the human with the evidence."
  exit 3
fi

# Within limit: save the incremented round count and exit 0
if [ -n "$unit" ]; then
  u_save
else
  g_save
fi
echo "$task${unit:+/$unit}: fix round $round_n of $u_limit (phase $phase)"
exit 0