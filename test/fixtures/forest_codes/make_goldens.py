#!/usr/bin/env python3
"""Regenerate the forest-code .sum goldens from the strict oracles (python3 make_goldens.py [/path/to/oracles]).

Each <v>_<code>.key.in (+ <v>_<code>.tre) is one stand on a forest code whose FORKOD/SITSET/volume path FVSjl once got
wrong: SN Fort Bragg 701 (PCOM 232BQ), SN 905/908 (CASE (905,908) region-9 R9 Clark volume), KT Colville 621 (R6_EQN)
and Kaniksu-by-Colville 613, OP Quinault 800 (Olympic 609 volumes), SO Warm Springs 799 (WC/EC growth; so_799ws is
sot01 with every borrowed species), CR/CS/LS/NE reservation codes and AK 701. Golden <case>.sum.save = the year rows of
the oracle's .sum (the run timestamp line is dropped). A key that writes TREELIDB (DSNout FVSOut.db) also gets
<case>.crw.save = FVS_TreeList (Year, TreeId, CrWidth) — e.g. ne_2stdinfo: two STDINFO forests on a tree-file stand, the first
FORKOD fills ELEV (919's 17), the second keeps it (initre.f:887-890), and the Hopkins crown width (ls/cwcalc.f:95) shows it."""
import os, re, subprocess, sys, shutil, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
HERE = os.path.dirname(os.path.abspath(__file__))
YR = re.compile(r'^\s*(19|20)\d\d ')
for f in sorted(os.listdir(HERE)):
    if not f.endswith('.key.in'):
        continue
    case = f[:-7]; v = case.split('_')[0]
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(os.path.join(HERE, f), os.path.join(td, 'c.key'))
        shutil.copy(os.path.join(HERE, case + '.tre'), os.path.join(td, 'c.tre'))
        subprocess.run(f'ulimit -c 0; {ORA}/FVS{v}_up --keywordfile=c.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l for l in open(os.path.join(td, 'c.sum')).read().splitlines() if YR.match(l)]
        open(os.path.join(HERE, case + '.sum.save'), 'w').write('\n'.join(rows) + '\n')
        if 'DSNout\nFVSOut.db\nTREELIDB' in open(os.path.join(HERE, f)).read():
            import sqlite3
            con = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
            tl = con.execute('select Year, TreeId, CrWidth from FVS_TreeList order by Year, TreeId').fetchall()
            open(os.path.join(HERE, case + '.crw.save'), 'w').write(''.join(f'{y} {i} {repr(float(c))}\n' for y, i, c in tl))
            con.close()
        print(case, len(rows))
