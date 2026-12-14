# Running the team from OpenBot chat (primary mode)

The six roles run as OpenBot agents (Eng BA, Eng Lead, Eng Architect, Eng Builder, Eng Verifier, Eng Release & Ops) and work through GitHub. No editor is needed. Editor use (Grok Build Agents Window, Terminal UI, Claude Code; archived at docs/archive/GROK-BUILD.md) keeps working and is secondary. The Grok Bot predecessor of this mode is preserved, unedited, at docs/archive/GROK-BOT.md and docs/archive/GROK-BOT-AGENTS.md for provenance; do not follow its setup steps.

## The six agents

Generate one prompt file per role from the single source in roles/*.md and set each file's content as the matching OpenBot agent's instructions:

    scripts/gen-agents.sh openbot <out-dir>   # writes eng-ba.md ... eng-release-ops.md

Each generated file carries `name:`, `description:`, `model_tier:` and `readonly:` in its frontmatter. OpenBot has no per-file tool list, so treat those fields as instructions to the agent, and pick the agent's model in its settings by the tier:

| Agent | File | Tier | Why |
|---|---|---|---|
| Eng BA | eng-ba.md | fast (cheap, quick) | questions, routing, briefs |
| Eng Lead | eng-lead.md | fast | questions, routing, briefs |
| Eng Architect | eng-architect.md | strong | options, risk classes, re-plans |
| Eng Builder | eng-builder.md | medium | code against a written plan |
| Eng Verifier | eng-verifier.md | strong, another family than the Builder | independent proof |
| Eng Release & Ops | eng-release-ops.md | fast | mostly runs scripts (gh, watch.sh) |

The kit does not create OpenBot agents; assigning the generated prompt to an agent is a one-time manual step on the OpenBot host. Re-run the generator after editing roles/*.md and update the agent instructions from the new file.

## Handoffs go by file, not by chat

OpenBot agents are separate sessions that may share one machine and filesystem. A role never assumes a teammate heard anything in chat: every handoff is a file in the repo (brief from `runlog.sh brief`, run-log lines, `.engineering/state/<slug>.yaml`, artifacts under `.engineering/work/<slug>/`). The Lead resumes from state and the run log after any lost context (`runlog.sh resume <slug>`), never from chat history. The Verifier receives a SHA and file paths only, never the Builder's messages, because on a shared filesystem independence is procedural.

Every agent records the tokens its stage used with `.engineering/budget.sh <slug> spend <NODE> <tokens> --by <role>` (numbers from the runtime's usage report). Exit 6 means the stage or task budget in `budgets:` is spent: the agent stops and reports. Only the owner resets or raises a budget (`budget.sh <slug> --reset`, or edit project.yaml).

## Setup, once per project

You (the owner):
1. Create the GitHub repo and push `main` (for a new project: `eng-onboard <path>` first, or `eng-new <name> --stack <s> --owner <login>`).
2. Set the protection from your own computer, not the agents' machine: `eng-github --repo <path> --owner <login>` (dry run, read it), then `eng-github --apply ...`, then `eng-github check`. No kit on your computer? Set the same items by hand in Settings > Branches (docs/GITHUB.md lists them). Never leave an admin login on the agents' machine: the agents run as the same OS user and would inherit it.
3. Give the agents their own GitHub identity: a second account with the Write role (recommended) or a fine-grained token without Administration (docs/GITHUB.md). On the agents' machine: `gh auth login` as that identity.
4. Create the six OpenBot agents from the generated prompts (above) and leave `.engineering/autonomy.yaml` at L0 and `chat_approval: disabled` unless you decide otherwise.

The agents (on their machine, with your go-ahead): clone the repo, `eng-onboard <path>` on a branch, open a PR with the result for you to merge, then `/eng-create-verify-skill` as the first task.

## A task, day to day (approval method A)

1. You write to Eng Lead in chat: what you want and how you will know it is done.
2. Eng Lead decides the path. Vague or large: Eng BA asks you up to three questions a turn and writes `intent.md`. Small and clear: the Lead writes a minimal one.
3. Eng Lead opens a PR that holds only the intent (`intent/<slug>`) and sends you the link. You read it and **merge it on GitHub**. That is the approval (method A). To change it, comment; the BA edits and you merge the new version.
4. Eng Lead fetches, confirms with `guard.py approval . intent <slug>`, and writes `restate.md`: the goal in its own words, the done check, what it will not do. You answer "đúng" or correct it.
5. Architect spec and plan (a risky spec gets its own spec-only PR for you to merge), Builder code, Architect simplify review, Verifier proof with runtime evidence (`verify-report.md`).
6. Eng Release & Ops opens the code PR with `pr.md` (evidence, merge danger, rollback) and watches `eng-checks`.
7. You review and merge on GitHub. Release & Ops watches after the merge and reports.
8. After an unattended run, ask for `/eng-catchup`: what needs you, what merged, what was reverted, evidence sampled.

Fallbacks for step 3: `eng-approve intent <slug>` in a terminal (method C), or, if you switched it on for a low-risk project, writing `duyệt intent <slug>` in chat (method B, weaker: it trusts the agent).

## Where code changes run

| Path | Hooks (guard) | Use for |
| --- | --- | --- |
| OpenBot agent edits on its own machine | No | Small changes. Before every git push, gh, deploy-like or deleting command it runs `python3 .engineering/hooks/guard.py check-command "$PWD" "<cmd>"` and obeys a deny. Advisory only: nothing forces it |
| OpenBot agent launches a Grok Build cloud agent on the GitHub repo, on `eng/<slug>` | Yes: cloud agents run the repo's `.cursor/hooks.json` | Real code: own VM, long runs, parallel units; also keeps the Builder off the agents' machine |
| Your editor (Grok Build, Claude Code) | Yes | When you want to drive by hand |

Whatever the path, nothing reaches `main` without a PR, a green `eng-checks` and your review.

## Limits of this mode

| Limit | Consequence | What the kit does |
| --- | --- | --- |
| Hooks do not run for OpenBot shell commands | Merge levels, the intent gate and protected files are not enforced on the agents' machine | GitHub enforces the rules that matter (protected main, required review and check). The agents call the same scripts and the advisory `check-command` |
| Agents share one machine, OS user and filesystem | A bot is not a security boundary; any bot can read what another can, including `gh` credentials and each other's chat files | Only the agents' low-privilege identity lives there. No admin logins, no production secrets |
| Verifier independence is procedural | A Verifier agent could read the Builder's files | The Lead hands the Verifier a SHA and paths only; the Builder never messages it |
| The BA's write boundary is not enforced | Nothing stops a bot from editing other files | `scope.sh` after each role, and the intent you merge is the one that counts |
| Chat approval trusts the agent | A drifting agent could record an approval you did not give | Off by default; when on, low risk only, logged with the message id and shown in the PR |
| No terminal for you inside a bot | `eng-approve` and `eng-autonomy set` refuse without one | Approve on GitHub instead (method A) |
| Actions outside GitHub (messages, tickets, posts) | Visible to others | The prompts say: draft, then ask you |

Keep projects at L0 while the roles run as OpenBot agents, and always while the agents use your own GitHub account.

## Suggested OpenBot routines

None exists until you create it; each is a scheduled OpenBot automation you set up on the host, at L0, opening PRs at most. Ideas adapted from Lauren Tan's samwise bot and her routines.
1. **Morning catch-up** (daily, before you start): `/eng-catchup` for every project in `projects.yaml`; one message with what needs you first.
2. **Codebase gardening** (nightly or weekly): pick one class of small rot (a lint rule with existing violations, flaky tests from CI history, dead exports, stale docs, a prose rule a check could enforce via `/eng-prune-prose`). One small PR per class, verified like any task, never more than a few per night.
3. **Issue triage** (on new issues, or hourly): read new GitHub issues, draft an `intent.md` for each actionable one and post nothing; send you the list with a ready "do it" line.
4. **Revert and incident watch** (daily): compare merges with reverts on main; ask Release & Ops to log each with `runlog.sh revert` so the revert rate in `runlog.sh stats` and per agent in `runlog.sh agents` stays true, and send each cause to `/eng-correct`.
5. **Nightly evals** when the project has `.engineering/evals/tasks/`: run them and report the pass-rate trend.

Start with one low-risk repo.
