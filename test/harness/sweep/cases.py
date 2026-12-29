#!/usr/bin/env python3
"""cases.py: makes the cases of the final sweep (docs/testing/FINAL_SWEEP.md).

  python3 test/harness/sweep/cases.py <VARIANT> <number of cases> <folder> [--seed N]

writes <folder>/stands.db (the chosen FIA stands with their trees) and <folder>/cases.jsonl, one case a line: id, stand, output level, blocks, keyword file. The same arguments give the
same cases. The inventory database is opened read-only (FIADB, or /workspace/fia_restore/FIADB_FVS.db).
"""
import argparse, collections, json, os, random, re, sqlite3

HERE = os.path.dirname(os.path.abspath(__file__))
FIADB = os.environ.get("FIADB", "/workspace/fia_restore/FIADB_FVS.db")
NEIGHBOUR = dict(KT="IE", BC="IE", OC="CA", OP="PN", ON="LS")                  # variants without FIA stands of their own
TABLES = "SUMMARY COMPUTDB TREELIDB CUTLIDB ATRTLIDB CARBREDB FUELREDB FUELSOUT BURNREDB MORTREDB SNAGSUDB SNAGOUDB STRCLSDB POTFIRDB DWDVLDB DWDCVDB CALBSTDB INVSTATS REGREPTS CLIMREDB MISRPTS ECONRPTS RDSUM RDDETAIL RDBBMORT".split()
REPORTS = ["TREELIST         0.0", "CUTLIST          0.0", "ATRTLIST         0.0", "STRCLASS         1.0", "CALBSTAT", "SVS              0.0", "STATS",
           "FMIN\nPOTFIRE\nFUELOUT\nFUELREPT\nCARBREPT\nCARBCUT\nSNAGSUM\nSNAGOUT\nMORTREPT\nBURNREPT\nDWDVLOUT\nDWDCVOUT\nCANFPROF\nEND", "ECON\nEND"]

DATABASE = "DATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND"


INSECT = re.compile(r"^(DFB|MPB|DFTM|WSBW|BRUST)\b", re.M)      # FVSjl has these models also where the FVS programs were built without them: nothing to compare


def card(k, *f):
    return (f"{k:<10}" + "".join(f"{x:10.1f}" if x is not None else " " * 10 for x in f)).rstrip()


def move_years(cards, d):
    def one(l):
        if re.match(r"[A-Z]", l) and re.fullmatch(r" *(19|20|21)\d\d\.?0* *", l[10:20]): l = l[:10] + f"{float(l[10:20]) + d:10.0f}" + l[20:]
        return re.sub(r"(?i)(\byear\s*(?:eq|ne|ge|gt|le|lt)\s*)((?:19|20|21)\d\d)", lambda m: m[1] + str(int(m[2]) + d), l)
    return "\n".join(one(l) for l in cards.split("\n"))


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


def make(variant, n, folder, seed):
    rnd = random.Random(f"{variant}-{seed}"); lib = json.load(open(HERE + "/blocks.json")); con = sqlite3.connect(f"file:{FIADB}?mode=ro", uri=True)
    stands = choose_stands(con, variant, n, rnd)
    acc = json.load(open(HERE + "/accepts.json")) if os.path.exists(HERE + "/accepts.json") else {}
    state = [("own" if variant in b["variants"] else "other") if variant in a["accepts"] else "crash" if variant in a["crashes"] else "refused" for b in lib for a in [acc.get(b["cards"], dict(accepts=[variant], crashes=[]))]]
    group = {k: [b for b, t in zip(lib, state) if t == k and not (k == "refused" and INSECT.search(b["cards"]))] for k in ("own", "other", "refused", "crash")}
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
    with open(folder + "/cases.jsonl", "w") as h:
        for i, (cn, year, trees, loc) in enumerate(stands):
            level = rnd.choices(["sum", "out", "all"], [3, 3, 4])[0]; cyc = rnd.choice([1, 2, 3, 5, 5, 8, 10, 10, 10, 15, 20, 40]); b = [pick() for _ in range(rnd.choice([0, 1, 1, 2, 2, 3, 3, 4, 5]))]
            f = [card("NUMCYCLE", cyc)]; r = rnd.random()
            if r < .25: f.append(card("TIMEINT", 0, 5))
            elif r < .35: f += [card("TIMEINT", c, rnd.choice([1, 2, 5, 7, 10, 20])) for c in range(1, min(cyc, 6) + 1)]
            elif r < .45: f.append(card("CYCLEAT", year + rnd.randint(2, 40)))
            if rnd.random() < .15: f.append("NOTRIPLE")
            if rnd.random() < .35: f.append("NOAUTOES")
            if rnd.random() < .15: f.append(card("RANNSEED", rnd.randrange(1, 99999, 2)))
            for x in b:
                used[x["cards"]] += 1; kw.update(x["keywords"]); f.append(move_years(x["cards"], year - (x["year"] or 1990)))
            if level != "sum": f += [x for x in [y for y in REPORTS if variant != "ON" or not y.startswith("ECON")] + ([] if variant in ("SN", "NE", "CS", "LS", "ON") else ["MISTOE\nMISTPRT\nEND"]) if level == "all" or rnd.random() < .3]
            if level == "all": f.append("\n".join(["DATABASE"] + [t if rnd.random() < .8 else card(t, 2) for t in TABLES] + ["END"]))
            json.dump(dict(id=f"{variant}-{seed}-{i}", variant=variant, stand=cn, trees=trees, year=year, level=level, blocks=[x["source"] for x in b], keywords=sorted({k for x in b for k in x["keywords"]}),
                           key="\n".join(["STDIDENT", cn, DATABASE] + f + ["ECHOSUM", "PROCESS", "STOP", ""])), h); h.write("\n")
    return stands, kw


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("variant"); a.add_argument("n", type=int); a.add_argument("folder"); a.add_argument("--seed", type=int, default=1); a = a.parse_args()
    stands, kw = make(a.variant.upper(), a.n, a.folder, a.seed)
    print(a.variant, len(stands), "cases;", len(kw), "keywords in the blocks; trees", sorted(s[2] for s in stands)[::max(1, len(stands) // 10)])
