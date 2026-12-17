# Architecture: Harness, Loop, Graph

The team is three nested layers. Each node of the graph runs a loop, and everything runs inside the harness. Fix a problem at the layer it belongs to:

| Symptom | Layer to fix |
| --- | --- |
| Agent did something it must never do | Harness |
| Agent retries forever or quits too early | Loop |
| Steps ran in the wrong order or a gate was skipped | Graph |

Sources: the pattern as described by AlamedaDev and others (harness engineering named in Feb 2026, loop and graph later that year), Anthropic's AI-native SDLC playbook for the stages and gates, and pstack by Lauren Tan for verification and correction. See docs/SOURCES.md.

## 1. Harness: what agents can touch and how output is checked

Order of investment, from Lauren Tan's "All Code Is Slop" talk: code and architecture first, then deterministic checks (types, lint, tests), then verification (runtime, formal), and prose (AGENTS.md, skills) last.

| Part | File | Enforced by |
| --- | --- | --- |
| Team rules, under a page | `AGENTS.md` (+ `CLAUDE.md` pointer) | Prose (advisory) |
| Project facts, caps, gates | `.engineering/project.yaml` | Read by scripts |
| One-command checks | `.engineering/check.sh` | Exit code, same in CI |
| Guard (shell, file writes, subagents) | `.engineering/hooks/guard-shell.sh` -> `guard.py` via `.cursor/hooks.json` (beforeShellExecution, preToolUse Write/Delete, subagentStart) and `.claude/settings.json` (PreToolUse Bash, Edit/Write) | Hook, deterministic, fails closed; see docs/GUARD.md |
| Human approvals (H1, H2) | Method A: the exact file merged on GitHub main (`origin/main`) through an intent-only or spec-only PR; C: `eng-approve` in a terminal (hash in the git common dir); B: chat, opt-in, low risk (`.engineering/approvals.log`) | Guard closes the code gate until approved; GitHub needs the owner's merge (docs/GITHUB.md) |
| GitHub layer | Protected main: PR, owner's review (CODEOWNERS), required `eng-checks`, no force-push; agents on their own identity (`eng-github`) | GitHub, for every surface including OpenBot agents |
| Merge autonomy level | `.engineering/autonomy.yaml` as committed on main (local and `origin/main`; the lower level wins) | Guard reads it to allow or deny `gh pr merge`; see docs/AUTONOMY.md |
| Run log and briefs | `.engineering/work/<slug>/run.log`, `briefs/NN-NODE.md` via `runlog.sh` | Append-only by script; guard blocks direct writes |
| Write scope per role | `scope.sh <role>`, `check.sh` with `ENG_ROLE` | Best effort, after the fact |
| Secret scan before commit | `.git/hooks/pre-commit` | Git hook |
| Roles with tool limits | `.cursor/agents/eng-*.md`, `.claude/agents/eng-*.md` | `readonly` (Grok Build), `tools` (Claude Code) |
| Policies as skills | `.cursor/skills/eng-*` | Advisory; back each must-hold rule with a check |
| Runtime verification | `.cursor/skills/verify-<app>/` + feature map | Evidence report `verify-report.md`; `runlog.sh` refuses a VERIFY PASS without it |
| Work state | `.engineering/work/<task>/` artifacts in git | Git history |

Rule: a policy that must always hold needs a hook or a check behind it. A skill makes violations rare; only a check makes them impossible. Hooks hold only where they run: Grok Build sessions, Grok Build cloud agents and Claude Code in the repo. OpenBot agents on their own machine and a human terminal do not run them, which is why, since v0.5, the rules that must hold everywhere sit on GitHub (docs/GITHUB.md) and the guard is the early, inner layer. Prose stays short: `/eng-prune-prose` converts enforceable rules into checks and deletes the text.

## 2. Loop: retry, re-plan, escalate or stop

Every loop has six exits:

1. Success: a machine check passes (`check.sh`, a verify journey, a test). The agent saying "done" is not an exit.
2. Budget: `max_fix_rounds` (default 2) per unit, `max_total_fix_rounds` (default 4) per task, `max_minutes` (default 90). Counted by `round.sh`, not by the agent, and only after a Verifier ISSUES.
3. Re-plan: the 3rd failure means the plan is wrong, not the patch. `round.sh` exits 4 (REPLAN); the Architect attacks the premise and rewrites `plan.md`; `round.sh --replanned` refuses while plan.md is unchanged. After the re-plan, `max_fix_rounds_after_replan` (default 1) more round.
4. Escalate: the next failure exits 3 (ESCALATE) and hands back to the human with the evidence, `decisions.tsv` and the run log.
5. No progress: the same failure twice in a row stops the loop.
6. Integrity: touching a protected thing stops the loop. In fix mode (`ENG_FIX_MODE=1`), editing a test file fails `check.sh`. The guard blocks pushes to main, force-push, deploys and merges the level does not allow.

Why 2 rounds then one re-plan: Codacy reported that past about two self-correction rounds agents make code worse (not re-read for this kit). A third patch on the same premise rarely helps; changing the premise sometimes does. Raise caps per project only with data from `runlog.sh stats`.

| Loop | Node | Done when | Cap |
| --- | --- | --- | --- |
| Build-fix | builder | `check.sh --unit <u>` PASS | same attempt; failures counted on the Builder counter: 3 per attempt, then REPLAN, then ESCALATE; 9 per task |
| Verify-fix | verifier ISSUES, then a fresh builder | verifier PASS at the SHA | 2 rounds, then REPLAN, then 1 round, then ESCALATE |
| Correct / LEARN | after a human correction or a finding tagged `repeat` | new check fails on the past mistake | one commit per class |

### The three locks on the fix-round counter

Skipping the counter must be impossible, not just discouraged:

1. **Brief gate** (`runlog.sh brief --node BUILD --unit <u>`): refused while the unit's newest VERIFY is ISSUES with no ROUND (or `REPLAN done`) after it, which covers REPLAN pending and ESCALATE, and while the unit's previous BUILD brief has no VERIFY after it. `VERIFY ISSUES` itself runs `round.sh`; ROUND, REPLAN and ESCALATE lines are accepted only from `round.sh`.
2. **CI proof** (`ci-rounds.sh --ci`, the "Fix-round proof" step of the `eng-checks` workflow, a required check): reads `.engineering/work/<slug>/run.log` of the PR branch and fails on a missing ROUND (R1), wrong numbering or over a cap (R2), a ROUND with no ISSUES (R3), a last VERIFY that is not PASS, per unit too (R4: log a PASS for every unit that ever had ISSUES), and any file outside `.engineering/work/<slug>/` changed after the last VERIFY PASS sha (R5). R6 walks every commit of `ENG_BASE..head` (merged-in commits too) and every parent of it and requires the run log to be append-only: if the parent has the log, the commit has it and begins with the parent's exact bytes. Known limits of R6: it judges only commits that reach the pushed branch, so deleting a line before the first commit that contains it, amending, or rebasing before the push is not detected; and `ci-rounds.sh` proves the log is consistent, not that the Verifier ran the checks. Re-running onboard refreshes `.engineering/*.sh` (including `ci-rounds.sh`), inserts the "Fix-round proof" step into an existing `eng-checks.yml` that lacks it (after Project checks / the last `check.sh` run; custom setup steps are kept; if there is no placement it notes that the human must add the step by hand), and appends a `# kit-upgrade` baseline comment to each existing `run.log` that does not yet have one so old rows are not judged. `ci-rounds` ignores data rows before the last `# kit-upgrade` line for R1–R5 and R7, and skips R6 on commits whose log (in the commit and all parents) has no marker. R7 numbers the Builder's CHECK lines per unit (`c=1..n`, restarting after each BUILD brief line of the unit and after REPLAN done or reset), allows at most `caps.max_check_fail_rounds` (default 3, the Lead's default) per attempt and `caps.max_total_check_fails` (default 9) per task. The CHECK counter lives in `round.sh` (`--check-fail`, called by `check.sh --unit`; CHECK lines are written only by `round.sh`, refused and guard-blocked otherwise, and a BUILD brief resets the counter). A human `round.sh --reset` logs `REPLAN reset` and restarts n and the check counter; the ROUND caps in R2 still count all ROUND lines of the unit and the task, so a reset past a cap still trips R2 and the human fixes the log by hand. Known limit of the Builder counter: it counts only what `check.sh --unit` reports; a Builder who runs the project commands directly, or runs `check.sh` without `--unit`, is not counted.
3. **Guard blocks**: agents cannot run `round.sh --reset`, set `ENG_ROUND_SH`, run `runlog.sh add <slug> ROUND|REPLAN|ESCALATE`, or edit `round.sh`, `runlog.sh` and `ci-rounds.sh`. See `docs/GUARD.md`.

## 3. Graph: who hands what to whom

```
 trigger (you in OpenBot chat, ticket, @Build, OpenBot routine, watch failure)
   -> eng-ba: INTAKE, clarify with the human, intent.md
      (small and clear request: eng-lead skips the BA, logs INTAKE skipped and writes the minimal intent.md)
   -> eng-lead: intent-only PR ---------------------------------[H1: the human merges it on GitHub (A); or eng-approve (C); chat if enabled (B)]
   -> eng-lead: RESTATE, the goal in its own words, restate.md --[the human confirms in chat]
   -> eng-lead: routes from the approved intent (briefs, run log, rounds)
   -> eng-architect: DESIGN spec.md (options compared, risk classes) -> plan.md
        any risk class or risk_tier high ----------------------[H2: spec-only PR merged (A), or eng-approve spec]
   -> eng-builder x N on eng/<slug>: BUILD --loop--> check.sh   (the Builder fixes in the same attempt; `check.sh --unit` counts its failures on a separate counter)
   -> eng-architect: SIMPLIFY review -> simplify.md (removal list) -> fresh eng-builder applies it
   -> eng-verifier (fresh, report-only): VERIFY
        pass 1: check.sh + verify-<app> on the real app at the SHA -> verify-report.md (evidence)
        pass 2: diff vs REVIEW.md / spec / plan, important | nit (max 5 nits), repeat tag -> LEARN
        ISSUES (runlog.sh add VERIFY ISSUES --unit: round +1) -> fresh builder ... 3rd fail of a unit -> REPLAN (architect) ... next fail -> ESCALATE
   -> eng-release-ops: PR with pr.md evidence, watches eng-checks
   -> MERGE by autonomy level --------------------------------[L0 human on GitHub; L1-L3 guard checks facts; GitHub review always]
   -> CI + deploy pipeline ------------------------------------[HUMAN PRODUCTION DEPLOY at every level]
   -> eng-release-ops: WATCH (watch.sh, read-only) -> fail = INCIDENT -> level drops to L0; a revert = REVERT (counts in stats)
        -> diagnosis + intent-draft.md -> back to eng-lead, then eng-ba unless small and clear (the loop closes)
 every node: one run.log line; every handoff: a six-field brief; after unattended runs: /eng-catchup
```

Edges are handoffs of files, not chat. Each brief starts with PROJECT_ID, RUN_ID, NODE, FROM -> TO, INPUT, DONE WHEN (`runlog.sh brief`), and each node appends one line to `run.log` (ts, node, from, to, status, round, sha, artifact, note). `runlog.sh resume <slug>` tells a new session where the run stopped.

## Roles

| Role | Writes | Context | Output |
| --- | --- | --- | --- |
| eng-ba | `intent.md` only (`docs/intent.md` in greenfield), one INTAKE run-log line; no design, no source, never approves | Main session, talks with the human | A short intent with checkable acceptance criteria and open questions |
| eng-lead | Briefs, run log, `restate.md`, `verify-report.md` (verbatim), the three-line `plan.md` of a small bug; `intent.md` only on the skip path; approval PRs; no source (no Edit tool) | Main session | Routing, gates, restatement, escalation |
| eng-architect | `spec.md`, `plan.md`, `decisions.tsv`, `simplify.md`, `docs/prototypes.md`; no source | Fresh | Spec with options and risk classes, plan, removal list, re-plan |
| eng-builder | Code for one unit; in simplify mode only the rows of `simplify.md` | Fresh per unit | SHA, check output |
| eng-verifier | Nothing (read-only) | Fresh, never wrote the code, other model family if possible | PASS / ISSUES / BLOCKED, run and review sections |
| eng-release-ops | `pr.md`, `watch.md`, `intent-draft.md`, run-log lines | Fresh | PR, CI watch, merge at L1+ when allowed, watch, incident, revert |

Why six, and why simplify moved to the Architect: the author never judges its own work. In v0.3 the Builder simplified its own diff, which is the author reviewing itself. The Verifier must stay read-only (a verifier that edits is no longer independent). Release & Ops runs after PASS, so an edit there would void the verification. The Lead is being narrowed, not widened. The Architect already reads the whole design and knows what the code is meant to do, so it writes the removal list; a fresh Builder that did not write the code applies it, and the Verifier then checks the result.

Why the BA is a separate role (v0.4.1): clarifying a vague request is a conversation with the human, while the Lead coordinates other roles and should run close to unattended. Merged, the Lead would both interrogate the human and route work, and v0.4.0 had just narrowed it to routing. The BA fills the gap before the existing H1 gate and adds no new gate: it writes `intent.md`, the human approves it with `eng-approve intent`, and the Lead takes it as is. The BA never designs (the Architect compares options), never writes anything but the intent, and never approves. Skip rule: a small and clear request (a bug with a repro, or a one-sentence change, no risk class marked, a runnable done check, no open product question) goes straight to the Lead, who writes the minimal intent itself and logs `INTAKE skipped`; the human can force either path. The write boundary is checked by `scope.sh ba`, and `scope.sh lead` fails an intent the BA wrote and the human approved if it was edited afterwards. Cost: one more role and one more wait for the human.

Write scope: neither Grok Build `readonly` nor Claude Code `tools` can restrict a role to paths. `scope.sh <role>` checks the diff against each role's globs after the fact (best effort); the Verifier's pass 2 and the PR review catch the rest.

## Human gates

| Gate | Default | Where enforced |
| --- | --- | --- |
| H1 intent approval | `gates.intent_approval: human` | Guard: no code commit on `eng/<slug>` until the intent is approved: the exact file on `origin/main` (A, default), `eng-approve intent` (C), or a chat record when enabled on main (B). GitHub: the intent PR needs the owner's merge |
| Restatement | Always | Procedure: `restate.md` confirmed in chat before design (not a machine gate) |
| H2 spec approval | Any risk class marked, `risk_tier: high`, or `gates.spec_approval: true` | Guard: code gate stays closed until the spec is approved the same way (spec-only PR merged, or `eng-approve spec`) |
| Merge | L0 = human (default); L1-L3 by machine-checked facts | Guard reads `autonomy.yaml` on main; GitHub requires the owner's review at every level; see docs/AUTONOMY.md |
| Production deploy, publish | Always human, every level | Guard asks or denies |
| Raising the level | Human only (`eng-autonomy set`, commit on main) | Guard denies agent writes to the level file and hooks |
| Incident | Drops the level to L0 at once | Guard reads the incident log |

Lauren Tan's team lets agents merge most PRs after months of turning corrections into checks. This kit starts at L0 and promotes only on numbers from the run logs (`runlog.sh stats`), with the human deciding.

## Greenfield: when there is no code yet

`eng-new <name> [--stack ...] [--owner <login>]` creates the project with the team installed from the first commit. v0.5 follows Lauren Tan's order: get a running, self-verifying thing first, and write long plans late ("the best spec is code").

| Existing repo | New project |
| --- | --- |
| Intent is a ticket or an alert | Stage 0: a half-page `docs/intent.md` (who it is for, top 3 features, done means, not now), approved by merging an intent-only PR |
| The agent restates the task | Same: `docs/restate.md`, the goal in the agent's own words, confirmed by the human before anything is built |
| Checks and verify skill are detected from what exists | Unit 1 is a walking skeleton, test first: the thinnest end-to-end path, with `check.sh` and `/eng-create-verify-skill` working and a Verifier PASS with evidence, before any feature |
| Spec before code | Uncertain areas get throwaway prototypes (`eng/proto-<topic>`, never merged, logged in `docs/prototypes.md`); `docs/spec.md` is written after, short, only for what is kept |
| Decisions are inherited | Lasting choices (stack, store, hosting) are rows in `docs/decisions.tsv` from day one |
| `phase: active` | `phase: greenfield` until the skeleton PR is merged, then `active` |

Gates: the intent (H1) is approved with key `project` while the artifacts live in `docs/`; a file still marked `Status: draft` or holding `TODO:` placeholders is never approved. The spec needs H2 only when it marks a risk class or the project is high risk, so the skeleton and the prototypes can start after H1. Merge stays L0 and deploy stays human. A stack is never assumed: with `--stack none` it is decided with the human before the skeleton and logged.

## Multi-project routing

`projects.yaml` in the kit lists every onboarded repo with its stack and risk tier. Each repo carries its own `.engineering/` so cloud agents and CI see the same config. Re-running `onboard-project.sh` refreshes managed files and keeps your edits.
