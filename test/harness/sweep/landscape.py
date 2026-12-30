#!/usr/bin/env python3
"""Random landscape runs (PPE): several stands, policies, neighbours, splits, and the Westwide Pine Beetle.

    python3 landscape.py <folder> <n> [--seed s]           write <folder>/<id>/e.key, e.tre and run the reference programs
    julia --project=... landscape.jl <folder>              run FVSjl on them and compare: <folder>/results.txt

The reference is FVS of 2014, the last version with PPE (test/fixtures/ppe/land/make_goldens.py); what has changed in FVS since then and has nothing to do with PPE is taken out of both
reports (test/ppe_land_tools.jl). The cards of the stands are therefore the ones that work alike in both. Volumes cannot be compared."""
import argparse, concurrent.futures, os, random, shutil, subprocess

HERE = os.path.dirname(os.path.abspath(__file__)); LAND = os.path.abspath(HERE + "/../../fixtures/ppe/land"); BEETLE = os.path.abspath(HERE + "/../../fixtures/wwpb_ppin")
PROGRAMS = os.environ.get("FVS_PPE", "/workspace/.fvsup/tmp/ppe1227"); REPAIRED = os.environ.get("FVS_PPE_REPAIRED", "/workspace/.postswap/sweep-final/refppe"); BM = os.environ.get("FVS_PPE_BEETLE", "/workspace/.fvsup/tmp/ppbmp/FVSppbmp")
SITE = dict(ec=("606.0", "CWS222"), bm=("616.0", "CWG113"), ie=("118.0", "520.0"), kt=("11401016", "570.0"), so=("601.0", "CPS111"))
FMT = "TREEFMT\n(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,\nT52,I2,T66,5I1,T54,7I1,T75,F3.0)"
card = lambda k, *a: k.ljust(10) + "".join(str(x).rjust(10) for x in a)
one = lambda r, *f: r.choice(f)()


def expression(r, own):
    """An expression of a policy over the variables of the stands, sometimes with a variable that the stands define."""
    v = lambda: r.choice(["BBA", "BTPA", "ABA", "ATPA", "RBDFT", "RTPA", "BCCF", "BSDI", "AGE", "BTOPHT", "BADBH"] + (["XA"] if own else []))
    return one(r, lambda: v(), lambda: f"{v()}-{v()}", lambda: f"{v()}+{v()}*{r.choice(['.5', '2', '.1'])}", lambda: f"MAX({v()},{v()})", lambda: f"10-{v()}/50")


def activity(r, y0, step, cyc):
    y = r.choice([0, 0, y0 + step, y0 + step * r.randint(0, cyc), y0 + step * r.randint(1, cyc) - 3, r.randint(1, cyc)])
    return one(r, lambda: card("THINBBA", y, f"{r.choice([20, 40, 60, 90, 120])}.0"), lambda: card("THINATA", y, f"{r.choice([40, 100, 150])}.0"), lambda: card("THINABA", y, f"{r.choice([30, 60])}.0"),
               lambda: card("THINBTA", y, f"{r.choice([40, 157])}.0", r.choice(["1.0", ".8"])), lambda: card("THINDBH", y, "", "", r.choice([.2, .3, .9])), lambda: card("BAIMULT", y, 0, r.choice([.7, 1.5, 2.0])),
               lambda: card("HTGMULT", y, 0, r.choice([.7, .9, 1.2])), lambda: card("MORTMULT", y, 0, r.choice([.5, 3.0])), lambda: card("FIXMORT", y, 0, r.choice([.2, .3])), lambda: card("FIXDG", y, 0, 1.5),
               lambda: card("SPECPREF", y, r.randint(1, 8), r.choice([500, -99])), lambda: card("CRNMULT", y, 0, r.choice([.5, 1.2])), lambda: card("RESETAGE", y or y0, "25.0"),
               lambda: card("THINBBA", y) + "  PARMS(BBA*0.6)", lambda: card("COMPUTE", y) + "\nXB = BBA*2\nEND")


def trees(v, r):
    out = []
    for l in open(f"{LAND}/{v}pp.tre").read().replace("\r", "").split("\n"):
        if len(l) > 40 and r.random() < .15: continue
        if len(l) > 40 and l[36:39].strip().isdigit() and r.random() < .6: l = f"{l[:36]}{min(999, max(1, int(int(l[36:39]) * r.uniform(.5, 1.6)))):03d}{l[39:]}"
        out.append(l)
    return "\n".join(out)


def harvest(v, r):
    y0, step, cyc, n = r.choice([1990, 1990, 1990, 2005]), r.choice([10, 10, 5]), r.randint(2, 6), r.randint(2, 7); own = r.random() < .4; labels = r.choice([["ALL"], ["ALL"], ["NORTH", "SOUTH"], ["NORTH", "SOUTH", "EAST"]])
    k = [card("STARTYR", y0), card("MSTRINT", "", step), card("MSTRCYCS", cyc)]; names = [f"STAND{i}" for i in range(1, n + 1)]
    if r.random() < .5:
        k += ["AREALOCS"] + [f"{s:<26}{r.choice([5, 10, 20, 35, 80]):10.1f}{r.randint(0, 5) * 10:10.1f}{r.randint(0, 5) * 5:10.1f}" for s in names] + ["-999"]
        if r.random() < .7: k += [card("NEIGHBOR", *r.choice([[], ["", .5]]))] + [f"{a:<26}{b:<26}{r.choice([1, 4, 5]):10.1f}" for a, b in (r.sample(names, 2) for _ in range(r.randint(1, 2 * n)))] + ["-999"]
        if r.random() < .6: k += [card("MXCLRCUT", f"{r.choice([10, 25, 40])}.0")]
        if r.random() < .5: k += [card("DEFCCUT", f"{r.choice([10, 30])}.0", f"{r.choice([50, 100])}.0")]
        if r.random() < .3: k += ["RDACCESS"] + [f"{s:<26}{r.choice([.5, 1, 3]):10.1f}" for s in names if r.random() < .8] + ["-999"]
    if r.random() < .15: k += ["CMUNIT"]
    if r.random() < .3: k += [card("NBDENEFF", r.choice(["0.5", "20.0"]))]
    if r.random() < .25: k += [card("INTERACT", y0 + step * r.randint(0, cyc))]
    if r.random() < .3: k += [r.choice(["EXACT", "NOTEXACT"])]
    for i, lab in enumerate(labels if len(labels) > 1 else ["ALL"] * r.choice([0, 1, 1, 1, 1]), 1):
        k += [card("MSPOLICY", i, r.choice([1, 1, 1, 2]), *r.choice([[], [], ["1.0"], ["7.0"]])), f"MSPLABEL= {lab}", "TARGET= " + r.choice([str(r.choice([20, 60, 120, 250, 700])), "120+OLDTARG*.1", "AVBBA*.5", "AVBTPA*.05+AVBBA", "TOTALWT/10+MSPERIOD/2"])]
        if r.random() < .8: k += ["PRIORITY= " + expression(r, own)]
        if r.random() < .8: k += ["CREDIT= " + r.choice(["BBA-ABA", "RTPA", "RTCUFT", "SELECTED * BBA", expression(r, own)])]
        k += ["END"]
    for i, s in enumerate(names):
        k += [card("ADDSTAND", *r.choice([[], [], [], ["3.0"]]))] + (["REWIND           2.0"] if i else []) + ["STDIDENT", f"{s:<26} case", "NOAUTOES"] + (["NOTRIPLE"] if r.random() < .6 else [])
        k += [card("DESIGN", "", "", "", "", f"{r.choice([6, 8, 11, 14])}.0", "1.0"), card("STDINFO", *SITE[v], f"{r.choice([60, 60, 90])}.0", f"{r.choice([0, 135, 315])}.0", f"{r.choice([0, 30, 60])}.0", "34.0"), card("INVYEAR", y0), card("NUMCYCLE", r.choice([cyc] * 4 + [max(1, cyc - 1), cyc + 1]))]
        if v == "bm": k += [card("SDIMAX", "ALL", "600.0")]      # one default has changed since 2014
        if r.random() < .2: k += ["MGMTID", r.choice(["M1", "M2"])]
        if own: k += ["COMPUTE            0", f"XA = BBA*{r.choice(['.1', '.5', '2'])}", "END"]
        if r.random() < .9: k += ["SPLABEL", ", ".join(r.sample(labels, r.randint(1, len(labels))))]
        cond = r.choice(["SELECTED EQ 1"] * 5 + ["CYCLE EQ 2", "CYCLE EQ 2 OR CYCLE EQ 3", "BBA GT 100", f"YEAR EQ {y0 + step}"]); delay = lambda: r.choice(["0.0", "0.0", "0.0", "5.0", "10.0"])
        alt = lambda: (["AGPLABEL", r.choice(labels)] if r.random() < .15 else []) + [one(r, lambda: card("THINBBA", delay(), r.choice(["", "20.0", "40.0", "80.0"])), lambda: card("THINATA", delay(), "50.0"), lambda: card("THINABA", delay(), "30.0"), lambda: card("THINBTA", delay(), "40.0", "1.0")) for _ in range(r.choice([1, 1, 2]))]
        k += ["IF", cond, "THEN"] + alt() + ([card("ALSOTRY", *r.choice([[], [], [.3]]))] + alt() if r.random() < .35 else []) + ["ENDIF"]
        k += [activity(r, y0, step, cyc) for _ in range(r.choice([0, 0, 1, 1, 2, 3]))] + [FMT, "TREEDATA", "ECHOSUM", "PROCESS", ""]
    k += ["PROJECT"]
    for _ in range(r.choice([0, 1, 1, 2])): k += r.choice([["BYSTAND"], ["BYMGMID"], ["BYSPLAB"], ["BYMSPLB"], ["NOBYGRP"], ["SELSTAND", names[0]], ["SELSPLAB", labels[0]], ["SMPTRE"], ["STNDTABS"], ["SNDCMP"], ["NOSUM"], ["NOACTSUM"], ["NOCOMPOS"], ["COMPOSIT"], ["READHIST"], ["ACTSUM"]]) + ["YIELDS"] + r.choice([[], ["NOSELECT"]])
    return "\n".join(k + ["YIELDS", "STOP", ""]), trees(v, r)


def beetle(r):
    """Two to four stands in the Blue Mountains with an outbreak: cards of BMPPIN with other values."""
    n = r.randint(2, 4); names = [f"STAND{i}" for i in range(1, n + 1)]; c = lambda k, *a: card(k, *("" if x == "" else f"{x:g}" + ("" if "." in f"{x:g}" else ".") for x in a)); some = lambda: r.sample(names, r.randint(1, n)) + ["-999"]
    k = ["AREALOCS"] + [f"{s:<26}{i * r.choice([50, 100]):10.1f}{100:10.1f}{r.choice([.5, 25, 40, 80]):10.1f}" for i, s in enumerate(names)] + ["-999"]; yr = lambda: r.randint(1990, 1998)
    opt = [lambda: c("LIGHTN", r.choice([1, yr()]), r.choice([.005, .05, 200])), lambda: c("OTHERBB", 1, r.choice([5, 15]), r.choice([3, 5, 8]), r.choice([0, 1, 5]), .6, r.choice([.005, .6])), lambda: c("QDEFOL", 1, 15, .4, 5, 20),
           lambda: c("QMORT", 1, 15, 1, 3, 20, .5), lambda: c("VARYRAIN", 1, 0, .5, 1, 1, 1, 1), lambda: c("IPSDV", 3, 12, 2, .5), lambda: c("BKPKILL", yr(), 2, r.randint(1, 4), .5, r.choice([.05, .2, 2])), lambda: c("OWVALUES", yr(), 2, 30, 10, 5, 120, .6),
           lambda: c("QFIRE", yr(), 2, 1), lambda: c("ATTRACT", 3, 1.2, 4, .8, 12), lambda: c("REPRODN", 1, 5, 3, 20), lambda: c("BMFDBK", r.choice([12.5, 40])), lambda: "RVDENSE", lambda: c("QWINDTH", yr(), 5, 10, 20, .6), lambda: c("QRROT", .3),
           lambda: c("QSRUST", .05), lambda: c("RANNSEED", 12345), lambda: c("OWTYPE", 1, r.choice([-1, 1]), 25)]
    k += ["BMPPIN"] + [f() for f in r.sample(opt, r.randint(0, 7))] + [c("DISPERSE", *r.choice([["", 40], ["", 10], [2, 30], [1993, 20]])), c("BMPARM", 1, r.choice([3, 7]), 10), "BMOUT", "END"]
    for s in names:
        k += ["ADDSTAND", "STDIDENT", f"{s:<26} WWPB", "NOAUTOES", card("DESIGN", "", "", "", "", "11.0", "1.0"), card("STDINFO", "614.0", "12.", "60.0", "315.0", "30.0", "45.0"), card("INVYEAR", "1990.0"), card("NUMCYCLE", "3.0"),
              "TREEFMT", "(I4,I4,F6.1,I1,A3,F5.1,F4.1,F3.0,T60,F3.0,T60,F3.1,T31,I1,T60,I2,T60,5I1,", "T60,7I1,T60,F3.0)", "OPEN              2.", r.choice(["lpst.tre", "lpst.tre", "ppst.tre", "gfst.tre"]), "TREEDATA          2.", "CLOSE             2.", "PROCESS"]
    k += ["BMPPIN"] + [x for i in range(r.randint(1, 2)) for x in [card("BMHIST", *([] if i == 0 else ["", "3."]))] + [f"{s:<30}{r.randint(3, 6):10d}{r.choice([10, 20, 40, 60]):10.1f}" for s in r.sample(names, r.randint(1, n))] + ["-999"]]
    man = [lambda: [c("RPHERO", yr(), "", 60)], lambda: [c("APHERO", yr(), "", 90)], lambda: [c("SPRAY", yr(), "", .5)], lambda: [c("SALVAGE", yr(), "", 5, 40, 4, 20, .7)], lambda: [c("SANITIZE", yr(), "", 5, 24, .9, 1, .5)], lambda: [c("SLASHMGT", yr(), "", .5, .9)]]
    return "\n".join(k + [x for f in r.sample(man, r.randint(0, 3)) for x in f() + some()] + ["END", "PROJECT", "COPYSUM", "YIELDS", "STOP", ""])


def reference(d, sub, exe):
    """One run of the landscape program `exe` in the folder `sub` of the case; its exit code and message go to the file status."""
    os.makedirs(f"{d}/{sub}", exist_ok=True)
    for f in os.listdir(d): f.endswith((".key", ".tre")) and shutil.copy(f"{d}/{f}", f"{d}/{sub}")
    p = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {exe}", shell=True, cwd=f"{d}/{sub}", input="\n".join(["f95", "f94", "f14", "e.key", "e.tre", "e.out", "e.tls", "e.sum", "NULL"]) + "\n", text=True, capture_output=True, errors="replace")
    open(f"{d}/{sub}/status", "w").write(f"{p.returncode} {p.stderr.strip()[-300:]}")
    for f in ("f95", "f94", "f14"): os.path.exists(f"{d}/{sub}/{f}") and os.remove(f"{d}/{sub}/{f}")
    return p.returncode in (0, 10, 20, 30)


def references(d):
    """The program of 2014 (ref) and, for the harvest policies, the same with FVSjl's corrections of FVS (repaired, FVS_PPE_REPAIRED)."""
    v = os.path.basename(d).split("-")[0]; prog = lambda x: f"{x}/FVSppe" if v == "ec" else f"{x}/v/FVSpp{v}"
    if v != "beetle" and REPAIRED: reference(d, "repaired", prog(REPAIRED))
    return reference(d, "ref", BM if v == "beetle" else prog(PROGRAMS))


def main():
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("n", type=int, help="number of cases; 0 repeats the references of the folder")
    a.add_argument("--seed", type=int, default=1); a = a.parse_args(); cases = []
    for i in range(a.n):
        r = random.Random(f"{a.seed}/{i}"); v = r.choice(["ec", "ec", "ec", "bm", "ie", "kt", "so", "beetle", "beetle", "beetle"]); d = os.path.abspath(f"{a.folder}/{v}-{a.seed}-{i}"); os.makedirs(d)
        if v == "beetle":
            key, tre = beetle(r), open(BEETLE + "/lpst.tre").read()
            for f in ("drv/ppst.tre", "drv/gfst.tre", "lpst.tre"): shutil.copy(f"{BEETLE}/{f}", d)
        else: key, tre = harvest(v, r)
        open(d + "/e.key", "w").write(key); open(d + "/e.tre", "w").write(tre); cases.append(d)
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        n = sum(pool.map(references, cases or [x.path for x in os.scandir(os.path.abspath(a.folder)) if x.is_dir()]))
    print(a.n, "cases,", n, "with a regular end of the reference")


if __name__ == "__main__": main()
