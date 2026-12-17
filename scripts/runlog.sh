#!/usr/bin/env bash
# Append-only run log per task, standard briefs, resume, incidents and stats.
# Log: .engineering/work/<slug>/run.log (TSV, committed with the task). Agents never edit it by hand;
# the guard blocks direct writes. Every line comes from this script.
#
# Usage:
#   runlog.sh add <slug> <NODE> <STATUS> [--from R] [--to R] [--sha S] [--artifact P] [--note T] [--unit U]
#        VERIFY ISSUES (unit main without --unit) also runs round.sh <slug> --unit U and exits with its code (0 fix, 4 REPLAN, 3 ESCALATE)
#        ROUND, CHECK, REPLAN and ESCALATE lines are written by round.sh only; a hand-written one is refused (exit 64)
#   runlog.sh brief <slug> --node N --from R --to R --input "paths" --done "check" [--note T] [--unit U]
#        --node BUILD needs --unit; refused while that unit has VERIFY ISSUES without a ROUND/REPLAN done after it, or a BUILD brief without a VERIFY after it
#        writes .engineering/work/<slug>/briefs/NN-<NODE>.md with the six-field header and logs it
#   runlog.sh resume <slug>        where the task stands and the next step, after a lost context
#   runlog.sh state <slug>         print .engineering/state/<slug>.yaml (rewritten on every add): read it instead of the chat
#   runlog.sh incident <slug> <note>   a defect found after merge: logged, and autonomy drops to L0
#   runlog.sh revert <slug> <sha|PR> [note]   a merged change of this task was reverted (counts in stats)
#   runlog.sh stats [--since DATE]     numbers from the logs only, plus what they allow
#   runlog.sh agents [--since DATE]    per agent: rework rounds, first-pass rate, revert rate; flags who often gets it wrong
#   runlog.sh catchup [--since TS]     morning summary after unattended runs: what moved, what needs the human
# INTAKE: eng-ba logs `INTAKE done --from eng-ba --to eng-lead` when intent.md is ready; the skip path logs `INTAKE skipped --from human --to eng-lead --note "<why>"`.
# NODE: INTAKE INTENT H1 RESTATE DESIGN H2 BUILD SIMPLIFY VERIFY REPLAN ROUND CHECK PR H3 MERGE WATCH INCIDENT REVERT ESCALATE LEARN NOTE BRIEF BUDGET
# Run log columns: ts node from to status round sha artifact note unit (unit last, default main; old 9-column logs read as main).
# Briefs longer than caps.max_brief_chars (default 2000, about 500 tokens) are refused: pass paths, not text.
# VERIFY status: PASS | ISSUES | BLOCKED. VERIFY PASS needs --artifact: the runtime evidence report (a file).
# MERGE status: human | auto.
set -u
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cfg="$root/.engineering/project.yaml"
nodes=" INTAKE INTENT H1 RESTATE DESIGN H2 BUILD SIMPLIFY VERIFY REPLAN ROUND CHECK PR H3 MERGE WATCH INCIDENT REVERT ESCALATE LEARN NOTE BRIEF BUDGET "
die() { echo "runlog.sh: $*" >&2; exit 64; }
slug_ok() { case "$1" in ""|*[!A-Za-z0-9._-]*) die "task slug may use letters, digits, . _ - only";; esac; }
clean() { printf '%s' "$1" | tr '\t\n\r' '   '; }
project() { v=$(sed -n 's/^name: *//p' "$cfg" 2>/dev/null | head -1); echo "${v:-$(basename "$root")}"; }
logfile() { echo "$root/.engineering/work/$1/run.log"; }
cap() { v=$(sed -n "s/^  $1: *\([0-9][0-9]*\).*/\1/p" "$cfg" 2>/dev/null | head -1); echo "${v:-$2}"; }
yq() { printf '"%s"' "$(printf '%s' "$1" | tr '"' "'" | tr "\\\\" "/")"; }
ensure() { # slug
  d="$root/.engineering/work/$1"; mkdir -p "$d"; l=$(logfile "$1")
  if [ ! -f "$l" ]; then
    printf '# run-log v1\trun_id=%s-%s\tproject=%s\n' "$1" "$(date +%Y%m%d)" "$(project)" > "$l"
    # kit-upgrade baseline: rows before this line are not judged by ci-rounds R1-R5/R7 (same marker onboard appends to old logs)
    printf '# kit-upgrade 0.7.4\tbaseline\t%s\trounds before this line are not judged by ci-rounds R1-R5/R7\n' "$(date -Iseconds 2>/dev/null || date +%Y-%m-%dT%H:%M:%S%z)" >> "$l"
    printf 'ts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' >> "$l"
  fi
}
run_id() { sed -n '1s/.*run_id=\([^[:space:]]*\).*/\1/p' "$(logfile "$1")"; }
unit_ok() { case "$1" in ""|*[!A-Za-z0-9_-]*) die "unit id may use letters, digits, _ - only";; esac; }
check_now() { # slug [unit]: counted check.sh failures of the unit's current BUILD attempt
  s="$root/.engineering/state/$1.rounds"; case "${2:-main}" in main) ;; *) s="$root/.engineering/state/$1.$2.rounds" ;; esac
  [ -f "$s" ] && sed -n 's/^checks=//p' "$s" | head -1 | grep . || echo 0; }
round_now() { # slug [unit]: fix rounds of that unit (main = the legacy <slug>.rounds file)
  s="$root/.engineering/state/$1.rounds"; case "${2:-main}" in main) ;; *) s="$root/.engineering/state/$1.$2.rounds" ;; esac
  [ -f "$s" ] || { echo 0; return; }
  if grep -q '^[0-9]*$' "$s"; then cat "$s"; else sed -n 's/^n=//p' "$s" | head -1; fi; }

add() { # slug node status [opts]
  slug=$1 node=$2 status=$3; shift 3
  slug_ok "$slug"
  case "$nodes" in *" $node "*) ;; *) die "unknown node $node (use one of:$nodes)";; esac
  case "$status" in ""|*[!A-Za-z0-9_-]*) die "status is one word (PASS, ISSUES, BLOCKED, done, start, human, auto...)";; esac
  from="" to="" sha="" art="" note="" unit="" unit_given=""
  while [ $# -gt 0 ]; do
    case $1 in
      --from) from=$2; shift 2 ;; --to) to=$2; shift 2 ;; --sha) sha=$2; shift 2 ;;
      --artifact) art=$2; shift 2 ;; --note) note=$2; shift 2 ;; --unit) unit=$2; unit_given=1; shift 2 ;;
      *) die "unknown option $1" ;;
    esac
  done
  if [ -n "$unit_given" ]; then unit_ok "$unit"; else unit=main; fi
  # ROUND / CHECK / REPLAN / ESCALATE lines are the round counters' record: only round.sh (which exports ENG_ROUND_SH=1) writes them
  case "$node" in ROUND|CHECK|REPLAN|ESCALATE)
    [ "${ENG_ROUND_SH:-}" = 1 ] || die "$node lines are written by round.sh only (VERIFY ISSUES --unit <id> runs it); a hand-written $node line is refused" ;;
  esac
  if [ "$node:$status" = VERIFY:ISSUES ] && [ ! -x "$root/.engineering/round.sh" ]; then
    die "VERIFY ISSUES needs .engineering/round.sh (not found or not executable); nothing was logged"
  fi
  [ -n "$sha" ] || sha=$(git -C "$root" rev-parse --short=12 HEAD 2>/dev/null || echo none)
  case "$node" in BUILD|VERIFY) [ -n "$from" ] || echo "runlog.sh: note: $node without --from <agent>; per-agent stats count it as unknown" >&2 ;; esac
  if [ "$node:$status" = VERIFY:PASS ]; then  # done means runtime evidence, not a diff
    [ -n "$art" ] || die "VERIFY PASS needs --artifact <evidence report>: what ran, at which SHA, its output and evidence paths"
    [ -f "$root/$art" ] || [ -f "$art" ] || die "VERIFY PASS evidence $art not found"
  fi
  ensure "$slug"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$node" "$(clean "$from")" "$(clean "$to")" \
    "$status" "$(round_now "$slug" "$unit")" "$(clean "$sha")" "$(clean "$art")" "$(clean "$note")" "$unit" >> "$(logfile "$slug")"
  write_state "$slug"
  echo "logged $slug $node $status"
  # VERIFY ISSUES is one step (unit main when --unit is absent): the line is written, then round.sh counts it (its
  # ROUND/REPLAN/ESCALATE lines are written by round.sh, never VERIFY, so there is no recursion). The exit code is round.sh's.
  if [ "$node:$status" = VERIFY:ISSUES ]; then
    "$root/.engineering/round.sh" "$slug" --unit "$unit"; return $?
  fi
}

# log_rows slug: the run-log rows as "unit<TAB>node<TAB>status<TAB>note" (unit defaults to main for 9-column logs)
log_rows() { l=$(logfile "$1"); [ -f "$l" ] || return 0
  awk -F'\t' '/^#/ || $1=="ts" { next } { u=($10=="" ? "main" : $10); printf "%s\t%s\t%s\t%s\n", u, $2, $5, $9 }' "$l"; }
# build_gate slug unit: refuse (return 1, reason on stderr) a BUILD brief the fix-round rules do not allow
build_gate() {
  verdict=$(log_rows "$1" | awk -F'\t' -v u="$2" '$1==u {
      if ($2=="VERIFY") { vi=NR; pend=($3=="ISSUES") }
      else if ($2=="ROUND") pend=0
      else if ($2=="REPLAN" && $3=="start") blk=1
      else if ($2=="REPLAN" && ($3=="done" || $3=="reset")) { blk=0; pend=0 }
      else if ($2=="ESCALATE") blk=1
      else if ($2=="BRIEF" && $4=="BUILD") bi=NR }
    END { if (blk) print "blocked"; else if (pend) print "issues"; else if (bi > 0 && bi > vi) print "repeat"; else print "ok" }')
  case $verdict in
    issues) echo "runlog.sh: BUILD brief for unit $2 refused: its newest VERIFY is ISSUES and round.sh has not allowed a fix (no ROUND or REPLAN done after it). Log it with: runlog.sh add $1 VERIFY ISSUES --unit $2; on REPLAN run round.sh $1 --unit $2 --replanned after the architect rewrites plan.md; on ESCALATE stop and hand to the human." >&2; return 1 ;;
    blocked) echo "runlog.sh: BUILD brief for unit $2 refused: the unit is REPLAN-pending or escalated (a REPLAN start or ESCALATE line has no REPLAN done after it; Verifier ISSUES or check.sh failures used the budget). Architect re-plans, then round.sh $1 --unit $2 --replanned; on ESCALATE stop and hand to the human." >&2; return 1 ;;
    repeat) echo "runlog.sh: BUILD brief for unit $2 refused: a BUILD brief for this unit is already open with no VERIFY line after it. Log the Verifier result first." >&2; return 1 ;;
  esac
  return 0
}

brief() {
  slug=$1; shift; slug_ok "$slug"
  node="" from="" to="" input="" done_when="" note="" unit=""
  while [ $# -gt 0 ]; do
    case $1 in
      --unit) unit=$2; unit_ok "$unit"; shift 2 ;;
      --node) node=$2; shift 2 ;; --from) from=$2; shift 2 ;; --to) to=$2; shift 2 ;;
      --input) input=$2; shift 2 ;; --done) done_when=$2; shift 2 ;; --note) note=$2; shift 2 ;;
      *) die "unknown option $1" ;;
    esac
  done
  for v in node from to input done_when; do eval "[ -n \"\${$v}\" ]" || die "brief needs --${v%_when}"; done
  case "$nodes" in *" $node "*) ;; *) die "unknown node $node";; esac
  if [ "$node" = BUILD ]; then
    [ -n "$unit" ] || die "brief --node BUILD needs --unit <id> (the plan unit; use main for a task without units)"
    build_gate "$slug" "$unit" || exit 1
  fi
  ensure "$slug"
  d="$root/.engineering/work/$slug/briefs"; mkdir -p "$d"
  n=$(find "$d" -name '*.md' | wc -l | tr -d ' '); n=$(printf '%02d' $((n + 1)))
  out="$d/$n-$node.md"
  base=$(git -C "$root" rev-parse --short=12 HEAD 2>/dev/null || echo none)
  if [ -n "$unit" ] && [ "$unit" != main ]; then ua=(--unit "$unit"); else ua=(); fi
  # a new BUILD attempt starts with a fresh Builder check-failure counter (reset first, so the brief shows the attempt it starts)
  if [ "$node" = BUILD ] && [ -x "$root/.engineering/round.sh" ]; then ENG_ROUND_SH=1 "$root/.engineering/round.sh" "$slug" "${ua[@]}" --check-reset >/dev/null 2>&1 || true; fi
  rounds=$("$root/.engineering/round.sh" "$slug" "${ua[@]}" --status 2>/dev/null || echo "$slug: 0 fix rounds")
  {
    echo "PROJECT_ID: $(project)"
    echo "RUN_ID: $(run_id "$slug")"
    echo "NODE: $node"
    [ -n "$unit" ] && echo "Unit: $unit"
    echo "FROM → TO: $from → $to"
    echo "INPUT: $input"
    echo "DONE WHEN: $done_when"
    echo
    echo "Base SHA: $base (scope check: .engineering/scope.sh <role> --base $base --slug $slug)"
    echo "Rounds: $rounds"
    echo "Branch: $(sed -n 's/^  branch_prefix: *//p' "$cfg" 2>/dev/null | head -1 | tr -d '"')${slug:+$slug}"
    if [ "$node" = VERIFY ]; then
      mb=""; for b in origin/main main origin/master master; do mb=$(git -C "$root" merge-base HEAD "$b" 2>/dev/null) && break; done
      mb=$(git -C "$root" rev-parse --short=12 "${mb:-HEAD}" 2>/dev/null || echo none)
      files=$(git -C "$root" diff --name-only "$mb"...HEAD 2>/dev/null); nf=$(printf '%s' "$files" | grep -c . || true)
      echo
      echo "Verify on the diff, not on reports: merge base $mb, head $base"
      echo "Changed files ($nf):"; printf '%s\n' "$files" | head -20 | sed 's/^/  /'
      [ "$nf" -gt 20 ] && echo "  ... $((nf - 20)) more (git diff --name-only $mb...$base)"
      echo "Diff: git diff $mb...$base"
      echo "Checks: .engineering/check.sh, then the verify-<app> skill. Run them yourself."
    fi
    [ -n "$note" ] && { echo; echo "$note"; }
    echo
    echo "Start fresh: read the INPUT files, not a previous chat. Reply first line:"
    echo "$(project) | $(run_id "$slug") | $node | PASS | ISSUES | BLOCKED"
  } > "$out"
  max=$(cap max_brief_chars 2000); c=$(wc -m < "$out" | tr -d ' ')
  if [ "$c" -gt "$max" ]; then rm -f "$out"; die "brief is $c chars, over caps.max_brief_chars $max (about 500 tokens). Put detail in an artifact file and pass its path; never paste chat or logs"; fi
  add "$slug" BRIEF sent --from "$from" --to "$to" --artifact "${out#"$root"/}" --note "$node" ${unit:+--unit "$unit"} >/dev/null
  cat "$out"
  echo "(brief saved: ${out#"$root"/})"
}

resume() {
  slug=$1; slug_ok "$slug"; l=$(logfile "$slug")
  [ -f "$l" ] || die "no run log for $slug ($l)"
  echo "Task $slug  run $(run_id "$slug")  project $(project)"
  echo "Last entries:"
  grep -v '^#' "$l" | tail -n +2 | tail -8 | awk -F'\t' '{printf "  %s  %-8s %-9s %s->%s  sha %s  %s %s%s\n", $1, $2, $5, $3, $4, $7, $8, $9, ($10 != "" && $10 != "main" ? "  [unit " $10 "]" : "")}'
  last=$(grep -v '^#' "$l" | tail -n +2 | grep -v $'\tBRIEF\t' | grep -v $'\tROUND\t' | tail -1)
  node=$(printf '%s' "$last" | cut -f2); status=$(printf '%s' "$last" | cut -f5)
  unit=$(printf '%s' "$last" | cut -f10); unit=${unit:-main}
  lb=$(find "$root/.engineering/work/$slug/briefs" -name '*.md' 2>/dev/null | sort | tail -1)
  [ -n "$lb" ] && echo "Last brief: ${lb#"$root"/}"
  if [ -x "$root/.engineering/round.sh" ]; then
    if [ "$unit" != main ]; then ua=(--unit "$unit"); else ua=(); fi
    echo "Rounds: $("$root/.engineering/round.sh" "$slug" "${ua[@]}" --status)"
  fi
  next_step "$node" "$status" "$slug" "$unit"
  echo "Next: $next"
  echo "Stage file: $stage"
}

next_step() { # node status slug [unit] -> sets $next and $stage (eng-orchestrate stage file to read next)
  local node=$1 status=$2 slug=$3 unit=${4:-main} sd uarg=""
  [ "$unit" = main ] || uarg=" --unit $unit"
  case "$node:$status" in
    INTAKE:start) next="INTAKE: eng-ba is still clarifying the request with the human; wait for intent.md" ;;
    INTAKE:skipped) next="INTENT: eng-lead writes the minimal intent.md (skip path), logs INTENT done, then H1" ;;
    INTAKE:*|INTENT:*) next="H1: the human approves intent.md: merges the intent-only PR on GitHub (default), or eng-approve intent $slug in a terminal; check with guard.py approval . intent $slug, then RESTATE" ;;
    H1:*) next="RESTATE: write restate.md (the goal in your own words, done check, what you will not do); the human confirms in chat, then DESIGN" ;;
    RESTATE:*) next="DESIGN: brief eng-architect (spec.md, plan.md); H2 if a risk class is marked" ;;
    DESIGN:*|H2:*) next="BUILD: brief eng-builder for the next unit in plan.md" ;;
    BUILD:*) next="SIMPLIFY: eng-architect reviews the diff into simplify.md, then a fresh eng-builder applies it" ;;
    SIMPLIFY:*) next="VERIFY: brief eng-verifier at the code-ready SHA" ;;
    VERIFY:PASS) next="PR: brief eng-release-ops to write pr.md and open the PR" ;;
    CHECK:*) next="fix the failing check and run .engineering/check.sh --unit $unit again (Builder counter, see Rounds); on REPLAN or ESCALATE stop and report BLOCKED" ;;
    VERIFY:ISSUES) next="BUILD again for unit $unit with the verifier report (round.sh already counted this ISSUES; if it said REPLAN or ESCALATE, follow that instead)" ;;
    VERIFY:*) next="BUILD again with the verifier report once the blocker is cleared (unit $unit)" ;;
    REPLAN:start) next="eng-architect attacks the premise and rewrites plan.md, then round.sh $slug$uarg --replanned" ;;
    REPLAN:*) next="BUILD from the new plan" ;;
    PR:*|H3:*) next="merge: the human (L0) or eng-release-ops if the guard allows it at the project's level" ;;
    MERGE:*) next="WATCH: .engineering/watch.sh $slug" ;;
    REVERT:*) next="LEARN: find why it shipped broken and turn it into a check (/eng-correct), then a new intent for the fix" ;;
    WATCH:fail) next="decide: incident (runlog.sh incident $slug ...) or flaky; draft intent.md for a fix" ;;
    WATCH:*) next="done; close the task" ;;
    ESCALATE:*|INCIDENT:*) next="the human decides" ;;
    *) next="read the last brief and artifacts" ;;
  esac
  sd=.cursor/skills/eng-orchestrate/stages
  case "$next" in
    INTAKE*|INTENT*|H1*|RESTATE*) stage=$sd/intake.md ;;
    DESIGN*) stage=$sd/design.md ;;
    BUILD*|SIMPLIFY*|round.sh*|eng-architect*) stage=$sd/build.md ;;
    VERIFY*) stage=$sd/verify.md ;;
    PR*|merge*|WATCH*|LEARN*|decide*|done*) stage=$sd/release.md ;;
    *) stage=none ;;
  esac
  case "$node:$status" in VERIFY:ISSUES|VERIFY:BLOCKED|REPLAN:*) stage=$sd/verify.md ;; esac
  [ "$(sed -n 's/^phase: *//p' "$cfg" 2>/dev/null | head -1)" = greenfield ] && stage=$sd/greenfield.md
  return 0
}

write_state() { # slug: machine-readable state, rewritten from run.log on every add
  local slug=$1 l sdir rows last ts n fr to st sh ar lb bf spent f un
  l=$(logfile "$slug"); sdir="$root/.engineering/state"; mkdir -p "$sdir"
  rows=$(grep -v '^#' "$l" | tail -n +2)
  last=$(printf '%s\n' "$rows" | grep -v $'\tBRIEF\t' | grep -v $'\tBUDGET\t' | grep -v $'\tROUND\t' | tail -1)
  [ -n "$last" ] || last=$(printf '%s\n' "$rows" | tail -1)
  f() { printf '%s\n' "$last" | cut -f"$1"; }
  ts=$(f 1) n=$(f 2) fr=$(f 3) to=$(f 4) st=$(f 5) sh=$(f 7) ar=$(f 8) un=$(f 10); un=${un:-main}
  lb=$(find "$root/.engineering/work/$slug/briefs" -name '*.md' 2>/dev/null | sort | tail -1)
  bf="$sdir/$slug.budget"; spent=0; [ -f "$bf" ] && spent=$(awk -F'\t' '{s+=$3} END{print s+0}' "$bf")
  next_step "$n" "$st" "$slug" "$un"
  {
    echo "# written by runlog.sh from run.log; do not edit. Read this instead of the chat."
    echo "slug: $slug"
    echo "run_id: $(run_id "$slug")"
    echo "updated: $ts"
    echo "node: $n"
    echo "status: $st"
    echo "from: $(yq "$fr")"
    echo "to: $(yq "$to")"
    echo "sha: $(yq "$sh")"
    echo "unit: $un"
    echo "round: $(round_now "$slug" "$un")"
    echo "check_fails: $(check_now "$slug" "$un")"
    echo "artifact: $(yq "$ar")"
    echo "last_brief: $(yq "${lb#"$root"/}")"
    echo "tokens_spent: $spent"
    echo "tokens_budget: $(cap total_tokens 400000)"
    echo "next: $(yq "$next")"
    echo "stage_file: $(yq "$stage")"
  } > "$sdir/$slug.yaml"
}

state() {
  slug=$1; slug_ok "$slug"; [ -f "$(logfile "$slug")" ] || die "no run log for $slug"
  write_state "$slug"; cat "$root/.engineering/state/$slug.yaml"
}

incident() {
  slug=$1; shift; slug_ok "$slug"; note=${*:-}
  [ -n "$note" ] || die "incident needs a note: what broke, evidence"
  add "$slug" INCIDENT open --note "$note" >/dev/null
  c=$(git -C "$root" rev-parse --git-common-dir 2>/dev/null) || die "not a git repository"
  case $c in /*) ;; *) c="$root/$c" ;; esac
  printf '%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S%z)" "$slug" "$(clean "$note")" >> "$c/eng-incidents.log"
  echo "incident logged for $slug. Autonomy is now L0 for every merge until the human sets the level again (eng-autonomy set)."
}

revert() {
  slug=$1; what=${2:-}; shift; [ $# -gt 0 ] && shift; slug_ok "$slug"
  [ -n "$what" ] || die "revert needs the reverted SHA or PR: runlog.sh revert <slug> <sha|PR> [note]"
  add "$slug" REVERT "done" --artifact "$what" --note "${*:-reverted after merge}" >/dev/null
  echo "revert logged for $slug ($what). It counts against promotion in runlog.sh stats; turn the cause into a check (/eng-correct)."
}

catchup() {
  since=""
  [ "${1:-}" = --since ] && since=${2:-}
  if [ -z "$since" ]; then
    since=$(date -d '-24 hours' +%Y-%m-%dT%H:%M 2>/dev/null || date -v-24H +%Y-%m-%dT%H:%M 2>/dev/null || date +%Y-%m-%d)
  fi
  echo "Catch-up since $since (from run logs and git only; nothing estimated)"
  logs=()
  while IFS= read -r f; do logs+=("$f"); done < <(find "$root/.engineering/work" -name run.log 2>/dev/null | sort)
  if [ ${#logs[@]} -eq 0 ]; then echo "  no run logs"; else
  awk -F'	' -v since="$since" '
    FNR==1 { split(FILENAME, p, "/"); slug=p[length(p)-1]; order[++n]=slug }
    /^#/ || $1=="ts" { next }
    $2=="BRIEF" { next }
    { last[slug]=$2 ":" $5; lastart[slug]=$8 }
    substr($1,1,length(since)) >= since { moved[slug]++; if ($2=="VERIFY") v[slug]=$5 "@" $7; if ($2=="PR") pr[slug]=$8;
      if ($2=="MERGE") M++; if ($2=="REVERT") R++; if ($2=="INCIDENT") I++; if ($2=="ESCALATE") E++ }
    END {
      print "Tasks that moved:"
      for (i=1;i<=n;i++) { s=order[i]; if (moved[s]) printf "  %-24s %d entries, now %s%s%s\n", s, moved[s], last[s], (v[s]? ", last verify " v[s] : ""), (pr[s]? ", PR " pr[s] : "") }
      print "Needs you:"
      need=0
      for (i=1;i<=n;i++) { s=order[i]; split(last[s], ls, ":"); w=""
        if (ls[1]=="INTAKE" && ls[2]!="start" || ls[1]=="INTENT") w="approve the intent (merge its intent-only PR on GitHub)"
        else if (ls[1]=="RESTATE") w="confirm the restatement in chat"
        else if (ls[1]=="ESCALATE") w="escalated: read the run log and decide"
        else if (ls[1]=="PR" || ls[1]=="H3") w="review and merge the PR " lastart[s]
        else if (ls[1]=="INCIDENT") w="incident open: decide rollback or fix"
        else if (ls[1]=="VERIFY" && ls[2]=="BLOCKED") w="verifier blocked: unblock it"
        if (w!="") { printf "  %-24s %s\n", s, w; need++ } }
      if (!need) print "  nothing"
      printf "Totals since: merged %d, reverted %d, incidents %d, escalations %d\n", M, R, I, E }' "${logs[@]}"
  fi
  mainref=""; for b in origin/main main origin/master master; do git -C "$root" rev-parse -q --verify "$b" >/dev/null && { mainref=$b; break; }; done
  if [ -n "$mainref" ]; then
    echo "Commits on $mainref since: $(git -C "$root" log "$mainref" --since="$since" --oneline 2>/dev/null | wc -l | tr -d ' ') (reverts: $(git -C "$root" log "$mainref" --since="$since" --oneline --grep='^Revert ' --grep='This reverts commit' 2>/dev/null | wc -l | tr -d ' '))"
  fi
}

stats() {
  since=""
  [ "${1:-}" = --since ] && since=${2:-}
  auto=$(git -C "$root" show main:.engineering/autonomy.yaml 2>/dev/null || git -C "$root" show origin/main:.engineering/autonomy.yaml 2>/dev/null || git -C "$root" show master:.engineering/autonomy.yaml 2>/dev/null || cat "$root/.engineering/autonomy.yaml" 2>/dev/null)
  av() { v=$(printf '%s\n' "$auto" | sed -n "s/^$1: *\([^ #]*\).*/\1/p" | head -1); echo "${v:-$2}"; }
  [ -n "$since" ] || since=$(av since "")
  level=$(av level L0)
  logs=()
  while IFS= read -r f; do logs+=("$f"); done < <(find "$root/.engineering/work" -name run.log 2>/dev/null | sort)
  res="0 0 0 0 0 0 0 0 0"
  [ ${#logs[@]} -eq 0 ] || res=$(awk -F'\t' -v since="$since" '
    FNR==1 { if (seen) flush(); seen=1; first=""; issues=0; rep=0; esc=0; merged=0; autom=0; inc=0; v=0; rv=0 }
    /^#/ || $1=="ts" { next }
    since != "" && substr($1,1,length(since)) < since { next }
    $2=="VERIFY" { v=1; if (first=="") first=$5; if ($5=="ISSUES") issues++ }
    $2=="REPLAN" && $5=="start" { rep++ }
    $2=="ESCALATE" { esc++ }
    $2=="MERGE" { merged=1; if ($5=="auto") autom++ }
    $2=="INCIDENT" && merged { inc++ }
    $2=="REVERT" { rv++ }
    function flush() { if (v) { T++; if (first=="PASS") FP++; I+=issues } R+=rep; E+=esc; M+=merged; A+=autom; N+=inc; RV+=rv }
    END { if (seen) flush(); printf "%d %d %d %d %d %d %d %d %d\n", T, FP, I, R, E, M, A, N, RV }' "${logs[@]}")
  read -r T FP I R E M A N RV <<< "$res"
  rpct=0; [ "$M" -gt 0 ] && rpct=$((RV * 100 / M))
  pct=0; avg="0.0"
  if [ "$T" -gt 0 ]; then pct=$((FP * 100 / T)); avg=$(awk -v i="$I" -v t="$T" 'BEGIN{printf "%.1f", i/t}'); fi
  echo "Run-log stats${since:+ since $since} (computed from ${#logs[@]} run logs, nothing estimated)"
  echo "  tasks verified:            $T"
  echo "  PASS on first verify:      $FP ($pct%)"
  echo "  fix rounds (verify ISSUES): $I (avg $avg per task)"
  echo "  re-plans:                  $R"
  echo "  escalations:               $E"
  echo "  merged:                    $M (auto: $A)"
  echo "  incidents after merge:     $N"
  echo "  reverted after merge:      $RV ($rpct% of merged)"
  gr=$(git -C "$root" log main ${since:+--since="$since"} --oneline --grep='^Revert ' --grep='This reverts commit' 2>/dev/null | wc -l | tr -d ' ')
  [ "${gr:-0}" -le "$RV" ] || echo "  note: git log on main shows $gr revert commit(s); log each with runlog.sh revert <slug> <sha> so stats count it"
  cur=${level#L}; case $cur in [0-3]) ;; *) cur=0 ;; esac
  if [ "$cur" -ge 3 ]; then echo "Level: $level (highest). Nothing to recommend."; return 0; fi
  nx=$((cur + 1))
  dflt_tasks=(0 10 25 50); dflt_fp=(0 70 80 90); dflt_rv=(0 10 5 2)
  mt=$(av "promote_l${nx}_min_tasks" "${dflt_tasks[$nx]}"); mf=$(av "promote_l${nx}_min_first_pass" "${dflt_fp[$nx]}"); mi=$(av "promote_l${nx}_max_incidents" 0)
  mr=$(av "promote_l${nx}_max_revert_pct" "${dflt_rv[$nx]}")
  ok=1
  ck() { if [ "$1" = yes ]; then echo "  [met]     $2"; else echo "  [not met] $2"; ok=0; fi; }
  echo "Promotion check $level -> L$nx (thresholds from autonomy.yaml; the human decides):"
  ck "$([ "$T" -ge "$mt" ] && echo yes)" "at least $mt verified tasks (have $T)"
  ck "$([ "$pct" -ge "$mf" ] && echo yes)" "first-verify PASS rate at least $mf% (have $pct%)"
  ck "$([ "$N" -le "$mi" ] && echo yes)" "at most $mi incidents after merge (have $N)"
  ck "$([ "$rpct" -le "$mr" ] && echo yes)" "revert rate at most $mr% of merged (have $rpct%)"
  if [ $ok -eq 1 ]; then echo "Data supports L$nx. To raise it: eng-autonomy set L$nx (human only), commit on main."
  else echo "Stay at $level."; fi
}

agents() { # rework, first-pass and revert rate per agent, from run logs only
  since=""; [ "${1:-}" = --since ] && since=${2:-}
  logs=()
  while IFS= read -r f; do logs+=("$f"); done < <(find "$root/.engineering/work" -name run.log 2>/dev/null | sort)
  [ ${#logs[@]} -gt 0 ] || { echo "no run logs"; return 0; }
  echo "Per-agent stats${since:+ since $since} (computed from ${#logs[@]} run logs, nothing estimated)"
  awk -F'\t' -v since="$since" -v maxrv="$(cap agent_max_revert_pct 10)" -v maxrw="$(cap agent_max_rework_pct 100)" -v minn="$(cap agent_min_tasks 3)" '
    function flush(  b, v) {
      for (b in tb) { T[b]++; if (merged) M[b]++; if (rv) R[b]++; if (esc) E[b]++ }
      if (fvb != "") { V[fvb]++; if (fv == "PASS") FP[fvb]++ }
      for (v in vp) { VP[v]++; if (rv) VM[v]++ }
      split("", tb); split("", vp); lastb=""; fv=""; fvb=""; merged=0; rv=0; esc=0
    }
    FNR==1 { flush() }
    /^#/ || $1=="ts" { next }
    since != "" && substr($1,1,length(since)) < since { next }
    $2=="BUILD" { b=($3=="" ? "unknown" : $3); tb[b]=1; lastb=b; seen[b]=1 }
    $2=="VERIFY" { v=($3=="" ? "unknown" : $3); b=(lastb=="" ? "unknown" : lastb)
      if (fv=="") { fv=$5; fvb=b }
      if ($5=="ISSUES") { RW[b]++; seen[b]=1 }
      if ($5=="PASS") { vp[v]=1; vseen[v]=1 } }
    $2=="MERGE" { merged=1 }
    $2=="REVERT" { rv++ }
    $2=="ESCALATE" { esc=1 }
    END { flush()
      printf "Builders (who wrote the code):\n  %-22s %5s %10s %13s %7s %15s %9s  %s\n", "agent", "tasks", "first-pass", "rework", "merged", "reverted", "escalated", "flag"
      nb=0
      for (b in seen) { nb++; t=T[b]+0; fp=(V[b] ? int(FP[b]*100/V[b]) : 0); rw=RW[b]+0; m=M[b]+0; r=R[b]+0
        rp=(m ? int(r*100/m) : 0); rwp=(t ? int(rw*100/t) : 0); flag=""
        if (m >= minn && rp > maxrv) flag=flag "WATCH revert " rp "% > " maxrv "%; "
        if (t >= minn && rwp > maxrw) flag=flag "WATCH rework " rwp "% of tasks > " maxrw "%; "
        sub(/; $/, "", flag)
        if (flag=="") flag=(t < minn ? "few tasks (< " minn ")" : "ok")
        printf "  %-22s %5d %9d%% %6d (%3d%%) %7d %8d (%3d%%) %9d  %s\n", b, t, fp, rw, rwp, m, r, rp, E[b]+0, flag }
      if (!nb) print "  none (log BUILD with --from <agent>)"
      printf "Verifiers (who passed it):\n  %-22s %7s %22s  %s\n", "agent", "passed", "passed, then reverted", "flag"
      nv=0
      for (v in vseen) { nv++; p=VP[v]+0; mm=VM[v]+0; mp=(p ? int(mm*100/p) : 0)
        printf "  %-22s %7d %14d (%3d%%)  %s\n", v, p, mm, mp, (p >= minn && mp > maxrv ? "WATCH missed " mp "% > " maxrv "%" : (p < minn ? "few passes (< " minn ")" : "ok")) }
      if (!nv) print "  none"
      print "Rework = verify ISSUES on that agent'"'"'s build. Reverted = tasks reverted after merge (runlog.sh revert)."
      print "Fix rounds per task stay capped by round.sh: max_fix_rounds, then REPLAN, then ESCALATE to the human."
    }' "${logs[@]}"
}

cmd=${1:-}; [ $# -gt 0 ] && shift
case $cmd in
  add) [ $# -ge 3 ] || die "usage: runlog.sh add <slug> <NODE> <STATUS> [options]"; add "$@" ;;
  brief) [ $# -ge 1 ] || die "usage: runlog.sh brief <slug> --node N --from R --to R --input P --done C"; brief "$@" ;;
  resume) [ $# -ge 1 ] || die "usage: runlog.sh resume <slug>"; resume "$1" ;;
  state) [ $# -ge 1 ] || die "usage: runlog.sh state <slug>"; state "$1" ;;
  incident) [ $# -ge 1 ] || die "usage: runlog.sh incident <slug> <note>"; incident "$@" ;;
  revert) [ $# -ge 2 ] || die "usage: runlog.sh revert <slug> <sha|PR> [note]"; revert "$@" ;;
  catchup) catchup "$@" ;;
  stats) stats "$@" ;;
  agents) agents "$@" ;;
  *) sed -n '2,24p' "$0"; exit 64 ;;
esac
