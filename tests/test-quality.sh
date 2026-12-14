#!/usr/bin/env bash
# Quality loops: specs compare at least two real options per material choice (guard spec-options,
# check.sh, approvals), and per-agent rework and revert rates from the run logs (runlog.sh agents).
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
G="python3 $kit/hooks/guard.py"
g() { python3 "$kit/hooks/guard.py" "$@"; }
hdr='| Option | Evidence | Cost and risk | Verdict |\n| --- | --- | --- | --- |\n'
spec() { printf "# Spec: s\n\n## Options considered\n%b\n## Risk classes\n- [ ] migration\n" "$1" > "$tmp/s.md"; }
ok() { spec "$2"; t "$1" g spec-options "$tmp/s.md"; }
bad() { spec "$2"; nt "$1" g spec-options "$tmp/s.md"; }
why() { spec "$2"; t "$1" sh -c "$G spec-options '$tmp/s.md' | grep -q -- \"\$0\"" "$3"; }

ok  "two real options pass" "$hdr| A: Postgres | db.py:4 | ops cost | chosen |\n| B: SQLite | bench.md | no concurrency | runner-up |\n"
bad "one option fails" "$hdr| A: Postgres | db.py:4 | ops cost | chosen |\n"
bad "do nothing does not count" "$hdr| A: Postgres | db.py:4 | ops cost | chosen |\n| B: do nothing | n/a | stays slow | rejected |\n"
bad "framework default does not count" "$hdr| A: Celery | jobs.py | broker | chosen |\n| B: Framework default | docs | none | rejected |\n"
why "message says need at least 2" "$hdr| A: Postgres | db.py:4 | ops cost | chosen |\n" "need at least 2"
bad "two options chosen fails" "$hdr| A: Kafka | x | y | chosen |\n| B: SQS | x | y | chosen |\n"
bad "no option chosen fails" "$hdr| A: Kafka | x | y | rejected |\n| B: SQS | x | y | runner-up |\n"
bad "option without evidence fails" "$hdr| A: Kafka |  | y | chosen |\n| B: SQS | aws.md | y | runner-up |\n"
bad "template placeholders fail" "$hdr| A: <option> | <evidence: file:line> | <tradeoff> | chosen |\n| B: <option> | <evidence> | <tradeoff> | runner-up |\n"
why "second table is checked too" "$hdr| A: Redis | x | y | chosen |\n| B: Memcached | x | y | runner-up |\n\nPipeline:\n\n$hdr| A: cron | x | y | chosen |\n" "table 2"
ok  "no material choice with a reason passes" "No material choice: copy change in the footer text only\n"
bad "no material choice without a reason fails" "No material choice: ok\n"
bad "empty section fails" "\n"
printf '# Spec: s\n\n## Design\nx\n' > "$tmp/s.md"; nt "spec without the section fails" g spec-options "$tmp/s.md"
nt "the raw template fails" g spec-options "$kit/templates/spec.md"

# check.sh on a task branch, and the approval refuses a spec without options
r=$tmp/repo; mkdir -p "$r/.engineering/hooks" "$r/.engineering/work/cache"; git -C "$r" init -q -b main
cp "$kit/scripts/check.sh" "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" "$r/.engineering/"; cp "$kit/hooks/guard.py" "$r/.engineering/hooks/"
printf 'name: shop\nrisk_tier: medium\n' > "$r/.engineering/project.yaml"
git -C "$r" add -A; git -C "$r" commit -qm init; git -C "$r" checkout -qb eng/cache
cd "$r" || exit 1
spec "$hdr| A: Redis | infra.md | ops | chosen |\n"; cp "$tmp/s.md" .engineering/work/cache/spec.md
t "check.sh fails a one-option spec" sh -c ".engineering/check.sh --fast 2>&1 | grep -q 'FAIL  options: .engineering/work/cache/spec.md'"
t "approval refuses a spec without two options" sh -c "python3 .engineering/hooks/guard.py approval . spec cache | grep -q 'spec options:'"
spec "$hdr| A: Redis | infra.md | ops | chosen |\n| B: in-process LRU | app.py:9 | per-pod cache | runner-up |\n"; cp "$tmp/s.md" .engineering/work/cache/spec.md
t "check.sh passes a two-option spec" sh -c ".engineering/check.sh --fast 2>&1 | grep -q 'PASS  options: .engineering/work/cache/spec.md'"
t "approval no longer complains about options" sh -c "! python3 .engineering/hooks/guard.py approval . spec cache | grep -q 'spec options:'"
t "approve.sh checks options for specs" grep -q 'spec-options' "$kit/scripts/approve.sh"
t "chat-approve.sh checks options for specs" grep -q 'spec-options' "$kit/scripts/chat-approve.sh"

# per-agent rework and revert rates
L=.engineering/runlog.sh; echo e > ev.md
for s in a1 a2 a3; do $L add $s BUILD 'done' --from builder-a >/dev/null; $L add $s VERIFY PASS --from ver-x --artifact ev.md >/dev/null; $L add $s MERGE human >/dev/null; done
$L revert a1 abc123 >/dev/null
for s in b1 b2 b3; do
  $L add $s BUILD 'done' --from builder-b >/dev/null; $L add $s VERIFY ISSUES --from ver-y >/dev/null
  $L add $s BUILD 'done' --from builder-b >/dev/null; $L add $s VERIFY ISSUES --from ver-y >/dev/null
  $L add $s BUILD 'done' --from builder-b >/dev/null; $L add $s VERIFY PASS --from ver-y --artifact ev.md >/dev/null; $L add $s MERGE human >/dev/null
done
$L add c1 BUILD 'done' --from builder-c >/dev/null
out=$($L agents)
row() { printf '%s\n' "$out" | grep -E "^  $1 "; }
t "builder-a: 3 tasks, 1 of 3 merged reverted (33%)" sh -c "printf '%s' \"\$0\" | grep -Eq ' 3 +100% +0 \\(  0%\\) +3 +1 \\( 33%\\)'" "$(row builder-a)"
t "builder-a flagged for reverts" sh -c "printf '%s' \"\$0\" | grep -q 'WATCH revert 33% > 10%'" "$(row builder-a)"
t "builder-b: 6 rework rounds over 3 tasks (200%)" sh -c "printf '%s' \"\$0\" | grep -Eq ' 3 +0% +6 \\(200%\\)'" "$(row builder-b)"
t "builder-b flagged for rework" sh -c "printf '%s' \"\$0\" | grep -q 'WATCH rework 200% of tasks > 100%'" "$(row builder-b)"
t "builder-b not flagged for reverts" sh -c "! printf '%s' \"\$0\" | grep -q 'WATCH revert'" "$(row builder-b)"
t "builder-c has too few tasks to judge" sh -c "printf '%s' \"\$0\" | grep -q 'few tasks'" "$(row builder-c)"
t "verifier ver-x missed one revert in three passes" sh -c "printf '%s' \"\$0\" | grep -q 'WATCH missed 33% > 10%'" "$(row ver-x)"
t "verifier ver-y ok" sh -c "printf '%s' \"\$0\" | grep -Eq ' 3 +0 \\(  0%\\) +ok'" "$(row ver-y)"
t "BUILD without --from warns" sh -c "$L add z1 BUILD 'done' 2>&1 >/dev/null | grep -q 'per-agent stats count it as unknown'"
t "unknown builder is listed" sh -c "$L agents | grep -q '^  unknown '"
sed -i 's/^risk_tier: medium$/risk_tier: medium\ncaps:\n  agent_max_revert_pct: 50/' .engineering/project.yaml
t "threshold comes from project.yaml" sh -c "! $L agents | grep -q 'WATCH revert'"
cd "$kit" || exit 1

o=$tmp/proj; mkdir -p "$o"; git -C "$o" init -q -b main; echo x > "$o/README.md"; git -C "$o" add -A; git -C "$o" commit -qm init
"$kit/scripts/onboard-project.sh" "$o" --no-git-hook >/dev/null 2>&1
t "project.yaml has agent revert threshold" grep -q '^  agent_max_revert_pct: 10' "$o/.engineering/project.yaml"
t "project.yaml has agent minimum tasks" grep -q '^  agent_min_tasks: 3' "$o/.engineering/project.yaml"

echo "quality tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
