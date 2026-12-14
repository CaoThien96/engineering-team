# Using the team in Grok Build (formerly Cursor)

Since v0.5 this is the secondary mode. The primary mode is Grok Bot agents working through GitHub (docs/GROK-BOT.md, docs/GITHUB.md). Grok Build still matters there: cloud agents on the GitHub repo are the preferred place for real code changes because the repo's hooks run in them.

Cursor was renamed Grok Build on 30 Nov 2026. The desktop app is the old Cursor app; the Grok Build Terminal UI (TUI, command `grok`) is the new terminal product. Checked against https://grok.com/news/cursor-is-now-grok-build and the docs at cursor.com/docs (now titled SpaceXSI Docs) on 2 Dec 2026.

Legend: **verified** = read in official docs or the announcement on 2 Dec 2026. **unverified** = not tested on a real install.

## Where the kit's files are read

| Kit file in the repo | Agents Window (desktop) | Terminal UI (`grok`) | Claude Code |
| --- | --- | --- | --- |
| `AGENTS.md` | Read, root and nested (verified) | Read (verified) | Via `CLAUDE.md` `@AGENTS.md` import |
| `CLAUDE.md` (pointer) | Not documented for this surface (unverified) | Read; loads both files if both exist (verified) | Read |
| `.cursor/agents/eng-*.md` | Read; also by cloud agents and legacy `cursor-agent` (verified) | Not listed (TUI reads `.grok/agents/`) | No |
| `.claude/agents/eng-*.md` | Read as Claude compatibility (verified) | Read via Claude compatibility (verified, docs say "reads Claude Code agents") | Read |
| `.cursor/skills/eng-*` | Read (verified) | Not listed for project skills | No |
| `.claude/skills/eng-*` (symlinks) | Not listed | Read via Claude compatibility (verified) | Read |
| `.cursor/hooks.json` | Read; cloud agents run it too (verified) | Read, Cursor event names accepted (verified) | No |
| `.claude/settings.json` hooks | Not documented for this surface (unverified) | Read (verified) | Read |

Subagent frontmatter used: `name`, `description`, `model: inherit`, `readonly` (all verified fields). `is_background` exists but is left to eng-lead. Project hooks in the TUI need `/hooks-trust` once per repo (verified). In the TUI both hook files may fire, so the guard can run twice per command. That is harmless.

Not tested on a real Grok Build install: that the generated files load without warnings, that symlinked skill folders in `.claude/skills/` load on every surface, and Windows behavior of symlinks.

## Hook events the guard uses (v0.4)

From cursor.com/docs/hooks, read on 2 Dec 2026, and the Claude Code hooks docs.

| Event (file) | What the guard does | Status |
| --- | --- | --- |
| `beforeShellExecution` (`.cursor/hooks.json`) | Full shell analysis: allow, deny or ask. `failClosed: true`, timeout 30 s | verified event; ask is shown in the Agents Window |
| `preToolUse`, matcher `Write\|Delete` (`.cursor/hooks.json`) | Denies writes and deletes of protected files (level file, hooks, scripts, project.yaml, run.log) | verified event; the docs say `ask` is not enforced here, so the guard only allows or denies. The `tool_input` field name for the path is not documented: the guard accepts `file_path`, `path`, `target_file`, `filePath` (unverified) |
| `subagentStart` (`.cursor/hooks.json`) | Denies starting a retired role id | verified event; whether `subagent_type` carries the custom agent name is unverified |
| `PreToolUse` Bash (`.claude/settings.json`) | Same shell analysis; exit 2 = deny, ask via `hookSpecificOutput` | verified |
| `PreToolUse` `Edit\|Write\|MultiEdit\|NotebookEdit` (`.claude/settings.json`) | Same protected-file check | verified |

In the TUI an `ask` decision falls back to deny. Not run on a real Grok Build install: everything above is tested with the documented JSON on stdin (`tests/test-guard.sh`, `test-bypass.sh`, `test-autonomy.sh`).

## What Grok Build adds to the team

| Grok Build feature | Use in this team | Status |
| --- | --- | --- |
| Agents Window, rewritten, open beta | Run `/eng-orchestrate` here; subagents in parallel, background mode | verified feature, beta |
| Built-in `/loop` | Hourly audit tick for `eng-autopilot` | verified |
| Built-in `/autopilot`, `/review`, `/split-to-prs` | Can replace parts of the PR babysit and review steps; the team's verifier still proves behavior | verified, not combined with this kit yet |
| Cloud agents (own VM, run repo `.cursor/hooks.json`, open PRs) | Builders and swarm workers that keep going with the laptop closed; the guard still applies | verified |
| Automations (schedule, GitHub, Slack, Linear, webhook triggers; run cloud agents) | Nightly evals, maintain detector at 2σ, triage of new issues into `intent.md` | verified feature; prompts not written here |
| TUI code mode and workflows (split a big task across many agents, verify, one report) | Option for large sweeps and migrations instead of `eng-swarm` | verified feature, unverified with this kit |
| TUI agent-to-agent messaging, dynamic memory | Parallel builders can coordinate; memory does not replace AGENTS.md | verified feature |
| TUI `/import-claude`, `/resume-claude`, `/resume-codex` | Bring existing Claude Code settings and hooks over | verified |
| Headless `grok -p "..."` | Eval runner `ENG_AGENT_CMD`, CI judgment steps | verified in docs, not run here |
| Projects (multiplayer, shared context) | One project per large effort with several streams | verified feature |
| Computer use (local or cloud VM) | Lets the verifier drive desktop and UI apps for evidence | verified feature |
| SSH agents (run on a remote machine) | Long runs on a server instead of the laptop | verified feature |
| Apps (hosted deploy with URL) | Preview targets for the verifier. Check access settings: The Next Web reported about 35,000 Grok Build apps found left open | verified feature |
| Agents SDK | Build a custom lead later if the skill-based graph is not strict enough | verified feature |
| `@Build` in Slack, GitHub, Linear, Jira from 7 Dec 2026 (`@Cursor` before) | Hand a ticket to an agent that follows the repo's AGENTS.md and hooks | verified |

## Grok Bot as the outer loop

Moved to docs/GROK-BOT.md (one-time setup, the day-to-day flow, suggested routines for catch-up, gardening, triage and revert watch).

## Things to watch

- Names are still moving. Plugin, skill and command names may change after the rename. This kit has no runtime dependency on pstack; it only adapts its ideas.
- From 7 Dec 2026 tag `@Build`, not `@Cursor`. Update any issue templates or Slack workflows that mention `@Cursor`.
- The Agents Window is open beta; keep a fallback (the TUI, or the legacy CLI, which the docs still describe as reading `.cursor/agents`).
- Third-party models (Claude, Gemini) bill separately at list price on the new X Subscription plans, and subagents that name a third-party model bill that way too. Your legacy Pro plan stays as is. A different-family verifier or judge costs third-party usage.
- OpenAI models are not on the supported list for the new TUI (reported by The Next Web).
