#!/usr/bin/env python3
"""Regenerate the SPORE / RDRATE-boundary goldens from the PRIVATE rdrate.f-patched oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/patched/oracles]
The stock FVStt_up / FVSie_up SIGFPE on the *_spore keys at rd/rdrate.f:124 (RRA(GCENTS+1) = RRA(101) read with 100 centers);
FVS<v>_rdrate = the FVS<v>_up objects with only rdrate.o rebuilt from the boundary-guarded source (built by
/workspace/.fvsup/tmp/rdrate_oob/build.sh <v>; patch docs/patches/livecrash_rd_rdrate_oob.patch). tt_borate (SPORE + BORATE)
does not reach 100 centers and runs on the stock FVStt_up too, with a byte-identical .sum. For every case writes
  <case>.live.sum      the .sum data rows (the -999 header line, which carries the run date/time, dropped)
  <case>_tl_live.csv   every FVS_TreeList row: Year,TreeIndex,TPA,DBH,Ht (the REALs as the oracle DB stores them)
  <case>.rd_sum.tsv    FVS_RD_Sum (every column but CaseID/StandID/RD_Type), ordered by Year
test/unit/test_rd_spore_rdrate_live.jl compares FVSjl with these."""
import os, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/rdrate_oob'
CASES = {'tt_spore': 'FVStt_rdrate', 'ie_spore': 'FVSie_rdrate', 'tt_borate': 'FVStt_rdrate'}
# ie_area200, ie_area2000: RRINIT with a disease area larger than the stand (SAREA 100). FVS with rdarea_loops_end_at_grid.patch, a folder of
# test/harness/sweep/reference/build.py with FVSie: without the patch ie_area200 gives the same and ie_area2000 does not end within 60 seconds.
if 'AREA' in os.environ: ORA, CASES = os.environ['AREA'], {'ie_area200': 'FVSie', 'ie_area2000': 'FVSie'}
here = os.path.dirname(os.path.abspath(__file__))
for case, exe in CASES.items():
    with tempfile.TemporaryDirectory() as td:
        for ext in ('.key', '.tre'):
            shutil.copy(os.path.join(here, case + ext), td)
        p = subprocess.run(f'ulimit -c 0; {os.path.join(ORA, exe)} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert p.returncode in (0, 10, 20), (case, p.returncode)          # FVS's normal/warning return codes, no trap
        rows = [l for l in open(os.path.join(td, case + '.sum')).read().splitlines() if l.strip()][1:]
        open(os.path.join(here, case + '.live.sum'), 'w').write('\n'.join(rows) + '\n')
        c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
        tl = c.execute('select Year,TreeIndex,TPA,DBH,Ht from FVS_TreeList order by Year,TreeIndex').fetchall()
        with open(os.path.join(here, case + '_tl_live.csv'), 'w') as f:
            f.write(f'# {exe} FVS_TreeList: Year,TreeIndex,TPA,DBH,Ht\n')
            for r in tl:
                f.write(','.join(str(v) for v in r) + '\n')
        cols = [r[1] for r in c.execute('pragma table_info(FVS_RD_Sum)') if r[1] not in ('CaseID', 'StandID', 'RD_Type')]
        with open(os.path.join(here, case + '.rd_sum.tsv'), 'w') as f:
            f.write('\t'.join(cols) + '\n')
            for r in c.execute(f"select {','.join(cols)} from FVS_RD_Sum order by Year"):
                f.write('\t'.join(str(v) for v in r) + '\n')
        print(case, exe, p.returncode, len(rows), 'sum rows', len(tl), 'treelist rows')
