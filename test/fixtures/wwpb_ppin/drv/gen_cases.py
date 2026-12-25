#!/usr/bin/env python3
"""Generate the WWPB BMDRV-routine state-injection master keyfiles (d_*.key) — see make_goldens.py."""
import os
here = os.path.dirname(os.path.abspath(__file__))
def f(name, *vals):
    s = f"{name:<10s}"
    for v in vals:
        s += f"{'' if v is None else v:>10s}"
    return s.rstrip() + "\n"
def stand(sid, si="60.0", tre="lpst.tre", fmt=None, extra=""):
    return f"""ADDSTAND

STDIDENT
{sid:<26s}WWPB PPIN TEST
NOAUTOES
DESIGN                                        11.0       1.0
STDINFO        614.0       12.      {si}     315.0      30.0      45.0
INVYEAR       1990.0
NUMCYCLE         3.0
TREEFMT
{fmt or TFMT}
OPEN            2.
{tre}
TREEDATA         2.
CLOSE            2.
{extra}PROCESS

"""
TFMT = "(I4,I4,F6.1,I1,A3,F5.1,F4.1,F3.0,T60,F3.0,T60,F3.1,T31,I1,T60,I2,T60,5I1,\nT60,7I1,T60,F3.0)"
# damage codes (3 code/severity pairs) in cols 40-51
DFMT = "(I4,I4,F6.1,I1,A3,F5.1,F4.1,F3.0,T60,F3.0,T60,F3.1,T31,I1,T40,6I2,\nT60,7I1,T60,F3.0)"
def locs(stands, areas, extra_locs=()):
    s = "AREALOCS\n" + "".join(f"{x:<26s}  {100.0*i:10.1f}{100.0:10.1f}{a:10.1f}\n" for i, (x, a) in enumerate(zip(stands, areas)))
    return s + "".join(f"{x:<26s}  {100.0*(i+len(stands)):10.1f}{100.0:10.1f}{a:10.1f}\n" for i, (x, a) in enumerate(extra_locs)) + "-999\n"
def master(pre, post, stands=("STAND1", "STAND2"), areas=(40.0, 40.0), extra_locs=(), tres={}, fmts={}, extra=""):
    s = locs(stands, areas, extra_locs)
    s += "BMPPIN\n" + pre + "END\n" + "".join(stand(x, tre=tres.get(x, "lpst.tre"), fmt=fmts.get(x), extra=extra)
                                             for x in stands)
    s += "BMPPIN\n" + post + "END\n"
    return s + "PROJECT\nSTOP\n"
BASE = f("DISPERSE", None, "40.") + f("BMPARM", "1.", None, "7.", "10.") + f("BMOUT")
HIST = f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND1", 5, 20.0) + "%-26s    %10d%10.1f\n" % ("STAND2", 6, 10.0) + "-999\n"
C = {}
# the GP-scheduled DO-40 stressors, all windows 15 yr from cycle 1 (1990) => re-filed at MIY(2)=2000
# The stressors go in the PRE-stand block BEFORE DISPERSE: each of them runs GPADSD(MXSTND) (append the MXSTND
# sentinel to every OPEN list), so placed after DISPERSE (or post-stand) the sentinel lands in the still-open
# DISPERSE list and bmsetp.f:328 cancels the dispersal run ("LACK OF REQUIRED SPATIAL DATA").
C["d_stress"] = master(f("LIGHTN", "1.", "0.05") + f("QWINDTH", "1.", "15.", "8.", "1.", "0.6")
                       + f("OTHERBB", "1.", "15.", "5.", "1.", "0.5", "1.") + f("QDEFOL", "1.", "15.", "0.4", "5.", "20.")
                       + f("QMORT", "1.", "15.", "1.", "3.", "20.", "0.5") + BASE, HIST)
# QMORT on nonhost (type 2), a dense one-year LIGHTN then DENS 0, short OTHERBB/QDEFOL windows
C["d_stress2"] = master(f("LIGHTN", "1.", "0.3") + f("LIGHTN", "1993.", "0.")
                        + f("QMORT", "1.", "5.", "2.", None, None, "0.8") + f("OTHERBB", "1995.", "2.", None, "0.", "0.9", "1.")
                        + f("QDEFOL", "1992.", "1.", "0.9") + BASE, HIST)
# fractional strike counts (DENS*SAREA = 0.548: the remainder draw), OTHATT past the 1.0 cap and a GRF screen,
# and three QMORT windows so NYR reaches 3 (R**NYR as __powisf2)
C["d_stress3"] = master(f("LIGHTN", "1.", "0.0137") + f("OTHERBB", "1.", "15.", "3.", "0.", "1.5", "0.97")
                        + f("QMORT", "1.", "6.", "1.", "3.", "20.", "0.3") + f("QMORT", "1993.", "6.", "1.", "3.", "20.", "0.3")
                        + f("QMORT", "1996.", "6.", "1.", "3.", "20.", "0.3") + BASE, HIST)
# landscape-level routines (bmdrv.f:70-85): drought (VARYRAIN + WETSCORE), pheromones, spray.
# Only STAND1 carries a BMHIST seed, so STAND2 is uninfested (SPRAY / RPHERO screens).
HIST1 = f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND1", 5, 20.0) + "-999\n"
C["d_land"] = master(f("VARYRAIN", "1.", "0.", "0.5", "1.", "1.", "1.", "1.") + BASE,
                     HIST1 + f("WETSCORE") + "%-26s    %10.3f\n" % ("STAND1", 0.9) + "%-26s    %10.3f\n" % ("STAND2", 0.1) + "-999\n"
                     + f("RPHERO", "1990.", None, "60.") + "STAND1\nSTAND2\n-999\n"
                     + f("RPHERO", "1993.", None, "30.") + "STAND2\n-999\n"
                     + f("APHERO", "1991.", None, "80.") + "STAND2\n-999\n"
                     + f("SPRAY", "1990.", None, "0.7") + "STAND2\n-999\n"
                     + f("SPRAY", "1995.", None, "0.4") + "STAND1\nSTAND2\n-999\n")
# fixed-preset drought (RVDL = 1 + SDD) switched off in 1995 (PRESET -1); KSDI default -1, no KWET
C["d_land2"] = master(f("VARYRAIN", "1.", "1.", "-0.3", "0.5") + f("VARYRAIN", "1995.", "-1.") + BASE, HIST)
# RPHERO screens: STAND1 heavily infested (> 10%), STAND2 only 2 acres (<= 2.5) -> neither repelled
HISTH = f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND1", 5, 300.0) + "-999\n"
C["d_land3"] = master(BASE, HISTH + f("RPHERO", "1990.", None, "60.") + "STAND1\nSTAND2\n-999\n"
                      + f("RPHERO", "1991.", None, "60.") + "STAND2\n-999\n", areas=(40.0, 2.0))
# the core per-year kernels at FVS defaults (bmdrv.f:120-189)
C["d_core"] = master(BASE, HIST)
# BMSETP (alstd1.f, each master cycle): NONSTOCK of a projected stand + a supplemental (location-only) stand
C["d_nstk"] = master(BASE, HIST + f("NONSTOCK") + "STAND2\nSTAND9\n-999\n", extra_locs=(("STAND9", 25.0),))
# Ips: as a driving variable of MPB (IPSDV => IPSON) and as the main beetle (BMPARM PBSPEC 3). BMHIST
# species 3 records only reach ALLKLL through bmsetp.f's stale IP (the previous record's stand).
HIST3 = f("BMHIST", None, "3.") + "%-26s    %10d%10.1f\n" % ("STAND2", 4, 30.0) + "%-26s    %10d%10.1f\n" % ("STAND1", 3, 50.0) + "-999\n"
C["d_ips"] = master(f("IPSDV", "3.", "12.", "2.", "0.5") + BASE, HIST + HIST3)
# d_ips3 also gets defoliation (class-varying GRF), a 3-year Ips bad-year multiplier (BKPKILL type 3 x5) and
# sanitation slash (host DWPHOS => the PSLASH colonization branch of bmips.f)
C["d_ips3"] = master(f("QDEFOL", "1.", "15.", "0.4", "5.", "20.") + f("BKPKILL", "1991.", "3.", "3.", "5.")
                     + f("DISPERSE", None, "40.") + f("BMPARM", "3.", None, "7.", "10.") + f("BMOUT"), HIST3 + HIST
                     + f("SANITIZE", "1990.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n"
                     + f("SANITIZE", "1992.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n")
# management: sanitation, salvage, slash management on a heavy outbreak
HISTH2 = f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND1", 5, 60.0) + "%-26s    %10d%10.1f\n" % ("STAND2", 6, 40.0) + "-999\n"
# + a dry fire in 1991 (nonhost dead wood in its own pool => SALVAGE's non-host slash path), a 1990 salvage
# (BMHIST-seeded PBKILL cut by EFFC) and a 1994 sanitation whose THRVOL is never reached
C["d_mgmt"] = master(f("QFIRE", "1991.", "2.", "1.") + BASE, HISTH2
    + f("SALVAGE", "1990.", None, "5.", "18.", "4.", "0.", "0.6") + "STAND1\n-999\n"
    + f("SANITIZE", "1994.", None, "5.", "24.", "0.9", "1000000.", "0.5") + "STAND1\n-999\n"
    + f("SANITIZE", "1991.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n"
    + f("SANITIZE", "1993.", None, "8.", "30.", "1.", "1.", "0.9") + "STAND2\n-999\n"
    + f("SALVAGE", "1992.", None, "5.", "40.", "4.", "0.", "0.7") + "STAND1\nSTAND2\n-999\n"
    + f("SALVAGE", "1994.", None, "2.", "12.", "2.", "0.", "1.5") + "STAND2\n-999\n"
    + f("SLASHMGT", "1992.", None, "0.5", "0.9") + "STAND1\nSTAND2\n-999\n"
    + f("SLASHMGT", "1993.", None, "0.2", "0.4") + "STAND1\n-999\n", tres={"STAND2": "gfst.tre"})
# QFIRE: dry fire every 2 years from 1991; wet (moisture 4) fire from 1992 that may not carry
# QFIRE re-files (GPADD) do not enter the current cycle's option set, so in-cycle repeats need their own
# records; the 1998 fire re-files for 2001 = cycle 2 (the GPADD path). STAND2 is ponderosa pine (ISPH=10:
# the Peterson-Arbaugh mortality branch); SMALL/LARGE accumulate => fuel models 8 -> 10/12/13.
C["d_fire"] = master(f("QFIRE", "1991.", "2.", "1.") + f("QFIRE", "1993.", "2.", "1.") + f("QFIRE", "1995.", "2.", "2.")
                     + f("QFIRE", "1998.", "3.", "1.") + BASE, HISTH2
                     + f("SANITIZE", "1992.", None, "1.", "24.", "1.", "1.", "0.9") + "STAND1\nSTAND2\n-999\n"
                     + f("SANITIZE", "1994.", None, "1.", "24.", "1.", "1.", "0.9") + "STAND1\nSTAND2\n-999\n",
                     tres={"STAND2": "ppst.tre"})
C["d_fire2"] = master(f("QFIRE", "1992.", "3.", "4.") + BASE, HIST)
# grand fir instead of Douglas-fir as the nonhost (ISPFLL 1, not the host's dead-wood pool 2)
open(os.path.join(here, "gfst.tre"), "w").write(open(os.path.join(here, "..", "lpst.tre")).read().replace("DF ", "GF "))
# the ponderosa-pine stand: lpst.tre with the species recoded LP -> PP
open(os.path.join(here, "ppst.tre"), "w").write(open(os.path.join(here, "..", "lpst.tre")).read().replace("LP ", "PP "))
# BMDAMAGE: damaged lodgepole on STAND1 (dmst.tre: damage pairs in cols 40-51 - matching (2,0)/(1,3)/(6,0)
# and non-matching (3,0)/(2,1)); STAND2 undamaged. A second case with DEDYRS too short for the inventory.
_dm = [(2, 0, 0, 0, 0, 0), (3, 0, 0, 0, 0, 0), (0, 0, 1, 3, 0, 0), (2, 1, 0, 0, 0, 0), (0, 0, 0, 0, 6, 0)]
_lp = open(os.path.join(here, "..", "lpst.tre")).read().splitlines()
open(os.path.join(here, "dmst.tre"), "w").write("".join(
    l.ljust(39) + "".join("%2d" % c for c in _dm[i % len(_dm)]) + "\n" if i % 3 == 0 else l + "\n" for i, l in enumerate(_lp)))
C["d_dam"] = master(f("BMDAMAGE", "2.") + BASE, HIST, tres={"STAND1": "dmst.tre"}, fmts={"STAND1": DFMT})
# BMOUT writer: BMTOTALS (.bml + .bmc) over two master cycles with sanitation/salvage on an outbreak;
# BMOUT 0 1 (.bmc only) with the obsolete BMDETAIL and the inert NOTOTAL.
_SV = (f("SANITIZE", "1993.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n"
       + f("SALVAGE", "1995.", None, "5.", "40.", "4.", "0.", "0.7") + "STAND2\n-999\n")
C["d_out"] = master(f("DISPERSE", None, "40.") + f("BMPARM", "1.", None, "7.", "10.") + f("BMTOTALS"), HISTH2 + _SV,
                    areas=(40.0, 25.0))
C["d_out2"] = master(f("DISPERSE", None, "40.") + f("BMPARM", "1.", None, "7.", "10.") + f("BMDETAIL") + f("NOTOTAL")
                     + f("BMOUT", "0.", "1."), HIST)
# never-hit branches: half-acre stands under 200 strikes/acre/yr saturate a class (STRIKE >= 1: the
# strike moves on to the next class, bmlite.f:139); OTHERBB with GRFMAX 0.005 between the GRF of 0 (first
# year) and the 0.01 floor (later) exercises the GRF screen (bmobb.f:105/115) both ways.
C["d_cov"] = master(f("LIGHTN", "1.", "200.") + f("OTHERBB", "1.", "15.", "3.", "0.", "0.6", "0.005") + BASE, HIST,
                    areas=(0.5, 0.5))
# BKPKILL bad years (bmcbkp.f:119-170): main beetle 1991-92, then Ips (type 3, with IPSDV) 1994-95
C["d_bkpk"] = master(f("IPSDV", "3.", "12.", "2.", "0.5") + f("BKPKILL", "1990.", "2.", "1.", "0.5", "0.05")
                     + f("BKPKILL", "1992.", "2.", "4.", "0.4", "2.") + f("BKPKILL", "1994.", "2.", "3.", "0.8", "0.2")
                     + BASE, HIST + HIST3)
# Outside World (bmatct.f:190-225): OWVALUES from 1992, OWIPSDV (Ips, with IPSDV) from 1993, OWTYPE float 1
C["d_ow"] = master(f("IPSDV", "3.", "12.", "2.", "0.5") + f("OWVALUES", "1992.", "2.", "30.", "10.", "5.", "120.", "0.6")
                   + f("OWIPSDV", "1993.", "1.5", "25.", "8.", "4.") + f("OWTYPE", "1.", "1.", "40.") + BASE, HIST + HIST3)
# Ips outbreaks (Ips main beetle, BMHIST seeds, class-varying GRF from QDEFOL, sanitation slash): d_ips4 heavy
# (x20 bad-year multiplier: bmips.f's iterative allocation repeats, TOTKL >= 2*NUMSIZ, and the slash pools
# are colonized up to PFSLSH), d_ips5 moderate (x2: not every class fills, so the PSCALE=TREE/GRF weights matter)
for case, seeds, mult in (("d_ips4", (150.0, 120.0, 80.0), "20."), ("d_ips5", (40.0, 30.0, 20.0), "2.")):
    HISTI = f("BMHIST") + "".join("%-26s    %10d%10.1f\n" % (sd, c, t) for sd in ("STAND1", "STAND2")
                                  for c, t in zip((3, 4, 5), seeds)) + "-999\n"
    C[case] = master(f("QDEFOL", "1.", "15.", "0.4", "5.", "20.") + f("BKPKILL", "1990.", "4.", "3.", mult)
                     + f("DISPERSE", None, "40.") + f("BMPARM", "3.", None, "7.", "10.") + f("BMOUT"), HISTI
                     + f("SANITIZE", "1991.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n")
# whole-year replay of bmdrv.f: every keyword family at once (stressors, drought, pheromones, BKPKILL, Ips as
# a driving variable, Outside World, fire, sanitation/salvage/slash, BMOUT) over two master cycles; dumped
# before BMPHER of each year (all stands)
C["d_year"] = master(f("LIGHTN", "1.", "0.05") + f("OTHERBB", "1.", "15.", "5.", "1.", "0.5", "1.")
                     + f("QDEFOL", "1.", "15.", "0.4", "5.", "20.") + f("QMORT", "1.", "15.", "1.", "3.", "20.", "0.5")
                     + f("VARYRAIN", "1.", "0.", "0.5", "1.", "1.", "1.", "1.") + f("IPSDV", "3.", "12.", "2.", "0.5")
                     + f("BKPKILL", "1993.", "2.", "4.", "0.5", "2.") + f("OWVALUES", "1992.", "2.", "30.", "10.", "5.", "120.", "0.6")
                     + f("QFIRE", "1995.", "2.", "1.") + f("ATTRACT", None, "3.", "1.2", "4.", "0.8", "12.")
                     + f("REPRODN", "1.", "5.", "3.", "20.") + f("BMFDBK", "40.") + f("RVDENSE") + f("RANNSEED", "12345.") + BASE, HISTH2 + HIST3
                     + f("WETSCORE") + "%-26s    %10.3f\n" % ("STAND1", 0.7) + "%-26s    %10.3f\n" % ("STAND2", 0.3) + "-999\n"
                     + f("RPHERO", "1991.", None, "60.") + "STAND1\nSTAND2\n-999\n"
                     + f("SANITIZE", "1994.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND1\nSTAND2\n-999\n"
                     + f("SALVAGE", "1996.", None, "5.", "18.", "4.", "0.", "0.7") + "STAND2\n-999\n"
                     + f("SLASHMGT", "1997.", None, "0.5", "0.9") + "STAND1\n-999\n", areas=(40.0, 25.0),
                     tres={"STAND2": "gfst.tre"})
# d_year with SVS pictures in both stands: BMKILL's SVMORT(2, BTKL) WWPB snags (status 90) and the PPE stand swap
# of the SVS commons (PUTSTD/GETSTD save only the first NDEAD/NSVOBJ/NCWD slots: docs/FVS_SOURCE_BUGS.md)
C["d_svs"] = C["d_year"].replace("CLOSE            2.\nPROCESS", "CLOSE            2.\nSVS\nPROCESS")
assert C["d_svs"].count("\nSVS\n") == 2
# AREALOCS with STAND2's X left blank (-99999: SPLALO/SPLADS IRC=1) but its area given, so the dispersal still
# runs: BMATCT's SPLADS returns DIST = 0 for every pair with STAND2 (then floored at CDIST+TDIST), SPLALO X=Y=0
C["d_noloc"] = master(BASE, HIST).replace(
    "AREALOCS\nSTAND1                             0.0     100.0      40.0\nSTAND2                           100.0     100.0      40.0\n",
    "AREALOCS\nSTAND1                          1000.0     100.0      40.0\nSTAND2                                     100.0      40.0\n")
assert "STAND1                          1000.0" in C["d_noloc"]   # 0.62 mi from (0,100): past the 0.25 mi CDIST+TDIST floor
# DISPERSE listing only the stands added after it (STAND2, STAND3 = PPE stands 2, 3 at BM list positions 1, 2):
# FVS indexes the BM arrays by list position (BMSDIT/BMKILL/STOCK/NONSTOCK), by SINDX = BMSDIX (the DO-40/45
# routines, SPLAAR/SPLALO, BMOUT) and by the PPE stand number (BMHIST, stand-list keywords) at once. The live
# oracle needs the bmout.f ISTP=0 fix (docs/patches/livecrash_bmout_istp0.patch) to finish this run.
_H23 = f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND2", 5, 60.0) + "%-26s    %10d%10.1f\n" % ("STAND3", 6, 40.0) + "-999\n"
C["d_dsub"] = (locs(("STAND1", "STAND2", "STAND3"), (40.0, 25.0, 30.0)) + stand("STAND1") + "BMPPIN\n" + BASE + "END\n"
               + stand("STAND2") + stand("STAND3", tre="ppst.tre") + "BMPPIN\n" + _H23
               + f("SANITIZE", "1993.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND2\nSTAND3\n-999\n"
               + "END\nPROJECT\nSTOP\n")
# d_dsub with every keyword family of d_year (drought + WETSCORE, pheromones, Ips, OW, fire, BKPKILL, sanitation /
# salvage / slash): BMAVG/BMDRGT test STOCK at the list position and read the arrays, SPLAAR and WTSC at SINDX (WTSC
# is filled by WETSCORE record order: SINDX 3 reads the never-set WTSC(3) = 0); STAND3 carries grand fir.
_HY = (f("BMHIST") + "%-26s    %10d%10.1f\n" % ("STAND2", 5, 60.0) + "%-26s    %10d%10.1f\n" % ("STAND3", 6, 40.0) + "-999\n"
       + f("BMHIST", None, "3.") + "%-26s    %10d%10.1f\n" % ("STAND3", 4, 30.0) + "%-26s    %10d%10.1f\n" % ("STAND2", 3, 50.0) + "-999\n")
C["d_dsub2"] = (locs(("STAND1", "STAND2", "STAND3"), (40.0, 25.0, 30.0)) + stand("STAND1") + "BMPPIN\n"
                + f("LIGHTN", "1.", "0.05") + f("OTHERBB", "1.", "15.", "5.", "1.", "0.5", "1.")
                + f("QDEFOL", "1.", "15.", "0.4", "5.", "20.") + f("QMORT", "1.", "15.", "1.", "3.", "20.", "0.5")
                + f("VARYRAIN", "1.", "0.", "0.5", "1.", "1.", "1.", "1.") + f("IPSDV", "3.", "12.", "2.", "0.5")
                + f("BKPKILL", "1993.", "2.", "4.", "0.5", "2.") + f("OWVALUES", "1992.", "2.", "30.", "10.", "5.", "120.", "0.6")
                + f("QFIRE", "1995.", "2.", "1.") + f("ATTRACT", None, "3.", "1.2", "4.", "0.8", "12.")
                + f("REPRODN", "1.", "5.", "3.", "20.") + f("BMFDBK", "40.") + f("RVDENSE") + f("RANNSEED", "12345.") + BASE
                + "END\n" + stand("STAND2") + stand("STAND3", tre="gfst.tre") + "BMPPIN\n" + _HY
                + f("WETSCORE") + "%-26s    %10.3f\n" % ("STAND2", 0.7) + "%-26s    %10.3f\n" % ("STAND3", 0.3) + "-999\n"
                + f("RPHERO", "1991.", None, "60.") + "STAND2\nSTAND3\n-999\n"
                + f("SANITIZE", "1994.", None, "5.", "24.", "0.9", "1.", "0.5") + "STAND2\nSTAND3\n-999\n"
                + f("SALVAGE", "1996.", None, "5.", "18.", "4.", "0.", "0.7") + "STAND3\n-999\n"
                + f("SLASHMGT", "1997.", None, "0.5", "0.9") + "STAND2\n-999\n" + "END\nPROJECT\nSTOP\n")
for k, v in C.items():
    open(os.path.join(here, f"{k}.key"), "w").write(v)
