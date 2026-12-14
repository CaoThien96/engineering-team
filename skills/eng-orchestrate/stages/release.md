# Stage: PR, MERGE, WATCH, INCIDENT, REVERT
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 8. Package and merge
After PASS, brief `eng-release-ops` (`--node PR`): `pr.md` with the evidence and a Merge danger note, PR from `eng/<slug>`, CI watched. Merge follows `.engineering/autonomy.yaml` on main:
- L0 (default, and always while agents share the owner's GitHub account): the human merges on GitHub. Log `MERGE human` when they tell you.
- L1-L3: Release & Ops runs `gh pr merge <n> --squash` once where the guard runs; blocked means the human merges. GitHub's required review still applies.

## 9. Watch and close
`watch.sh <slug>` over the watch window, `watch.md`. A real defect after merge: `runlog.sh incident` (drops to L0); a revert: `runlog.sh revert <slug> <sha>`. Report the PR link, verdicts and anything `unverified`. Production deploys stay human at every level.
