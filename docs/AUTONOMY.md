# Merge autonomy: L0 to L3

Agents merging their own PRs is a goal, not a default. The kit starts every project at L0 (every merge human) and lets you raise the level when the run logs show the team is reliable. No level ever deploys to production or publishes.

## Levels

| Level | Who merges | The guard allows `gh pr merge` only when all of these hold |
| --- | --- | --- |
| L0 (default) | Human | Never for agents |
| L1 | Release & Ops, once | Verifier PASS is the last VERIFY line in the task's `run.log` at the PR head SHA (or only `.engineering/work/<slug>/` changed after it); every CI check SUCCESS, NEUTRAL or SKIPPED, and at least one; intent approved (and spec if H2 applies), hashes still match; at most 200 changed lines and 10 files; head branch `eng/<slug>`, base main, not draft; no risk class marked in `spec.md`; project not `risk_tier: high` (on main or in the tree); no edits or deletions in existing test files |
| L2 | Release & Ops, once | As L1 with at most 600 lines and 25 files; test edits and `risk_tier: high` allowed (still no risk class) |
| L3 | Release & Ops, once | As L2 with at most 1500 lines and 60 files; risk classes new-architecture, security, public-api allowed when the human approved the spec (`eng-approve spec`) |
| Never | Human | Migration or money risk class (one-way doors); `--admin` or `--auto`; any PR file under hooks, scripts, `.engineering/autonomy.yaml`, `project.yaml`, `.github/workflows/`, `.cursor/`, `.claude/`, `.grok/`, `AGENTS.md`, `CLAUDE.md`, `REVIEW.md`; production deploys and publishing |

Only facts a machine can check count. Anything the guard cannot read (gh fails, no CI result, no run log, unreadable data) means deny. The limits are in `.engineering/autonomy.yaml`.

## Where the level comes from, and why an agent cannot raise it

- The guard reads `.engineering/autonomy.yaml` from main (or `master`), never from the working tree: both the local branch and GitHub's copy (`origin/main`) when the clone has it, and the lower level wins. A stray edit on a branch, or a commit only on the local main, raises nothing.
- The guard denies agent writes to the file (shell redirects, `sed -i`, `cp`, `tee`, python `open`, Edit/Write tools), agent commits that include it, `eng-autonomy set` run by an agent, and any PR touching it at any level.
- `eng-autonomy set L<n>` refuses without a terminal and asks you to type a confirmation. It writes `level` and a new `since`; you commit it on main yourself.
- Pushing to main is denied for agents by the guard and, everywhere, by GitHub branch protection: a PR that touches the file needs your review as code owner (docs/GITHUB.md).

Tested in `tests/test-autonomy.sh` (43 cases, a stubbed `gh` returning fixtures): every level allow and deny path, an agent editing the working-tree file to L3 (still L0), Edit/Write/Delete tool attempts, committing the file, `eng-autonomy set` from an agent and without a terminal, set-but-not-committed, and an incident.

## Incidents drop to L0

`runlog.sh incident <slug> "<what>"` (Release & Ops when `watch.sh` fails, or you) writes an INCIDENT line to the task's run log and to `<git common dir>/eng-incidents.log`. Any incident dated on or after `since` makes the effective level L0 at once. To go back up, fix the cause and run `eng-autonomy set` again, which moves `since`.

## Metrics and promotion

`runlog.sh stats` (and `eng-autonomy status`) computes from the run logs since `since`, nothing else: tasks verified, PASS on the first verify, fix rounds, re-plans, escalations, merges (human and auto), incidents after merge, and reverts (`runlog.sh revert <slug> <sha|PR>`) as a share of merges. It also counts revert commits on main in git and says so when they outnumber the logged ones. With no logs it says so and prints zeros; it never estimates. It then compares against the promotion hints in `autonomy.yaml` (defaults: 10/25/50 tasks, 70/80/90% first-pass PASS, 0 incidents, at most 10/5/2% of merges reverted for L1/L2/L3; Lauren Tan's team reports about 0.5% after months of turning corrections into checks) and prints "eligible" or "stay". You decide; nothing promotes itself.

## What still has to hold outside the kit

- The guard runs only where hooks run (Grok Build sessions and cloud agents, Claude Code). A Grok Bot agent on its own machine or a script in your terminal is not checked. GitHub is the layer that holds everywhere: `eng-github --apply` sets protected main with a required `eng-checks` status and your review (docs/GITHUB.md). If agents use your own GitHub account, GitHub cannot tell their merges from yours; stay at L0 until they have their own identity.
- Approvals and incidents live in the local clone's git directory. A fresh clone or a cloud agent VM starts with none: approvals missing means the gate is closed (safe), but incidents recorded elsewhere are not seen there (not safe). Record incidents on the machine where agents merge.
- Same-OS-user limits: see docs/GUARD.md. A determined agent running as you can forge local files the guard trusts by routes no hook sees. The levels are guardrails for honest mistakes and drift, not a security boundary against a hostile agent.
