# Running the team from Grok Bot chat (primary mode)

Since v0.5 the six roles run as Grok Bot chat agents (Eng BA, Eng Lead, Eng Architect, Eng Builder, Eng Verifier, Eng Release & Ops; prompts in docs/GROK-BOT-AGENTS.md) and work through GitHub. No editor is needed. Editor use (Grok Build Agents Window, Terminal UI, Claude Code; docs/GROK-BUILD.md) keeps working and is secondary.

## Setup, once per project

You (the owner):
1. Create the GitHub repo and push `main` (for a new project: `eng-new <name> --stack <s> --owner <login>` first).
2. Set the protection from your own computer, not the agents' machine: `eng-github --repo <path> --owner <login>` (dry run, read it), then `eng-github --apply ...`, then `eng-github check`. No kit on your computer? Set the same items by hand in Settings > Branches (docs/GITHUB.md lists them). Never leave an admin login on the agents' machine: the agents run as the same OS user and would inherit it.
3. Give the agents their own GitHub identity: a second account with the Write role (recommended) or a fine-grained token without Administration (docs/GITHUB.md). On the agents' machine: `gh auth login` as that identity.
4. Leave `.engineering/autonomy.yaml` at L0 and `chat_approval: disabled` unless you decide otherwise.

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
| Grok Bot agent launches a Grok Build cloud agent on the GitHub repo, on `eng/<slug>` | Yes: cloud agents run the repo's `.cursor/hooks.json` | Preferred for real code: own VM, long runs, parallel units |
| Grok Bot agent edits on its own machine | No | Small changes. Before every git push, gh, deploy-like or deleting command it runs `python3 .engineering/hooks/guard.py check-command "$PWD" "<cmd>"` and obeys a deny. Advisory only: nothing forces it |
| Your editor (Grok Build, Claude Code) | Yes | When you want to drive by hand |

Whatever the path, nothing reaches `main` without a PR, a green `eng-checks` and your review.

## Models and token budgets per agent
Set each agent's model in its settings by the tier in `models:` of `.engineering/project.yaml`:

| Agent | Tier | Why |
|---|---|---|
| Eng BA, Eng Lead | fast (cheap, quick) | questions, routing, briefs |
| Eng Architect | strong | options, risk classes, re-plans |
| Eng Builder | medium | code against a written plan |
| Eng Verifier | strong, another family than the Builder | independent proof |
| Eng Release & Ops | fast | mostly runs scripts (gh, watch.sh) |

Every agent records the tokens its stage used with `.engineering/budget.sh <slug> spend <NODE> <tokens> --by <role>` (numbers from the runtime's usage report). Exit 6 means the stage or task budget in `budgets:` is spent: the agent stops and reports. Only the owner resets or raises a budget (`budget.sh <slug> --reset`, or edit project.yaml).

## Limits of this mode

| Limit | Consequence | What the kit does |
| --- | --- | --- |
| Hooks do not run for Grok Bot shell commands | Merge levels, the intent gate and protected files are not enforced on the agents' machine | GitHub enforces the rules that matter (protected main, required review and check). The agents call the same scripts and the advisory `check-command` |
| Agents share one machine and OS user | A bot is not a security boundary; any bot can read what another can, including `gh` credentials | Only the agents' low-privilege identity lives there. No admin logins, no production secrets |
| Verifier independence is procedural | A Verifier bot could read the Builder's chat or files | The Lead hands the Verifier a SHA and paths only; the Builder never messages it |
| The BA's write boundary is not enforced | Nothing stops a bot from editing other files | `scope.sh` after each role, and the intent you merge is the one that counts |
| Chat approval trusts the agent | A drifting agent could record an approval you did not give | Off by default; when on, low risk only, logged with the message id and shown in the PR |
| No terminal for you inside a bot | `eng-approve` and `eng-autonomy set` refuse without one | Approve on GitHub instead (method A) |
| Actions outside GitHub (messages, tickets, posts) | Visible to others | The prompts say: draft, then ask you |

Keep projects at L0 while the roles run as Grok Bot agents, and always while the agents use your own GitHub account.

## Suggested Grok Bot routines

None exists until you create it; each is a Grok Bot routine you set up from chat, at L0, opening PRs at most. Ideas adapted from Lauren Tan's samwise bot and her routines.
1. **Morning catch-up** (daily, before you start): `/eng-catchup` for every project in `projects.yaml`; one message with what needs you first.
2. **Codebase gardening** (nightly or weekly): pick one class of small rot (a lint rule with existing violations, flaky tests from CI history, dead exports, stale docs, a prose rule a check could enforce via `/eng-prune-prose`). One small PR per class, verified like any task, never more than a few per night.
3. **Issue triage** (on new issues, or hourly): read new GitHub issues, draft an `intent.md` for each actionable one and post nothing; send you the list with a ready "do it" line.
4. **Revert and incident watch** (daily): compare merges with reverts on main; ask Release & Ops to log each with `runlog.sh revert` so the revert rate in `runlog.sh stats` and per agent in `runlog.sh agents` stays true, and send each cause to `/eng-correct`.
5. **Nightly evals** when the project has `.engineering/evals/tasks/`: run them and report the pass-rate trend.

Unverified: whether a routine can launch a Grok Build cloud agent directly without a connector. Start with one low-risk repo.
