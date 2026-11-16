"""Pull the real Phase Reviewer dispatches of the Gate 2 phases out of the Kanso transcripts (ADR-053).

    python -I tests/replay/docs-truth/gate2/extract_reviews.py <Kanso transcript dir>

For each phase in phases.json with a "review_at" timestamp, finds the loop-reviewer Agent call made at that
second, and writes prompts/review-<id>.txt (the prompt verbatim, the repository path as {{REPO}}) and
control/<id>.json (the reviewer's real report, its usage and duration: the control arm's one sample, the
review the run actually got).
"""
import glob, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = r"D:\Valve\Personal\Kanso"


def main(root):
    phases = json.load(open(os.path.join(HERE, "phases.json"), encoding="utf-8"))["phases"]
    want = {p["review_at"]: p["id"] for p in phases if p.get("review_at")}
    calls, results = {}, {}
    for f in glob.glob(os.path.join(root, "**", "*.jsonl"), recursive=True):
        for line in open(f, encoding="utf-8"):
            try:
                e = json.loads(line)
            except Exception:
                continue
            m = e.get("message") or {}
            if not isinstance(m.get("content"), list):
                continue
            ts = e.get("timestamp", "")[:19]
            for c in m["content"]:
                if e.get("type") == "assistant" and c.get("type") == "tool_use" and c.get("name") in ("Agent", "Task") \
                        and ts in want and c["input"].get("subagent_type") == "loop-reviewer":
                    calls[c["id"]] = (want[ts], c["input"])
                if e.get("type") == "user" and c.get("type") == "tool_result":
                    results[c.get("tool_use_id")] = (c, e.get("toolUseResult") or {})
    os.makedirs(os.path.join(HERE, "control"), exist_ok=True)
    for tid, (pid, inp) in calls.items():
        prompt = inp["prompt"].replace(REPO, "{{REPO}}").replace(REPO.replace("\\", "/"), "{{REPO}}")
        open(os.path.join(HERE, "prompts", f"review-{pid}.txt"), "w", encoding="utf-8").write(prompt)
        c, r = results.get(tid, ({}, {}))
        content = c.get("content", "")
        text = content if isinstance(content, str) else "\n".join(x.get("text", "") for x in content)
        keep = {k: v for k, v in r.items() if k not in ("content", "prompt")}
        json.dump({"id": pid, "model": inp.get("model"), "result": text, "meta": keep},
                  open(os.path.join(HERE, "control", f"{pid}.json"), "w", encoding="utf-8"), indent=1)
        print(pid, len(prompt), "chars prompt;", len(text), "chars report;", {k: keep.get(k) for k in ("totalTokens", "totalDurationMs", "totalToolUseCount")})
    missing = set(want.values()) - {p for p, _ in calls.values()}
    if missing:
        print("NOT FOUND:", sorted(missing))


if __name__ == "__main__":
    main(sys.argv[1])
