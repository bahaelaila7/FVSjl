#!/usr/bin/env python3
"""pairs.py: two ways to write the same cards must give the same stand. A check of one program against itself, without a reference.

    python3 pairs.py <folder of compose.py> [--with jl|fvs] [--ways parms cycle ...] [--first N] [--show]

Each case with one stand from the database runs as it is, and then once for each way that changes something in it:
  parms    the values of an activity card as PARMS(v1, v2, ...) (Event Monitor manual, INT-GTR-275, p. 6)
  cycle    the date of an activity as the number of the cycle that starts in that year
  number   a species as its number in the variant instead of its two letters (base/spdecd.f takes these two and a group, no FIA or PLANTS code)
  group    a species as a group with one member (SPGROUP)
  neutral  cards without an effect ahead of the others: multipliers of 1, FIXMORT that adds 0, a thinning whose target is above every stock
  twice    the stand a second time in the same run: nothing may be left from the first
The summary, the tree list file and all tables have to be equal; the report, which repeats the cards, is not compared. A way counts for FVSjl only after the corrected FVS gives equal stands for it too (--with fvs):
where FVS itself treats the two differently, FVSjl does as FVS. --show prints the changed cards and runs nothing. Results: <folder>/pairs_<jl|fvs>.jsonl."""
import argparse, collections, csv, json, os, re, shutil, sys
sys.dont_write_bytecode = True; HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); import cases as C, plans as P, sweep as S
DATA = os.path.abspath(HERE + "/../../../data"); N = None                                     # N: the card must have the field
CUT, CLASS = [N, 1, 0, 999, 0, 999], [N, 0, 0, 0, 999, 0]
# What a blank field of the card stands for, fields 2, 3, ... (vbase/initre.f, fire/base/fmin.f, estb/esin.f; US units). Only used for a blank field between two others.
CARDS = dict(THINAUTO=[N, N, 1], THINBTA=CUT, THINATA=CUT, THINBBA=CUT, THINABA=CUT, THINPRSC=[1], THINDBH=[0, 999, 1, 0, 0, 0], THINHT=[0, 999, 1, 0, 0, 0], THINSDI=CLASS, THINCC=CLASS, THINRDEN=CLASS,
             THINPT=CLASS, THINMIST=[0, 0, 999, 1], SPECPREF=[0, N], SPLEAVE=[N, 1], LEAVESP=[N, 1], MINHARV=[0] * 5, TCONDMLT=[0] * 5, YARDLOSS=[0, 0, 1], PRUNE=[2, 0, .5, 0, 0, 99], BAIMULT=[0, 1],
             HTGMULT=[0, 1], REGHMULT=[0, 1], REGDMULT=[0, 1], MORTMULT=[0, 1, 0, 999], FIXDG=[0, 1, 0, 999], FIXHTG=[0, 1, 0, 999], FIXMORT=[0, 0, 0, 999, 0, 0], HTGSTOP=[0, 0, 0, 0, 1, 0], TOPKILL=[0] * 6,
             CRNMULT=[0] * 5, FERTILIZ=[200, 0, 0, 1], SALVSP=[0, 0], SIMFIRE=[20, 1, 70, 1, 100, 1], SALVAGE=[0, 999, 5, 1, .9, 0], FUELMOVE=[6, 11, 0, 0, 9999, 0], FMORTMLT=[0, 0, 0, 999],
             PLANT=[0, N, 100, 0, 0, 0], NATURAL=[0, N, 100, 0, 0, 0], SPECMULT=[0, N], HTADJ=[0, N], SPROUT=[0, 1, 1, 0, 999])
NO_GROUP = {"PLANT", "NATURAL", "SPECMULT", "HTADJ", "SPROUT", "SALVSP", "FMORTMLT"}                # cards that take one species
DATA_BEHIND = ("SPGROUP", "STDIDENT", "STANDCN", "MGMTID", "OPEN", "DSNIN", "DSNOUT")                # the next line is data
SPECIES = collections.defaultdict(list)                                                         # card: its fields with a species
for r in csv.DictReader(open(DATA + "/keyword_parameters.csv")):
    if r["name"] in ("species", "site_species"): SPECIES[r["keyword"]].append(int(r["field"]))


def numbers(v):
    """The two letters of each species of a variant and its number."""
    return {r["code_alpha"].strip().upper(): int(r["species_index"]) for r in csv.DictReader(open(f"{DATA}/{C.FOLDER[v]}/species_coefficients.csv"))}


def fields(l): return [l[j:j + 10] for j in range(10, 80, 10)]
def line(l, f): return (l[:10].ljust(10) + "".join(x.ljust(10) for x in f)).rstrip()
def plain(t): return re.fullmatch(r"-?(\d+\.?\d*|\.\d+)", t) is not None


def each_card(key, f):
    """The key with f(keyword, line) for each card that is no data line of the card before it."""
    out = []; skip = False; block = ""
    for l in key.split("\n"):
        k = l[:10].strip().upper(); block = "" if k == "END" else k if k in ("CLIMATE", "BRUST", "DFTM") else block         # their MORTMULT, PRUNE and SALVAGE are other cards than those of CARDS
        own = l[:1].isalpha() and not skip and not block; out.append(f(k, l) if own and "PARMS" not in l.upper() else l); skip = own and k in DATA_BEHIND
    return "\n".join(out)


def ahead(key, cards):
    """These cards directly behind the DATABASE block that reads the stand."""
    a, b = key.split(C.DATABASE + "\n", 1); return a + C.DATABASE + "\n" + "".join(x + "\n" for x in cards) + b


def parms(key, v, years):
    num = numbers(v)
    def f(k, l):
        if k not in CARDS: return l
        t = [x.strip() for x in fields(l)][1:len(CARDS[k]) + 1]
        while t and not t[-1]: t.pop()
        for i, x in enumerate(t):
            if not x:
                if CARDS[k][i] is N or v in P.METRIC or "CUTEFF" in key.upper(): return l      # CUTEFF is the default of the proportions
                x = f"{CARDS[k][i]:g}"
            elif i + 2 in SPECIES[k] and not plain(x):
                if x.upper() != "ALL" and x.upper() not in num: return l                     # a group: its number is not known here
                x = str(num.get(x.upper(), 0))
            elif not plain(x): return l
            t[i] = re.sub(r"^(-?)\.", r"\g<1>0.", x)
        if not t: return l
        s = "PARMS(" + ", ".join(t) + ")"
        if len(s) > 60: j = s.rindex(",", 0, 58) + 1; s = s[:j] + "&\n" + s[j:].strip()          # columns 21 to 80, then a second record
        return l[:20].ljust(20) + s
    return each_card(key, f)


def cycle(key, v, years):
    start = {y: i + 1 for i, y in enumerate(years[:-1])}                                     # the last year is the end of the run
    return each_card(key, lambda k, l: l[:10] + f"{start[int(float(l[10:20]))]:10d}" + l[20:] if k in CARDS and plain(l[10:20].strip()) and float(l[10:20]) in start else l)


def species(key, allowed, new):
    """The key with new(letters) for each species of the cards that `allowed` takes."""
    def f(k, l):
        t = fields(l)
        for i in SPECIES.get(k, ()) if allowed(k) else ():
            x = new(t[i - 1].strip().upper())
            if x is not None: t[i - 1] = f"{x:>10}"
        return l if t == fields(l) else line(l, t)
    return each_card(key, f)


def number(key, v, years): num = numbers(v); return species(key, lambda k: True, num.get)


def group(key, v, years):
    num = numbers(v); used = {}
    def new(x): return used.setdefault(x, f"ONLY{num[x]}") if x in num else None
    return ahead(species(key, lambda k: k in CARDS and k not in NO_GROUP, new), [y for x, n in used.items() for y in (f"{'SPGROUP':<10}{n}", x)])


def neutral(key, v, years):
    return ahead(key, [C.card(k, 1, 0, 1) for k in ("BAIMULT", "HTGMULT", "REGHMULT", "REGDMULT", "MORTMULT")] + [C.card("FIXMORT", 1, 0, 0, 0, 999, 1)] + ([] if "THINAUTO" in key else [C.card("THINBTA", 1, 999999)]))      # another thinning in the cycle suppresses THINAUTO (vbase/cuts.f:392)


def twice(key, v, years): a = key[:key.rindex("STOP")]; return a + a + "STOP\n"


WAYS = dict(parms=parms, cycle=cycle, number=number, group=group, neutral=neutral, twice=twice)


def halves(d):
    """What differs between the first and the second stand of a run: [(table, column, rows, example)]."""
    out = []; T = S.tables(d + "/out.db"); s = [x.split("\n")[1:] for x in re.split(r"(?m)^-999", S.classes.text(d, "s.sum")) if x.strip()]
    if len(s) != 2: out.append(("s.sum", "stands", 1, str(len(s))))
    elif s[0] != s[1]: out.append(("s.sum", "text", 1, ""))
    if "FVS_Cases" not in T: return out
    cols, rows = T["FVS_Cases"]; ids = [r[cols.index("CaseID")] for r in rows]
    if len(ids) != 2: return out + [("FVS_Cases", "rows", 1, str(len(ids)))]
    for t, (cols, rows) in sorted(T.items()):
        if "CaseID" not in cols or t == "FVS_Cases": continue
        j = cols.index("CaseID"); a, b = ([r for r in rows if r[j] == i] for i in ids)
        if len(a) != len(b): out.append((t, "rows", abs(len(a) - len(b)), f"{len(a)} {len(b)}"))
        for n, c in enumerate(cols):
            bad = [(x[n], y[n]) for x, y in zip(a, b) if n != j and x[n] != y[n]]
            if bad: out.append((t, c, len(bad), f"{bad[0][0]} {bad[0][1]}"))
    return out


def counts(place): return not (place.endswith((".out", "_genrpt.txt", "_RegenRpt.txt")) or place.startswith("fort."))


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("--with", dest="prog", choices=("jl", "fvs"), default="jl"); a.add_argument("--ways", nargs="+", choices=list(WAYS), default=list(WAYS))
    a.add_argument("--first", type=int); a.add_argument("--limit", type=int, default=60); a.add_argument("--show", action="store_true"); a = a.parse_args(); F = os.path.abspath(a.folder); w = S.Worker(); n = collections.Counter()
    todo = [x for x in map(json.loads, open(F + "/cases.jsonl")) if x["form"] == "database" and not x.get("insects")][:a.first]; path = f"{F}/pairs_{a.prog}.jsonl"
    done = {(r["id"], r["way"]) for r in map(json.loads, open(path))} if os.path.exists(path) and not a.show else set()

    def run(x, d, key):
        shutil.rmtree(d, ignore_errors=True); os.makedirs(d); os.link(F + "/stands.db", d + "/stands.db"); open(d + "/s.key", "w").write(key); x = dict(x, stop=None)
        if a.prog == "fvs": return S.fvs(f"{S.REPAIRED}/FVS{x['variant'].lower()}", d, x, a.limit)[0]
        rc, _ = w.run(x["variant"], d, x, a.limit); return rc if isinstance(rc, int) and rc != 99 else None
    for x in todo:
        ways = [m for m in a.ways if (x["id"], m) not in done]; one, two = f"{F}/p_{a.prog}/one", f"{F}/p_{a.prog}/two"
        if not ways: continue
        rc = 0 if a.show else run(x, one, x["key"]); years = [x["year"] + 10 * i for i in range(30)] if a.show else [int(l[:4]) for l in S.classes.text(one, "s.sum").split("\n") if S.classes.ROW.match(l)]
        for m in ways:
            key = WAYS[m](x["key"], x["variant"], years); diff = []
            if key == x["key"]: n[m, "nothing to change"] += 1; continue
            if a.show: print(x["id"], m); print("\n".join("   " + l for l in key.split("\n") if l not in x["key"].split("\n"))); continue
            if rc is None: state = "stops as it is"
            else:
                r2 = run(x, two, key); diff = [] if r2 is None else halves(two) if m == "twice" else [y for y in S.compare(one, two) if counts(y[0])]; state = "stops" if r2 is None else "different" if diff else "equal"
            n[m, state] += 1; open(path, "a").write(json.dumps(dict(id=x["id"], way=m, state=state, diff=diff[:8])) + "\n")
    for (m, s), k in sorted(n.items()): print(f"{m}: {k} {s}")
