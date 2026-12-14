#!/usr/bin/env bash
# eng-approve: the human approves a task's intent.md (gate H1) or spec.md (gate H2) in a terminal.
# This is approval method C, the local fallback. The default (method A) is merging a PR that holds
# only the intent (or spec) on GitHub; see docs/GITHUB.md. Check either with:
#   python3 .engineering/hooks/guard.py approval . intent|spec [<slug>]
# Usage: eng-approve intent [<slug>] [--repo PATH] [--by NAME]
#        eng-approve spec   [<slug>] [--repo PATH] [--by NAME]
#        eng-approve revoke intent|spec [<slug>] [--repo PATH]
#        eng-approve list [--repo PATH]
# <slug> is the task folder under .engineering/work/. Omit it in a greenfield project
# (phase: greenfield) to approve docs/intent.md or docs/spec.md.
# The approval records the file's SHA-256 in <git common dir>/eng-approvals/, outside the work tree.
# Editing the file afterwards voids the approval. The confirmation is read from your terminal
# (/dev/tty), so it cannot be piped. The guard blocks agents from running this command.
set -eu
die() { echo "eng-approve: $*" >&2; exit 64; }
cmd=${1:-}; [ $# -gt 0 ] && shift
revoke=0
if [ "$cmd" = revoke ]; then revoke=1; cmd=${1:-}; [ $# -gt 0 ] && shift; fi
slug="" repo=. by=""
while [ $# -gt 0 ]; do
  case $1 in --repo) repo=$2; shift 2 ;; --by) by=$2; shift 2 ;; -*) die "unknown option $1" ;; *) slug=$1; shift ;; esac
done
root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || die "not a git repository: $repo"
common=$(git -C "$root" rev-parse --git-common-dir); case $common in /*) ;; *) common="$root/$common" ;; esac
dir="$common/eng-approvals"
if [ "$cmd" = list ]; then
  [ -d "$dir" ] || { echo "no approvals"; exit 0; }
  for f in "$dir"/*; do [ -f "$f" ] && printf '%-30s %s\n' "$(basename "$f")" "$(sed -n 's/^approved_by: //p;s/^approved_at: //p' "$f" | tr '\n' ' ')"; done
  exit 0
fi
case $cmd in intent|spec) ;; *) sed -n '2,15p' "$0"; exit 64 ;; esac
phase=$(sed -n 's/^phase: *\([a-z]*\).*/\1/p' "$root/.engineering/project.yaml" 2>/dev/null | head -1)
if [ -z "$slug" ]; then
  [ "$phase" = greenfield ] || die "give the task slug (folder under .engineering/work/)"
  key=project; file="$root/docs/$cmd.md"
else
  case $slug in *[!A-Za-z0-9._-]*) die "bad slug" ;; esac
  if [ "$phase" = greenfield ]; then key=project; file="$root/docs/$cmd.md"; else key=$slug; file="$root/.engineering/work/$slug/$cmd.md"; fi
fi
rec="$dir/$key.$cmd"
if [ $revoke -eq 1 ]; then rm -f "$rec"; echo "revoked $cmd approval for $key"; exit 0; fi
[ -f "$file" ] || die "${file#"$root"/} not found"
if grep -Eq '<short title>|<testable statement>|^TODO[: ]' "$file"; then die "${file#"$root"/} still has template placeholders"; fi
if grep -Eqi '^Status: *draft' "$file"; then die "${file#"$root"/} is still marked Status: draft"; fi
if [ "$cmd" = spec ] && [ -f "$root/.engineering/hooks/guard.py" ] && ! out=$(python3 "$root/.engineering/hooks/guard.py" spec-options "$file" 2>&1); then die "${file#"$root"/}: ${out#OPTIONS FAIL  }"; fi
if ! { : < /dev/tty; } 2>/dev/null; then die "no terminal: run this yourself in a terminal. Approvals cannot be piped or scripted."; fi
echo "----- ${file#"$root"/} -----"
cat "$file"
echo "-----"
printf 'Type "approve %s" to approve this %s: ' "$key" "$cmd" > /dev/tty
IFS= read -r answer < /dev/tty || die "no answer"
[ "$answer" = "approve $key" ] || { echo "not approved"; exit 1; }
[ -n "$by" ] || by=$(git -C "$root" config user.name 2>/dev/null || echo "${USER:-human}")
if command -v sha256sum >/dev/null 2>&1; then sum=$(sha256sum "$file" | cut -d' ' -f1); else sum=$(shasum -a 256 "$file" | cut -d' ' -f1); fi
mkdir -p "$dir"
printf 'kind: %s\nartifact: %s\nsha256: %s\napproved_by: %s\napproved_at: %s\n' "$cmd" "${file#"$root"/}" "$sum" "$by" "$(date +%Y-%m-%dT%H:%M:%S%z)" > "$rec"
echo "approved: $cmd for $key by $by (sha256 ${sum:0:12})"
if [ "$key" != project ] && [ -x "$root/.engineering/runlog.sh" ]; then
  node=H1; [ "$cmd" = spec ] && node=H2
  (cd "$root" && .engineering/runlog.sh add "$key" "$node" approved --from "$by" --artifact "${file#"$root"/}" --note "sha256 ${sum:0:12}" >/dev/null) || true
  echo "logged $node in .engineering/work/$key/run.log (commit it with the task)"
fi
