#!/usr/bin/env python3
"""metric.py: the stands of a US database in the units that BC and ON read (metric/vdbsqlite/dbsstandin.f, dbsqlite/dbstreesin.f with intree.f).

    python3 metric.py <US stands.db> <new stands.db>

FVS reads DBH and growth in cm, heights and site index in m, plots and maximum SDI per hectare, basal area in m2 per hectare and fuels in tonnes per hectare there. The numbers of a US
stand read as such make trees of 60 m with 20 cm, and stands that no equation is made for. Diameters are rounded to 0.1 cm and heights to 0.1 m, as in an inventory. ELEVFT stays."""
import os, shutil, sqlite3, sys
HA = 2.471053814671653; CM = 2.54; M = .3048; BA = .2295684; T = .90718474 * HA
STAND = {"BRK_DBH": CM, "INV_PLOT_SIZE": HA, "SITE_INDEX": M, "MAX_BA": BA, "MAX_SDI": HA, "ELEVATION": 100 * M}
CLASSES = {"0_25": "0_06", "25_1": "06_25", "1_3": "25_76", "3_6": "76_152", "6_12": "152_305", "12_20": "305_508", "20_35": "508_889", "35_50": "889_1270", "GT_50": "GT_1270"}
TREE = {"DIAMETER": CM, "DBH": CM, "DG": CM, "HT": M, "HTG": M, "HTTOPK": M}


def convert(old, new):
    shutil.copyfile(old, new); os.chmod(new, 0o644); c = sqlite3.connect(new); has = lambda t: {r[1].upper(): r[1] for r in c.execute(f"pragma table_info({t})")}
    for t in [r[0] for r in c.execute("select name from sqlite_master where type = 'table'")]:
        h = has(t); sets = []
        if "STANDINIT" in t.upper() or "PLOTINIT" in t.upper():
            sets = [f'"{h[k]}" = "{h[k]}" * {f}' for k, f in STAND.items() if k in h]
            if "BASAL_AREA_FACTOR" in h: b = h["BASAL_AREA_FACTOR"]; sets.append(f'"{b}" = "{b}" * case when "{b}" < 0 then {HA} else {BA} end')      # below 0: the plots per acre
            sets += [f'"{h[k]}" = "{h[k]}" * {T}' for k in h if k.startswith("FUEL_") and k not in ("FUEL_MODEL",)]
        elif "TREEINIT" in t.upper(): sets = [f'"{h[k]}" = round("{h[k]}" * {f}, 1)' for k, f in TREE.items() if k in h]
        if sets: c.execute(f'update "{t}" set ' + ", ".join(sets))
        for k in h:
            if "STANDINIT" in t.upper() and k.startswith("FUEL_") and k[5:].rstrip("HS").rstrip("_") in CLASSES:
                base = k[5:].rstrip("HS").rstrip("_"); c.execute(f'alter table "{t}" rename column "{h[k]}" to "FUEL_{CLASSES[base]}{k[5 + len(base):]}"')
    c.commit(); c.close()


if __name__ == "__main__": convert(*sys.argv[1:3])
