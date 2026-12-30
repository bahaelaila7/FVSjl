#!/usr/bin/env python3
"""cases.py: makes the cases of the final sweep (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/cases.py <VARIANT> <number of cases> <folder> [--seed N]

writes <folder>/stands.db (the chosen FIA stands with their trees) and <folder>/cases.jsonl, one case a line: id, stand, output level, blocks, keyword file. The same arguments give the
same cases. The inventory database is opened read-only (FIADB, or /workspace/fia_restore/FIADB_FVS.db).
"""
import argparse, collections, json, os, random, re, shutil, sqlite3, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.environ.get("FVSJL_ROOT", os.path.abspath(HERE + "/../../.."))
FIADB = os.environ.get("FIADB", "/workspace/fia_restore/FIADB_FVS.db")
NEIGHBOUR = dict(KT="IE", BC="IE", OC="CA", OP="PN", ON="LS")                  # variants without FIA stands of their own
TABLES = "SUMMARY COMPUTDB TREELIDB CUTLIDB ATRTLIDB CARBREDB FUELREDB FUELSOUT BURNREDB MORTREDB SNAGSUDB SNAGOUDB STRCLSDB POTFIRDB DWDVLDB DWDCVDB CALBSTDB INVSTATS REGREPTS CLIMREDB MISRPTS ECONRPTS RDSUM RDDETAIL RDBBMORT".split()
BIOMASS = ["VBCSUMDB", "VBCTRLDB", "VBCCUTDB", "VBCATRDB"]      # with the FIAVBC card
REPORTS = ["TREELIST         0.0", "CUTLIST          0.0", "ATRTLIST         0.0", "STRCLASS         1.0", "CALBSTAT", "SVS              0.0", "STATS",
           "FMIN\nPOTFIRE\nFUELOUT\nFUELREPT\nCARBREPT\nCARBCUT\nSNAGSUM\nSNAGOUT\nMORTREPT\nBURNREPT\nDWDVLOUT\nDWDCVOUT\nCANFPROF\nEND", "ECON\nEND"]

DATABASE = "DATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND"


INSECT = re.compile(r"^(DFB|MPB|DFTM|WSBW|BRUST|BMIN)\b", re.M)      # FVSjl has these models also where the FVS programs were built without them: nothing to compare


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
    if rnd.random() < .02: f.append(card(rnd.choice(["CFVOLEQU", "BFVOLEQU"]), sp(), rnd.randint(1, 10)))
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


def make(variant, n, folder, seed, must=False):
    rnd = random.Random(f"{variant}-{seed}"); lib = json.load(open(HERE + "/blocks.json")); con = sqlite3.connect(f"file:{FIADB}?mode=ro", uri=True)
    named = json.load(open(HERE + "/must.json")).get(variant, []) if must else []
    stands = [(cn, int(y or 2000), con.execute("SELECT count(*) FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0], loc) for cn in named
              for y, loc in con.execute("SELECT INV_YEAR, LOCATION FROM FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,))]
    stands += [s for s in choose_stands(con, variant, n, rnd) if s[0] not in named]
    acc = json.load(open(HERE + "/accepts.json")) if os.path.exists(HERE + "/accepts.json") else {}
    state = [("own" if variant in b["variants"] else "other") if variant in a["accepts"] else "crash" if variant in a["crashes"] else "refused" for b in lib for a in [acc.get(b["cards"], dict(accepts=[variant], crashes=[]))]]
    group = {k: [b for b, t in zip(lib, state) if t == k and not (k in ("refused", "crash") and INSECT.search(b["cards"]))] for k in ("own", "other", "refused", "crash")}
    group = {k: [b for b in v if not re.search(r"^BMIN\b", b["cards"], re.M)] for k, v in group.items()}        # the FVS programs are built without the beetle model of the landscape program and stop at its cards
    used, kw = collections.Counter(), collections.Counter()

    def pick():
        pool = group[rnd.choices(["own", "other", "refused", "crash"], [40, 58, 1.5, .5])[0]] or group["other"]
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
    out.commit(); out.close()
    form = {s[0]: rnd.choices(list(FORMS), FORMS.values())[0] for s in stands}
    files = exported(variant, folder, [cn for cn in form if form[cn] == "files"])

    def stand(cn, year, form, cyc, level):
        """The cards of one stand up to PROCESS, its blocks, and other files that they need."""
        b = [pick() for _ in range(rnd.choice([0, 1, 1, 2, 2, 3, 3, 4, 5]))]; f = [card("NUMCYCLE", cyc)]; r = rnd.random(); more = {}
        if r < .25: f.append(card("TIMEINT", 0, 5))
        elif r < .35: f += [card("TIMEINT", c, rnd.choice([1, 2, 5, 7, 10, 20])) for c in range(1, min(cyc, 6) + 1)]
        elif r < .45: f.append(card("CYCLEAT", year + rnd.randint(2, 40)))
        if rnd.random() < .15: f.append("NOTRIPLE")
        if rnd.random() < .35: f.append("NOAUTOES")
        if rnd.random() < .15: f.append(card("RANNSEED", rnd.randrange(1, 99999, 2)))
        for x in b:
            used[x["cards"]] += 1; kw.update(x["keywords"]); f.append(move_years(fitted(re.sub(r"(?m)^PROCESS *\n?", "", x["cards"]) if form == "stopped" else x["cards"], variant), year - (x["year"] or 1990)))
        if rnd.random() < .06: f.append(cards_with_values(cn, year, variant, rnd))
        f += loose(variant, year, rnd); biomass = "FIAVBC" in f
        if cyc <= 2 and rnd.random() < .1: f.insert(0, "DEBUG")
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
            cards, b, more = stand(cn, year, fo, cyc, level); key = cards + ["PROCESS"]; case = dict(id=f"{variant}-{seed}-{i}", variant=variant, stand=cn, form=fo, trees=trees, year=year, level=level)
            if fo == "several":
                for cn2, y2, *_ in rnd.sample(stands, min(len(stands), rnd.choice([1, 1, 2, 3]))):
                    c2, b2, _ = stand(cn2, y2, "several", rnd.choice([1, 3, 5, 10]), level); key += c2 + ["PROCESS"]; b = b + b2
            if fo == "stopped": case["stop"] = [rnd.randint(1, 7), rnd.choice([-1, 0]) if rnd.random() < .1 else year + rnd.choice([0, 1, 5, 10, 10, 20, 20, 30])]
            if more: case["files"] = more
            json.dump(dict(case, blocks=[x["source"] for x in b], keywords=sorted({k for x in b for k in x["keywords"]}), key="\n".join(key + ["STOP", ""])), h); h.write("\n")
    return stands, kw


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("variant"); a.add_argument("n", type=int); a.add_argument("folder"); a.add_argument("--seed", type=int, default=1)
    a.add_argument("--must", action="store_true", help="first the stands of must.json, which earlier work named"); a = a.parse_args()
    stands, kw = make(a.variant.upper(), a.n, a.folder, a.seed, a.must)
    print(a.variant, len(stands), "cases;", len(kw), "keywords in the blocks; trees", sorted(s[2] for s in stands)[::max(1, len(stands) // 10)])
