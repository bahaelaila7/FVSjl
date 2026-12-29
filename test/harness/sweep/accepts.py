#!/usr/bin/env python3
"""accepts.py [processes]: runs every block of blocks.json alone, on one small stand for one cycle, in live FVS of each variant, and writes accepts.json: for each block the variants that
accept it (no FVS01 invalid keyword, no FVS11 extension that is not there, no stop of severity 3), and those in which FVS crashes or does not end."""
import collections, concurrent.futures as cf, json, os, shutil, subprocess, sys, tempfile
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


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__)); lib = json.load(open(here + "/blocks.json")); n = int(sys.argv[1]) if len(sys.argv) > 1 else 5; res = {}
    tmp = tempfile.mkdtemp(dir=os.environ.get("SWEEP_TMP", "."))
    with cf.ThreadPoolExecutor(n) as pool:
        for v in VARIANTS:
            res[v.upper()] = variant_table(v.upper(), lib, pool, tmp); c = collections.Counter(res[v.upper()]); print(v.upper(), dict(c), flush=True)
    json.dump({b["cards"]: dict(accepts=[v for v in res if res[v][i] == "y"], crashes=[v for v in res if res[v][i] == "x"]) for i, b in enumerate(lib)}, open(here + "/accepts.json", "w"), indent=0)
    shutil.rmtree(tmp, ignore_errors=True)
