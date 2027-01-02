#!/usr/bin/env python3
"""The goldens of test/unit/test_list_ht2td.jl: every row of FVS_TreeList and FVS_CutList of two BM stands (../bm_seedling), from the corrected FVS.
    python3 make_goldens.py <folder with FVSbm of the reference, test/harness/sweep/reference>
The key file is that of the test (_ht_key)."""
import os, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); db = os.path.normpath(here + '/../bm_seedling/bm_seedling.db')
for cn in ('449747082489998', '15144796010497'):
    with tempfile.TemporaryDirectory() as d:
        open(d + '/s.key', 'w').write('\n'.join(['STDIDENT', cn, 'DATABASE', 'DSNOUT', 'out.db', 'TREELIDB', 'CUTLIDB', 'DSNin', 'in.db',
            'StandSQL', "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL', 'TreeSQL', "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL', 'END',
            'NUMCYCLE         10', 'TREELIST         0.0', 'THINBBA          5.0      80.0', 'CUTLIST          0.0', 'ECHOSUM', 'PROCESS', 'STOP']) + '\n')
        open(d + '/in.db', 'wb').write(open(db, 'rb').read())
        r = subprocess.run(['bash', '-c', f'ulimit -c 0; exec timeout 200 {os.path.abspath(sys.argv[1])}/FVSbm --keywordfile=s.key'], cwd=d, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        c = sqlite3.connect(d + '/out.db'); out = ['table,Year,TreeId,TreeIndex,DBH,Ht,Ht2TDCF,Ht2TDBF']
        have = {x[0] for x in c.execute("select name from sqlite_master where type='table'")}
        for t in sorted({'FVS_TreeList', 'FVS_CutList'} & have, reverse=True):
            out += [','.join([t] + [str(x).strip() if isinstance(x, str) else repr(x) for x in row]) for row in c.execute(f'select Year,TreeId,TreeIndex,DBH,Ht,Ht2TDCF,Ht2TDBF from {t} order by rowid')]
        open(f'{here}/{cn}.live.csv', 'w', newline='').write('\r\n'.join(out) + '\r\n'); print(cn, 'exit', r, len(out) - 1, 'rows')
