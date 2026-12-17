#!/usr/bin/env bash
# kit 0.7.4: re-onboard inserts Fix-round proof and appends a kit-upgrade baseline to old run logs.
# shellcheck disable=SC2016,SC1010  # "done" is a run-log status word here
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
export ENG_REGISTRY="$tmp/registry.yaml"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }

# --- workflow: Project checks present, no Fix-round proof → insert; second onboard is a no-op ---
r=$tmp/wf; mkdir -p "$r/.github/workflows" "$r/src"; git -C "$r" init -q -b main
printf '{"name":"app"}\n' > "$r/package.json"
cat > "$r/.github/workflows/eng-checks.yml" <<'YML'
name: eng-checks
on: [pull_request]
jobs:
  eng-checks:
    name: eng-checks
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with: { fetch-depth: 0 }
      - uses: actions/setup-node@v4
        with: { node-version: 20 }
      - name: Project checks
        env:
          ENG_BASE: ${{ github.event.pull_request.base.sha || 'origin/main' }}
        run: .engineering/check.sh --ci
YML
git -C "$r" add -A; git -C "$r" commit -qm init
out=$("$kit/scripts/onboard-project.sh" "$r" --risk low 2>&1)
t "onboard logs updated Fix-round proof" grep -q 'updated .*eng-checks.yml (added Fix-round proof)' <<< "$out"
t "Fix-round proof step is present" grep -q 'name: Fix-round proof' "$r/.github/workflows/eng-checks.yml"
t "inserted step has ENG_BRANCH" grep -q 'ENG_BRANCH:' "$r/.github/workflows/eng-checks.yml"
t "inserted step has ENG_HEAD" grep -q 'ENG_HEAD:' "$r/.github/workflows/eng-checks.yml"
t "inserted step runs ci-rounds.sh --ci" grep -q 'ci-rounds.sh --ci' "$r/.github/workflows/eng-checks.yml"
t "custom setup-node step is preserved" grep -q 'actions/setup-node@v4' "$r/.github/workflows/eng-checks.yml"
t "Project checks step is preserved" grep -q 'name: Project checks' "$r/.github/workflows/eng-checks.yml"
# Fix-round proof comes after Project checks
t "Fix-round proof is after Project checks" bash -c "awk '/name: Project checks/{a=NR} /name: Fix-round proof/{b=NR} END{exit !(a && b && b>a)}' '$r/.github/workflows/eng-checks.yml'"
cp "$r/.github/workflows/eng-checks.yml" "$tmp/wf-after.yml"
out2=$("$kit/scripts/onboard-project.sh" "$r" --risk low 2>&1)
t "second onboard keeps the workflow (no-op for the step)" grep -q 'kept .*eng-checks.yml' <<< "$out2"
t "second onboard does not duplicate Fix-round proof" test "$(grep -c 'name: Fix-round proof' "$r/.github/workflows/eng-checks.yml")" -eq 1
t "second onboard leaves the file byte-identical" cmp -s "$tmp/wf-after.yml" "$r/.github/workflows/eng-checks.yml"

# --- workflow with no trailing newline: insert must not glue onto the last line ---
r0=$tmp/nonewline; mkdir -p "$r0"
printf '%s' 'name: eng-checks
on: [pull_request]
jobs:
  eng-checks:
    name: eng-checks
    runs-on: ubuntu-latest
    steps:
      - name: Project checks
        env:
          ENG_BASE: ${{ github.event.pull_request.base.sha || '\''origin/main'\'' }}
        run: .engineering/check.sh --ci' > "$r0/w.yml"
stepf=$tmp/step.yml
awk '/name: Fix-round proof/{p=1} p{print} p && /ci-rounds\.sh --ci/{exit}' "$kit/templates/ci/eng-checks.yml" > "$stepf"
python3 "$kit/scripts/insert-fix-round-proof.py" "$r0/w.yml" "$stepf"; t "no-newline insert exits 0" test $? -eq 0
t "no-newline: Project checks stays on its own line" bash -c "grep -n 'name: Project checks' '$r0/w.yml' | grep -qv 'Fix-round'"
t "no-newline: Fix-round proof is on a separate line" bash -c "grep -n 'name: Fix-round proof' '$r0/w.yml' | grep -qv 'check.sh'"
t "no-newline: check.sh run line is not glued to Fix-round" bash -c "! grep -E 'check\.sh --ci[[:space:]]+- name: Fix-round' '$r0/w.yml'"
t "no-newline: Project checks and Fix-round are on distinct lines" bash -c "pc=\$(grep -n 'name: Project checks' '$r0/w.yml' | head -1 | cut -d: -f1); fr=\$(grep -n 'name: Fix-round proof' '$r0/w.yml' | head -1 | cut -d: -f1); test -n \"\$pc\" && test -n \"\$fr\" && test \"\$fr\" -gt \"\$pc\""
t "no-newline: file parses as YAML when PyYAML is available" bash -c "python3 -c 'import yaml; yaml.safe_load(open(\"$r0/w.yml\"))' 2>/dev/null || python3 -c 'import re; t=open(\"$r0/w.yml\").read(); assert re.search(r\"check\\.sh --ci\\n\\s+- name: Fix-round\", t)'"

# --- workflow with no check.sh step: NOTE, unchanged ---
r2=$tmp/nocheck; mkdir -p "$r2/.github/workflows"; git -C "$r2" init -q -b main
printf '{"name":"app"}\n' > "$r2/package.json"
cat > "$r2/.github/workflows/eng-checks.yml" <<'YML'
name: eng-checks
on: [pull_request]
jobs:
  eng-checks:
    runs-on: ubuntu-latest
    steps:
      - run: echo hello
YML
cp "$r2/.github/workflows/eng-checks.yml" "$tmp/nocheck-before.yml"
out3=$("$kit/scripts/onboard-project.sh" "$r2" --risk low 2>&1)
t "no check.sh step: NOTE about adding Fix-round by hand" grep -q 'no Project checks / check.sh step' <<< "$out3"
t "no check.sh step: workflow unchanged" cmp -s "$tmp/nocheck-before.yml" "$r2/.github/workflows/eng-checks.yml"
nt "no check.sh step: did not invent Fix-round proof" grep -q 'name: Fix-round proof' "$r2/.github/workflows/eng-checks.yml"

# --- run.log baseline marker ---
r3=$tmp/logs; mkdir -p "$r3/.engineering/work/demo" "$r3/.engineering/work/other"
git -C "$r3" init -q -b main; printf '{"name":"app"}\n' > "$r3/package.json"
printf '# run-log v1\trun_id=demo-1\tproject=app\nts\tnode\n2026-01-01T00:00:00+00:00\tVERIFY\t\t\tISSUES\t0\t\t\t\ta\n' > "$r3/.engineering/work/demo/run.log"
printf '# run-log v1\trun_id=other-1\tproject=app\nts\tnode\n' > "$r3/.engineering/work/other/run.log"
# other already has a marker
printf '# kit-upgrade 0.7.3\tbaseline\t2026-01-01T00:00:00+00:00\told\n' >> "$r3/.engineering/work/other/run.log"
git -C "$r3" add -A; git -C "$r3" commit -qm init
out4=$("$kit/scripts/onboard-project.sh" "$r3" --risk low --no-ci 2>&1)
t "onboard logs how many run.log files were marked" grep -Eq 'updated[[:space:]]+1 run.log file\(s\) \(appended kit-upgrade' <<< "$out4"
t "demo run.log got exactly one kit-upgrade 0.7.4 line" test "$(grep -c '^# kit-upgrade 0.7.4' "$r3/.engineering/work/demo/run.log")" -eq 1
t "demo baseline was appended (old ISSUES line still first data)" bash -c "grep -n ISSUES '$r3/.engineering/work/demo/run.log' | head -1 | grep -q '^3:'"
t "other run.log was not duplicated (already had a kit-upgrade)" test "$(grep -c '^# kit-upgrade' "$r3/.engineering/work/other/run.log")" -eq 1
out5=$("$kit/scripts/onboard-project.sh" "$r3" --risk low --no-ci 2>&1)
t "second onboard does not duplicate the baseline" test "$(grep -c '^# kit-upgrade' "$r3/.engineering/work/demo/run.log")" -eq 1
t "second onboard says baselines none needed" grep -q 'kept .*run.log baselines' <<< "$out5"

# --- new run.log from runlog.sh starts with the marker after the v1 header ---
cp "$kit/scripts/runlog.sh" "$kit/scripts/round.sh" "$r3/.engineering/"
chmod +x "$r3/.engineering/"*.sh
cd "$r3" || exit 1
rm -f .engineering/work/fresh/run.log
.engineering/runlog.sh add fresh BUILD "done" --unit u --from eng-builder >/dev/null 2>&1
L=.engineering/work/fresh/run.log
t "new run.log exists" test -f "$L"
t "new run.log starts with run-log v1" bash -c "head -1 '$L' | grep -q '^# run-log v1'"
t "new run.log has kit-upgrade on line 2" bash -c "sed -n '2p' '$L' | grep -q '^# kit-upgrade 0.7.4'"
t "new run.log has exactly one baseline" test "$(grep -c '^# kit-upgrade' "$L")" -eq 1

echo "upgrade tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
