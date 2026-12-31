#!/usr/bin/env python3
"""Regenerate the DBS write-timing goldens from the strict live oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
FVS appends each DSNOUT row when its DBS routine is CALLed, on the connection a dated SQLOUT (EVTSTV → dbsevm.f →
DBSEXECSQL) reads, so a stand's SQL sees exactly the rows written before it runs. Each case (<case>.key.in, written by
gen_keys.py; @DB@ = the variant's tiered stands.db, @OUT@ = the output DB) carries, per stand and cycle year Y, one dated
SQLOUT per output table T: `CREATE TABLE z_<stand>_<Y>_<T> AS SELECT * FROM v_<T>` where v_<T> (created by immediate
SQLOUTs as stand A's keywords are read) counts T's rows GROUP BY StandID[, Year[, Removal_Code]]. A statement whose table
is not written yet fails to PREPARE and stays pending (no OPDONE): FVS retries it in EVMON phase 2 (grincr.f:367) and in
FMMAIN's EVTSTV(Y) (fmmain.f:220), so each snapshot records the first of EVMON(1,1) / EVMON(2,1) / FMMAIN at which T
exists, or is absent. Cases:
  sn_timing  FVSsn_up, stands 157577477010854 (1972) then 200267456010854 (2002): TREELIST/CUTLIST/ATRTLIST/STRCLASS,
             THINBBA in cycle 3 (its CutList appears at phase 2), every FFE report + SIMFIRE in cycle 4 (FMMAIN-time
             BurnReport/Mortality/Consumption), CANFPROF, ECON, COMPUTE; stand 2 sees stand 1's end-of-stand
             FVS_Summary / FVS_Compute and its own partial rows.
  ie_timing  FVSie_up (western, FFE), stands 3285544010690 (2002) then 11855985010690 (2006): as above (FVS_PotFire) plus
             dwarf mistletoe (MISTPINF, MISTPRT ⇒ FVS_DM_*), root disease (RRTYPE 1 ⇒ FVS_RD_Sum; stand A's RRDOUT ⇒
             FVS_RD_Det, stand B has none) and REGREPTS.
  sn_pct     private FVSsn_rvalfix (strict FVSsn objects + docs/patches/livecrash_dbsprssql_rval_uninit.patch; built by
             /workspace/.fvsup/tmp/dbst1224/build.sh sn): an unknown %token% in a scheduled SQLOUT takes the stale RVAL
             (0 before any EVLDX); the LIKE 'FVS%' statement that crashed FVSsn_up (SIGFPE, dbsprssql.f:103) fails cleanly.
             Stand 2 has no FFE (no FMMAIN EVTSTV retry): a thin-year CutList snapshot is first seen in EVMON phase 2.
    python3 make_goldens.py [/path/to/oracles [/path/to/FVSsn_rvalfix]]
Writes <case>.snap: one line per snapshot table, `<name>\\t<rows>` (each row's columns '|'-joined, NULL as 'NULL', rows
sorted and ' ; '-joined). test/integration/test_dbs_timing.jl dumps FVSjl's output DB alike and compares.
sn_pct is a value of the repaired reference (test/harness/sweep/reference; dbsprssql_event_monitor_names)."""
import os, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
PATCHED = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/tmp/dbst1224/sn/FVSsn_rvalfix'
CASES = [('sn_timing', 'sn', os.path.join(ORA, 'FVSsn_up')), ('ie_timing', 'ie', os.path.join(ORA, 'FVSie_up')),
         ('sn_pct', 'sn', PATCHED)]

def dump(path):
    c = sqlite3.connect(path)
    out = []
    for (n,) in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'z\\_%' ESCAPE '\\' ORDER BY name"):
        rows = sorted('|'.join('NULL' if x is None else str(x) for x in r) for r in c.execute(f'SELECT * FROM {n}'))
        out.append(n + '\t' + ' ; '.join(rows))
    return '\n'.join(out) + '\n'

for case, v, exe in CASES:
    txt = open(os.path.join(here, f'{case}.key.in')).read()
    with tempfile.TemporaryDirectory(dir=os.environ.get('DBST_TMP')) as td:
        shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
        open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', 'out.db'))
        subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        open(os.path.join(here, f'{case}.snap'), 'w').write(dump(os.path.join(td, 'out.db')))
    print(case, sum(1 for _ in open(os.path.join(here, f'{case}.snap'))), 'snapshots')
