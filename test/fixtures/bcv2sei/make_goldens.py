#!/usr/bin/env python3
"""Regenerate the BC V2 SEI goldens from the strict oracle (FVSbc_up). Run from this directory:
    python3 make_goldens.py [/path/to/FVSbc_up]
Writes <stand>.sum.save and treelist.sha256 (one line per stand×year: SHA-256 over that year's FVS_TreeList_Metric
rows ordered by TreeId,TreeIndex — every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER as
decimal, TEXT verbatim, NULL as 'N'; fields '|'-joined, rows '\\n'-terminated). test/integration/test_bcv2sei.jl
hashes FVSjl's output the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSbc_up'
STANDS = ['msxk01', 'kamdk03', 'nelwm01', 'carkdc', 'neldef', 'kamdk01s']

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def year_hashes(db):
    c = sqlite3.connect(db)
    cols = [r[1] for r in c.execute("pragma table_info(FVS_TreeList_Metric)") if r[1] != 'CaseID']
    out = {}
    for (y,) in c.execute("select distinct Year from FVS_TreeList_Metric order by Year").fetchall():
        h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from FVS_TreeList_Metric where Year=? order by TreeId,TreeIndex", (y,)):
            h.update(('|'.join(field(v) for v in row) + '\n').encode())
        out[y] = h.hexdigest()
    return out

here = os.path.dirname(os.path.abspath(__file__))
tmpl = open(os.path.join(here, 'stand.key.in')).read()
lines = []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(os.path.join(here, 'stands.db'), td)
    for s in STANDS:
        key = tmpl.replace('@STAND@', s).replace('@DB@', 'stands.db').replace('@OUT@', f'{s}.out.db')
        open(os.path.join(td, f'{s}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={s}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{s}.sum'), os.path.join(here, f'{s}.sum.save'))
        for y, h in year_hashes(os.path.join(td, f'{s}.out.db')).items():
            lines.append(f'{s} {y} {h}')
open(os.path.join(here, 'treelist.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
