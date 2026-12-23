#!/usr/bin/env python3
"""Regenerate the WRD RDEND-kill → FFE snag goldens (test/unit/test_rd_snag_live.jl) from the strict oracle. Run from anywhere:
    python3 make_goldens.py [/path/to/FVStt_up [case ...]]
For every case runs FVStt_up on <case>.key + <case>.tre in a temp dir (core dumps off) and writes
  <case>.live.sum        the .sum data rows (the -999 header line, which carries the run date/time, dropped)
  <case>_tl_live.csv     every FVS_TreeList row: Year,TreeIndex,TPA,DBH,Ht,MortPA (ordered by Year,TreeIndex)
  <case>.rd_sum.tsv      FVS_RD_Sum, <case>.snag_sum.tsv FVS_SnagSum, <case>.snag_det.tsv FVS_SnagDet: a header of the
                         column names (CaseID/StandID dropped), then the rows in the oracle's INSERT order (rowid) — the
                         FVS_SnagDet order is dbsfmdsnag.f's DO JYR (newest deaths first) / DO IDC / DO JCL
REALs are written as Python repr of the stored double, INTEGER as decimal, TEXT verbatim."""
import os, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVStt_up'
CASES = ['tt_rdsnag_arm', 'tt_rdsnag_trip', 'tt_rdsnag_fire', 'tt_rdsnag_firetrip', 'tt_fire_nord']
# tt_fire_nord = tt_rdsnag_fire without RDIN/RDSUM: the no-RD non-tripling fire cycle (MortPA = FMKILL(1)'s WK2)
TABLES = [('FVS_RD_Sum', 'rd_sum'), ('FVS_SnagSum', 'snag_sum'), ('FVS_SnagDet', 'snag_det')]
here = os.path.dirname(os.path.abspath(__file__))
only = set(sys.argv[2:])
for case in CASES:
    if only and case not in only:
        continue
    with tempfile.TemporaryDirectory() as td:
        for ext in ('.key', '.tre'):
            shutil.copy(os.path.join(here, case + ext), td)
        subprocess.run(f'ulimit -c 0; {ORA} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l for l in open(os.path.join(td, case + '.sum')).read().splitlines() if l.strip()][1:]
        open(os.path.join(here, case + '.live.sum'), 'w').write('\n'.join(rows) + '\n')
        c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
        with open(os.path.join(here, case + '_tl_live.csv'), 'w') as f:
            f.write(f'# {os.path.basename(ORA)} FVS_TreeList: Year,TreeIndex,TPA,DBH,Ht,MortPA\n')
            for r in c.execute('select Year,TreeIndex,TPA,DBH,Ht,MortPA from FVS_TreeList order by Year,TreeIndex'):
                f.write(','.join(str(v) for v in r) + '\n')
        for table, ext in TABLES:
            if not c.execute("select 1 from sqlite_master where name=?", (table,)).fetchone():
                continue
            cols = [r[1] for r in c.execute(f'pragma table_info({table})') if r[1] not in ('CaseID', 'StandID')]
            with open(os.path.join(here, f'{case}.{ext}.tsv'), 'w') as f:
                f.write('\t'.join(cols) + '\n')
                for r in c.execute(f"select {','.join(cols)} from {table} order by rowid"):
                    f.write('\t'.join(str(v) for v in r) + '\n')
        print(case, len(rows), 'sum rows')
