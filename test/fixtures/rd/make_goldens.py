#!/usr/bin/env python3
"""Regenerate the WRD DBS goldens rd_sum_golden.csv (FVS_RD_Sum) and rd_det_golden.csv (FVS_RD_Det) from the strict
FVSkt_up oracle. The keyfiles are the ones test/unit/test_rd_dbs.jl and test_rd_det_dbs.jl build (their inline
`print(io, \"\"\" ... \"\"\")` text, $dbp -> a temp DB), run on rdsum.tre. Usage: python3 make_goldens.py [/path/to/oracles]
Rows ordered by (Year, SpeciesFVS when present); all columns but CaseID; REAL columns written with repr (exact)."""
import os, re, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
unit = os.path.join(here, '..', '..', 'unit')
for test, table, out in (('test_rd_dbs.jl', 'FVS_RD_Sum', 'rd_sum_golden.csv'),
                         ('test_rd_det_dbs.jl', 'FVS_RD_Det', 'rd_det_golden.csv')):
    key = re.search(r'print\(io, """\n(.*?)"""\)', open(os.path.join(unit, test)).read(), re.S).group(1)
    d = tempfile.mkdtemp()
    try:
        open(os.path.join(d, 'rd.key'), 'w').write(key.replace('$dbp', 'rd.db'))
        shutil.copy(os.path.join(here, 'rdsum.tre'), os.path.join(d, 'rd.tre'))
        subprocess.run('ulimit -c 0; timeout 300 %s/FVSkt_up' % ORA, shell=True, cwd=d, check=True,
                       input='rd.key\nrd.tre\nx.out\nx.trl\nx.sum\n', text=True, stdout=subprocess.DEVNULL)
        c = sqlite3.connect(os.path.join(d, 'rd.db'))
        cur = c.execute('SELECT * FROM %s' % table)
        cols = [x[0] for x in cur.description]
        keep = [i for i, n in enumerate(cols) if n != 'CaseID']
        rows = [[r[i] for i in keep] for r in cur.fetchall()]
        names = [cols[i] for i in keep]
        sk = [names.index('Year')] + ([names.index('SpeciesFVS')] if 'SpeciesFVS' in names else [])
        rows.sort(key=lambda r: tuple(r[i] for i in sk))
        fmt = lambda v: repr(v) if isinstance(v, float) else str(v).strip()
        with open(os.path.join(here, out), 'w') as f:
            f.write(','.join(names) + '\n')
            for r in rows:
                f.write(','.join(fmt(v) for v in r) + '\n')
        print(out, len(rows), 'rows')
    finally:
        shutil.rmtree(d)
