"""Grade the exams: cluster the tool errors every subagent hit, across one repository's sessions.

Pilot for the Principal proposal (docs/proposals/2026-11-11-principal-curriculum-loop.md).
Read-only. Reads Claude Code's own transcripts; writes nothing.

    python -I grade-subagent-errors.py "%USERPROFILE%/.claude/projects/D--Valve-Personal-Kanso"

A cluster is the first 90 characters of the error text after paths and numbers are masked, so
"the same wrong answer" from many agents lands in one row. Output: errors, distinct agents,
distinct parent sessions, first and last day seen, the cluster key.
"""
import collections
import json
import os
import re
import sys

sys.stdout.reconfigure(encoding="utf-8")

PATH = re.compile(r"[A-Za-z]:[\/][^\s\]'\"`]*")
NUM = re.compile(r"\d+")


def key_of(text: str) -> str:
    text = re.sub(r"\s+", " ", text)
    # A hook refusal carries the hook command first; the refusal message after "]: " is the answer.
    if "hook error:" in text and "]: " in text:
        text = text.split("hook error:")[0] + "hook: " + text.split("]: ", 1)[1]
    return NUM.sub("N", PATH.sub("<path>", text))[:90]


def main(root: str) -> None:
    errors = collections.Counter()
    agents = collections.defaultdict(set)
    sessions = collections.defaultdict(set)
    days = collections.defaultdict(set)
    for directory, _, files in os.walk(root):
        if os.path.basename(directory) != "subagents":
            continue
        session = os.path.basename(os.path.dirname(directory))
        for name in files:
            if not name.endswith(".jsonl"):
                continue
            with open(os.path.join(directory, name), encoding="utf-8", errors="ignore") as handle:
                for line in handle:
                    if '"is_error":true' not in line:
                        continue
                    try:
                        event = json.loads(line)
                    except ValueError:
                        continue
                    for block in event.get("message", {}).get("content") or []:
                        if not (isinstance(block, dict) and block.get("is_error")):
                            continue
                        content = block.get("content")
                        text = content if isinstance(content, str) else json.dumps(content)
                        key = key_of(text)
                        errors[key] += 1
                        agents[key].add(name)
                        sessions[key].add(session)
                        days[key].add((event.get("timestamp") or "")[:10])
    print("errors agents sessions first      last       cluster")
    for key, count in errors.most_common(15):
        seen = sorted(d for d in days[key] if d)
        print(f"{count:6} {len(agents[key]):6} {len(sessions[key]):8} "
              f"{seen[0] if seen else '?':10} {seen[-1] if seen else '?':10} {key}")


if __name__ == "__main__":
    main(sys.argv[1])
