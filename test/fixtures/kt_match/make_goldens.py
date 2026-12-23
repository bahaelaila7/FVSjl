#!/usr/bin/env python3
"""Regenerate the KT MATCH / multi-stand COMMON-carry goldens from the strict oracle (FVSkt_up). Run from this directory:
    python3 make_goldens.py [/path/to/FVSkt_up]
Writes <case>.sum.save and tables.sha256: one line per case×table with the SHA-256 over the table rows — FVS_TreeList by
StandID,Year,TreeId,TreeIndex; FVS_Summary by StandID,Year; FVS_Error in written (rowid) order — every column but CaseID;
REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated;
'absent' when the case writes no such table. test/integration/test_kt_match.jl hashes FVSjl the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSkt_up'
CASES = {'tb3': 'stands.db', 'tb2': 'stands.db', 'multi': 'stands.db'}
TABLES = [('FVS_TreeList', 'StandID,Year,TreeId,TreeIndex'), ('FVS_Summary', 'StandID,Year'),
          ('FVS_Error', 'rowid')]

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
    for db in set(CASES.values()): shutil.copy(os.path.join(here, db), td)
    for case, db in CASES.items():
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@DB@', db).replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
