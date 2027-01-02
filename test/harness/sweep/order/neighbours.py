#!/usr/bin/env python3
"""neighbours.py: the stands of KT, BC, OC, OP and ON, which have none of their own in the inventory and use those of their neighbours. Used by compose.py sequence.

    python3 neighbours.py check <folder> <V>      the order of a variant with stands of its own, from the end of its cover part, against order_<V>.tsv of select.jl

choose() takes stands that no other variant has, as long as there are any; neighbours.c has the rules and the distance of select.jl. <folder> has features.db (features.py) and the order_<V>.tsv."""
import array, collections, csv, math, os, random, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
POOL = dict(KT="VARIANT='IE' and STATE=30", BC="VARIANT='IE' and LATITUDE>48", OC="VARIANT in ('CA','NC') and STATE=41", OP="VARIANT in ('PN','WC')", ON="VARIANT='LS' and LATITUDE>46")
GROUPS = [("ON",), ("OP",), ("KT", "BC"), ("OC",)]                                            # variants with a common pool take turns
NUM = [("LATITUDE", 24, 62, 1), ("LONGITUDE", -155, -67, 1), ("ELEVFT", 0, 10000, 1), ("AGE", 0, 250, 1), ("SLOPE", 0, 100, .5), ("SITE_INDEX", 20, 130, .5), ("tpa", 0, 8, 1), ("ba", 0, 300, 1), ("qmd", 0, 24, 1), ("dmax", 0, 48, .5),
       ("live", 0, 5, .5), ("dead", 0, 4, .5), ("spp", 0, 10, .5)]                            # name, low, high, weight: as in select.jl
CAT = [("LOCATION", 1), ("hab", 1), ("ECOREGION", .5), ("lead", 1), ("SITE_SPECIES", .5), ("design", .25), ("missingness", 1), ("damage", .5)]
text = lambda x: "" if x is None else str(x).strip()


def number(x):
    try: return float(x)
    except (TypeError, ValueError): return math.nan


def row(q):
    num = []
    for n, lo, hi, _ in NUM:
        z = number(q[n]); z = math.log1p(z) if n in ("tpa", "live", "dead") else z; num.append(z if math.isnan(z) else min(1., max(0., (z - lo) / (hi - lo))))
    mix = [(p.split(":")[0], float(p.split(":")[1])) for p in text(q["mix"]).split()]; size = sum(q["qmd"] >= x for x in (1, 5, 9, 15))
    lacks = "".join("x" if text(q[c]) else "-" for c in ("AGE", "SLOPE", "ELEVFT", "SITE_INDEX", "PV_REF_CODE", "FUEL_MODEL", "FUEL_LITTER")) + "".join(a for a, c in (("h", "noht"), ("c", "nocr"), ("t", "top"), ("g", "dg")) if q[c] > 0)
    return num, [text(q["LOCATION"]), text(q["PV_CODE"]) or text(q["PV_FIA_HABTYPCD1"]), text(q["ECOREGION"]), f"{mix[0][0]}/{size}" if mix else "none", text(q["SITE_SPECIES"]),
                 "/".join(text(q[c]) for c in ("BASAL_AREA_FACTOR", "INV_PLOT_SIZE", "NUM_PLOTS")), lacks, text(q["damage"])], mix


def run(folder, pools, need, users, given):
    """{variant: [(stand, why, distance, other users at that time)]}. pools: {variant: condition}; need: {variant: how many}; users: {stand: number of variants that have it}; given: {variant: its stands of earlier steps}"""
    f = sqlite3.connect(f"file:{folder}/features.db?mode=ro", uri=True); f.row_factory = sqlite3.Row; V = list(pools); D = {}; inside = []
    for v in V:
        s = set()
        for q in f.execute(f"select * from S where {pools[v]} and live + dead > 0"): D.setdefault(q["STAND_CN"], q); s.add(q["STAND_CN"])
        inside.append(s)
    cn = sorted(D); random.Random(20261231).shuffle(cn); at = {c: i for i, c in enumerate(cn)}; R = [row(D[c]) for c in cn]; tot = collections.Counter(); ids = [{} for _ in CAT]; Z = array.array("i"); M = array.array("f")
    for _, _, m in R:
        for s, w in m: tot[s] += w
    top = {s: k for k, (s, _) in enumerate(sorted(tot.items(), key=lambda x: (-x[1], x[0]))[:23])}
    for c in range(len(CAT)): ids[c] = {x: j for j, x in enumerate(sorted({r[1][c] for r in R}))}
    for _, c, m in R:
        Z.extend(ids[k][x] for k, x in enumerate(c)); w = [0.] * 24
        for s, x in m: w[top.get(s, 23)] += x
        M.extend(w)
    groups = collections.defaultdict(list)                                                     # what has to be there twice: each value of each category, and of the damage codes each single one instead of each combination
    for i, r in enumerate(R):
        for (k, _), x in zip(CAT, r[1]):
            for y in x.split() or [""] if k == "damage" else [x]: groups[k, y].append(i)
    order = sorted(groups, key=lambda g: ([k for k, _ in CAT].index(g[0]), g[1]))
    with tempfile.TemporaryDirectory() as t:
        with open(t + "/in", "wb") as h:
            for x in (array.array("i", [len(cn), len(V)]), array.array("f", [x[3] for x in NUM] + [x[1] for x in CAT]), array.array("f", [x for r in R for x in r[0]]), Z, M, array.array("i", [users.get(c, 0) for c in cn]),
                      array.array("B", [c in s for s in inside for c in cn]), array.array("i", [need[v] for v in V])): x.tofile(h)
            for v in V: g = [at[c] for c in given.get(v, ()) if c in at]; array.array("i", [len(g)] + g).tofile(h)
            array.array("i", [len(order)]).tofile(h)
            for g in order: array.array("i", [len(groups[g])] + groups[g]).tofile(h)
        subprocess.run(["gcc", "-O3", "-o", t + "/neighbours", HERE + "/neighbours.c", "-lm"], check=True); o = subprocess.run([t + "/neighbours", t + "/in"], check=True, capture_output=True, text=True).stdout
    out = {v: [] for v in V}
    for l in o.split("\n")[:-1]:
        v, p, c, u, d = l.split(); p = int(p); c = int(c); out[V[int(v)]].append((cn[p], "far" if c < 0 else "cover:%s=%s" % order[c], float(d), int(u)))
    return out


def bare(folder, v, users):
    """One stand without trees for each forest, habitat and ecoregion of the pool, the commonest combination first; if possible one that no other variant has."""
    f = sqlite3.connect(f"file:{folder}/features.db?mode=ro", uri=True); by = collections.defaultdict(list)
    for s, *k in f.execute(f"select STAND_CN, LOCATION, coalesce(nullif(PV_CODE, ''), PV_FIA_HABTYPCD1, ''), ECOREGION from S where {POOL[v]} and live + dead = 0"): by[tuple(map(text, k))].append(s)
    return [min(l, key=lambda s: (users.get(s, 0), s)) for _, l in sorted(by.items(), key=lambda x: (-len(x[1]), x[0]))]


if __name__ == "__main__" and sys.argv[1:2] == ["check"]:
    d, v = sys.argv[2:4]; l = list(csv.reader(open(f"{d}/order_{v}.tsv"), delimiter="\t")); n = sum(r[2] != "far" for r in l); m = int(sys.argv[4]) if sys.argv[4:] else len(l) - n
    a = [r[1] for r in l[n:n + m]]; o = run(d, {v: f"VARIANT='{v}'"}, {v: m}, {}, {v: [r[1] for r in l[:n]]})[v]; b = [x[0] for x in o if x[1] == "far"]; k = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
    print(v, "far part of", len(a), "stands; new order", len(b), "| the first", k, "are the same | same stands within the first 500 and 1000:", *(len(set(a[:j]) & set(b[:j])) for j in (500, 1000)), "| distances equal:", sum(abs(float(r[3]) - x[2]) < 2e-4 for r, x in zip(l[n:n + m], o)))
