#!/usr/bin/env bash
# eng-github: make GitHub the enforcement layer for a repo (branch protection on main + CODEOWNERS).
# Usage: eng-github [--dry-run] [--repo PATH] [--owner LOGIN] [--branch main] [--check-name eng-checks]
#                   [--enforce-admins]           print what it would do (default; changes nothing)
#        eng-github --apply [same options]       HUMAN ONLY: write .github/CODEOWNERS if missing and set
#                                                branch protection with gh api (needs admin on the repo)
#        eng-github check [--repo PATH] [--branch main] [--check-name eng-checks]
#                                                report whether protection, CODEOWNERS and the CI workflow
#                                                are in place, and what the signed-in gh identity may do
# Protection set: pull request required, 1 approving review, code owner review, stale reviews
# dismissed, required status check <check-name> (strict), no force-push, no deletion, conversations
# resolved. --enforce-admins also binds admins: only use it if another person can review your own PRs,
# because GitHub never lets an author approve their own PR. Agents must use a separate GitHub identity
# (or a fine-grained token) without admin or bypass rights; see docs/GITHUB.md.
set -eu
die() { echo "eng-github: $*" >&2; exit 64; }
mode=dry-run repo=. owner="" branch="" check=eng-checks admins=false
case ${1:-} in check) mode=check; shift ;; esac
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) mode=dry-run; shift ;; --apply) mode=apply; shift ;;
    --repo) repo=$2; shift 2 ;; --owner) owner=$2; shift 2 ;; --branch) branch=$2; shift 2 ;;
    --check-name) check=$2; shift 2 ;; --enforce-admins) admins=true; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) die "unknown argument $1" ;;
  esac
done
root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || die "not a git repository: $repo"
pval() { sed -n "s/^$1: *\"\{0,1\}\([^\"#]*\)\"\{0,1\}.*/\1/p" "$root/.engineering/project.yaml" 2>/dev/null | head -1 | tr -d ' '; }
remote=$(pval github_remote); remote=${remote:-origin}
url=$(git -C "$root" remote get-url "$remote" 2>/dev/null || true)
slug=$(printf '%s' "$url" | sed -n -E 's#^(https://|ssh://git@|git@)github\.com[:/]([^/]+/[^/]+)$#\2#p' | sed 's/\.git$//')
if [ -z "$branch" ]; then
  branch=main
  if git -C "$root" rev-parse -q --verify refs/heads/master >/dev/null && ! git -C "$root" rev-parse -q --verify refs/heads/main >/dev/null; then branch=master; fi
fi
[ -n "$owner" ] || owner=$(pval github_owner)
protection() {
cat <<JSON
{
  "required_status_checks": { "strict": true, "contexts": ["$check"] },
  "enforce_admins": $admins,
  "required_pull_request_reviews": {
    "required_approving_review_count": 1,
    "require_code_owner_reviews": true,
    "dismiss_stale_reviews": true
  },
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false,
  "required_conversation_resolution": true
}
JSON
}
co="$root/.github/CODEOWNERS"
wf="$root/.github/workflows/eng-checks.yml"

if [ "$mode" = check ]; then
  command -v gh >/dev/null 2>&1 || die "gh is not installed"
  [ -n "$slug" ] || die "remote '$remote' is not a github.com URL (${url:-none}); push the repo to GitHub first"
  bad=0
  ok() { echo "  [ok]      $1"; }
  no() { echo "  [missing] $1"; bad=1; }
  echo "GitHub enforcement for $slug, branch $branch"
  if p=$(gh api "repos/$slug/branches/$branch/protection" 2>/dev/null); then
    ok "branch protection exists"
    facts=$(printf '%s' "$p" | CHECK="$check" python3 -c '
import json, os, sys
d = json.load(sys.stdin)
r = d.get("required_pull_request_reviews") or {}
s = d.get("required_status_checks") or {}
ctx = list(s.get("contexts") or []) + [c.get("context") for c in s.get("checks") or []]
print("pr" if r else "")
print("review" if (r.get("required_approving_review_count") or 0) >= 1 else "")
print("codeowner" if r.get("require_code_owner_reviews") else "")
print("status" if os.environ["CHECK"] in ctx else "")
print("noforce" if (d.get("allow_force_pushes") or {}).get("enabled") is False else "")
print("nodelete" if (d.get("allow_deletions") or {}).get("enabled") is False else "")
print("admins" if (d.get("enforce_admins") or {}).get("enabled") else "")
' 2>/dev/null || true)
    has() { printf '%s\n' "$facts" | grep -qx "$1"; }
    if has pr; then ok "pull request required"; else no "pull request required"; fi
    if has review; then ok "1+ approving review"; else no "1+ approving review"; fi
    if has codeowner; then ok "code owner review"; else no "code owner review"; fi
    if has status; then ok "required status check $check"; else no "required status check $check"; fi
    if has noforce; then ok "force-push blocked"; else no "force-push blocked"; fi
    if has nodelete; then ok "deletion blocked"; else no "deletion blocked"; fi
    if has admins; then ok "admins included"; else echo "  [note]    admins not included (fine for a solo owner; agents must not be admins)"; fi
  else no "branch protection on $branch (or this gh identity cannot read it)"; fi
  if gh api "repos/$slug/contents/.github/CODEOWNERS?ref=$branch" >/dev/null 2>&1; then ok ".github/CODEOWNERS on $branch"; else no ".github/CODEOWNERS on $branch"; fi
  if gh api "repos/$slug/contents/.github/workflows/eng-checks.yml?ref=$branch" >/dev/null 2>&1; then ok "eng-checks workflow on $branch"; else no "eng-checks workflow on $branch"; fi
  perm=$(gh api "repos/$slug" --jq '.permissions | to_entries | map(select(.value)) | map(.key) | join(",")' 2>/dev/null || true)
  who=$(gh api user --jq .login 2>/dev/null || echo unknown)
  case ",$perm," in
    *,admin,*|*,maintain,*) echo "  [note]    gh identity '$who' has $perm: fine for you, never for agents (they need an identity without admin or maintain)" ;;
    *) echo "  [note]    gh identity '$who' has ${perm:-unknown} rights" ;;
  esac
  if [ $bad -eq 0 ]; then echo "RESULT: PROTECTED"; else echo "RESULT: NOT PROTECTED (run eng-github --apply yourself)"; fi
  exit $bad
fi

echo "eng-github $mode for ${slug:-<no github.com remote yet>} (branch $branch, required check $check)"
if [ -f "$co" ]; then echo "  CODEOWNERS: kept .github/CODEOWNERS"
elif [ -z "$owner" ]; then echo "  CODEOWNERS: needs --owner <your GitHub login> (or github_owner in project.yaml)"
else echo "  CODEOWNERS: would write .github/CODEOWNERS: * @$owner"; fi
if [ -f "$wf" ]; then echo "  CI: .github/workflows/eng-checks.yml present"; else echo "  CI: .github/workflows/eng-checks.yml missing (re-run eng-onboard)"; fi
echo "  Branch protection: PUT repos/${slug:-OWNER/REPO}/branches/$branch/protection with:"
protection | sed 's/^/    /'
if [ "$mode" = dry-run ]; then echo "Dry run: nothing changed. Apply it yourself with: eng-github --apply${owner:+ --owner $owner}"; exit 0; fi

[ -n "$slug" ] || die "remote '$remote' is not a github.com URL (${url:-none}); create the repo and push first"
command -v gh >/dev/null 2>&1 || die "gh is not installed"
gh auth status >/dev/null 2>&1 || die "gh is not signed in: gh auth login"
if [ ! -f "$co" ]; then
  [ -n "$owner" ] || die "--owner <your GitHub login> is required to write CODEOWNERS"
  mkdir -p "$root/.github"
  printf '# Every change needs a review from the owner (eng-github). Agents never edit this file.\n* @%s\n' "$owner" > "$co"
  echo "wrote .github/CODEOWNERS (commit it and get it onto main)"
fi
tmp=$(mktemp); protection > "$tmp"
gh api -X PUT "repos/$slug/branches/$branch/protection" -H "Accept: application/vnd.github+json" --input "$tmp" >/dev/null
rm -f "$tmp"
echo "branch protection applied on $slug:$branch. Verify with: eng-github check"
