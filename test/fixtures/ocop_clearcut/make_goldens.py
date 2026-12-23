#!/usr/bin/env python3
"""Regenerate the OC/OP ORGANON clearcut + plant goldens from the strict oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Writes <case>.sum.save and tables.sha256: one line per case x table with the SHA-256 over the table's rows (FVS_TreeList
by Year,TreeId,TreeIndex; FVS_StrClass by Year), every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER
decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated. test/integration/test_ocop_clearcut.jl hashes
FVSjl the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
DGD = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/tmp/dgdlog'
CASES = {'opccdf': ('FVSop_up', 'op.db'), 'opccrw': ('FVSop_up', 'op.db'), 'occcdf': ('FVSoc_up', 'oc.db'),
         'occcpp': ('FVSoc_up', 'oc.db'), 'opccmix': ('FVSop_up', 'op.db'), 'occcmix': ('FVSoc_up', 'oc.db'),
         # ageless stand: the stock oracles SIGFPE at {oc,op}/dgdriv.f ALOG(0) (docs/FVS_SOURCE_BUGS.md); goldens from the
         # private FVS{op,oc}_dgdfix (one unit, dgdriv.f, rebuilt with the guard; relink sha256-identical to stock first)
         'opcca0': (DGD + '/FVSop_dgdfix', 'op0.db'), 'occca0': (DGD + '/FVSoc_dgdfix', 'oc0.db')}
TABLES = [('FVS_TreeList', 'Year,TreeId,TreeIndex'), ('FVS_StrClass', 'Year')]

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
    for case, (exe, db) in CASES.items():
        shutil.copy(os.path.join(here, db), td)
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@DB@', db).replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, exe)} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
