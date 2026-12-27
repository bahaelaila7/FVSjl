#!/usr/bin/env python3
"""Writes {bc,on}_stands.db, the input databases of the CFIM (USECFIM / CFIMCALC) cases: one inventoried stand of each variant from
../kwmethods/{bc,on}_stands.db and two made-up conifer stands on the same site: PINE (one storey, its crowns well off the ground)
and LADDER (a pine overstorey over spruce and fir that reach the ground)."""
import os, sqlite3
here = os.path.dirname(os.path.abspath(__file__))
REAL = {'bc': 'YSM029-271', 'on': '21769405010661'}
SP = {'bc': ('PL', 'SE', 'BL'), 'on': ('PJ', 'SW', 'BF')}
DBH = {'bc': 'DBH', 'on': 'DIAMETER'}

def trees(kind, sp):                       # (species, trees/ha, dbh cm, height m, crown %)
    if kind == 'PINE':
        return [(sp[0], 60.0 + 5 * (i % 3), 14.0 + 0.9 * i, 12.5 + 0.45 * i, 32 + (i * 7) % 12) for i in range(14)]
    return ([(sp[0], 45.0, 18.0 + 1.3 * i, 14.0 + 0.5 * i, 38 + (i * 5) % 15) for i in range(8)] +
            [(sp[1], 90.0, 4.0 + 1.1 * i, 3.2 + 0.8 * i, 70 + (i * 3) % 20) for i in range(7)] +
            [(sp[2], 80.0, 3.0 + 0.9 * i, 2.4 + 0.7 * i, 75 + (i * 4) % 15) for i in range(5)])

for v in ('bc', 'on'):
    out = os.path.join(here, f'{v}_stands.db')
    if os.path.exists(out): os.remove(out)
    db = sqlite3.connect(out)
    src = sqlite3.connect(f"file:{os.path.join(here, '..', 'kwmethods', v + '_stands.db')}?mode=ro", uri=True)
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        db.execute(src.execute('select sql from sqlite_master where name=?', (t,)).fetchone()[0])
        cols = [r[1] for r in src.execute(f'pragma table_info({t})')]
        U = [c.upper() for c in cols]
        rows = [list(r) for r in src.execute(f'select * from {t} where stand_cn=? order by rowid', (REAL[v],))]
        ins = f"insert into {t} values ({','.join('?' * len(cols))})"
        db.executemany(ins, rows)
        for kind in ('PINE', 'LADDER'):
            if 'STANDINIT' in t:
                r = list(rows[0])
                for c, x in (('STAND_CN', kind), ('STAND_ID', kind), ('INV_YEAR', 2000), ('AGE', 60), ('SLOPE', 20.0), ('ASPECT', 180.0),
                             ('BASAL_AREA_FACTOR', -1.0 if v == 'bc' else 0), ('INV_PLOT_SIZE', 1.0), ('NUM_PLOTS', 1), ('FOREST_TYPE_FIA', None)):
                    if c in U: r[U.index(c)] = x
                db.execute(ins, r)
            else:
                for i, (s, n, d, h, c) in enumerate(trees(kind, SP[v])):
                    r = [None] * len(cols)
                    for k, x in (('STAND_CN', kind), ('STAND_ID', kind), ('PLOT_ID', 1), ('TREE_ID', i + 1), ('TREE_COUNT', n), ('SPECIES', s),
                                 (DBH[v], round(d, 2)), ('HT', round(h, 2)), ('CRRATIO', c)):
                        r[U.index(k)] = x
                    db.execute(ins, r)
    db.commit(); db.execute('vacuum'); db.close()
