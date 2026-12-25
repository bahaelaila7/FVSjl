#!/usr/bin/env python3
"""Regenerate the CI STOCKADJ / unlisted-forest goldens from the strict oracle (FVSci_up). Run from anywhere:
    python3 make_goldens.py [/path/to/FVSci_up]
estb/estab.f:212-218: a KODFOR not in IFORCD (CI JFOR 406/413/414, ci/forkod.f:42 vs ci/blkdat.f:127) takes IFO=4 and
sets STOADJ=0.0 on every ESTAB call, so a STOCKADJ > 0 there never reaches the stocked branch.
Cases (<case>.key.in with @OUT@ = output DB; tree data stand.tre = the ci_r1vol S248112 stand):
  a406  forest 406, STOCKADJ 1990 1.0 + PLANT 1990 DF 300 (ESNUTR NTALLY=99 catch-all)
  b413  forest 413, STOCKADJ 1990 1.0 + AUTALLY + PLANT 2000 PP 200
  c414  forest 414, STOCKADJ 2000 0.8 + AUTALLY + INGROW
Writes <case>.sum.save and tables.sha256 (one line per case x table, SHA-256 over the table rows, every column but
CaseID; REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows
'\\n'-terminated). test/unit/test_ci_stoadj_live.jl hashes FVSjl the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSci_up'
TABLES = [('FVS_TreeList', 'Year,TreeId,TreeIndex'), ('FVS_Summary', 'Year')]
CASES = ['a406', 'b413', 'c414']

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

here = os.path.dirname(os.path.abspath(__file__))
lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        shutil.copy(os.path.join(here, 'stand.tre'), os.path.join(td, f'{case}.tre'))
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
