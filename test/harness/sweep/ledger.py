#!/usr/bin/env python3
"""The ledger of the sweep: a fixed set of cases that is run again after each group of repairs, and read in both directions (docs/design/DOCTRINE.md, sweep rules 2 and 3).

    python3 ledger.py choose <n per variant> <folder of cases.py> ...    choose the cases once: ledger_cases.jsonl.gz (each variant: tree regimes, forms, output levels, keywords)
    python3 ledger.py make <folder>                                       <folder>/<V>/{cases.jsonl, stands.db}, to be run with sweep.py (FVSJL_ROOT = the engine)
    python3 ledger.py record <folder> <label>                             the states of <folder>/<V>/results.jsonl as column <label> of ledger.tsv; prints each case whose state changed. "FINDING": FVSjl
                                                                          differs now, or agrees only with the clean reference, where it agreed with FVS or the repaired FVS before

States: live (equal to FVS), repaired (equal to FVS with docs/patches only), live, not repaired (equal to FVS where the repaired FVS differs), insects, different, FVS stops, FVSjl stops, both stop. A change from live to any other state needs a named cause."""
import collections, csv, gzip, json, os, random, re, sqlite3, sys
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__)); FIADB = "/workspace/fia_restore/FIADB_FVS.db"; CASES = HERE + "/ledger_cases.jsonl.gz"; TABLE = HERE + "/ledger.tsv"
WOODLAND = {59, 62, 63, 64, 65, 66, 69, 106, 133, 134, 140, 143, 321, 322, 475, 756, 757, 758, 803, 810, 814, 829, 843, 867, 990}          # pinyon, junipers, mesquite, scrub oaks, mahogany, ...


def cns_of(key): return list(dict.fromkeys(re.findall(r"(?m)^STDIDENT *\n *(\S+)", key)))


def regime(con, cn):
    r = con.execute("SELECT SPECIES, DIAMETER FROM FVS_TREEINIT_COND WHERE STAND_CN = ?", (cn,)).fetchall(); n = len(r)
    if n == 0: return "bare"
    if sum(str(s or "").strip().lstrip("0").isdigit() and int(s) in WOODLAND for s, _ in r) * 2 >= n: return "woodland"
    if sum((d or 0) < 3 for _, d in r) * 2 > n: return "seedling"
    return "few" if n < 6 else "small" if n < 20 else "medium" if n < 60 else "dense"


def cases(): return [json.loads(l) for l in gzip.open(CASES, "rt")]


def choose(n, folders):
    con = sqlite3.connect(f"file:{FIADB}?mode=ro", uri=True); pool = collections.defaultdict(list); seen = set()
    for f in folders:
        for d in sorted(os.listdir(f)):
            if not os.path.exists(f"{f}/{d}/cases.jsonl"): continue
            for x in map(json.loads, open(f"{f}/{d}/cases.jsonl")):
                if x["id"] not in seen and "db" not in x: seen.add(x["id"]); x["regime"] = regime(con, x["stand"]); pool[x["variant"]].append(x)
    out = []
    for v in sorted(pool):
        rnd = random.Random("ledger-" + v); P = pool[v]; rnd.shuffle(P); have = collections.Counter(); kw = collections.Counter()
        rare = collections.Counter(k for x in P for k in set(x["keywords"]))
        for _ in range(min(n, len(P))):
            def gain(x):
                g = 6 / (1 + have[x["regime"]]) + 4 / (1 + have[x["form"], bool(x.get("stop"))]) + 2 / (1 + have[x["level"]]) + 5 * bool(x.get("insects")) / (1 + have["insects"])
                return g + sum(1 / rare[k] ** .3 for k in set(x["keywords"]) if not kw[k])
            x = max(P, key=gain); P.remove(x); out.append(x); have.update([x["regime"], (x["form"], bool(x.get("stop"))), x["level"]] + ["insects"] * bool(x.get("insects"))); kw.update(set(x["keywords"]))
    with gzip.GzipFile(CASES, "wb", mtime=0) as h: h.write("".join(json.dumps(x) + "\n" for x in out).encode())
    print(len(out), "cases;", collections.Counter(x["regime"] for x in out), collections.Counter(x["form"] for x in out), "insects", sum(bool(x.get("insects")) for x in out), "keywords", len({k for x in out for k in x["keywords"]}))


def make(folder):
    con = sqlite3.connect(f"file:{FIADB}?mode=ro", uri=True); by = collections.defaultdict(list)
    for x in cases(): by[x["variant"]].append(x)
    for v, L in by.items():
        d = f"{folder}/{v}"; os.makedirs(d, exist_ok=True); open(d + "/cases.jsonl", "w").write("".join(json.dumps(x) + "\n" for x in L)); cns = list(dict.fromkeys(c for x in L for c in [x["stand"], *cns_of(x["key"])]))
        if os.path.exists(d + "/stands.db"): os.remove(d + "/stands.db")
        out = sqlite3.connect(d + "/stands.db")
        for t in ("FVS_STANDINIT_COND", "FVS_TREEINIT_COND"):
            out.execute(con.execute("SELECT sql FROM sqlite_master WHERE name = ?", (t,)).fetchone()[0])
            for cn in cns:
                rows = con.execute(f"SELECT * FROM {t} WHERE STAND_CN = ? ORDER BY rowid", (cn,)).fetchall()
                if rows: out.executemany(f"INSERT INTO {t} VALUES ({','.join('?' * len(rows[0]))})", rows)
            out.execute(f"CREATE INDEX i_{t} ON {t}(STAND_CN)")
        out.commit(); out.close()


def record(folder, label):
    old = list(csv.DictReader(open(TABLE), delimiter="\t")) if os.path.exists(TABLE) else [dict(id=x["id"], variant=x["variant"], regime=x["regime"], form=x["form"] + ("+stop" if x.get("stop") else "")) for x in cases()]
    now = {}
    for v in sorted({r["variant"] for r in old}):
        p = f"{folder}/{v}/results.jsonl"
        for l in open(p) if os.path.exists(p) else (): x = json.loads(l); now[x["id"]] = x
    last = [k for k in old[0] if k not in ("id", "variant", "regime", "form", label)]; last = last[-1] if last else None; flips = collections.Counter()
    for r in old:
        x = now.get(r["id"]); r[label] = "not run" if x is None else x["by"] if x["state"] == "equal" or x.get("by") == "live, not repaired" else x["state"]
        if last and r[last] != r[label]: flips[r[last], r[label]] += 1; print(f"{'FINDING ' if r[last] in ('live', 'repaired', 'insects') and r[label] not in ('live', 'repaired', 'insects', 'not run') else ''}{r['id']:<12}{r['form']:<16}{r[last]} -> {r[label]}  {str((x or {}).get('first') or (x or {}).get('diff') or '')[:200]}")
    with open(TABLE, "w", newline="") as h: w = csv.DictWriter(h, list(old[0]), delimiter="\t", lineterminator="\n"); w.writeheader(); w.writerows(old)
    print(label, dict(collections.Counter(r[label] for r in old)), "changed from", last, {f"{a} -> {b}": n for (a, b), n in flips.items()})


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "choose": choose(int(a[1]), a[2:])
    elif a[0] == "make": make(a[1])
    elif a[0] == "record": record(a[1], a[2])
