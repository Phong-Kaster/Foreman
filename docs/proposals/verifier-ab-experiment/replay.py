"""Replay Kanso Run 9's four Verifier passes through foreman-verify-scope.ps1.

Offline: no model call, no quota. The ledger a Verifier would have written after each pass does not exist
for Run 9 (the feature is new), so it is synthesised from the DoD text and the evidence files, with two
dependency variants. Statuses come from the committed Verifier evidence (v*-verifier-2026-10-19.md).
"""
import fnmatch, json, os, re, shutil, subprocess, sys

K = sys.argv[1]
FOREMAN = r"D:\Valve\Personal\Foreman\.harness\loop"
VARIANT = sys.argv[2]
NOCOST = len(sys.argv) > 3 and sys.argv[3] == "nocost"  # "A" cited files only, "B" docs criteria also depend on the code they describe
PASSES = ["3d67d3e", "837dd85", "87a3f9b", "2a272fe"]  # tree each Verifier pass ran against
# status after each pass, from the evidence tables
NOT_DRIVEN = {"20", "21", "22", "23"}
FAIL_AFTER = [{"R6", "34"}, {"34"}, {"34"}, set()]


def git(*a):
    return subprocess.run(["git", "-C", K, *a], capture_output=True, text=True, encoding="utf-8").stdout


def checkout(rev):
    subprocess.run(["git", "-C", K, "checkout", "-q", "-f", "--detach", rev], check=True)
    subprocess.run(["git", "-C", K, "clean", "-q", "-fd", "-e", ".harness/loop"], check=True)
    for rel in ["bin/foreman-verify-scope.ps1", "packs/android/verify-profile.json", "ENGINE.md", "POLICIES.md"]:
        dst = os.path.join(K, ".harness", "loop", rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(os.path.join(FOREMAN, rel.replace("/", os.sep)), dst)
        if NOCOST and rel.endswith("verify-scope.ps1"):  # diagnostic copy only: shows the scope under the cost signal
            t = open(dst, encoding="utf-8-sig").read().replace("$share -gt 0.5", "$share -gt 99")
            open(dst, "w", encoding="utf-8-sig").write(t)
    for f in ["verification.json"]:
        p = os.path.join(K, ".harness", "run", f)
        if os.path.exists(p):
            os.remove(p)
    for f in ["verify-scope.json", "verify-scope.md"]:
        p = os.path.join(K, ".harness", "run", "evidence", f)
        if os.path.exists(p):
            os.remove(p)


def run_scope():
    r = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        os.path.join(K, ".harness", "loop", "bin", "foreman-verify-scope.ps1"), "-RepoRoot", K],
                       capture_output=True, text=True, encoding="utf-8")
    if r.returncode != 0:
        print(r.stdout, r.stderr)
    with open(os.path.join(K, ".harness", "run", "evidence", "verify-scope.json"), encoding="utf-8-sig") as f:
        return json.load(f)


def dod_criteria():
    out, cur = {}, None
    with open(os.path.join(K, ".harness", "run", "DoD.md"), encoding="utf-8") as f:
        for line in f.read().replace("\r\n", "\n").split("\n"):
            m = re.match(r"^\s*(\d+|R\d+)\.\s*\[([a-z-]+)\]", line)
            if m:
                cur = m.group(1); out[cur] = {"class": m.group(2), "text": line}
            elif re.match(r"^\s*#", line) or re.match(r"^\s*<!--", line):
                cur = None
            elif cur:
                out[cur]["text"] += "\n" + line
    return out


def synth_deps(cid, text, files):
    by_base = {}
    for p in files:
        by_base.setdefault(os.path.basename(p), []).append(p)
    deps_files, tests, tags = set(), set(), set()
    for cls in set(re.findall(r"\b([A-Z][A-Za-z0-9]*Test)\b", text)):
        for p in by_base.get(cls + ".kt", []):
            deps_files.add(p); tests.add(cls)
    for tok in set(re.findall(r"[\w./\-*]+\.(?:md|kt|xml|kts|toml)", text)):
        if "*" in tok:
            deps_files.update(p for p in files if fnmatch.fnmatch(p, "*" + tok))
        elif tok in files:
            deps_files.add(tok)
        elif len(by_base.get(os.path.basename(tok), [])) == 1:
            deps_files.add(by_base[os.path.basename(tok)][0])
    low = text.lower()
    if "manifest" in low: tags.add("manifest")
    if "back stack" in low or "navigation" in low: tags.add("nav")
    if "res/values" in low or "strings" in low: tags.add("strings")
    if "gradlew" in low or "build.gradle" in low or "libs.versions" in low: tags.add("build")
    if cid in ("32", "34") and VARIANT == "B":
        deps_files.update(p for p in files if re.search(r"/(ui/tool|ui/result|data/edit)/", p) and p.endswith(".kt"))
    if VARIANT in ("C", "D") and cid in ("32", "34"):
        deps_files = {p for p in deps_files if not p.endswith(".md")}
    return sorted(deps_files), sorted(tests), sorted(tags)


def units_of(spec):
    r = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        os.path.join(K, ".harness", "loop", "bin", "foreman-verify-scope.ps1"), "-RepoRoot", K, "-Units", spec],
                       capture_output=True, text=True, encoding="utf-8")
    if r.returncode != 0:
        return []
    out = json.loads(r.stdout)
    return out if isinstance(out, list) else [out]


def cites_for(text, files):
    """Proxy for the code a Verifier read to back a sentence: files it names, and classes it names."""
    by_base = {}
    for p in files:
        by_base.setdefault(os.path.basename(p), []).append(p)
    cites = set()
    for tok in re.findall(r"`([^`]+)`", text):
        tok = re.sub(r":\d+(-\d+)?$", "", tok.strip())
        if tok in files: cites.add(tok)
        elif len(by_base.get(os.path.basename(tok), [])) >= 1 and re.search(r"\.(kt|kts|xml|json|toml)$", tok):
            cites.add(by_base[os.path.basename(tok)][0])
    for w in set(re.findall(r"([A-Z][A-Za-z0-9]{5,})", text)):
        for p in by_base.get(w + ".kt", []):
            cites.add(p)
    return sorted(cites)


DOC_SPECS = ["README.md#Editing features", "README.md#How each editing feature works", "docs/features/edit.md"]
KIND = {"32": "reading", "33": "reading", "34": "reading", "20": "device", "21": "device", "22": "device", "23": "human"}

results = []
for n, p in enumerate(PASSES):
    checkout(p)
    base = run_scope()  # no ledger: the baseline, FULL by construction
    crit = dod_criteria()
    files = set(git("ls-files").split("\n"))
    rows = []
    for cid, c in crit.items():
        status = "FAIL" if cid in FAIL_AFTER[n] else "UNKNOWN" if cid in NOT_DRIVEN else "PASS"
        fl, tt, tg = synth_deps(cid, c["text"], files)
        ph = next(x["proof_hash"] for x in base["proof_hashes"] if x["id"] == cid)
        rows.append({"id": cid, "class": c["class"], "proof_kind": KIND.get(cid, "command"), "proof_hash": ph,
                     "status": status, "proved_at": git("rev-parse", p).strip(), "evidence": "replay",
                     "deps": {"files": fl, "components": [], "tags": tg, "tests": tt}})
    claims0 = []
    if VARIANT in ("C", "D"):
        for r in rows:
            if r["id"] in ("32", "34"):
                r["deps"]["docs"] = DOC_SPECS
        for spec in DOC_SPECS:
            for u in units_of(spec):
                cites = cites_for(u["text"], files)
                if VARIANT == "D" and not cites:
                    cites = ["settings.gradle.kts"]   # a Verifier cites what it read; here, code that never changes
                claims0.append({"doc": spec, "unit": u["unit"], "status": "PASS", "proved_at": git("rev-parse", p).strip(),
                                "cites": cites})
    ledger = {"spec_hash": base["spec_hash"], "baseline_sha": "", "criteria": rows, "claims": claims0, "findings": [], "decisions": []}
    if n + 1 < len(PASSES):
        nxt = PASSES[n + 1]
        checkout(nxt)
        if VARIANT in ("C", "D"):
            nxt_units = {(spec, u["unit"]) for spec in DOC_SPECS for u in units_of(spec)}
            for c in ledger["claims"]:
                if (c["doc"], c["unit"]) not in nxt_units:
                    c["status"] = "FAIL"   # the phase rewrote it: the gap the Verifier had found
        os.makedirs(os.path.join(K, ".harness", "run"), exist_ok=True)
        with open(os.path.join(K, ".harness", "run", "verification.json"), "w", encoding="utf-8") as f:
            json.dump(ledger, f)
        d = run_scope()
        def fsize(path):
            out = subprocess.run(["git", "-C", K, "cat-file", "-s", "HEAD:" + path], capture_output=True, text=True).stdout.strip()
            return int(out) if out.isdigit() else 0
        met = None
        if VARIANT in ("C", "D"):
            cmap = {(c["doc"], c["unit"]): c["cites"] for c in ledger["claims"]}
            seen, rr_units, doc_chars, all_units = set(), {}, 0, set()
            for cl in d["claims"]:
                for k in [(cl["doc"], x["unit"]) for x in cl["reread"]]:
                    rr_units[k] = True
                for x in cl["reread"]:
                    pass
            texts = {}
            for cl in d["claims"]:
                for x in cl["reread"]:
                    texts[(cl["doc"], x["unit"])] = len(x["text"])
            reread_cites = set(f for k in rr_units for f in cmap.get(k, []))
            all_cites = set(f for v in cmap.values() for f in v)
            met = {"sent_read": len(rr_units), "sent_total": len(cmap),
                   "doc_chars_read": sum(texts.values()),
                   "code_bytes_read": sum(fsize(f) for f in reread_cites), "code_bytes_cited_all": sum(fsize(f) for f in all_cites)}
        results.append((n + 2, nxt, d, len(crit), met))

print(f"VARIANT {VARIANT}")
for passno, rev, d, total, met in results:
    prove = [x["id"] for x in d["prove"]]
    print(f"\nPass {passno} (HEAD {rev}): mode={d['mode']}  prove {len(prove)}/{total}  carried {len(d['carried'])}")
    for r in d["reasons"][:6]:
        print("   FULL because:", r[:200])
    if d["mode"] != "FULL":
        for x in d["prove"]:
            print(f"   prove {x['id']:>3}: {x['why'][:110]}")
    if met:
        print(f"   DOC SENTENCES: read {met['sent_read']} of {met['sent_total']} distinct; doc text {met['doc_chars_read']} chars; "
              f"cited code to re-read {met['code_bytes_read']//1024} KB of {met['code_bytes_cited_all']//1024} KB cited in all")
