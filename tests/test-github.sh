#!/usr/bin/env bash
# eng-github (scripts/github-setup.sh): dry run by default, --apply sets protection through gh api,
# check reports what is in place. gh is a stub that logs calls and returns fixtures.
set -u
here=$(cd "$(dirname "$0")" && pwd); kit="$here/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ENG_REGISTRY="$tmp/registry.yaml" GIT_CONFIG_GLOBAL="$tmp/gitconfig"; printf '[user]\n\tname = t\n\temail = t@t\n' > "$GIT_CONFIG_GLOBAL"
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'GH'
#!/bin/sh
echo "$*" >> "$GH_LOG"
case "$1" in
  auth) exit 0 ;;
  api)
    case "$*" in
      *"-X PUT"*) for a in "$@"; do [ "$prev" = --input ] && cp "$a" "$GH_LOG.input"; prev=$a; done; echo '{}' ;;
      *branches/main/protection*) [ -n "${GH_PROT:-}" ] || { echo 'HTTP 404' >&2; exit 1; }; cat "$GH_PROT" ;;
      *contents/*) [ -n "${GH_FILES:-}" ] || exit 1; echo '{}' ;;
      *"api user"*) echo thien ;;
      *--jq*) echo "admin,maintain,push,pull" ;;
      *) echo '{}' ;;
    esac ;;
esac
exit 0
GH
chmod +x "$tmp/bin/gh"; export PATH="$tmp/bin:$PATH" GH_LOG="$tmp/gh.log"
pass=0; failn=0
t() { desc=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass+1)); else failn=$((failn+1)); echo "FAIL $desc"; fi; }
nt() { desc=$1; shift; if "$@" >/dev/null 2>&1; then failn=$((failn+1)); echo "FAIL (should fail) $desc"; else pass=$((pass+1)); fi; }
E=$kit/scripts/github-setup.sh
r=$tmp/app; mkdir -p "$r"; git -C "$r" init -q -b main
"$kit/scripts/onboard-project.sh" "$r" >/dev/null 2>&1
git -C "$r" remote add origin git@github.com:thien/app.git

: > "$GH_LOG"
out=$("$E" --repo "$r" --owner thien 2>&1); rc=$?
t "dry run is the default and exits 0" test $rc -eq 0
t "dry run says nothing changed" grep -q 'Dry run: nothing changed' <<< "$out"
t "dry run names the repo from the remote" grep -q 'thien/app' <<< "$out"
t "dry run shows the required eng-checks status" grep -q '"contexts": \["eng-checks"\]' <<< "$out"
t "dry run requires 1 approving review" grep -q '"required_approving_review_count": 1' <<< "$out"
t "dry run requires code owner review" grep -q '"require_code_owner_reviews": true' <<< "$out"
t "dry run blocks force-push and deletion" bash -c "grep -q '\"allow_force_pushes\": false' <<< \"\$0\" && grep -q '\"allow_deletions\": false' <<< \"\$0\"" "$out"
t "admins not enforced by default (solo owner)" grep -q '"enforce_admins": false' <<< "$out"
t "--enforce-admins turns it on" bash -c "'$E' --repo '$r' --enforce-admins | grep -q '\"enforce_admins\": true'"
t "dry run would write CODEOWNERS" grep -q 'would write .github/CODEOWNERS: \* @thien' <<< "$out"
t "dry run wrote nothing" test ! -e "$r/.github/CODEOWNERS"
t "dry run made no gh call" test ! -s "$GH_LOG"
t "explicit --dry-run is the same" bash -c "'$E' --dry-run --repo '$r' | grep -q 'Dry run'"
t "SSH and HTTPS remotes both parse" bash -c "git -C '$r' remote set-url origin https://github.com/thien/app.git && '$E' --repo '$r' | grep -q 'thien/app'"

: > "$GH_LOG"
t "--apply succeeds" "$E" --apply --repo "$r" --owner thien
t "--apply wrote CODEOWNERS" grep -qx '\* @thien' "$r/.github/CODEOWNERS"
t "--apply PUT the protection" grep -q -- '-X PUT repos/thien/app/branches/main/protection' "$GH_LOG"
t "--apply sent the eng-checks context" grep -q 'eng-checks' "$GH_LOG.input"
t "--apply JSON is valid" python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$GH_LOG.input"
git -C "$r" remote set-url origin /tmp/not-github
nt "--apply refuses a non-GitHub remote" "$E" --apply --repo "$r" --owner thien
git -C "$r" remote set-url origin git@github.com:thien/app.git

# check
nt "check fails when there is no protection" "$E" check --repo "$r"
t "check says NOT PROTECTED" bash -c "'$E' check --repo '$r' | grep -q 'NOT PROTECTED'"
cp "$GH_LOG.input" "$tmp/put.json"
python3 - "$tmp/put.json" "$tmp/prot.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
out = {"required_status_checks": {"strict": True, "contexts": ["eng-checks"], "checks": [{"context": "eng-checks"}]},
       "required_pull_request_reviews": {"required_approving_review_count": 1, "require_code_owner_reviews": True},
       "enforce_admins": {"enabled": False}, "allow_force_pushes": {"enabled": False}, "allow_deletions": {"enabled": False}}
json.dump(out, open(sys.argv[2], "w"))
PY
out=$(GH_PROT="$tmp/prot.json" GH_FILES=1 "$E" check --repo "$r" 2>&1); rc=$?
t "check passes with protection, CODEOWNERS and the workflow" test $rc -eq 0
t "check says PROTECTED" grep -q 'RESULT: PROTECTED' <<< "$out"
t "check warns when the gh identity is admin" grep -q 'never for agents' <<< "$out"
python3 -c "import json,sys; d=json.load(open(sys.argv[1])); d['required_status_checks']={'contexts':[]}; json.dump(d,open(sys.argv[1],'w'))" "$tmp/prot.json"
out=$(GH_PROT="$tmp/prot.json" GH_FILES=1 "$E" check --repo "$r" 2>&1)
t "check notices a missing required status" grep -q 'missing\] required status check eng-checks' <<< "$out"
nt "check without CODEOWNERS on main fails" env GH_PROT="$tmp/prot.json" "$E" check --repo "$r"

# guard: applying protection is human-only, in every spelling; check is allowed
G=(python3 "$kit/hooks/guard.py" check-command "$r")
for c in "eng-github --apply" "sh ~/.local/bin/eng-github --apply" "bash scripts/github-setup.sh --apply" "bash -x scripts/autonomy.sh set L2" "bash scripts/round.sh s --reset" "bash scripts/approve.sh intent s"; do
  nt "guard denies: $c" "${G[@]}" "$c"
done
t "guard allows eng-github check" "${G[@]}" "eng-github check"
t "guard allows a dry run" "${G[@]}" "eng-github --repo ."

# onboarding upgrades an unedited pre-0.5 workflow (job "checks") and keeps an edited one
o="$tmp/old"; git init -q "$o"; git -C "$o" commit -q --allow-empty -m init; mkdir -p "$o/.github/workflows"
printf '%s\n' '# Written by eng-new. Review before relying on it.' 'name: eng-checks' 'on:' '  pull_request:' 'jobs:' '  checks:' '    runs-on: ubuntu-latest' '    steps:' "      # Add your stack's setup step here (setup-node, setup-python, setup-go...)." '      - run: .engineering/check.sh --ci' > "$o/.github/workflows/eng-checks.yml"
out=$("$kit/scripts/onboard-project.sh" "$o" 2>&1)
t "pre-0.5 workflow is upgraded" grep -q 'updated  *.github/workflows/eng-checks.yml' <<< "$out"
t "upgraded workflow reports eng-checks" grep -q '^  eng-checks:' "$o/.github/workflows/eng-checks.yml"
printf '%s\n' 'name: ci' 'jobs:' '  build:' '    runs-on: ubuntu-latest' > "$o/.github/workflows/eng-checks.yml"
out=$("$kit/scripts/onboard-project.sh" "$o" 2>&1)
t "an edited workflow is kept" grep -qx '  build:' "$o/.github/workflows/eng-checks.yml"
t "kept workflow without eng-checks gets a note" grep -q 'no job named eng-checks' <<< "$out"

echo "github tests: $pass passed, $failn failed"
[ $failn -eq 0 ]
