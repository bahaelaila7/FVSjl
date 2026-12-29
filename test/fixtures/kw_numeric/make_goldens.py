#!/usr/bin/env python3
"""Goldens of test/integration/test_kw_numeric.jl: keywords whose effect is compared with live FVS (FVS{v}_up) in every table.
   python3 make_goldens.py [oracle dir]      writes stands.db, <case>.key and <case>.golden here
Stands and base keyfiles come from ../tiered/<v>/ (one stand per variant)."""
import os, re, sqlite3, subprocess, sys, tempfile
H = os.path.dirname(os.path.abspath(__file__)); T = os.path.join(H, '..', 'tiered'); ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
c = lambda k, *a: '%-10s' % k + ''.join('%10s' % x for x in a)
CEN = ['  100.0  120.0   30.0', '  250.0   40.0   55.5', '   60.0   90.0   12.0']
FUEL = {'fuelmult': [c('FUELMULT', .5, 2.0, 1.5, .3)],
        'fuelmix': [c('FUELDCAY', 2, .02, .2), c('FUELMULT', 1.5, 1.5, 1.5, 1.5), c('DUFFPROD', 2, .3)]}
RD = {'rrinit_centers': [c('RRTYPE', 1), c('SAREA', 5), c('RRINIT', 1, 3, 10, 50, .5)] + CEN,
      'rrtype_1_3': [c('RRTYPE', 1, 3), c('SAREA', 2.7), c('RRINIT', 0, 2.8, '', '', .5, 1.5, 3.9)],
      'rrtype_1_4': [c('RRTYPE', 1, 4), c('SAREA', 5), c('RRINIT', 0, 4, 20, 30, .3, 2, 1), c('RRINIT', 0, 3, 10, 50, .5, 1, 4)]}
DM = {'mistmult': [c('MISTMULT', 1, 'DF', 3, .2), c('MISTMULT', 1, 'PP', .1, 4)]}
STAND = {'so': '449489561489998', 'ca': '23742358010900', 'oc': '24446507010900', 'ie': '3356652010690'}
cases = {}
base = lambda v, r: open(f'{T}/{v}/{STAND[v]}_{r}.key').read()
for v in ('so', 'ca', 'oc'):
    for t, l in FUEL.items(): cases[f'{v}_{t}'] = re.sub(r'(?m)^FMIn$', 'FMIn\n' + '\n'.join(l), base(v, 'simfire'))
for l in RD.values(): l += ['RRDOUT', c('BBTYPE1', 3, '', 5, .5, .9)]
for t, l in RD.items():
    cases[f'ie_{t}'] = re.sub(r'(?ms)^RRTYPE.*?(?=^End)', '\n'.join(l) + '\n', base('ie', 'rootdis')).replace('\nRDSUM\n', '\nRDSUM\nRDDETAIL\nRDBBMORT\n')
for t, l in DM.items(): cases[f'ie_{t}'] = re.sub(r'(?m)^(MISTPINF.*)$', lambda m: m.group(1) + '\n' + '\n'.join(l), base('ie', 'mistletoe'))
db = os.path.join(H, 'stands.db')
if os.path.exists(db): os.remove(db)
out = sqlite3.connect(db)
for v, s in STAND.items():
    src = sqlite3.connect(f'file:{os.path.realpath(T)}/{v}/stands.db?mode=ro', uri=True)
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND', 'FVS_PLOTINIT_COND'):
        sql = src.execute('select sql from sqlite_master where name=?', (t,)).fetchone()
        if not sql: continue
        if not out.execute('select 1 from sqlite_master where name=?', (t,)).fetchone(): out.execute(sql[0])
        have = [r[1] for r in out.execute(f'pragma table_info({t})')]; cols = [r[1] for r in src.execute(f'pragma table_info({t})') if r[1] in have]
        rows = src.execute(f"select {','.join(cols)} from {t} where STAND_CN=?", (s,)).fetchall()
        out.executemany(f"insert into {t} ({','.join(cols)}) values ({','.join('?' * len(cols))})", rows)
out.commit(); out.execute('vacuum'); out.close()
f = lambda x: 'NULL' if x is None else repr(x) if isinstance(x, float) else str(x)
for n, k in cases.items():
    open(f'{H}/{n}.key', 'w').write(k)
    with tempfile.TemporaryDirectory() as d:
        os.symlink(db, d + '/stands.db'); open(d + '/z.key', 'w').write(k)
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {ORA}/FVS{n[:2]}_up --keywordfile=z.key', shell=True, cwd=d, capture_output=True)
        assert r.returncode in (0, 10), (n, r.returncode)
        o = sqlite3.connect(d + '/out.db')
        with open(f'{H}/{n}.golden', 'w') as g:
            for (t,) in o.execute("select name from sqlite_master where type='table' and name<>'FVS_Cases' order by name").fetchall():
                cols = [x[1] for x in o.execute(f'pragma table_info({t})') if x[1].lower() != 'caseid']
                g.write('#' + t + '\t' + '\t'.join(cols) + '\n')
                for row in o.execute(f"select {','.join(cols)} from {t}"): g.write('\t'.join(map(f, row)) + '\n')
    print(n, r.returncode)
