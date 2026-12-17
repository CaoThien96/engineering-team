#!/usr/bin/env bash
# shellcheck disable=SC1010  # "done" is a run-log status word here
# ci-rounds.sh: the CI proof of the fix-round rules R1..R7, read from run.log in a temp git repo with real commits.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
export ENG_REGISTRY="$tmp/registry.yaml"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
# fails_with <desc> <pattern>: ci-rounds exits 1 and says <pattern>
fails_with() { desc=$1 pat=$2; out=$(ENG_BRANCH=eng/demo "$CI" --ci 2>&1); rc=$?
  if [ $rc -eq 1 ] && grep -q -- "$pat" <<< "$out"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc: exit $rc, want 1 with '$pat': $out"; fi; }
passes() { desc=$1; out=$(ENG_BRANCH=eng/demo "$CI" --ci 2>&1); rc=$?
  if [ $rc -eq 0 ] && grep -q '^ci-rounds: ok' <<< "$out"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc: exit $rc: $out"; fi; }

n=0
newrepo() { # -> $r: main with project.yaml and src/a.js; branch eng/demo; $X = the code commit (short sha)
  n=$((n+1)); r=$tmp/r$n; mkdir -p "$r/.engineering/work/demo" "$r/src"; git -C "$r" init -q -b main
  printf 'name: demo\ncaps:\n  max_fix_rounds: 2\n  max_replans: 1\n  max_fix_rounds_after_replan: 1\n' > "$r/.engineering/project.yaml"
  cp "$kit/scripts/ci-rounds.sh" "$r/.engineering/"; echo 'v1' > "$r/src/a.js"; echo ev > "$r/.engineering/work/demo/ev.md"
  git -C "$r" add -A; git -C "$r" commit -qm code; X=$(git -C "$r" rev-parse --short=12 HEAD)
  git -C "$r" checkout -q -b eng/demo; cd "$r" || exit 1; CI=.engineering/ci-rounds.sh; LOG=.engineering/work/demo/run.log
  printf '# run-log v1\trun_id=demo-20261217\tproject=demo\n# kit-upgrade 0.7.4\tbaseline\t2026-12-17T00:00:00+00:00\trounds before this line are not judged by ci-rounds R1-R5/R7\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
}
row() { # node status [unit] [note] [sha]
  printf '2026-12-17T10:00:00+0700\t%s\t\t\t%s\t0\t%s\t\t%s\t%s\n' "$1" "$2" "${5:-$X}" "${4:-}" "${3-main}" >> "$LOG"; }
seal() { git add -A; git commit -qm "run log"; }

# --- a clean run: ISSUES, ROUND, BUILD, PASS at the code commit, then only the run log is committed
newrepo; row BUILD done a; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row BUILD done a; row VERIFY PASS a; seal
passes "clean log passes"
mkdir -p .engineering/work/demo/briefs; echo pr > .engineering/work/demo/pr.md; seal
passes "files under .engineering/work/<slug>/ changed after the PASS sha still pass"
echo 'v2' > src/a.js; seal
fails_with "R5: src/ changed after the PASS sha fails and says re-verify" "R5.*re-verify"
out=$(ENG_BRANCH=eng/demo $CI 2>&1); t "R5 names the changed file" grep -q 'src/a.js' <<< "$out"
# non-eng branch and missing log
t "non-eng branch is skipped (exit 0)" bash -c "ENG_BRANCH=feature/x $CI --ci | grep -q 'not an eng branch, skipped'"
t "main is skipped" bash -c "ENG_BRANCH=main $CI --ci | grep -q 'not an eng branch, skipped'"
newrepo; rm "$LOG"; seal
fails_with "eng branch without run.log fails" "no run log"
# R1
newrepo; row BUILD done a; row VERIFY ISSUES a; row BUILD done a; row VERIFY PASS a; seal
fails_with "R1: ISSUES followed by BUILD with no ROUND fails" "R1"
newrepo; row VERIFY ISSUES a; row VERIFY PASS a; seal
fails_with "R1: ISSUES followed by VERIFY with no ROUND fails" "R1"
newrepo; row VERIFY ISSUES a; seal
fails_with "R1: ISSUES at the end with no ROUND fails" "R1"
newrepo; row VERIFY ISSUES a; row ROUND done b "unit=b n=1"; row VERIFY PASS a; seal
fails_with "R1: a ROUND of another unit does not answer the ISSUES" "R1 (unit a)"
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY ISSUES a; row REPLAN start a "unit=a"; row REPLAN done a "unit=a"; row VERIFY PASS a; seal
passes "R1: REPLAN start answers an ISSUES"
# R2
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=2"; row VERIFY PASS a; seal
fails_with "R2: first ROUND numbered 2 fails" "R2.*numbered 2, expected 1"
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a"; row VERIFY PASS a; seal
fails_with "R2: ROUND without n= fails" "R2"
newrepo
for i in 1 2 3 4; do row VERIFY ISSUES a; row ROUND done a "unit=a n=$i"; done; row VERIFY PASS a; seal
fails_with "R2: more than max_fix_rounds + after_replan (3) ROUND lines for one unit fails" "R2.*more than 3 ROUND lines for one unit"
newrepo
for u in a b c; do for i in 1 2; do row VERIFY ISSUES $u; row ROUND done $u "unit=$u n=$i"; done; row VERIFY PASS $u; done; seal
fails_with "R2: more than max_total_fix_rounds (4) ROUND lines in the task fails" "R2.*more than 4 ROUND lines in the task"
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY ISSUES a; row ROUND done a "unit=a n=2"; row VERIFY ISSUES a; row REPLAN start a "unit=a"
row REPLAN done a "unit=a"; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal
passes "R2: numbering restarts at 1 after REPLAN done (3 rounds, within caps)"
# R3
newrepo; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal
fails_with "R3: ROUND with no VERIFY ISSUES before it fails" "R3"
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row ROUND done a "unit=a n=2"; row VERIFY PASS a; seal
fails_with "R3: a second ROUND for one ISSUES fails" "R3.*unit a"
newrepo; row VERIFY ISSUES a; row ROUND done b "unit=b n=1"; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal
fails_with "R3: a ROUND of unit b cannot ride on unit a's ISSUES" "R3.*unit b"
# R4
newrepo; row VERIFY PASS a; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; seal
fails_with "R4: last VERIFY is ISSUES fails" "R4.*not PASS"
newrepo; row VERIFY PASS a; row VERIFY BLOCKED a; seal
fails_with "R4: last VERIFY is BLOCKED fails" "R4"
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY PASS b; seal
fails_with "R4: unit a's last VERIFY is ISSUES although unit b passed last" "R4 (unit a)"
newrepo; row BUILD done a; seal
fails_with "R4: no VERIFY line at all fails" "R4.*no VERIFY"
# R5
newrepo; row VERIFY PASS a x deadbeef0000; seal
fails_with "R5: a PASS sha that does not resolve fails" "R5.*does not resolve"
newrepo; git checkout -q -b other main; echo o > o.txt; git add -A; git commit -qm other; Y=$(git rev-parse --short=12 HEAD); git checkout -q eng/demo
row VERIFY PASS a x "$Y"; seal
fails_with "R5: a PASS sha that is not an ancestor of the head fails" "R5.*not an ancestor"
newrepo; row VERIFY PASS a; seal; echo v3 > src/a.js; git add -A; git commit -qm "after"; row NOTE done a; seal
fails_with "R5: code changed after the PASS fails even when the run log is also committed later" "R5"
newrepo; row VERIFY PASS a; seal; git checkout -q -b "pr-merge" ; git checkout -q main; echo m > main-only.txt; git add -A; git commit -qm "main moved"
git checkout -q eng/demo
t "ENG_HEAD is used instead of HEAD (a merge checkout would include main's files)" bash -c "git checkout -q -b merged && git merge -q main -m merge && ENG_HEAD=eng/demo ENG_BRANCH=eng/demo $CI --ci | grep -q '^ci-rounds: ok'"
nt "without ENG_HEAD the merged checkout fails R5 (main-only.txt changed)" bash -c "ENG_BRANCH=eng/demo $CI --ci"
# R7: the Builder's CHECK lines are numbered per unit and capped
ck() { row CHECK fail "$1" "unit=$1 c=$2"; }
newrepo; ck a 1; ck a 2; ck a 3; row VERIFY PASS a; seal
passes "R7: an honest CHECK flow (c=1..3) passes"
newrepo; ck a 1; ck a 3; row VERIFY PASS a; seal
fails_with "R7: a skipped number fails" "R7.*numbered 3, expected 2"
newrepo; ck a 2; row VERIFY PASS a; seal
fails_with "R7: numbering that does not start at 1 fails" "R7.*numbered 2, expected 1"
newrepo; ck a 1; ck a 1; row VERIFY PASS a; seal
fails_with "R7: a repeated number fails" "R7.*numbered 1, expected 2"
newrepo; row CHECK fail a "unit=a"; row VERIFY PASS a; seal
fails_with "R7: a CHECK line without c= fails" "R7.*numbered -1"
newrepo; ck a 1; ck a 2; ck a 3; ck a 4; row VERIFY PASS a; seal
fails_with "R7: more than 3 CHECK lines in one attempt fails" "R7.*more than 3 CHECK lines in one BUILD attempt"
newrepo; ck a 1; ck a 2; ck a 3; row REPLAN start a "unit=a"; row REPLAN done a "unit=a"; ck a 1; row VERIFY PASS a; seal
passes "R7: numbering restarts after REPLAN done"
newrepo; ck a 1; ck a 2; ck a 3; row BRIEF done a BUILD; ck a 1; ck a 2; row VERIFY PASS a; seal
passes "R7: numbering restarts after a BUILD brief line of the same unit"
newrepo; ck a 1; ck a 2; ck a 3; row BRIEF done a BUILD; ck a 4; row VERIFY PASS a; seal
fails_with "R7: after a BUILD brief the numbering must restart at 1" "R7.*numbered 4, expected 1"
newrepo; ck a 1; ck a 2; ck a 3; row BRIEF done b BUILD; ck a 1; row VERIFY PASS a; seal
fails_with "R7: a BUILD brief of another unit does not restart unit a" "R7.*numbered 1, expected 4"
newrepo; ck a 1; ck b 1; ck a 2; ck b 2; row VERIFY PASS a; row VERIFY PASS b; seal
passes "R7: units are numbered independently"
newrepo; ck a 1; ck a 2; ck a 3; row REPLAN start a "unit=a"; row REPLAN reset a "unit=a"; ck a 1; row VERIFY PASS a; seal
passes "R7: a human REPLAN reset restarts the numbering"
newrepo; for u in a b c d; do ck $u 1; ck $u 2; ck $u 3; done; row VERIFY PASS a; seal
fails_with "R7: more than 9 CHECK lines in the task fails" "R7.*more than 9 CHECK lines in the task"
newrepo; printf 'caps:\n  max_check_fail_rounds: 2\n  max_total_check_fails: 4\n' >> .engineering/project.yaml; ck a 1; ck a 2; ck a 3; row VERIFY PASS a; seal
fails_with "R7: the caps come from project.yaml (2 per attempt)" "R7.*more than 2 CHECK lines"
newrepo; printf 'caps:\n  max_check_fail_rounds: 2\n  max_total_check_fails: 4\n' >> .engineering/project.yaml; ck a 1; ck a 2; ck b 1; ck b 2; ck c 1; row VERIFY PASS a; seal
fails_with "R7: the total cap comes from project.yaml (4)" "R7.*more than 4 CHECK lines in the task"
# R6: the run log is append-only, commit by commit and parent by parent
newrepo; row BUILD done a; seal; row VERIFY ISSUES a; seal; row ROUND done a "unit=a n=1"; row BUILD done a; seal; row VERIFY PASS a; seal
passes "R6: an append-only history of several commits passes"
newrepo; row BUILD done a; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row BUILD done a; row VERIFY PASS a; seal
grep -v -e $'\tVERIFY\t.*ISSUES' -e $'\tROUND\t' "$LOG" > "$tmp/pruned"; cp "$tmp/pruned" "$LOG"; seal
fails_with "R6: a later commit that deletes an ISSUES + ROUND pair fails" "R6.*changed the run log"
out=$(ENG_BRANCH=eng/demo $CI 2>&1); t "R6 names the commit, the parent and the first changed line" bash -c "grep -Eq 'commit [0-9a-f]{40} changed the run log of its parent [0-9a-f]{40}; first changed line 5' <<< \"\$0\"" "$out"
t "the pruned log alone satisfies R1..R5 (only R6 fails)" bash -c "! grep -E 'FAIL R[1-5]' <<< \"\$0\"" "$out"
newrepo; row BUILD done a; row VERIFY PASS a; seal; sed -i '4s/\tdone\t/\tstart\t/' "$LOG"; seal
fails_with "R6: a commit that edits a middle line fails" "R6.*first changed line 4"
newrepo; row BUILD done a; row VERIFY PASS a; seal; cp "$LOG" "$tmp/keep"; git rm -q "$LOG"; git commit -qm "drop log"; cp "$tmp/keep" "$LOG"; seal
fails_with "R6: a commit that deletes run.log fails even if it is restored later" "R6.*deletes"
newrepo; row BUILD done a; row VERIFY PASS a; seal; git checkout -q -b side main
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"; row NOTE done a "another history"; git add -A; git commit -qm "side log"
git checkout -q eng/demo; git merge -q -s ours side -m "merge side" 2>/dev/null
fails_with "R6: a merge whose second parent carries a different run.log fails" "R6.*changed the run log of its parent"
newrepo; row BUILD done a; seal; git checkout -q main; echo m > main-only.txt; git add -A; git commit -qm "main moved"; git checkout -q eng/demo
git merge -q main -m "merge main" 2>/dev/null; echo v2 > src/a.js; git add -A; git commit -qm "code after merge"; X=$(git rev-parse --short=12 HEAD); row VERIFY PASS a; seal
passes "R6: a merge from main that does not touch run.log passes"
newrepo; row BUILD done a; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal; good=$(git rev-parse HEAD)
grep -v -e $'\tVERIFY\t.*ISSUES' -e $'\tROUND\t' "$LOG" > "$tmp/pruned"; cp "$tmp/pruned" "$LOG"; seal
t "ENG_HEAD honored: the head commit is bad, so the default fails R6" bash -c "! ENG_BRANCH=eng/demo $CI --ci"
t "ENG_HEAD honored: judging the good commit passes (the later commit is outside the range)" bash -c "ENG_BRANCH=eng/demo ENG_HEAD=$good $CI --ci | grep -q '^ci-rounds: ok'"
t "ENG_BASE is honored: a base after the bad commit leaves nothing to compare" bash -c "ENG_BRANCH=eng/demo ENG_BASE=HEAD $CI --ci | grep -q '^ci-rounds: ok'"
t "workflow template checks out with fetch-depth 0 (R6 walks the history)" grep -q 'fetch-depth: 0' "$kit/templates/ci/eng-checks.yml"
# an old 9-column log (no unit column) is read as unit main
newrepo
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\n' > "$LOG"
printf '2026-12-17T10:00:00+0700\tVERIFY\t\t\tISSUES\t0\t%s\t\t\n2026-12-17T10:00:01+0700\tROUND\t\t\tdone\t1\t%s\t\tunit=main n=1\n2026-12-17T10:00:02+0700\tVERIFY\t\t\tPASS\t1\t%s\t\t\n' "$X" "$X" "$X" >> "$LOG"; seal
passes "9-column log without a unit column is treated as unit main"
printf '2026-12-17T10:00:03+0700\tVERIFY\t\t\tISSUES\t1\t%s\t\t\n' "$X" >> "$LOG"; seal
fails_with "9-column log: unanswered ISSUES for main fails" "R1 (unit main)"
# the real flow: runlog.sh + round.sh write the log, ci-rounds reads it
newrepo; cp "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" .engineering/; rm "$LOG"; echo '.engineering/state/' > .gitignore; git add -A; git commit -qm tools; X=$(git rev-parse --short=12 HEAD)
RL=.engineering/runlog.sh
$RL add demo BUILD done --from eng-builder --unit a >/dev/null; $RL add demo VERIFY ISSUES --from eng-verifier --unit a >/dev/null; $RL add demo BUILD done --from eng-builder --unit a >/dev/null
$RL add demo VERIFY PASS --from eng-verifier --unit a --artifact .engineering/work/demo/ev.md --sha "$X" >/dev/null; seal
passes "log written by runlog.sh/round.sh passes"
newrepo; cp "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" .engineering/; rm "$LOG"; git add -A; git commit -qm tools -q; X=$(git rev-parse --short=12 HEAD)
for i in 1 2 3; do $RL add demo VERIFY ISSUES --from eng-verifier --unit a >/dev/null 2>&1; done; seal
fails_with "log of three ISSUES on one unit (REPLAN pending, no PASS) fails" "R4"
# state files are never read: a counter file does not influence the verdict
newrepo; row VERIFY ISSUES a; row VERIFY PASS a; seal; mkdir -p .engineering/state; printf 'phase=build\nn=1\n' > .engineering/state/demo.a.rounds
fails_with "state files are ignored (R1 still fails)" "R1"
# Baseline (kit-upgrade): rows before the last # kit-upgrade line are ignored for R1-R5/R7; R6 skips pre-marker history
newrepo
# rewrite the log: ISSUES with no ROUND before the marker, clean PASS after
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
row VERIFY ISSUES a
printf '# kit-upgrade 0.7.4\tbaseline\t2026-12-17T00:00:00+00:00\trounds before this line are not judged by ci-rounds R1-R5/R7\n' >> "$LOG"
row BUILD done a; row VERIFY PASS a; seal
passes "baseline: ISSUES with no ROUND before the marker + PASS after passes"
newrepo
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\n# kit-upgrade 0.7.4\tbaseline\t2026-12-17T00:00:00+00:00\trounds before this line are not judged by ci-rounds R1-R5/R7\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
row VERIFY ISSUES a; row VERIFY PASS a; seal
fails_with "baseline: ISSUES without ROUND after the marker fails R1" "R1"
# R6: pre-marker history that deleted lines is skipped
newrepo
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal
# delete the ISSUES+ROUND pair (would fail R6 if judged) — still no marker
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
row VERIFY PASS a; seal
passes "baseline: R6 does not fail on a pre-marker history that deleted lines"
# R6: post-marker delete still fails
newrepo; row VERIFY ISSUES a; row ROUND done a "unit=a n=1"; row VERIFY PASS a; seal
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\n# kit-upgrade 0.7.4\tbaseline\t2026-12-17T00:00:00+00:00\trounds before this line are not judged by ci-rounds R1-R5/R7\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
row VERIFY PASS a; seal
fails_with "baseline: R6 still fails if a post-marker commit deletes a line" "R6.*changed the run log"
# R7: CHECK lines before the marker do not affect numbering
newrepo
printf '# run-log v1\trun_id=demo-20261217\tproject=demo\nts\tnode\tfrom\tto\tstatus\tround\tsha\tartifact\tnote\tunit\n' > "$LOG"
ck a 9; ck a 9
printf '# kit-upgrade 0.7.4\tbaseline\t2026-12-17T00:00:00+00:00\trounds before this line are not judged by ci-rounds R1-R5/R7\n' >> "$LOG"
ck a 1; row VERIFY PASS a; seal
passes "baseline: R7 numbering ignores CHECK lines before the marker"

# onboarding: ci-rounds.sh installed, wired into the workflow, run log is not gitignored
o=$tmp/onboarded; mkdir -p "$o"; git -C "$o" init -q -b main; printf '{"name":"app","scripts":{"test":"node -e 0"}}\n' > "$o/package.json"
"$kit/scripts/onboard-project.sh" "$o" --risk low >/dev/null 2>&1
t "onboard installs an executable ci-rounds.sh" test -x "$o/.engineering/ci-rounds.sh"
t "installed ci-rounds.sh is the kit's" cmp -s "$kit/scripts/ci-rounds.sh" "$o/.engineering/ci-rounds.sh"
t "workflow template runs ci-rounds.sh --ci after the project checks" bash -c "awk '/Project checks/{a=NR} /ci-rounds.sh --ci/{b=NR} END{exit !(a && b && b>a)}' '$kit/templates/ci/eng-checks.yml'"
t "workflow passes ENG_BASE, ENG_BRANCH and ENG_HEAD to it" bash -c "grep -q 'ENG_BRANCH: \${{ github.head_ref || github.ref_name }}' '$kit/templates/ci/eng-checks.yml' && grep -q 'ENG_BASE:' '$kit/templates/ci/eng-checks.yml' && grep -q 'ENG_HEAD:' '$kit/templates/ci/eng-checks.yml'"
t "onboarded workflow has the ci-rounds step" grep -q 'ci-rounds.sh --ci' "$o/.github/workflows/eng-checks.yml"
t "onboard log line names ci-rounds" bash -c "'$kit/scripts/onboard-project.sh' '$o' --risk low 2>&1 | grep -q 'ci-rounds'"
t "engineering .gitignore is only state/, evidence/, evals/results/" bash -c "[ \"\$(cat '$o/.engineering/.gitignore')\" = \"\$(printf 'state/\nevidence/\nevals/results/')\" ]"
mkdir -p "$o/.engineering/work/x"; echo l > "$o/.engineering/work/x/run.log"
nt "run.log is not gitignored" git -C "$o" check-ignore -q .engineering/work/x/run.log
nt ".engineering/work is not gitignored" git -C "$o" check-ignore -q .engineering/work/x/anything
t ".engineering/state is gitignored" git -C "$o" check-ignore -q .engineering/state/x.rounds
# the guard keeps agents from editing the script that judges them
gj() { jq -n --arg c "$1" --arg d "$o" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1; }
if gj "echo 'exit 0' > .engineering/ci-rounds.sh"; then failn=$((failn+1)); echo "FAIL guard denies writing ci-rounds.sh"; else pass=$((pass+1)); fi
echo "ci-rounds tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
