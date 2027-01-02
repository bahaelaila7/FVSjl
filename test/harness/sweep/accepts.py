#!/usr/bin/env python3
"""accepts.py [processes]: runs every block of blocks.json alone, on one small stand for one cycle, in live FVS of each variant, and writes accepts.json: for each block the variants that
accept it (no FVS01 invalid keyword, no FVS11 extension that is not there, no stop of severity 3), and those in which FVS crashes or does not end.
accepts.py refused <folder of compose.py with a folder for each variant> [processes]: adds "refused" to each block: the variants in which the corrected FVS (FVS_REPAIRED) ignores one of its cards, with the errors.
Many blocks come from tests of such cards; others name a species number that only their own variant has. compose.py marks the cases that have one."""
import collections, concurrent.futures as cf, json, os, re, shutil, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cases
from blocks import VARIANTS

ORACLES = os.environ.get("FVS_ORACLES", "/workspace/.fvsup/oracles")


def run(variant, exe, db, body, tmp, limit=20):
    d = tempfile.mkdtemp(dir=tmp)
    try:
        os.link(db, d + "/stands.db"); open(d + "/s.key", "w").write(body)
        p = subprocess.run(["sh", "-c", f"ulimit -c 0; ulimit -f 100000; exec timeout {limit} {exe} --keywordfile=s.key"], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        out = open(d + "/s.out", errors="replace").read() if os.path.exists(d + "/s.out") else ""
        return p.returncode, out
    finally: shutil.rmtree(d, ignore_errors=True)


def variant_table(v, lib, pool, tmp):
    folder = f"{tmp}/{v}"; stands, _ = cases.make(v, 12, folder, 0); cn, year, trees, _ = min((s for s in stands if s[2] >= 8), key=lambda s: s[2]); exe = f"{ORACLES}/FVS{v.lower()}_up"
    def one(b):
        body = "\n".join(["STDIDENT", cn, cases.DATABASE, "NUMCYCLE         1.0", cases.move_years(b["cards"], year - (b["year"] or 1990)), "ECHOSUM", "PROCESS", "STOP", ""])
        rc, out = run(v, exe, folder + "/stands.db", body, tmp)
        return "x" if rc not in (0, 10, 20, 30) else "n" if rc == 30 or "FVS01" in out or "FVS11" in out else "y"
    return list(pool.map(one, lib))


def refused(folder, n):
    """The errors that a block adds to those of the stand alone."""
    import compose
    here = os.path.dirname(os.path.abspath(__file__)); acc = json.load(open(here + "/accepts.json")); stand = {}; exe = os.environ["FVS_REPAIRED"]; tmp = tempfile.mkdtemp(dir=folder)
    errors = lambda out: set(re.findall(r"(FVS\d\d) ERROR", out))
    def go(v, cards): c, y = stand[v]; return errors(run(v.lower(), f"{exe}/FVS{v.lower()}", f"{folder}/{v}/stands.db", "\n".join(["STDIDENT", c, cases.DATABASE, "NUMCYCLE         1.0", *cards, "ECHOSUM", "PROCESS", "STOP", ""]), tmp)[1])
    for v in cases.FOLDER: stand[v] = next((x["stand"], x["year"]) for x in map(json.loads, open(f"{folder}/{v}/cases.jsonl")) if x["trees"] >= 15 and x["kind"] != "library")
    alone = {v: go(v, []) for v in stand}
    todo = [(b, v) for v in stand for b in {b["cards"]: b for b in compose.library(v)}.values()]
    def one(t): b, v = t; return go(v, [compose.native(cases.move_years(cases.fitted(re.sub(r"(?m)^PROCESS *\n?", "", b["cards"]), v), stand[v][1] - (b["year"] or 1990)), v, [])]) - alone[v]
    with cf.ThreadPoolExecutor(n) as pool: res = list(pool.map(one, todo))
    for x in acc.values(): x.pop("refused", None)
    for (b, v), e in zip(todo, res):
        if e: acc[b["cards"]].setdefault("refused", {})[v] = sorted(e)
    with open(here + "/accepts.new", "w") as f: json.dump(acc, f, indent=0)
    os.replace(here + "/accepts.new", here + "/accepts.json"); shutil.rmtree(tmp, ignore_errors=True)
    print(len(todo), "pairs of block and variant,", sum(map(bool, res)), "with a card that FVS refuses;", len({b["cards"] for b, _ in todo}), "blocks,", sum("refused" in x for x in acc.values()), "refused in at least one variant;", dict(collections.Counter(x for e in res for x in e)))


if __name__ == "__main__" and sys.argv[1:2] == ["refused"]: refused(os.path.abspath(sys.argv[2]), int((sys.argv[3:] or [1])[0])); raise SystemExit
if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__)); lib = json.load(open(here + "/blocks.json")); n = int(sys.argv[1]) if len(sys.argv) > 1 else 5; res = {}
    tmp = tempfile.mkdtemp(dir=os.environ.get("SWEEP_TMP", "."))
    with cf.ThreadPoolExecutor(n) as pool:
        for v in VARIANTS:
            res[v.upper()] = variant_table(v.upper(), lib, pool, tmp); c = collections.Counter(res[v.upper()]); print(v.upper(), dict(c), flush=True)
    json.dump({b["cards"]: dict(accepts=[v for v in res if res[v][i] == "y"], crashes=[v for v in res if res[v][i] == "x"]) for i, b in enumerate(lib)}, open(here + "/accepts.json", "w"), indent=0)
    shutil.rmtree(tmp, ignore_errors=True)
