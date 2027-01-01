#!/usr/bin/env python3
"""Regenerate the ESTAB SPECMULT / HTADJ goldens (estb/esin.f options 7/15 → activities 95/442, applied by ESNUTR when due:
strp/esnutr.f:50-91, estb/esnutr.f:60-104, ak/esnutr.f:72-118) from the strict FVS<v>_up oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Each case = a tiered FIA stand (test/fixtures/tiered/<v>/stands.db; STANDS[v] unless the case names one) with an ESTAB
block of PLANT cards plus the cards below.
Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256 (SHA-256 over FVS_TreeList rows, every
column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended,
ordered by Year,TreeIndex). test/integration/test_esopts.jl hashes FVSjl alike.
Values of runs with a fire or snags come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up): fmsadd_broken_top_mean_height.
"""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
STANDS = {'ie': '11855985010690', 'ut': '2390216010690', 'ak': '10706662010497', 'sn': '156207237010854',
          'ls': '103337570010661', 'em': '196378260020004', 'kt': '22404917010497', 'ci': '3257268010690'}
SP = {'ie': ('DF', 'LP'), 'ut': ('DF', 'AF'), 'ak': ('WS', 'WH'), 'sn': ('LP', 'SU'), 'ls': ('JP', 'RM'), 'em': ('DF', 'LP'),
      'kt': ('DF', 'LP'), 'ci': ('DF', 'LP')}
def plants(v):
    a, b = SP[v]
    return kw('PLANT', 2, a, 300) + kw('PLANT', 2, b, 300) + kw('PLANT', 4, a, 300) + kw('PLANT', 4, b, 300)
def dated(v):
    a, b = SP[v]   # cycle-3 cards: the cycle-2 plantings keep the defaults, the cycle-4 ones see the new values
    return (kw('HTADJ', 3, a, 5.0) + kw('HTADJ', 3, 0, 2.0) + kw('HTADJ', 3, b, -1.0) + kw('SPECMULT', 3, 0, 0.3) +
            kw('SPECMULT', 3, a, 2.0))
CASES = {f'{v}_dated': (v, dated(v)) for v in ('ie', 'ut', 'ak', 'sn')}
CASES.update({
    # the last card of a cycle wins; a later cycle overrides; blank value ⇒ FVS04 (ignored); negative SPECMULT ⇒ 0
    'ie_seq': ('ie', kw('HTADJ', 1, 'DF', 3.0) + kw('HTADJ', 4, 'DF', -2.0) + kw('HTADJ', 2, 'DF') +
               kw('SPECMULT', 1, 'LP', -1.0) + kw('SPECMULT', 4, 0, 1.5)),
    # PARMS forms (OPNEWC, evaluated when ESNUTR's OPGET fetches them): species index + an expression
    'ie_parms': ('ie', kw('HTADJ', 3, 'PARMS(3, 2*2.5)') + kw('SPECMULT', 3, 'PARMS(0, CYCLE/10)')),
    'ut_parms': ('ut', kw('HTADJ', 3, 'PARMS(0, 1.5+CYCLE)')),
    # ... with a variable of the fire model: ESNUTR comes after FMMAIN (gradd.f:118, :229), so FIRE is 1 in the cycle of the fire
    'ie_parms_fire': ('ie', kw('PLANT', 2, 'PARMS(3, 100+200*FIRE, 100, 0, 0, 0)') + kw('PLANT', 2, 'LP', 300) + kw('NATURAL', 2, 'WL', 50) +
                      kw('HTADJ', 2, 'PARMS(0, 3*FIRE)') + kw('SPECMULT', 2, 'PARMS(0, 1+FIRE)'),
                      'FMIN\n' + kw('SIMFIRE', 2, 8.0, 1, 70, 1) + 'END\n', False),
    # HTADJ -10 floors every planted height at XMIN (strp/estab.f:488-489, ls/estab.f:492-493): pins the XMIN tables —
    # SN species 73-90 (sn/blkdat.f:67-76; jl had 0) and every LS species (ls/blkdat.f:80-87; jl had 0.5)
    'sn_xmin': ('sn', kw('PLANT', 2, 'OH', 300) + kw('PLANT', 2, 'WK', 300) + kw('PLANT', 2, 'BK', 300) + kw('HTADJ', 1, 0, -10.0)),
    'ls_xmin': ('ls', kw('PLANT', 2, 'BF', 300) + kw('PLANT', 2, 'NP', 300) + kw('HTADJ', 1, 0, -10.0)),
    # DESIGN counts a nonstockable point no record marks: esplt2.f:80-100 keeps all 4 tree-data points as establishment
    # points (NPTIDS 4, not IPTINV-NONSTK = 3) — the DUPNPT/IDUP replication and so every planted record
    'ut_pts': ('ut', '', kw('DESIGN', '', '', '', 4.0, 1.0)),
    # dated MANAGED = OPNEW activity 82 with field 2 as is (blank => 0, initre.f:10000-10020), applied by MULTS(7) at the
    # top of each growth cycle's DGDRIV (sn/dgdriv.f, em/dgdriv.f): MANAGD drives the SN/EM DGF planted/managed term
    'sn_managed': ('sn', '', kw('MANAGED', 3, 1.0) + kw('MANAGED', 5)),
    # ESRANSD (esin.f option 17 -> ESRNSD): reseeds the establishment stream that the NTALLY==1 ESDRAW is drawn from; an
    # even seed is forced odd (esrann.f ENTRY ESRNSD)
    'ie_esransd': ('ie', kw('ESRANSD', 12345.0)),
    'sn_esransd': ('sn', kw('ESRANSD', 12352.0)),   # forced to 12353: ESDRAW 9669 (12352 itself draws 9667)
    'em_managed': ('em', '', kw('MANAGED') + kw('MANAGED', 3, 0.0) + kw('MANAGED', 4, 1.0)),
})

# BUDWORM (esin.f option 8 -> IBWHST windows) read by ESTIME (estb/estime.f) at the five estab.f sites. The dated-tally cases
# thin the stand in its second cycle (T) and tally it with TALLYONE/TALLYTWO, so every site runs with its own window.
def bw_tally(v, t, cards):
    return (v, kw('TALLYONE', t, t) + kw('TALLYTWO', t + 10, t) + cards, kw('THINBTA', t, 60.0), False)
for v, t in (('ie', 2016), ('em', 2022), ('kt', 2013)):
    # 1-3 budworm years before the event (ESDLAY BBW1) + an outbreak after it; MECHPREP/BURNPREP plots at their own window
    CASES[f'{v}_bwtally'] = bw_tally(v, t, kw('MECHPREP', t, 40.0) + kw('BURNPREP', t, 30.0) + kw('BUDWORM', t - 4, t - 2) +
                                     kw('BUDWORM', t + 2, t + 6))
    # 5 years before (BBW2) and through both tallies (subsequent BBW/CBW: BWB4+BWAF > 2)
    CASES[f'{v}_bwlong'] = bw_tally(v, t, kw('BUDWORM', t - 6, t + 12))
CASES.update({
    # the AUTOES ingrowth tally's windows (IDSDAT = IY(ICYC+1)-20): the PLANTed trees + every ingrowth cohort move
    'ie_budworm': ('ie', kw('BUDWORM', 1985, 2005)),
    # blank field 2 = field 1; a zero or inverted window = FVS04; the 21st window = "EXCEEDED MAX" + FVS01
    'ie_bwcards': ('ie', kw('BUDWORM', 2021) + kw('BUDWORM', 0, 2000) + kw('BUDWORM', 2010, 2000) +
                   ''.join(kw('BUDWORM', 1990 + i, 1990 + i) for i in range(19)) + kw('BUDWORM', 2036, 2046)),
    # site preps dated after the disturbance: IPREP 2|3 plots run ESTOCK/ESTPP/ESNSPE/ESPADV/ESPSUB at
    # TIME=FLOKDT+1-ZMECH|ZBURN (estab.f:555-561, :631-637), ZMECH/ZBURN kept in /ESHAP/ for the TALLYTWO
    'ie_lateprep': ('ie', kw('TALLYONE', 2016, 2016) + kw('TALLYTWO', 2026, 2016) + kw('MECHPREP', 2019, 40.0) +
                    kw('BURNPREP', 2021, 30.0), kw('THINBTA', 2016, 60.0), False),
    'ie_lateprep_bw': ('ie', kw('TALLYONE', 2016, 2016) + kw('TALLYTWO', 2026, 2016) + kw('MECHPREP', 2019, 40.0) +
                       kw('BURNPREP', 2021, 30.0) + kw('BUDWORM', 2017, 2020) + kw('PLANT', 2018, 'DF', 200),
                       kw('THINBTA', 2016, 60.0), False),
    # STOCKADJ 0: no stocking model, the planted ESSUBH reads the plot's :642 window (IEVTYR by IPREP)
    'ie_bwnostock': ('ie', kw('TALLYONE', 2016, 2016) + kw('MECHPREP', 2019, 40.0) + kw('BURNPREP', 2021, 30.0) +
                     kw('BUDWORM', 2017, 2020) + kw('PLANT', 2018, 'DF', 200) + kw('STOCKADJ', 1, 0.0),
                     kw('THINBTA', 2016, 60.0), False),
    # mutation-killing windows (2026-12-24): BWB4 = 4 exactly (ESDLAY advance BBW2 needs BWB4 > 3.5, esdlay.f);
    # BWB4+BWAF = 3 exactly (subsequent IBW > 2); STOCKADJ 0 with planted LODGEPOLE (the only ie/essubh.f species with
    # the BWAF/BWB4 term, case 7) on MECHPREP/BURNPREP plots (each plot's own :642 window); a MECHPREP dated before the
    # disturbance year (ESETPR floors ZMECH at ZHARV=IDSDAT, estab.f:267-268); and an ingrowth tally after a prep tally
    # with a budworm year at ZHARV−1 (estab.f:250-255 ZHARV=FLOAT(KDT+1)−SHORTY).
    'ie_bw4': bw_tally('ie', 2016, kw('BUDWORM', 2012, 2015)),
    'ie_bw3': bw_tally('ie', 2016, kw('BUDWORM', 2014, 2016)),
    'ie_bwnostock_lp': ('ie', kw('TALLYONE', 2016, 2016) + kw('MECHPREP', 2019, 40.0) + kw('BURNPREP', 2021, 30.0) +
                        kw('BUDWORM', 2017, 2020) + kw('PLANT', 2018, 'LP', 300) + kw('STOCKADJ', 1, 0.0),
                        kw('THINBTA', 2016, 60.0), False),
    'ie_prepfloor': ('ie', kw('TALLYONE', 2016, 2019) + kw('MECHPREP', 2017, 50.0) + kw('BURNPREP', 2017, 30.0) +
                     kw('BUDWORM', 2012, 2022), kw('THINBTA', 2016, 60.0), False),
    'ie_bwingrow_prep': ('ie', kw('TALLYONE', 2016, 2016) + kw('MECHPREP', 2016, 50.0) + kw('BURNPREP', 2016, 30.0) +
                         kw('BUDWORM', 2024, 2024) + kw('BUDWORM', 2034, 2034), kw('THINBTA', 2016, 60.0), False),
    # CI (STOCKADJ 0 by default, ci/esinit.f): planted lodgepole's ESSUBH BWAF/BWB4 term (ci/essubh.f case 7)
    'ci_bwplant': ('ci', kw('PLANT', 2, 'LP', 300) + kw('PLANT', 4, 'LP', 300) + kw('BUDWORM', 1990, 2010) +
                   kw('BUDWORM', 2016, 2030), '', False),
})

# EZCRUISE (esin.f option 9: INADV=1 on a stand WITH inventory trees) — estab.f:319/511 skip the ESB inventory-stocking
# calibration in the AUTOES ingrowth tallies (ie/em) and in a dated TALLYONE after a thin (ie_ezcruise_t).
CASES.update({
    'ie_ezcruise': ('ie', kw('EZCRUISE'), '', False),
    'ie_ezcruise_t': ('ie', kw('EZCRUISE') + kw('TALLYONE', 2016, 2016), kw('THINBTA', 2016, 60.0), False),
    'em_ezcruise': ('em', kw('EZCRUISE'), '', False),
    # automatic tallies off: an EZCRUISE stand WITH trees is not a bare stand (esnutr.f:331 ITRN.EQ.0) — no establishment
    'ie_ezcruise_na': ('ie', kw('EZCRUISE') + kw('NOINGROW') + kw('NOAUTALY'), '', False),
})

# DESIGN declaring one point more than the tree data (a DESIGN card after the DATABASE block, so IPTINV 5 is final only at
# INITRE's end): esplt2.f:184-193 pads a record-less point whose PSLO/PASP −1 resolve to the stand XXSLP/XXASP (:216-227), which
# the AUTOES ingrowth stocking (ESTOCK PN, ESB1(BAAINV)), ESTPP and the species/height models read for that point. FVSjl had sized
# the per-point topography at TreeSQL time (4 points) and fell back to point 1's slope/aspect (IE 2016 TPA 2410 vs 2378).
CASES.update({
    'ie_design5': ('ie', '', kw('DESIGN', '', '', '', 5.0, 0.0), False),
    'kt_design5': ('kt', '', kw('DESIGN', '', '', '', 5.0, 0.0), False, '196396140020004'),
    # EZCRUISE on a stand WITH trees sets INADV (esin.f:348-350) but not LSTKNT/IPTKNT (only initre.f:280-292's IREC1<1
    # does): the padded record-less point still gets the stand slope/aspect (esplt2.f:72-77,216-227), which only the
    # separate inventory-bare latch (estab.inv_bare) keeps — a merged inadv would leave it the zero PSLO.
    'ie_ezcruise_d5': ('ie', kw('EZCRUISE'), kw('DESIGN', '', '', '', 5.0, 0.0), False),
})

# TT planted ponderosa pine (tt/essubh.f CASE(10)): HHT = EXP(PN + EMSQR·DILATE·BNORM·0.49076) with PN reading the plot's
# BAA = BAAA(NNID) clamped [1,400] (strp/estab.f:349-352; dense.f:212-213 post-growth OVERSTORY BA ×PI/GROSPC) and
# UPRE(IPREP); IPPREP from the plot data when LOAD=1 (strp/estab.f:207-226), else ESPREP/ESETPR sampling. Occupied stands:
#   tt_pp      the single-point FIA stand of the original report (BAAA 155.8 vs the stale stand BA 133.7);
#   tt_pp4     4 inventory points (a BAAA per point);  tt_ppgap  3 tree points + 1 padded point (BAAA 0 ⇒ BAA 1);
#   tt_pplate  PLANT in cycle 3, > 20 yr past the inventory: strp/estab.f:94-98 clears LOAD ⇒ ESPREP 75/20/5 site preps;
#   tt_ppmech  MECHPREP/BURNPREP in the planting cycle (ESETPR IP=0 ⇒ LOAD 0; UPRE 0.20729 / 0.18491).
TT_PP = kw('PLANT', 2, 'PP', 300)
CASES.update({
    'tt_pp': ('tt', TT_PP, '', False, '2780339010690'),
    'tt_pp4': ('tt', TT_PP, '', False, '2750433010690'),
    'tt_ppgap': ('tt', TT_PP, '', False, '275429817489998'),
    'tt_pplate': ('tt', kw('PLANT', 3, 'PP', 300) + kw('PLANT', 3, 'DF', 100), '', False, '335002534489998'),
    'tt_ppmech': ('tt', TT_PP + kw('MECHPREP', 2, 40.0) + kw('BURNPREP', 2, 30.0), '', False, '2750433010690'),
})

# PLANT/NATURAL field 7 shade code (ISHADE=IFIX(PRMS(6)); strp/estab.f:293-310,441-462, estb/estab.f:426-443,992-1014,
# ls/estab.f:300-313,446-467): 1 ⇒ PTREE·NPTIDS·FTEMP/SUM1 (more trees on the plots with more overstory BA), 2 ⇒
# PTREE·NPTIDS·(SUM1/FTEMP)/SUM2 (more on the open plots); FTEMP = the plot's BAA = BAAA(IPTIDS(NN)) in [1,400], SUM1/SUM2
# over the points with TBAAA = max(BAAA, 1). Multi-point stands so the plot BAAA differ (strp TT, estb IE, ls NE/CS/LS).
def shade(sp, code, yr=2, tpa=300):
    return kw('PLANT', yr, sp, tpa, '', '', '', float(code))
CASES.update({
    'tt_shade1': ('tt', shade('DF', 1), '', False, '2750433010690'),
    'tt_shade2': ('tt', shade('DF', 2) + shade('PP', 2), '', False, '2750433010690'),
    'ie_shade1': ('ie', shade('DF', 1), '', False),
    'ie_shademix': ('ie', shade('DF', 1) + shade('LP', 2) + shade('WL', 0) + shade('DF', 2, 4), '', False),
    'ne_shade2': ('ne', shade('RM', 2) + shade('WP', 1), '', False, '259381087489998'),
    'cs_shade1': ('cs', shade('WO', 1) + shade('RM', 2, 3), '', False, '1229648290290487'),
    'ls_shade2': ('ls', shade('JP', 2), '', False, '891345852290487'),
})

def key_text(v, cards, pre='', plant=True, stand=None):
    return (f'STDIDENT\n{stand or STANDS[v]}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" + pre + "NUMCYCLE         5.0\n"
            'ESTAB\n' + (plants(v) if plant else '') + cards + 'END\n' +
            'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + 'ECHOSUM\nPROCESS\nSTOP\n')

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

if __name__ == '__main__':
    lines = []
    for case, spec in sorted(CASES.items()):
        v, cards = spec[0], spec[1]
        txt = key_text(v, cards, *spec[2:])
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            subprocess.run(f'ulimit -c 0; {os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], case), dirs_exist_ok=True)
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            lines.append(f'{case} FVS_TreeList {table_hash(c, "FVS_TreeList", "Year,TreeIndex")}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
