#!/usr/bin/env python3
"""Regenerate the THINPRSC cut-code goldens from the strict FVSie_up oracle. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
stands.db = tiered IE stand 11855985010690 with FVS_TREEINIT_COND.PRESCRIPTION (KUTKOD) = (row order) mod 5, i.e. codes 0-4.
Writes <case>.sum.save and tables.sha256: one line per case x table with the SHA-256 over the table's rows (every column but
CaseID; REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-terminated), ordered
by Year,TreeIndex (FVS_TreeList / FVS_CutList) or Year (FVS_Compute). test/integration/test_thinprsc_kutnow.jl hashes FVSjl alike."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = ['p1', 'p3', 'p0', 'p24']
TABLES = [('FVS_TreeList', 'Year,TreeIndex'), ('FVS_CutList', 'Year,TreeIndex'), ('FVS_Compute', 'Year')]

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
        shutil.copy(os.path.join(here, 'stands.db'), td)
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, "FVSie_up")} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
