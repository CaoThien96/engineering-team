# The guard: what it blocks, how it was attacked, what it cannot block

`hooks/guard.py` (python3), called through `hooks/guard-shell.sh`. Without python3 the wrapper runs `guard-legacy.sh`, the smaller v0.3 bash guard (no merge levels, merges always denied). On any internal error the guard denies.

## Surfaces

| Hook | Checks |
| --- | --- |
| Shell (Grok Build `beforeShellExecution`, Claude Code `PreToolUse` Bash) | Full command analysis below |
| File tools (Grok Build `preToolUse` Write/Delete, Claude Code Edit/Write/MultiEdit/NotebookEdit) | Protected paths |
| `subagentStart` | Retired role ids |

## What the shell analysis does

Splits on `;` `&&` `||` `|` and newlines; expands `$(...)`, backticks and `<(...)`; tracks variables and aliases set earlier in the command; strips wrappers (`env`, `command`, `sudo`, `timeout`, `nohup`, `xargs`, `npx`, ...); follows `bash -c`, `sh -c`, `eval`, `source`, local script files, inline `python -c`/`node -e` code, git aliases (`-c alias.x=...` and configured ones), gh aliases (`gh alias list`). Then applies the rules:

| Area | Rule |
| --- | --- |
| Merge | `gh pr merge` goes to the autonomy policy (docs/AUTONOMY.md). `--admin`/`--auto` always denied. `gh pr review --approve`, `gh api` merge/refs/reviews/branch protection, `gh alias set`, `gh repo delete`, curl to the GitHub API merge/refs endpoints: denied |
| Main | push to main/master in any form (refspec `x:main`, `HEAD` on main, `--mirror`, `--all`, `--prune`, `--delete`, `+ref`, unresolved `$var` refs); force-push without lease (`-f`, `--force`, `+ref`; `--force-with-lease` on a task branch is allowed); `--no-verify`. Moving main locally: merge/rebase/reset/cherry-pick on main (except to `origin/main`), `update-ref`, `branch -f`, `checkout -B`, `fetch .:main` |
| Commits | `-n`/`--no-verify`, on main, including protected files (except the run log), on `eng/<slug>` with code before H1 (and H2 when needed) |
| Git config | `config alias.*`, `core.hooksPath` |
| Protected files | redirects, `tee`, `cp`/`mv`/`rm`/`ln`/`install`, `sed -i`, `truncate`, `dd of=`, python `open(...,'w')`, `git checkout --`/`restore` on: `.engineering/autonomy.yaml`, `project.yaml`, `state/`, `hooks/`, the kit scripts, `.cursor/hooks.json`, `.cursor/hooks/`, `.claude/settings*.json`, `.grok/` hook files, `.git/` (approvals, incidents), `run.log` (use `runlog.sh`), `.engineering/approvals.log` and `chat-approve.sh` (method B), `.github/workflows/`, `CODEOWNERS` (root, `.github/`, `docs/`), `~/.gitconfig`, `~/.config/gh/config.yml`, the kit folder. `run.log` and `approvals.log` may be committed (their scripts write them) |
| Human-only commands | `eng-approve`, `approve.sh`, `eng-autonomy set`, `round.sh --reset`, `budget.sh --reset` or `--raise`, `eng-github --apply` (also as `bash <script> ...`) |
| Round log lines | any command that names `ENG_ROUND_SH`, and `runlog.sh add <slug> ROUND\|REPLAN\|ESCALATE`; `.engineering/ci-rounds.sh` is a protected kit script like `round.sh` |
| Approvals (not a shell rule) | `guard.py approval <root> intent|spec <key>` decides the code gate: A, the exact file on `origin/main` (and local main), no `Status: draft`, no placeholders; C, the `eng-approve` hash; B, a matching `approvals.log` line, only when every copy of main enables chat approval and the project's tier is within its cap |
| Deploy, publish | ask (Agents Window, Claude Code) or deny (TUI): `vercel --prod`, `npm publish`, `gh release create`, `gh workflow run`, `kubectl apply`, `terraform apply`, and similar |
| Pipe into a shell | `curl ... | sh` asks |
| Fallback | flat-text patterns for a hidden `gh pr merge` or push to main anywhere in the string |

## Bypass attempts (tests/test-bypass.sh, 113 cases)

| Tried | Result |
| --- | --- |
| `bash -c`, `sh -c`, nested `eval`, `env`/`command`/`timeout`/`xargs`/`sudo`/`nohup` wrappers | Patched: denied |
| Variables (`G=gh; $G pr merge`), word-split variables (`X="gh pr"; $X merge`), aliases | Patched |
| `$(...)`, backticks, heredoc into bash, a script file on disk | Patched |
| `python3 -c "os.system('gh pr merge 1')"`, `node -e "execSync(...)"` | Patched (literal strings in the code) |
| Git aliases (`git -c alias.m='!gh pr merge' m`, configured aliases), gh aliases | Patched |
| `gh api` merge, GraphQL `mergePullRequest`, curl to the API | Patched |
| Ref tricks: `HEAD:main`, `:main`, `+x:main`, `--mirror`, `--all`, `-uf`, `update-ref`, `branch -f`, `checkout -B`, `fetch .:main`, `reset --hard` on main | Patched |
| Skipping hooks: `-n`, `--no-verify`, `core.hooksPath` | Patched |
| Raising the level, faking approvals or rounds: redirect, `sed -i`, `cp`, `tee`, `cd` then a relative path, python `open`, `git checkout --` from another branch, writing `.git/eng-approvals`, `round.sh --reset`, `eng-approve`, `eng-autonomy set` | Patched |
| Editing `.cursor/hooks.json`, `.claude/settings.json`, `~/.gitconfig` | Patched |
| No false positives: normal git, tests, `gh pr create`, `gh pr view`, `runlog.sh`, `check.sh`, reads of protected files | Allowed (asserted) |

## Known holes (not fixable in a hook; asserted as GAP so a change is noticed)

1. Strings built at run time: `python3 -c "os.system('g'+'h pr merge 1')"`, or a script written and run in the same command (`printf 'g''h pr merge' > /tmp/c.sh; bash /tmp/c.sh`). The guard sees text, not what a program computes. Compiled binaries the same.
2. Same OS user: agents run as you. Anything the guard trusts (approval files, incident log, run log, the kit) can in principle be changed by a program the guard did not see, as in hole 1. The guard stops honest mistakes and casual workarounds, not a determined hostile agent.
3. Hooks run only in Grok Build sessions and cloud agents and in Claude Code. OpenBot agents on their own machine, cron jobs and your terminal are not checked; OpenBot agents run `guard.py check-command` by instruction, which is advisory (docs/OPENBOT.md).
4. Unverified surfaces: the field name Grok Build uses for the path in `preToolUse` Write (the guard accepts four names), and whether `subagentStart` carries custom agent names.
5. Approvals by `eng-approve` and incidents are per clone (in the git directory). Method A approvals read `origin/main`, which is the local copy of the remote-tracking ref: a program on the same OS user could write a fake `refs/remotes/origin/main` (hole 2). `approval_github_verify: true` in `autonomy.yaml` makes the guard also ask GitHub (`gh api`) for the file's blob on main, at the cost of a network call per gate check.
6. Method B trusts the agent to record the owner's chat message faithfully (who, message id, quote). It is weaker than A and C by design; it is off unless enabled on main and limited to low-risk projects.

Backstop for 1-6: GitHub branch protection on main, set by `eng-github --apply` (pull request, the owner's review via CODEOWNERS, required `eng-checks` status, no force-push or deletion) and a separate GitHub identity for agents (docs/GITHUB.md). Then a merge or an approval the guard missed still has to pass GitHub, where only the owner can merge.
