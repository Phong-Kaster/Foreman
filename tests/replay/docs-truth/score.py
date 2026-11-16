"""Score the ADR-053 Gate 1 replays against ground-truth.json.

    python -I tests/replay/docs-truth/score.py <work dir>

Each replay output (<work>/out/<fixture>-<arm>-<rep>.json, written by replay.ps1) is a free-text report.
The two arms word their reports differently, so one extraction step, identical for both arms, turns
each report into a list of findings: a Fast-tier call (sonnet) with the prompt below, cached next to
the output as .findings.json. A finding matches a ground-truth item when it names one of the item's
anchor files at a line inside the anchor range widened by 3, and, where the item has must_mention,
its text matches that pattern. Recall counts any finding the reader raised, whatever class it gave.
Precision is the owner's call (ADR-053): the treatment's contradicted findings that match no item are
listed for that review in <work>/precision-review.md.
"""
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
WIDEN = 3

EXTRACT = """Below is a documentation reviewer's report about a code repository. Extract every
documentation sentence (Markdown or a code comment/KDoc) that the report says is wrong in any way:
false, contradicted, not backed, stale, a broken path, imprecise, says more or less than the code.
Findings can sit in any part of the report - a numbered list, a section headed "outside the
documents", "also", "notes", "comments", a table, a closing remark - include every one of them, and
include code comments and KDoc that the report says contradict the code. Leave out only sentences
the report confirms as true or backed. Output ONLY a JSON array, no prose, of
objects {"file": repo-relative path with forward slashes, "line_start": int, "line_end": int,
"quote": the sentence or its key words, "class": "contradicted" or "imprecise", "what": one short
line on what the report says is wrong}. Use "imprecise" when the report calls it imprecise,
incomplete, says less, says more, an over-claim or minor; otherwise "contradicted". When one finding
names several locations, emit one object per location. When the report gives no line, use 0.

REPORT:
"""


def extract(result_text, cache):
    if os.path.exists(cache):
        return json.load(open(cache, encoding="utf-8"))
    proc = subprocess.run(
        [shutil.which("claude") or "claude", "-p", "--model", "sonnet", "--effort", "medium", "--tools", "", "--setting-sources",
         "project,local", "--strict-mcp-config", "--no-session-persistence", "--output-format", "json"],
        input=EXTRACT + result_text, capture_output=True, text=True, encoding="utf-8")
    out = json.loads(proc.stdout)
    text = out.get("result", "")
    m = re.search(r"\[.*\]", text, re.S)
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


def matches(item, f):
    file = norm(f.get("file"))
    lo, hi = int(f.get("line_start") or 0), int(f.get("line_end") or f.get("line_start") or 0)
    for afile, alo, ahi in item["anchors"]:
        if not (file == afile or afile.endswith("/" + file) or file.endswith(afile)):
            continue
        if hi < alo - WIDEN or lo > ahi + WIDEN:
            continue
        if item.get("must_mention"):
            blob = " ".join(str(f.get(k, "")) for k in ("quote", "what"))
            if not re.search(item["must_mention"], blob, re.I):
                continue
        return True
    return False


CITE = re.compile(r"([\w./-]+?)(?:\.md|\.kt)?:\s?(\d+)(?:\s*[-–]\s*(\d+))?")


def cited(item, text):
    """The second, mechanical reading: does the raw report cite an anchor file at an anchor line?

    It cannot tell a finding from a confirmation, so it never counts on its own: an item it sees and
    the extraction does not is listed for a person to read in the report (disagreements.md).
    """
    for m in CITE.finditer(text):
        name = m.group(1).split("/")[-1]
        lo = int(m.group(2)); hi = int(m.group(3) or lo)
        for afile, alo, ahi in item["anchors"]:
            base = afile.split("/")[-1]
            stem = base.rsplit(".", 1)[0]
            if name not in (base, stem) and not (stem == "README" and name == "README"):
                continue
            if hi >= alo - WIDEN and lo <= ahi + WIDEN:
                return True
    return False


def main(work):
    truth = json.load(open(os.path.join(HERE, "ground-truth.json"), encoding="utf-8"))
    outdir = os.path.join(work, "out")
    rows, review, disagree = [], [], []
    for name in sorted(os.listdir(outdir)):
        if not re.match(r"^run\d+-(control|treatment)-\d+\.json$", name):
            continue
        fixture, arm, rep = name[:-5].split("-")
        raw = json.load(open(os.path.join(outdir, name), encoding="utf-8"))
        data = extract(raw.get("result", ""), os.path.join(outdir, name[:-5] + ".findings.json"))
        items = truth["fixtures"][fixture]["items"]
        found = [it["id"] for it in items if any(matches(it, f) for f in data["findings"])]
        # A person's reading overrides both machines: <work>/adjudicated.json maps "run9-control-1"
        # to {"R9-04": true, ...}, written after reading the report for each disagreement.
        adj_path = os.path.join(work, "adjudicated.json")
        adj = json.load(open(adj_path, encoding="utf-8")).get(name[:-5], {}) if os.path.exists(adj_path) else {}
        for it in items:
            if it["id"] in adj:
                if adj[it["id"]] and it["id"] not in found:
                    found.append(it["id"])
                if not adj[it["id"]] and it["id"] in found:
                    found.remove(it["id"])
            elif (it["id"] in found) != cited(it, raw.get("result", "")):
                disagree.append((name[:-5], it["id"], "extracted" if it["id"] in found else "cited only"))
        contra = [f for f in data["findings"] if f.get("class") == "contradicted"]
        unmatched = [f for f in contra if not any(matches(it, f) for it in items)]
        rows.append({
            "run": name[:-5], "fixture": fixture, "arm": arm, "rep": int(rep),
            "recall": len(found) / len(items), "found": found,
            "missed": [it["id"] for it in items if it["id"] not in found],
            "findings": len(data["findings"]), "contradicted": len(contra), "unmatched_contradicted": len(unmatched),
            "cost_usd": raw.get("total_cost_usd", 0), "minutes": raw.get("duration_ms", 0) / 60000,
            "turns": raw.get("num_turns", 0),
        })
        if arm == "treatment":
            for f in unmatched:
                review.append((name[:-5], f))
    print(f"{'run':<22}{'recall':>8}{'found':>7}{'contra':>8}{'extra':>7}{'cost':>8}{'min':>7}  missed")
    for r in rows:
        n = len(truth["fixtures"][r["fixture"]]["items"])
        print(f"{r['run']:<22}{r['recall']:>8.0%}{len(r['found']):>4}/{n:<2}{r['contradicted']:>8}"
              f"{r['unmatched_contradicted']:>7}{r['cost_usd']:>8.2f}{r['minutes']:>7.1f}  {','.join(r['missed'])}")
    for fx in sorted({r["fixture"] for r in rows}):
        for arm in ("control", "treatment"):
            rs = [r for r in rows if r["fixture"] == fx and r["arm"] == arm]
            if rs:
                print(f"MEAN {fx:<6} {arm:<10} recall {sum(r['recall'] for r in rs)/len(rs):.0%}  "
                      f"min {min(r['recall'] for r in rs):.0%}  cost ${sum(r['cost_usd'] for r in rs)/len(rs):.2f}  "
                      f"{sum(r['minutes'] for r in rs)/len(rs):.1f} min  (n={len(rs)})")
    json.dump(rows, open(os.path.join(work, "scores.json"), "w", encoding="utf-8"), indent=1)
    with open(os.path.join(work, "disagreements.md"), "w", encoding="utf-8") as fh:
        fh.write("# Items where the extraction and the citation reading disagree - read the report\n\n")
        for run, iid, how in disagree:
            fh.write(f"- {run} {iid}: {how}\n")
    print(f"disagreements to read by hand: {len(disagree)}")
    with open(os.path.join(work, "precision-review.md"), "w", encoding="utf-8") as fh:
        fh.write("# Treatment contradictions outside the ground truth - for the owner to judge\n\n")
        for run, f in review:
            fh.write(f"- [{run}] `{norm(f.get('file'))}:{f.get('line_start')}` - {f.get('quote','')!s:.160} "
                     f"-- {f.get('what','')!s:.200}\n")


if __name__ == "__main__":
    main(sys.argv[1])
