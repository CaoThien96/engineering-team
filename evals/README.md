# Evals for the agent setup

Each task is a folder in `.engineering/evals/tasks/<id>/`:
- `prompt.md`: the request, written like a user would write it.
- `base`: the git SHA to start from.
- `check.sh`: exits 0 when the result is acceptable. Deterministic.
- `rubric.md` (optional): criteria for a blinded judge on another model family.

Aim for 20 to 50 tasks taken from real work, plus one per production incident.
Run on a schedule and whenever AGENTS.md, a skill, a hook, a subagent or the model changes:

    ENG_AGENT_CMD='grok --no-auto-update -p' .engineering/evals/run.sh   # Grok Build Terminal UI, headless
    ENG_AGENT_CMD='agent -p' .engineering/evals/run.sh                   # legacy Cursor CLI, still supported
    ENG_AGENT_CMD='claude -p' .engineering/evals/run.sh                  # Claude Code
    .engineering/evals/run.sh --dry-run                                   # list tasks and lint prompts

Optional judge: set `ENG_JUDGE_CMD` to a CLI on a different model family than the agent. It receives the rubric and the diff under a neutral label on stdin and must print `PASS` or `FAIL` on its last line.

`grok -p` is documented in the Grok Build headless docs. The flags that let each CLI edit files without prompting differ and were not tested here; check `--help` and give the agent only the permissions the task needs. Results land in `.engineering/evals/results/<timestamp>.tsv` (gitignored).
