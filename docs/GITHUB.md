# GitHub as the enforcement layer, and how approvals work

Since v0.5 the team is driven from Grok Bot chat (docs/GROK-BOT.md). The guard hooks do not run for commands a Grok Bot agent executes on its own machine; they do run inside Grok Build cloud agents and editor sessions, which execute the repo's `.cursor/hooks.json`. So the rules that must hold everywhere live on GitHub, where no agent can talk its way past them. The guard and the prompts stay as the inner layers: they stop honest mistakes early.

## What GitHub enforces

`eng-github --apply` (scripts/github-setup.sh) sets this on `main`:

| Setting | Why |
| --- | --- |
| Pull request required, 1 approving review | Nothing reaches main without a PR the owner approved |
| Code owner review required, `.github/CODEOWNERS` = `* @<owner>` | The approving review must be the owner's |
| Stale reviews dismissed | A push after the approval needs a new approval |
| Required status check `eng-checks` (strict) | `.engineering/check.sh --ci` must pass on an up-to-date branch |
| No force-push, no deletion of main | History on main cannot be rewritten |
| Conversations resolved | Review comments are not skipped |
| Admins included: off by default, `--enforce-admins` to turn on | GitHub never lets an author approve their own PR. A solo owner who includes admins cannot merge their own PRs (for example the one that raises the autonomy level). Turn it on only when a second person can review. Agents are never admins, so they are bound either way |

`eng-github` alone is a dry run: it prints the CODEOWNERS line and the exact JSON it would send, and changes nothing. `eng-github check` reads the protection back and reports each item, plus what the signed-in `gh` identity may do. The guard denies `eng-github --apply` and `gh api ... /protection` to agents.

Onboarding (`eng-onboard`, `eng-new`) installs `.github/workflows/eng-checks.yml` by default (`--no-ci` to skip; an existing file is kept), with a setup step for the detected stack. The job is named `eng-checks`, which is the context the protection requires. Agents may not write `.github/workflows/` or `CODEOWNERS` (guard-protected paths, and PRs touching them are never auto-merged).

## The agents' GitHub identity

Branch protection only means something if GitHub can tell the agents from you. Two options:

1. **A separate GitHub account for the agents (recommended).** Invite it to the repo with the Write role, never Admin or Maintain, and do not add it to any bypass list. Sign `gh` in as that account on the agents' machine (`gh auth login`). Its PRs need your review; it cannot approve them itself, cannot merge past the protection, cannot change settings.
2. **A fine-grained personal access token** on a bot account (or your own account, see below) limited to this repo, with Contents: read and write, Pull requests: read and write, Metadata: read, and nothing for Administration. Give it to the agents' `gh` (`gh auth login --with-token`). Set an expiry.

If the agents use **your own account or token**, GitHub cannot tell their actions from yours: their PRs are "yours", you cannot approve them (an author cannot approve their own PR), and as an admin you can bypass the protection, and so can they. Method A still works mechanically (a merge is still needed), but nothing on GitHub separates you from an agent. Treat that setup as L0 forever and use option 1 as soon as you can.

## Approving an intent or a spec

The H1 gate (intent) and H2 gate (spec, when it marks a risk class or the project is `risk_tier: high`) accept three methods. The guard (`guard.py gate`, `check.sh`, the commit hook) and `guard.py approval . intent|spec [<slug>]` check them in this order.

### Method A, on GitHub (default, always on)
1. Eng BA writes `.engineering/work/<slug>/intent.md` (greenfield: `docs/intent.md`).
2. Eng Lead branches `intent/<slug>` from `origin/main`, commits only that file, pushes and opens a PR (`spec/<slug>` for a spec).
3. You read it on GitHub, from your phone if you like, and merge it. That merge is the approval.
4. The Lead runs `git fetch`, branches `eng/<slug>` from `origin/main`, and the gate opens.

**What the gate checks:** the file in the working tree is byte-for-byte the blob at `<github_remote>/main` (default `origin/main`), it is not marked `Status: draft`, and it has no template placeholders. Any later edit closes the gate again. A commit on the local `main` branch does not count: only the remote-tracking copy of GitHub's main does.

**Why merged-on-main and not "the PR has an approving review":** under branch protection only a merged PR puts a file on GitHub's main, and only after your review; the content cannot change after the fact without a new PR. A review is attached to a PR head that may move, and checking it needs the network on every commit. With `approval_github_verify: true` in `autonomy.yaml` the gate also asks GitHub (`gh api .../contents/<path>?ref=main`) that the blob matches, which closes the gap of a remote-tracking ref faked on the machine (needs `gh` signed in; fails closed).

### Method C, in your terminal (always on)
`eng-approve intent <slug>` (or `spec`) reads a confirmation from your terminal and records the file's hash in the clone's git directory. Agents cannot run it (no terminal; the guard denies it). Useful offline or before the repo is on GitHub.

### Method B, in Grok Bot chat (off by default)
For low-risk work you may let a chat message count. It is active only when `.engineering/autonomy.yaml` says `chat_approval: enabled` on every copy of main the clone has (local `main` and `origin/main`), and the project's `risk_tier` (working tree and main, the higher wins) is at most `chat_approval_max_risk_tier` (default `low`). You write exactly `duyệt intent <slug>` (or `approve intent <slug>`); the agent runs `.engineering/chat-approve.sh intent <slug> --by <you> --message-id <id> --quote "<your words>"`, which refuses anything else and appends who, when, the message id, the quote and the file hash to `.engineering/approvals.log` (guard-protected, committed with the task so it shows in the PR). `chat-approve.sh revoke ...` withdraws it.

Method B relies on the agent reporting the chat truthfully: nothing outside the agent proves you wrote that message. That is why it is off by default, limited to low-risk projects, and recorded in the PR you still review before merge. Agents cannot switch it on: `autonomy.yaml` is read from main, protected by the guard, and a PR that touches it needs your review.

## What still is not enforced
- Anything an agent does on its own machine before a push: same OS user, no hooks. GitHub catches it at the PR.
- A remote-tracking ref (`origin/main`) can be moved by a program on that machine; `approval_github_verify: true` closes this for approvals, and the code PR still needs your review.
- Not run against real GitHub yet: the protection payload and `eng-github check` are tested with a stubbed `gh` (tests/test-github.sh). Run `eng-github check` after `--apply` on your first repo.
