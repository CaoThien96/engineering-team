#!/usr/bin/env python3
"""Insert the Fix-round proof step into an existing eng-checks.yml without rewriting it.
Exit 0 inserted, 1 no placement, 2 already has the step.
Usage: insert-fix-round-proof.py <workflow.yml> <step-block-file>
"""
import re
import sys


def end_of_step(lines, start):
    j = start + 1
    while j < len(lines):
        if re.match(r"^      - ", lines[j]):
            break
        if re.match(r"^    \S", lines[j]) and not lines[j].startswith("      "):
            break
        if re.match(r"^  \S", lines[j]) and not lines[j].startswith("    "):
            break
        j += 1
    return j


def main():
    if len(sys.argv) != 3:
        print("usage: insert-fix-round-proof.py <workflow.yml> <step-block-file>", file=sys.stderr)
        return 64
    path, step_path = sys.argv[1], sys.argv[2]
    text = open(path).read()
    if "name: Fix-round proof" in text:
        return 2
    step = open(step_path).read().rstrip("\n") + "\n"
    lines = text.splitlines(True)
    insert_at = None
    for i, line in enumerate(lines):
        if re.match(r"^      - name: Project checks\s*$", line):
            insert_at = end_of_step(lines, i)
            break
    if insert_at is None:
        last = None
        for i, line in enumerate(lines):
            if re.search(r"run:\s*\.engineering/check\.sh", line):
                last = i
        if last is not None:
            insert_at = end_of_step(lines, last)
    if insert_at is None:
        return 1
    if insert_at > 0 and not lines[insert_at - 1].endswith("\n"):
        lines[insert_at - 1] += "\n"
    lines.insert(insert_at, step)
    open(path, "w").write("".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
