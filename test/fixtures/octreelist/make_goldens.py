#!/usr/bin/env python3
"""Regenerate <v>treelist_treelist.csv — every FVS_TreeList row of <v>treelist.key/.tre run on the strict FVS<v>_up oracle
(<v> = op or oc, from this directory's name). Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
The key's DSNOUT (<v>treelist_oracle.db / optl_oracle.db) is redirected to a temp DB; nothing else changes.
Columns: Year,TreeId,DBH,DG,Ht,HtG,PctCr,CrWidth,TPA — REAL columns as SQLite stores the REAL*4 (double repr, exact).
Consumed by test/unit/test_<v>_treelist_dg.jl."""
import os, sqlite3, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
v = os.path.basename(here)[:2]
base = v + 'treelist'
key = open(os.path.join(here, base + '.key')).read().split('\n')
key = ['out.db' if l.strip() in ('optl_oracle.db', 'octreelist_oracle.db') else l for l in key]
assert 'out.db' in key
d = tempfile.mkdtemp()
try:
    open(os.path.join(d, base + '.key'), 'w').write('\n'.join(key))
    shutil.copy(os.path.join(here, base + '.tre'), d)
    subprocess.run('ulimit -c 0; timeout 300 %s/FVS%s_up' % (ORA, v), shell=True, cwd=d, check=True,
                   input='%s.key\n%s.tre\nx.out\nx.trl\nx.sum\n' % (base, base), text=True, stdout=subprocess.DEVNULL)
    c = sqlite3.connect(os.path.join(d, 'out.db'))
    rows = c.execute('SELECT Year, TreeId, DBH, DG, Ht, HtG, PctCr, CrWidth, TPA FROM FVS_TreeList ORDER BY Year, TreeId').fetchall()
    with open(os.path.join(here, base + '_treelist.csv'), 'w') as f:
        f.write('Year,TreeId,DBH,DG,Ht,HtG,PctCr,CrWidth,TPA\n')
        for r in rows:
            f.write('%d,%s,%r,%r,%r,%r,%d,%r,%r\n' % (r[0], r[1].strip(), *r[2:]))
    print('wrote', len(rows), 'rows')
finally:
    shutil.rmtree(d)
