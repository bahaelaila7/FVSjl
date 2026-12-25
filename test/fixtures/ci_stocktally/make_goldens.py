#!/usr/bin/env python3
"""Regenerate the CI stocked-tally goldens from the strict oracle (FVSci_up). Run from anywhere:
    python3 make_goldens.py [/path/to/FVSci_up]
CI (ci/esinit.f) defaults STOADJ=0 and LAUTAL=LINGRW=.FALSE.; a STOCKADJ > 0 on a forest listed in ci/blkdat.f IFORCD
(here KODFOR 117 / 402 / 412) runs the estb stocked tally (estb/estab.f with ci/espadv, espsub, espxcs, esadvh, esdlay,
esxcsh, essubh). An unlisted forest (413) takes IFO=4 and STOADJ=0 (estab.f:212-218) -- the control.
Cases (<case>.key.in with @OUT@ = output DB; tree data per CASES below):
  d117  forest 117, ESTAB 1990 + STOCKADJ 1.0 + PLANT DF 300
  e402  forest 402, ESTAB 1990 + STOCKADJ 1.0 + AUTALLY + PLANT 2000 PP 200 (IFO 20: OCURNF(20,2)=1 WL)
  f412  forest 412, ESTAB 1990 (STOADJ 0) + STOCKADJ 2000 0.8 + AUTALLY + INGROW (continuation after a no-stock tally)
  g117  forest 117, THINBTA 2000 + AUTALLY + STOCKADJ 2.0 + MECHPREP/BURNPREP 2000 (removal tally; emptied point PTBAA)
  h402  forest 402, ESTAB 1990 + STOCKADJ 1.0 + INGROW + PLANT WB/AS/CW (planted 11-19 heights, AGEPL cross-index)
  i412  forest 412, habitat 260, ESTAB 1990 + STOCKADJ 0.5 + PLANT PP + NATURAL DF
  u413  control: forest 413 (not in IFORCD), ESTAB 1990 + STOCKADJ 1.0 + PLANT DF
  j117 k402 l412 n117 p117  the same mechanisms on the 95-record S248112 stand (stand95.tre): SIMFIRE + AUTALLY (FMCONS
        427 tally), THINBBA + NATURAL, INGROW + three PLANT species, MECHPREP/BURNPREP + PLANT, the d117 key
  v414  control on stand95.tre: forest 414 THINBTA + AUTALLY + STOCKADJ 1.0
  x117  j117 with DESIGN 11 points / 1 nonstockable but no record marking one (IMC1 8): esplt2.f:80-100 keeps all 11
        tree-data points (NPTIDS 11, not IPTINV-NONSTK = 10)
  y412  two stands in one run (stand2.tre = stand.tre, -999, stand.tre): d117 then f412 as S248113. XSTORE (ESCOMN) is never
        reset per stand, so f412's continuation reads d117's stocked-tally draws (2010 TPA 1568, alone 556)
Writes <case>.sum.save and tables.sha256 (one line per case x table, SHA-256 over the table rows, every column but
CaseID; REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows
'\\n'-terminated). test/integration/test_ci_stocktally_live.jl hashes FVSjl the same way. The oracle runs in a
scratch directory created next to this file (removed afterwards), never under /tmp."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSci_up'
TABLES = [('FVS_TreeList', 'StandID,Year,TreeId,TreeIndex'), ('FVS_Summary', 'StandID,Year')]
CASES = {'d117': 'stand.tre', 'e402': 'stand.tre', 'f412': 'stand.tre', 'g117': 'stand.tre', 'h402': 'stand.tre',
         'i412': 'stand.tre', 'u413': 'stand.tre',
         'j117': 'stand95.tre', 'k402': 'stand95.tre', 'l412': 'stand95.tre', 'n117': 'stand95.tre',
         'p117': 'stand95.tre', 'v414': 'stand95.tre', 'x117': 'stand95.tre', 'y412': 'stand2.tre'}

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
cases = [c for c in CASES if os.path.exists(os.path.join(here, f'{c}.key.in'))]
lines = []
with tempfile.TemporaryDirectory(prefix='.mkgold_', dir=here) as td:
    for case in cases:
        shutil.copy(os.path.join(here, CASES[case]), os.path.join(td, f'{case}.tre'))
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
        c.close()
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
