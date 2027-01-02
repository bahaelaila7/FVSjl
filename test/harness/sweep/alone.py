#!/usr/bin/env python3
"""alone.py <folder with FVS<v>> <folder of sweep.py or run_sweep.py> [<runs>]: a stand that comes later in a run has to give the same tables as the stand alone. Needs no second program: each run with several stands is taken apart,
and every stand but the first runs by itself in the same program. What differs was left by the stand before. One thing is meant to stay: the seed of a RANNSEED
card (base/rann.f) and of BRSEED of the blister rust model (wpbr/brann.f) is valid for the later stands too, so the stand gets it. RANNSEED within the other insect models is their own and ends with the stand. The program is the corrected FVS, which the sweep compares with FVSjl. Runs with insect models need their programs: FVS_INSECTS=<folder>. Writes alone.jsonl into the folder and prints the differences."""
import collections, glob, json, os, random, re, sqlite3, subprocess, sys, tempfile

MODEL = re.compile(r"(?ms)^(?:DFB|MPB|DFTM|WSBW|BRUST)\b.*?^END\b[^\n]*\n")


def run(exe, key, x, stands, d):
    """(exit status, {number of the stand: {table: rows}}, stands) of a run."""
    os.makedirs(d); os.link(stands, d + "/stands.db")
    for f, t in {**x.get("files", {}), "s.key": key}.items(): open(f"{d}/{f}", "w").write(t)
    rc = subprocess.run(["bash", "-c", f"ulimit -c 0; ulimit -f 200000; exec timeout 60 {exe} --keywordfile=s.key"], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode; out = collections.defaultdict(dict)
    if not os.path.exists(d + "/out.db"): return rc, out, 0
    c = sqlite3.connect(d + "/out.db"); c.text_factory = lambda b: b.decode("latin1"); names = [r[0] for r in c.execute("select name from sqlite_master where type = 'table'")]
    order = [a for a, in c.execute("select CaseID from FVS_Cases order by rowid")] if "FVS_Cases" in names else []
    for t in names:
        cols = [r[1] for r in c.execute(f"pragma table_info({t})")]
        if t in ("FVS_Cases", "FVS_Error") or "CaseID" not in cols: continue
        for r in c.execute(f"select * from {t} order by rowid"):
            r = dict(zip(cols, r)); i = r.pop("CaseID"); out[order.index(i) if i in order else -1].setdefault(t, []).append(r)
    return rc, out, len(order)


def differences(exe, x, stands, d):
    """(number of stands, [(stand, table, column, year, in the run, alone)]) of a case."""
    *parts, _ = re.split(r"(?m)(?<=^PROCESS)\n", x["key"].rstrip("\n")); rc, A, n = run(exe, x["key"], x, stands, d + "/all"); bad = []
    if n != len(parts): return n, bad                                                       # the program stopped, or a stand was not read
    for i in range(1, n):
        before = "\n".join(parts[:i]) + "\n"; seed = re.findall(r"(?m)^RANNSEED.*\n", MODEL.sub("", before))[-1:]; rust = re.findall(r"(?m)^BRSEED.*\n", before)[-1:]
        key = re.sub(r"(?m)^(?=NUMCYCLE)", "".join(seed), parts[i], count=1); key = re.sub(r"(?m)^(BRUST.*\n)", lambda m: m[1] + "".join(rust), key, count=1)
        r1, B, m = run(exe, key + "\nSTOP\n", x, stands, f"{d}/{i}")
        if m != 1: bad.append((i, "alone", f"exit status {r1}", m)); continue
        for t in sorted({*A[i], *B[0]}):
            p, q = A[i].get(t, []), B[0].get(t, []); first = {}
            if len(p) != len(q): bad.append((i, t, "rows", len(p), len(q))); continue
            for y, z in zip(p, q):
                for k in y:
                    if y[k] != z.get(k): first.setdefault(k, (y.get("Year"), y[k], z.get(k)))
            bad += [(i, t, k, *w) for k, w in list(first.items())[:4]]
    return n, bad


if __name__ == "__main__":
    exe, folder = map(os.path.abspath, sys.argv[1:3]); X = []; INSECTS = os.environ.get("FVS_INSECTS")
    for f in sorted({*glob.glob(folder + "/*/cases.jsonl"), *glob.glob(folder + "/*/*/cases.jsonl")}):
        X += [(os.path.dirname(f) + "/stands.db", x) for x in map(json.loads, open(f)) if len(re.findall(r"(?m)^PROCESS", x["key"])) > 1 and not x.get("stop") and (INSECTS or not x.get("insects")) and "DSNOUT" in x["key"]]
    random.Random(7).shuffle(X); X = X[:int(sys.argv[3])] if len(sys.argv) > 3 else X; stands = cases = 0
    with open(folder + "/alone.jsonl", "w") as h:
        for db, x in X:
            with tempfile.TemporaryDirectory(dir=folder) as d: n, bad = differences(f"{INSECTS if x.get('insects') else exe}/FVS{x['variant'].lower()}", x, os.path.realpath(db), d)
            stands += max(0, n - 1); cases += bool(bad); h.write(json.dumps(dict(id=x["id"], stands=n, diff=bad)) + "\n"); h.flush(); bad and print(x["id"], *bad[:3], sep="\n    ")
    print(len(X), "runs,", stands, "later stands;", cases, "runs with a difference")
