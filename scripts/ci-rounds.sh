#!/usr/bin/env bash
# CI proof that the fix-round rules were followed: reads .engineering/work/<slug>/run.log of the PR branch
# (never .engineering/state, which is gitignored) and fails when a round was skipped or the code moved after the PASS.
# Usage: .engineering/ci-rounds.sh [--ci]
# Env:   ENG_BRANCH  the PR branch (default: the checked-out branch); only <branch_prefix><slug> branches are checked
#        ENG_BASE    the PR base (R6 walks ENG_BASE..head)
#        ENG_HEAD    the PR head commit (default HEAD; in a pull_request run HEAD is a merge commit, so CI passes the real head)
# Rules (run.log columns: ts node from to status round sha artifact note unit; unit missing = main):
#   R1  every VERIFY ISSUES of a unit is followed by a ROUND, REPLAN start or ESCALATE line of that unit before its next VERIFY or BUILD line
#   R2  ROUND lines of a unit are numbered n=1,2,3.. in order (numbering restarts after that unit's REPLAN done, as round.sh does);
#       a unit has at most caps.max_fix_rounds + caps.max_fix_rounds_after_replan ROUND lines; the slug at most caps.max_total_fix_rounds
#   R3  every ROUND line has a VERIFY ISSUES of its unit before it that no earlier ROUND/REPLAN/ESCALATE already answered
#   R4  the last VERIFY line of the log is PASS and no unit's last VERIFY line is ISSUES or BLOCKED
#   R5  X = sha of the last VERIFY PASS: it resolves, is an ancestor of the head, and every file changed from X to the head is
#       under .engineering/work/<slug>/ (committing the run log moves the head, so the exact head SHA is not required)
#   R7  the Builder's CHECK lines per unit are numbered c=1..n, restarting after each BUILD brief line of that unit (and after its REPLAN
#       done/reset); at most caps.max_check_fail_rounds (default 3) per attempt (overflow is a REPLAN start or ESCALATE line, never a
#       CHECK line); at most caps.max_total_check_fails (default 9) CHECK lines in the task
#   R6  append-only history: for every commit C in ENG_BASE..head (merged-in commits included) and EVERY parent P of C, if the run log
#       exists in P it exists in C and its first lines (all of P's file) are byte-identical; only appended lines are allowed
#       (reads git objects, no checkout; ENG_BASE defaults to origin/main, then main, then master)
#       Not detectable: a log edited and committed only once (delete before the first commit), amend or rebase before the push.
#   Baseline (kit-upgrade): a `# kit-upgrade` comment line marks where judging starts. For R1, R2, R3, R4, R5 and R7, every data
#       row before the last `# kit-upgrade` line in the file is ignored (numbering and caps restart after it). With no marker,
#       the whole file is judged (un-upgraded checkouts). For R6, a commit C is checked only when C's log contains a
#       `# kit-upgrade` line or a parent already has the marker; commits whose log in C and all parents has no marker are
#       skipped with no failure (pre-upgrade history). Once the marker exists, R6 still requires append-only including keeping it.
# Exit 0 prints "ci-rounds: ok"; any failed rule exits 1 and prints the rule and the log line.
set -u
case "${1:-}" in ""|--ci) ;; *) echo "usage: ci-rounds.sh [--ci]" >&2; exit 64 ;; esac
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cd "$root" || exit 1
cfg=.engineering/project.yaml
cap() { v=$(sed -n "s/^  $1: *\([0-9][0-9]*\).*/\1/p" "$cfg" 2>/dev/null | head -1); echo "${v:-$2}"; }
prefix=$(sed -n 's/^  branch_prefix: *"\{0,1\}\([^"]*\)"\{0,1\}.*/\1/p' "$cfg" 2>/dev/null | head -1); prefix=${prefix:-eng/}
branch=${ENG_BRANCH:-$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)}
case "$branch" in "$prefix"?*) ;; *) echo "ci-rounds: not an eng branch, skipped ($branch)"; exit 0 ;; esac
slug=${branch#"$prefix"}
case "$slug" in *[!A-Za-z0-9._-]*) echo "ci-rounds: FAIL branch $branch: task slug may use letters, digits, . _ - only" >&2; exit 1 ;; esac
log=.engineering/work/$slug/run.log
if [ ! -f "$log" ]; then
  echo "ci-rounds: FAIL no run log: $log is missing on branch $branch (every task branch commits its run log)" >&2; exit 1
fi
max_fix=$(cap max_fix_rounds 2); max_after=$(cap max_fix_rounds_after_replan 1); max_total=$(cap max_total_fix_rounds 4); max_check=$(cap max_check_fail_rounds 3); max_total_check=$(cap max_total_check_fails 9)

# Last kit-upgrade baseline line (0 = none: judge the whole file for R1-R5/R7)
bl=$(grep -n '^# kit-upgrade' "$log" 2>/dev/null | tail -1 | cut -d: -f1 || true); bl=${bl:-0}

out=$(awk -F'\t' -v mf="$max_fix" -v ma="$max_after" -v mt="$max_total" -v mc="$max_check" -v mtc="$max_total_check" -v bl="$bl" '
  function fail(rule, u, msg, l) { printf "ci-rounds: FAIL %s (unit %s): %s\n    %s\n", rule, u, msg, l; bad = 1 }
  NR <= bl { next }
  /^#/ || $1 == "ts" { next }
  {
    l = $0; gsub(/\t/, " | ", l); l = "run.log line " NR ": " l
    node = $2; st = $5; u = ($10 == "" ? "main" : $10)
    if (node == "VERIFY") {
      if (pend[u] != "") { fail("R1", u, "VERIFY ISSUES has no ROUND, REPLAN start or ESCALATE line before the next VERIFY", pend[u]); pend[u] = "" }
      if (st == "ISSUES") pend[u] = l
      lastv[u] = st; lastvl[u] = l; lastg = st; lastgl = l; nv++
      if (st == "PASS") passsha = $7
    } else if (node == "BUILD") {
      if (pend[u] != "") { fail("R1", u, "VERIFY ISSUES has no ROUND, REPLAN start or ESCALATE line before the next BUILD", pend[u]); pend[u] = "" }
    } else if (node == "ROUND") {
      if (pend[u] == "") fail("R3", u, "ROUND without an unanswered VERIFY ISSUES of this unit before it", l)
      pend[u] = ""
      n = -1; if (match($9, /(^| )n=[0-9]+/)) { nn = substr($9, RSTART, RLENGTH); sub(/^.*n=/, "", nn); n = nn + 0 }
      if (!(u in expn)) expn[u] = 1
      if (n != expn[u]) fail("R2", u, "ROUND is numbered " n ", expected " expn[u], l)
      expn[u]++; cnt[u]++; tot++
      if (cnt[u] > mf + ma) fail("R2", u, "more than " (mf + ma) " ROUND lines for one unit (max_fix_rounds " mf " + max_fix_rounds_after_replan " ma ")", l)
      if (tot > mt) fail("R2", u, "more than " mt " ROUND lines in the task (max_total_fix_rounds)", l)
    } else if (node == "CHECK") {
      c = -1; if (match($9, /(^| )c=[0-9]+/)) { cc = substr($9, RSTART, RLENGTH); sub(/^.*c=/, "", cc); c = cc + 0 }
      if (!(u in expc)) expc[u] = 1
      if (c != expc[u]) fail("R7", u, "CHECK is numbered " c ", expected " expc[u], l)
      expc[u]++; ccnt[u]++; ctot++
      if (ccnt[u] > mc) fail("R7", u, "more than " mc " CHECK lines in one BUILD attempt (max_check_fail_rounds); the overflow must be a REPLAN start or ESCALATE", l)
      if (ctot > mtc) fail("R7", u, "more than " mtc " CHECK lines in the task (max_total_check_fails)", l)
    } else if (node == "BRIEF" && $9 == "BUILD") { expc[u] = 1; ccnt[u] = 0
    } else if (node == "REPLAN" && st == "start") { pend[u] = ""
    } else if (node == "ESCALATE") { pend[u] = ""
    } else if (node == "REPLAN" && (st == "done" || st == "reset")) { expn[u] = 1; expc[u] = 1; ccnt[u] = 0 }
  }
  END {
    for (u in pend) if (pend[u] != "") fail("R1", u, "VERIFY ISSUES has no ROUND, REPLAN start or ESCALATE line after it", pend[u])
    if (nv == 0) fail("R4", "-", "the run log has no VERIFY line", "")
    else if (lastg != "PASS") fail("R4", "-", "the last VERIFY line is " lastg ", not PASS", lastgl)
    for (u in lastv) if (lastv[u] != "PASS" && lastvl[u] != lastgl) fail("R4", u, "the last VERIFY line of this unit is " lastv[u] ", not PASS", lastvl[u])
    print "PASSSHA " passsha
    exit bad
  }' "$log"); rc=$?
printf '%s\n' "$out" | grep -v '^PASSSHA ' >&2
fail=0; [ $rc -eq 0 ] || fail=1
x=$(printf '%s\n' "$out" | sed -n 's/^PASSSHA //p' | tail -1)
head=${ENG_HEAD:-HEAD}
if [ -z "$x" ]; then
  echo "ci-rounds: FAIL R5: no VERIFY PASS in $log, so there is no verified SHA to compare the head with" >&2; fail=1
elif ! git rev-parse --verify -q "$x^{commit}" >/dev/null 2>&1; then
  echo "ci-rounds: FAIL R5: the VERIFY PASS sha $x does not resolve in this repository" >&2; fail=1
elif ! git merge-base --is-ancestor "$x" "$head" 2>/dev/null; then
  echo "ci-rounds: FAIL R5: the VERIFY PASS sha $x is not an ancestor of the head ($head); the code was verified on another history, re-verify" >&2; fail=1
else
  changed=$(git diff --name-only "$x" "$head" 2>/dev/null | grep -v "^\.engineering/work/$slug/" || true)
  if [ -n "$changed" ]; then
    echo "ci-rounds: FAIL R5: files changed after the VERIFY PASS at $x; re-verify the new head (only .engineering/work/$slug/ may change after the PASS):" >&2
    printf '%s\n' "$changed" | head -10 | sed 's/^/    /' >&2; fail=1
  fi
fi
# R6: the run log only ever grows, commit by commit and parent by parent
base=${ENG_BASE:-}
if [ -z "$base" ]; then for b in origin/main main origin/master master; do git rev-parse -q --verify "$b^{commit}" >/dev/null 2>&1 && { base=$b; break; }; done; fi
if [ -z "$base" ] || ! git rev-parse -q --verify "$base^{commit}" >/dev/null 2>&1; then
  echo "ci-rounds: FAIL R6: cannot resolve the base (${ENG_BASE:-no origin/main, main or master}); check out with fetch-depth 0 and pass ENG_BASE" >&2; fail=1
else
  t6=$(mktemp -d); trap 'rm -rf "$t6"' EXIT
  has_marker() { grep -q '^# kit-upgrade' "$1" 2>/dev/null; }
  for c in $(git rev-list "$base..$head" 2>/dev/null); do
    # Skip pre-upgrade history: only enforce when C or a parent already carries the kit-upgrade marker
    marked=0
    if git cat-file -e "$c:$log" 2>/dev/null; then
      git show "$c:$log" > "$t6/c" 2>/dev/null && has_marker "$t6/c" && marked=1
    fi
    if [ $marked -eq 0 ]; then
      for p in $(git rev-list --parents -n 1 "$c" | cut -d' ' -f2-); do
        git cat-file -e "$p:$log" 2>/dev/null || continue
        git show "$p:$log" > "$t6/p" 2>/dev/null && has_marker "$t6/p" && { marked=1; break; }
      done
    fi
    [ $marked -eq 1 ] || continue
    for p in $(git rev-list --parents -n 1 "$c" | cut -d' ' -f2-); do
      git cat-file -e "$p:$log" 2>/dev/null || continue
      if ! git cat-file -e "$c:$log" 2>/dev/null; then
        echo "ci-rounds: FAIL R6: commit $c deletes $log, which exists in its parent $p (the run log is append-only)" >&2; fail=1; continue
      fi
      git show "$p:$log" > "$t6/p"; git show "$c:$log" > "$t6/c"
      psize=$(wc -c < "$t6/p" | tr -d ' ')
      if ! cmp -s -n "$psize" "$t6/p" "$t6/c" || [ "$(wc -c < "$t6/c" | tr -d ' ')" -lt "$psize" ]; then
        line=$(cmp -n "$psize" "$t6/p" "$t6/c" 2>&1 | sed -n 's/.*line \([0-9][0-9]*\).*/\1/p' | head -1)
        [ -n "$line" ] || line=$(( $(wc -l < "$t6/c" | tr -d ' ') + 1 ))
        echo "ci-rounds: FAIL R6: commit $c changed the run log of its parent $p; first changed line $line of $log (only appended lines are allowed)" >&2; fail=1
      fi
    done
  done
fi
[ $fail -eq 0 ] || exit 1
echo "ci-rounds: ok ($slug)"
