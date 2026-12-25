#!/usr/bin/env python3
"""Goldens for test_cr_r2woodland.jl from the strict oracle FVScr_up: SHA-256 over FVS_TreeList (ordered by
StandID,Year,TreeIndex) and FVS_Summary (StandID,Year) — every column but CaseID; REAL as big-endian IEEE-754 double hex,
INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated — plus the row counts.
bh.key: 8 Black Hills (forest 207) FIA stands (pinyon / oneseed juniper / Gambel oak woodland + PP), 4 cycles. Their
woodland volumes come from volume/NVEL/r2oldv.f (Chojnacky (a+b·D2H**(1./3.)+c·MSTEM)**3.). The output goes to FVSOut.db
(DSNOUT after DSNin is FVS16 in FVS and FVSjl alike)."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVScr_up'
here = os.path.dirname(os.path.abspath(__file__))
def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)
out = []
with tempfile.TemporaryDirectory(dir='/workspace') as td:
    shutil.copy(os.path.join(here, 'stands.db'), td); shutil.copy(os.path.join(here, 'bh.key'), td)
    subprocess.run(f'ulimit -c 0; {ORA} --keywordfile=bh.key', shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
    for tb, order in (('FVS_TreeList', 'StandID,Year,TreeIndex'), ('FVS_Summary', 'StandID,Year')):
        cols = [r[1] for r in c.execute(f'pragma table_info({tb})') if r[1] != 'CaseID']
        h = hashlib.sha256(); n = 0
        for row in c.execute(f"select {','.join(cols)} from {tb} order by {order}"):
            h.update(('|'.join(field(v) for v in row) + '\n').encode()); n += 1
        out.append(f'{tb} {n} {h.hexdigest()}')
    c.close()
open(os.path.join(here, 'golden.txt'), 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
