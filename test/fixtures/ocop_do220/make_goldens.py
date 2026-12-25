#!/usr/bin/env python3
"""Regenerate the OC/OP cycle-1 CUTS DG (DO 220) goldens from the strict oracles. Run from this directory:
    python3 make_goldens.py [/path/to/oracles]
Writes <case>.sum.save and tables.sha256 (case, table, SHA-256 over the rows ordered as listed; every column but CaseID;
REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-terminated).
test/integration/test_ocop_do220.jl hashes FVSjl the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = {'oc1': ('FVSoc_up', ['FVS_CutList', 'FVS_TreeList', 'FVS_Summary']),
         'op1': ('FVSop_up', ['FVS_CutList', 'FVS_Summary'])}
ORDER = {'FVS_CutList': 'StandID,Year,TreeId,TreeIndex', 'FVS_TreeList': 'StandID,Year,TreeId,TreeIndex',
         'FVS_Summary': 'StandID,Year'}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {ORDER[table]}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

here = os.path.dirname(os.path.abspath(__file__))
lines = []
with tempfile.TemporaryDirectory() as td:
    for case, (exe, tables) in CASES.items():
        shutil.copy(os.path.join(here, f'{case}.tre'), td)
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, exe)} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t in tables:
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
