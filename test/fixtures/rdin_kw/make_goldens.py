#!/usr/bin/env python3
"""Regenerate the WRD RDIN-keyword goldens (rd/rdin.f options the port added 2026-12-24: TTDMULT INFMULT INFSIMS INFKILL
BBTYPE1-4 INOCSPAN TDISTN RRJUMP RRMINK PLREAD INFCOLO DNSCALC SDIRMULT TIMEDEAD RRHOSTS INOCLIFE CARRY PSTUMP OPEN WINDTHR
STREAD RRTREIN PLOTINF, + the DATABASE RDBBMORT table FVS_RD_Beetle, dbsqlite/dbsrd.f DBSRD3) from the strict FVS<v>_up
oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Inputs (written here first, from committed fixtures, so the generator is self-contained):
    big.tre   = the plot <= 16 records of test/fixtures/escprs/ie_rd_entry.tre (464 records, 16 plots)
    rtree.tre = big.tre with damage code 61 (Armillaria) severity 1/2/3 on every 3rd record of plots <= 6, plus 6 dead
                (history 7) copies of plot-2 records with 61 2 — the RRTREIN/RDDAM tree-record initialisation input
    base.tre  = test/fixtures/rd_kw/tt_rd2t_cc.tre (300 records) — RRJUMP on a stand RDTRP lets triple in cycle 2
    bcrd.tre  = (committed) the BC host stand BC_TRE_RD of test/unit/test_root_disease.jl (30 records), for bc_k_bbm
Writes <v>_<case>.key, <v>_<case>.sum.save and tables.sha256: SHA-256 per table (FVS_TreeList, FVS_RD_Sum, FVS_RD_Beetle,
FVS_RD_Det and the BC/ON *_Metric four)
over every column but CaseID/StandID (so a case and its control compare) in rowid order (REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N';
'|'-joined, '\\n'-ended); 'absent' when the oracle did not create the table. test/integration/test_rdin_keywords.jl hashes
FVSjl's FVSOut.db alike.
The values of IE are those of the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
rd_nonhost_parea0_hht_wk1, livecrash_rd_pkills0, esuckr_ht2td_unset and esuckr_root_disease change them."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
fix = os.path.join(here, '..')

def kw(n, *f):
    return (n.ljust(10) + ''.join(str(x).rjust(10) for x in f)).rstrip() if f else n
ARM = [kw('RRTYPE', 3), kw('RRINIT', 0, 10, 10, 20, 0.1, 30, 3), kw('SAREA', 100)]
ANN = [kw('RRTYPE', 1, 2), kw('RRINIT', 0, 10, 10, 20, 0.1, 30, 1), kw('RRINIT', 0, 10, 10, 20, 0.1, 30, 2), kw('SAREA', 100)]
PLR = [kw('RRTYPE', 3), kw('RRINIT', 0, 10, 10, 20, 0.1, 0, 3), kw('SAREA', 100)]
RTI = [kw('RRTYPE', 3), 'RRTREIN', kw('SAREA', 100), kw('PLREAD', 3), '1', '2', '3', '-999']
def all23(x): return ' '.join([x] * 23)
THIN = kw('THINBBA', 2012, 12.0)
# case: (tree file, RDIN cards, pre-RDIN cards); control in the comment (the case that must differ from it, live)
CASES = {
    'k_ctl': ('big', ARM, ''),                                                   # control (Armillaria, 3 centers)
    'k_actl': ('big', ANN, ''),                                                  # control (Annosus P + S)
    'k_ttd0': ('big', ARM + [kw('TTDMULT', 0, 0, 'DF', 0.3)], ''),               # vs k_ctl
    'k_ttdy': ('big', ARM + [kw('TTDMULT', 2022, 0, 'DF', 0.3)], ''),            # dated: the IRGEN(8) cycle switch
    'k_ttda': ('big', ARM + [kw('TTDMULT', 0, 0, 0), all23('0.4')], ''),         # all species, supplemental record
    'k_infm0': ('big', ARM + [kw('INFMULT', 0, 0, 'DF', 0.95)], ''),
    'k_infmy': ('big', ARM + [kw('INFMULT', 2022, 0, 'DF', 0.95)], ''),
    'k_infma': ('big', ARM + [kw('INFMULT', 0, 0, 0), all23('0.9')], ''),
    'k_infsim': ('big', ARM + [kw('INFSIMS', 5)], ''),
    'k_infkill': ('big', ARM + [kw('INFKILL', 0, 'DF', 0.3)], ''),
    'k_infkilla': ('big', ARM + [kw('INFKILL', 0, 0), all23('0.3')], ''),
    'k_bb1': ('big', ARM + [kw('BBTYPE1', 2012, 'DF', 0.0, 1.0, 0.2)], ''),
    'k_bb3': ('big', ARM + [kw('BBTYPE3', 2002, 'DF', 0.0, 0.5, 0.1, 0, 0.5)], ''),
    'k_bb4': ('big', ARM + [kw('BBTYPE4', 2002, 'DF', 0.0, 0.02, 0.1, 0, 0.6), ''.join(str(x).rjust(10) for x in (0.2, 0.1, 0.05))], ''),
    'k_inocspan': ('big', ARM + [kw('INOCSPAN', '', '', 20.0)], ''),
    'k_tdistn': ('big', ARM + [kw('TDISTN', 0, 1, 2.0)], ''),
    'k_tdistny': ('big', ARM + [kw('TDISTN', 2022, 0, 2.0)], ''),
    'k_rrmink': ('big', ARM + [kw('RRMINK', '', '', 10.0)], ''),
    'k_plread0': ('big', PLR, ''),                                               # control for k_plread
    'k_plread': ('big', PLR + [kw('PLREAD', 3), '1', '4', '9', '-999'], ''),
    'k_dnsctl': ('big', ARM + [kw('BBTYPE1', 2012, 'DF', 0.0, 60.0, 0.2)], ''),  # control for DNSCALC
    'k_dnscalc': ('big', ARM + [kw('DNSCALC', 1, 0, 0, -1.2), kw('BBTYPE1', 2012, 'DF', 0.0, 60.0, 0.2)], ''),
    # stems threshold 40/acre: REINEK(3) DTYPE=ALL (rdcsd.f:134, + 2/FINT·PROAKL recent dead) adds the 2062 outbreak live;
    # REINEK(2) SPACE=OUTSDE (rdcsd.f:130/:196) crosses the same years as ALLX on this stand at every threshold tried
    # (3..60) — an exactness case only
    'k_dnsctl40': ('big', ARM + [kw('BBTYPE1', 2012, 'DF', 0.0, 40.0, 0.2)], ''),
    'k_dnscalc2': ('big', ARM + [kw('DNSCALC', 0, 0, 1), kw('BBTYPE1', 2012, 'DF', 0.0, 40.0, 0.2)], ''),
    'k_dnsspace': ('big', ARM + [kw('DNSCALC', 0, 1, 0), kw('BBTYPE1', 2012, 'DF', 0.0, 40.0, 0.2)], ''),
    'k_sdirm': ('big', ARM + [kw('SDIRMULT', 200, -0.005)], ''),
    'k_timedead': ('big', ARM + [kw('TIMEDEAD', 1, 1, 1, 1, 1)], ''),            # same as k_ctl live (no inventory stumps)
    'k_rrhosts': ('big', ANN + [kw('RRHOSTS', 'DF', 1)], ''),                    # vs k_actl
    'k_rrhostsa': ('big', ANN + [kw('RRHOSTS', 0), all23('1')], ''),
    'k_infcolo': ('big', ARM + [kw('INFCOLO', 'DF', 0.3)], ''),
    'k_inoclife': ('big', ARM + [kw('INOCLIFE', 0.05, 2.0, 0.3, 0.0, 2.0, 0.0, 3)], ''),
    'k_wind': ('big', ARM + [kw('WINDTHR', 2012, 0.3, 0)], ''),
    'k_windn': ('big', ARM + [kw('WINDTHR', 2012, 0.3, 500)], ''),               # threshold not met: same as k_ctl live
    'k_bb2': ('big', ARM + [kw('WINDTHR', 2012, 0.3, 0), kw('BBTYPE2', 2012, 'DF', 0, 0, 0.5)], ''),   # vs k_wind
    'k_pstump': ('big', ARM + [kw('PSTUMP', 2012, 0.9, 0)], ''),
    'k_stread': ('big', ARM + [kw('STREAD', 'DF', 3, 50, 3, 5)], ''),
    'k_carry': ('big', ARM + [kw('CARRY', 1, 2, 0.5)], ''),                      # no-op live (same as k_ctl)
    'k_open': ('big', ARM + [kw('OPEN', 31), 'rdopen_test.txt'], ''),            # no-op live (opens a file only)
    'k_jctlb': ('base', ARM, THIN + '\n'),                                       # control for k_rrjumpb
    'k_rrjumpb': ('base', ARM + [kw('RRJUMP', '', '', 3.0)], THIN + '\n'),
    # big.tre + THINBBA: 464 records tripled to 1392 in cycle 1, so RDTRP (grincr.f:226, BEFORE CUTS :302) suppresses
    # the cycle-2 tripling though the thin leaves ≈330 records (rd/rdtrp.f ITRN.LE.IRRTRE/3)
    'k_jctl': ('big', ARM, THIN + '\n'),                                        # control for k_rrjump
    'k_rrjump': ('big', ARM + [kw('RRJUMP', '', '', 3.0)], THIN + '\n'),
    'p_plotinf': ('big', ARM + [kw('PLOTINF', 3), '   1 0.50', '   4 0.30', '-999'], ''),   # vs k_ctl
    'r_ctl': ('rtree', RTI, ''),                                                 # RRTREIN (vs k_ctl)
    'r_tdead': ('rtree', RTI + [kw('TIMEDEAD', 1, 1, 30, 30, 30)], ''),          # vs r_ctl (inventory stumps age)
}
# PATCHED cases: goldens from the PRIVATE patched FVS<v>_rdp (/workspace/.fvsup/tmp/rdwk1225 — the strict build +
# docs/patches/livecrash_rd_pkills0.patch + docs/patches/rd_nonhost_parea0_hht_wk1.patch; docs/FVS_SOURCE_BUGS.md), which
# reproduces every strict golden here (zero regression). INFKILL 0 (PKILLS = 0) traps in the strict oracles
# (rdmort.f:147 CURAGE = PROPI*YTKILL/PKILLS 0/0; RRTREIN also rdranp.f:86 NINT(5/PROPIN) from RDSETP's TPROP = PKILLS*0.65).
PATCHED = {'k_infk0', 'r_infk0', 'e_orbb', 'e_bbas2', 'm_ms'}
PATCHED_ORA = os.environ.get('RDP', '/workspace/.fvsup/tmp/rdwk1225')
CASES.update({
    'k_infk0': ('big', ARM + [kw('INFKILL', 0, 'DF', 0.0)], ''),                 # vs k_ctl
    'r_infk0': ('rtree', RTI + [kw('INFKILL', 0, 0), all23('0.0')], ''),         # vs r_ctl
})
# annosus RRTREIN (P / P+S): the non-host-of-the-active-type records keep FPROB = PROBIU = PROBIT = 0 (RDPRIN) and RDRDEL
# (rdtreg.f:213) deletes them live — 54 records in cycle 2 (+3 in cycle 4 / +2 in cycle 5); r_ann12's 2062 RD_Sum Mort_TPA
# counts the stale RDKILL RDTDEL leaves in the two vacated tail slots (rdmort.f zeroes RDKILL for 1..ITRN only)
RTA = lambda t: [kw('RRTYPE', *t), 'RRTREIN', kw('SAREA', 100), kw('PLREAD', 3), '1', '2', '3', '-999']
CASES.update({
    'r_ann1': ('atree', RTA((1,)), ''),
    'r_ann12': ('atree', RTA((1, 2)), ''),
})
# INFSIMS field 2 (rdin.f): ISDOUT = 25, or the unit in field 3 — RDIOUT (rdcntl.f:147) writes the per-simulation infection
# table there (k_isdo: unit 31 bound to a file by the RDIN OPEN keyword). ISD names the file each case's golden saves.
CASES.update({
    'k_isd': ('big', ARM + [kw('INFSIMS', 5, 'Y')], ''),                         # vs k_infsim (same run, + fort.25)
    'k_isdo': ('big', ARM + [kw('OPEN', 31), 'rdisd_test.txt', kw('INFSIMS', 7, 'Y', 31)], ''),
})
ISD = {'k_isd': 'fort.25', 'k_isdo': 'rdisd_test.txt', 'm_ms': 'fort.25'}
# Non-hosts of an annosus run (MAXRR < 3: IDI = IDITYP(IRTSPC) = 0) read PAREA(0)/FRINGE(0) out of bounds — the words
# before PAREA/FRINGE in /RDCOM/: ORATE(3*MAXSP) and EXPINF(4,2), 0 unless 3*MAXSP beetle events book an ORATE
# (rdestb.f:68 PROBIU, rdbout.f:211, rdbbdo.f:192, rdcsd.f, rdbb3/4.f). e_bbas: AS regen (non-host) + a BBTYPE1 on AS —
# the outside-only FPROB path, exact live. e_bbas2 (types 1+2): rdbout.f:211 SUMLIV/PAREA(0) = 0/0 SIGFPE live;
# e_orbb: 69 (= 3*MAXSP IE) BBTYPE1 events make ORATE(69) = PAREA(0) = 0.05 — live books 27% of the AS regen as
# inside-patch uninfected and kills it there. Goldens from the patched oracle (PA = 0 for IDI = 0).
EST = kw('ESTAB', 2012) + '\n' + '\n'.join(kw('PLANT', 2012, sp, n, 90) for sp, n in (('AS', 300), ('OH', 200), ('DF', 100))) + '\nEND\n'
BBAS = kw('BBTYPE1', 2022, 'AS', 0.0, 0.0, 0.3)
CASES.update({
    'e_bbas': ('big', [kw('RRTYPE', 1)] + ANN[1:] + [BBAS], EST),
    'e_bbas2': ('big', ANN + [BBAS], EST),
    'e_orbb': ('big', [kw('RRTYPE', 1)] + ANN[1:] + [BBAS] + [kw('BBTYPE1', 2002, 'DF', 0.0, 0.0, 0.05, 1)] * 69, EST),
})
# AUTOES (IE LAUTAL): with RRTREIN, RDRDEL (rdrdel.f:138) refreshes ONTCUR(7) after its deletions, and ESNUTR's removal
# fraction XTPA = ONTREM(7)/ONTCUR(7) (esnutr.f:272) reads that post-thin, post-deletion total: THINDBH 25% gives XTPA
# 0.3495 (≥ THRES2 0.3: a full tally sequence), 9% gives 0.1037 (≥ THRES1: one tally) — vs 0.25 / 0.09 on the pre-thin TPA.
THD = lambda e: kw('THINDBH', 2012, 0.0, 999.0, e, 0.0, 0.0, 0.0) + '\n'
CASES.update({
    'r_th25': ('atree', RTA((1,)), THD(0.25)),                                  # vs r_ann1
    'r_th09': ('atree', RTA((1,)), THD(0.09)),
})
# Multi-stand (m_ms, 4 stands; REWIND 2 re-reads the tree file): BBOUT (IBBOUT) and the INFSIMS unit (ISDOUT) are set by
# stand A only and persist — RDINIT (initre.f:188) never resets them — so B and D (RD, no BBOUT/INFSIMS) still write the
# .out table, FVS_RD_Beetle and fort.25 blocks; C has no RD. Patched oracle: live stand B+ reads rdprin.f's HHT, an
# unassigned local (the previous stand's WK1 in the inventory RDPR, rdpr.f:215, is live's behaviour and stays) — see docs/FVS_SOURCE_BUGS.md.
MS = [('msA', True), ('msB', False), ('msC', None), ('msD', False)]
# m_rr: r_ctl twice in one run. Live (strict), stand 2 sizes its < 3.5" inventory stumps with rdprin.f's unassigned HHT
# (stack 2.1E-19) and the previous stand's BA (2.0E-12 root radius, not 0.01) ; the patched oracle (HHT = 0) projects
# stand 2 = stand 1, as FVSjl does. The 2002 Live_Merch_CuFt sums the previous stand's WK1 (/ARRAYS/ is not cleared), in both.
PATCHED.add('m_rr')
# RDDETAIL (FVS_RD_Det, rddout.f via rdpr.f:107 for each disease type IRRSP): RDIN RRDOUT + DATABASE RDDETAIL on the
# Armillaria, the two-type annosus (P then S rows each year) and the e_orbb runs; bc_d_k_bbm the metric
# FVS_RD_Det_Metric (metric/dbsqlite/dbsrd.f, TPH column names).
DETAIL = {'d_k_ctl': 'k_ctl', 'd_k_actl': 'k_actl', 'd_e_orbb': 'e_orbb'}
for d, b in DETAIL.items():
    CASES[d] = (CASES[b][0], CASES[b][1] + ['RRDOUT'], CASES[b][2])
PATCHED.add('d_e_orbb')
# RRECHO (rdin.f option 20: IRGEN(2) = unit, default 24, reset per stand by rdinit.f:588) — RDPR's machine-readable FORMAT
# 4099 record per type; SMCOUT (option 34: IMCOUT = 26 or field 1, COMMON, never reset) — RDSOUT's Monte-Carlo spread
# table (rdcntl.f:201). Both straight to their units. o_echo: two annosus types (+ the RRDOUT detail table), default
# units; o_echou: unit 33 OPEN-bound to a file, SMCOUT on unit 34; bc o_echom the metric forms; m_ms: stand A asks for
# both — B and D still write the SMCOUT table (IMCOUT persists), not the RRECHO records (IRGEN(7) reset).
ECHO = ['RRECHO', 'SMCOUT']
CASES.update({
    'o_echo': ('big', CASES['k_actl'][1] + ['RRDOUT'] + ECHO, ''),
    'o_echou': ('big', ARM + [kw('OPEN', 33), 'rdecho_test.txt', kw('RRECHO', 33), kw('SMCOUT', 34)], ''),
})
# o_vanish: one small center per annosus type and a clearcut in 2003 — the P-type centers shrink away (rdzero.f), so 2052
# prints the "area just vanished" row (rdpr.f FORMAT 2199) and RRECHO's 4099 record gets RRRATE = 0 after it.
# o_tiny: RRINIT 0.05 ac on SAREA 100 — the circles around one center cover more than twice that on the 75×75 grid, so
# rdarea.f's radius search makes ARTAR < 0 and SQRT traps without docs/patches/livecrash_rdarea_sqrt.patch (in the
# shared oracles since 2026-12-25).
def _ann(area):
    return [kw('RRTYPE', 1, 2), kw('RRINIT', 0, 1, 10, 20, 0.1, area, 1), kw('RRINIT', 0, 1, 10, 20, 0.1, area, 2), kw('SAREA', 100)]
CASES.update({
    'o_vanish': ('big', _ann(0.2) + ['RRDOUT'] + ECHO, kw('THINBTA', 2003, 0.0) + '\n'),
    'o_tiny': ('big', _ann(0.05) + ECHO, ''),
})
# i_*: RDIN without a disease (no RRINIT/RRTREIN, so IROOT = 0): the model still runs each cycle and prints its summary table —
# P rows only once RRTYPE is given, P and S rows without it (rdinit.f's MINRR/MAXRR). i_plant adds a thinning and planting.
CASES.update({
    'i_type': ('big', [kw('RRTYPE', 1), kw('SAREA', 100), 'RRDOUT'], ''),
    'i_plant': ('big', [kw('SAREA', 100)], kw('THINDBH', 2012, 0.0, 999.0, 1.0, 0.0, 0.0) + '\n' + kw('ESTAB', 2012) + '\n' +
                kw('PLANT', 2013, 'DF', 300, 90) + '\nEND\n'),
})
UNITS = {'o_echo': ['fort.24', 'fort.26'], 'o_echou': ['rdecho_test.txt', 'fort.34'], 'o_echom': ['fort.24', 'fort.26'],
         'm_ms': ['fort.24', 'fort.26'], 'o_vanish': ['fort.24', 'fort.26'], 'o_tiny': ['fort.24', 'fort.26']}
VARIANTS = {'ie': ('118', '570', sorted(CASES) + ['m_ms', 'm_rr']),
            'bm': ('614', '', ['k_ctl', 'k_actl', 'k_bb1', 'k_bb2', 'k_bb3', 'k_bb4', 'k_wind', 'k_pstump', 'k_stread',
                               'k_infcolo', 'k_tdistn', 'k_rrhosts', 'k_infkill', 'p_plotinf', 'r_ctl', 'r_tdead',
                               'k_infk0', 'r_infk0', 'r_ann1', 'r_ann12', 'k_jctl', 'k_isd', 'e_bbas', 'e_bbas2']),
            'bc': ('', '', ['k_bbm', 'd_k_bbm', 'o_echom']),
            # o_vanish's RDCNTL carryover leaves /PLOT/ ITYPE = 3 (rdcntl.f DO 462); EM and KT, like IE, read ITYPE only in
            # their RCON-time constants (MORCON/HTCONS/CRCONS/REGCON), which keep the inventory habitat
            'em': ('118', '570', ['o_vanish']), 'kt': ('118', '570', ['o_vanish'])}
# BC is a metric build (rdinit.f LMTRIC): k_bbm = BBTYPE1 on FD + BBOUT + INFSIMS on the BC host stand of
# test/unit/test_root_disease.jl (bcrd.tre, its BC_TRE_RD) — the BBOUT table per HECTARE (rdbout.f FORMAT 1215/1225/1235,
# /ACRtoHA) and the RDIOUT file.
ISD['k_bbm'] = 'fort.25'
BC_HEAD = ('NOAUTOES\nNOTRIPLE\nSTDINFO        80106   231Dd        60.0     315.0      30.0       7.0\nSTDIDENT\n{sid}\n'
           'DESIGN                                        11.0       1.0\nINVYEAR       1990.0\nNUMCYCLE         6.0\nTREEFMT\n'
           '(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,\n'
           'T52,I2,T66,5I1,T54,7I1,T75,F3.0)\n')
BC_RD = [kw('RRTYPE', 3), kw('RRINIT', 0, 10, 10, 20, 0.1, 10, 3), kw('SAREA', 100), kw('BBTYPE1', 1990, 'FD', 0.0, 1.0, 0.2),
         kw('INFSIMS', 5, 'Y')]

def stand_text(v, sid, pre, rd, bbout=True, rewind=False, detail=False):
    loc, hab, _ = VARIANTS[v]
    rdin = ('RDIN\n' + '\n'.join(rd) + ('\nBBOUT' if bbout else '') + '\nEND\n') if rd is not None else ''
    return (f'STDIDENT\n{sid}\n' + kw('STDINFO', loc, hab, 60, 0, 30, 40) + '\n' +
            kw('DESIGN', -1.0, 1.0, 999.0, 50.0) + '\n' + kw('INVYEAR', 2002) + '\n' + kw('NUMCYCLE', 6) + '\nTREEFMT\n'
            '(I4,I6,F8.3,I1,A3,F6.1,F5.2,F6.1,F6.1,F5.1,I3,6I2,2I1,5I1,F4.0)\n\n' + pre + rdin +
            'DATABASE\n' + ('RDDETAIL\n' if detail else '') + 'RDSUM\nRDBBMORT\nTREELIDB       2\nEND\nTREELIST       0\nECHOSUM\n' +
            (kw('REWIND', 2) + '\n' if rewind else '') + 'TREEDATA\nPROCESS\n')

def key_text(v, case):
    if v == 'bc':
        det = case.startswith('d_') or case == 'o_echom'
        return (BC_HEAD.format(sid=f'{v}_{case}') + 'RDIN\n' +
                '\n'.join(BC_RD + (['RRDOUT'] if det else []) + (ECHO if case == 'o_echom' else [])) + '\nBBOUT\nEND\n'
                'DATABASE\n' + ('RDDETAIL\n' if det else '') +
                'RDSUM\nRDBBMORT\nTREELIDB       2\nEND\nTREELIST       0\nECHOSUM\nTREEDATA\nPROCESS\nSTOP\n')
    if case == 'm_rr':
        return ''.join(stand_text(v, sid, '', RTI, rewind=k > 0) for k, sid in enumerate(('rrA', 'rrB'))) + 'STOP\n'
    if case == 'm_ms':
        rd = ARM + [kw('BBTYPE1', 2012, 'DF', 0.0, 1.0, 0.2)]
        return ''.join(stand_text(v, sid, '', None if a is None else rd + ([kw('INFSIMS', 5, 'Y')] + ECHO if a else []),
                                  bbout=bool(a), rewind=k > 0) for k, (sid, a) in enumerate(MS)) + 'STOP\n'
    tre, rd, pre = CASES[case]
    return stand_text(v, f'{v}_{case}', pre, rd, detail=case in DETAIL) + 'STOP\n'

def _tre(v, case):
    return 'bcrd' if v == 'bc' else 'rtree' if case == 'm_rr' else CASES[case][0] if case in CASES else 'big'

def rd_block(out_lines):
    """The RD general reports GENPRT prints into a live .out, in .out order: RDDOUT's detail table (rddout.f, RRDOUT) and
    RDPR's summary table (rdpr.f) — each from the 3 blank lines above its stars through its last row — and RDBOUT's beetle
    table (rdbout.f, BBOUT): from 6 lines above its 'TREES PER ACRE|HA KILLED BY BARK BEETLES' header through the blank
    line after the last species row (2 after an 'outside' row, 1 after 'no beetle kill')."""
    import re
    blocks = []
    for h, l in enumerate(out_lines):
        if l.strip() != 'WESTERN ROOT DISEASE MODEL' or not out_lines[h - 1].startswith('* * *') or h + 3 >= len(out_lines):
            continue
        title = out_lines[h + 3]
        if re.search(r'TREES PER (ACRE|HA) KILLED BY BARK BEETLES', title):
            k = h + 10; last = k
            while k < len(out_lines):
                x = out_lines[k]
                if re.match(r'^\s+outside  ', x): last = k + 2
                elif re.search(r'no beetle kill$', x): last = k + 1
                elif re.match(r'^ \d{4} |^\s+in-|^\s{10}\S', x) or x == '': pass
                else: break
                k += 1
            blocks += out_lines[h - 3:last + 1]
            continue
        if 'DETAILED OUTPUT OF STAND ATTRIBUTES' in title:
            k, row = h + 10, r'^\d{4}  \S|^ {6}\S |^ {16}\S\S? |^-{130}$'
        elif 'SUMMARY STATISTICS FOR ROOT DISEASE' in title:
            k, row = h + 14, r'^\d{4} |^-{130}$'
        else:
            continue
        while k < len(out_lines) and re.match(row, out_lines[k]):
            k += 1
        blocks += out_lines[h - 4:k]
    return blocks

def write_trees():
    src = open(os.path.join(fix, 'escprs', 'ie_rd_entry.tre')).read().splitlines()
    big = [l for l in src if int(l[:4]) <= 16]
    open(os.path.join(here, 'big.tre'), 'w').write('\n'.join(big) + '\n')
    out, k, dead = [], 0, []
    for l in big:
        l = l.ljust(66)
        if int(l[0:4]) <= 6:
            k += 1
            if k % 3 == 0:
                l = l[:53] + '61' + str((k // 3) % 3 + 1).rjust(2) + l[57:]
            if int(l[0:4]) == 2 and len(dead) < 6:
                dead.append(l[:18] + '7' + l[19:53] + '61 2' + l[57:])
        out.append(l.rstrip())
    out += [d.rstrip() for d in dead]
    open(os.path.join(here, 'rtree.tre'), 'w').write('\n'.join(out) + '\n')
    shutil.copy(os.path.join(fix, 'rd_kw', 'tt_rd2t_cc.tre'), os.path.join(here, 'base.tre'))
    # atree.tre = rtree.tre with the annosus damage code 64 (RDDAM IDAMC 64/64 for types 1/2) in place of 61
    at = [l[:53] + '64' + l[55:] if len(l) > 55 and l[53:55] == '61' else l for l in out]
    open(os.path.join(here, 'atree.tre'), 'w').write('\n'.join(at) + '\n')

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] not in ('CaseID', 'StandID')]
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by rowid"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

TABLES = ('FVS_TreeList', 'FVS_RD_Sum', 'FVS_RD_Beetle', 'FVS_RD_Det',
          'FVS_TreeList_Metric', 'FVS_RD_Sum_Metric', 'FVS_RD_Beetle_Metric', 'FVS_RD_Det_Metric')
if __name__ == '__main__':
    write_trees()
    lines = []
    for v, (_, _, cases) in sorted(VARIANTS.items()):
        for case in cases:
            name = f'{v}_{case}'
            txt = key_text(v, case)
            open(os.path.join(here, f'{name}.key'), 'w').write(txt)
            with tempfile.TemporaryDirectory() as td:
                open(os.path.join(td, f'{name}.key'), 'w').write(txt)
                shutil.copy(os.path.join(here, _tre(v, case) + '.tre'), os.path.join(td, f'{name}.tre'))
                exe = os.path.join(PATCHED_ORA, f'FVS{v}_rdp') if case in PATCHED else os.path.join(ORA, f'FVS{v}_up')
                for _try in range(3):   # deterministic output; a run killed from outside (no .sum) is retried
                    r = subprocess.run(f'ulimit -c 0; timeout 300 {exe} --keywordfile={name}.key',
                                       shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    if os.path.exists(os.path.join(td, f'{name}.sum')): break
                    print(f'{name}: oracle rc {r.returncode} without a .sum, retrying', file=sys.stderr)
                shutil.copy(os.path.join(td, f'{name}.sum'), os.path.join(here, f'{name}.sum.save'))
                bb = rd_block(open(os.path.join(td, f'{name}.out')).read().split('\n'))
                open(os.path.join(here, f'{name}.rdout.save'), 'w').write(''.join(l + '\n' for l in bb))
                for f in UNITS.get(case, []):
                    shutil.copy(os.path.join(td, f), os.path.join(here, f'{name}.u_{f}.save'))
                if case in ISD:
                    shutil.copy(os.path.join(td, ISD[case]), os.path.join(here, f'{name}.isd.save'))
                if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], name), dirs_exist_ok=True)
                c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
                for t in TABLES:
                    lines.append(f'{name} {t} {table_hash(c, t)}')
                c.close()
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    open(os.path.join(here, 'units.map'), 'w').write(''.join(f'{v}_{c} {f}\n' for v, (_, _, cs) in sorted(VARIANTS.items())
                                                         for c in cs for f in UNITS.get(c, [])))
    open(os.path.join(here, 'trees.map'), 'w').write(''.join(f'{v}_{c} {_tre(v, c)} {ISD.get(c, "-")}\n'
                                                         for v, (_, _, cs) in sorted(VARIANTS.items()) for c in cs))
    print('\n'.join(lines))
