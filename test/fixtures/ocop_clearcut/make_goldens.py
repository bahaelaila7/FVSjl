#!/usr/bin/env python3
"""Regenerate the OC/OP ORGANON clearcut + plant goldens from the corrected FVS (test/harness/sweep/reference). Run from anywhere:
    python3 make_goldens.py <folder with FVS{op,oc}>
Writes <case>.sum.save and tables.sha256: one line per case x table with the SHA-256 over the table's rows (FVS_TreeList
by Year,TreeId,TreeIndex; FVS_StrClass by Year), every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER
decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated. test/integration/test_ocop_clearcut.jl hashes
FVSjl the same way. The live FVS stops at the logarithm of a growth of 0 in opcca0, occca0, opcc2s and occc2s ({oc,op}/dgdriv.f).
opcc2s, occc2s: two stands in one run, the first with ORGANON in every cycle, the second the stand of opcca0, occca0 (STAND_CN +'Z')."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = os.path.abspath(sys.argv[1])
CASES = {'opccdf': ('FVSop', 'op.db'), 'opccrw': ('FVSop', 'op.db'), 'occcdf': ('FVSoc', 'oc.db'), 'occcpp': ('FVSoc', 'oc.db'),
         'opccmix': ('FVSop', 'op.db'), 'occcmix': ('FVSoc', 'oc.db'), 'opcca0': ('FVSop', 'op0.db'), 'occca0': ('FVSoc', 'oc0.db'),
         'opcc2s': ('FVSop', 'op2s.db'), 'occc2s': ('FVSoc', 'oc2s.db')}
TABLES = [('FVS_TreeList', 'StandID,Year,TreeId,TreeIndex'), ('FVS_StrClass', 'StandID,Year')]

def build_2s(here, base, ageless, out):
    """<out> = <base> plus every stand of <ageless> re-keyed STAND_CN -> STAND_CN||'Z' (deterministic rebuild)."""
    o = os.path.join(here, out)
    shutil.copy(os.path.join(here, base), o)
    c = sqlite3.connect(o); z = sqlite3.connect(os.path.join(here, ageless))
    for tb in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        cols = [r[1] for r in z.execute(f'pragma table_info({tb})')]; ic = cols.index('STAND_CN')
        for r in z.execute(f'select * from {tb}'):
            r = list(r); r[ic] = r[ic] + 'Z'
            c.execute(f'insert into {tb} values ({",".join("?" * len(r))})', r)
    c.commit(); c.close()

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
build_2s(here, 'op.db', 'op0.db', 'op2s.db'); build_2s(here, 'oc.db', 'oc0.db', 'oc2s.db')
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
