# Stage: VERIFY, fix rounds, REPLAN, ESCALATE
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 7. Verify, fix rounds, re-plan
Brief `eng-verifier` with `--node VERIFY` at the code-ready SHA: fresh context, another model family when available. The VERIFY brief carries only the head SHA, the merge base, the changed-file list, the diff command and the check commands (`runlog.sh brief` adds them); never the Builder's report or chat. The Verifier runs the checks itself. Save its report verbatim as `verify-report.md` and log `runlog.sh add <slug> VERIFY <PASS|ISSUES|BLOCKED> --unit <u> --sha <SHA> --from eng-verifier --artifact .engineering/work/<slug>/verify-report.md`. Done means runtime evidence (`eng-done-evidence`); a PASS without the report is refused.
- ISSUES: `runlog.sh add <slug> VERIFY ISSUES --unit <u> --from <verifier>` is the only way to record it: it logs the line and runs `round.sh` for that unit (never call `round.sh` by hand to count; CHECK (Builder check failures, written by `check.sh --unit`), ROUND, REPLAN and ESCALATE lines cannot be written by hand). Exit 0: a fix is allowed, a new builder gets the report (`stages/build.md`); its BUILD brief needs `--unit <u>` and is refused until the round is counted.
- Exit 4, REPLAN: brief `eng-architect` with `--node REPLAN` and the evidence to attack the premise and rewrite `plan.md`, then `round.sh <slug> --unit <u> --replanned`. A changed risk class means H2 again.
- Exit 3, ESCALATE (unit cap or `caps.max_total_fix_rounds`): stop; hand the human (Thien) the run log and the evidence.
- PASS: log it for every unit that ever had ISSUES, at the final SHA of the code (CI rule R4). After that SHA only `.engineering/work/<slug>/` files may change (R5); any other change means verify again. Commit `run.log` on `eng/<slug>` before the PR.
Findings tagged `repeat` go to the Architect for LEARN (`/eng-correct`) as their own task.
