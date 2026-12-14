# Stage: VERIFY, fix rounds, REPLAN, ESCALATE
Part of `eng-orchestrate`. Read only this file for the current stage; `runlog.sh resume <slug>` names the next one.

## 7. Verify, fix rounds, re-plan
Brief `eng-verifier` with `--node VERIFY` at the code-ready SHA: fresh context, another model family when available. The VERIFY brief carries only the head SHA, the merge base, the changed-file list, the diff command and the check commands (`runlog.sh brief` adds them); never the Builder's report or chat. The Verifier runs the checks itself. Save its report verbatim as `verify-report.md` and log `runlog.sh add <slug> VERIFY <PASS|ISSUES|BLOCKED> --sha <SHA> --from eng-verifier --artifact .engineering/work/<slug>/verify-report.md`. Done means runtime evidence (`eng-done-evidence`); a PASS without the report is refused.
- ISSUES: `round.sh <slug>`. Exit 0: a new builder gets the report (`stages/build.md`).
- Exit 4, REPLAN: brief `eng-architect` with `--node REPLAN` and the evidence to attack the premise and rewrite `plan.md`, then `round.sh <slug> --replanned`. A changed risk class means H2 again.
- Exit 3, ESCALATE: stop; hand the human the run log and the evidence.
Findings tagged `repeat` go to the Architect for LEARN (`/eng-correct`) as their own task.
