#!/usr/bin/env python3
"""cases.py: makes the cases of the final sweep (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/cases.py <VARIANT> <number of cases> <folder> [--seed N]

writes <folder>/stands.db (the chosen FIA stands with their trees) and <folder>/cases.jsonl, one case a line: id, stand, output level, blocks, keyword file. The same arguments give the
same cases. The inventory database is opened read-only (FIADB, or /workspace/fia_restore/FIADB_FVS.db).
"""
import argparse, collections, csv, json, os, random, re, shutil, sqlite3, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get("FVSJL_ROOT", os.path.abspath(HERE + "/../../.."))
FIADB = os.environ.get("FIADB", "/workspace/fia_restore/FIADB_FVS.db")
NEIGHBOUR = dict(KT="IE", BC="IE", OC="CA", OP="PN", ON="LS")                  # variants without FIA stands of their own
TABLES = "SUMMARY COMPUTDB TREELIDB CUTLIDB ATRTLIDB CARBREDB FUELREDB FUELSOUT BURNREDB MORTREDB SNAGSUDB SNAGOUDB STRCLSDB POTFIRDB DWDVLDB DWDCVDB CALBSTDB INVSTATS REGREPTS CLIMREDB MISRPTS ECONRPTS RDSUM RDDETAIL RDBBMORT".split()
BIOMASS = ["VBCSUMDB", "VBCTRLDB", "VBCCUTDB", "VBCATRDB"]      # with the FIAVBC card
REPORTS = ["TREELIST         0.0", "CUTLIST          0.0", "ATRTLIST         0.0", "STRCLASS         1.0", "CALBSTAT", "SVS              0.0", "STATS",
           "FMIN\nPOTFIRE\nFUELOUT\nFUELREPT\nCARBREPT\nCARBCUT\nSNAGSUM\nSNAGOUT\nMORTREPT\nBURNREPT\nDWDVLOUT\nDWDCVOUT\nCANFPROF\nEND", "ECON\nEND"]

DATABASE = "DATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND"


INSECT = re.compile(r"^(DFB|MPB|DFTM|WSBW|BRUST|BMIN)\b", re.M)      # today's FVS programs are built without these models: the cases with them have a reference of their own (sweep.py)
DATA = os.path.abspath(HERE + "/../../../data")
FOLDER = dict(AK="southeastalaska", BC="britishcolumbia", BM="bluemountains", CA="centralcalifornia", CI="centralidaho", CR="centralrockies", CS="centralstates", EC="eastcascades", EM="easternmontana",
              IE="inlandempire", KT="kootenai", LS="lakestates", NC="klamath", NE="northeast", OC="oregoncoast", ON="ontario", OP="olympic", PN="pacificnorthwest", SN="southern", SO="southcentraloregon",
              TT="teton", UT="utah", WC="westcascades", WS="westsierra")


def card(k, *f):
    return (f"{k:<10}" + "".join(f"{x:10.1f}" if x is not None else " " * 10 for x in f)).rstrip()


def move_years(cards, d):
    def one(l):
        if re.match(r"[A-Z]", l) and re.fullmatch(r" *(19|20|21)\d\d\.?0* *", l[10:20]): l = l[:10] + f"{float(l[10:20]) + d:10.0f}" + l[20:]
        return re.sub(r"(?i)(\byear\s*(?:eq|ne|ge|gt|le|lt)\s*)((?:19|20|21)\d\d)", lambda m: m[1] + str(int(m[2]) + d), l)
    return "\n".join(one(l) for l in cards.split("\n"))


# How a case is run, with its weight: the stand from the database; from .key and .tre files (bin/fvsjl-fia-export.jl); the keywords from an added file (OPEN, ADDFILE); two to four stands in one
# run; a run to a stop point and on from its restart file.
FORMS = dict(database=55, files=15, added=6, several=12, stopped=12)
THINS = ["THINBBA", "THINABA", "THINBTA", "THINATA", "THINSDI", "THINCC", "THINDBH", "THINHT", "THINPRSC", "THINRDEN", "SALVAGE"]


def treatment(year, rnd):
    """A cut, a fire or a planting with a random date and size, in a third of the cases on a condition."""
    y = year + rnd.randint(0, 60); k = rnd.random(); q = lambda *x: float(rnd.choice(x))
    if k < .6:
        t = rnd.choice(THINS); lo = q(0, 0, 4, 9); hi = q(999, 999, 12, 24); eff = q(1, 1, .9, .5)
        c = dict(THINBBA=card(t, y, q(0, 30, 60, 100), eff, lo, hi, 0, 999), THINABA=card(t, y, q(30, 60, 100), eff, lo, hi, 0, 999), THINBTA=card(t, y, q(0, 50, 150, 300), eff, lo, hi, 0, 999),
                 THINATA=card(t, y, q(50, 150, 300), eff, lo, hi, 0, 999), THINSDI=card(t, y, q(50, 150, 250), eff, 0, lo, hi, rnd.randint(0, 2)), THINCC=card(t, y, q(20, 40, 60), eff, 0, lo, hi, rnd.randint(0, 2)),
                 THINDBH=card(t, y, lo, hi, eff, 0, q(0, 20), q(0, 30)), THINHT=card(t, y, q(0, 20), q(60, 999), eff, 0, q(0, 20), q(0, 30)), THINPRSC=card(t, y, eff), THINRDEN=card(t, y, q(20, 35, 50), eff, 0, lo, hi, rnd.randint(0, 2)),
                 SALVAGE=card(t, y, 0, 999, 5, 0, eff, q(0, .5)))[t]; c = [c]
    elif k < .8: c = ["FMIN", card("SIMFIRE", y, q(2, 8, 20, 30), rnd.randint(1, 4), q(40, 70, 95), rnd.randint(0, 1), q(50, 70, 100), rnd.randint(1, 4)), "END"]
    elif k < .9: c = ["FMIN", card("PILEBURN", y, rnd.randint(1, 2), q(10, 70), q(10, 30), q(50, 80), q(0, 10)), card("FUELTRET", y, rnd.randint(0, 2), rnd.randint(1, 3)), "END"]
    else: c = ["ESTAB", card("STOCKADJ", y, q(0, .5, 1, 2)), card("PLANT", y, rnd.randint(1, 8), q(100, 300, 600), q(50, 90), 2, q(0, 1, 3)), card("SPROUT", y, 0, q(.5, 1, 2)), "END"]
    if k < .6 and rnd.random() < .33: c = ["IF", rnd.choice(["BBA GT 80", "BSDI GT 150 AND CYCLE GT 1", "BTPA GT 300 OR AGE GT 60", "FRAC(CYCLE/2) EQ 0", "ACCF GE 100"]), "THEN", c[0][:10] + f"{0:10.1f}" + c[0][20:], "ENDIF"]
    return ["\n".join(c)]


MAXSP = dict(AK=23, BC=15, BM=18, CA=50, CI=19, CR=38, CS=96, EC=32, EM=19, IE=23, KT=11, LS=68, NC=12, NE=108, OC=50, ON=72, OP=39, PN=39, SN=90, SO=33, TT=18, UT=24, WC=39, WS=43)


def fitted(cards, variant):
    """A block with the records that this variant reads: one value for each species, six proportions behind MISTHMOD, five classes behind DMCRTHRD. With fewer FVS reads the next cards as numbers and stops."""
    out = []
    for l in cards.split("\n"):
        t = l.split()
        if len(t) >= 11 and all(re.fullmatch(r"-?[\d.]+", x) for x in t): l = " ".join((t * 10)[:MAXSP[variant]])
        out.append(re.sub(r"^(SVIMAGES +)1\.0", r"\g<1>4.0", l))             # one picture of a fire: see the patch fvs-90
        if l[:8] == "MISTHMOD": out.append("      1.00      0.98      0.97      0.85      0.80      0.52")
        if l[:8] == "DMCRTHRD" and variant == "BC": out += [f"{a:10d}{b:10d}{c:10d}" for a, b, c in ((0, 0, 1), (0, 1, 1), (1, 1, 1), (1, 1, 2), (1, 2, 2))]
    return "\n".join(out)


def fields():
    """{keyword: {field: name}} of data/keyword_parameters.csv; field 1 is "date" where the card has one."""
    out = collections.defaultdict(dict)
    for r in csv.DictReader(open(DATA + "/keyword_parameters.csv")):
        n = r["name"]; out[r["keyword"]].setdefault(int(r["field"]), "date" if n == "year" else n)
        if n == "date": out[r["keyword"]][int(r["field"])] = "date"
    return {k: v for k, v in out.items() if k not in KEEP}


KEEP = set("NUMCYCLE TIMEINT CYCLEAT INVYEAR STDINFO OPEN CLOSE ADDFILE PLOTINFO SPGROUP TREEFMT DESIGN CUTEFF RANNSEED ADDTREES OUTPUT MAXYEARS MISTHMOD DMCRTHRD SVIMAGES SVS".split())   # their values decide how the next cards or files are read, or have a draw of their own
WRAPPERS = {"FMIN", "ESTAB", "MISTOE", "END"}


def varied(cards, variant, year, cyc, rnd, codes):
    """The block with other values: numbers around those of the block, blank fields, species by number, code or group, dates before, at and after the first and the last cycle; the values of an activity as
    PARMS( ), or the activity on a condition. Where FVS then refuses a card, FVSjl has to refuse it as well.
    The values are constants. A variable of the stand must not stand on MXDENMLT or CRNMULT in the first cycle: FVS has 0 there (docs/FVS_SOURCE_BUGS.md, base/fvs.f:207)."""
    out = []; spec = fields.table; group = None; last = year + 10 * cyc; L = cards.split("\n"); names = [l[:8].strip() for l in L if re.match(r"[A-Z]", l)]
    for l in L:
        k = l[:10].strip(); f = l[10:80]; t = [f[i:i + 10] for i in range(0, 70, 10)]
        if k not in spec or l[10:] != f or not all(re.fullmatch(r" *-?[\d.]* *", x) for x in t): out.append(l); continue
        date = spec[k].get(1) == "date"
        for n, name in spec[k].items():
            if n > 7 or name in ("unit", "dsn", "debug") or (k, n) == ("RRINIT", 1) or rnd.random() > .4: continue      # RRINIT 1: 1 announces records with the centers
            v = t[n - 1].strip(); x = float(v) if re.fullmatch(r"-?(\d+\.?\d*|\.\d+)", v) else None
            if k == "RRINIT" and n == 7: new = rnd.choice([None, 1, 2, 3, 4])               # the disease type, an index: another number reads outside the arrays of FVS
            elif name == "date": new = rnd.choice([year - 5, year, year + 1, year + 7, (year + last) // 2, last, last + 10, 0, 1, 2, cyc, cyc + 1, None])
            elif name == "species":
                new = rnd.choice([0, None, "ALL", rnd.randint(1, MAXSP[variant]), rnd.randint(1, MAXSP[variant]), rnd.choice(codes), rnd.choice(codes), "GRPX"])
                if new == "GRPX": group = " ".join(rnd.sample(codes, 3))
            elif re.search(r"_min$|_lo$", name): new = rnd.choice([None, 0, 1, 5, 10, x])
            elif re.search(r"_max$|_hi$", name): new = rnd.choice([None, 0, 6, 15, 999, x])
            elif re.search(r"units|method|type|flag|print|headings|scenario|direction|class$", name): new = rnd.choice([None, 0, 1, 2, x])
            elif re.search(r"mult|prob|prop|eff|value|scale", name): new = rnd.choice([None, 0, .1, .5, .85, 1, 1.3, 2, x])
            else: new = rnd.choice([None, 0, 1, x and x * .5, x and x * .9, x and x * 1.5, x and x * 3])
            t[n - 1] = " " * 10 if new is None else f"{new:>10}" if isinstance(new, str) else f"{new:10.0f}" if float(new).is_integer() else f"{new:10.3f}"
        l = (f"{k:<10}" + "".join(t)).rstrip()
        if date and rnd.random() < .12 and re.search(r"\d", "".join(t[1:])):          # values as expressions; all of them, since OPGET leaves missing ones unset
            last_n = max([i for i, x in enumerate(t) if x.strip()] + [n - 1 for n in spec[k] if n <= 7]); v = [x.strip() or "0" for x in t[1:last_n + 1]]
            ok = all(float(v[n - 2]) <= MAXSP[variant] for n, name in spec[k].items() if name == "species" and n - 2 < len(v) and re.fullmatch(r"-?[\d.]+", v[n - 2]))      # FVS checks a species number on the card, not in PARMS( )
            if ok and all(re.fullmatch(r"-?[\d.]+", x) for x in v): l = f"{k:<10}{t[0]}  PARMS({', '.join(v)})"
        out.append(l)
    if group: out[:0] = ["SPGROUP   GRPX", group]
    if names and rnd.random() < .12 and all(k in WRAPPERS or spec.get(k, {}).get(1) == "date" for k in names) and set(names) - WRAPPERS and not group:
        c = rnd.choice(["BBA GT 60", "CYCLE EQ 2", "YEAR GE %d" % (year + 15), "BTPA GT 200 AND CYCLE LE 4", "MOD(CYCLE,2) EQ 0"])
        out = ["IF", c, "THEN"] + [l[:10] + f"{rnd.choice([0, 0, 3, 10]):10d}" + l[20:] if l[:10].strip() not in WRAPPERS else l for l in out] + ["ENDIF"]
    return "\n".join(out)


def add_trees(cn, year, cyc, variant, rnd):
    """ADDTREES with a program that answers with a planting: (the cards, the program). FVS gives it the name of its question file."""
    y = year + rnd.choice([0, 5, 10, 20]); a = [430, y + rnd.randint(1, 9), 6, rnd.randint(1, MAXSP[variant]), rnd.choice([50, 200, 400]), rnd.choice([60, 100]), rnd.randint(1, 3), rnd.choice([0, 1, 3]), 0]
    return f"ESTAB     {y:10d}\nADDTREES  {y:10d}{rnd.choice([0, 1, 5]):10d}{1:10d}\nsh add.sh\nEND", f"printf '%s\\n' '         1' '{cn}' '{''.join(f'{v:10d}' for v in a)}' 'End' > \"${{1%.es1}}.es2\"\n"


def cards_with_values(cn, year, variant, rnd):
    """Keywords whose values are records of their own: calibration factors for each species, and the climate table of the stand."""
    n = MAXSP[variant]; k = rnd.random()
    if k < .6:
        w = rnd.choice(["READCORD", "READCORH", "READCORR"]); v = [f"{rnd.uniform(.7, 1.3):10.2f}" for _ in range(n)]
        return "\n".join([w] + ["".join(v[i:i + 8]) for i in range(0, n, 8)])
    c = json.load(open(HERE + "/climate.json")); names = c["header"].split(",")[3:]; rows = []
    for y, row in zip((1990, 2100), c["rows"]):
        v = [float(x) for x in row.split(",")]; f = rnd.uniform(.9, 1.1)
        rows.append(f"{cn},CGCM3_A2,{y}," + ",".join(f"{min(1, x * f) if names[i].isupper() else x * f:.4g}" for i, x in enumerate(v)))
    more = [card("GROWMULT", 1, 0, rnd.choice([.8, 1.1]))] if rnd.random() < .5 else []
    return "\n".join(["CLIMATE"] + more + ["CLIMDATA", "CGCM3_A2", "*", c["header"]] + rows + ["-999", "END"])


def loose(variant, year, rnd):
    """Cards that no test of the project has inside a scenario of its own, each with a small chance."""
    n = MAXSP[variant]; f = []; sp = lambda: rnd.choice([0, rnd.randint(1, n)])
    if rnd.random() < .10: f.append("FIAVBC")
    if rnd.random() < .04: f.append(card("SITECODE", sp(), rnd.choice([30, 55, 80, 110]), rnd.choice([0, 1])))
    if rnd.random() < .03: f.append(card("DESIGN", rnd.choice([None, 20, 40, -10]), rnd.choice([None, 100, 300]), rnd.choice([None, 5]), None, None, None, rnd.choice([None, .8])))
    if rnd.random() < .02: f += [card(rnd.choice(["CFVOLEQU", "BFVOLEQU"]), sp(), rnd.randint(1, 10)), "%10.2f%10.4f%10.1f%10.1f%10.1f%10.1f%10.1f" % (rnd.uniform(-2, 2), rnd.uniform(.001, .003), 0, 0, 0, 0, 0), "%10.2f%10.4f%10.1f%10.1f%10.1f%10.1f%10.1f" % (rnd.uniform(-2, 2), rnd.uniform(.001, .003), 0, 0, 0, 0, rnd.choice([0, 6, 9]))]
    if rnd.random() < .02: f.append(card("CCADJ", year if rnd.random() < .5 else 0, rnd.choice([0, .33, .7, 1])))
    if rnd.random() < .02: f.append(rnd.choice(["REUSCORD", "REUSCORH", "REUSCORR"]))
    if rnd.random() < .02: f.append("CHEAPO")
    if rnd.random() < .01: f.append("NOSUM")
    if variant == "AK" and rnd.random() < .1: f.append(card("PRMFROST", rnd.choice([0, year + 10]), rnd.choice([0, 1])))
    return f


def exported(variant, folder, cns):
    """The stands as keyword and tree files: {CN: (key, tre)}."""
    if not cns: return {}
    d = folder + "/export"; shutil.rmtree(d, ignore_errors=True); os.makedirs(d); open(d + "/cns.txt", "w").write("\n".join(cns) + "\n")
    p = subprocess.run(["julia", "--startup-file=no", f"--project={ROOT}", ROOT + "/bin/fvsjl-fia-export.jl", folder + "/stands.db", "@" + d + "/cns.txt", d, "--variant", variant], capture_output=True, text=True)
    out = {cn: tuple(open(f"{d}/{cn}.{e}").read() for e in ("key", "tre")) for cn in cns if os.path.exists(f"{d}/{cn}.key") and os.path.exists(f"{d}/{cn}.tre")}
    if len(out) < len(cns): print(variant, "not exported:", len(cns) - len(out), p.stderr[-300:])
    if not out: raise SystemExit(f"{variant}: no stand could be exported")                 # Julia does not run here: these cases must not quietly read the database instead
    shutil.rmtree(d); return out


def choose_stands(con, variant, n, rnd):
    """n stands, spread over number of trees and over national forest."""
    cns = [r[0] for r in con.execute("SELECT STAND_CN FROM FVS_STANDINIT_COND WHERE VARIANT = ? ORDER BY STAND_CN", (NEIGHBOUR.get(variant, variant),))]
    group = collections.defaultdict(list)
    for cn in rnd.sample(cns, min(len(cns), 25 * n)):
        t = con.execute("SELECT count(*) FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0]
        y, loc = con.execute("SELECT INV_YEAR, LOCATION FROM FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()
        group[(0 if t == 0 else 1 if t < 6 else 2 if t < 20 else 3 if t < 50 else 4 if t < 120 else 5)].append((cn, int(y or 2000), t, loc))
    out, weight = [], {0: 1, 1: 2, 2: 4, 3: 6, 4: 4, 5: 2}
    while len(out) < n:
        g = rnd.choices(list(group), [weight[k] for k in group])[0]; seen = collections.Counter(s[3] for s in out)
        cand = rnd.sample(group[g], min(4, len(group[g]))); s = min(cand, key=lambda x: seen[x[3]]); group[g].remove(s); out.append(s)
        if not group[g]: del group[g]
    return out


def varied_data(db, cn, variant, rnd):
    """Tree and stand data that the inventory does not have: damage codes of FVS, stands with dead or small trees only, missing measurements, and the columns that are always empty."""
    q = lambda sql, *a: db.execute(sql.replace("TREES", "FVS_TREEINIT_COND").replace("STAND ", "FVS_STANDINIT_COND "), a); ids = [r[0] for r in q("SELECT rowid FROM TREES WHERE STAND_CN = ? ORDER BY rowid", cn)]; done = []
    some = lambda p: [i for i in ids if rnd.random() < p]
    def tree(name, p, f):
        done.append(name)
        for i in some(p): c = f(); q(f"UPDATE TREES SET {', '.join(k + ' = ?' for k in c)} WHERE rowid = ?", *c.values(), i)
    def site(name, c): done.append(name); q(f"UPDATE STAND SET {', '.join(k + ' = ?' for k in c)} WHERE STAND_CN = ?", *c.values(), cn)
    r = rnd.randint
    if rnd.random() < .5: tree("mistletoe", rnd.choice([.1, .3, .8]), lambda: dict(DAMAGE1=rnd.choice([30, 30, 31, 32, 33, 34]), SEVERITY1=r(1, 6)))
    if rnd.random() < .3: tree("damage", rnd.choice([.1, .4]), lambda: dict(DAMAGE2=rnd.choice([1, 2, 3, 4, 5, 10, 25, 26, 27, 36, 55, 60, 61, 62, 63, 64, 65, 96, 97]), SEVERITY2=r(1, 4)))
    k = rnd.random()
    if k < .08: tree("dead only", 1.1, lambda: dict(HISTORY=r(6, 9)))
    elif k < .16: tree("small trees", 1.1, lambda: dict(DIAMETER=round(rnd.uniform(.1, 2.9), 1), HT=None if rnd.random() < .5 else r(2, 20), HTTOPK=None, DG=None, HTG=None))
    elif k < .3: tree("dead", rnd.choice([.1, .5]), lambda: dict(HISTORY=r(6, 9)))
    if rnd.random() < .3: tree("no heights", rnd.choice([.3, .8, 1.1]), lambda: dict(HT=None))
    if rnd.random() < .3: tree("no crowns", rnd.choice([.3, .8, 1.1]), lambda: dict(CRRATIO=None))
    if rnd.random() < .15: tree("top kill", .2, lambda: dict(HTTOPK=r(5, 60)))
    if rnd.random() < .2: tree("defect", .4, lambda: dict(DEFECT_CUBIC=r(0, 99), DEFECT_BOARD=r(0, 99)))
    if rnd.random() < .2: tree("tree value", .5, lambda: dict(TREEVALUE=r(0, 9), PRESCRIPTION=r(0, 3)))
    if rnd.random() < .1: tree("plot data", 1.1, lambda: dict(SLOPE=r(0, 90), ASPECT=r(0, 360), TOPOCODE=r(1, 5), SITEPREP=r(1, 4)))
    if rnd.random() < .2: site("site", dict(SITE_SPECIES=rnd.choice([None, *[str(x[0]) for x in q("SELECT DISTINCT SPECIES FROM TREES WHERE STAND_CN = ? AND SPECIES IS NOT NULL ORDER BY 1", cn)]]), SITE_INDEX=r(20, 130)))
    if rnd.random() < .15: site("maximum density", rnd.choice([dict(MAX_BA=r(80, 400)), dict(MAX_SDI=r(150, 900))]))
    if rnd.random() < .1: site("fuel model", dict(FUEL_MODEL=r(1, 13)))
    if rnd.random() < .1: site("fuels", dict(FUEL_0_1=rnd.uniform(0, 4), FUEL_1_3_H=rnd.uniform(0, 5), FUEL_3_6_H=rnd.uniform(0, 9), FUEL_6_12_S=rnd.uniform(0, 9), FUEL_LITTER=rnd.uniform(0, 3)))
    if rnd.random() < .15: site("sample", dict(NONSTK_PLOTS=r(0, max(0, min(2, int(q("SELECT NUM_PLOTS FROM STAND WHERE STAND_CN = ?", cn).fetchone()[0] or 1) - 1))), SAM_WT=r(1, 900), STK_PCNT=r(20, 100)))
    if rnd.random() < .1: site("missing", {c: None for c in rnd.sample(["AGE", "SLOPE", "ASPECT", "ELEVFT", "LATITUDE", "LONGITUDE", "PV_CODE", "PV_FIA_HABTYPCD1", "LOCATION", "ECOREGION"], r(1, 4))})
    return done


# BC and ON read the database, the tree records and the cards in metric units (metric/vdbsqlite/dbsstandin.f, metric/base/intree.f): the inventory's columns, with the factor of each.
METRIC = dict(FVS_STANDINIT_COND=dict(SITE_INDEX=.3048, INV_PLOT_SIZE=2.4710538, MAX_SDI=2.4710538, BRK_DBH=2.54, MAX_BA=.2295684, BASAL_AREA_FACTOR=.2295684),
              FVS_TREEINIT_COND=dict(DIAMETER=2.54, DBH=2.54, DG=2.54, HT=.3048, HTG=.3048, HTTOPK=.3048, HTBOLE=.3048, HTSAW=.3048, HT_TO_CROWN_BASE=.3048))


def to_metric(db):
    """The stands and trees of the inventory in metric units. A break diameter of 999 is no diameter; a negative basal area factor is a number of plots per acre; ELEVFT is in feet in every variant.
    Trees have 0.1 cm and 0.1 m, as in an inventory: with the exact values a seedling of 0.1 inch never met the limit of 4.5 feet of a height curve (BC, January 2027)."""
    for t, f in METRIC.items():
        have = {r[1].upper() for r in db.execute(f"PRAGMA table_info({t})")}; digits = 1 if t == "FVS_TREEINIT_COND" else 4
        if digits == 4: f = {**f, **{c: 2.2417 for c in have if c.startswith("FUEL_") and c != "FUEL_MODEL"}}
        for c, x in f.items():
            if c not in have: continue
            v = f"CASE WHEN {c} < 0 THEN {c} * 2.4710538 ELSE {c} * {x} END" if c == "BASAL_AREA_FACTOR" else f"{c} * {x}"
            db.execute(f"UPDATE {t} SET {c} = round({v}, {digits}) WHERE {c} IS NOT NULL" + (" AND CAST(BRK_DBH AS REAL) != 999" if c == "BRK_DBH" else ""))
        import edges
        for c in have & set(edges.METRIC): db.execute(f"ALTER TABLE {t} RENAME COLUMN {c} TO {edges.METRIC[c]}")      # the fuel classes


def make(variant, n, folder, seed, must=False, edge=False):
    rnd = random.Random(f"{variant}-{seed}"); lib = json.load(open(HERE + "/blocks.json")); con = sqlite3.connect(f"file:{FIADB}?mode=ro", uri=True)
    named = json.load(open(HERE + "/must.json")).get(variant, []) if must else []
    stands = [(cn, int(y or 2000), con.execute("SELECT count(*) FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0], loc) for cn in named
              for y, loc in con.execute("SELECT INV_YEAR, LOCATION FROM FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,))]
    stands += [s for s in choose_stands(con, variant, n, rnd) if s[0] not in named]
    acc = json.load(open(HERE + "/accepts.json")) if os.path.exists(HERE + "/accepts.json") else {}
    state = [("own" if variant in b["variants"] else "other") if variant in a["accepts"] else "crash" if variant in a["crashes"] else "refused" for b in lib for a in [acc.get(b["cards"], dict(accepts=[variant], crashes=[]))]]
    group = {k: [b for b, t in zip(lib, state) if t == k and not (k in ("refused", "crash") and INSECT.search(b["cards"]))] for k in ("own", "other", "refused", "crash")}
    group = {k: [b for b in v if not re.search(r"^BMIN\b", b["cards"], re.M)] for k, v in group.items()}        # the FVS programs are built without the beetle model of the landscape program and stop at its cards
    insects = [b for b in lib if INSECT.search(b["cards"]) and not re.search(r"^BMIN\b", b["cards"], re.M)]
    used, kw = collections.Counter(), collections.Counter(); fields.table = fields()
    import edges
    corner = [] if not edge else [e for ends in (False, True) for e in edges.field_edges(group["own"] + group["other"], ends) if not INSECT.search(e[4]["cards"])]
    codes = [r["code_alpha"] for r in csv.DictReader(open(f"{DATA}/{FOLDER[variant]}/species_coefficients.csv")) if re.fullmatch(r"[A-Z0-9]{2}", r["code_alpha"].strip())]

    def pick(insect=False):
        pool = insects if insect else group[rnd.choices(["own", "other", "refused", "crash"], [40, 58, 1.5, .5])[0]] or group["other"]
        c = rnd.sample(pool, min(12, len(pool)))
        return min(c, key=lambda b: (min(kw[k] for k in b["keywords"]), used[b["cards"]]))

    os.makedirs(folder, exist_ok=True); path = folder + "/stands.db"
    if os.path.exists(path): os.remove(path)
    out = sqlite3.connect(path)
    for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"):
        out.execute(con.execute("SELECT sql FROM sqlite_master WHERE name = ?", (t,)).fetchone()[0])
        for cn, *_ in stands:
            rows = con.execute(f"SELECT * FROM {t} WHERE STAND_CN = ? ORDER BY rowid", (cn,)).fetchall()
            if rows: out.executemany(f"INSERT INTO {t} VALUES ({','.join('?' * len(rows[0]))})", rows)
        out.execute(f"CREATE INDEX i_{t} ON {t}(STAND_CN)")
    data = {s[0]: varied_data(out, s[0], variant, rnd) for s in stands if s[0] not in named and s[2] and rnd.random() < float(os.environ.get("SWEEP_VARIED", ".3"))}
    for cn, y, n, _ in stands:                                                  # one column of the stand or of a third of its trees at 0, empty, at its lowest or at its highest value
        if not edge or cn in named or not n or rnd.random() >= .1: continue
        tab, c, v = rnd.choice(edges.data_edges(variant)); T = f"FVS_{tab}INIT_COND"
        if c in ("INV_YEAR", "STAND_ID"): continue
        if c not in {q[1].upper() for q in out.execute(f"PRAGMA table_info({T})")}: out.execute(f"ALTER TABLE {T} ADD COLUMN {c} REAL")
        ids = [q[0] for q in out.execute(f"SELECT rowid FROM {T} WHERE STAND_CN = ? ORDER BY rowid", (cn,))]
        out.executemany(f"UPDATE {T} SET {c} = ? WHERE rowid = ?", [(v, i) for i in (ids if tab == "STAND" else ids[::3])]); data[cn] = [*data.get(cn, []), f"{c}={v}"]
    if variant in ("BC", "ON"): to_metric(out)
    out.commit(); out.close()
    form = {s[0]: rnd.choices(list(FORMS), FORMS.values())[0] for s in stands}
    files = exported(variant, folder, [cn for cn in form if form[cn] == "files"])

    def stand(cn, year, form, cyc, level, insect=False):
        """The cards of one stand up to PROCESS, its blocks, and other files that they need."""
        b = [pick() for _ in range(rnd.choice([0, 1, 1, 2, 2, 3, 3, 4, 5]))] + [pick(True) for _ in range(rnd.choice([1, 1, 2, 3]) if insect else 0)]; f = [card("NUMCYCLE", cyc)]; r = rnd.random(); more = {}
        if r < .25: f.append(card("TIMEINT", 0, 5))
        elif r < .35: f += [card("TIMEINT", c, rnd.choice([1, 2, 5, 7, 10, 20])) for c in range(1, min(cyc, 6) + 1)]
        elif r < .45: f.append(card("CYCLEAT", year + rnd.randint(2, 40)))
        if rnd.random() < .15: f.append("NOTRIPLE")
        if rnd.random() < .35: f.append("NOAUTOES")
        if rnd.random() < .15: f.append(card("RANNSEED", rnd.randrange(1, 99999, 2)))
        for x in b:
            used[x["cards"]] += 1; kw.update(x["keywords"]); c = move_years(fitted(re.sub(r"(?m)^PROCESS *\n?", "", x["cards"]) if form == "stopped" else x["cards"], variant), year - (x["year"] or 1990))
            f.append(varied(c, variant, year, cyc, rnd, codes) if rnd.random() < .5 else c)
        if rnd.random() < .02: c, more["add.sh"] = add_trees(cn, year, cyc, variant, rnd); f.append(c)
        if rnd.random() < .06: f.append(cards_with_values(cn, year, variant, rnd))
        if edge and rnd.random() < .15: e = rnd.choice(corner); f.append(edges.edge_cards(e, variant, year)[1]); b = b + [e[4]]                   # a card with one field at 0, blank, low or high
        f += loose(variant, year, rnd); biomass = "FIAVBC" in f
        if cyc <= 2 and not insect and rnd.random() < .1: f.insert(0, "DEBUG")
        if rnd.random() < .3: f += treatment(year, rnd)
        if form == "added" and len(f) > 1:                                    # the cards after NUMCYCLE come from a file of their own
            n = 1 + (f[0] == "DEBUG"); more["added.kcp"] = "\n".join(f[n:]) + "\n"; f = [*f[:n], card("OPEN", 31), "added.kcp", card("ADDFILE", 31), card("CLOSE", 31)]
        if level != "sum": f += [x for x in [y for y in REPORTS if variant != "ON" or not y.startswith("ECON")] + ([] if variant in ("SN", "NE", "CS", "LS", "ON") else ["MISTOE\nMISTPRT\nEND"]) if level == "all" or rnd.random() < .3]
        if level == "all": f.append("\n".join(["DATABASE"] + [t if rnd.random() < .8 else card(t, 2) for t in TABLES + (BIOMASS if biomass else [])] + ["END"]))
        if form == "files":
            key, more["s.tre"] = files[cn]; head = key.split("\n"); k = next(n for n, l in enumerate(head) if l.startswith("TREEFMT") or l.startswith("TREEDATA") or l.startswith("NOTREES"))
            head = [l for l in head[:k] if not re.match(r"NUMCYCLE|ECHOSUM", l)] + ["DATABASE\nDSNOUT\nout.db\nEND"] + f + ["ECHOSUM"] + [l for l in head[k:] if not re.match(r"NUMCYCLE|ECHOSUM|PROCESS|STOP", l) and l]
            return head, b, more
        return ["STDIDENT", cn, DATABASE] + f + ["ECHOSUM"], b, more

    with open(folder + "/cases.jsonl", "w") as h:
        for i, (cn, year, trees, loc) in enumerate(stands):
            level = rnd.choices(["sum", "out", "all"], [3, 3, 4])[0]; cyc = rnd.choice([1, 2, 3, 5, 5, 8, 10, 10, 10, 15, 20, 40]); fo = form[cn]
            if fo == "files" and cn not in files: fo = "database"
            insect = fo != "stopped" and rnd.random() < .12                     # the restart file of FVS does not hold the data of the insect models
            cards, b, more = stand(cn, year, fo, cyc, level, insect); key = cards + ["PROCESS"]; case = dict(id=f"{variant}-{seed}-{i}", variant=variant, stand=cn, form=fo, trees=trees, year=year, level=level)
            if fo == "several":
                for cn2, y2, *_ in rnd.sample(stands, min(len(stands), rnd.choice([1, 1, 2, 3]))):
                    c2, b2, _ = stand(cn2, y2, "several", rnd.choice([1, 3, 5, 10]), level); key += c2 + ["PROCESS"]; b = b + b2
            if fo == "files" and rnd.random() < .3:                              # the same trees again, with other cards
                c2, b2, m2 = stand(cn, year, "files", rnd.choice([1, 3, 5, 10]), level); key += [card("REWIND", 2)] + c2 + ["PROCESS"]; b = b + b2; more.update(m2)
            if insect: case["insects"] = True
            if cn in data: case["data"] = data[cn]
            if fo == "stopped": case["stop"] = [rnd.randint(1, 7), rnd.choice([-1, 0]) if rnd.random() < .1 else year + rnd.choice([0, 1, 5, 10, 10, 20, 20, 30])]
            if more: case["files"] = more
            json.dump(dict(case, blocks=[x["source"] for x in b], keywords=sorted({k for x in b for k in x["keywords"]}), key="\n".join(key + ["STOP", ""])), h); h.write("\n")
    return stands, kw


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("variant"); a.add_argument("n", type=int); a.add_argument("folder"); a.add_argument("--seed", type=int, default=1)
    a.add_argument("--must", action="store_true", help="first the stands of must.json, which earlier work named"); a.add_argument("--edges", action="store_true", help="also fields and columns at 0, blank, low or high, as in the trial"); a = a.parse_args()
    stands, kw = make(a.variant.upper(), a.n, a.folder, a.seed, a.must, a.edges)
    print(a.variant, len(stands), "cases;", len(kw), "keywords in the blocks; trees", sorted(s[2] for s in stands)[::max(1, len(stands) // 10)])
