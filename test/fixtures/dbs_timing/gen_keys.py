#!/usr/bin/env python3
"""Generate the DBS write-timing keyfiles (<case>.key.in). Each stand carries a dated SQLOUT matrix: at every cycle year Y
and for every output table T, `CREATE TABLE z_<stand>_<Y>_<T> AS SELECT <group cols>, count(*) FROM T GROUP BY ...` — a
snapshot of the rows of T FVS has written when the statement runs. A statement on a table not written yet fails to PREPARE
and stays pending: FVS retries it in EVMON phase 2 and in FMMAIN's EVTSTV(Y), so the snapshot records the first of those
points at which the table exists (or nothing). Run: python3 gen_keys.py (writes the .key.in files next to it), then
make_goldens.py."""
import os
here = os.path.dirname(os.path.abspath(__file__))

def kw(name, *f):
    s = name.ljust(10)
    for x in f: s += str(x).rjust(10)
    return s

# table -> GROUP BY columns (StandID always first)
TABLES = {
    'FVS_Cases': [], 'FVS_InvReference': [], 'FVS_CalibStats': [], 'FVS_Error': [],
    'FVS_Summary': ['Year'], 'FVS_Compute': ['Year'], 'FVS_TreeList': ['Year'], 'FVS_CutList': ['Year'],
    'FVS_ATRTList': ['Year'], 'FVS_StrClass': ['Year', 'Removal_Code'],
    'FVS_Carbon': ['Year'], 'FVS_Hrv_Carbon': ['Year'], 'FVS_Fuels': ['Year'], 'FVS_SnagSum': ['Year'],
    'FVS_SnagDet': ['Year'], 'FVS_Down_Wood_Vol': ['Year'], 'FVS_Down_Wood_Cov': ['Year'], 'FVS_CanProfile': ['Year'],
    'FVS_BurnReport': ['Year'], 'FVS_Mortality': ['Year'], 'FVS_Consumption': ['Year'],
    'FVS_PotFire_Cond': [], 'FVS_EconSummary': ['Year'], 'FVS_EconHarvestValue': ['Year'],
}
NOSTAND = {'FVS_EconHarvestValue'}          # dbsecharv.f: CaseID, no StandID column
EAST = {'FVS_PotFire_East': ['Year']}
WEST = {'FVS_PotFire': ['Year'], 'FVS_DM_Stnd_Sum': ['Year'], 'FVS_DM_Spp_Sum': ['Year'], 'FVS_DM_Sz_Sum': ['Year'],
        'FVS_RD_Sum': ['Year'], 'FVS_RD_Det': ['Year'], 'FVS_Regen_Ingrow': ['Year']}

def stand(L, sid, tag, years, thin_yr, fire_yr, extra_tbls, ext_kw, db_extra):
    L += ['STDIDENT', sid, 'DATABASE', 'DSNout', '@OUT@', 'DSNin', '@DB@',
          'StandSQL', "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL',
          'TreeSQL', "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL',
          'SUMMARY', 'TREELIDB', 'CUTLIDB', 'ATRTLIDB', 'COMPUTDB', 'STRCLSDB', 'CALBSTDB', 'CARBREDB', 'POTFIRDB',
          'FUELSOUT', 'SNAGSUDB', 'SNAGOUDB', 'DWDVLDB', 'DWDCVDB', 'BURNREDB', 'MORTREDB', 'FUELREDB'] + db_extra + ['END']
    L += [kw('NUMCYCLE', '5.0'), kw('TREELIST', 0), kw('CUTLIST', 0), kw('ATRTLIST', 0), 'STRCLASS',
          kw('THINBBA', thin_yr, '60.0')]
    L += ['FMIn', 'CARBREPT', 'POTFIRE', 'SNAGSUM', 'SNAGOUT', 'FUELOUT', 'DWDVLOUT', 'DWDCVOUT', 'BURNREPT', 'MORTREPT',
          'FUELREPT', 'CANFPROF', kw('SIMFIRE', fire_yr, '10.00', 1, '50.0'), 'End']
    L += ext_kw
    L += [kw('COMPUTE', 0), 'XBBA = BBA', 'END']
    tbls = dict(TABLES); tbls.update(extra_tbls)
    L.append('DATABASE')
    if tag == 'A':
        # immediate SQLOUTs (run as the keywords are read): one counting view per table — SQLite resolves a view's table
        # only when it is queried, so a snapshot of a table not written yet still fails to PREPARE. The views keep the
        # dated statements short (FVS keeps all SQLOUT text of a stand in MXCACT=10000 characters, OPCOM.F77).
        for t, g in tbls.items():
            cols = ','.join(([] if t in NOSTAND else ['StandID']) + g)
            L += ['SQLOUT', f"CREATE VIEW v_{t[4:]} AS SELECT {cols},count(*) AS n FROM {t} GROUP BY {cols}", 'EndSQL']
    for y in years:
        for t in tbls:
            L += [kw('SQLOUT', y), f"CREATE TABLE z_{tag}_{y}_{t[4:]} AS SELECT * FROM v_{t[4:]}", 'EndSQL']
    L += ['END', 'PROCESS']

ECON = ['ECON', kw('ANNUCST', '10.0'), kw('HRVRVN', '30.0', 3, '0.0', 'ALL'), 'End']
# SN: two stands (stand 2 sees stand 1's end-of-stand tables), thin + SIMFIRE + ECON
L = []
stand(L, '157577477010854', 'A', [1972, 1977, 1982, 1987, 1992], 1982, 1987, EAST, ECON, ['ECONRPTS'])
stand(L, '200267456010854', 'B', [2002, 2007, 2012, 2017, 2022], 2007, 2012, EAST, ECON, ['ECONRPTS'])
L.append('STOP')
open(os.path.join(here, 'sn_timing.key.in'), 'w').write('\n'.join(L) + '\n')

# IE (western, FFE + dwarf mistletoe + root disease + regeneration report)
MIS = ['MISTOE', kw('MISTPINF', 1, 0, '1.0', '3.0'), 'MISTPRT', 'END']
RD = ['RDIN', kw('RRTYPE', 1), kw('SAREA', '1.0'), kw('RRINIT', 0, 1, '10.0', '50.0', '0.5', '1.0'), 'End']
# stand A asks for the detailed RD report (RRDOUT ⇒ IRDOUT=1, rdin.f:1395): RDPR's RDDOUT writes FVS_RD_Det; stand B has
# RDDETAIL without RRDOUT, so no FVS_RD_Det rows (rdpr.f:107).
L = []
stand(L, '3285544010690', 'A', [2002, 2012, 2022, 2032, 2042], 2012, 2022, WEST, MIS + RD[:-1] + ['RRDOUT', 'End'],
      ['MISRPTS', 'RDSUM', 'RDDETAIL', 'REGREPTS'])
stand(L, '11855985010690', 'B', [2006, 2016, 2026, 2036, 2046], 2016, 2026, WEST, MIS + RD,
      ['MISRPTS', 'RDSUM', 'RDDETAIL', 'REGREPTS'])
L.append('STOP')
open(os.path.join(here, 'ie_timing.key.in'), 'w').write('\n'.join(L) + '\n')

# sn_pct (oracle: private FVSsn_rvalfix; both stands, docs/patches/livecrash_dbsprssql_rval_uninit.patch): a scheduled SQLOUT's unknown
# %token% takes DBSPRSSQL's RVAL — the last value EVLDX loaded, 0 before any (dbsprssql.f:100 tests IRETVAL, not IRC). In
# the stock build RVAL is an uninitialised stack local and a LIKE 'FVS%' pattern (the rest of the statement becomes the
# "token") crashed FVSsn_up with SIGFPE at IFIX (dbsprssql.f:103) from FMMAIN's EVTSTV(IYR).
L = ['STDIDENT', '157577477010854', 'DATABASE', 'DSNout', '@OUT@', 'DSNin', '@DB@',
     'StandSQL', "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL',
     'TreeSQL', "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL', 'SUMMARY', 'END',
     kw('NUMCYCLE', '2.0'), 'FMIn', 'CARBREPT', 'End', 'DATABASE',
     kw('SQLOUT', 1972), 'CREATE TABLE z_pct_1 AS SELECT %NoSuchVar% AS v', 'EndSQL',
     kw('SQLOUT', 1972), "CREATE TABLE z_pct_2 AS SELECT name FROM sqlite_master WHERE name LIKE 'FVS%'", 'EndSQL',
     kw('SQLOUT', 1977), 'CREATE TABLE z_pct_3 AS SELECT %BBA% AS a, %NoSuchVar% AS b', 'EndSQL',
     'END', 'PROCESS']
# a second stand WITHOUT FFE (FMMAIN returns at once, .NOT.LFMON — no EVTSTV(IYR) retry): a snapshot dated at the thin
# year first sees FVS_CutList in EVMON phase 2 (grincr.f:367, after CUTS cuts.f:1738); the post-cut StrClass row
# (grincr.f:355) is not in the phase-1 snapshot of a table that already exists.
L += ['STDIDENT', '200267456010854', 'DATABASE', 'DSNout', '@OUT@', 'DSNin', '@DB@',
      'StandSQL', "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL',
      'TreeSQL', "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'", 'EndSQL',
      'SUMMARY', 'CUTLIDB', 'STRCLSDB', 'END',
      kw('NUMCYCLE', '3.0'), kw('CUTLIST', 0), 'STRCLASS', kw('THINBBA', 2007, '60.0'), 'DATABASE']
for y in (2002, 2007, 2012):
    for t, g in (('CutList', 'StandID,Year'), ('StrClass', 'StandID,Year,Removal_Code')):
        L += [kw('SQLOUT', y), f"CREATE TABLE z_nf_{y}_{t} AS SELECT {g},count(*) AS n FROM FVS_{t} GROUP BY {g}", 'EndSQL']
L += ['END', 'PROCESS', 'STOP']
open(os.path.join(here, 'sn_pct.key.in'), 'w').write('\n'.join(L) + '\n')
