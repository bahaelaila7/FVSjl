#!/usr/bin/env python3
"""Goldens for test_cwcalc_bafloor.jl from the strict oracle FVScr_up: per case, SHA-256 over FVS_TreeList rows ordered
by Year,TreeId,TreeIndex (every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim,
NULL 'N'; fields '|'-joined, rows '\\n'-terminated) + the row count.
  sparse: 3 x 0.5-in records (BA 0.1) — vie/cwcalc.f:858-859 BAREA floor at the inventory year.
  fire:   77916881020004M5, SIMFIRE cycle 1 kills the stand — the 2022 CWIDTH sees BA 0 (floored to 1).
The fire key's errors route the DB to FVSOut.db (FVS16, same in FVSjl); the test reads whichever exists."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVScr_up'
here = os.path.dirname(os.path.abspath(__file__))
def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)
out = []
for case, extra in (('sparse', [('sparse.tre', 'sparse.tre')]), ('fire', [('fire_stands.db', 'stands.db')])):
    with tempfile.TemporaryDirectory() as td:
        for a, b in extra: shutil.copy(os.path.join(here, a), os.path.join(td, b))
        open(os.path.join(td, f'{case}.key'), 'w').write(open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', 'o.db'))
        subprocess.run(f'ulimit -c 0; {ORA} --keywordfile={case}.key', shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        db = os.path.join(td, 'o.db')
        if not os.path.exists(db) or os.path.getsize(db) == 0: db = os.path.join(td, 'FVSOut.db')
        c = sqlite3.connect(db)
        cols = [r[1] for r in c.execute('pragma table_info(FVS_TreeList)') if r[1] != 'CaseID']
        h = hashlib.sha256(); n = 0
        for row in c.execute(f"select {','.join(cols)} from FVS_TreeList order by Year,TreeId,TreeIndex"):
            h.update(('|'.join(field(v) for v in row) + '\n').encode()); n += 1
        out.append(f'{case} {n} {h.hexdigest()}')
open(os.path.join(here, 'golden.txt'), 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
