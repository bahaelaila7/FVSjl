#!/usr/bin/env python3
"""Extract the FIA stands the FIAVBC cases read (DSNin) from the tiered fixture databases into <case>.stand.db here.
Run from this directory:  python3 make_stand_dbs.py   (the sources are opened read-only; tables keep their DDL)."""
import os, sqlite3
here = os.path.dirname(os.path.abspath(__file__))
tiered = os.path.join(here, '..', 'tiered')
STANDS = {'sn_db': ('sn', '157577477010854'), 'ne_db': ('ne', '66746760010538'), 'ne_card': ('ne', '66746760010538'), 'cs_db': ('cs', '1229648290290487'),
          'ls_db': ('ls', '68756497010661'), 'ie_db': ('ie', '3285544010690'), 'pn_db': ('pn', '22404062010497'),
          'ut_wdl': ('ut', '2402179010690'), 'ut_wdl2': ('ut', '286789233489998'), 'cr_wdl': ('cr', '742164474290487'),
          'tt_wdl': ('tt', '1589567497290487'), 'ut_wdl6': ('ut', '2402179010690'), 'ut_wdl41': ('ut', '2402179010690'),
          'ie_ffe': ('ie', '3285544010690'), 'ne_ffe': ('ne', '66746760010538'), 'ut_ffe': ('ut', '2402179010690'),
          'sn_econ': ('sn', '157577477010854'), 'ie_econ': ('ie', '3285544010690'), 'ls_econ': ('ls', '68756497010661'),
          'ne_econ': ('ne', '66746760010538'), 'pn_econ': ('pn', '22404062010497'), 'sn_nfs': ('sn', '157577477010854'),
          'ne_nfs': ('ne', '66746760010538'), 'cs_nfs': ('cs', '1229648290290487'), 'ls_nfs': ('ls', '68756497010661'),
          'ie_nfs': ('ie', '3285544010690'), 'pn_nfs': ('pn', '22404062010497'), 'ut_nfs': ('ut', '2402179010690'),
          'cr_nfs': ('cr', '742164474290487'), 'tt_nfs': ('tt', '1589567497290487'), 'ie_econnfs': ('ie', '3285544010690'),
          'ie_bft': ('ie', '3285544010690'), 'ie_jk': ('ie', '3285544010690'), 'oc_db': ('oc', '15148784010497'),
          'op_db': ('op', '12973618010497'), 'bc_proc': ('bc', 'SkyRanch-Control'), 'on_proc': ('on', '21047926010661'),
          'cs_sprout': ('cs', '66519757010661'), 'ie_bfvol': ('ie', '3285544010690')}
# Synthetic edits (SQL on the extracted copy): ut_wdl6/ut_wdl41 move the UT woodland stand to STATE 6 / 41 (fvsvol.f
# woodland IREGN remap 6→5, 41→6) and add top-killed (HTTOPK), dead (HISTORY 8) and cull records to the woodland path.
_TOPKILL = ["UPDATE main.FVS_TREEINIT_COND SET HTTOPK = round(HT*0.6) WHERE DIAMETER >= 5 AND TREE_ID IN (1,3)",
            "UPDATE main.FVS_TREEINIT_COND SET HISTORY = 8 WHERE DIAMETER >= 2 AND DIAMETER < 5 AND TREE_ID % 3 = 0",
            "UPDATE main.FVS_TREEINIT_COND SET CULL = 20 WHERE DIAMETER >= 5 AND TREE_ID IN (2,4,5)"]
# ie_jk: three large records (two live, one dead) shorter than 1 ft ⇒ VOLINITNVB's Jenkins branch with DBH ≥ 5 (RAILEVOL stump).
MODS = {'ie_jk': ["UPDATE main.FVS_TREEINIT_COND SET HT = 0.8 WHERE (PLOT_ID, TREE_ID) IN (VALUES (1, 7), (3, 2), (3, 4))"],
        'ut_wdl6': ["UPDATE main.FVS_STANDINIT_COND SET STATE = 6"] + _TOPKILL,
        'ut_wdl41': ["UPDATE main.FVS_STANDINIT_COND SET STATE = 41"] + _TOPKILL}
for case, (v, sid) in STANDS.items():
    dst = os.path.join(here, f'{case}.stand.db')
    os.path.exists(dst) and os.remove(dst)
    out = sqlite3.connect(dst)
    out.execute(f"ATTACH 'file:{os.path.join(tiered, v, 'stands.db')}?mode=ro' AS src")
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        ddl = out.execute("select sql from src.sqlite_master where type='table' and name=?", (t,)).fetchone()[0]
        out.execute(ddl.replace(f'CREATE TABLE {t}', f'CREATE TABLE main.{t}', 1).replace(f'CREATE TABLE "{t}"', f'CREATE TABLE main."{t}"', 1))
        out.execute(f'INSERT INTO main.{t} SELECT * FROM src.{t} WHERE STAND_CN = ?', (sid,))
    for q in MODS.get(case, []):
        out.execute(q)
    out.commit(); out.execute('DETACH src'); out.close()
    print(case, v, sid)
