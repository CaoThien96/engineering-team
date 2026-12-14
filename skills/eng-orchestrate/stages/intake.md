# Stage: INTAKE, INTENT, H1, RESTATE (Lead; BA writes the intent)
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 1. Intake and gate H1 (INTAKE by eng-ba, or skip)
The intent must be approved before any code. Methods, in order of strength:
- **A, GitHub (default):** from `origin/main` create `intent/<slug>`, commit only `.engineering/work/<slug>/intent.md`, push, `gh pr create --title "intent: <slug>"`. The human reads it and merges it (works from a phone). Approved = this exact file is on `origin/main`: under branch protection only a merged PR puts it there.
- **C, terminal:** the human runs `eng-approve intent <slug>` (records the file's hash locally).
- **B, chat (off unless the human enabled it on main):** only if `guard.py chat-allowed .` prints ON and the human wrote exactly `duyệt intent <slug>`: run `.engineering/chat-approve.sh intent <slug> --by <name> --message-id <id> --quote "<their words>"`. It trusts you to report the chat truthfully, so never use it on a paraphrase.
Then `git fetch`, branch `eng/<slug>` from `origin/main` and check `python3 .engineering/hooks/guard.py approval . intent <slug>` prints APPROVED. Log `H1 approved --note "<method, PR or message>"`. Any edit to the intent voids it. You never approve.

## 2. Restate (before design or code)
Write `restate.md`: the goal, who it is for, the done check, and what you will not do, in your own words. Ask the human to confirm in chat; a mismatch goes back to the BA. Log `RESTATE done`. A builder restates its unit in its first line the same way.

## 3. Route by size
Small bug (one file area, obvious cause, no risk class): skip the Architect, write a three-line `plan.md` and go to `stages/build.md`. Otherwise `stages/design.md` next.
