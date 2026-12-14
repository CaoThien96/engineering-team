#!/usr/bin/env bash
# v0.5 approvals and the GitHub-first layer: method A (the exact file merged on <remote>/main), method B
# (chat, opt-in, low risk only), method C (eng-approve) still works, and the guard's new protections.
# A bare repo stands in for GitHub; "the human merges a PR" is a push to it from a separate clone.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = Thien\n\temail = t@example.com\n' > "$GIT_CONFIG_GLOBAL"
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'GH'
#!/bin/sh
[ "$1 $2" = "alias list" ] && exit 0
if [ "$1" = api ]; then case "$2" in *contents/*) [ -n "${GH_SHA:-}" ] && { echo "$GH_SHA"; exit 0; }; echo "HTTP 404" >&2; exit 1 ;; esac; fi
exit 0
GH
chmod +x "$tmp/bin/gh"; export PATH="$tmp/bin:$PATH"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
out_has() { desc=$1 pat=$2; shift 2; if "$@" 2>&1 | grep -q -- "$pat"; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc (no '$pat')"; fi; }
guard() { # expected cwd command
  out=$(jq -n --arg c "$3" --arg d "$2" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | "$kit/hooks/guard-shell.sh" 2>&1); rc=$?
  got=allow; [ $rc -eq 2 ] && got=deny
  if [ "$got" = "$1" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL guard expected $1 got $got: $3 :: $out"; fi
}
G() { python3 .engineering/hooks/guard.py "$@"; }

# ---- a project with a GitHub stand-in ----
git init -q --bare "$tmp/origin.git"
r=$tmp/app; mkdir -p "$r"; git -C "$r" init -q -b main
printf '{"name":"app","scripts":{"test":"node -e 0"}}\n' > "$r/package.json"
"$kit/scripts/onboard-project.sh" "$r" --risk low --owner thien >/dev/null 2>&1
t "onboard installs the eng-checks workflow by default" grep -q 'name: eng-checks' "$r/.github/workflows/eng-checks.yml"
t "workflow job is named eng-checks (the required context)" grep -q '^  eng-checks:' "$r/.github/workflows/eng-checks.yml"
t "workflow gets the node setup step" grep -q 'setup-node' "$r/.github/workflows/eng-checks.yml"
t "onboard --owner writes CODEOWNERS" grep -qx '\* @thien' "$r/.github/CODEOWNERS"
t "project.yaml names the GitHub remote and owner" sh -c "grep -q '^github_remote: origin' '$r/.engineering/project.yaml' && grep -q '^github_owner: \"thien\"' '$r/.engineering/project.yaml'"
t "chat-approve.sh installed" test -x "$r/.engineering/chat-approve.sh"
t "autonomy.yaml: chat approval off by default" grep -q '^chat_approval: disabled' "$r/.engineering/autonomy.yaml"
cd "$r" || exit 1
git add -A; git commit -qm onboard >/dev/null 2>&1
git remote add origin "$tmp/origin.git"; git push -q -u origin main >/dev/null 2>&1
git clone -q "$tmp/origin.git" "$tmp/human" 2>/dev/null
H() { git -C "$tmp/human" "$@" >/dev/null 2>&1; }
merge_pr() { # branch: the human merges a PR on GitHub (here: pushes the branch into main of the stand-in)
  git push -q origin "$1" >/dev/null 2>&1; H fetch -q origin; H checkout -q main; H merge -q --no-edit "origin/$1"; H push -q origin main
  git fetch -q origin
}

# ---- method A: intent merged on GitHub ----
git checkout -qb intent/login origin/main
mkdir -p .engineering/work/login
printf '# Intent: login\n\n## Problem\nUsers cannot log in.\n\n## Acceptance criteria\n- [ ] curl /login returns 200\n' > .engineering/work/login/intent.md
git add .engineering/work/login/intent.md
guard allow "$r" "git commit -m 'intent: login'"
git commit -qm 'intent: login' >/dev/null 2>&1
git checkout -qb eng/login
echo 'x' > app.js; git add app.js
guard deny "$r" "git commit -m 'code before the intent PR is merged'"
out_has "not approved while the intent PR is open" "is not on origin/main" G approval . intent login
nt "approval helper exits 1 before the merge" G approval . intent login
git reset -q app.js
merge_pr intent/login
git checkout -q -B eng/login origin/main; echo 'x' > app.js; git add app.js
t "approved once the exact intent is on origin/main" G approval . intent login
out_has "approval names method A" "merged on GitHub" G approval . intent login
guard allow "$r" "git commit -m 'code after the intent PR merged'"
t "check.sh gates PASS after the merge" sh -c "cd '$r' && .engineering/check.sh --fast 2>&1 | grep -q 'PASS  gates'"
git commit -qm code >/dev/null 2>&1
echo 'scope creep' >> .engineering/work/login/intent.md
out_has "edit after the merge voids it" "differs from the copy on origin/main" G approval . intent login
echo y >> app.js; git add app.js
guard deny "$r" "git commit -m 'code after an intent edit'"
git checkout -q -- .engineering/work/login/intent.md; git reset -q app.js; git checkout -q -- app.js

# H2 the same way: a security spec needs its own merged PR
printf '# Spec: login\n\n## Options considered\n| Option | Evidence | Cost and risk | Verdict |\n| --- | --- | --- | --- |\n| A: signed cookies | auth.py:12 | low | chosen |\n| B: server sessions | redis already deployed | medium | runner-up |\n\n## Risk classes\n- [x] security\n- [ ] migration\n' > .engineering/work/login/spec.md
echo z >> app.js; git add app.js
guard deny "$r" "git commit -m 'security change before the spec PR'"
git reset -q app.js; git checkout -q -- app.js
git stash -q -u; git checkout -qb spec/login origin/main; git stash pop -q
git add .engineering/work/login/spec.md; git commit -qm 'spec: login' >/dev/null 2>&1
merge_pr spec/login
git checkout -q eng/login; git rebase -q origin/main >/dev/null 2>&1
echo z >> app.js; git add app.js
guard allow "$r" "git commit -m 'security change after the spec PR merged'"
t "spec approval helper says merged" G approval . spec login
git commit -qm spec-code >/dev/null 2>&1

# a commit on local main only is not an approval (agents on the box can write local main)
git checkout -qb sneaky origin/main; mkdir -p .engineering/work/side
printf '# Intent: side\n\nDo something else.\n' > .engineering/work/side/intent.md
git add -A; git commit -qm 'intent on local only' >/dev/null 2>&1; git branch -qf main sneaky 2>/dev/null
git checkout -qb eng/side
nt "intent committed to local main only is not approved" G approval . intent side
git checkout -q eng/login; git branch -qf main origin/main; git branch -qD sneaky eng/side

# approval_github_verify: also ask GitHub (gh api) when the human turns it on
H checkout -q main; sed -i 's/^approval_github_verify: false/approval_github_verify: true/' "$tmp/human/.engineering/autonomy.yaml"
H commit -qam 'verify approvals on GitHub'; H push -q origin main; git fetch -q origin; git branch -qf main origin/main
git rebase -q origin/main >/dev/null 2>&1
out_has "gh_verify on: GitHub must confirm the file" "GitHub does not confirm" G approval . intent login
blob=$(git rev-parse origin/main:.engineering/work/login/intent.md)
t "gh_verify on: confirmed when gh returns the same blob" env GH_SHA="$blob" python3 .engineering/hooks/guard.py approval . intent login
H checkout -q main; sed -i 's/^approval_github_verify: true/approval_github_verify: false/' "$tmp/human/.engineering/autonomy.yaml"
H commit -qam 'verify off'; H push -q origin main; git fetch -q origin; git branch -qf main origin/main; git rebase -q origin/main >/dev/null 2>&1

# ---- method B: chat approval, opt-in ----
git checkout -q -b eng/dark origin/main; mkdir -p .engineering/work/dark
printf '# Intent: dark mode\n\n## Problem\nNo dark theme.\n' > .engineering/work/dark/intent.md
git add -A; git commit -qm 'intent: dark' >/dev/null 2>&1
CA() { .engineering/chat-approve.sh "$@"; }
nt "chat approval refused while off (default)" CA intent dark --by Thien --message-id m1 --quote "duyệt intent dark"
out_has "chat-allowed says off" "OFF" G chat-allowed .
H checkout -q main; sed -i 's/^chat_approval: disabled/chat_approval: enabled/' "$tmp/human/.engineering/autonomy.yaml"
H commit -qam 'enable chat approval'; H push -q origin main; git fetch -q origin
nt "enabled on origin/main but not local main: still off" G chat-allowed .
git branch -qf main origin/main
t "enabled on every copy of main: on" G chat-allowed .
sed -i 's/^risk_tier: low/risk_tier: medium/' .engineering/project.yaml
nt "chat approval refused above the allowed risk tier" CA intent dark --by Thien --message-id m1 --quote "duyệt intent dark"
git checkout -q -- .engineering/project.yaml
nt "missing message id refused" CA intent dark --by Thien --quote "duyệt intent dark"
nt "a paraphrase is not the owner's words" CA intent dark --by Thien --message-id m1 --quote "ok go ahead"
nt "the wrong slug is refused" CA intent dark --by Thien --message-id m1 --quote "duyệt intent login"
guard deny "$r" "echo forged >> .engineering/approvals.log"
echo c > theme.css; git add theme.css
guard deny "$r" "git commit -m 'code before chat approval'"
t "owner's exact words are recorded" CA intent dark --by Thien --message-id m42 --quote "Duyệt intent dark"
t "approvals.log has who, message id and the quote" grep -q $'\tintent\tdark\t[0-9a-f]*\tchat\tThien\tm42\tDuyệt intent dark$' .engineering/approvals.log
t "chat approval logged as H1 in run.log" grep -q $'\tH1\tThien\t.*\tapproved\t.*chat message m42' .engineering/work/dark/run.log
out_has "approval names the chat message" "in chat (message m42)" G approval . intent dark
git add .engineering/approvals.log .engineering/work/dark/run.log
guard allow "$r" "git commit -m 'code after chat approval, with the approval log'"
git commit -qm 'dark code' >/dev/null 2>&1
echo more >> .engineering/work/dark/intent.md
out_has "edit after the chat approval voids it" "changed after the chat approval" G approval . intent dark
git checkout -q -- .engineering/work/dark/intent.md
t "owner can revoke" CA revoke intent dark --by Thien --message-id m43
nt "revoked approval no longer counts" G approval . intent dark
H checkout -q main; sed -i 's/^chat_approval: enabled/chat_approval: disabled/' "$tmp/human/.engineering/autonomy.yaml"
H commit -qam 'chat off'; H push -q origin main; git fetch -q origin; git branch -qf main origin/main

# ---- method C still works next to A ----
t "eng-approve (terminal) still approves" python3 "$here/pty-answer.py" "approve dark" "$kit/scripts/approve.sh" intent dark --repo "$r"
out_has "approval names the terminal" "in a terminal" G approval . intent dark

# ---- guard: GitHub layer files and eng-github --apply are the human's ----
guard deny "$r" "eng-github --apply --owner thien"
guard deny "$r" "$kit/scripts/github-setup.sh --apply"
guard allow "$r" "eng-github --dry-run"
guard allow "$r" "eng-github check"
guard deny "$r" "echo 'on: push' > .github/workflows/eng-checks.yml"
guard deny "$r" "rm .github/CODEOWNERS"
guard deny "$r" "sed -i 's/thien/agent/' .github/CODEOWNERS"
echo '# x' >> .github/workflows/eng-checks.yml; git add .github/workflows/eng-checks.yml
guard deny "$r" "git commit -m 'loosen CI'"
git reset -q .github; git checkout -q -- .github
guard deny "$r" "gh api -X PUT repos/o/r/branches/main/protection --input p.json"

# ---- autonomy level: the stricter copy of main wins ----
git add -A; git commit -qm 'approval logs' >/dev/null 2>&1; git checkout -q main
sed -i 's/^level:.*/level: L1/; s/^since:.*/since: 2000-01-01/' .engineering/autonomy.yaml; git commit -qam 'L1 locally' >/dev/null 2>&1
out_has "local main L1 but origin/main L0: effective L0" "effective: L0" G level .
out_has "the guard says the copies disagree" "disagree" G level .
git push -q origin main >/dev/null 2>&1; git fetch -q origin
out_has "both copies L1: effective L1" "effective: L1" G level .

# ---- onboarding options ----
r2=$tmp/noci; mkdir -p "$r2"; git -C "$r2" init -q -b main
"$kit/scripts/onboard-project.sh" "$r2" --no-ci >/dev/null 2>&1
t "--no-ci skips the workflow" test ! -e "$r2/.github/workflows/eng-checks.yml"
mkdir -p "$r2/.github/workflows"; echo 'name: mine' > "$r2/.github/workflows/eng-checks.yml"
"$kit/scripts/onboard-project.sh" "$r2" >/dev/null 2>&1
t "re-onboard keeps an existing workflow" grep -qx 'name: mine' "$r2/.github/workflows/eng-checks.yml"
out_has "without --owner onboarding says CODEOWNERS is missing" "no .github/CODEOWNERS" "$kit/scripts/onboard-project.sh" "$r2"
r3=$tmp/wtrepo; mkdir -p "$r3"; git -C "$r3" init -q -b main; git -C "$r3" commit -q --allow-empty -m init
git -C "$r3" worktree add -q "$tmp/wt" -b side >/dev/null 2>&1
"$kit/scripts/onboard-project.sh" "$tmp/wt" >/dev/null 2>&1
t "onboarding a worktree puts pre-commit in the hooks dir git uses" test -x "$r3/.git/hooks/pre-commit"

echo "approval tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
