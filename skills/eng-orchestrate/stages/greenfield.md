# Stage: new project while phase: greenfield
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## Greenfield (new project, little or no code)
Applies while `phase: greenfield`. Artifacts in `docs/`, approval key `project`. Order:
1. **Short intent.** `eng-ba` fills the half-page `docs/intent.md` (who it is for, top 3 features, done means, not now) and sets `Status: proposed`; approve it like H1 (an intent-only PR). A draft is never approved.
2. **Restate** it in your own words (`docs/restate.md`); the human confirms. The stack, if not set, is decided now with the human and logged in `docs/decisions.tsv`.
3. **Walking skeleton before features** on `eng/skeleton` (unit 1 of `docs/plan.md`): the thinnest end-to-end path, test first. Done means `check.sh` passes with real lint, test and build commands in project.yaml (the human adds them), `/eng-create-verify-skill` produced a working `verify-<app>` skill, and `eng-verifier` PASS with evidence.
4. **Prototypes for what is uncertain**, one throwaway branch each (`eng/proto-<topic>`, never merged), logged in `docs/prototypes.md`; the answer goes to `docs/decisions.tsv`.
5. **Short spec** (`docs/spec.md`) only for what the prototypes kept; H2 only when it marks a risk class or the project is high risk. Then one task per feature.
6. After the human merges the skeleton PR, ask them to set `phase: active`.
