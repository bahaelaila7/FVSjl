#!/usr/bin/env python3
"""Goldens of test/integration/test_api.jl from the shared libraries of Fortran FVS.

    python3 make_goldens.py <dir of FVS<v>.so> [case ...]

Writes <v>_{a,f,m,s}.key, scripts/<script>.txt (the calls; build/library/api_driver.py says what they mean) and <v>_<script>.txt.gz: what
the calls returned and what the run wrote, in the short form of `shorten`. The libraries are those of the FVS makefile (bin/makefile, FVS<v>.so).
Values that these corrections change come from the repaired reference (test/harness/sweep/reference), built as the libraries FVS<v>.so:
htgf_size_cap_copies, metric_evldx_constants, metric_thinht_heights, unapplied_apisubs_small_faults, cuts_cut_code_reset, cuts_mortality_after_cuts."""

import gzip
import hashlib
import os
import re
import shutil
import sqlite3
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DRIVER = HERE.parents[2] / "build" / "library" / "api_driver.py"
NOT_API = {"fvsbrucedemars_", "fvshannbare_", "fvsoldfst_", "fvsoldgro_", "fvsoldsec_", "fvssierralog_", "fvsstd_", "fvsvol_"}  # routines of FVS and NVEL

# ── the stands: a (two stands, thinned), f (fire, SVS), m (tree lists, multiplier cards, a conditional thin), s (SVS, FVS_Summary2)
SITE = {"ie": ["STDINFO        118.0     570.0      60.0     315.0      30.0      34.0"],
        "sn": ["SITECODE          63      60.", "STDINFO        80106   231Dd        60.0     315.0      30.0       7.0"],
        "cs": ["STDINFO          905                60.0     315.0      30.0      10.0       40.", "SITECODE          19        60"],
        "bc": ["STDINFO        101.0       1.0       0.0     315.0      30.0      45.0"],
        "oc": ["STDINFO        711.0     452.0      60.0     315.0      30.0      35.0"]}
FMT = ["TREEFMT", "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,", "T52,I2,T66,5I1,T54,7I1,T75,F3.0)"]
EV = ["COMPUTE            0", "MYBBA = BBA", "MYABA = ABA", "MYTPA = BTPA", "END"]


def kw(k, *a):
    return k.ljust(10) + "".join(str(x).rjust(10) for x in a)


def stand(v, name, extra, first=True, ncyc=4):
    s = ([] if first else ["REWIND           2.0"]) + ["STDIDENT", name, "DESIGN                                        11.0       1.0"] + SITE[v]
    return s + [kw("INVYEAR", "1990.0"), kw("NUMCYCLE", f"{ncyc}.0")] + extra + ([] if v == "bc" else FMT) + ["TREEDATA", "PROCESS", ""]


def keys(v):
    thin = [kw("THINBBA", "2000.0", "80.0")]
    if v == "oc":                                                           # without tripling, where OC grows its trees in ORGANON's own step
        return {"m": ["NOAUTOES"] + stand(v, "S248112  API MULT", ["NOTRIPLE", kw("TIMEINT", "3", "10.0"), "TREELIST           0", "ECHOSUM"]) + ["STOP"],
                "f": ["NOAUTOES"] + stand(v, "S248112  API FIRE", ["NOTRIPLE", "TREELIST           0", "ECHOSUM", "FMIN", kw("SIMFIRE", "2005", "4.0", "3", "60.0", "1", "60.0"), "END"]) + ["STOP"]}
    return {"a": ["NOAUTOES"] + stand(v, "S248112  API ONE", EV + thin + ["STRCLASS           1", "ECHOSUM"])
            + stand(v, "S248113  API TWO", ["ECHOSUM", "NOTRIPLE"], False, 3) + ["STOP"],
            "f": ["NOAUTOES"] + stand(v, "S248112  API FIRE", EV + thin + ["ECHOSUM", "SVS                1", "FMIN", "SIMFIRE         2010", "END"]) + ["STOP"],
            "m": ["NOAUTOES"] + stand(v, "S248112  API MULT", EV + ["TREELIST           0", "ECHOSUM", "CUTLIST            0", kw("BAIMULT", "2000.0", "0.0", "1.2"),
                  kw("MORTMULT", "2010.0", "0.0", "1.5", "0.0", "30.0"), "IF", "MYFLAG GT 0", "THEN", kw("THINBBA", "0.0", "60.0"), "ENDIF"]) + ["STOP"],
            "s": ["NOAUTOES"] + stand(v, "S248112  API SUM2", ["ECHOSUM", "SVS                1", "FMIN", "END", kw("THINBBA", "2010.0", "60.0"),
                  "DATABASE", "DSNOUT", "out.db", "SUMMARY            2", "END"]) + ["STOP"]}


# ── the calls
def loop(n, commands):
    return (commands + ["run"]) * n


FULL = "dims codes stand svsdims trees species evmon".split()
LOOK = ["dims", "trees tpa mort dbh dg ht htg crwdth cratio species plot tcuft bdft ptbalt bapctile id kutkod mgmtcd", "evmon bba btpa aba rtpa myflag mybba"]
SDI = "evmon bsdimax bsdi bsdi2 asdimax asdi asdi2"
ACTS = """228 0 20 1 0 0 0|223 70 0.9 0 999 0 999|94 0 1.5|200 0 100|80 3|99|33 1|77777|201 1|232 1|248 1|97 0 0.5 0 999 0|98 0 1.2|110 0 1.3
222 40 1 0 999 0 999|2004 1|427 4 100|430 3 200 90|250 0 1 2 3""".replace("\n", "|").split("|")
SCRIPTS = {
    "get_a": ["codes", "dims", "cmd --keywordfile={v}_a.key", "codes", "stop -1 -1"] + loop(20, FULL) + ["finish", "summary", "dims"],
    "get_f": ["cmd --keywordfile={v}_f.key", "stop -1 -1"] + loop(14, FULL + ["ffe", "svs"]) + ["finish", "summary"],
    "misc": ["cmd --keywordfile={v}_a.key", "dims", "speciescodes", "units", "faults", "stop 7 -1", "faults", "addact 1990 200 1 2", "run", "stop 2 2000",
             "dims", "faults", "cvariants", "cut 0.5", "stand", "summary", "finish", "summary", "closefile {v}_a.out"],
    "set_trees": ["cmd --keywordfile={v}_m.key", "stop 7 -1", "settree dbh mul 1.1 2 0", "settree cratio const 45 5 1", "setspecies spsiteindx add 5",
                  "setspecies spsdi mul 0.9", "settree tpa mul 1.2 3 0", "stop 1 1990", *LOOK, "settree dbh add 0.3 4 1", "stop 2 1990", *LOOK, SDI, "stop 3 1990",
                  "settree tpa mul 0.8 3 1", "stop 4 1990", *LOOK, SDI, "settree special const 7 3 0", "stop 5 1990", *LOOK, "settree dg mul 1.25 2 1",
                  "settree htg add 0.5 2 1", "settree mort mul 2 3 0", "settree tpa mul 0.9 4 0", "trees tpa mort dg htg", "stop 6 1990", *LOOK,
                  "settree ht add 1 6 2", "settree tpa mul 1.1 5 0", "stop 1 2000", *LOOK, "finish", "summary"],
    "add_trees": ["cmd --keywordfile={v}_m.key", "stop 1 2000", "addtrees 5", *LOOK, "stop 2 2000", *LOOK, "stop 5 2000", "addtrees 7", *LOOK, "stop 6 2000",
                  "addtrees 3", *LOOK, "stop 1 2010", *LOOK, "trees", "stop 3 2010", "addtrees 4", *LOOK, "run", *LOOK, "finish", "summary"],
    "set_species": ["cmd --keywordfile={v}_m.key", "stop 1 1990", "species", "setspecies baimult mul 1.3", "setspecies reghmult mul 1.2 2 1",
                    "setspecies regdmult mul 0.7", "setspecies htgmult mul 0.8 3 1", "setspecies mortmult mul 1.6", "setspecies mortdia2 const 12",
                    "setspecies maxht const 60 3 0", "setspecies maxdbh const 20 4 0", "setspecies minmort const 0.4 4 0", "species", "stop 5 1990", "species",
                    *LOOK, "stop 6 1990", "species", "stop 1 2000", "species", "stop 5 2000", "species", *LOOK, "setspecies mcstmp const 1.5 2 0",
                    "setspecies mctopd const 5 2 1", "setspecies mcmind const 7", "setspecies bfmind const 10", "setspecies bftopd const 8",
                    "setspecies scfmind const 11", "setspecies bfmeth const 10", "setspecies spccf const 3", "stop 1 2010", "species", *LOOK,
                    "setspecies mortmult const 1", "setspecies baimult const 1", "stop 5 2010", "species", *LOOK, "stop 5 2020", "species", "finish", "summary"],
    "set_evmon": ["cmd --keywordfile={v}_m.key", "stop 1 2000", "setevmon myflag 1", "setevmon bba 11", "setevmon agmd 3", "setevmon mpbprob 0.25",
                  "setevmon ascLass 2", "evmon", "stop 2 2000", "evmon", "setevmon another 4.5", "setevmon MYOTHER 3", "evmon", "stop 3 2000", "evmon",
                  "stop 1 2010", "setevmon myflag 0", "evmon", "stop 5 2010", "evmon", "finish", "evmon", "summary"],
    "set_ffe": ["cmd --keywordfile={v}_f.key", "stop 1 2000", "ffe", "setffe fallyrs1 const 2", "setffe fallyrs0 const 3 2 0", "setffe fallyrs4 mul 0.5",
                "setevmon shrubwt 1.5", "setevmon herbwt 0.4", "ffe", "evmon shrubwt herbwt", "setsvs xloc add 1 3 0", "stop 6 2010", "ffe", "evmon", "svs",
                "setsvs snagfdir const 90 2 0", "setsvs cwdlen mul 0.5", "setsvs objindex add 0", "setsvs snagwt1 mul 2", "svs snagfdir cwdlen snagwt1",
                "stop 5 2020", "svs", "evmon", "finish", "summary"],
    "activities": ["cmd --keywordfile={v}_m.key", "stop 7 -1", "addact 1990 228 0 5 1", "addact 1980 228", "addact 2030 228", "stop 1 2000", "addact 1995 228",
                   "addact 0 228", *("addact 2000 " + a for a in ACTS), "stop 3 2000", *LOOK, "addact 2010 226 60 1 0 99 0 99", "stop 3 2010", *LOOK, "finish",
                   "addact 2000 228", "summary"],
    # as rFVS's fvsCutNow: the share of each record in wk6, then a THINPRSC with the cut code -1
    "cut_now": ["cmd --keywordfile={v}_m.key", "stop 2 2000", "settree wk6 const 0", "settree wk6 const 0.5 3 0", "addact 2000 227 1 -1", "stop 3 2000", *LOOK,
                "stop 1 -1", "settree wk6 const 0", "settree wk6 const 1.5 4 1", "settree wk6 const -0.5 4 2", "settree wk6 const 0.3 4 3", "addact 2005 227 0.2 -1",
                "addact 2010 227 0.2 -1", "stop 3 -1", *LOOK, "stop 6 -1", *LOOK, "finish", "summary"],
    # the -1 stays in force for the thinnings that follow in the same cycle: from below, by diameter class, from above
    "cut_then": ["cmd --keywordfile={v}_m.key", "stop 2 1990", "settree wk6 const 0", "settree wk6 const 0.5 3 0", "addact 1990 227 1 -1",
                 "addact 1990 223 200 1 0 999 0 999", "stop 3 1990", *LOOK, "stop 2 2000", "settree wk6 const 0", "settree wk6 const 0.2 3 0", "addact 2000 227 1 -1",
                 "addact 2000 228 8 12 0.5 0 0 0", "addact 2000 224 150 1 0 999 0 999", "stop 3 2000", *LOOK, "finish", "summary"]}
CASES = [(v, s) for v in SITE if v != "oc" for s in SCRIPTS]
# What the caller changes at a stop point against what FVS still has there. "kept": BGMD, AGMD, the row before thinning of FVS_Summary2 and FMPROB (SVS) are
# of the last DENSE, SDICLS and FMSDIT. "first_cut": WK2 after a cut in the first cycle. "burned": FMKILL's negative ICR, which a new crown
# ratio replaces. "oc_growth" and "oc_burned": at stop point 5 UPDATE and CROWN are to come.
GROW, GROW6 = "trees tpa dbh ht cratio dg htg mort", "trees tpa dbh ht dg htg mort"      # (6: docs/testing/FINAL_SWEEP.md, known differences)
LATE = {
    "kept": ["cmd --keywordfile={v}_s.key", "stop 1 2000", "settree tpa mul 1.2 3 1", "settree dbh add 0.5 2 0", "stop 2 2000", "evmon bgmd bba btpa", "stop 3 2000",
             "evmon agmd aba", "stop 1 2010", "addtrees 5", "stop 2 2010", "evmon bgmd bba", "stop 3 2010", "evmon agmd aba", "svs cwdwt", "stop 1 2020",
             "evmon bgmd", "addtrees 3", "stop 3 2020", "svs cwdwt", "finish", "summary"],
    "first_cut": ["cmd --keywordfile={v}_m.key", "stop 2 1990", "trees mort", "addact 1990 228 0 5 1", "stop 3 1990", "trees mort tpa dg", "stop 4 1990", "trees mort",
                  "stop 5 1990", "trees mort", "finish", "summary"],
    "burned": ["cmd --keywordfile={v}_f.key", "stop 5 2010", "trees cratio", "settree cratio const 45 2 0", "trees cratio", "stop 6 2010", "trees cratio",
               "settree cratio mul 0.9 3 1", "trees cratio", "stop 1 2020", "trees cratio dbh", "finish", "summary"]}
OC = {
    "oc_growth": ["cmd --keywordfile={v}_m.key", "stop 5 1990", GROW, "settree dg mul 1.25 3 0", "settree cratio const 45 4 1", GROW, "stop 6 1990", GROW6, "stop 5 2000",
                  "settree ht add 1 6 2", "settree dbh add 0.2 5 0", "settree dg mul 1.1 4 3", "settree htg add 0.5 2 1", GROW, "stop 6 2000", GROW6, "stop 1 2010", GROW,
                  "stop 5 2010", "addtrees 3", GROW, "settree dg mul 1.2 2 0", GROW, "stop 6 2010", GROW6, "finish", "summary"],
    "oc_burned": ["cmd --keywordfile={v}_f.key", "stop 5 2005", GROW, "settree dg mul 1.1 2 0", GROW, "settree cratio const 40 3 0", GROW, "stop 1 2010", GROW,
                  "finish", "summary"]}
CASES += [(v, s) for v in SITE if v != "oc" for s in LATE] + [("oc", s) for s in OC]
SCRIPTS |= LATE | OC


# ── running and shortening
def inputs(v, d):
    for f in HERE.glob(f"{v}*.key"):
        shutil.copy(f, d)
    for k in keys(v):
        shutil.copy(HERE / f"{v}.tre", f"{d}/{v}_{k}.tre")


def sha(text):
    return hashlib.sha1(text.encode("latin-1", "replace")).hexdigest()[:10]


def shorten(line):
    """A line of the trace with more than eight words: its first three, the number of the others and their hash."""
    w = line.split(" ")
    return line if len(w) <= 8 else " ".join([*w[:3], str(len(w) - 3), sha(" ".join(w[3:]))])


def files(d, tables=False):
    """The text the run wrote: .sum line by line, of the others the hash; dates, times and versions masked."""
    out = []
    for p in sorted(Path(d).iterdir()):
        if p.suffix not in (".sum", ".out", ".trl"):
            continue
        t = re.sub(r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}", "#", p.read_text("latin-1"))
        ls = [x.rstrip() for x in t.split("\n")]
        out += [f"file {p.name} {len(ls)} {sha(chr(10).join(ls))}"] + (ls if p.suffix == ".sum" else [])
    return out + summary2(f"{d}/out.db", tables)


def summary2(db, tables=False):
    """The rows of FVS_Summary2, its numbers as the bits of a double; `tables`: of the other tables the number and the hash of the rows."""
    if not os.path.isfile(db):
        return []
    con = sqlite3.connect(db)
    f = lambda x: x if isinstance(x, str) else "null" if x is None else struct.pack(">d", float(x)).hex()
    out = []
    for n in [r[0] for r in con.execute("select name from sqlite_master where type = 'table' order by name")]:
        full = n.startswith("FVS_Summary2")
        if full or tables and n != "FVS_Cases":
            rows = [" ".join([n, *map(f, r[1:])]) for r in con.execute(f'select * from "{n}" order by rowid')]
            out += rows if full else [f"table {n} {len(rows)} {sha(chr(10).join(rows))}"] if rows else []
    return out


def run_case(v, s, lib, d):
    inputs(v, d)
    script = [x.replace("{v}", v) for x in SCRIPTS[s]]
    Path(d, "script.txt").write_text("\n".join(script) + "\n")
    sh = f"ulimit -c 0; ulimit -f 400000; exec timeout 900 {sys.executable} {DRIVER} {lib} script.txt"
    r = subprocess.run(["bash", "-c", sh], cwd=d, stdout=open(f"{d}/trace", "wb"), stderr=subprocess.PIPE)
    trace = Path(d, "trace").read_text("latin-1").splitlines()
    if not trace:
        raise SystemExit(f"{v} {s}: the driver did not run: {r.stderr.decode()[-300:]}")
    return "\n".join([*map(shorten, trace), *([] if r.returncode == 0 else [f"rc {r.returncode}"]), *files(d)]) + "\n"


def main():
    import tempfile

    libs, want = Path(sys.argv[1]).resolve(), sys.argv[2:]
    (HERE / "scripts").mkdir(exist_ok=True)
    for s, l in SCRIPTS.items():
        (HERE / "scripts" / f"{s}.txt").write_text("\n".join(l) + "\n")
    for v in SITE:
        for k, l in keys(v).items():
            (HERE / f"{v}_{k}.key").write_text("\n".join(l) + "\n")
    for v, s in CASES:
        if want and f"{v}_{s}" not in want:
            continue
        with tempfile.TemporaryDirectory() as td:
            t = run_case(v, s, libs / f"FVS{v}.so", td)
        with open(HERE / f"{v}_{s}.txt.gz", "wb") as f:
            f.write(gzip.compress(t.encode(), 9, mtime=0))
        print(v, s, len(t))


if __name__ == "__main__":
    main()
