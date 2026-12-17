#!/usr/bin/env bash
# Onboard one repository into the engineering team. Safe to re-run: managed files are
# refreshed, your own files (project.yaml, AGENTS.md outside the managed block, REVIEW.md,
# existing hooks configs) are kept.
# Usage: onboard-project.sh <repo-path> [--name NAME] [--risk low|medium|high] [--owner LOGIN] [--force]
#                          [--no-git-hook] [--no-ci] [--print]
#   --owner        your GitHub login: writes .github/CODEOWNERS (* @LOGIN) if missing, and github_owner
#   --force        rewrite .engineering/project.yaml from fresh detection
#   --no-git-hook  do not install the .git/hooks/pre-commit secret scan
#   --no-ci        do not install .github/workflows/eng-checks.yml (installed by default; re-onboard inserts Fix-round proof if missing)
#   --print        only detect and print the project.yaml it would write
#   --prune-registry  drop registry entries under /tmp/ and duplicate paths, then exit
#                     (with a repo path too: prune first, then onboard that repo)
# shellcheck disable=SC2016  # backticks and $(...) in single quotes are literal on purpose
set -eu
src=$0
while [ -L "$src" ]; do l=$(readlink "$src"); case $l in /*) src=$l ;; *) src=$(dirname "$src")/$l ;; esac; done
kit=$(cd "$(dirname "$src")/.." && pwd)
repo="" name="" risk="" owner="" force=0 githook=1 ci=1 print=0 prune=0
while [ $# -gt 0 ]; do
  case $1 in
    --name) name=$2; shift 2 ;;
    --risk) risk=$2; shift 2 ;;
    --owner) owner=$2; shift 2 ;;
    --no-ci) ci=0; shift ;;
    --force) force=1; shift ;;
    --no-git-hook) githook=0; shift ;;
    --print) print=1; shift ;;
    --prune-registry) prune=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) echo "unknown option $1" >&2; exit 64 ;;
    *) repo=$1; shift ;;
  esac
done

# ---- prune registry (drop /tmp entries left by tests and duplicate paths) ----
if [ $prune -eq 1 ]; then
  R=${ENG_REGISTRY:-$kit/projects.yaml}
  if [ -f "$R" ]; then
    ptmp=$(mktemp)
    if awk '
      function flush(   p,i,nl,ls) {
        p=""; nl=split(buf, ls, "\n")
        for (i=1; i<=nl; i++) if (ls[i] ~ /^    path: /) p=substr(ls[i], 11)
        if (p ~ /^\/tmp\//) { dropped++; return }
        if (p in seen) { dropped++; return }
        seen[p]=1; printf "%s", buf
      }
      /^  - name: / { if (n) flush(); buf=$0 "\n"; n=1; next }
      n { buf=buf $0 "\n"; next }
      { print }
      END { if (n) flush(); if (dropped) printf "pruned %d registry entries from %s\n", dropped, FILENAME > "/dev/stderr" }' "$R" > "$ptmp"
    then mv "$ptmp" "$R"; else rm -f "$ptmp"; echo "prune failed: $R" >&2; exit 1; fi
  fi
  [ -n "$repo" ] || exit 0
fi

[ -n "$repo" ] || { echo "usage: onboard-project.sh <repo-path> [options]" >&2; exit 64; }
repo=$(cd "$repo" && pwd)
case $risk in ""|low|medium|high) ;; *) echo "--risk must be low, medium or high" >&2; exit 64 ;; esac
[ -n "$name" ] || name=$(basename "$repo" | tr 'A-Z ' 'a-z-' | tr -cd 'a-z0-9._-')
version=$(cat "$kit/VERSION")
today=$(date +%Y-%m-%d)

# ---- detect ----
det=$("$kit/scripts/detect-stack.sh" "$repo")
d() { printf '%s\n' "$det" | sed -n "s/^$1=//p"; }
yq() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
if [ -z "$risk" ]; then
  case ",$(d infra)," in *terraform*|*k8s*|*helm*|*migrations*|*migrate*|*alembic*) risk=high ;; *) risk=medium ;; esac
fi
spec_gate=false; [ "$risk" = high ] && spec_gate=true

project_yaml() {
cat <<YAML
# engineering-team project config. Onboarded $today with kit $version.
# Edit freely: re-running onboard keeps this file unless --force.
name: $name
path: $repo
stacks: $(d stacks)
surface: $(d surface)
risk_tier: $risk
github_remote: origin         # GitHub is the enforcement layer: protected main, PRs, required eng-checks
github_owner: "$owner"          # your GitHub login (CODEOWNERS, required review). See docs/GITHUB.md in the kit
subprojects: "$(d subprojects)"
infra: "$(d infra)"
commands:            # one command each, exit non-zero on failure. Empty = skipped.
  lint: "$(yq "$(d cmd_lint)")"
  typecheck: "$(yq "$(d cmd_typecheck)")"
  test: "$(yq "$(d cmd_test)")"
  build: "$(yq "$(d cmd_build)")"
  dev: "$(yq "$(d cmd_dev)")"
caps:
  max_fix_rounds: 2           # fix rounds per task before a forced re-plan (round.sh counts)
  max_replans: 1              # re-plans by eng-architect before ESCALATE to the human
  max_fix_rounds_after_replan: 1
  max_minutes: 90             # wall time per task before handing back
  max_parallel_worktrees: 3
  max_swarm_workers: 8
  max_brief_chars: 2000       # a handoff brief over this (about 500 tokens) is refused by runlog.sh brief
  agent_max_revert_pct: 10    # runlog.sh agents flags an agent whose merged work is reverted more often
  agent_max_rework_pct: 100   # ... or whose builds need more verify rework rounds than tasks
  agent_min_tasks: 3          # no flag before this many tasks
gates:                        # human gates. Agents never pass them. HUMAN-ONLY FILE (guard-protected).
  intent_approval: human      # no code for a task until its intent.md is approved: merged on GitHub main (method A), eng-approve, or chat if enabled
  spec_approval: $spec_gate   # true: every spec needs eng-approve spec. Otherwise only risk classes or risk_tier high
  branch_prefix: "eng/"       # task branches are eng/<slug>; the gates find the task from the branch
  merge: human                # at autonomy L0 (default). Agents merge only when .engineering/autonomy.yaml on main says L1+ and the guard's checks pass
  production_deploy: human    # always, at every autonomy level
  publish: human
watch:                        # read-only checks eng-release-ops runs after a merge (watch.sh). You write them.
  window_minutes: 30
  interval_minutes: 10
  checks:                     # e.g. - "curl -fsS https://staging.example.com/health"
models:                       # model tier per role: fast = cheap and quick, medium, strong; script = mostly runs scripts
  ba: fast
  lead: fast
  architect: strong
  builder: medium
  verifier: strong            # and another model family than the builder when available
  release-ops: script
  judge: different-family     # eval judge differs from every candidate
budgets:                      # tokens per stage and per task; budget.sh stops the task when one is spent (exit 6)
  intake_tokens: 20000
  design_tokens: 60000
  build_tokens: 150000
  simplify_tokens: 40000
  verify_tokens: 80000
  pr_tokens: 20000
  total_tokens: 400000
YAML
}
if [ $print -eq 1 ]; then project_yaml; exit 0; fi

log() { printf '  %-8s %s\n' "$1" "$2"; }
echo "Onboarding $name ($repo)"
E="$repo/.engineering"
mkdir -p "$E/hooks" "$E/templates/maintain" "$E/templates/ci" "$E/evals/tasks" "$E/work" "$E/maintain"

# ---- project config ----
if [ -f "$E/project.yaml" ] && [ $force -eq 0 ]; then log kept ".engineering/project.yaml"
else project_yaml > "$E/project.yaml"; log wrote ".engineering/project.yaml"; fi

# ---- managed scripts and templates (always refreshed) ----
for s in check round runlog budget scope watch autonomy chat-approve ci-rounds; do cp "$kit/scripts/$s.sh" "$E/"; done
cp "$kit/hooks/guard-shell.sh" "$kit/hooks/guard.py" "$kit/hooks/guard-legacy.sh" "$E/hooks/"
cp "$kit/evals/run.sh" "$E/evals/run.sh"
cp "$kit"/templates/*.md "$kit/templates/decisions.tsv" "$kit/templates/autonomy.yaml" "$E/templates/"
cp "$kit"/templates/maintain/* "$E/templates/maintain/"
cp "$kit"/templates/ci/* "$E/templates/ci/"
rm -rf "$E/evals/tasks/_template"; cp -R "$kit/evals/tasks/_template" "$E/evals/tasks/_template"
chmod +x "$E"/*.sh "$E/hooks/guard-shell.sh" "$E/hooks/guard.py" "$E/hooks/guard-legacy.sh" "$E/evals/run.sh"
if [ -f "$E/autonomy.yaml" ]; then log kept ".engineering/autonomy.yaml ($(sed -n 's/^level: *//p' "$E/autonomy.yaml"))"
else sed "s|__SINCE__|$(date +%Y-%m-%dT%H:%M:%S)|" "$kit/templates/autonomy.yaml" > "$E/autonomy.yaml"; log wrote ".engineering/autonomy.yaml (L0: a human merges every PR)"; fi
if [ -f "$E/project.yaml" ] && ! grep -q 'intent_approval:' "$E/project.yaml"; then
  log NOTE "project.yaml has no gates.intent_approval: the intent gate is off. Add '  intent_approval: human' under gates: to turn it on (or re-run with --force)."
fi
for f in bands.yaml runbook.md; do [ -f "$E/maintain/$f" ] || cp "$kit/templates/maintain/$f" "$E/maintain/$f"; done
touch "$E/work/.gitkeep"
printf 'state/\nevidence/\nevals/results/\n' > "$E/.gitignore"
log wrote ".engineering/{check,round,runlog,budget,scope,watch,autonomy,chat-approve,ci-rounds}.sh, hooks/, templates/, evals/, maintain/"

# ---- roles (subagents) ----
"$kit/scripts/gen-agents.sh" cursor "$repo/.cursor/agents"
"$kit/scripts/gen-agents.sh" claude "$repo/.claude/agents"
log wrote ".cursor/agents/eng-*.md, .claude/agents/eng-*.md ($(find "$kit/roles" -name '*.md' | wc -l | tr -d ' ') roles; stale generated ones removed)"

# ---- skills: one copy in .cursor/skills, relative symlinks in .claude/skills ----
mkdir -p "$repo/.cursor/skills" "$repo/.claude/skills"
for s in "$kit"/skills/eng-*; do
  b=$(basename "$s")
  rm -rf "$repo/.cursor/skills/$b"; cp -R "$s" "$repo/.cursor/skills/$b"
  ln -sfn "../../.cursor/skills/$b" "$repo/.claude/skills/$b"
done
log wrote ".cursor/skills/eng-* (+ .claude/skills symlinks)"

# ---- verify skill stub (kept once written) ----
V="$repo/.cursor/skills/verify-$name"
if [ -f "$V/SKILL.md" ]; then log kept ".cursor/skills/verify-$name/"
else
  mkdir -p "$V/features"
  checks=$(for k in lint typecheck test; do c=$(d "cmd_$k"); if [ -n "$c" ]; then printf '`%s` ' "$c"; fi; done)
  dev=$(d cmd_dev); [ -n "$dev" ] || dev="TODO-VERIFY: no dev command detected"
  sed -e "s|__APP__|$name|g" -e "s|__SURFACE__|$(d surface)|g" -e "s|__STACKS__|$(d stacks)|g" \
      -e "s|__DEV__|$dev|g" -e "s|__CHECKS__|${checks:-none detected}|g" "$kit/templates/verify-SKILL.md" > "$V/SKILL.md"
  printf '# Feature map: %s\n\nOne file per user-facing feature. Run /eng-create-verify-skill to seed it.\n' "$name" > "$V/features/README.md"
  log wrote ".cursor/skills/verify-$name/ (stub)"
fi
ln -sfn "../../.cursor/skills/verify-$name" "$repo/.claude/skills/verify-$name"

# ---- hooks configs ----
merge_json() { # file template jq-path... (adds the kit's entries for each event that has no guard yet)
  f=$1 tpl=$2; shift 2
  if [ ! -f "$f" ]; then mkdir -p "$(dirname "$f")"; cp "$tpl" "$f"; log wrote "${f#"$repo"/}"; return; fi
  if ! command -v jq >/dev/null 2>&1; then
    if grep -q 'guard-shell.sh' "$f"; then log kept "${f#"$repo"/} (jq missing: compare with $tpl by hand)"; else log WARN "jq missing: add the entries from $tpl to ${f#"$repo"/} by hand"; fi
    return
  fi
  changed=0
  for path in "$@"; do
    if [ "$(jq "[$path // [] | .. | strings | select(contains(\"guard-shell.sh\"))] | length" "$f" 2>/dev/null)" = 0 ]; then
      tmp=$(mktemp)
      if jq --slurpfile t "$tpl" "$path |= ((. // []) + (\$t[0]$path))" "$f" > "$tmp"; then mv "$tmp" "$f"; changed=1
      else rm -f "$tmp"; log WARN "could not merge $path into ${f#"$repo"/}; add it from $tpl by hand"; fi
    elif [ "$path" = '.hooks.PreToolUse' ] && [ "$(jq '[.hooks.PreToolUse[]? | select((.matcher // "") | test("Write"))] | length' "$f")" = 0 ]; then
      tmp=$(mktemp)
      jq --slurpfile t "$tpl" '.hooks.PreToolUse += [$t[0].hooks.PreToolUse[] | select(.matcher | test("Write"))]' "$f" > "$tmp" && mv "$tmp" "$f" && changed=1
    fi
  done
  if [ $changed -eq 1 ]; then log merged "${f#"$repo"/}"; else log kept "${f#"$repo"/} (guard already present)"; fi
}
merge_json "$repo/.cursor/hooks.json" "$kit/hooks/cursor-hooks.json" '.hooks.beforeShellExecution' '.hooks.preToolUse' '.hooks.subagentStart'
merge_json "$repo/.claude/settings.json" "$kit/hooks/claude-settings.json" '.hooks.PreToolUse'

# ---- GitHub: CI workflow (the required eng-checks status) and CODEOWNERS ----
# Insert Fix-round proof into an existing eng-checks.yml that lacks it (after Project checks
# or the last check.sh run). Do not rewrite the whole file. Agents still cannot edit workflows.
insert_fix_round_proof() { # file: exit 0 inserted, 1 no placement, 2 already has the step
  f=$1
  grep -q 'name: Fix-round proof' "$f" && return 2
  stepf=$(mktemp)
  awk '/name: Fix-round proof/{p=1} p{print} p && /ci-rounds\.sh --ci/{exit}' "$kit/templates/ci/eng-checks.yml" > "$stepf"
  [ -s "$stepf" ] || { rm -f "$stepf"; return 1; }
  irc=0; python3 "$kit/scripts/insert-fix-round-proof.py" "$f" "$stepf" || irc=$?
  rm -f "$stepf"
  return "$irc"
}

W="$repo/.github/workflows/eng-checks.yml"
if [ $ci -eq 0 ]; then log skipped ".github/workflows/eng-checks.yml (--no-ci)"
elif [ -f "$W" ] && ! { head -1 "$W" | grep -q '^# Written by eng-new' && grep -q 'Add your stack.s setup step' "$W" && ! grep -qE '^  eng-checks:|^    name: eng-checks' "$W"; }; then
  if grep -q 'name: Fix-round proof' "$W"; then
    log kept ".github/workflows/eng-checks.yml"
  else
    irc=0; insert_fix_round_proof "$W" || irc=$?
    case $irc in
      0) log updated ".github/workflows/eng-checks.yml (added Fix-round proof)" ;;
      2) log kept ".github/workflows/eng-checks.yml" ;;
      *) log kept ".github/workflows/eng-checks.yml"
         log NOTE "the workflow has no Project checks / check.sh step; add the Fix-round proof step from templates/ci/eng-checks.yml by hand (placement was not invented)" ;;
    esac
  fi
  grep -qE '^  eng-checks:|^    name: eng-checks' "$W" || log NOTE "the workflow has no job named eng-checks; branch protection requires that status, so rename the job (name: eng-checks) or pass --check-name to eng-github"
else
  [ -f "$W" ] && upgraded=1 || upgraded=0
  setup=""
  case ",$(d stacks)," in *,node,*) setup="$setup      - uses: actions/setup-node@v4
        with: { node-version: 22 }
      - run: npm ci || npm install
" ;; esac
  case ",$(d stacks)," in *,python,*) setup="$setup      - uses: actions/setup-python@v5
        with: { python-version: \"3.12\" }
      - run: pip install pytest
" ;; esac
  case ",$(d stacks)," in *,go,*) setup="$setup      - uses: actions/setup-go@v5
        with: { go-version: stable }
" ;; esac
  case ",$(d stacks)," in *,ruby,*) setup="$setup      - uses: ruby/setup-ruby@v1
        with: { ruby-version: \"3.3\", bundler-cache: true }
" ;; esac
  case ",$(d stacks)," in *,java,*) setup="$setup      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: \"17\" }
" ;; esac
  mkdir -p "$(dirname "$W")"
  awk -v s="${setup%$'\n'}" '/Add your stack.s setup step/{ if (s != "") print s; else print; next } {print}' "$kit/templates/ci/eng-checks.yml" > "$W"
  if [ "$upgraded" -eq 1 ]; then log updated ".github/workflows/eng-checks.yml (unedited pre-0.5 kit file: job now reports eng-checks, runs on main too)"
  else log wrote ".github/workflows/eng-checks.yml (required status check eng-checks; nothing pushed)"; fi
fi

# ---- kit-upgrade baseline on existing run logs (append-only; never rewrite old rows) ----
ver=$(tr -d '[:space:]' < "$kit/VERSION" 2>/dev/null || echo 0.7.4)
ts=$(date -Iseconds 2>/dev/null || date +%Y-%m-%dT%H:%M:%S%z)
marked=0
for logf in "$repo"/.engineering/work/*/run.log; do
  [ -f "$logf" ] || continue
  grep -q '^# kit-upgrade' "$logf" && continue
  printf '# kit-upgrade %s\tbaseline\t%s\trounds before this line are not judged by ci-rounds R1-R5/R7\n' "$ver" "$ts" >> "$logf"
  marked=$((marked + 1))
done
if [ "$marked" -gt 0 ]; then log updated "$marked run.log file(s) (appended kit-upgrade $ver baseline)"
else log kept "run.log baselines (none needed)"; fi

CO="$repo/.github/CODEOWNERS"
if [ -f "$CO" ]; then log kept ".github/CODEOWNERS"
elif [ -n "$owner" ]; then mkdir -p "$repo/.github"; printf '# Every change needs a review from the owner. Agents never edit this file.\n* @%s\n' "$owner" > "$CO"; log wrote ".github/CODEOWNERS (* @$owner)"
else log NOTE "no .github/CODEOWNERS: pass --owner <your GitHub login> (or eng-github --owner) so main needs your review"; fi

# ---- AGENTS.md managed block, CLAUDE.md pointer, REVIEW.md ----
block=$(sed -e "s|__MAX_ROUNDS__|$(sed -n 's/^  max_fix_rounds: *\([0-9]*\).*/\1/p' "$E/project.yaml")|" -e "s|__APP__|$name|" "$kit/templates/AGENTS.project.md")
A="$repo/AGENTS.md"
if [ ! -f "$A" ]; then
  {
    echo "# $name"; echo
    echo "## Commands"
    for k in lint typecheck test build dev; do c=$(d "cmd_$k"); if [ -n "$c" ]; then echo "- $k: \`$c\`"; fi; done
    echo "- all checks: \`.engineering/check.sh\`"; echo
    echo "## Things agents get wrong here"
    echo "- (add a line only after the same mistake happens twice, then turn it into a check with /eng-correct)"; echo
    printf '%s\n' "$block"
  } > "$A"; log wrote "AGENTS.md"
elif grep -q 'engineering-team:begin' "$A"; then
  tmp=$(mktemp)
  awk -v blk="$block" '/engineering-team:begin/{print blk; skip=1; next} /engineering-team:end/{skip=0; next} !skip' "$A" > "$tmp" && mv "$tmp" "$A"
  log updated "AGENTS.md (managed block)"
else
  printf '\n%s\n' "$block" >> "$A"; log appended "AGENTS.md (managed block)"
fi
C="$repo/CLAUDE.md"
if [ ! -f "$C" ]; then echo "@AGENTS.md" > "$C"; log wrote "CLAUDE.md (pointer to AGENTS.md)"
elif grep -q 'AGENTS.md' "$C"; then log kept "CLAUDE.md"
else printf '\n@AGENTS.md\n' >> "$C"; log appended "CLAUDE.md (@AGENTS.md import)"; fi
if [ -f "$repo/REVIEW.md" ]; then log kept "REVIEW.md"; else cp "$kit/templates/REVIEW.md" "$repo/REVIEW.md"; log wrote "REVIEW.md"; fi

# ---- git pre-commit secret scan ----
if [ $githook -eq 1 ] && hookdir=$(git -C "$repo" rev-parse --git-path hooks 2>/dev/null); then
  case $hookdir in /*) ;; *) hookdir="$repo/$hookdir" ;; esac
  pc="$hookdir/pre-commit"
  if [ -e "$pc" ] && grep -q 'check.sh" --secrets-only' "$pc"; then log kept ".git/hooks/pre-commit"
  elif [ -e "$pc" ]; then log WARN ".git/hooks/pre-commit exists; add this line to it: .engineering/check.sh --secrets-only"
  else mkdir -p "$hookdir"; printf '#!/bin/sh\nexec "$(git rev-parse --show-toplevel)/.engineering/check.sh" --secrets-only\n' > "$pc"; chmod +x "$pc"; log wrote ".git/hooks/pre-commit (secret scan)"; fi
elif [ $githook -eq 1 ]; then log WARN "not a git repo: no pre-commit hook. Agents need git for branches and worktrees."
fi

# ---- registry ----
R=${ENG_REGISTRY:-$kit/projects.yaml}   # tests point this elsewhere
[ -f "$R" ] || printf '# Registry of onboarded projects. Written by scripts/onboard-project.sh.\nprojects:\n' > "$R"
tmp=$(mktemp)
awk -v p="    path: $repo" '
  /^  - name: /{ if (n) { if (!drop) printf "%s", buf }; buf=$0 "\n"; n=1; drop=0; next }
  n { buf=buf $0 "\n"; if ($0==p) drop=1; next }
  { print }
  END { if (n && !drop) printf "%s", buf }' "$R" > "$tmp"
cat >> "$tmp" <<REG
  - name: $name
    path: $repo
    stacks: $(d stacks)
    risk_tier: $(sed -n 's/^risk_tier: *//p' "$E/project.yaml")
    onboarded: $today
REG
mv "$tmp" "$R"
log updated "registry $R"

echo
echo "Detected: stacks=$(d stacks) surface=$(d surface) risk=$(sed -n 's/^risk_tier: *//p' "$E/project.yaml")"
for k in lint typecheck test build dev; do printf '  %-9s %s\n' "$k" "$(d "cmd_$k")"; done
if [ -n "$(d subprojects)" ]; then echo "  subprojects: $(d subprojects) (add their commands to project.yaml if CI should run them)"; fi
echo
echo "Next (GitHub-first, see docs/GITHUB.md in the kit):"
echo "  1. review .engineering/project.yaml, commit on a branch, push, and merge it through a PR"
echo "  2. eng-github --repo $repo${owner:+ --owner $owner}          (dry run), then eng-github --apply yourself"
echo "  3. give the agents their own GitHub identity or token without merge or admin rights"
echo "  4. ask Eng Lead in OpenBot chat for the first task; it runs /eng-create-verify-skill once"
