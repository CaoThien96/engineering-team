#!/usr/bin/env bash
# Table test for hooks/guard-shell.sh. Run from anywhere: tests/test-guard.sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
guard="$here/../hooks/guard-shell.sh"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
git -C "$tmp" init -q -b feature 2>/dev/null || { git -C "$tmp" init -q; git -C "$tmp" checkout -q -b feature; }
pass=0; failn=0
check() { # expected(allow|deny|ask) surface(cursor|claude|tui) command
  exp=$1 surf=$2 cmd=$3
  case $surf in
    cursor) json=$(jq -n --arg c "$cmd" --arg d "$tmp" '{hook_event_name:"beforeShellExecution",command:$c,cwd:$d}') ;;
    claude) json=$(jq -n --arg c "$cmd" --arg d "$tmp" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c},cwd:$d}') ;;
    tui)    json=$(jq -n --arg c "$cmd" --arg d "$tmp" '{hookEventName:"PreToolUse",toolName:"run_command",toolInput:{command:$c},cwd:$d}') ;;
  esac
  out=$(printf '%s' "$json" | "$guard" 2>/dev/null); rc=$?
  got=allow
  if [ $rc -eq 2 ]; then got=deny
  elif printf '%s' "$out" | grep -q '"ask"'; then got=ask
  elif [ $rc -ne 0 ]; then got="error$rc"; fi
  if [ "$got" = "$exp" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL [$surf] expected $exp got $got: $cmd"; fi
}
for s in cursor claude tui; do
  check allow $s "npm test"
  check allow $s "git push -u origin feature/login"
  check allow $s "git push --force-with-lease origin feature/login"
  check allow $s "pytest -q"
  check allow $s "cat .env.example"
  check allow $s "env FOO=1 node script.js"
  check deny  $s "git push origin main"
  check deny  $s "git push origin HEAD:master"
  check deny  $s "git push --force origin feature/x"
  check deny  $s "git push -f"
  check deny  $s "gh pr merge 12 --squash"
  check deny  $s "git commit -m x --no-verify"
  check deny  $s "cat .env"
  check deny  $s "printenv"
  check deny  $s "rm -rf /"
done
check ask  cursor "npm publish"
check ask  claude "vercel deploy --prod"
check deny tui    "terraform apply -auto-approve"
check ask  cursor "kubectl apply -f k8s/prod.yaml"
git -C "$tmp" checkout -q -b main
check deny cursor "git commit -m 'x'"
check deny claude "git push"
echo "guard tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
