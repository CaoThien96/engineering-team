# Changelog

## Unreleased

OpenBot is now the primary mode; Grok Bot/Cursor docs archived

- `AGENTS.md` and `README.md` rewritten OpenBot-first: the team runs as six OpenBot agents handing work over by file (brief, run log, state); the old "runs mainly as six Grok Bot chat agents" wording is gone from the entry points agents read first.
- New primary adapter doc `docs/OPENBOT.md`: role-to-agent mapping, handoffs by file on a shared filesystem, setup, day-to-day flow, limits, suggested routines.
- `docs/GROK-BOT.md`, `docs/GROK-BOT-AGENTS.md` and `docs/GROK-BUILD.md` moved verbatim to `docs/archive/`; short stubs at the old paths point to the archive and to `docs/OPENBOT.md`. Historical entries below and `docs/SOURCES.md` still name them as provenance.
- `gen-agents.sh` gained an `openbot` target (name, description, model_tier, readonly; tested in `test-roles.sh`); unknown targets now exit 64 before writing anything.
- Live references updated in ARCHITECTURE, GITHUB, GUARD, AUTONOMY, the project template, the BA-stage roles/skills and the onboarding/approval script messages. Tests in `test-prose.sh`/`test-roles.sh` now pin the archive stubs, the archived prompts and the OpenBot-first entry points.

## 0.7.2 (17 Dec 2026)

Round hardening, part 1 of 4 (`round.sh` only; later parts are not done yet)

- `round.sh <slug> --unit <id>` counts fix rounds per unit in `.engineering/state/<slug>.<unit>.rounds`. REPLAN/ESCALATE phase, replan count and plan hash are per unit, so one unit's REPLAN does not block another. Without `--unit` the old `<slug>.rounds` file is used (bare-number v0.3 files still read).
- Per-task total cap: `caps.max_total_fix_rounds` in `project.yaml` (default 4), summed over all units of the slug. The fix that would exceed it exits 3 (ESCALATE).
- Every exit 0 appends a `ROUND` run-log line with `unit=<id> n=<n>` in the note; `ROUND` added to the `runlog.sh` node list. REPLAN start/done and ESCALATE log lines now carry the unit.
- Exit codes unchanged: 0 fix, 4 REPLAN, 3 ESCALATE, 5 plan unchanged, 64 bad usage. `--reset` without `--unit` clears every unit of the slug (human only).
- Not done yet: Builder retry-counting removal, `ci-rounds.sh` CI gate.

Round hardening, part 2 of 4 (`runlog.sh`)

- `run.log` gets a 10th column `unit` after `note` (default `main`); old 9-column logs stay readable (missing unit = main) and are never rewritten. `runlog.sh add ... --unit <id>`; round.sh's ROUND / REPLAN / ESCALATE lines carry the unit. `round.sh --unit main` is the same unit as a call without `--unit`.
- `runlog.sh add <slug> VERIFY ISSUES --unit <id>` writes the line, then runs `round.sh <slug> --unit <id>` and exits with its code (0 fix, 4 REPLAN, 3 ESCALATE). VERIFY PASS/BLOCKED do not call round.sh. VERIFY ISSUES without `--unit` only logs (unit main) and is not counted; the BUILD brief gate below still treats it as a pending ISSUES of unit main.
- `runlog.sh brief --node BUILD` requires `--unit <id>` and is refused (non-zero, nothing written, no BRIEF line) while that unit's newest VERIFY is ISSUES with no later ROUND or `REPLAN done` (this covers REPLAN pending and ESCALATE), and when a BUILD brief of that unit has no VERIFY line after it. Briefs record `Unit:` and that unit's `round.sh --status`.
- `resume` / `state` / next-step show the unit.

Round hardening, part 2b (closing two bypasses found in part 2)

- `runlog.sh add <slug> VERIFY ISSUES` without `--unit` now behaves exactly like `--unit main`: it runs `round.sh` and returns its exit code. If `.engineering/round.sh` is missing the call is refused (64) before anything is logged. This replaces the part 2 note that a unit-less ISSUES only logs.
- `ROUND`, `REPLAN` and `ESCALATE` lines are accepted by `runlog.sh add` only when `round.sh` is the caller (`ENG_ROUND_SH=1`, exported by round.sh for its own runlog calls); a hand-written one exits 64 and writes nothing.
- The guard denies agent commands that mention `ENG_ROUND_SH` or run `runlog.sh add <slug> ROUND|REPLAN|ESCALATE`.
- `resume`/`state`/next-step treat `ROUND` lines as bookkeeping (like BRIEF): after an ISSUES the next step is "BUILD again for unit X (round.sh already counted it)"; the state `round:` value is read from the unit's counter.

Round hardening, part 3 (CI proof)

- New `scripts/ci-rounds.sh` (copied to `.engineering/` by `onboard-project.sh`, guard-protected like the other managed scripts) and a "Fix-round proof" step in `templates/ci/eng-checks.yml` after the project checks, with `ENG_BASE`, `ENG_BRANCH` and `ENG_HEAD` (the real PR head: a pull_request checkout is a merge commit). Existing projects keep their installed workflow; add the step by hand or re-onboard an unedited kit workflow.
- It reads `.engineering/work/<slug>/run.log` of branches named `<branch_prefix><slug>` (other branches: "not an eng branch, skipped", exit 0; an eng branch without a run log fails) and never reads `.engineering/state`. It fails on: R1 a VERIFY ISSUES with no ROUND / REPLAN start / ESCALATE of that unit before the next VERIFY or BUILD; R2 ROUND numbers not 1,2,3.. per unit (restarting after that unit's REPLAN done), more than `max_fix_rounds + max_fix_rounds_after_replan` ROUND lines for a unit or more than `max_total_fix_rounds` in the task; R3 a ROUND with no unanswered ISSUES of its unit before it; R4 the last VERIFY (or any unit's last VERIFY) is not PASS; R5 the last VERIFY PASS sha does not resolve, is not an ancestor of the head, or a file outside `.engineering/work/<slug>/` changed after it.
- Tests: `tests/test-ci-rounds.sh` (registered in `run-all.sh`) covers every rule, the clean and run-log-only-after-PASS passes, non-eng branch, missing run log, the 9-column log, a real runlog.sh/round.sh flow, the onboarding copy and that `run.log` / `.engineering/work` are not gitignored (only `state/`, `evidence/`, `evals/results/`).
- Not done: Builder retry-counting removal and the role/stage doc updates (part 4).

## 0.7.1 (14 Dec 2026)

P0 hardening from the 0.7.0 review

- Kit is now a git repo, tagged (v0.7.1 is the first tag; no earlier tag exists).
- `tests/run-all.sh` preflight: jq, python3 and git are required and missing tools exit 2 before any suite runs (without jq the guard suites got empty payloads and reported meaningless failures). Missing optional tools (shellcheck, node) end with `PASS WITH SKIPS`, never `ALL PASS`.
- Test isolation: `run-all.sh` defaults `ENG_REGISTRY` and `GIT_CONFIG_GLOBAL` to a temp dir, hashes the kit `projects.yaml` before and after and fails if it changed. `test-quality.sh` and `test-tokens.sh` now set `ENG_REGISTRY` themselves, so standalone runs cannot touch the real registry either.
- `onboard-project.sh --prune-registry`: drops registry entries under `/tmp/` and duplicate paths. `projects.yaml` is local machine state, now gitignored; the local copy was pruned from 19 entries to the 2 real projects.
- New tests in `test-new.sh` for the prune. Totals: 800 passed, 1 skipped (node), 0 failed.
- Not verified: GitHub branch protection for this repo still needs a GitHub remote and `eng-github --apply` from the owner's machine (no `gh` here).

## 0.7.0 (14 Dec 2026)

Quality loops
- Rework counter unchanged and still enforced by `round.sh`: `max_fix_rounds` (default 2), then a forced REPLAN by the Architect, `max_fix_rounds_after_replan` (default 1), then ESCALATE to the human.
- New `runlog.sh agents [--since DATE]`: per builder its tasks, first-pass rate, verify rework rounds, merged, reverted after merge (and the rate), escalations; per verifier how many of its passes were later reverted. Flags `WATCH` above `caps.agent_max_revert_pct` (default 10) or `caps.agent_max_rework_pct` (default 100), only after `caps.agent_min_tasks` (default 3). `runlog.sh add` warns when BUILD or VERIFY has no `--from <agent>`.
- Specs must compare at least two real options per material choice. New `guard.py spec-options <spec.md>`: every options table needs two or more real options (doing nothing or the framework default does not count), evidence for each, exactly one chosen, no template placeholders; or the one line `No material choice: <why>`. Enforced by `check.sh` (FAIL on a task branch), by the H2 gate and by `eng-approve spec` and `chat-approve.sh spec`.
- New tests/test-quality.sh.

## 0.6.0 (14 Dec 2026)

Token economy
- Stage-by-stage loading: `eng-orchestrate/SKILL.md` is now a short index; each stage lives in `stages/{intake,design,build,verify,release,greenfield}.md` and agents read only the file for the node they enter.
- Small briefs: `runlog.sh brief` refuses a brief over `caps.max_brief_chars` (default 2000, about 500 tokens). The VERIFY brief adds the merge base, the changed-file list, the diff command and the checks, so the Verifier works on the diff and never on the Builder's report.
- Machine-readable state: every `runlog.sh add` rewrites `.engineering/state/<slug>.yaml` (node, status, SHA, round, artifact, last brief, tokens, next step, stage file); new `runlog.sh state <slug>`; `resume` prints the stage file. New run-log node BUDGET.
- Budgets: new `scripts/budget.sh` (installed as `.engineering/budget.sh`) records tokens per stage from the runtime's usage report and exits 6 when a stage or task budget in `budgets:` is spent. Reset or raise is human-only (guard).
- Model tiers: roles carry `model_tier` (BA and Lead fast, Builder medium, Architect and Verifier strong, Release & Ops fast); `gen-agents.sh` maps it to haiku, sonnet or opus for Claude and to `fast` or `inherit` for Cursor. `models:` and `budgets:` added to project.yaml; tier table in docs/GROK-BOT.md.
- New tests/test-tokens.sh.

## 0.5.0 (9 Dec 2026)

Grok Bot first, GitHub as the gate
- Primary mode is now Grok Bot agents working on a box and through GitHub (docs/GROK-BOT.md); Grok Build and Claude Code are secondary (docs/GROK-BUILD.md). Hooks do not run for Grok Bot agents on their own machine; they run in Grok Build cloud agents, the preferred place for real code changes. Small changes on the box go through the advisory `guard.py check-command` first.
- GitHub enforcement (docs/GITHUB.md): new `scripts/github-setup.sh`, linked as `eng-github`. Dry run by default, `--apply` writes CODEOWNERS and sets protection on main (pull request, 1 approving review from the code owner, required `eng-checks` status, strict, no force-push or deletion, conversation resolution; `--enforce-admins` opt-in because a solo owner cannot approve their own PR), `check` reports what is in place and warns when the gh identity is admin. Agents on a separate account or a fine-grained token; with the owner's account GitHub cannot tell them apart.
- Onboarding installs `.github/workflows/eng-checks.yml` by default (`--no-ci` to skip; an edited existing file is kept, with a note if no job reports `eng-checks`; an unedited pre-0.5 kit file, whose job reported `checks`, is upgraded), writes CODEOWNERS with `--owner`, and adds `github_remote` and `github_owner` to project.yaml. The pre-commit hook path is worktree-safe. Workflows, CODEOWNERS, `approvals.log` and `chat-approve.sh` are protected paths for agents. `eng-github --apply` is human-only, also as `bash <script> --apply` (and the same now holds for `autonomy.sh set`, `round.sh --reset`, `approve.sh`).

Approvals
- Method A (default): the owner merges a PR holding only the intent (`intent/<slug>`) or only the spec (`spec/<slug>`). The guard treats it as approved when the exact file content is on `origin/main` (or local main); a `Status: draft` file or one with placeholders or `TODO:` lines is never approved. `approval_github_verify: true` also asks GitHub for the blob. New `guard.py approval <root> intent|spec <key>`.
- Method B (opt-in): chat approval through `.engineering/chat-approve.sh`, only when `chat_approval: enabled` on every copy of main and the project's risk tier is within `chat_approval_max_risk_tier` (default low). Appends who, when, the message id and the quote to `.engineering/approvals.log`; `revoke` supported. Weaker than A by design (the agent reports the message).
- Method C: `eng-approve` in a terminal, unchanged; also refuses drafts and `TODO:` placeholders.
- The autonomy level and chat-approval settings read every copy of main; the lower level and stricter setting win.

Lauren Tan ideas, no new roles (credit: pstack, MIT)
- Restatement: the Lead writes `restate.md` (goal, done check, what it will not do) before design; the Builder restates its unit before code. New run-log node RESTATE.
- Done means runtime evidence: `runlog.sh add <slug> VERIFY PASS` requires `--artifact` pointing to an existing evidence report (`verify-report.md`). eng-done-evidence and the Verifier role describe the report.
- Morning catch-up: `runlog.sh catchup [--since]` and the eng-catchup skill.
- Prose pruning: the eng-prune-prose skill; `check.sh` warns when AGENTS.md passes `max_agents_md_lines` (default 150); `tests/test-prose.sh` keeps skills, AGENTS files and agent prompts within budget.
- Gardening routines suggested in docs/GROK-BOT.md (catch-up, gardening, issue triage, revert watch, nightly evals).
- Revert rate: `runlog.sh revert <slug> <sha|PR>`, REVERT node, reverts in `stats` (with a note when git shows unlogged revert commits), and `promote_lN_max_revert_pct` (10/5/2) in the promotion check.

New projects
- `eng-new --owner`; a half-page `docs/intent.md` (who it is for, top 3 features, done means, not now) as a draft; restatement; unit 1 is a walking skeleton with check.sh and the verify skill before any feature; throwaway prototypes (`eng/proto-<topic>`, `docs/prototypes.md`) before a short spec; `docs/decisions.tsv` from day one. Greenfield section in docs/ARCHITECTURE.md, eng-orchestrate, Lead and Architect roles updated.

Docs and tests
- docs/GROK-BOT-AGENTS.md rewritten: six prompts for GitHub-first, Grok Bot-only work, each under 5,000 characters. Agents never merge, push to main, approve or deploy; Release & Ops opens PRs and watches CI; L0 default.
- New docs/GITHUB.md; GUARD, AUTONOMY, ARCHITECTURE, SOURCES, NOTICE (pstack 0.15.51), README updated.
- New tests: test-approval.sh, test-github.sh (gh stubbed), test-prose.sh; run-log, new-project, gates and autonomy tests extended.
- Not verified: nothing ran against a live GitHub repo (gh was stubbed); the exact branch-protection JSON is from GitHub's REST docs. Whether Grok Bot agents follow the advisory check-command rule is not machine-checked.

## 0.4.1 (3 Dec 2026)

A sixth role: BA (business analyst, intake)
- New `eng-ba` (`roles/ba.md`), placed before the Lead. It talks with the human to turn a rough request into a short `intent.md`: at most 3 questions a turn, answers what it can from the repo with `path:line` evidence, writes anything unsettled as an open question and never guesses. It writes only the intent file (`.engineering/work/<slug>/intent.md`, `docs/intent.md` in greenfield) and one `INTAKE done --from eng-ba --to eng-lead` run-log line. It does no design or technology choice (the Architect's job), edits no source, tests, config, spec or plan, runs no state-changing command, and never approves; the human still runs `eng-approve intent <slug>` (H1 is unchanged and guard-enforced).
- Skip rule: a small, clear request goes straight to the Lead (a bug with a repro, or a one-sentence change; no risk class touched; a runnable done check; no open product question). The Lead then logs `INTAKE skipped` and writes the minimal intent itself. The human can force either path. Autopilot never skips the BA to unblock a queue item.
- Lead: no longer clarifies requests or writes `intent.md` when the BA ran; it takes the approved intent as is. Orchestrate step 1 is now "Intake and gate H1 (INTAKE by eng-ba, or skip)".
- `scope.sh ba` (and `ENG_ROLE=ba` in `check.sh`): the BA may write only the intent file. `scope.sh lead` now also fails an `intent.md` that the BA wrote when it no longer matches the human's approval record (an edit voids the approval anyway); on the skip path the Lead's intent write is unchanged.
- `runlog.sh resume` knows `INTAKE start` (BA still asking) and `INTAKE skipped`.
- `templates/intent.md` gains Scope, Non-goals, Acceptance criteria, Risks and a "Written by" field; the Constraints line `eng-new` rewrites is untouched.
- Docs: README, AGENTS.md, templates/AGENTS.project.md, docs/ARCHITECTURE.md (graph, roles table, why a separate role), docs/GROK-BOT.md, docs/GROK-BOT-AGENTS.md (new BA prompt with a heading carrying the agent id, updated Lead prompt), skills (orchestrate, autopilot, maintain, correct). "Five roles" wording is now six everywhere.
- Tests: role tests for the BA, scope tests for `ba` and for the Lead's skip path, run-log resume cases. Existing assertions that counted five roles now count six (test-roles.sh, test-new.sh); none was loosened. No change to the guard, autonomy levels or their tests.
- Not verified: nothing has run on real Grok Build or Grok Bot with the BA yet; whether a subagent BA can ask the human questions interactively in Grok Build is unverified (the role says to return the questions as BLOCKED if it cannot).

## 0.4.0 (2 Dec 2026)

Loops and graph
- Re-plan before escalate: `round.sh` counts fix rounds; the 3rd failure exits 4 (REPLAN), the Architect rewrites `plan.md`, `--replanned` refuses an unchanged plan, one more round, then exit 3 (ESCALATE). Caps `max_replans`, `max_fix_rounds_after_replan` in project.yaml. Reads the v0.3 state file.
- Append-only run log per task (`runlog.sh add`), six-field briefs (`runlog.sh brief`: PROJECT_ID, RUN_ID, NODE, FROM -> TO, INPUT, DONE WHEN; template `templates/brief.md`), `runlog.sh resume` after a lost context.
- H2 by risk class: `spec.md` has a Risk classes checklist (new-architecture, migration, security, money, public-api). Any mark, `risk_tier: high` or `gates.spec_approval` needs the human spec approval. `check.sh` fails migration files without the mark.
- The Architect compares real options (Options considered table in `spec.md`).
- REVIEW.md: evidence per finding, at most 5 nits, findings tagged `repeat` go to LEARN.

Roles (still five)
- Simplify moved from the Builder (author reviewing itself) to the Architect, who writes `simplify.md`; a fresh Builder applies it. Reasons in docs/ARCHITECTURE.md.
- Eng Lead narrowed: no Edit tool, writes only intent, briefs and run-log lines; `scope.sh lead`.
- Release & Ops: merges only above L0 when the guard allows; `watch.sh` post-merge watch, logged, no deploy; `runlog.sh incident`.
- Write scope per role, best effort: `scope.sh <role>`, `check.sh` with `ENG_ROLE`.

Guard and gates
- New guard `hooks/guard.py` (bash v0.3 guard kept as `guard-legacy.sh` fallback without python3). Hooks added: Grok Build `preToolUse` Write/Delete and `subagentStart`, Claude Code Edit/Write.
- H1 enforced: `eng-approve intent <slug>` (human terminal only, hash of the artifact stored in the git dir); the guard denies code commits on `eng/<slug>` until approved. Editing the artifact voids the approval.
- Bypass tests (`tests/test-bypass.sh`): shells, eval, variables, aliases, substitutions, scripts, inline code, git/gh aliases, API calls, ref tricks, protected writes. Two known holes asserted and documented in docs/GUARD.md.

Merge autonomy
- Levels L0-L3 in `.engineering/autonomy.yaml`, default L0, read from main only. Human-only (`eng-autonomy set`), protected from agent writes, never auto-merged. Only machine-checkable facts allow a merge; anything unknown denies. No level deploys. docs/AUTONOMY.md.
- An incident drops the effective level to L0. `runlog.sh stats` computes metrics from the logs only and checks promotion hints.

Docs
- New: docs/AUTONOMY.md, docs/GUARD.md, docs/GROK-BOT.md, docs/GROK-BOT-AGENTS.md (full prompts for the five Grok Bot agents). Updated: README, ARCHITECTURE, GROK-BUILD, AGENTS.md, skills.

Not adopted from the 1.0.0 kit reviewed: self-set auto-merge modes in project.yaml, hard-coded make targets, extra tool adapters, machine-specific paths, the registry file.

Tests: 11 suites, run by `tests/run-all.sh`.

## 0.3.0
- Five roles (Lead, Architect, Builder, Verifier, Release & Ops), greenfield `eng-new`, retired role cleanup.
