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
    base.tre  = test/fixtures/rd_kw/tt_rd2t_cc.tre (300 records) — the RRJUMP case, whose big.tre+THINBBA form is an
                open pre-existing cut-path divergence (docs: /workspace/.postswap/resume/rdkw-1224.md)
Writes <v>_<case>.key, <v>_<case>.sum.save and tables.sha256: SHA-256 per table (FVS_TreeList, FVS_RD_Sum, FVS_RD_Beetle)
over every column but CaseID/StandID (so a case and its control compare) in rowid order (REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N';
'|'-joined, '\\n'-ended); 'absent' when the oracle did not create the table. test/integration/test_rdin_keywords.jl hashes
FVSjl's FVSOut.db alike."""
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
    'p_plotinf': ('big', ARM + [kw('PLOTINF', 3), '   1 0.50', '   4 0.30', '-999'], ''),   # vs k_ctl
    'r_ctl': ('rtree', RTI, ''),                                                 # RRTREIN (vs k_ctl)
    'r_tdead': ('rtree', RTI + [kw('TIMEDEAD', 1, 1, 30, 30, 30)], ''),          # vs r_ctl (inventory stumps age)
}
# INFKILL 0 (PKILLS = 0) traps in the strict oracles (rdmort.f:147 CURAGE = PROPI*YTKILL/PKILLS 0/0; RRTREIN also
# rdranp.f:86 NINT(5/PROPIN) from RDSETP's TPROP = PKILLS*0.65): goldens from the PRIVATE patched FVS<v>_rdm0
# (/workspace/.fvsup/tmp/rdmort0, docs/patches/livecrash_rd_pkills0.patch; docs/FVS_SOURCE_BUGS.md)
PATCHED = {'k_infk0', 'r_infk0'}
PATCHED_ORA = os.environ.get('RDM0', '/workspace/.fvsup/tmp/rdmort0')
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
VARIANTS = {'ie': ('118', '570', sorted(CASES)),
            'bm': ('614', '', ['k_ctl', 'k_actl', 'k_bb1', 'k_bb2', 'k_bb3', 'k_bb4', 'k_wind', 'k_pstump', 'k_stread',
                               'k_infcolo', 'k_tdistn', 'k_rrhosts', 'k_infkill', 'p_plotinf', 'r_ctl', 'r_tdead',
                               'k_infk0', 'r_infk0', 'r_ann1', 'r_ann12'])}

def key_text(v, case):
    loc, hab, _ = VARIANTS[v]
    tre, rd, pre = CASES[case]
    return (f'STDIDENT\n{v}_{case}\n' + kw('STDINFO', loc, hab, 60, 0, 30, 40) + '\n' +
            kw('DESIGN', -1.0, 1.0, 999.0, 50.0) + '\n' + kw('INVYEAR', 2002) + '\n' + kw('NUMCYCLE', 6) + '\nTREEFMT\n'
            '(I4,I6,F8.3,I1,A3,F6.1,F5.2,F6.1,F6.1,F5.1,I3,6I2,2I1,5I1,F4.0)\n\n' + pre + 'RDIN\n' + '\n'.join(rd) +
            '\nBBOUT\nEND\nDATABASE\nRDSUM\nRDBBMORT\nTREELIDB       2\nEND\nTREELIST       0\nECHOSUM\nTREEDATA\n'
            'PROCESS\nSTOP\n')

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

TABLES = ('FVS_TreeList', 'FVS_RD_Sum', 'FVS_RD_Beetle')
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
                shutil.copy(os.path.join(here, CASES[case][0] + '.tre'), os.path.join(td, f'{name}.tre'))
                exe = os.path.join(PATCHED_ORA, f'FVS{v}_rdm0') if case in PATCHED else os.path.join(ORA, f'FVS{v}_up')
                subprocess.run(f'ulimit -c 0; timeout 300 {exe} --keywordfile={name}.key',
                               shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                shutil.copy(os.path.join(td, f'{name}.sum'), os.path.join(here, f'{name}.sum.save'))
                if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], name), dirs_exist_ok=True)
                c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
                for t in TABLES:
                    lines.append(f'{name} {t} {table_hash(c, t)}')
                c.close()
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    open(os.path.join(here, 'trees.map'), 'w').write(''.join(f'{v}_{c} {CASES[c][0]}\n' for v, (_, _, cs) in
                                                         sorted(VARIANTS.items()) for c in cs))
    print('\n'.join(lines))
