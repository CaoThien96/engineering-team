# engineering-team

A stack-agnostic team of six coding agents you install once and onboard into any repo. The primary mode is OpenBot: you talk to the six role agents in OpenBot chat, they work on a box and on GitHub, handoffs go by file (brief, run log, state), and GitHub enforces the rules. Grok Build (Agents Window, Terminal UI, cloud agents) and Claude Code still work as a secondary mode; their docs are archived under `docs/archive/`.

- Six roles in order: BA, Lead, Architect, Builder, Verifier, Release & Ops (`eng-ba` ... `eng-release-ops`), wired as a graph with file handoffs. The BA turns a vague request into a short `intent.md`; small, clear requests skip it. See docs/ARCHITECTURE.md.
- GitHub is the enforcement layer: protected main (pull request, your review as code owner, required `eng-checks` status, no force-push or deletion), CODEOWNERS, agents on their own identity. `eng-github` sets it up (dry run by default). See docs/GITHUB.md.
- You approve by merging (method A, default): the Lead opens a PR holding only the intent (and, for risky work, only the spec); merging it is your approval, and the guard checks that the exact file is on main. Chat approval (method B) is off until you enable it on main, and only for low-risk projects. `eng-approve` in a terminal (method C) still works.
- Before design the Lead restates the goal in its own words for you to confirm. Done means runtime evidence: a Verifier report with commands, outputs and evidence files; a PASS without one is refused.
- Loops counted by script: 2 fix rounds, a re-plan, 1 more round, then escalate to you. Append-only run log per task; `runlog.sh stats` reports first-pass rate, incidents and the revert rate; `runlog.sh catchup` summarizes what happened overnight.
- Token economy: the orchestrate skill loads one stage file at a time, briefs are capped at about 500 tokens (paths, not chat), each task has a machine-readable `state/<slug>.yaml`, the VERIFY brief carries only the diff package, `budget.sh` stops a task when a stage or task token budget is spent, and roles carry a model tier (fast, medium, strong).
- Merge autonomy L0 (every merge yours, the default) to L3, read from main; promotion needs a low revert rate. Agents never merge at L0, never push to main, never approve, never deploy to production. See docs/AUTONOMY.md.
- Guard hook (docs/GUARD.md, with its known holes) in Grok Build and Claude Code, advisory `guard.py check-command` for OpenBot agents on their box, one-command `check.sh` (also in CI), write scope per role, secret scan pre-commit.
- Ideas from Anthropic's AI-native SDLC playbook and from Lauren Tan's talks and pstack (MIT). See docs/SOURCES.md and NOTICE.

## Install (once per machine)

Requires `bash` and `git`; `python3` for the full guard; `gh` for GitHub steps; `jq` is required to run the self-tests (`tests/run-all.sh` exits 2 without it, since the guard suites build their payloads with it). macOS and Linux.

    unzip engineering-team.zip -d ~/tools
    cd ~/tools/engineering-team
    ./install.sh        # links ~/.engineering-team, eng-onboard, eng-new, eng-approve, eng-autonomy, eng-github
    tests/run-all.sh    # optional self-test

Make sure `~/.local/bin` is on your PATH. `./install.sh --uninstall` removes only the links.

## One-time setup with GitHub (OpenBot mode)

1. Agent identity: a separate GitHub account for agents (best), or a fine-grained token limited to the project repos with contents, pull requests and checks read/write and no admin. If agents use your own account, GitHub cannot tell their actions from yours. Log the agents' box in with that identity only; keep your admin login off it.
2. Onboard and push the setup on a branch, then open a PR and merge it yourself (below).
3. From your own computer (admin login): `eng-github --repo <path>` to preview, `eng-github --apply --owner <your-login>` to protect main, `eng-github check` to confirm. Or set the same rules in the GitHub web UI.
4. Generate the six role prompts with `scripts/gen-agents.sh openbot <out-dir>` and set each one as the matching OpenBot agent's instructions (see docs/OPENBOT.md for the role-to-agent mapping, handoffs and routines).

## Day to day (method A)

1. Tell Eng BA (or Eng Lead, for a small clear change) what you want, in chat.
2. Eng Lead sends a PR titled `intent: <slug>` holding only the intent. Read it, merge it: that is H1.
3. Confirm the Lead's restatement in chat. For risky work, merge the spec-only PR too (H2).
4. Agents build on `eng/<slug>` (on the box, or in a Grok Build cloud agent when the repo hooks should run), verify on the running app, and Release & Ops opens the code PR with the evidence and watches `eng-checks`.
5. Review and merge the code PR. Deploys stay yours. Each morning, ask for `/eng-catchup`.

## Start a new project

    eng-new my-app --owner <your-login>               # docs and config only, no language assumed
    eng-new my-app --stack python --dir ~/code        # also a minimal skeleton with one passing test

It writes a half-page `docs/intent.md` (who it is for, top 3 features, done means) as a draft, `docs/plan.md` whose unit 1 is a walking skeleton with `check.sh` and the verify skill, `docs/prototypes.md` for throwaway prototypes, `docs/decisions.tsv`, the CI workflow and CODEOWNERS. The spec comes later and short, after prototypes. See "Greenfield" in docs/ARCHITECTURE.md.

## Onboard an existing project

    eng-onboard ~/code/my-repo --print                # preview
    eng-onboard ~/code/my-repo --owner <your-login>   # writes files, CI workflow and CODEOWNERS
    cd ~/code/my-repo && .engineering/check.sh        # must print RESULT: PASS
    git checkout -b chore/engineering-team && git add -A && git commit -m "Add engineering team"

Then push the branch, open a PR and merge it. `--no-ci` skips the workflow. Build the verify skill once per repo with `/eng-create-verify-skill`.

Human-only commands (the guard denies them to agents): `eng-approve intent|spec <slug>`, `eng-autonomy set <level>`, `round.sh --reset`, `eng-github --apply`.

## What onboarding writes

| Path | Purpose |
| --- | --- |
| `.engineering/project.yaml` | Commands, risk tier, caps, gates, `github_remote`, `github_owner`. Yours to edit; kept on re-run |
| `.engineering/autonomy.yaml` | Merge level (L0), chat approval (disabled), promotion criteria. Human-only; read from main |
| `.engineering/{check,round,runlog,scope,watch,autonomy,chat-approve}.sh`, `hooks/`, `evals/`, `templates/`, `work/` | Scripts and artifacts |
| `.github/workflows/eng-checks.yml`, `.github/CODEOWNERS` | Required check and code owner (protected paths for agents) |
| `.cursor/agents/`, `.claude/agents/`, skills, hooks configs | Roles, skills and the guard for the editor surfaces; OpenBot role prompts come from `gen-agents.sh openbot` (docs/OPENBOT.md) |
| `AGENTS.md` managed block, `CLAUDE.md`, `REVIEW.md` | Rules for every agent |
| git `pre-commit` hook | Secret and .env scan (worktree-safe) |

## Layout

    AGENTS.md CLAUDE.md   rules for working on this kit and the team's core rules
    roles/                one file per role (single source; gen-agents.sh renders cursor, claude and openbot targets)
    skills/               eng-* skills (orchestrate, catchup, prune-prose, done-evidence, correct, ...)
    templates/            intent, greenfield intent and plan, prototypes, spec, plan, brief, REVIEW, autonomy, CI
    hooks/                guard.py + wrappers + hook configs
    scripts/              check, round, runlog, scope, watch, approve, chat-approve, autonomy, github-setup, onboard, new-project
    evals/ tests/         eval runner; self-tests (tests/run-all.sh)
    docs/                 OPENBOT (primary adapter), GITHUB, ARCHITECTURE, AUTONOMY, GUARD, SOURCES; archive/ holds the superseded GROK-BOT, GROK-BOT-AGENTS, GROK-BUILD docs
    CHANGELOG.md VERSION

License: MIT. pstack-derived ideas credited in NOTICE.
