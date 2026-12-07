"""How often a Worker opens the knowledge entries its Brief lists (ADR-062).

Reads every subagent transcript under the given Claude Code project folders, keeps the ones whose first
prompt has a `## Recalled knowledge` section (Worker Briefs), and counts the entry paths that section lists
against the knowledge files the subagent then touched with a tool call.

Baseline, 2026-12-07, Photo-Edit-Toolbox P0 to the ODM run:
712 Briefs, 2219 listed entry paths, 6 opened (0.3%).

    python -I opened.py ~/.claude/projects/D--Astronex-Photo-Edit-Toolbox ~/.claude/projects/D--Astronex-Photo-Edit-Toolbox-p6
"""
import glob
import json
import os
import re
import sys
roots = sys.argv[1:]
files = []
for r in roots:
    files += glob.glob(os.path.join(r, '**', 'subagents', '*.jsonl'), recursive=True)
pat = re.compile(r'\.harness/knowledge/(lessons|episodes|solutions|reference)/[\w\-.]+\.md')
workers = 0; listed_tot = 0; opened_tot = 0; w_open_any = 0; w_listed = 0
opened_listed = 0
for f in files:
    lines = open(f, encoding='utf-8', errors='replace').read().splitlines()
    if not lines: continue
    first = None; reads = set()
    for ln in lines:
        try: o = json.loads(ln)
        except: continue
        m = o.get('message') or {}
        c = m.get('content')
        if first is None and o.get('type') == 'user':
            first = c if isinstance(c, str) else ' '.join(x.get('text','') for x in c if isinstance(x, dict))
            continue
        if o.get('type') == 'assistant' and isinstance(c, list):
            for x in c:
                if x.get('type') == 'tool_use':
                    s = json.dumps(x.get('input', {})).replace('\\', '/')
                    for mm in pat.finditer(s): reads.add(mm.group(0))
    if not first or '## Recalled knowledge' not in first: continue
    workers += 1
    sec = first.split('## Recalled knowledge', 1)[1].split('\n## ', 1)[0]
    listed = set(mm.group(0) for mm in pat.finditer(sec))
    if listed: w_listed += 1
    listed_tot += len(listed); opened_tot += len(reads)
    opened_listed += len(listed & reads)
    if reads: w_open_any += 1
print(f'worker transcripts with a Recalled knowledge section: {workers}')
print(f'  with >=1 listed entry path: {w_listed}; listed paths total: {listed_tot}')
print(f'  workers that opened any knowledge file: {w_open_any}')
print(f'  listed entries actually opened: {opened_listed} ({100*opened_listed/max(1,listed_tot):.1f}%)')
print(f'  knowledge files opened total (listed or not): {opened_tot}')
