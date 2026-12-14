#!/usr/bin/env bash
# Token budget per stage and per task. A script counts, not the model: over budget means stop and report.
# Usage: .engineering/budget.sh <slug> spend <NODE> <tokens> [--by ROLE]   record what a stage used
#        .engineering/budget.sh <slug> --status                          spent vs budget per stage
#        .engineering/budget.sh <slug> --reset                           human only (the guard blocks agents)
# Budgets: `budgets:` in .engineering/project.yaml (intake_tokens, design_tokens, build_tokens,
# simplify_tokens, verify_tokens, pr_tokens, total_tokens). Tokens come from the agent runtime's usage
# report; never estimate them. Exit 0 = within budget, 6 = stage or task budget spent: stop, log
# nothing else, hand the task to the human with this output.
set -u
task=${1:?usage: budget.sh <slug> spend <NODE> <tokens> [--by ROLE] | --status | --reset}
case "$task" in *[!A-Za-z0-9._-]*) echo "budget.sh: task slug may use letters, digits, . _ - only" >&2; exit 64;; esac
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cfg="$root/.engineering/project.yaml"
state="$root/.engineering/state"; mkdir -p "$state"
f="$state/$task.budget"
cap() { v=$(sed -n "s/^  $1: *\([0-9][0-9]*\).*/\1/p" "$cfg" 2>/dev/null | head -1); echo "${v:-$2}"; }
stage_of() {
  case $1 in
    INTAKE|INTENT|H1|RESTATE) echo intake ;; DESIGN|H2|REPLAN|LEARN) echo design ;; BUILD) echo build ;;
    SIMPLIFY) echo simplify ;; VERIFY) echo verify ;; PR|H3|MERGE|WATCH|INCIDENT|REVERT) echo pr ;; *) echo "" ;;
  esac
}
limit() {
  case $1 in
    intake) cap intake_tokens 20000 ;; design) cap design_tokens 60000 ;; build) cap build_tokens 150000 ;;
    simplify) cap simplify_tokens 40000 ;; verify) cap verify_tokens 80000 ;; pr) cap pr_tokens 20000 ;;
    total) cap total_tokens 400000 ;;
  esac
}
spent() { [ -f "$f" ] || { echo 0; return; }; awk -F'\t' -v s="$1" '$2==s || s=="total" {t+=$3} END{print t+0}' "$f"; }
refresh() {
  if [ -x "$root/.engineering/runlog.sh" ] && [ -f "$root/.engineering/work/$task/run.log" ]; then
    "$root/.engineering/runlog.sh" state "$task" >/dev/null 2>&1 || true
  fi
}
status() {
  echo "$task token budget (from $([ -f "$f" ] && echo "state/$task.budget" || echo "no spend yet"))"
  for s in intake design build simplify verify pr total; do
    printf '  %-9s %8s / %s\n' "$s" "$(spent "$s")" "$(limit "$s")"
  done
}

case "${2:-}" in
  --status) status; exit 0 ;;
  --reset|--raise) rm -f "$f"; refresh; echo "$task: budget spend reset"; exit 0 ;;
  spend) ;;
  *) echo "usage: budget.sh <slug> spend <NODE> <tokens> [--by ROLE] | --status | --reset" >&2; exit 64 ;;
esac
node=${3:-}; tokens=${4:-}; by=""
[ "${5:-}" = --by ] && by=${6:-}
stage=$(stage_of "$node")
[ -n "$stage" ] || { echo "budget.sh: unknown stage node '$node' (INTAKE DESIGN BUILD SIMPLIFY VERIFY PR ...)" >&2; exit 64; }
case "$tokens" in ""|*[!0-9]*) echo "budget.sh: tokens must be a whole number from the runtime's usage report" >&2; exit 64;; esac
printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$stage" "$tokens" "$node" "$(printf '%s' "$by" | tr '\t\n' '  ')" >> "$f"
s_used=$(spent "$stage"); s_max=$(limit "$stage"); t_used=$(spent total); t_max=$(limit total)
over=""
[ "$s_used" -gt "$s_max" ] && over="stage $stage $s_used/$s_max"
[ "$t_used" -gt "$t_max" ] && over="${over:+$over, }task $t_used/$t_max"
if [ -n "$over" ]; then
  if [ -x "$root/.engineering/runlog.sh" ] && [ -d "$root/.engineering/work/$task" ]; then
    "$root/.engineering/runlog.sh" add "$task" BUDGET over --note "$over" >/dev/null 2>&1 || true
  fi
  refresh
  echo "BUDGET OVER: $over. Stop now and report to the human; do not continue this task." >&2
  exit 6
fi
refresh
warn=""; [ $((s_used * 100)) -ge $((s_max * 80)) ] && warn=" (over 80% of stage budget)"
echo "$task: $stage $s_used/$s_max, task $t_used/$t_max tokens$warn"
