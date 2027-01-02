#!/usr/bin/env python3
"""classes.py: the five classes of a case of the sweep (docs/testing/FINAL_SWEEP.md), and the checks of a run without a second program.

    python3 classes.py <folder with results.jsonl> ...      one line of numbers for each folder and for all, then the cases that need a look

  equal           FVSjl gives what live FVS or the corrected FVS gives
  FVS cannot run  FVS stops, also without the floating-point traps, or its program does not contain the model of a card (error FVS11, which FVSjl does not have), or the case is in NAMED. FVSjl's result has to pass `inside`.
  both stop
  different       all others, also "FVSjl stops": FVSjl differs from the corrected FVS, with an input that has a meaning
  not read        the two programs give the same, but the run has no living trees or no projection (dead trees only, NOTREES, a card that ends the run): it says little. A case that differs is never counted here."""
import collections, json, math, os, re, sqlite3, sys
CLASSES = ("equal", "FVS cannot run", "both stop", "different", "not read")
NAMED = {"SO-51-25": "root disease type 0 on two RRINIT cards: there is no such type, and live FVS stops in RDBOUT; equal with types of the model",      # a card or a stand without a meaning, where the corrected FVS goes on
         **dict.fromkeys(("CR-21-41", "SN-32-21"), "CRNMULT in a run that is stopped and restarted: FVS has lost the card after the restart; equal without the card"),
         **dict.fromkeys(("CS-32-28", "CS-43-3"), "trees of 999 inches and more after 300 years: FVS leaves them out of the stand density index (base/fvs.f:450, base/grincr.f:244)"),
         "ON-1312-2": "26 trace lines of the blister rust model, which only the FVS program with the insect models prints without a BRUST card; the official one does not have the model",
         "ON-1312-2-e": "26 trace lines of the blister rust model, which only the FVS program with the insect models prints without a BRUST card; the official one does not have the model",
         "ON-21-89": "a stand in US units read as metric, site index 66 m: sprouts above the limit of the height curve get a diameter of 290 m; equal with a site index of 18 m"}
ROW = re.compile(r"^(\d{4})[ -]")


def classify(r):
    if r.get("unread") and r["state"] in ("equal", "both stop"): return "not read"
    if r["state"] in ("equal", "both stop"): return r["state"]
    if r["id"] in NAMED: return "FVS cannot run"
    return "FVS cannot run" if r["state"] == "FVS stops" and (r.get("untrapped") or [["stops"]])[0][0] == "stops" or r["state"] == "different" and r.get("lacks") else "different"      # untrapped: what differs from the program that goes on


def text(d, f): return open(f"{d}/{f}", encoding="latin-1").read() if os.path.exists(f"{d}/{f}") else ""


def lacks(a, b):
    """The program of run a has no model for a card that the program of run b knows."""
    return "FVS11 ERROR" in text(a, "s.out") and "FVS11 ERROR" not in text(b, "s.out")


def summary(d): return [(l[:4], l[4:8], l[8:14], l[14:18]) for l in text(d, "s.sum").split("\n") if ROW.match(l)]      # year, age, trees, basal area; by position, because large numbers touch each other


def unread(d, x):
    """Why the run in folder d says nothing about the stand of case x; None if it was read: its first year, and trees if it has some."""
    s = summary(d)
    if not s: return "no projection"
    if x.get("year") and not re.search(r"(?im)^INVYEAR", x["key"]) and int(s[0][0]) != int(x["year"]): return f"starts in {s[0][0]}, not in {x['year']}"
    if x.get("trees") and not any(v.strip("0. ") for r in s[:1] for v in r[2:]): return f"no trees, the stand has {x['trees']}"
    return None


# ---------------------------------------------------------------- a run taken alone
# What has to be true in every run, whatever the stand and the plan. Each line was first tried on runs of the corrected FVS. Names are in lower case, those of the metric tables as in the US ones (tph -> tpa, tcum -> tcuft).
SUMS = [("carbon", "total_stand_carbon", "aboveground_total_live|belowground_live|belowground_dead|standing_dead|forest_.*"),      # table, total, its parts
        ("snagsum", "hard_soft_snags_total", "hard_snags_total|soft_snags_total"),
        ("down_wood_(vol|cov)", "dwd_.*_total_hard", r"dwd_.*_(\d+to\d+|ge_\d+)_hard"), ("down_wood_(vol|cov)", "dwd_.*_total_soft", r"dwd_.*_(\d+to\d+|ge_\d+)_soft"),
        ("fuels", "surface_total", r"surface_(litter|duff|herb|shrub|lt\d+|ge(3|76))"), ("fuels", "standing_total", "standing_(snag|live)_.*|standing_foliage"), ("fuels", "total_biomass", "surface_total|standing_total")]
FALLING = [("(tree|cut|atrt)list|summary", ("tcuft", "mcuft", "scuft"), 2, .2), ("(tree|cut|atrt)list", ("ht", "trunght"), .05, 1e-3), ("summary", ("tpa", "rtpa"), .05, 1e-3),      # no value is above the one before it; logs are scaled with rounded diameters
           *(("snagsum", (f"{h}_snags_total", *(f"{h}_snags_class{i}" for i in range(1, 7))), .05, 1e-3) for h in ("hard", "soft"))]
LISTS = [("treelist", dict(tpa="tpa", ba="ba", tcuft="tcuft", mcuft="mcuft", scuft="scuft", bdft="bdft")), ("cutlist", dict(tpa="rtpa", tcuft="rtcuft", mcuft="rmcuft", scuft="rscuft", bdft="rbdft"))]      # the sum over the trees is the value of the summary
NOT_NEGATIVE = r"tpa|mortpa|dbh|ht|pctcr|crwidth|ba|sdi|ccf|.cuft|bdft|r(tpa|.cuft|bdft)|.*_(total|class\d|live|dead|biomass|consumed)(_.*)?"


def tables(d):
    """{name without FVS_, _East and _Metric: [row as a dict]}"""
    c = sqlite3.connect(f"file:{d}/out.db?mode=ro", uri=True); c.text_factory = lambda b: b.decode("latin-1"); out = {}
    short = lambda n: re.sub("cum$", "cuft", re.sub("tph$", "tpa", n.lower()))
    for (t,) in c.execute("select name from sqlite_master where type = 'table' and name like 'FVS_%'").fetchall():
        q = c.execute(f'select * from "{t}" order by rowid'); names = [k[0].lower() for k in q.description]; rows = [dict(zip(map(short, names), r)) for r in q]; out.setdefault(re.sub("^fvs_|_east|_metric", "", t.lower()), []).extend(rows)
        for r in rows if "tph" in names else (): r["per_ha"] = 1
        for r in rows if "dbh" in names and "treeid" in names else (): r["ba"] = r["dbh"] ** 2 * (7.854e-5 if "tph" in names else .005454154)
    return out


def inside(d, rc):
    """What is wrong in the run in folder d taken alone: [text]. One line for each rule and table."""
    out = {}; s = summary(d); say = lambda k, x: out.setdefault(k, x); number = lambda v: isinstance(v, (int, float)); near = lambda x, y, a, r: abs(x - y) <= a + r * max(abs(x), abs(y))
    if rc not in (0, 10, 20): say("rc", f"exit status {rc}")
    for f in ("s.sum", "s.out"):
        m = re.search(r"(?<![A-Za-z])(NaN|[-+ ]Inf(inity)?)(?![A-Za-z])", text(d, f))
        if m: say(f, f"{m.group().strip()} in {f}")
    if not os.path.exists(d + "/out.db"): return list(out.values())
    T = tables(d); total = {}
    for t, rows in T.items():
        for r in rows:
            at = f"{t} {r.get('year', '')}"
            for k, v in r.items():
                if isinstance(v, float) and not math.isfinite(v): say((t, k, "finite"), f"{at}: {k} is {v}")
                elif number(v) and v < 0 and re.fullmatch(NOT_NEGATIVE, k): say((t, k, "negative"), f"{at}: {k} is {v}")
                elif number(v) and k in ("dbh", "qmd") and v > 500: say((t, k, "size"), f"{at}: {k} is {v}")      # inches or cm: no tree is as thick as this
            for q, whole, parts in SUMS:
                if re.fullmatch(q, t):
                    w = [v for k, v in r.items() if re.fullmatch(whole, k) and number(v)]; p = [v for k, v in r.items() if re.fullmatch(parts, k) and not re.fullmatch(whole, k) and number(v)]
                    if w and not near(w[0], sum(p), 1.5 if t == "fuels" else .06 * len(p), 1e-4): say((t, whole), f"{at}: {whole} is {w[0]}, its parts are {sum(p):.3f}")
            for q, names, a_, r_ in FALLING:
                v = [r[n] for n in names if number(r.get(n))] if re.fullmatch(q, t) and r.get("tpa", 1) != 0 else []
                if any(y > x + a_ + r_ * abs(x) for x, y in zip(v, v[1:])) and (names[0] != "ht" or v[-1] > 0): say((t, names), f"{at}: {' >= '.join(names)} is {v}")
    S = T.get("summary", [])
    for r in S: total.setdefault((r["caseid"], r["year"]), r)
    if len(S) == len(s):
        n = sum(int(r["year"]) != int(y[0]) or "*" not in y[2] and abs(float(r["tpa"]) - float(y[2])) > 1 for r, y in zip(S, s))
        if n: say("sum", f"summary: {n} rows are not those of s.sum")
    for t, pairs in LISTS:
        by = {}
        for r in T.get(t, []): by.setdefault((r["caseid"], r["year"]), {})[r["treeid"], r["treeindex"]] = r               # two TREELIST cards for a year write each tree twice
        for k, rows in by.items():
            rows = list(rows.values())
            for n, m in pairs.items():
                v = total.get(k, {}).get(m)
                if number(v):
                    x = sum(r["tpa"] * (1 if n == "tpa" else r.get(n) or 0) for r in rows)
                    if not near(x, v, 4 if rows[0].get("per_ha") else 1.5, .005) and not (t == "cutlist" and n in ("mcuft", "scuft", "bdft") and v < x): say((t, n), f"{t} {k[1]}: {n} of its trees together {x:.1f}, in the summary {v}")
    return list(out.values())


def report(folders):
    total = collections.Counter(); look = []; wants = collections.Counter(); acts = collections.Counter(); ignored = collections.Counter()
    for f in folders:
        n = collections.Counter(); by = collections.Counter()
        for r in {r["id"]: r for r in map(json.loads, open(f + "/results.jsonl"))}.values():                     # the last result of each case
            wants.update(set(r.get("wants", ()))); acts.update(r.get("acts", ())); k = classify(r); n[k] += 1; by[r.get("by")] += k == "equal"
            if r.get("refused"): ignored[k] += 1
            if k in ("different", "not read"): look.append((k, r["id"], r.get("unread") or r.get("error") or str(r.get("diff", ""))[:200]))
            elif r.get("inside"): look.append((k + ", but one run alone", r["id"], "; ".join(r["inside"])[:200]))
        total += n; print(f"{f}: {sum(n.values())} cases; " + ", ".join(f"{n[k]} {k}" for k in CLASSES if n[k]) + f"; equal to live FVS {by['live'] + by['insects']}, to the corrected FVS only {n['equal'] - by['live'] - by['insects'] - by['no traps']}, to FVS without its stop at invalid numbers {by['no traps']}")
    print("extensions, acting of planned: " + ", ".join(f"{k} {acts[k]} of {n}" for k, n in sorted(wants.items())))
    print(f"cases with a card that FVS ignores with an error (a block of the keyword library, which counts for no extension): {sum(ignored.values())}; " + ", ".join(f"{n} {k}" for k, n in ignored.items()))
    print(f"all: {sum(total.values())} cases; " + ", ".join(f"{total[k]} {k}" for k in CLASSES))
    for k, i, t in sorted(look): print(f"  {k}: {i}  {t}")


if __name__ == "__main__": report(sys.argv[1:])
