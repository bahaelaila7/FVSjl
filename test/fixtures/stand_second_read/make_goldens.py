#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_stand_second_read.jl: stand data read twice, the second time without the habitat.
Run from this directory:  python3 make_goldens.py [folder of FVS<v>_up]        (reference: the shared FVS<v>_up, live FVS)
dbsstandin.f:577 calls HABTYP only for a row with a PV_CODE, and initre.f:384-388 gives the default habitat only while KODTYP is 0, so the
habitat of the first read stays. stands.db has one stand each of IE, BM, PN and WC (FIA), with the PV_CODE set as in HAB below and, in PN and
WC, a PV_REF_CODE in the second row alone. Writes sums.txt: for each case the first SDI MAX line of the main report and the rows of the .sum file."""
import os, re, shutil, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); UP = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
HAB = {'ie': ('3320329010690', '570', 'SLOPE,ELEVFT'), 'bm': ('850487098290487', 'CDG112', 'SLOPE,ELEVFT'), 'pn': ('30194348010497', 'CHS512', 'SLOPE,618 AS PV_REF_CODE'), 'wc': ('41136792010497', 'CHS124', 'SLOPE,621 AS PV_REF_CODE')}
FIADB = '/workspace/fia_restore/FIADB_FVS.db'

def key(cn, cols):
    q = lambda c, t: f"SELECT {c} FROM {t} WHERE STAND_CN = '%StandID%'\nENDSQL\n"
    return f"STDIDENT\n{cn}\nDATABASE\nDSNIN\nstands.db\nSTANDSQL\n" + q('*', 'FVS_STANDINIT_COND') + 'STANDSQL\n' + q(cols, 'FVS_STANDINIT_COND') + 'TREESQL\n' + q('*', 'FVS_TREEINIT_COND') + \
        'END\nNUMCYCLE         5.0\nNOAUTOES\nECHOSUM\nPROCESS\nSTOP\n'

if not os.path.exists(f'{here}/stands.db'):
    a = sqlite3.connect(f'file:{FIADB}?mode=ro', uri=True); b = sqlite3.connect(f'{here}/stands.db')
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        b.execute(a.execute('SELECT sql FROM sqlite_master WHERE name = ?', (t,)).fetchone()[0])
        for cn, _, _ in HAB.values():
            r = a.execute(f'SELECT * FROM {t} WHERE STAND_CN = ? ORDER BY rowid', (cn,)).fetchall(); assert r, (t, cn); b.executemany(f"INSERT INTO {t} VALUES ({','.join('?' * len(r[0]))})", r)
    for cn, pv, _ in HAB.values(): b.execute('UPDATE FVS_STANDINIT_COND SET PV_CODE = ?, PV_REF_CODE = NULL WHERE STAND_CN = ?', (pv, cn))
    b.commit(); b.execute('VACUUM'); b.close()
out = []
for v, (cn, _, cols) in HAB.items():
    open(f'{here}/{v}.key', 'w').write(key(cn, cols))
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/stands.db', td); shutil.copy(f'{here}/{v}.key', td)
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {UP}/FVS{v}_up --keywordfile={v}.key', shell=True, cwd=td, capture_output=True); assert r.returncode in (0, 10, 20), (v, r.returncode)
        o = open(f'{td}/{v}.out', errors='replace').read().split('\n'); out.append(f'{v} ' + next(l for l in o if l.startswith('SDI MAX')).rstrip())
        out += [f'{v} {l.rstrip()}' for l in open(f'{td}/{v}.sum') if re.match(r'\d{4} ', l)]
open(f'{here}/sums.txt', 'w').write('\n'.join(out) + '\n'); print(len(out), 'lines')
