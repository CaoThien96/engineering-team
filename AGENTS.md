# Engineering team: operating rules

These rules apply to every agent in this team, in every project. Project facts (commands, stack, risk tier, gates) live in `.engineering/project.yaml` of each repo. Read it first. The team runs mainly as six OpenBot agents working through GitHub (docs/OPENBOT.md), handing work over by file (brief + run log + state), never by expecting a teammate to answer inside the same turn; editor use (Grok Build, Claude Code) is secondary, archived under `docs/archive/`.

## The loop for every task
1. State the goal and the done check before touching code: `done means <command or observation>`.
2. The owner approves `intent.md` before any code: by merging a PR that holds only that file on GitHub (default), with `eng-approve intent <slug>` in a terminal, or in chat when the project enabled it. Then restate the goal in your own words (`restate.md`) and get it confirmed. Work on `eng/<slug>`, never on `main` or `master`.
3. Run the project checks: `.engineering/check.sh`. Paste the real output as evidence.
4. Prove behavior on the running app with the project's `verify-<app>` skill. Done means an evidence report (`verify-report.md`), not a diff.
5. Hand off to `eng-verifier` (fresh context, report only; run first, then review the diff) before calling a PR ready. `eng-release-ops` opens the PR and watches CI. The owner merges on GitHub unless `.engineering/autonomy.yaml` on main grants L1+ and the guard's checks pass.
6. Every handoff is a six-field brief (`runlog.sh brief`, at most `caps.max_brief_chars`, paths not chat) and every step a run-log line (`runlog.sh add`). A role that picks up a task reads `.engineering/state/<slug>.yaml` and the brief, never the chat. After a lost context: `runlog.sh resume <slug>`. After an unattended run: `/eng-catchup`.
7. Load prompts by stage: the `eng-orchestrate` index, then only the stage file for the current node. After each stage, `budget.sh <slug> spend <NODE> <tokens> --by <role>` with the runtime's real usage; exit 6 means stop and report. Mechanical results (check, lint, scope, guard, rounds, budget) come from scripts; paste their output, never infer it.

## The team (six roles)
Eng BA (intake: clarifies the request with the human into a short `intent.md`; no design; small, clear requests skip it) -> Eng Lead (graph, approval PRs, restatement, briefs, run log) -> Eng Architect (spec with options and risk classes, plan, simplify review, re-plan, LEARN) -> Eng Builder (code; applies simplify.md when it did not write the code) -> Eng Verifier (prove with runtime evidence, then review) -> Eng Release & Ops (PR, CI, merge only above L0, watch, incidents, reverts). Start a task with `/eng-orchestrate`.

## Hard limits
- Fix rounds are counted per unit, only after a Verifier ISSUES (`runlog.sh add <task> VERIFY ISSUES --unit <u>` runs `round.sh`): 2 rounds, then REPLAN (the architect attacks the premise and rewrites the plan), 1 more round, then ESCALATE to the human; 4 in total per task. Obey its exit code. A Builder never calls `round.sh`; `check.sh --unit <u>` counts its check failures separately (3 per attempt, then REPLAN, then ESCALATE).
- No progress in 2 rounds (same failure, same diff) also means stop and report.
- Never edit, skip or delete a test to make it pass during a fix. Fix the code.
- A spec compares at least two real options for every material choice (store, pipeline, dependency, API shape, state model); `guard.py spec-options` enforces it. `runlog.sh agents` shows rework and revert rate per agent; log BUILD and VERIFY with `--from <agent>`.
- Never deploy, publish, force-push, push to `main`, approve a PR, approve an intent or merge outside the autonomy level. Hooks block these where they run; GitHub branch protection blocks them everywhere.
- Never write `.engineering/project.yaml`, `autonomy.yaml`, hooks, check scripts, run logs, approvals, `.github/workflows/` or `CODEOWNERS` by hand. They are the owner's or the scripts'.
- Never print or commit secrets. `.env*` files stay out of git and out of logs.

## Where things go
- Work artifacts: `.engineering/work/<task>/intent.md`, `restate.md`, `spec.md`, `plan.md`, `simplify.md`, `verify-report.md`, `pr.md`, `watch.md`, `decisions.tsv`, `briefs/`, `run.log`.
- New projects (`phase: greenfield`): short `docs/intent.md`, then a walking skeleton, prototypes (`docs/prototypes.md`), and a short `docs/spec.md` for what is kept.
- Review policy: `REVIEW.md` at the repo root.
- A mistake made twice becomes a check (lint, type, test, hook) via `/eng-correct`, not another line here. Prose that a check could enforce goes too (`/eng-prune-prose`).

## Evidence format
End every report with `PASS`, `ISSUES` or `BLOCKED`, then one line per claim with its proof: a command and its output, a file:line, a screenshot path, or a SHA. A claim with no proof is labeled `unverified`.
