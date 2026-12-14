# Stage: DESIGN, H2 (Lead briefs the Architect)
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 4. Spec, options, risk classes, gate H2, plan
Brief `eng-architect` (`runlog.sh brief <slug> --node DESIGN --from eng-lead --to eng-architect --input "<intent path>" --done "spec.md and plan.md written"`): `spec.md` with an options table for every material choice (at least two real options; `guard.py spec-options` must print OPTIONS OK), risk classes marked, then `plan.md` (ordered units that each end in a check, at most 3 parallel, risks, proof, rollback).
H2 is needed when any class is marked, when `risk_tier: high`, or when `gates.spec_approval: true`. Approve it like H1: a spec-only PR (`spec/<slug>`) the human merges, or `eng-approve spec <slug>`. Rebase `eng/<slug>` on `origin/main` after the merge.
