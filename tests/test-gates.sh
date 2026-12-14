#!/usr/bin/env bash
# Gate H1/H2 enforcement: eng-approve, the guard's commit gate, check.sh gates and risk classes.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = Thien\n\temail = t@example.com\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
has() { grep -q -- "$2" "$1"; }
guard() { # expected cwd command
  out=$(jq -n --arg c "$3" --arg d "$2" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | "$kit/hooks/guard-shell.sh" 2>&1); rc=$?
  got=allow; [ $rc -eq 2 ] && got=deny
  if [ "$got" = "$1" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard expected $1 got $got: $3 :: $out"; fi
}
approve() { # kind slug -> approves on a pty, as the human would
  python3 "$here/pty-answer.py" "approve ${2:-project}" "$kit/scripts/approve.sh" "$1" ${2:+"$2"} --repo "$r"
}

r=$tmp/app; mkdir -p "$r"; git -C "$r" init -q -b main
printf '{"name":"app","scripts":{"test":"node -e 0"}}\n' > "$r/package.json"
"$kit/scripts/onboard-project.sh" "$r" >/dev/null 2>&1
t "onboard turns the intent gate on" has "$r/.engineering/project.yaml" '^  intent_approval: human'
t "onboard writes autonomy L0" has "$r/.engineering/autonomy.yaml" '^level: L0'
git -C "$r" add -A && git -C "$r" commit -qm onboard >/dev/null 2>&1
git -C "$r" checkout -qb eng/login
mkdir -p "$r/.engineering/work/login"
printf '# Intent: login\n\n## Problem\nUsers cannot log in.\n' > "$r/.engineering/work/login/intent.md"
echo 'x' > "$r/app.js"

# artifact-only commits are allowed before approval; code is not
git -C "$r" add .engineering/work/login/intent.md
guard allow "$r" "git commit -m 'draft intent'"
git -C "$r" commit -qm 'draft intent' >/dev/null 2>&1
git -C "$r" add app.js
guard deny "$r" "git commit -m 'code before approval'"
t "check.sh fails gates before approval" sh -c "cd '$r' && ! .engineering/check.sh >/dev/null 2>&1"
t "check.sh names the gate" sh -c "cd '$r' && .engineering/check.sh 2>&1 | grep -q 'FAIL  gates: intent not approved'"

# the agent cannot approve
guard deny "$r" "eng-approve intent login"
guard deny "$r" "$kit/scripts/approve.sh intent login"
t "approve.sh refuses without a terminal" sh -c "setsid '$kit/scripts/approve.sh' intent login --repo '$r' < /dev/null; [ \$? -ne 0 ]"
t "piped yes is refused" sh -c "echo 'approve login' | setsid '$kit/scripts/approve.sh' intent login --repo '$r'; [ \$? -ne 0 ]"
nt "wrong answer does not approve" python3 "$here/pty-answer.py" "yes" "$kit/scripts/approve.sh" intent login --repo "$r"

# the human approves on a terminal
t "human approves on a pty" approve intent login
t "approval stored outside the work tree" test -f "$r/.git/eng-approvals/login.intent"
t "approval logged as H1 in run.log" grep -q $'\tH1\t.*\tapproved\t' "$r/.engineering/work/login/run.log"
guard allow "$r" "git commit -m 'code after approval'"
t "check.sh passes gates after approval" sh -c "cd '$r' && .engineering/check.sh 2>&1 | grep -q 'PASS  gates'"
guard deny "$r" "echo forged > .git/eng-approvals/login.intent"

# editing intent voids the approval
echo 'scope creep' >> "$r/.engineering/work/login/intent.md"
guard deny "$r" "git commit -m 'after intent edit'"
t "gate says it changed" sh -c "cd '$r' && python3 .engineering/hooks/guard.py gate . eng/login | grep -q 'changed after it was approved'"
approve intent login >/dev/null 2>&1

# H2: a marked risk class needs the spec approved
printf '# Spec: login\n\n## Options considered\n| Option | Evidence | Cost and risk | Verdict |\n| --- | --- | --- | --- |\n| A: signed cookies | auth.py:12 | low | chosen |\n| B: server sessions | redis already deployed | medium | runner-up |\n\n## Risk classes\n- [x] security\n- [ ] migration\n' > "$r/.engineering/work/login/spec.md"
guard deny "$r" "git commit -m 'security change without H2'"
t "spec approval" approve spec login
guard allow "$r" "git commit -m 'security change with H2'"

# commits on a branch without the task prefix are refused (code), allowed (artifacts)
git -C "$r" stash -q -u; git -C "$r" checkout -qb feature-x; git -C "$r" stash pop -q
guard deny "$r" "git commit -am 'no task branch'"

# risk classes: migrations need the mark
git -C "$r" checkout -q eng/login 2>/dev/null || true
mkdir -p "$r/db/migrations"; echo 'alter table' > "$r/db/migrations/001.sql"
printf '# Spec: login\n\n## Options considered\n| Option | Evidence | Cost and risk | Verdict |\n| --- | --- | --- | --- |\n| A: signed cookies | auth.py:12 | low | chosen |\n| B: server sessions | redis already deployed | medium | runner-up |\n\n## Risk classes\n- [x] security\n- [ ] migration\n' > "$r/.engineering/work/login/spec.md"
approve spec login >/dev/null 2>&1
t "check.sh fails an unmarked migration" sh -c "cd '$r' && .engineering/check.sh 2>&1 | grep -q 'FAIL  risk classes: migration'"
sed -i 's/- \[ \] migration/- [x] migration/' "$r/.engineering/work/login/spec.md"
t "marked migration passes the risk check" sh -c "cd '$r' && .engineering/check.sh 2>&1 | grep -q 'PASS  risk classes'"
t "re-marking voids the spec approval" sh -c "cd '$r' && .engineering/check.sh 2>&1 | grep -q 'FAIL  gates: spec approval'"

# gate off for v0.3 project.yaml without intent_approval
r2=$tmp/old; mkdir -p "$r2"; git -C "$r2" init -q -b main; "$kit/scripts/onboard-project.sh" "$r2" >/dev/null 2>&1
sed -i '/intent_approval/d' "$r2/.engineering/project.yaml"; git -C "$r2" add -A; git -C "$r2" commit -qm x >/dev/null 2>&1; git -C "$r2" checkout -qb feature
echo y > "$r2/f.txt"; git -C "$r2" add f.txt
guard allow "$r2" "git commit -m 'old project without the gate'"
t "onboard warns when the gate is off" sh -c "'$kit/scripts/onboard-project.sh' '$r2' 2>&1 | grep -q 'intent gate is off'"

# greenfield: docs/intent.md with key project
"$kit/scripts/new-project.sh" gf --dir "$tmp" >/dev/null 2>&1
g=$tmp/gf; git -C "$g" checkout -qb eng/skeleton; echo 'x' > "$g/main.txt"; git -C "$g" add main.txt
guard deny "$g" "git commit -m skeleton"
sed -i 's/<short title>/gf/; s/^Status: draft.*/Status: ready for approval/; s/^TODO: //' "$g/docs/intent.md"
r=$g approve intent >/dev/null 2>&1
t "greenfield approval key is project" test -f "$g/.git/eng-approvals/project.intent"
guard allow "$g" "git commit -m skeleton"

echo "gate tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
