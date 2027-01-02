#!/usr/bin/env python3
"""compose.py: the cases of the final sweep (docs/testing/FINAL_SWEEP.md). The same arguments give the same cases; nothing is run here.

    python3 compose.py <V> <folder> --blocks 1 2 ...      the cases of these blocks: cases.jsonl and stands.db, for sweep.py
    python3 compose.py <V> <folder> --blocks 1 --first 42     the first 42 of them (rehearsal)
    python3 compose.py <V> <folder> --each                one case for each plan, option and recipe, on ordinary stands (before the sweep: are the cards accepted, do the recipes act)
    python3 compose.py sequence <folder> [step]          ten blocks more in sequence.tsv.gz: step 1 blocks 1 to 10 (and design.json), step 2 blocks 11 to 20. <folder> has the files of order/features.py and order/select.jl

Order. sequence.tsv.gz has the stands of each variant in a fixed order, the most different ones first; one in 20 is a stand without trees. Ten cases in a row go to ten different blocks. So each block is a small sweep with the
whole mixture, 1 % of the inventory's 2.1 million stands over all variants; blocks 1 to 10 are the sweep of 10 %. More blocks (11 to 20, ...) take the stands that follow, and nothing in the first ones changes.
Content. The plan of a case depends on its stand, its variant, the how-manieth use of the stand, and VERSION, on nothing else. Of the cases with trees 30 % have an ordinary plan, 30 % one extension, 25 % two or more, 15 % blocks
of the keyword library. An extension is only taken where it can act: the hosts of a disease or insect have to be there. "wants" says what has to be seen in the output of the corrected FVS (evidence.py); only then the case
counts for the extension."""
import copy, argparse, collections, csv, gzip, json, os, random, re, sqlite3, sys
sys.dont_write_bytecode = True; HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import cases as C, evidence as E, plans as P
VERSION = 1
BLOCKS = 10                                                                                # blocks of 1 % in one step of the sweep
KINDS = dict(plan=30, extension=30, several=25, library=15)
FORMS = dict(database=62, several=14, stopped=10, files=8, added=6)
LEVELS = dict(plan=(25, 25, 50), library=(25, 25, 50), extension=(0, 25, 75), several=(0, 25, 75))      # only the summary, the text reports, everything
# How often an extension is taken among the cases with one or more, from the smallest numbers of acting cases (docs/testing/FINAL_SWEEP.md). The first five are plans that are at the same time a recipe.
WEIGHT = dict(prescribed_fire=150, wildfire_salvage=150, fuel_treatment=60, clearcut_plant=120, rotation=80, interplant=100, root_disease=300, root_disease_cut=150, mistletoe=300, climate=300, cover=150, econ_full=200, fertilizer=40, compress=60,
              pictures=40, beetle_df=90, beetle_pine=90, tussock_moth=90, budworm=100, blister_rust=130)
PLAN_WANTS = dict(prescribed_fire="fire", wildfire_salvage="fire", fuel_treatment="cut", clearcut_plant="regeneration", rotation="regeneration", interplant="regeneration")
ONE_OF = [{"root_disease", "root_disease_cut"}, {"clearcut_plant", "rotation", "interplant", "econ_full"}, {"prescribed_fire", "wildfire_salvage", "fuel_treatment"}]      # the same thing twice
YOUNG = {"grow", "precommercial", "local_growth", "prescribed_fire", "wildfire_salvage", "carbon", "storm", "wildlife", "climate", "pictures", "cover", "fertilizer", "interplant"}      # all others need 40 ft2/acre
# Two that change the same values: 8 of 10 cases with several extensions take one of these pairs, so that each is there some 40 times in every variant that has both.
FIRE = ("prescribed_fire", "wildfire_salvage"); REGEN = ("clearcut_plant", "rotation", "interplant"); THIN = ("thin_below", "thin_twice", "shelterwood", "favour_species", "storm", "relative_density", "height_class", "automatic", "selection")
ROOT = ("root_disease", "root_disease_cut"); MIST, CLIM, COVER, ECON, COMPRESS, FERT = ("mistletoe",), ("climate",), ("cover",), ("econ_full",), ("compress",), ("fertilizer",)
INSECT = ("beetle_df", "beetle_pine", "tussock_moth", "budworm")
PAIRS = [(FIRE, ROOT), (FIRE, MIST), (FIRE, CLIM), (FIRE, REGEN), (FIRE, THIN), (FIRE, ECON), (FIRE, COVER), (FIRE, COMPRESS), (ROOT, MIST), (ROOT, THIN), (ROOT, REGEN), (ROOT, CLIM), (MIST, THIN), (CLIM, REGEN), (CLIM, THIN), (COVER, THIN), (FERT, THIN),
         (COMPRESS, THIN), (ECON, CLIM), (ECON, COMPRESS), (INSECT, THIN), (INSECT, FIRE), (INSECT, ROOT)]
BEC = ["CAR-IDFdk3/01", "CAR-IDFdk4/01", "CAR-SBSdw1/01", "CAR-SBSdw2/01", "CAR-SBSmh/01", "CAR-SBPSmk/01", "CAR-ICHmk3/01", "CAR-ESSFwc3/01", "KAM-IDFdk1/01", "KAM-IDFdk2/01", "KAM-IDFdm1/01", "KAM-IDFmw1/01", "KAM-IDFxh1/01",
       "KAM-IDFxh2/01", "KAM-ICHmw2/01", "KAM-ICHmw3/01", "KAM-ICHmk1/01", "KAM-ICHwk1/01", "KAM-MSdm1/01", "KAM-MSdk/01", "KAM-PPxh2/01", "KAM-ESSFdc2/01", "NEL-ICHmw2/01", "NEL-ICHmw2/04", "NEL-ICHdw/01", "NEL-IDFdm2/01",
       "NEL-MSdk/01", "NEL-ESSFdk/01", "NEL-ESSFwm/01", "NEL-PPdh2/01"]                      # BC has its own site units, which no stand of the inventory names: region, zone, subzone, site series


# ---------------------------------------------------------------- units of BC and ON
U = dict(CM=2.54, CMFT=30.48, M=.3048, KMH=1.609344, HA=.40468564, PHA=2.4710538, PHRD=2.4710538, M2HA=.2295684, M3HA=.0699713, THA=2.2417, KGM2=4.8824, KGM3=16.0185, KJKG=2.326, PM=3.28084, PCM=.3937, MPCM=.12)
WORDS = dict(BBA="M2HA", ABA="M2HA", RBA="M2HA", BTPA="PHA", ATPA="PHA", RTPA="PHA", BSDI="PHA", ASDI="PHA", BADBH="CM", AADBH="CM", BGMD="CM", BTOPHT="M", ATOPHT="M")


def card_units():
    """{card: {field: unit}} from the table that FVSjl reads the cards with."""
    t = open(C.ROOT + "/src/engine/metric_cards.jl").read(); names = {}
    def units(s):
        out = {}
        for a in re.findall(r"_[A-Z][A-Z_]+", re.sub(r"U_[A-Z0-9]+", "", s)): out.update(names[a])
        out.update({int(i): u for i, u in re.findall(r"(\d+) => U_([A-Z0-9]+)", s)})
        for u, lo, hi in re.findall(r"i => U_([A-Z0-9]+) for i in (\d+):(\d+)", s): out.update({i: u for i in range(int(lo), int(hi) + 1)})
        return out
    for n, s in re.findall(r"(?m)^const (_[A-Z_]+) *= \[(.*)\]", t): names[n] = units(s)
    body = t[t.index("const METRIC_CARDS"):t.index("const _CARD_NODATE")]
    return {n: units(s) for n, s in re.findall(r'"([A-Z0-9]+)" *=> *(\[.*?\](?=,|\n)|_[A-Z_]+)', re.sub(r"#.*", "", body))}


def metric(cards):
    """The same cards for a variant that reads metric units. 0, blanks and the open upper limits (900 and more) stay."""
    if not card_units.table: card_units.table.update(card_units())
    T = card_units.table; L = "\n".join(cards).split("\n"); out = []; point = 1; own = False
    def value(x, u): y = (x - 32) / 1.8 if u == "DEGC" else x * U[u]; return f"{y:10.0f}" if abs(y) >= 1000 else f"{float(f'{y:.3g}'):10g}"
    for i, l in enumerate(L):
        k = l[:10].strip().upper(); f = {**T.get(k, {})}; t = [l[j:j + 10] for j in range(10, 80, 10)]; num = lambda s: float(s) if re.fullmatch(r" *-?[\d.]+ *", s) and re.search(r"\d", s) else None
        own = k in ("BRUST", "DFTM") or own and k != "END"                                  # their PRUNE and SALVAGE are other cards than FVS's own
        if own: f = {}
        if k == "SETPTHIN": point = int(num(t[2]) or 1)
        if k == "THINPT": f[2] = {1: "PHA", 2: "M2HA"}.get(point)
        if k == "THINQFA": f[7] = {"1": "PHA"}.get(L[i + 1].strip()[:1] if i + 1 < len(L) else "", "M2HA" if L[i + 1:i + 2] and L[i + 1].strip()[:1] == "0" else None)
        if f and "PARMS" not in l:
            pct = k == "SETSITE" and num(t[5])
            for n, u in f.items():
                x = num(t[n - 1]) if u and n <= 7 else None
                if x and x < 900 * (1 if u in ("CM", "M") else 1e9) and not (n == 5 and pct): t[n - 1] = value(x, "PHA" if k == "DESIGN" and n == 1 and x < 0 else u)
            l = (l[:10] + "".join(t)).rstrip()
        else: l = re.sub(r"\b([A-Z]+)( +(?:GT|GE|LT|LE|EQ|NE) +)(\d+\.?\d*)", lambda m: f"{m[1]}{m[2]}{float(m[3]) * U[WORDS[m[1]]]:.4g}" if m[1] in WORDS else m[0], l)
        out.append(l)
    return out
card_units.table = {}


# ---------------------------------------------------------------- order of the stands
def block(p): return p // (BLOCKS * SIZE) * BLOCKS + p % BLOCKS + 1                         # SIZE: cases of the variant in a block


def sequence():
    out = collections.defaultdict(list)
    for v, cn, use in csv.reader(gzip.open(HERE + "/sequence.tsv.gz", "rt"), delimiter="\t"): out[v].append((cn, int(use)))
    return out


def pattern(q): return q // 10 % 2 and q % 10 == q // 20 % 10                              # the places of stands without trees: one of 20, in each block as often


def extend(s, n, first, bare):
    """n more cases for a variant that has s: [(stand, how-manieth use)]. Stands it has not had (first), then all again, those with the fewest uses before the others."""
    b = min(len(bare), sum(1 for q in range(len(s)) if pattern(q))); had = dict(s); none = set(bare); l = [c for c in had if c not in none] + first; uses = {**dict.fromkeys(first, 0), **{c: had[c] for c in l if c in had}}
    def queue():
        for k in range(1000):
            for c in l:
                if uses[c] == k: uses[c] += 1; yield c, uses[c]
    trees = queue()
    for q in range(len(s), len(s) + n):
        if pattern(q) and b < len(bare): s.append((bare[b], 1)); b += 1
        else: s.append(next(trees))


def write_sequence(D, step=1):
    """Ten blocks more. Step 1 makes blocks 1 to 10, step 2 blocks 11 to 20, ...: nothing that is there changes. The numbers of cases are those of order/alloc.py, in every step the same.
    First the variants with stands of their own, in the order of order/select.jl; from step 2 on, those that another variant has had already come after all others. Then KT, BC, OC, OP and ON (order/neighbours.py)."""
    sys.path.insert(0, HERE + "/order"); import neighbours as N
    A = {r["variant"]: r for r in csv.DictReader(open(HERE + "/order/alloc.tsv"), delimiter="\t")}; n = {v: int(r["cases"]) for v, r in A.items()}; seq = sequence() if step > 1 else collections.defaultdict(list)
    if any(len(seq[v]) != (step - 1) * n[v] for v in n): raise SystemExit(f"sequence.tsv.gz does not end with step {step - 1}")
    users = collections.Counter(c for v in n for c in {c for c, _ in seq[v]})                # by how many variants a stand is used
    def grow(v, first, bare): old = {c for c, _ in seq[v]}; extend(seq[v], n[v], first, bare); users.update({c for c, _ in seq[v]} - old)
    for v in sorted(set(n) - set(N.POOL)):
        r = [x[1] for x in csv.reader(open(f"{D}/order_{v}.tsv"), delimiter="\t")]; had = {c for c, _ in seq[v]}; first = sorted((c for c in r if c not in had), key=lambda c: users[c] > 0)
        if len(first) < n[v] and len(r) < .9 * int(A[v]["stands_with_trees"]): raise SystemExit(f"order_{v}.tsv has {len(r)} of {A[v]['stands_with_trees']} stands: make it longer with select.jl")
        grow(v, first, [x[0] for x in csv.reader(open(f"{D}/bare_{v}.tsv"), delimiter="\t")])
    for g in N.GROUPS:
        bare = {v: N.bare(D, v, users) for v in g}; free = {v: n[v] - min(max(0, len(bare[v]) - sum(1 for q in range(len(seq[v])) if pattern(q))), sum(1 for q in range(len(seq[v]), len(seq[v]) + n[v]) if pattern(q))) for v in g}
        new = N.run(D, {v: N.POOL[v] for v in g}, free, users, {v: [c for c, _ in seq[v]] for v in g})
        for v in g:
            grow(v, [x[0] for x in new[v]], bare[v]); c = collections.Counter((x[1] != "far", x[3] > 0) for x in new[v])
            print(f"{v}: {len(new[v])} new stands with trees; cover part {c[1, 0] + c[1, 1]}, {c[1, 1]} of them shared; then {c[0, 0]} that no other variant has and {c[0, 1]} shared", flush=True)
    with open(HERE + "/sequence.tsv.gz", "wb") as h:
        with gzip.GzipFile(fileobj=h, mode="wb", mtime=0, filename="") as z: z.write("".join(f"{v}\t{c}\t{u}\n" for v in sorted(n) for c, u in seq[v]).encode())
    print("step", step, sum(map(len, seq.values())), "cases", sum(len({c for c, _ in s}) for s in seq.values()), "pairs of variant and stand", len(users), "different stands", sum(x - 1 for x in users.values()), "uses by a second or third variant")
    if step == 1: write_design(D, seq, n)


def write_design(D, seq, n):
    """design.json: for each variant the share of its stands with living trees in which an extension can act. The plans of all blocks depend on it, so it stays as step 1 made it."""
    f = sqlite3.connect(f"file:{D}/features.db?mode=ro", uri=True); hosts = {}
    for v in sorted(n):
        mix = {}; cns = [c for c, _ in seq[v]]
        for j in range(0, len(cns), 500): mix.update({r[0]: r[1:] for r in f.execute(f"select STAND_CN, mix, live, ba from S where STAND_CN in ({','.join('?' * len(cns[j:j + 500]))})", cns[j:j + 500])})
        ok = lambda e, m, live, ba: possible(v, e, {int(p.split(":")[0]): float(p.split(":")[1]) for p in (m or "").split() if p.split(":")[0].isdigit()}, live, ba or 0)
        have = [mix[c] for c in cns if c in mix and mix[c][1]]; hosts[v] = {e: round(sum(ok(e, *x) for x in have) / len(have), 4) for e in extensions(v)}
        print(v, len(cns), "cases", {e: x for e, x in hosts[v].items() if x < .9}, flush=True)
    json.dump(dict(version=VERSION, cases=n, possible=hosts), open(HERE + "/design.json", "w"), indent=1)


# ---------------------------------------------------------------- the plan of a case
def extensions(v): return [e for e in WEIGHT if e in P.PLANS or P.EXT[e][1](v)]


def with_host(c, v, st, e):
    """The context with the most common host of e as its species, when several extensions with different hosts share a case."""
    s = next((st.al[z] for z in st.mix if z in P.hosts(v, e) and z in st.al), c.sp) if e in P.HOST else c.sp
    if s == c.sp: return c
    q = copy.copy(c); q.sp, q.sp2 = s, c.sp if c.sp2 == s else c.sp2; q.g = s if c.g == c.sp else c.g; return q


def possible(v, e, mix, live, ba):
    """Can extension or plan e act in this stand?"""
    if e in P.HOST and (sum(x for s, x in mix.items() if s in P.hosts(v, e)) < P.SHARE.get(e, .2) or live < 8): return False
    if e in ("compress", "compress_twice") and live < 12: return False                                  # FVS cancels COMPRESS when there are no more records than asked for
    return ba >= 40 or e in YOUNG or e in P.HOST and e not in ("beetle_df", "beetle_pine")      # the beetles need trees of 9 and 5 inches


class Stand:
    def __init__(s, con, v, cn, use):
        s.cn, s.use = cn, use; s.year = int(con.execute("SELECT INV_YEAR FROM FVS_STANDINIT_COND WHERE STAND_CN = ?", (cn,)).fetchone()[0] or 2010); by = collections.Counter(); s.live = s.trees = 0; s.codes = set()
        for sp, h, d, n, *dam in con.execute("SELECT SPECIES, HISTORY, DIAMETER, TREE_COUNT, DAMAGE1, DAMAGE2, DAMAGE3 FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)):
            s.trees += 1; s.codes |= {int(float(x)) for x in dam if x}
            if str(h or "0").split(".")[0] in ("6", "7", "8", "9"): continue
            s.live += 1; by[int(sp) if str(sp).strip().isdigit() else 0] += .005454154 * float(d or 0) ** 2 * (float(n or 0) or 1) or .001 * (float(n or 0) or 1)
        s.ba = sum(by.values()); s.mix = {k: x / s.ba for k, x in by.most_common(8)}; al = P.alpha(v); s.sp = [al[k] for k, _ in by.most_common() if k in al]; s.al = al


def context(v, st, r, host=()):
    sp = [st.al[z] for z in st.mix if z in host and z in st.al][:1] + st.sp or [r.choice(list(st.al.values())[:12])]
    other = next((x for x in sp if x != sp[0]), None) or next(x for x in st.al.values() if x != sp[0])
    c = P.Ctx(v, st.cn, st.year, st.ba, sp[0], other, "PAIR" if r.random() < .1 else sp[0], r, st.codes, st.mix); c.n = st.live; return c


def library(v):
    if v not in library.made:
        acc = json.load(open(HERE + "/accepts.json"))
        library.made[v] = [{**b, "source": b["source"] + " !" * (v in acc[b["cards"]].get("refused", ()))} for b in json.load(open(HERE + "/blocks.json")) if v in acc[b["cards"]]["accepts"] and not C.INSECT.search(b["cards"]) and not b["source"].startswith("kw_numeric") and not re.search(r"(?m)^(STOP|PROCESS)\b", b["cards"])]
    return library.made[v]
library.made = {}
OPENER = re.compile(r"^(RDIN|ECON|COVER|CLIMATE|MISTOE|SVS|FIAVBC)\b", re.M)


def native(cards, v, sp):
    """A block of the library with trees of this stand (sp, the most frequent first) in place of species that only other variants have: FVS ignores such a card."""
    if not native.codes: native.codes.update({w: set(P.alpha(w).values()) for w in C.FOLDER})
    here = native.codes[v]; sp = sp or list(P.alpha(v).values())[:3]; known = set().union(*native.codes.values()) - {"", "ALL"}; new = {}; L = cards.split("\n")
    def own(z): return new.setdefault(z, sp[len(new) % len(sp)]) if z in known and z not in here else z
    for i, l in enumerate(L):
        if i and L[i - 1].startswith("SPGROUP"): L[i] = " ".join(map(own, l.split())); continue
        if re.match(r"[A-Z]", l): L[i] = (l[:10] + "".join(z if own(z.strip()) == z.strip() else f"{own(z.strip()):>10}" for z in (l[j:j + 10] for j in range(10, 80, 10))) + l[80:]).rstrip()
        L[i] = re.sub(r"(\( *\d+ *, *)([A-Z]{2})\b", lambda m: m[1] + own(m[2]), L[i])              # SPMCDBH(1,WS,...)
    return "\n".join(L)
native.codes = {}


def plan(v, st, r, design):
    """(kind, names, cards, what has to be seen, insects) of a stand."""
    if not st.live:                                                                        # a stand without trees: regeneration, or planting
        c = context(v, st, r); y = st.year + r.choice([1, 5]); own = v in ("EM", "IE", "KT") and r.random() < .5      # AK and CI have no natural regeneration in a stand without trees
        return "bare", ["bare" if own else "bare, planted"], [] if own else P.plant(c, y) + ["END"], ["regeneration"], False
    host = lambda e: P.hosts(v, e) if e in P.HOST else ()
    # Stands with enough trees for a cut are only a quarter of all in TT, UT, EM and others: there they get up to half of their cases with several extensions, and the sparse stands fewer, so that it stays 25 % of all.
    full = min(.99, design["possible"][v]["fuel_treatment"]); much = min(50, max(25, 15 / full)); share = much if st.ba >= 40 else (25 - full * much) / (1 - full)
    kind = r.choices(list(KINDS), [share if k == "several" else n * (100 - share) / 75 for k, n in KINDS.items()])[0]; can = [e for e in extensions(v) if possible(v, e, st.mix, st.live, st.ba)]; rare = [e for e in can if e in P.HOST and design["possible"][v][e] * design["cases"][v] < 150]
    rare = rare if rare and r.random() < .9 else []
    if rare: kind, can = "extension", rare                             # a disease or an insect whose hosts are rare in this variant takes nearly all stands that have them
    if kind == "plan":
        if r.random() < .25: n = r.choice([n for n in P.OPTIONS if n not in P.OPTION_OF and v in P.ONLY.get(n, v) and (n not in (*P.HOST, "compress_twice") or possible(v, n, st.mix, st.live, st.ba))]); return kind, [n], P.OPTIONS[n](context(v, st, r, host(n))), [], False
        names = [p for p in P.plans(v) if possible(v, p, st.mix, st.live, st.ba)]; n = r.choices(names, [P.PLANS[p][1] for p in names])[0]; c = context(v, st, r, host(n)); cards = P.PLANS[n][0](c)
        return kind, [n], group(c, cards), ["cut"] if any(x.startswith("THIN") for x in cards) else [], False
    if kind == "library":
        out = []; names = []; seen = set()
        for b in r.sample(library(v), r.choice([1, 2, 2, 3, 4])):
            o = set(OPENER.findall(b["cards"]))
            if o & seen: continue
            seen |= o; t = C.move_years(native(C.fitted(re.sub(r"(?m)^PROCESS *\n?", "", b["cards"]), v), v, st.sp), st.year - (b["year"] or 1990)).split("\n"); names.append(b["source"])
            out += metric(t) if v in P.METRIC and not P.METRIC & set(b["variants"]) else t
        return kind, names, out, [], False
    w = lambda e: WEIGHT[e] / max(.02, design["possible"][v][e]); names = [r.choices(can, [w(e) for e in can])[0]]
    able = lambda side: [x for x in side if (x in can if x in WEIGHT else st.ba >= 40)]
    there = lambda side: max(.1, max(design["possible"][v].get(x, full) for x in (INSECT if side[0] in INSECT else side)))      # the share of the variant's stands that can have one of this side
    pairs = [(a, b) for a, b in ((able(a), able(b)) for a, b in PAIRS) if a and b] if kind == "several" and r.random() < .8 else []
    if pairs:
        a, b = r.choices(pairs, [min(there(a), there(b)) ** -2 for a, b in pairs])[0]; names = [r.choice(a), r.choice(b)]
    if kind == "several" and (not pairs or r.random() < .25):                              # another pair, or a third one
        for _ in range(1 if pairs else r.choice([1, 1, 1, 2])):
            more = [e for e in can if e not in names and not any({e, x} <= g for g in ONE_OF for x in names) and not (e in P.INSECTS and P.INSECTS & set(names))]
            if more: names.append(r.choices(more, [w(e) for e in more])[0])
        if len(names) == 1 or r.random() < .2: names.append(r.choice([p for p in ("thin_below", "thin_twice", "shelterwood", "favour_species", "storm", "relative_density") if st.ba >= 40] or ["local_growth"]))
    elif kind == "extension" and not rare and r.random() < .2:                                                                  # one extension with further options of its cards
        o = [n for n, e in P.OPTION_OF.items() if e in can and (n != "root_disease_plots" or st.codes & P.ROOT_CODES)]
        if o: n = r.choice(o); e = P.OPTION_OF[n]; return kind, [n], P.OPTIONS[n](context(v, st, r, host(e))), list(P.EXT[e][2][:1]), False
    c = context(v, st, r, next((P.hosts(v, n) for n in names if n in P.HOST), ())); cards = []; wants = []
    for n in names: cards += (P.EXT[n][0] if n in P.EXT else P.PLANS[n][0])(with_host(c, v, st, n)); wants += [P.EXT[n][2][0]] if n in P.EXT else [PLAN_WANTS.get(n, "cut" if n != "local_growth" else "")]
    return kind, names, group(c, cards), [x for x in wants if x], bool(P.INSECTS & set(names))


def group(c, cards): return [f"{'SPGROUP':<10}PAIR", f"{c.sp} {c.sp2}"] + cards if any("PAIR" in str(x) for x in cards) else cards


def given(v, r):
    """Columns of the stand that the inventory leaves empty in every stand, with usual values: {column: value}."""
    o = [dict(PHOTO_REF=r.choice([2, 3, 5, 6]), PHOTO_CODE="1"), dict(FUEL_0_1=round(r.uniform(.2, 1.5), 1), FUEL_1_3_H=round(r.uniform(.5, 4), 1), FUEL_3_6_H=round(r.uniform(1, 6), 1), FUEL_6_12_H=round(r.uniform(1, 9), 1),
         FUEL_LITTER=round(r.uniform(.3, 2), 1), FUEL_DUFF=round(r.uniform(2, 20), 1)), dict(MAX_BA=r.choice([180, 220, 260])), dict(MAX_SDI=r.choice([400, 500, 600])), dict(STK_PCNT=r.choice([80, 90])), dict(SAM_WT=r.choice([10, 55, 240])),
         dict(FVSKEYWORDS="NOTRIPLE\nSTATS")] + ([dict(MODEL_TYPE=r.randint(1, 5))] if v == "CR" else [])
    return {k: x for d in r.sample(o, r.choice([1, 1, 2])) for k, x in d.items()}


def frame(st, cycles, r, kind):
    f = [C.card("NUMCYCLE", cycles)]; x = r.random()
    if x < .2: f.append(C.card("TIMEINT", 0, 5))
    elif x < .3: f += [C.card("TIMEINT", i, 5) for i in range(1, 4)]
    elif x < .36: f.append(C.card("CYCLEAT", st.year + r.choice([3, 7, 15, 25])))
    return f + ["NOTRIPLE"] * (r.random() < .12) + (["NOAUTOES"] if r.random() < .15 and kind != "bare" else []) + ([C.card("RANNSEED", r.randrange(101, 99999, 2))] if r.random() < .15 else [])


def reports(v, level, cards, r):
    if level == "sum": return []
    f = [x for x in C.REPORTS if (v not in P.METRIC or not x.startswith("ECON")) and not any(y.split()[0] == x.split()[0] for y in cards if y.split() and x.split()[0] == "SVS")] + ([] if v in P.NODM else ["MISTOE\nMISTPRT\nEND"])
    def some(L, share): return [r.choice(L)] if L and r.random() < .3 else [x for x in L if r.random() < share]      # often a single one: a report may need what only another one prepares
    f = some(f, .4 if level == "out" else .85); f = ["\n".join([L[0], *some(L[1:-1], .7), L[-1]]) if len(L := x.split("\n")) > 3 else x for x in f]
    return f + ["\n".join(["DATABASE"] + (C.TABLES if r.random() < .5 else some(C.TABLES, .5)) + (C.BIOMASS if "FIAVBC" in cards else []) + ["END"])] if level == "all" else f


def weather(cards):
    """The weather file of the budworm model, for a case whose cards name it."""
    return {"w.dat": open(C.ROOT + "/test/fixtures/insects_repaired/w.dat").read()} if "w.dat" in cards else {}


def compose(v, folder, positions, seq, design, each=False, export=True):
    """Writes the cases of these positions of the sequence. each: one for every plan, option and recipe instead, in the first ordinary stand (12 to 60 trees, 60 to 250 ft2/acre) of the sequence in which it can act."""
    con = sqlite3.connect(f"file:{C.FIADB}?mode=ro", uri=True); os.makedirs(folder, exist_ok=True); cases = []; stands = {}; columns = {}
    def one(cn, use, r):
        st = stands.get(cn) or Stand(con, v, cn, use); stands[cn] = st; kind, names, cards, wants, ins = plan(v, st, r, design)
        return st, kind, names, [str(x) for x in (metric(map(str, cards)) if v in P.METRIC and kind != "library" else cards)], wants, ins
    todo = []
    if each:
        todo = [(n, "") for n in P.plans(v)] + [(n, "") for n in P.EXT if P.EXT[n][1](v)] + [(n, P.OPTION_OF.get(n, "")) for n in P.OPTIONS if v in P.ONLY.get(n, v) and (n not in P.OPTION_OF or P.EXT[P.OPTION_OF[n]][1](v))]
        pool = [st for cn, use in seq[:600] for st in [Stand(con, v, cn, use)] if 12 <= st.live <= 60 and 60 <= st.ba <= 250 and st.sp]
    for p, (n, e) in enumerate(todo):
        e = e or n; fit = [st for st in pool if possible(v, e, st.mix, st.live, st.ba)] or [st for st in (Stand(con, v, *x) for x in seq[600:6000]) if possible(v, e, st.mix, st.live, st.ba) and st.ba >= 40][:1]
        if not fit: print(v, n, "no stand with the hosts"); continue
        st = fit[p % len(fit)]; stands[st.cn] = st; r = random.Random(f"{VERSION}-{v}-{n}"); c = context(v, st, r, P.hosts(v, e) if e in P.HOST else ()); cards = [str(x) for x in (P.PLANS.get(n) or P.EXT.get(n) or [P.OPTIONS.get(n)])[0](c)]
        wants = [P.EXT[x][2][0] for x in (n, e) if x in P.EXT][:1]; cards = group(c, cards) if n not in P.OPTIONS else cards; cards = (metric(cards) if v in P.METRIC else cards) + reports(v, "all", cards, r)
        key = "\n".join(["STDIDENT", st.cn, C.DATABASE, C.card("NUMCYCLE", 8), *cards, "ECHOSUM", "PROCESS", "STOP", ""])
        cases.append(dict(id=f"{v}-each-{n}", variant=v, stand=st.cn, form="database", trees=st.live, year=st.year, level="all", block=0, kind="each", what=[n], wants=wants, keywords=[], key=E.with_evidence(key, v), **({"insects": True} if n in P.INSECTS else {}), **({"files": f} if (f := weather(cards)) else {})))
    for p in () if each else positions:
        cn, use = seq[p]; r = random.Random(f"{VERSION}-{v}-{cn}-{use}"); st, kind, names, cards, wants, ins = one(cn, use, r); form = r.choices(("database", "several"), (3, 1))[0] if ins else r.choices(list(FORMS), FORMS.values())[0]
        level = r.choices(("sum", "out", "all"), LEVELS.get(kind, (25, 25, 50)))[0]; cycles = r.choice([5, 8, 10, 10, 12, 15, 20]); more = {}; f = frame(st, cycles, r, kind); body = cards + reports(v, level, cards, r)
        if r.random() < .1 and st.live and form != "several": columns[cn] = given(v, r)
        more.update(weather(body)); text = "\n".join(body)
        if form == "stopped" and re.search(r"(?m)^CRNMULT", text): form = "database"      # FVS forgets this card when it starts again (docs/FVS_SOURCE_BUGS.md)
        if level != "sum" and "PARMS(" in text and r.random() < .3: body = [f"{'DEBUG':<10}{'1':>20}", "OPEVAL"] + body      # the trace shows the values of each list
        if form == "added": more["added.kcp"] = "\n".join(body) + "\n"; body = [C.card("OPEN", 31), "added.kcp", C.card("ADDFILE", 31), C.card("CLOSE", 31)] if body else []
        if form == "files" and not st.live: form = "database"
        x = dict(id=f"{v}-{p:05d}" + (f"-{use}" if use > 1 else ""), variant=v, stand=cn, form=form, trees=st.live, year=st.year, level=level, block=block(p), kind=kind, what=names, wants=wants, keywords=[])
        key = ["STDIDENT", cn, C.DATABASE] + f + body + ["ECHOSUM", "PROCESS"]
        if form == "several":                                                              # one to three stands more, each with a plan of its own
            for j in range(r.choice([1, 1, 2, 3])):
                cn2 = seq[r.randrange(min(2000, len(seq)))][0]; s2, k2, n2, c2, _, i2 = one(cn2, 1, random.Random(f"{VERSION}-{v}-{cn}-{use}-{j}"))
                if i2 and not ins: c2, n2 = [], ["grow"]                                    # only the program of the insect models has them
                key += ["STDIDENT", cn2, C.DATABASE] + frame(s2, r.choice([3, 5, 10]), r, k2) + c2 + reports(v, level, c2, r) + ["ECHOSUM", "PROCESS"]; x["what"] = x["what"] + ["|"] + n2
        more.update(weather(key))
        if form == "stopped": x["stop"] = [r.randint(1, 7), st.year + r.choice([0, 5, 10, 10, 20, 20, 30])]
        if ins: x["insects"] = True
        if more: x["files"] = more
        if any(z.endswith(" !") for z in x["what"]): x["refused"] = [z for z in x["what"] if z.endswith(" !")]      # blocks with a card that FVS ignores with an error; not counted as the use of an extension
        if cn in columns: x["data"] = columns[cn]
        x["key"] = "\n".join(key + ["STOP", ""]); x["key"] = E.with_evidence(x["key"], v) if wants and level != "sum" else x["key"]; cases.append(x)
    path = folder + "/stands.db"
    if os.path.exists(path): os.remove(path)
    out = sqlite3.connect(path)
    for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"):
        out.execute(con.execute("SELECT sql FROM sqlite_master WHERE name = ?", (t,)).fetchone()[0])
        for cn in stands:
            rows = con.execute(f"SELECT * FROM {t} WHERE STAND_CN = ? ORDER BY rowid", (cn,)).fetchall()
            if rows: out.executemany(f"INSERT INTO {t} VALUES ({','.join('?' * len(rows[0]))})", rows)
        out.execute(f"CREATE INDEX i_{t} ON {t}(STAND_CN)")
    have = {q[1].upper() for q in out.execute("PRAGMA table_info(FVS_STANDINIT_COND)")}
    for cn, c in columns.items(): c = {k: y for k, y in c.items() if k in have}; c and out.execute(f"UPDATE FVS_STANDINIT_COND SET {', '.join(k + ' = ?' for k in c)} WHERE STAND_CN = ?", (*c.values(), cn))
    if v == "BC":
        for cn in stands: out.execute("UPDATE FVS_STANDINIT_COND SET ECOREGION = ?, PV_CODE = NULL, PV_REF_CODE = NULL, PV_FIA_HABTYPCD1 = NULL WHERE STAND_CN = ?", (random.Random("BEC-" + cn).choice(BEC), cn))
    if v in P.METRIC: C.to_metric(out)
    out.commit(); out.close(); files = C.exported(v, folder, [x["stand"] for x in cases if x["form"] == "files" and export])
    with open(folder + "/cases.jsonl", "w") as h:
        for x in cases:
            if x["form"] == "files" and x["stand"] in files:
                own, tre = files[x["stand"]]; x["files"] = {**x.get("files", {}), "s.tre": tre}; head = [l for l in own.split("\n") if l and not re.match(r"NUMCYCLE|ECHOSUM|PROCESS|STOP", l)]
                i = next(n for n, l in enumerate(head) if re.match("TREEFMT|TREEDATA|NOTREES", l)); body = x["key"].split(C.DATABASE + "\n")[1].split("\n"); x["key"] = "\n".join(head[:i] + ["DATABASE\nDSNOUT\nout.db\nEND"] + body[:-3] + head[i:] + body[-3:])      # the tree cards ahead of PROCESS, STOP
            elif x["form"] == "files": x["form"] = "database"
            h.write(json.dumps(x) + "\n")
    return cases


if __name__ == "__main__":
    if sys.argv[1] == "sequence": write_sequence(os.path.abspath(sys.argv[2]), int((sys.argv[3:] or [1])[0])); raise SystemExit
    a = argparse.ArgumentParser(); a.add_argument("variant"); a.add_argument("folder"); a.add_argument("--blocks", type=int, nargs="+", default=[1]); a.add_argument("--first", type=int); a.add_argument("--each", action="store_true"); a.add_argument("--no-files", action="store_true", help="read the stands of the form 'files' from the database instead (the .key and .tre files are made with Julia)"); a = a.parse_args()
    design = json.load(open(HERE + "/design.json")); v = a.variant.upper(); SIZE = design["cases"][v] // BLOCKS; seq = sequence()[v]
    L = [p for p in range(len(seq)) if block(p) in a.blocks][:a.first]; x = compose(v, a.folder, L, seq, design, a.each, not a.no_files); n = lambda f: dict(collections.Counter(f(y) for y in x))
    print(v, len(x), "cases", n(lambda y: y["kind"]), n(lambda y: y["form"]), n(lambda y: y["level"]), "stands", len({y["stand"] for y in x}))
