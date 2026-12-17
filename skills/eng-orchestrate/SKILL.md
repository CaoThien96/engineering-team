---
name: eng-orchestrate
description: Run one engineering task through the team graph (intake by the BA or skip, intent approved on GitHub, restatement, spec, H2, plan, build, simplify, verify with runtime evidence, re-plan, PR, merge by autonomy level, watch) with run logs, six-field briefs, loop caps counted by script, and human gates. Works from OpenBot chat (primary) or an editor. Use for /eng-orchestrate <goal>. done means <check>.
disable-model-invocation: true
---

# Orchestrate one task (the eng-lead flow, after eng-ba intake)

Read `AGENTS.md` and `.engineering/project.yaml`. No `.engineering/`? Stop and tell the human to run `eng-onboard <repo>` or `eng-new <name>`. `phase: greenfield`? Follow the Greenfield section. Resuming? `.engineering/runlog.sh resume <slug>` prints where the task stopped; trust it over memory.

**Where code runs.** In an editor or a Grok Build cloud agent the repo's hooks run the guard. A OpenBot agent on its own machine has no hooks: prefer launching a cloud agent on the GitHub repo for code; for a small change done on the machine, check every push, gh, deploy-like or deleting command first with `python3 .engineering/hooks/guard.py check-command "$PWD" "<cmd>"` (advisory). The real gate is GitHub: protected main, required `eng-checks`, the owner's review (`eng-github check`).

## 0. Frame and choose the path
Restate the goal in two lines. Decide how the request gets its intent, and say which path you took:
- **BA path** (default for anything vague, large, with several readings, or missing product direction): hand the request and the repo path to `eng-ba`. It asks the human the few questions that matter, picks the slug with them, writes `intent.md` and logs `INTAKE done --from eng-ba --to eng-lead`.
- **Skip path** (small and clear): a clear bug with a repro and expected vs actual, or a one-sentence change naming the behavior; no risk class touched (new-architecture, migration, security, money, public-api); a done check you can run; no open product question. Log `runlog.sh add <slug> INTAKE skipped --from human --to eng-lead --note "<why>"` and write the minimal intent yourself.
- The human can force either path ("ask the BA", "skip the BA"). If unsure, use the BA.
No done check, no work. The task branch is `eng/<slug>` (`gates.branch_prefix`); the gates find the task from it.


## Stages (read one file at a time)
Load only the file for the node you are entering. `.engineering/runlog.sh resume <slug>` and `.engineering/state/<slug>.yaml` name the next node and its file. Do not read the other stage files.

| Node | File | Who |
|---|---|---|
| INTAKE, INTENT, H1, RESTATE, route by size | `stages/intake.md` | Lead (BA writes intent) |
| DESIGN, H2 | `stages/design.md` | Architect |
| BUILD, SIMPLIFY | `stages/build.md` | Builder, Architect |
| VERIFY, rounds, REPLAN, ESCALATE | `stages/verify.md` | Verifier |
| PR, MERGE, WATCH, INCIDENT, REVERT | `stages/release.md` | Release & Ops |
| Greenfield project | `stages/greenfield.md` | all |

## Token economy (every stage)
- **Briefs only.** Every handoff is `runlog.sh brief`: six fields, paths and SHAs, no chat history or logs. Over `caps.max_brief_chars` (default 2000, about 500 tokens) it is refused; move the detail into an artifact and pass its path.
- **State, not chat.** A role that picks up a task reads `.engineering/state/<slug>.yaml` (written by `runlog.sh` on every line), then the brief and its INPUT files. Never re-read the conversation.
- **Budget.** After each stage, record the tokens the stage used: `.engineering/budget.sh <slug> spend <NODE> <tokens> --by <role>`. Exit 6 means the stage or task budget (`budgets:` in project.yaml) is spent: stop, log nothing else, report to the human. Never keep burning.
- **Scripts, not reasoning.** Checks, lint, scope, guard, rounds and budgets come from the scripts; paste their output. Never restate or infer a result a script can give.
- **Model tier per role** (`models:` in project.yaml): fast for BA and Lead, strong for Architect and Verifier (Verifier in another family than the Builder), medium for Builder, script-first for Release & Ops.

## Caps
Fix rounds `max_fix_rounds` (default 2), one re-plan, `max_fix_rounds_after_replan` (default 1), then ESCALATE. Wall time `max_minutes` (default 90). Counted by `round.sh` per unit (total cap `max_total_fix_rounds`, default 4) through `runlog.sh add ... VERIFY ISSUES --unit`, never by you. Design notes: docs/ARCHITECTURE.md and docs/GITHUB.md in the kit.
