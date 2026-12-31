#!/usr/bin/env python3
"""Random scripts of calls of the FVS interface (base/apisubs.f, as rFVS uses it): stop points, changes of trees, species, fire data and variables from outside, added trees and activities.

    python3 interface.py <folder> <cases.jsonl> <FVS<v>.so> <n> [--seed s]    write <folder>/<id>/ (keyword file, trees, script.txt), run the shared library of FVS: trace.txt
    julia --project=... interface.jl <folder>                                 the same calls in FVSjl, compared: <folder>/results.txt

The stands are those of a folder of cases.py (forms database, files and added). build/library/api_driver.py says what the lines of a script mean."""
import argparse, json, os, random, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__)); DRIVER = os.path.abspath(HERE + "/../../../build/library/api_driver.py")
TREE = "tpa mort dbh dg ht htg crwdth cratio species age plot tcuft mcuft scuft bdft defect ptbalt mgmtcd plotsize bapctile id special kutkod".split()          # not wk6: a work array, of use only right after it is set
MULT = "baimult htgmult mortmult regdmult reghmult".split(); LIMIT = dict(maxht=60, maxdbh=20, minmort=.4, mortdia2=12, mcmind=7, bfmind=10, bftopd=8, mctopd=5, mcstmp=1.5, scfmind=11, spsiteindx=70)


def script(r, year, cyc):
    """Stop points in the order of the run, with looks and changes at each."""
    out = ["cmd --keywordfile=s.key", "stop 7 -1", "dims", "codes"]; yr = lambda: year + 10 * r.randint(0, cyc); cond = lambda: f"{r.choice([1, 2, 3])} {r.choice([0, 1])}"
    look = lambda: r.choice([["dims", "trees " + " ".join(r.sample(TREE, 6))], ["evmon"], ["species " + " ".join(r.sample([*MULT, *LIMIT], 4))], ["ffe"], ["svsdims", "svs"], ["stand", "codes"], ["trees tpa dbh ht cratio dg htg mort"]])
    acts = [lambda: f"addact {yr()} 223 {r.choice([40, 80])} 1 0 999 0 999", lambda: f"addact {yr()} 224 {r.choice([60, 150])} 0.9 0 999 0 999", lambda: f"addact {yr()} 226 60 1 0 99 0 99", lambda: f"addact {yr()} 228 {r.choice([0, 8])} {r.choice([5, 20])} {r.choice([.5, 1])} 0 0 0",
            lambda: f"addact {yr()} 94 0 {r.choice([.7, 1.5])}", lambda: f"addact {yr()} 97 0 0.5 0 999 0", lambda: f"addact {yr()} 98 0 1.2", lambda: f"addact {yr()} 430 3 200 90", lambda: f"addact {yr()} 250 0 1 2 3", lambda: f"addact {yr()} 77777"]
    change = [lambda: f"settree dbh {r.choice(['mul 1.1', 'add 0.3'])} {cond()}", lambda: f"settree tpa mul {r.choice([.8, 1.2])} {cond()}", lambda: f"settree ht add 1 {cond()}", lambda: f"settree cratio const 45 {cond()}", lambda: f"settree {r.choice(['dg', 'htg'])} mul 1.25 {cond()}",
              lambda: f"settree mort mul 2 {cond()}", lambda: f"settree special const 7 {cond()}", lambda: f"settree kutkod const 2 {cond()}", lambda: f"setspecies {r.choice(MULT)} mul {r.choice([.7, 1.3])} {cond()}", lambda: (lambda n: f"setspecies {n} const {LIMIT[n]} {cond()}")(r.choice(list(LIMIT))),
              lambda: f"setevmon {r.choice(['myflag', 'another', 'agmd', 'mpbprob'])} {r.choice([0, 1, 4.5])}", lambda: f"setffe fallyrs{r.randint(0, 4)} {r.choice(['mul 0.5', 'const 3'])} {cond()}", lambda: f"addtrees {r.choice([1, 3, 7])}", *acts]
    y = year
    for _ in range(r.randint(2, 7)):
        y = min(y + r.choice([0, 0, 10, 10, 20]), year + 10 * cyc); out.append(r.choice([f"stop {r.randint(1, 6)} {y}"] * 5 + ["stop -1 -1", f"stop {r.randint(1, 6)} -1", "run"]))
        for _ in range(r.randint(1, 5)): out += [r.choice(change)()] if r.random() < .55 else look()
        if r.random() < .2: out += ["settree wk6 const 0", f"settree wk6 const 0.5 {cond()}", f"addact {y} 227 1 -1"]          # as fvsCutNow of rFVS
    return out + look() + ["finish", "summary"]


def main():
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("cases"); a.add_argument("library"); a.add_argument("n", type=int); a.add_argument("--seed", type=int, default=1); a = a.parse_args(); n = bad = 0
    L = [x for x in map(json.loads, open(a.cases)) if x["form"] in ("database", "files", "added") and not x.get("insects") and "\nDEBUG" not in "\n" + x["key"]]; rnd = random.Random(f"{a.seed}/{a.cases[-20:]}"); rnd.shuffle(L)
    for x in L[:a.n]:
        d = os.path.abspath(f"{a.folder}/{x['id']}"); r = random.Random(f"{a.seed}/{x['id']}"); cyc = next((int(float(l[10:20])) for l in x["key"].split("\n") if l[:8].upper() == "NUMCYCLE" and l[10:20].strip()), 1); t = "\n".join(script(r, x["year"], cyc)) + "\n"
        for q in (d, d + "/ref"):
            os.makedirs(q); shutil.copy(x.get("db", os.path.dirname(os.path.abspath(a.cases)) + "/stands.db"), q + "/stands.db")
            for f, s in {**x.get("files", {}), "s.key": x["key"], "script.txt": t}.items(): open(f"{q}/{f}", "w").write(s)
        open(d + "/variant", "w").write(x["variant"])
        p = subprocess.run(["bash", "-c", f"ulimit -c 0; ulimit -f 400000; exec timeout 120 {sys.executable} {DRIVER} {os.path.abspath(a.library)} script.txt"], cwd=d + "/ref", stdout=open(d + "/ref/trace.txt", "wb"), stderr=subprocess.PIPE)
        open(d + "/ref/status", "w").write(str(p.returncode)); n += 1; bad += p.returncode != 0
    print(n, "scripts,", bad, "in which FVS stops")


if __name__ == "__main__": main()
