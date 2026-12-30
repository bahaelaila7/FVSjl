#!/usr/bin/env python3
"""edges.py: cases with one value at the edge of its range (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/edges.py fields <VARIANT> <folder> [--round i]     each field of each card of the blocks once as an explicit 0 and once blank (with --ends: a low and a high value), spread over the variants; another round, other variants
  python3 test/harness/sweep/edges.py data <VARIANT> <folder>                    each column of the stand and tree tables at 0, empty, its lowest and its highest value
  python3 test/harness/sweep/edges.py text <VARIANT> <folder>                    the same for each field of a tree file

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
             PHOTO_CODE=("1", "99"), STAND_ID=("1", "A" * 26), STDORGCD=(1, 9))
# BC and ON name the size classes of the fuels in centimetres (metric/vdbsqlite/dbsstandin.f:454-537).
METRIC = {"FUEL_0_1": "FUEL_0_25", **{f"FUEL_{a}_{x}": f"FUEL_{b}_{x}" for x in "HS" for a, b in [("0_25", "0_06"), ("25_1", "06_25"), ("1_3", "25_76"), ("3_6", "76_152"), ("6_12", "152_305"), ("12_20", "305_508"), ("20_35", "508_889"), ("35_50", "889_1270"), ("GT_50", "GT_1270")]}}
TREE = dict(PLOT_ID=(1, 999), TREE_ID=(1, 9999999), TREE_COUNT=(.001, 9999), HISTORY=(1, 9), SPECIES=("1", "999"), DIAMETER=(.1, 250), DG=(.01, 25), HT=(1, 350), HTG=(.1, 60), HTTOPK=(1, 200), CRRATIO=(1, 99), DAMAGE1=(1, 99),
            SEVERITY1=(1, 9), DAMAGE2=(1, 99), SEVERITY2=(1, 9), DAMAGE3=(1, 99), SEVERITY3=("1", "9"), DEFECT_CUBIC=("1", "99"), DEFECT_BOARD=("1", "99"), TREEVALUE=("1", "9"), PRESCRIPTION=("1", "9"), AGE=("1", "900"), SLOPE=(1, 200), ASPECT=(1, 360),
            PV_CODE=("1", "999"), PV_REF_CODE=("1", "999"), TOPOCODE=("1", "5"), SITEPREP=("1", "4"), DBH=(.1, 250), CULL=(1, 100), DECAYCD=(1, 5), WDLND_STEMS=(1, 20))
# The fields of a tree file with a layout of its own: (name, width, lowest, highest) in the order of intree.f
TEXT = [("PLOT", 6, 1, 999), ("ID", 9, 1, 9999999), ("COUNT", 13, .001, 9999), ("HISTORY", 2, 1, 9), ("SPECIES", 9, 1, 999), ("DBH", 11, .1, 250), ("DG", 11, .01, 25), ("HT", 11, 1, 350), ("THT", 11, 1, 200), ("HTG", 11, .1, 60), ("CROWN", 4, 1, 99),
        *[(f"{x}{i}", 6, 1, y) for i in (1, 2, 3) for x, y in (("DAMAGE", 99), ("SEVERITY", 9))], ("VALUE", 3, 1, 9), ("CUT", 3, 1, 9), ("SLOPE", 6, 1, 200), ("ASPECT", 6, 1, 360), ("HABITAT", 6, 1, 999), ("TOPO", 6, 1, 5), ("PREP", 6, 1, 4), ("AGE", 8, 1, 900)]
LAYOUT = "(I6,I9,F13.0,I2,1X,A8,5F11.0,I4,6I6,I3,I3,5I6,F8.0)"

# Cards that stand in no block, because cases.py writes them itself or lets them alone
MORE = [C.card("STDINFO", None, None, 60, 180, 20, 30, 5), C.card("DESIGN", 40, 300, 5, 3, 1, 1, .9), C.card("SITECODE", 3, 70, 1), C.card("INVYEAR", 2000), C.card("CHEAPO"), C.card("ADDTREES", 2000, 5, 1) + "\ntrue", C.card("STATS", .1, 1)]


def split(l):
    """(keyword, its twelve fields) of a card in columns, or None."""
    f = f"{l[10:130]:<120}"; t = [f[i:i + 10] for i in range(0, 120, 10)]
    return (l[:10].strip().upper(), t) if re.match(r"[A-Z]", l) and len(l) <= 130 and all(NUMERIC.fullmatch(x) or re.fullmatch(r" *[A-Z]{2,3} *", x) for x in t) else None


def field_edges(lib, ends=False):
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
    spec = C.fields()
    if ends:                                                                    # RRINIT 1 and 7 decide how the next records are read, and index an array
        out = []
        for (at, k), (v, b, n, t) in sorted(best.items()):
            for f in range(1, 13):
                name = spec.get(k, {}).get(f, ""); x = float_or(t[f - 1])
                if not (name or x is not None) or (t[f - 1].strip() and x is None) or name in ("unit", "dsn", "debug") or (k, f) in (("RRINIT", 1), ("RRINIT", 7)): continue
                hi = "40" if name == "date" else "MAXSP" if name == "species" else "1" if re.search("prob|prop|eff", name) else "999"
                out += [(at, k, f, w, b, n) for w in ("<1" if name == "date" else "<-1", ">" + hi)]
        return out
    dated = {k for k, v in spec.items() if v.get(1) == "date"}; out = []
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


def edge_cards(e, variant, year):
    """(kind, cards) of an entry of `field_edges`: z = 0, b = blank, p = PARMS( ), l and h = a low and a high value; the dates moved to `year`."""
    at, k, f, new, b, l = e; kind = "b" if not new.strip() else {"P": "p", "<": "l", ">": "h"}.get(new[0], "z"); new = new.replace("MAXSP", str(C.MAXSP[variant])); new = f"{new[1:]:>10}" if kind in "lh" else new
    cards = with_field(b, l, f, new); cards = cards if "PROCESS" in b["cards"].split("\n")[:l] else re.sub(r"(?m)^PROCESS *\n?", "", cards)
    return kind, C.move_years(C.fitted(cards, variant), year - (b["year"] or 1990))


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


def fields_cases(variant, folder, part, ends=False):
    lib = json.load(open(C.HERE + "/blocks.json")); acc = json.load(open(C.HERE + "/accepts.json")); con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); rnd = random.Random(f"fields-{variant}"); i = part
    for b in lib: b["accepts"] = acc.get(b["cards"], b["variants"] if b["variants"] else {}); b["accepts"] = b["variants"] if C.INSECT.search(b["cards"]) else b["accepts"]["accepts"] if isinstance(b["accepts"], dict) else b["accepts"]
    lib += [dict(cards=f"ESTAB\n{x}\nEND" if x[:8] == "ADDTREES" else x, variants=sorted(C.MAXSP), accepts=sorted(C.MAXSP), year=2000, source="edges.py", keywords=[x.split()[0]]) for x in MORE]
    lib = [b for b in lib if not re.search(r"^BMIN\b", b["cards"], re.M)]; E = [e for j, e in enumerate(field_edges(lib, ends)) if e[4]["accepts"] and sorted(e[4]["accepts"])[(j * 7 + i) % len(e[4]["accepts"])] == variant]; cn, year, t = typical(con, variant, rnd)[0]; database(folder, con, [(cn, cn)]).commit()
    with open(folder + "/cases.jsonl", "w") as h:
        for at, k, f, new, b, l in E:
            kind, cards = edge_cards((at, k, f, new, b, l), variant, year)
            c = dict(id=f"F-{variant}-{at + '.' if at else ''}{k}-{f}{kind}", variant=variant, stand=cn, form="database", trees=t, year=year, level="all", blocks=[b["source"]], keywords=[k], key=frame(cn, year, 6, cards + "\n" + ALL))
            if C.INSECT.search(c["key"]): c["insects"] = True
            h.write(json.dumps(c) + "\n")
    print(variant, "fields", len(E))


def values(lo, hi): return ("0" if isinstance(lo, str) else 0, None, lo, hi)


def data_edges(variant):
    """[(table, column, value)]"""
    return [(t, METRIC.get(c, c) if variant in ("BC", "ON") else c, v) for t, T in (("STAND", STAND), ("TREE", TREE)) for c, (lo, hi) in T.items() for v in values(lo, hi)]


REST = "FMIN\nPOTFIRE\nFUELOUT\nEND\n" + ALL


def data_cases(variant, folder):
    con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); rnd = random.Random(f"data-{variant}"); cn, year, t = typical(con, variant, rnd)[0]; E = data_edges(variant); names = [f"E{i:04d}" for i in range(len(E))]
    db = database(folder, con, [(cn, x) for x in names]); has = {tab: {r[1].upper() for r in db.execute(f"PRAGMA table_info(FVS_{tab}INIT_COND)")} for tab in ("STAND", "TREE")}
    with open(folder + "/cases.jsonl", "w") as h:
        for x, (tab, c, v) in zip(names, E):
            if c not in has[tab]: db.execute(f"ALTER TABLE FVS_{tab}INIT_COND ADD COLUMN {c} REAL"); has[tab].add(c)
            if tab == "STAND": db.execute(f"UPDATE FVS_STANDINIT_COND SET {c} = ? WHERE STAND_CN = ?", (v, x))
            else: db.executemany(f"UPDATE FVS_TREEINIT_COND SET {c} = ? WHERE rowid = ?", [(v, r[0]) for r in db.execute("SELECT rowid FROM FVS_TREEINIT_COND WHERE STAND_CN = ? ORDER BY rowid", (x,)).fetchall()[::3]])
            y = v if c == "INV_YEAR" and v else year
            h.write(json.dumps(dict(id=f"T-{variant}-{tab}.{c}-{'empty' if v is None else str(v)[:6]}", variant=variant, stand=x, form="database", trees=t, year=year, level="all", blocks=[], keywords=[], data=[c],
                                    key=frame(x, y, 3, REST))) + "\n")
    db.commit(); print(variant, "data", len(E))


def text_cases(variant, folder):
    """The stand from the database and its trees from a file; every third record with the value."""
    con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); rnd = random.Random(f"text-{variant}"); cn, year, t = typical(con, variant, rnd)[0]; database(folder, con, [(cn, cn)]).commit(); n = 0
    col = "PLOT_ID TREE_ID TREE_COUNT HISTORY SPECIES DIAMETER DG HT HTTOPK HTG CRRATIO DAMAGE1 SEVERITY1 DAMAGE2 SEVERITY2 DAMAGE3 SEVERITY3 TREEVALUE PRESCRIPTION SLOPE ASPECT PV_CODE TOPOCODE SITEPREP AGE".split()
    rows = [[None if c == "PV_CODE" else x for c, x in zip(col, r)] for r in con.execute(f"SELECT {', '.join(col)} FROM FVS_TREEINIT_COND WHERE STAND_CN = ? ORDER BY rowid", (cn,))]
    text = lambda x, w: " " * w if x is None or x == "" else (x if isinstance(x, str) else f"{x:g}" if x < 1e5 else f"{x:.0f}")[:w - 1].rjust(w)
    head = "\n".join([C.DATABASE.split("\nTREESQL")[0], "END", "TREEFMT", LAYOUT, "", "TREEDATA           2"])
    with open(folder + "/cases.jsonl", "w") as h:
        for i, (name, w, lo, hi) in enumerate(TEXT):
            for v in values(lo, hi):
                R = [[v if j == i and k % 3 == 0 else x for j, x in enumerate(r)] for k, r in enumerate(rows)]
                tre = "".join("".join((" " + str("" if x is None else x if isinstance(x, str) and not re.fullmatch(r"\d\d", x) else f"{int(x):03d}")[:8].ljust(8)) if q[0] == "SPECIES" else text(x, q[1]) if q[1] > 2 else (" " * 2 if x is None else f"{int(x):2d}") for x, q in zip(r, TEXT)) + "\n" for r in R)
                key = "\n".join(["STDIDENT", cn, head, C.card("NUMCYCLE", 3), REST, "ECHOSUM", "PROCESS", "STOP", ""]); n += 1
                h.write(json.dumps(dict(id=f"X-{variant}-{name}-{'empty' if v is None else str(v)[:6]}", variant=variant, stand=cn, form="files", trees=t, year=year, level="all", blocks=[], keywords=[], data=[name], files={"s.tre": tre}, key=key)) + "\n")
    print(variant, "text", n)


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("what", choices=["fields", "data", "text"]); a.add_argument("variant"); a.add_argument("folder"); a.add_argument("--round", type=int, default=0); a.add_argument("--ends", action="store_true"); a = a.parse_args(); v = a.variant.upper()
    fields_cases(v, a.folder, a.round, a.ends) if a.what == "fields" else (data_cases if a.what == "data" else text_cases)(v, a.folder)
