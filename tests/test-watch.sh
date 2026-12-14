#!/usr/bin/env bash
# watch.sh (post-merge watch from project.yaml, logged, guard-filtered) and check.sh ENG_ROLE scope step.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
ok() { desc=$1 want=$2; shift 2; "$@" >/dev/null 2>&1; got=$?; if [ "$got" = "$want" ]; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc (exit $got, want $want)"; fi; }
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
r=$tmp/app; mkdir -p "$r"; git -C "$r" init -q -b main
"$kit/scripts/onboard-project.sh" "$r" >/dev/null 2>&1
cd "$r" || exit 1
t "project.yaml has a watch section" grep -q '^watch:' .engineering/project.yaml
ok "no checks listed: exit 0" 0 .engineering/watch.sh shop
t "no checks is logged as WATCH none" grep -q $'\tWATCH\t.*\tnone\t' .engineering/work/shop/run.log
t "and said out loud" bash -c ".engineering/watch.sh shop | grep -q 'Nothing was watched'"
awk '{print} /^  checks:/{print "    - \"true\""; print "    - \"test -f healthy.flag\""; print "    - \"vercel deploy --prod\""}' .engineering/project.yaml > p.tmp && mv p.tmp .engineering/project.yaml
ok "a failing check fails the watch" 1 .engineering/watch.sh shop
t "ok line logged" grep -q $'\tWATCH\t.*\tok\t.*true' .engineering/work/shop/run.log
t "fail line logged with exit code" grep -q $'\tWATCH\t.*\tfail\t.*healthy.flag exit 1' .engineering/work/shop/run.log
t "deploy command blocked by the guard, not run" grep -q $'\tWATCH\t.*\tblocked\t.*vercel' .engineering/work/shop/run.log
sed -i '/vercel deploy/d' .engineering/project.yaml; touch healthy.flag
ok "all checks ok: exit 0" 0 .engineering/watch.sh shop
ok "two rounds, no sleep" 0 .engineering/watch.sh shop --rounds 2 --interval 0
t "failure message points to incident" bash -c "rm healthy.flag; .engineering/watch.sh shop | grep -q 'runlog.sh incident shop'"
# check.sh runs scope.sh when ENG_ROLE is set
git add -A >/dev/null; git commit -qm base >/dev/null 2>&1; base=$(git rev-parse HEAD)
echo 'x' > src.js
t "ENG_ROLE=architect fails on source edits" bash -c "ENG_ROLE=architect ENG_SCOPE_BASE=$base .engineering/check.sh 2>&1 | grep -q 'FAIL  scope'"
t "ENG_ROLE=ba fails on source edits" bash -c "ENG_ROLE=ba ENG_SCOPE_BASE=$base .engineering/check.sh 2>&1 | grep -q 'FAIL  scope'"
t "ENG_ROLE=builder passes" bash -c "ENG_ROLE=builder ENG_SCOPE_BASE=$base .engineering/check.sh 2>&1 | grep -q 'PASS  scope'"
echo "watch tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
