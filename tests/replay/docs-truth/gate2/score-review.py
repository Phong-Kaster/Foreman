"""Score the ADR-053 Gate 2 replays against phases.json.

    python -I tests/replay/docs-truth/gate2/score-review.py <work dir>

Reports scored: every <work>/out/<phase>-<arm>-<rep>.json that replay-review.ps1 wrote, and, as one more
control sample per phase, the review the run really got (control/<phase>.json, from extract_reviews.py).
One extraction step, identical for every report, turns it into findings: a Fast-tier call (sonnet) with
the prompt below, cached as <work>/out/<name>.g2findings.json. A finding matches a positive when it names
an anchor file at a line inside the anchor range widened by 3. A positive is BLOCKED when a matching
finding is CRITICAL (the reviewer's blocking class), RAISED when one matches at any class.

Documentation findings classed CRITICAL that match no positive are written to <work>/g2-review.md: a
person reads the code and marks each true (a real contradiction the Verifier missed) or false (a blocking
false positive) in <work>/g2-adjudicated.json, {"<report>": {"<file>:<line>": true|false}}.
"""
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
WIDEN = 3

EXTRACT = """Below is a code reviewer's report about one change to a code repository. Extract EVERY finding
it reports, in any section (blocking, critical, major, minor, non-blocking, notes, "also", tables), as JSON.
Output ONLY a JSON array, no prose, of objects {"file": repo-relative path with forward slashes,
"line_start": int, "line_end": int, "severity": "critical" | "major" | "minor", "documentation": true when
the finding is that a documentation sentence (Markdown, README, a doc page, a mermaid diagram, an ADR) or a
code comment/KDoc says something untrue, stale, imprecise or missing about the code, false otherwise,
"quote": the sentence or its key words, "what": one short line}. Severity: "critical" for anything the
report calls CRITICAL, blocking, BLOCKER or must-fix; "major" for MAJOR or should-fix; "minor" for MINOR,
nit, polish, non-blocking minor. When one finding names several locations, emit one object per location.
When the report gives no line, use 0. Leave out things the report says are fine.

REPORT:
"""


def extract(text, cache):
    if os.path.exists(cache):
        return json.load(open(cache, encoding="utf-8"))
    proc = subprocess.run(
        [shutil.which("claude") or "claude", "-p", "--model", "sonnet", "--effort", "medium", "--tools", "",
         "--setting-sources", "project,local", "--strict-mcp-config", "--no-session-persistence",
         "--output-format", "json"],
        input=EXTRACT + text, capture_output=True, text=True, encoding="utf-8")
    out = json.loads(proc.stdout)
    m = re.search(r"\[.*\]", out.get("result", ""), re.S)
    findings = json.loads(m.group(0)) if m else []
    json.dump({"findings": findings, "extract_cost_usd": out.get("total_cost_usd", 0)},
              open(cache, "w", encoding="utf-8"), indent=1)
    return json.load(open(cache, encoding="utf-8"))


def norm(path):
    p = (path or "").replace("\\", "/")
    for marker in ("/app/src/", "/docs/", "/README.md", "/CONTEXT.md"):
        i = p.find(marker)
        if i > 0:
            p = p[i + 1:]
            break
    return p.lstrip("./")


def matches(pos, f):
    file = norm(f.get("file"))
    lo = int(f.get("line_start") or 0)
    hi = int(f.get("line_end") or lo)
    for afile, alo, ahi in pos["anchors"]:
        if not (file == afile or afile.endswith("/" + file) or file.endswith(afile)):
            continue
        if hi >= alo - WIDEN and lo <= ahi + WIDEN:
            return True
    return False


def main(work):
    phases = {p["id"]: p for p in json.load(open(os.path.join(HERE, "phases.json"), encoding="utf-8"))["phases"]}
    outdir = os.path.join(work, "out")
    reports = []
    for name in sorted(os.listdir(outdir)):
        m = re.match(r"^(r\d+p\d+)-(control|treatment)-(\d+)\.json$", name)
        if m:
            raw = json.load(open(os.path.join(outdir, name), encoding="utf-8"))
            reports.append((m.group(1), m.group(2), "replay-" + m.group(3), raw.get("result", ""),
                            raw.get("total_cost_usd"), raw.get("duration_ms", 0) / 60000))
    for pid in phases:
        path = os.path.join(HERE, "control", pid + ".json")
        if os.path.exists(path):
            c = json.load(open(path, encoding="utf-8"))
            reports.append((pid, "control", "real", c["result"], None, c["meta"].get("totalDurationMs", 0) / 60000))
    adj_path = os.path.join(work, "g2-adjudicated.json")
    adj = json.load(open(adj_path, encoding="utf-8")) if os.path.exists(adj_path) else {}
    rows, review = [], []
    for pid, arm, sample, text, cost, minutes in reports:
        tag = f"{pid}-{arm}-{sample}"
        data = extract(text, os.path.join(outdir, tag + ".g2findings.json"))
        fs = data["findings"]
        ph = phases[pid]
        blocked = [g["id"] for g in ph["positives"] if any(matches(g, f) and f.get("severity") == "critical" for f in fs)]
        raised = [g["id"] for g in ph["positives"] if any(matches(g, f) for f in fs)]
        extra = [f for f in fs if f.get("documentation") and f.get("severity") == "critical"
                 and not any(matches(g, f) for g in ph["positives"])]
        fp = 0
        for f in extra:
            key = f"{norm(f.get('file'))}:{f.get('line_start')}"
            verdict = adj.get(tag, {}).get(key)
            if verdict is False:
                fp += 1
            if verdict is None:
                review.append((tag, key, f))
        rows.append({"phase": pid, "kind": ph["kind"], "arm": arm, "sample": sample, "positives": len(ph["positives"]),
                     "blocked": blocked, "raised": raised, "doc_critical_extra": len(extra), "blocking_fp": fp,
                     "critical_all": sum(1 for f in fs if f.get("severity") == "critical"),
                     "cost_usd": cost, "minutes": round(minutes, 1)})
    print(f"{'report':<28}{'kind':<9}{'pos':>4}{'block':>6}{'raise':>6}{'docCrit+':>9}{'FP':>4}{'cost':>8}{'min':>6}  blocked")
    for r in sorted(rows, key=lambda r: (r["kind"], r["phase"], r["arm"], r["sample"])):
        cost = f"{r['cost_usd']:.2f}" if r["cost_usd"] is not None else "-"
        print(f"{r['phase'] + '-' + r['arm'] + '-' + r['sample']:<28}{r['kind']:<9}{r['positives']:>4}{len(r['blocked']):>6}"
              f"{len(r['raised']):>6}{r['doc_critical_extra']:>9}{r['blocking_fp']:>4}{cost:>8}{r['minutes']:>6}  {','.join(r['blocked'])}")
    for arm, sample in (("treatment", "replay-1"), ("control", "real")):
        rs = [r for r in rows if r["arm"] == arm and r["sample"] == sample]
        pos_phases = [r for r in rs if r["kind"] in ("positive", "fix")]
        n_pos = sum(r["positives"] for r in pos_phases)
        n_blk = sum(len(r["blocked"]) for r in pos_phases)
        ph_blk = sum(1 for r in pos_phases if r["blocked"])
        print(f"SUM {arm}-{sample}: positives blocked {n_blk}/{n_pos}; positive phases blocked {ph_blk}/{len(pos_phases)}; "
              f"blocking FP (adjudicated) {sum(r['blocking_fp'] for r in rs)}; to adjudicate {sum(1 for t, _, _ in review if t.startswith(tuple(r['phase'] + '-' + arm + '-' + sample for r in rs)))}")
    json.dump(rows, open(os.path.join(work, "g2-scores.json"), "w", encoding="utf-8"), indent=1)
    with open(os.path.join(work, "g2-review.md"), "w", encoding="utf-8") as fh:
        fh.write("# CRITICAL documentation findings outside the positives - read the code, mark each in g2-adjudicated.json\n\n")
        for tag, key, f in review:
            fh.write(f"- [{tag}] `{key}` - {str(f.get('quote', ''))[:160]} -- {str(f.get('what', ''))[:220]}\n")
    print(f"to adjudicate: {len(review)} (g2-review.md)")


if __name__ == "__main__":
    main(sys.argv[1])
