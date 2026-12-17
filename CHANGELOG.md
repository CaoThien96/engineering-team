# Changelog

## Unreleased

OpenBot is now the primary mode; Grok Bot/Cursor docs archived

- `AGENTS.md` and `README.md` rewritten OpenBot-first: the team runs as six OpenBot agents handing work over by file (brief, run log, state); the old "runs mainly as six Grok Bot chat agents" wording is gone from the entry points agents read first.
- New primary adapter doc `docs/OPENBOT.md`: role-to-agent mapping, handoffs by file on a shared filesystem, setup, day-to-day flow, limits, suggested routines.
- `docs/GROK-BOT.md`, `docs/GROK-BOT-AGENTS.md` and `docs/GROK-BUILD.md` moved verbatim to `docs/archive/`; short stubs at the old paths point to the archive and to `docs/OPENBOT.md`. Historical entries below and `docs/SOURCES.md` still name them as provenance.
- `gen-agents.sh` gained an `openbot` target (name, description, model_tier, readonly; tested in `test-roles.sh`); unknown targets now exit 64 before writing anything.
- Live references updated in ARCHITECTURE, GITHUB, GUARD, AUTONOMY, the project template, the BA-stage roles/skills and the onboarding/approval script messages. Tests in `test-prose.sh`/`test-roles.sh` now pin the archive stubs, the archived prompts and the OpenBot-first entry points.

## 0.7.4 (17 Dec 2026)

Automatic upgrade for already-onboarded projects (re-run onboard; no manual 4-step checklist).

- Workflow: when `.github/workflows/eng-checks.yml` already exists and has no step named "Fix-round proof", onboard inserts that step (exact env block from `templates/ci/eng-checks.yml`: `ENG_BASE`, `ENG_BRANCH`, `ENG_HEAD`, `run: .engineering/ci-rounds.sh --ci`) after the "Project checks" step, or after the last `run: .engineering/check.sh` step if the name differs. Custom setup steps are preserved; the whole file is not rewritten. If the step is already there, the file is kept. If there is no Project checks / check.sh step at all, onboard logs a NOTE and does not invent placement. Agents still cannot edit workflows; only onboard (human-run) may. New projects and unedited pre-0.5 stubs still take the write-from-template path.
- Baseline marker: on every onboard (including re-onboard), each existing `.engineering/work/*/run.log` that does not yet contain a `# kit-upgrade` comment gets one line appended (never rewriting earlier lines): `# kit-upgrade 0.7.4\tbaseline\t<ISO-8601 with offset>\trounds before this line are not judged by ci-rounds R1-R5/R7`. New logs from `runlog.sh` get the same marker right after the `# run-log v1` header, so every log has exactly one baseline. Onboard logs how many files were marked.
- `ci-rounds.sh` is baseline-aware: R1, R2, R3, R4, R5 and R7 ignore every data row (and ROUND/CHECK numbering) before the last `# kit-upgrade` line; rows on/after it are judged as today. With no marker, the whole file is judged (un-upgraded checkouts). R6 only enforces on commits whose log contains a `# kit-upgrade` line or whose parent already has the marker; pre-marker history is skipped with no failure. Once the marker exists, R6 still requires append-only including keeping the marker.
- Docs: ARCHITECTURE three-locks section describes re-onboard (scripts + Fix-round proof insert + baseline). The 0.7.2 human checklist no longer tells already-onboarded projects to patch the workflow by hand.
- Known limits: a project that never re-onboards stays on old scripts and an old workflow; R6 still cannot see amend/rebase before the push; a baseline does not rewrite history, it only stops judging old rows; a log that ends on the baseline with no VERIFY after the marker fails R4/R5 until a PASS is logged after the marker.

## 0.7.3 (17 Dec 2026)

Part A: append-only run log in CI
- `scripts/ci-rounds.sh` rule R6: for every commit in `ENG_BASE..head` (merged-in commits included) and every parent of it, if the parent has `.engineering/work/<slug>/run.log` the commit must have it and start with the parent's exact bytes; only appended lines pass. The failure names the commit, the parent and the first changed line. Before, only the final log was read, so deleting a `VERIFY ISSUES` line together with its `ROUND` line in a later commit left a consistent log and a green check.
- Reads git objects only (no checkout). `ENG_BASE` defaults to origin/main, then main, then master; an unresolvable base fails. The workflow template already uses `fetch-depth: 0`.
- Known limits: a log edited before the first commit that contains it, an amend, or a rebase before the push cannot be seen; ci-rounds proves the log is consistent, not that the Verifier ran the checks. Existing projects: re-onboard (0.7.4+) refreshes `ci-rounds.sh`, inserts the Fix-round proof step if missing, and baselines old run logs.

Part B: a separate Builder counter for `check.sh` failures, with consequences
- `check.sh --unit <u>` (slug from the `eng/<slug>` branch, or `--slug`): a failing lint, typecheck, test or build stage calls `round.sh <slug> --unit <u> --check-fail`. Each failure is counted per unit (state key `checks`), logged as `CHECK fail` with note `unit=<u> c=<n>` and the script exits 1. Cap `caps.max_check_fail_rounds`, default 3 (the Lead's default) per BUILD attempt; the 4th failure is REPLAN (exit 4, shares `max_replans`), and after the re-plan the next overflow is ESCALATE (exit 3). `caps.max_total_check_fails`, default 9 per task, also exits 3. The counter is separate from `max_fix_rounds` / `max_total_fix_rounds`.
- Secrets, gates, scope and the other stages never count, nor do `--ci` and `--secrets-only`; one `check.sh` run counts as one failure however many stages fail. Without `--unit` the script behaves as before. `--unit` needs a slug (exit 64 otherwise).
- A BUILD brief (`runlog.sh brief --node BUILD --unit <u>`) resets the unit's check counter and is refused while the unit is REPLAN-pending or escalated (also when caused by check failures). CHECK lines are written only by `round.sh`: a hand-written one is refused (exit 64) and the guard blocks `runlog.sh add ... CHECK` and `round.sh --check-reset`. `resume`, `state` (`check_fails:`), `next_step` and briefs show the counter.
- `round.sh --reset` (human) now also logs `REPLAN reset` for the unit, so the BUILD gate and CI can see the restart.
- CI rule R7: the unit's CHECK lines are numbered `c=1..n`, restarting after each BUILD brief line of that unit and after REPLAN done/reset; at most the per-attempt cap, and at most the per-task cap in total.
- Roles/docs: `builder.md` step 4 now runs `check.sh --unit <u>`, says the Builder counter is separate and that it never calls `round.sh` by hand or writes CHECK/ROUND lines; Lead, build/verify stages, AGENTS.md, brief template and ARCHITECTURE aligned. Prose tests that pinned "the Builder does not count" were replaced.
- Known limits: the counter only sees what `check.sh --unit` reports; a Builder who runs the project commands directly, or runs `check.sh` without `--unit`, is not counted, and a Builder that stops reporting is not detected. A BUILD brief reset happens before the brief is written, so a brief refused later for length still resets the counter. After a human `--reset`, R2 still counts every ROUND line of the unit and task against the caps. Existing projects: re-onboard (0.7.4+) refreshes the scripts and upgrades the workflow/baselines.

## 0.7.2 (17 Dec 2026)

Fix-round hardening: skipping the round counter is now refused by scripts, the guard and CI, and only a Verifier ISSUES counts a round.

What changed
- `round.sh <slug> [--unit <id>]` counts per unit (state `.engineering/state/<slug>.<unit>.rounds`; without `--unit` the unit is `main` and the legacy `<slug>.rounds` file, bare-number v0.3 files still read). REPLAN/ESCALATE phase, replan count and plan hash are per unit, so one unit's REPLAN does not block another. Exit codes unchanged: 0 fix, 4 REPLAN, 3 ESCALATE, 5 plan unchanged, 64 bad usage; `--reset` is human only and without `--unit` clears every unit of the slug.
- Per-task total cap `caps.max_total_fix_rounds` (default 4) summed over all units: the fix that would exceed it exits 3.
- `run.log` has a 10th column `unit` after `note` (default `main`); old 9-column logs stay readable and are never rewritten. `ROUND` is a new node; every exit 0 of round.sh appends `ROUND` with `unit=<id> n=<n>`; REPLAN start/done and ESCALATE lines carry the unit.
- `runlog.sh add <slug> VERIFY ISSUES [--unit <id>]` (unit `main` when omitted) writes the line, then runs `round.sh` and exits with its code. It is refused before logging if `.engineering/round.sh` is missing. VERIFY PASS and BLOCKED do not count.
- `ROUND`, `REPLAN` and `ESCALATE` lines are accepted by `runlog.sh add` only from `round.sh` (`ENG_ROUND_SH=1`); a hand-written one exits 64. The guard denies agent commands that name `ENG_ROUND_SH` or run `runlog.sh add <slug> ROUND|REPLAN|ESCALATE`, and protects `.engineering/ci-rounds.sh`.
- `runlog.sh brief --node BUILD` requires `--unit` and is refused (non-zero, no file, no BRIEF line) while the unit's newest VERIFY is ISSUES with no later ROUND or `REPLAN done`, or while its previous BUILD brief has no VERIFY after it. Briefs record `Unit:` and the unit's round status. `resume`, `state` and next-step show the unit; ROUND lines count as bookkeeping there.
- New `scripts/ci-rounds.sh` and a "Fix-round proof" step in `templates/ci/eng-checks.yml` (env `ENG_BASE`, `ENG_BRANCH`, `ENG_HEAD`). On `<branch_prefix><slug>` branches it reads `.engineering/work/<slug>/run.log` (never `state/`) and fails on R1 an ISSUES without ROUND/REPLAN start/ESCALATE, R2 wrong ROUND numbering (restarting after the unit's REPLAN done) or over `max_fix_rounds + max_fix_rounds_after_replan` per unit or `max_total_fix_rounds` per task, R3 a ROUND without an unanswered ISSUES, R4 a last VERIFY (global or per unit) that is not PASS, R5 a VERIFY PASS sha that does not resolve, is not an ancestor of the head, or a file outside `.engineering/work/<slug>/` changed after it. Other branches are skipped; an eng branch without a run log fails.
- Builder no longer counts retries: `roles/builder.md` says to fix `check.sh` failures in the same attempt, never call `round.sh`, read the brief's `Unit:`/`Rounds:` lines and stop with BLOCKED on REPLAN or ESCALATE. `roles/lead.md`, `stages/build.md`, `stages/verify.md`, `AGENTS.md`, the project AGENTS template, `templates/brief.md`, SKILL.md and ARCHITECTURE/GUARD docs now describe the per-unit flow and the three locks (brief gate, CI proof, guard blocks).
- Tests: `test-rounds.sh`, `test-runlog.sh`, new `test-ci-rounds.sh` (in `run-all.sh`), plus prose pins in `test-roles.sh`/`test-prose.sh`; `test-tokens.sh` briefs now pass `--unit`.

What the human must do
- Install the workflow step: new projects get it from onboarding; already-onboarded projects: re-run onboard (0.7.4+) to refresh scripts, insert the "Fix-round proof" step if missing, and append a kit-upgrade baseline to old run logs. Keep `eng-checks` a required check.
- Run logs must be committed on `eng/<slug>`; the Lead logs a Verifier PASS for every unit that ever had ISSUES, at the final code SHA; after it only `.engineering/work/<slug>/` files may change.
- A human `round.sh --reset` restarts n at 1 and trips R2: fix the run log by hand.

Not covered: the guard is a text check (see `docs/GUARD.md` known holes); `ci-rounds.sh` proves the log is consistent, not that the Verifier ran the checks.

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
