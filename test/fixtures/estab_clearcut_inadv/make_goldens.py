#!/usr/bin/env python3
"""Regenerate the cycle-1 clearcut + automatic regeneration tally goldens from the live oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles [case ...]]
For every case runs FVS<v>_up on <case>.key (+ .tre / .db) in a temp dir (core dumps off) and writes
  <case>.live.sum      the .sum data rows (the -999 header line, which carries the run date/time, dropped)
  <case>_tl_live.csv   every FVS_TreeList row: Year,TreeIndex,TPA,DBH,Ht (the REALs as the oracle DB stores them)
test/unit/test_estab_clearcut_inadv_live.jl compares FVSjl with these through test/unit/live_sum_tl.jl."""
import os, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = {'ie_cc': 'FVSie_up', 'ie_cc_empty': 'FVSie_up', 'ie_cc_noauto': 'FVSie_up', 'ie_cc_fia': 'FVSie_up',
         'kt_cc': 'FVSkt_up', 'em_cc': 'FVSem_up'}
here = os.path.dirname(os.path.abspath(__file__))
only = set(sys.argv[2:])                               # optional case names (default: every case)
for case, exe in CASES.items():
    if only and case not in only:
        continue
    with tempfile.TemporaryDirectory() as td:
        for ext in ('.key', '.tre', '.db'):            # .db: the DATABASE-input case's DSNin <case>.db
            if os.path.exists(os.path.join(here, case + ext)):
                shutil.copy(os.path.join(here, case + ext), td)
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, exe)} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l for l in open(os.path.join(td, case + '.sum')).read().splitlines() if l.strip()][1:]
        open(os.path.join(here, case + '.live.sum'), 'w').write('\n'.join(rows) + '\n')
        c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
        tl = c.execute('select Year,TreeIndex,TPA,DBH,Ht from FVS_TreeList order by Year,TreeIndex').fetchall()
        with open(os.path.join(here, case + '_tl_live.csv'), 'w') as f:
            f.write(f'# {exe} FVS_TreeList: Year,TreeIndex,TPA,DBH,Ht\n')
            for r in tl:
                f.write(','.join(str(v) for v in r) + '\n')
        print(case, exe, len(rows), 'sum rows', len(tl), 'treelist rows')
