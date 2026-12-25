#!/usr/bin/env python3
"""Regenerate ocgro_treelist.csv — the per-tree FVS_TreeList state of the ocgro stand (S248112, ocgro.key/.tre) from the
strict FVSoc_up oracle, every cycle. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
The oracle runs ocgro.key with a TREELIST + DATABASE TREELIDB block inserted ahead of ECHOSUM (nothing else changes).
Columns: Year,TreeId,DBH,Ht,PctCr — DBH/Ht are the REAL*4 values as SQLite stores them (double repr, exact). Consumed
by test/unit/test_oc_crown_change.jl and test/unit/test_oc_regent_smtree.jl."""
import os, sqlite3, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
key = open(os.path.join(here, 'ocgro.key')).read()
assert 'ECHOSUM\n' in key
key = key.replace('ECHOSUM\n', 'TREELIST         0.0       3.0\nDATABASE\nDSNOUT\nout.db\nTREELIDB\nEND\nECHOSUM\n', 1)
d = tempfile.mkdtemp()
try:
    open(os.path.join(d, 'ocgro.key'), 'w').write(key)
    shutil.copy(os.path.join(here, 'ocgro.tre'), d)
    subprocess.run('ulimit -c 0; timeout 300 %s/FVSoc_up' % ORA, shell=True, cwd=d, check=True,
                   input='ocgro.key\nocgro.tre\nocgro.out\nocgro.trl\nocgro.sum\n', text=True, stdout=subprocess.DEVNULL)
    c = sqlite3.connect(os.path.join(d, 'out.db'))
    rows = c.execute('SELECT Year, CAST(TreeId AS INTEGER), DBH, Ht, PctCr FROM FVS_TreeList ORDER BY Year, CAST(TreeId AS INTEGER)').fetchall()
    with open(os.path.join(here, 'ocgro_treelist.csv'), 'w') as f:
        f.write('Year,TreeId,DBH,Ht,PctCr\n')
        for r in rows:
            f.write('%d,%d,%r,%r,%d\n' % r)
    print('wrote', len(rows), 'rows')
finally:
    shutil.rmtree(d)
