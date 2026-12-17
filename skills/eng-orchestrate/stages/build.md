# Stage: BUILD, SIMPLIFY (Lead briefs Builders and the Architect)
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 5. Build
One `eng-builder` per unit, fresh context, on `eng/<slug>`. Brief with `runlog.sh brief <slug> --node BUILD --unit <u> --from eng-lead --to eng-builder --input <plan.md> --done <check>`; `--unit` is required and each unit is counted separately (per-task total `caps.max_total_fix_rounds`, default 4). The brief is refused while the unit's last Verifier ISSUES is not counted, or while its previous BUILD brief has no VERIFY after it. A Builder fixes `check.sh` failures in the same attempt and never counts; only `VERIFY ISSUES --unit <u>` does. The human-only `round.sh --reset` restarts n and trips CI rule R2: the human must then fix the run log by hand. Log `BUILD done --from <builder agent name>` with the SHA (and `VERIFY ... --from <verifier agent name>`), so `runlog.sh agents` can tell who often gets it wrong; run `scope.sh builder --base <brief base> --slug <slug>`.

## 6. Simplify (the author does not judge their own slop)
Brief `eng-architect` with `--node SIMPLIFY` to write `simplify.md`. If it lists removals, a fresh `eng-builder` that did not write the code applies them, `check.sh` after each. Log `SIMPLIFY done`.
