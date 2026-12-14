# Stage: BUILD, SIMPLIFY (Lead briefs Builders and the Architect)
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 5. Build
One `eng-builder` per unit, fresh context, on `eng/<slug>`. Brief with `--node BUILD`. Retries go through `.engineering/round.sh <slug>`. Log `BUILD done --from <builder agent name>` with the SHA (and `VERIFY ... --from <verifier agent name>`), so `runlog.sh agents` can tell who often gets it wrong; run `scope.sh builder --base <brief base> --slug <slug>`.

## 6. Simplify (the author does not judge their own slop)
Brief `eng-architect` with `--node SIMPLIFY` to write `simplify.md`. If it lists removals, a fresh `eng-builder` that did not write the code applies them, `check.sh` after each. Log `SIMPLIFY done`.
