#!/usr/bin/env bash
# Install the engineering-team kit on this machine.
# Usage: ./install.sh [--user-skills] [--uninstall]
#   (default)      link ~/.engineering-team -> this kit and add `eng-onboard`, `eng-new`, `eng-github`
#                  (its --apply is human-only) and the human-only `eng-approve` and `eng-autonomy`
#                  to ~/.local/bin
#   --user-skills  also link the eng-* skills and roles for every local project:
#                  ~/.agents/skills (both Grok Build surfaces), ~/.cursor/skills, ~/.claude/skills,
#                  ~/.cursor/agents, ~/.claude/agents. Skip this if you onboard each repo
#                  (repo copies are what cloud agents and CI see, and avoid duplicates).
#   --uninstall    remove only links that point into this kit
set -eu
kit=$(cd "$(dirname "$0")" && pwd)
mode=${1:-}
links=""
link() { # target linkpath
  mkdir -p "$(dirname "$2")"
  if [ -e "$2" ] && [ ! -L "$2" ]; then echo "  skip     $2 exists and is not a link"; return; fi
  ln -sfn "$1" "$2"; echo "  linked   $2 -> $1"; links="$links $2"
}
unlink_kit() {
  for p in "$HOME/.engineering-team" "$HOME/.local/bin/eng-onboard" "$HOME/.local/bin/eng-new" \
           "$HOME/.local/bin/eng-approve" "$HOME/.local/bin/eng-autonomy" "$HOME/.local/bin/eng-github" \
           "$HOME"/.agents/skills/eng-* "$HOME"/.cursor/skills/eng-* "$HOME"/.claude/skills/eng-* \
           "$HOME"/.cursor/agents/eng-*.md "$HOME"/.claude/agents/eng-*.md; do
    if [ -L "$p" ]; then case $(readlink "$p") in "$kit"*) rm "$p"; echo "  removed  $p" ;; esac; fi
  done
}
if [ "$mode" = --uninstall ]; then unlink_kit; exit 0; fi

missing=""
for c in git bash; do command -v $c >/dev/null 2>&1 || missing="$missing $c"; done
[ -z "$missing" ] || { echo "missing required tools:$missing" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || echo "note: jq not found. Hooks fall back to python3; onboarding cannot merge existing hook configs without jq."

echo "Installing engineering-team $(cat "$kit/VERSION") from $kit"
chmod +x "$kit"/install.sh "$kit"/scripts/*.sh "$kit"/hooks/*.sh "$kit"/hooks/guard.py "$kit"/evals/run.sh "$kit"/tests/*.sh
command -v python3 >/dev/null 2>&1 || echo "note: python3 not found. The guard falls back to v0.3 shell rules: no approvals, no autonomy levels, every merge denied."
link "$kit" "$HOME/.engineering-team"
link "$kit/scripts/onboard-project.sh" "$HOME/.local/bin/eng-onboard"
link "$kit/scripts/new-project.sh" "$HOME/.local/bin/eng-new"
link "$kit/scripts/approve.sh" "$HOME/.local/bin/eng-approve"
link "$kit/scripts/autonomy.sh" "$HOME/.local/bin/eng-autonomy"
link "$kit/scripts/github-setup.sh" "$HOME/.local/bin/eng-github"

if [ "$mode" = --user-skills ]; then
  for s in "$kit"/skills/eng-*; do
    b=$(basename "$s")
    link "$s" "$HOME/.agents/skills/$b"
    link "$s" "$HOME/.cursor/skills/$b"
    link "$s" "$HOME/.claude/skills/$b"
  done
  gen="$kit/generated"
  rm -rf "$gen"
  # drop links to roles that were retired (only links that point into this kit)
  while read -r old; do
    [ -n "$old" ] || continue
    for p in "$HOME/.cursor/agents/eng-$old.md" "$HOME/.claude/agents/eng-$old.md"; do
      if [ -L "$p" ]; then case $(readlink "$p") in "$kit"*) rm "$p"; echo "  removed  $p (retired role)" ;; esac; fi
    done
  done < "$kit/roles/RETIRED"
  "$kit/scripts/gen-agents.sh" cursor "$gen/cursor-agents"
  "$kit/scripts/gen-agents.sh" claude "$gen/claude-agents"
  for f in "$gen"/cursor-agents/*.md; do link "$f" "$HOME/.cursor/agents/$(basename "$f")"; done
  for f in "$gen"/claude-agents/*.md; do link "$f" "$HOME/.claude/agents/$(basename "$f")"; done
fi

case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "note: add ~/.local/bin to PATH to use eng-onboard and eng-new";; esac
echo
echo "Done. Existing repo: eng-onboard /path/to/repo    New project: eng-new <name> [--stack node|python|go|rust|ruby|java|none]"
echo "GitHub (once per repo): eng-github --repo <path> --owner <login>   (dry run; add --apply yourself)"
echo "Human-only: eng-approve intent|spec <slug>    eng-autonomy status|set L0-L3    eng-github --apply"
