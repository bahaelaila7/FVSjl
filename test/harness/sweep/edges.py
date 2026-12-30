#!/usr/bin/env python3
"""edges.py: cases with one value at the edge of its range (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/edges.py fields <VARIANT> <folder> [--round i]     each field of each card of the blocks once as an explicit 0 and once blank, spread over the variants; another round, other variants
  python3 test/harness/sweep/edges.py data <VARIANT> <folder>                    each column of the stand and tree tables at 0, empty, its lowest and its highest value

Writes the same files as cases.py: <folder>/stands.db and <folder>/cases.jsonl; sweep.py runs them. `field_edges` and `data_edges` serve cases.py too, which draws a share of its cases from them.
"""
import argparse, collections, json, os, random, re, sqlite3
import cases as C

OPENERS = "FMIN ESTAB MISTOE ECON CLIMATE COVER RDIN RRIN BRUST DFB MPB DFTM WSBW DATABASE".split()
NUMERIC = re.compile(r" *-?[\d.]* *")
SKIP = {"NUMCYCLE", "STOP", "PROCESS", "END", "ENDIF", "THEN", "IF", "DEBUG", "NODEBUG"}

# The columns that FVS reads, with their lowest and highest legal value (dbsstandin.f, dbstreesin.f); 0 and empty are tried for each of them as well.
STAND = dict(INV_YEAR=(1990, 2030), LATITUDE=(20, 65), LONGITUDE=(-170, -60), REGION=(1, 10), FOREST=(1, 25), DISTRICT=(1, 9), COMPARTMENT=(1, 99), AGE=(1, 400), ASPECT=(1, 360), SLOPE=(1, 200), ELEVATION=(1, 120),
             ELEVFT=(1, 12000), BASAL_AREA_FACTOR=(-100, 80), INV_PLOT_SIZE=(1, 1000), BRK_DBH=(1, 999), NUM_PLOTS=(1, 50), NONSTK_PLOTS=(1, 3), SAM_WT=(.1, 99999), STK_PCNT=(1, 100), DG_TRANS=(1, 3), DG_MEASURE=(1, 20),
             HTG_TRANS=(1, 3), HTG_MEASURE=(1, 20), MORT_MEASURE=(1, 20), MAX_BA=(20, 900), MAX_SDI=(50, 1500), SITE_INDEX=(5, 250), MODEL_TYPE=(1, 9), PHYSIO_REGION=(1, 9), FOREST_TYPE=(101, 999), STATE=(1, 56), COUNTY=(1, 300),
             FUEL_MODEL=(1, 204), FUEL_0_1=(.1, 30), FUEL_0_25_H=(.1, 10), FUEL_25_1_H=(.1, 10), FUEL_1_3_H=(.1, 30), FUEL_3_6_H=(.1, 50), FUEL_6_12_H=(.1, 80), FUEL_12_20_H=(.1, 80), FUEL_20_35_H=(.1, 80), FUEL_35_50_H=(.1, 80),
             FUEL_GT_50_H=(.1, 80), FUEL_0_25_S=(.1, 10), FUEL_25_1_S=(.1, 10), FUEL_1_3_S=(.1, 30), FUEL_3_6_S=(.1, 50), FUEL_6_12_S=(.1, 80), FUEL_12_20_S=(.1, 80), FUEL_20_35_S=(.1, 80), FUEL_35_50_S=(.1, 80),
             FUEL_GT_50_S=(.1, 80), FUEL_LITTER=(.1, 20), FUEL_DUFF=(.1, 100), PHOTO_REF=(1, 32), LOCATION=(1, 999999), SITE_SPECIES=("1", "999"), PV_CODE=("1", "999"), PV_REF_CODE=(1, 999), PV_FIA_HABTYPCD1=("1", "999"), ECOREGION=("1", "M333"),
             PHOTO_CODE=("1", "99"), STAND_ID=("1", "A" * 26))
TREE = dict(PLOT_ID=(1, 999), TREE_ID=(1, 9999999), TREE_COUNT=(.001, 9999), HISTORY=(1, 9), SPECIES=("1", "999"), DIAMETER=(.1, 250), DG=(.01, 25), HT=(1, 350), HTG=(.1, 60), HTTOPK=(1, 200), CRRATIO=(1, 99), DAMAGE1=(1, 99),
            SEVERITY1=(1, 9), DAMAGE2=(1, 99), SEVERITY2=(1, 9), DAMAGE3=(1, 99), SEVERITY3=("1", "9"), DEFECT_CUBIC=("1", "99"), DEFECT_BOARD=("1", "99"), TREEVALUE=("1", "9"), PRESCRIPTION=("1", "9"), AGE=("1", "900"), SLOPE=(1, 200), ASPECT=(1, 360),
            PV_CODE=("1", "999"), PV_REF_CODE=("1", "999"), TOPOCODE=("1", "5"), SITEPREP=("1", "4"))

# Cards that stand in no block, because cases.py writes them itself or lets them alone
MORE = [C.card("STDINFO", None, None, 60, 180, 20, 30, 5), C.card("DESIGN", 40, 300, 5, 3, 1, 1, .9), C.card("SITECODE", 3, 70, 1), C.card("INVYEAR", 2000), C.card("CHEAPO"), C.card("ADDTREES", 2000, 5, 1) + "\ntrue", C.card("STATS", .1, 1)]


def split(l):
    """(keyword, its twelve fields) of a card in columns, or None."""
    f = f"{l[10:130]:<120}"; t = [f[i:i + 10] for i in range(0, 120, 10)]
    return (l[:10].strip().upper(), t) if re.match(r"[A-Z]", l) and len(l) <= 130 and all(NUMERIC.fullmatch(x) or re.fullmatch(r" *[A-Z]{2,3} *", x) for x in t) else None


def field_edges(lib):
    """[(section, keyword, field, new text, block, line)]: for each keyword the block whose card has most values; every field once 0, and once blank if it has a value there."""
    best = {}
    for b in lib:
        at = text = ""
        for n, l in enumerate(b["cards"].split("\n")):
            w = l[:10].strip().upper()
            if text:                                                            # expressions, SQL and lists of names are not cards
                if w.startswith(text): text = ""
                continue
            text = {"IF": "THEN", "ALSOTRY": "THEN", "COMPUTE": "END", "STANDSQL": "ENDSQL", "TREESQL": "ENDSQL", "SQLIN": "ENDSQL", "SQLOUT": "ENDSQL"}.get(w, "")
            s = split(l) if re.fullmatch(r"[A-Z][A-Z0-9]{1,7}", w) else None
            if not s: continue
            k, t = s
            if k in OPENERS and k != "ECON": at = k if k != "RRIN" else "RDIN"
            elif k == "ECON": at = k
            if k == "END": at = ""
            if k in SKIP: continue
            v = (sum(bool(x.strip()) for x in t), -len(b["cards"]))
            if (at, k) not in best or v > best[at, k][0]: best[at, k] = (v, b, n, t)
    spec = C.fields(); dated = {k for k, v in spec.items() if v.get(1) == "date"}; out = []
    for (at, k), (v, b, n, t) in sorted(best.items()):                          # the same with the values as PARMS( ), and a list with only the first of them
        m = max([i for i, x in enumerate(t) if x.strip()], default=0)
        if k in dated and m >= 1 and all(float_or(x) is not None or not x.strip() for x in t):
            w = [x.strip() or "0" for x in t[1:m + 1]]
            out += [(at, k, f, f"PARMS({', '.join(w[:f - 2] + ['0'] + w[f - 1:])})", b, n) for f in range(2, m + 2) if float(w[f - 2]) != 0] + [(at, k, 13, f"PARMS({w[0]})", b, n)] * (m > 1)
    return out + [(at, k, f, new, b, n) for (at, k), (v, b, n, t) in sorted(best.items()) for f in range(1, max([8, *(i + 1 for i in spec.get(k, {})), 11 if k == "VOLUME" else 0])) for new in ([f"{0:10d}"] if not (t[f - 1].strip() and float_or(t[f - 1]) == 0) else []) + ([" " * 10] if t[f - 1].strip() else [])]


def float_or(x):
    try: return float(x)
    except ValueError: return None


def with_field(b, n, f, new):
    L = b["cards"].split("\n"); k, t = split(L[n])
    if new.startswith("PARMS"): L[n] = f"{L[n][:20]:<20}  {new}"; return "\n".join(L)
    t[f - 1] = new; L[n] = (f"{L[n][:10]:<10}" + "".join(t)).rstrip()
    return "\n".join(L)


def typical(con, variant, rnd, n=1):
    """Stands with 15 to 45 trees and a diameter growth or not, as the inventory has them."""
    cns = [r[0] for r in con.execute("SELECT STAND_CN FROM FVS_STANDINIT_COND WHERE VARIANT = ? ORDER BY STAND_CN", (C.NEIGHBOUR.get(variant, variant),))]; out = []
    while len(out) < n:
        cn = rnd.choice(cns); t = con.execute("SELECT count(*) FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0]; y = con.execute("SELECT INV_YEAR FROM FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0]
        if 15 <= t <= 45 and y: out.append((cn, int(y), t))
    return out


def database(folder, con, rows):
    """stands.db with the stands `rows`: (CN, its name in the new file)."""
    os.makedirs(folder, exist_ok=True); path = folder + "/stands.db"
    if os.path.exists(path): os.remove(path)
    out = sqlite3.connect(path)
    for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"):
        out.execute(con.execute("SELECT sql FROM sqlite_master WHERE name = ?", (t,)).fetchone()[0]); col = [r[1] for r in con.execute(f"PRAGMA table_info({t})")].index("STAND_CN")
        for cn, name in rows:
            R = [r[:col] + (name,) + r[col + 1:] for r in con.execute(f"SELECT * FROM {t} WHERE STAND_CN = ? ORDER BY rowid", (cn,))]
            out.executemany(f"INSERT INTO {t} VALUES ({','.join('?' * len(R[0]))})", R)
        out.execute(f"CREATE INDEX i_{t} ON {t}(STAND_CN)")
    return out


ALL = "\n".join(x for x in C.REPORTS[:3] + ["STATS"]) + "\nDATABASE\n" + "\n".join("SUMMARY COMPUTDB TREELIDB CUTLIDB CARBREDB FUELREDB BURNREDB MORTREDB SNAGSUDB POTFIRDB CALBSTDB INVSTATS".split()) + "\nEND"


def frame(cn, year, cyc, cards): return "\n".join(["STDIDENT", cn, C.DATABASE, C.card("NUMCYCLE", cyc), cards, "ECHOSUM", "PROCESS", "STOP", ""])


def fields_cases(variant, folder, part):
    lib = json.load(open(C.HERE + "/blocks.json")); acc = json.load(open(C.HERE + "/accepts.json")); con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); rnd = random.Random(f"fields-{variant}"); i = part
    for b in lib: b["accepts"] = acc.get(b["cards"], b["variants"] if b["variants"] else {}); b["accepts"] = b["variants"] if C.INSECT.search(b["cards"]) else b["accepts"]["accepts"] if isinstance(b["accepts"], dict) else b["accepts"]
    lib += [dict(cards=f"ESTAB\n{x}\nEND" if x[:8] == "ADDTREES" else x, variants=sorted(C.MAXSP), accepts=sorted(C.MAXSP), year=2000, source="edges.py", keywords=[x.split()[0]]) for x in MORE]
    lib = [b for b in lib if not re.search(r"^BMIN\b", b["cards"], re.M)]; E = [e for j, e in enumerate(field_edges(lib)) if e[4]["accepts"] and sorted(e[4]["accepts"])[(j * 7 + i) % len(e[4]["accepts"])] == variant]; cn, year, t = typical(con, variant, rnd)[0]; database(folder, con, [(cn, cn)]).commit()
    with open(folder + "/cases.jsonl", "w") as h:
        for at, k, f, new, b, l in E:
            cards = C.move_years(C.fitted(re.sub(r"(?m)^PROCESS *\n?", "", with_field(b, l, f, new)) if "PROCESS" not in b["cards"].split("\n")[:l] else with_field(b, l, f, new), variant), year - (b["year"] or 1990))
            c = dict(id=f"F-{variant}-{at + '.' if at else ''}{k}-{f}{'b' if not new.strip() else 'p' if new[0] == 'P' else 'z'}", variant=variant, stand=cn, form="database", trees=t, year=year, level="all", blocks=[b["source"]], keywords=[k], key=frame(cn, year, 6, cards + "\n" + ALL))
            if C.INSECT.search(c["key"]): c["insects"] = True
            h.write(json.dumps(c) + "\n")
    print(variant, "fields", len(E))


def data_edges(): return [(t, c, v) for t, T in (("STAND", STAND), ("TREE", TREE)) for c, (lo, hi) in T.items() for v in (("0" if isinstance(lo, str) else 0), None, lo, hi)]


def data_cases(variant, folder):
    con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); rnd = random.Random(f"data-{variant}"); cn, year, t = typical(con, variant, rnd)[0]; E = data_edges(); names = [f"E{i:04d}" for i in range(len(E))]
    db = database(folder, con, [(cn, x) for x in names])
    with open(folder + "/cases.jsonl", "w") as h:
        for x, (tab, c, v) in zip(names, E):
            if tab == "STAND": db.execute(f"UPDATE FVS_STANDINIT_COND SET {c} = ? WHERE STAND_CN = ?", (v, x))
            else: db.executemany(f"UPDATE FVS_TREEINIT_COND SET {c} = ? WHERE rowid = ?", [(v, r[0]) for r in db.execute("SELECT rowid FROM FVS_TREEINIT_COND WHERE STAND_CN = ? ORDER BY rowid", (x,)).fetchall()[::3]])
            y = v if c == "INV_YEAR" and v else year
            h.write(json.dumps(dict(id=f"T-{variant}-{tab}.{c}-{'empty' if v is None else str(v)[:6]}", variant=variant, stand=x, form="database", trees=t, year=year, level="all", blocks=[], keywords=[], data=[c],
                                    key=frame(x, y, 3, "FMIN\nPOTFIRE\nFUELOUT\nEND\n" + ALL))) + "\n")
    db.commit(); print(variant, "data", len(E))


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("what", choices=["fields", "data"]); a.add_argument("variant"); a.add_argument("folder"); a.add_argument("--round", type=int, default=0); a = a.parse_args(); v = a.variant.upper()
    fields_cases(v, a.folder, a.round) if a.what == "fields" else data_cases(v, a.folder)
