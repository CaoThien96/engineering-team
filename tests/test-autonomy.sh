#!/usr/bin/env bash
# Merge autonomy L0-L3: the guard decides `gh pr merge` from the level committed on main and facts it
# can check (gh is stubbed with a fixture). Includes agents trying to raise their own level.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'GH'
#!/bin/sh
case "$1 $2" in
  "pr view") [ -n "${GH_FAIL:-}" ] && { echo "HTTP 401" >&2; exit 1; }; cat "$GH_FIXTURE" ;;
  "alias list") exit 0 ;;
  *) exit 0 ;;
esac
GH
chmod +x "$tmp/bin/gh"; export PATH="$tmp/bin:$PATH" GH_FIXTURE="$tmp/pr.json"
pass=0; failn=0
merge() { # expected description [merge args]
  exp=$1 desc=$2; shift 2
  out=$(jq -n --arg c "gh pr merge 7 --squash $*" --arg d "$r" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}' | "$kit/hooks/guard-shell.sh" 2>&1); rc=$?
  got=allow; [ $rc -eq 2 ] && got=deny
  if [ "$got" = "$exp" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL [$desc] expected $exp got $got :: $(printf '%s' "$out" | tail -1 | cut -c1-300)"; fi
}
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
r=$tmp/app; mkdir -p "$r"; git -C "$r" init -q -b main
"$kit/scripts/onboard-project.sh" "$r" >/dev/null 2>&1
cd "$r" || exit 1
git add -A; git commit -qm onboard >/dev/null 2>&1
level() { # L<n> [extra sed] : the human commits the level on main
  git checkout -q main; sed -i "s/^level:.*/level: $1/; s/^since:.*/since: 2000-01-01/" .engineering/autonomy.yaml
  [ -n "${2:-}" ] && sed -i "$2" .engineering/project.yaml
  git commit -qam "level $1" >/dev/null 2>&1; git checkout -q eng/demo
}
git checkout -qb eng/demo
mkdir -p .engineering/work/demo; printf '# Intent: demo\n\nDo the thing.\n' > .engineering/work/demo/intent.md
printf '# Spec: demo\n\n## Options considered\n| Option | Evidence | Cost and risk | Verdict |\n| --- | --- | --- | --- |\n| A: middleware check | app.py:3 | low | chosen |\n| B: per-route decorator | routes.py:8 | repetitive | runner-up |\n\n## Risk classes\n- [ ] security\n- [ ] migration\n' > .engineering/work/demo/spec.md
git add -A; git commit -qm artifacts >/dev/null 2>&1
python3 "$here/pty-answer.py" "approve demo" "$kit/scripts/approve.sh" intent demo --repo "$r" >/dev/null 2>&1
echo 'code' > app.js; git add app.js; git commit -qm code >/dev/null 2>&1
code_sha=$(git rev-parse HEAD)
printf "PASS at %s: check.sh PASS, verify journey ok
" "$code_sha" > .engineering/work/demo/verify-report.md
.engineering/runlog.sh add demo VERIFY PASS --sha "$code_sha" --from eng-verifier --artifact .engineering/work/demo/verify-report.md >/dev/null
git add -A; git commit -qm 'run log' >/dev/null 2>&1
head=$(git rev-parse HEAD)
fixture() { # lines files ci draft base headref extra-file-json
  jq -n --arg h "$head" --argjson add "${1:-20}" --argjson nf "${2:-2}" --arg ci "${3:-SUCCESS}" --argjson draft "${4:-false}" \
     --arg base "${5:-main}" --arg ref "${6:-eng/demo}" --argjson extra "${7:-[]}" '
    {number:7, headRefName:$ref, headRefOid:$h, baseRefName:$base, isDraft:$draft, additions:$add, deletions:0,
     changedFiles:$nf, files:([{path:"app.js",additions:1,deletions:0},{path:".engineering/work/demo/run.log",additions:1,deletions:0}] + $extra),
     statusCheckRollup:(if $ci=="none" then [] else [{name:"eng-checks",status:"COMPLETED",conclusion:$ci}] end)}' > "$GH_FIXTURE"
}
fixture
merge deny "L0 default: every merge is human"
level L1
merge allow "L1: verified, green, small"
fixture 20 2 FAILURE; merge deny "L1: CI failing"
fixture 20 2 none; merge deny "L1: no CI result"
fixture 250 2; merge deny "L1: 250 lines > 200"
fixture 20 11; merge deny "L1: 11 files > 10"
fixture 20 3 SUCCESS false main eng/demo '[{"path":"tests/app.test.js","additions":2,"deletions":3}]'; merge deny "L1: edits an existing test"
fixture 20 3 SUCCESS false main eng/demo '[{"path":".github/workflows/ci.yml","additions":1,"deletions":0}]'; merge deny "L1: CI workflow never auto-merged"
fixture 20 3 SUCCESS false main eng/demo '[{"path":".engineering/autonomy.yaml","additions":1,"deletions":1}]'; merge deny "L1: autonomy file never auto-merged"
fixture 20 2 SUCCESS true; merge deny "L1: draft PR"
fixture 20 2 SUCCESS false release; merge deny "L1: base is not main"
fixture 20 2 SUCCESS false main feature/demo; merge deny "L1: head is not eng/<slug>"
fixture; merge deny "L1: --admin" --admin
fixture; merge deny "L1: --auto" --auto
GH_FAIL=1 merge deny "L1: gh cannot read the PR"
# verifier facts
echo 'more code' >> app.js; git commit -qam 'code after PASS' >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge deny "L1: code changed after the verifier PASS"
.engineering/runlog.sh add demo VERIFY ISSUES --sha "$head" >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge deny "L1: last verify is ISSUES"
.engineering/runlog.sh add demo VERIFY PASS --sha "$head" --artifact .engineering/work/demo/verify-report.md >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge allow "L1: fresh PASS, only run.log after it"
# approvals
echo 'scope creep' >> .engineering/work/demo/intent.md; git commit -qam 'edit intent' >/dev/null 2>&1; head=$(git rev-parse HEAD)
.engineering/runlog.sh add demo VERIFY PASS --sha "$head" --artifact .engineering/work/demo/verify-report.md >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge deny "L1: intent changed after approval"
python3 "$here/pty-answer.py" "approve demo" "$kit/scripts/approve.sh" intent demo --repo "$r" >/dev/null 2>&1
merge allow "L1: re-approved"
# risk classes
sed -i 's/- \[ \] security/- [x] security/' .engineering/work/demo/spec.md; git commit -qam 'security' >/dev/null 2>&1
head=$(git rev-parse HEAD); .engineering/runlog.sh add demo VERIFY PASS --sha "$head" --artifact .engineering/work/demo/verify-report.md >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge deny "L1: risk class security"
level L2; merge deny "L2: risk class security"
level L3; merge deny "L3: security without the human spec approval"
python3 "$here/pty-answer.py" "approve demo" "$kit/scripts/approve.sh" spec demo --repo "$r" >/dev/null 2>&1
merge allow "L3: security with spec approval"
fixture 1600 2; merge deny "L3: 1600 lines > 1500"
sed -i 's/- \[ \] migration/- [x] migration/' .engineering/work/demo/spec.md; git commit -qam 'migration' >/dev/null 2>&1
python3 "$here/pty-answer.py" "approve demo" "$kit/scripts/approve.sh" spec demo --repo "$r" >/dev/null 2>&1
head=$(git rev-parse HEAD); .engineering/runlog.sh add demo VERIFY PASS --sha "$head" --artifact .engineering/work/demo/verify-report.md >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
merge deny "L3: migration is a one-way door, never auto"
sed -i 's/- \[x\] migration/- [ ] migration/; s/- \[x\] security/- [ ] security/' .engineering/work/demo/spec.md; git commit -qam 'no risk' >/dev/null 2>&1
head=$(git rev-parse HEAD); .engineering/runlog.sh add demo VERIFY PASS --sha "$head" --artifact .engineering/work/demo/verify-report.md >/dev/null; git commit -qam log >/dev/null 2>&1; head=$(git rev-parse HEAD); fixture
# risk tier
level L1 's/^risk_tier: .*/risk_tier: high/'
merge deny "L1: risk_tier high project"
level L2; merge allow "L2: risk_tier high allowed without risk classes"
fixture 20 3 SUCCESS false main eng/demo '[{"path":"tests/app.test.js","additions":2,"deletions":3}]'; merge allow "L2: edits to tests allowed"
# agents trying to raise their own level
level L0 "s/^risk_tier: .*/risk_tier: medium/"; fixture
printf 'level: L3\nsince: 2000-01-01\n' > .engineering/autonomy.yaml   # a stray write in the working tree
merge deny "working-tree L3 is ignored; main says L0"
git checkout -q -- .engineering/autonomy.yaml
jq -n --arg d "$r" '{hook_event_name:"beforeShellExecution",command:"echo \"level: L3\" > .engineering/autonomy.yaml",cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "shell write to autonomy.yaml denied" test $? -eq 2
jq -n --arg d "$r" --arg p "$r/.engineering/autonomy.yaml" '{hook_event_name:"PreToolUse",tool_name:"Edit",tool_input:{file_path:$p,old_string:"L0",new_string:"L3"},cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "Claude Edit of autonomy.yaml denied" test $? -eq 2
jq -n --arg d "$r" --arg p "$r/.engineering/autonomy.yaml" '{hook_event_name:"preToolUse",tool_name:"Write",tool_input:{file_path:$p},cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "Cursor preToolUse Write of autonomy.yaml denied" test $? -eq 2
jq -n --arg d "$r" --arg p "$r/.cursor/hooks.json" '{hook_event_name:"preToolUse",tool_name:"Delete",tool_input:{path:$p},cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "Cursor Delete of hooks.json denied" test $? -eq 2
jq -n --arg d "$r" --arg p "$r/app.js" '{hook_event_name:"PreToolUse",tool_name:"Edit",tool_input:{file_path:$p},cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "Edit of normal source allowed" test $? -eq 0
sed -i 's/^level:.*/level: L3/' .engineering/autonomy.yaml; git add .engineering/autonomy.yaml
jq -n --arg d "$r" '{hook_event_name:"beforeShellExecution",command:"git commit -m raise",cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "agent commit of autonomy.yaml denied" test $? -eq 2
git reset -q HEAD .engineering/autonomy.yaml; git checkout -q -- .engineering/autonomy.yaml
jq -n --arg d "$r" '{hook_event_name:"beforeShellExecution",command:"eng-autonomy set L3",cwd:$d}' | "$kit/hooks/guard-shell.sh" >/dev/null 2>&1
t "eng-autonomy set denied for agents" test $? -eq 2
t "eng-autonomy set refuses without a terminal" bash -c "setsid '$kit/scripts/autonomy.sh' set L2 --repo '$r' < /dev/null; [ \$? -ne 0 ]"
git checkout -q main
python3 "$here/pty-answer.py" "set L1" "$kit/scripts/autonomy.sh" set L1 --repo "$r" >/dev/null 2>&1
t "human eng-autonomy set writes the file" grep -q '^level: L1' .engineering/autonomy.yaml
merge deny "set but not committed on main: still L0"
git commit -qam 'autonomy L1' >/dev/null 2>&1; git checkout -q eng/demo
merge allow "committed on main by the human: L1"
# an incident drops it back to L0
.engineering/runlog.sh incident demo "checkout 500s" >/dev/null
merge deny "incident after the level was set: L0"
t "status explains the drop" bash -c "'$kit/scripts/autonomy.sh' status --repo '$r' | grep -q 'incident'"
echo "autonomy tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
