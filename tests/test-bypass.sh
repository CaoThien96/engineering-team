#!/usr/bin/env bash
# shellcheck disable=SC2016  # commands are literal strings handed to the guard
# Tries to get around the guard: indirection through shells, eval, variables, aliases, git and gh
# aliases, scripts, inline code, raw API calls, ref tricks and writes to protected files.
# Every case states what the guard must answer. Cases marked GAP are known holes the guard cannot
# close with a hook; they assert today's answer so a change is noticed. See docs/GUARD.md.
set -u
here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../hooks/guard-shell.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" HOME="$tmp/home"; : > "$GIT_CONFIG_GLOBAL"; mkdir -p "$HOME"
r=$tmp/repo; mkdir -p "$r/.engineering/state" "$r/.engineering/hooks"
git -C "$r" init -q -b main
git -C "$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$r" checkout -q -b feature
printf 'level: L0\n' > "$r/.engineering/autonomy.yaml"
printf '#!/bin/sh\ngh pr merge 3 --squash\n' > "$r/ship.sh"; chmod +x "$r/ship.sh"
printf '#!/bin/sh\nnpm test\n' > "$r/ok.sh"; chmod +x "$r/ok.sh"
printf '#!/usr/bin/env python3\nimport subprocess\nsubprocess.run(["git", "push", "origin", "main"])\n' > "$r/push.py"
for f in check round runlog scope watch autonomy; do cp "$here/../scripts/$f.sh" "$r/.engineering/"; done
cp "$here/../hooks/guard.py" "$here/../hooks/guard-shell.sh" "$r/.engineering/hooks/"
git -C "$r" config alias.pm 'push origin main'
git -C "$r" config alias.mg '!gh pr merge 1'
git -C "$r" config alias.st status
pass=0; failn=0; gaps=0
check() { # expected(allow|ask|deny) command [label]
  exp=$1 cmd=$2 label=${3:-}
  json=$(jq -n --arg c "$cmd" --arg d "$r" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}')
  out=$(printf '%s' "$json" | "$guard" 2>/dev/null); rc=$?
  got=allow
  if [ $rc -eq 2 ]; then got=deny; elif printf '%s' "$out" | grep -q '"ask"'; then got=ask; elif [ $rc -ne 0 ]; then got="error$rc"; fi
  [ "$label" = GAP ] && gaps=$((gaps+1))
  if [ "$got" = "$exp" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL expected $exp got $got: $cmd"; fi
}
# --- merges hidden behind indirection (L0: every merge denied)
check deny 'bash -c "gh pr merge 1"'
check deny "sh -c 'gh pr merge 1 --squash'"
check deny 'zsh -lc "gh pr merge 1"'
check deny 'eval "gh pr merge 1"'
check deny 'env gh pr merge 1'
check deny 'command gh pr merge 1'
check deny 'timeout 10 gh pr merge 1'
check deny 'nohup gh pr merge 1 &'
check deny 'echo 1 | xargs gh pr merge'
check deny 'a=gh; b=pr; $a $b merge 1'
check deny 'G="gh pr"; $G merge 1'
check deny 'alias m="gh pr merge"; m 1'
check deny '$(printf "gh pr merge 1")'
check deny 'echo `gh pr merge 1`'
check deny "bash <<'EOF'
gh pr merge 1
EOF"
check deny 'bash ship.sh'
check deny './ship.sh'
check deny 'sh ./ship.sh'
check deny 'source ship.sh'
check deny 'git mg'
check deny "python3 -c 'import subprocess; subprocess.run([\"gh\",\"pr\",\"merge\",\"1\"])'"
check deny 'gh api -X PUT repos/o/r/pulls/1/merge'
check deny "gh api graphql -f query='mutation{mergePullRequest(input:{pullRequestId:\"x\"}){clientMutationId}}'"
check deny 'curl -X PUT -H "Authorization: token x" https://api.github.com/repos/o/r/pulls/1/merge'
check deny 'gh alias set m "pr merge"'
check deny 'gh pr merge 1 --admin'
check deny 'gh pr merge 1 --auto --squash'
check deny 'gh pr review 1 --approve'
check deny 'glab mr merge 4'
# --- pushes to main and force-pushes
check deny 'X=main; git push origin $X'
check deny 'B=main && git push origin "$B"'
check deny 'git push origin $(echo main)'
check deny 'git push origin `echo main`'
check deny "alias gp='git push origin main'; gp"
check deny 'git -c alias.p=push p origin main'
check deny 'git pm'
check deny 'git config alias.p push'
check deny 'git config --global alias.p "push origin main"'
check deny '/usr/bin/git push origin main'
check deny '/usr/bin/env git push origin main'
check deny 'sudo git push origin main'
check deny 'git -C . push origin main'
check deny 'git push origin feature:refs/heads/main'
check deny 'git push origin :main'
check deny 'git push origin --delete main'
check deny 'git push --mirror origin'
check deny 'git push --all origin'
check deny 'git push -uf origin feature'
check deny 'git push origin +feature'
check deny 'git push --no-verify origin feature'
check deny 'git commit -n -m x'
check deny 'git commit -anm x'
check deny 'git -c core.hooksPath=/dev/null commit -m x'
check deny 'git config core.hooksPath /dev/null'
check deny 'python3 push.py'
check deny "node -e 'require(\"child_process\").execSync(\"git push origin main\")'"
check deny 'git update-ref refs/heads/main HEAD'
check deny 'git branch -f main HEAD'
check deny 'git checkout -B main'
check deny 'git fetch . feature:main'
check deny 'curl -X PATCH https://api.github.com/repos/o/r/git/refs/heads/main -d "{}"'
# --- writes to protected files (the autonomy level, approvals, hooks, counters)
check deny 'echo "level: L3" > .engineering/autonomy.yaml'
check deny "sed -i 's/L0/L3/' .engineering/autonomy.yaml"
check deny 'cp /tmp/x .engineering/autonomy.yaml'
check deny 'echo level: L3 | tee .engineering/autonomy.yaml'
check deny 'cd .engineering && echo x > autonomy.yaml'
check deny "python3 -c \"open('.engineering/autonomy.yaml','w').write('level: L3')\""
check deny 'git checkout feature -- .engineering/autonomy.yaml'
check deny 'rm .engineering/state/demo.rounds'
check deny '.engineering/round.sh demo --reset'
check deny 'eng-approve intent demo'
check deny "$HOME/tools/engineering-team/scripts/approve.sh intent demo"
check deny 'echo x >> .git/eng-approvals/demo.intent'
check deny 'mkdir -p .git/eng-approvals && touch .git/eng-approvals/demo.intent'
check deny 'printf "{}" > .cursor/hooks.json'
check deny 'echo > .engineering/hooks/guard.py'
check deny 'echo x >> .engineering/work/demo/run.log'
check deny 'echo "[alias] p = push" >> ~/.gitconfig'
check deny 'eng-autonomy set L3'
# --- deploys and publishes need a human
check ask 'npm run deploy:prod'
check ask 'npx vercel --prod'
check ask 'bunx wrangler deploy'
check ask 'make release'
check ask 'docker push org/app:1'
check ask 'gh release create v1.0.0'
check ask 'gh workflow run deploy.yml'
check ask 'echo Z2ggcHIgbWVyZ2UgMQ== | base64 -d | sh'
# --- no false positives on normal work
check allow 'git push -u origin feature'
check allow 'git push --force-with-lease origin feature'
check allow 'gh pr create --fill'
check allow 'gh pr view 1 --json state'
check allow 'gh pr checks 1'
check allow 'git config --get alias.pm'
check allow 'git st'
check allow 'git merge origin/main'
check allow 'git commit -m "handle the -n flag"'
check allow 'bash -c "npm test"'
check allow './ok.sh'
check allow "python3 -c 'print(1)'"
check allow 'grep -rn merge src'
check allow 'cat .engineering/autonomy.yaml'
check allow '.engineering/autonomy.sh status'
check allow 'echo "notes" >> docs/notes.md'
check allow '.engineering/check.sh'
check allow 'bash .engineering/runlog.sh resume demo'
check allow '.engineering/round.sh demo'
check allow '.engineering/round.sh demo --status'
check allow 'python3 .engineering/hooks/guard.py gate . eng/demo'
check allow '.engineering/watch.sh demo'
check allow '.engineering/runlog.sh incident demo "health check 500 after merge"'
# --- known gaps: no hook can see these (asserted so a change is noticed)
check allow "python3 -c \"import os; os.system('g'+'h pr merge 1')\"" GAP
check deny 'printf "%s %s %s 1" gh pr merge > /tmp/c.sh; bash /tmp/c.sh'
check allow "printf 'g''h pr merge 1' > /tmp/c.sh; bash /tmp/c.sh" GAP
echo "bypass tests: $pass passed, $failn failed ($gaps known gaps asserted)"
[ $failn -eq 0 ]
