#!/usr/bin/env python3
"""Regenerate the BC V2 SEI goldens from the strict oracle (FVSbc_up). Run from this directory:
    python3 make_goldens.py [/path/to/FVSbc_up]
Writes <stand>.sum.save and treelist.sha256: one line per stand×year with the SHA-256 over that year's
FVS_TreeList_Metric rows ordered by TreeId,TreeIndex, plus one 'inv' line per stand over FVS_InvReference ordered by
SpeciesNum. Every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER as decimal, TEXT verbatim,
NULL as 'N'; fields '|'-joined, rows '\\n'-terminated. test/integration/test_bcv2sei.jl hashes FVSjl's output the
same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSbc_up'
# stand -> tree set (FVS_TREEINIT_COND Stand_CN): V2blank 1540 small FD; V2big 300 trees of FD/LW/PL/SE/BL at
# 20-100 cm (spans every MORTMOD SEIMORT ramp); V2py = V2blank with every 7th tree PY (pysi: PY site index 20 m).
STANDS = {'msxk01': 'V2blank', 'kamdk03': 'V2blank', 'nelwm01': 'V2blank', 'carkdc': 'V2blank', 'neldef': 'V2blank',
          'kamdk01s': 'V2blank', 'bigmsdk': 'V2big', 'bigwm': 'V2big', 'pysi': 'V2py'}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def year_hashes(db):
    c = sqlite3.connect(db)
    cols = [r[1] for r in c.execute("pragma table_info(FVS_TreeList_Metric)") if r[1] != 'CaseID']
    out = {}
    for (y,) in c.execute("select distinct Year from FVS_TreeList_Metric order by Year").fetchall():
        h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from FVS_TreeList_Metric where Year=? order by TreeId,TreeIndex", (y,)):
            h.update(('|'.join(field(v) for v in row) + '\n').encode())
        out[y] = h.hexdigest()
    out['inv'] = table_hash(c, 'FVS_InvReference', 'SpeciesNum')
    return out

here = os.path.dirname(os.path.abspath(__file__))
tmpl = open(os.path.join(here, 'stand.key.in')).read()
lines = []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(os.path.join(here, 'stands.db'), td)
    for s, trees in STANDS.items():
        key = tmpl.replace('@STAND@', s).replace('@TREES@', trees).replace('@DB@', 'stands.db').replace('@OUT@', f'{s}.out.db')
        open(os.path.join(td, f'{s}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={s}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{s}.sum'), os.path.join(here, f'{s}.sum.save'))
        for y, h in year_hashes(os.path.join(td, f'{s}.out.db')).items():
            lines.append(f'{s} {y} {h}')
open(os.path.join(here, 'treelist.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
