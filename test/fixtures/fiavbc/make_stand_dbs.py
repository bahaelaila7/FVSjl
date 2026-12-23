#!/usr/bin/env python3
"""Extract the FIA stands the FIAVBC cases read (DSNin) from the tiered fixture databases into <case>.stand.db here.
Run from this directory:  python3 make_stand_dbs.py   (the sources are opened read-only; tables keep their DDL)."""
import os, sqlite3
here = os.path.dirname(os.path.abspath(__file__))
tiered = os.path.join(here, '..', 'tiered')
STANDS = {'sn_db': ('sn', '157577477010854'), 'ne_db': ('ne', '66746760010538'), 'ne_card': ('ne', '66746760010538'), 'cs_db': ('cs', '1229648290290487'),
          'ls_db': ('ls', '68756497010661'), 'ie_db': ('ie', '3285544010690'), 'pn_db': ('pn', '22404062010497'),
          'ie_wdl': ('ie', '3356357010690')}   # ie_wdl: woodland MM/PI/JU records (the refusal test)
for case, (v, sid) in STANDS.items():
    dst = os.path.join(here, f'{case}.stand.db')
    os.path.exists(dst) and os.remove(dst)
    out = sqlite3.connect(dst)
    out.execute(f"ATTACH 'file:{os.path.join(tiered, v, 'stands.db')}?mode=ro' AS src")
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        ddl = out.execute("select sql from src.sqlite_master where type='table' and name=?", (t,)).fetchone()[0]
        out.execute(ddl.replace(f'CREATE TABLE {t}', f'CREATE TABLE main.{t}', 1).replace(f'CREATE TABLE "{t}"', f'CREATE TABLE main."{t}"', 1))
        out.execute(f'INSERT INTO main.{t} SELECT * FROM src.{t} WHERE STAND_CN = ?', (sid,))
    out.commit(); out.execute('DETACH src'); out.close()
    print(case, v, sid)
