#!/usr/bin/env python3
"""Regenerate the Dunning site-class goldens (test/unit/test_dunn_live.jl) from the strict oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles [case ...]]
For every case runs FVS<v>_up on <case>.key (+ <case>.tre / <case>.db) in a temp dir (core dumps off) and writes
  <case>.live.sum        the .sum data rows (the -999 header line, which carries the run date/time, dropped)
  <case>_tl_live.csv     every FVS_TreeList row Year,TreeIndex,TPA,DBH,Ht (ON: FVS_TreeList_East_Metric, TPH)
  <case>.siteindex.tsv   FVS_InvReference SpeciesNum<TAB>SiteIndex
on_dunn0: `SITECODE 0 2.0` — every species, so canada/on/dunn.f runs with ISISP = 0 and writes SITEAR(0) (the /PLOT/ word
before SITEAR = SDIMAX, which SDICAL overwrites before any read: FVSon_up == the IF(ISISP.LE.0) RETURN build, measured)."""
import os, shutil, sqlite3, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = {'ca_dunn': 'ca', 'nc_dunn': 'nc', 'so_dunn': 'so', 'ws_dunn': 'ws', 'oc_dunn': 'oc', 'on_dunn': 'on',
         'on_dunn0': 'on', 'so_dunn_db': 'so'}
here = os.path.dirname(os.path.abspath(__file__))
only = set(sys.argv[2:])
for case, v in CASES.items():
    if only and case not in only:
        continue
    with tempfile.TemporaryDirectory() as td:
        for ext in ('.key', '.tre', '.db'):
            if os.path.exists(os.path.join(here, case + ext)):
                shutil.copy(os.path.join(here, case + ext), td)
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, "FVS" + v + "_up")} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l for l in open(os.path.join(td, case + '.sum')).read().splitlines() if l.strip()][1:]
        open(os.path.join(here, case + '.live.sum'), 'w').write('\n'.join(rows) + '\n')
        c = sqlite3.connect(os.path.join(td, 'FVSOut.db'))
        tab, tp = ('FVS_TreeList_East_Metric', 'TPH') if v == 'on' else ('FVS_TreeList', 'TPA')
        with open(os.path.join(here, case + '_tl_live.csv'), 'w') as f:
            f.write(f'# oracle {tab}: Year,TreeIndex,{tp},DBH,Ht\n')
            for r in c.execute(f'select Year,TreeIndex,{tp},DBH,Ht from {tab} order by Year,TreeIndex'):
                f.write(','.join(str(x) for x in r) + '\n')
        with open(os.path.join(here, case + '.siteindex.tsv'), 'w') as f:
            for r in c.execute('select SpeciesNum,SiteIndex from FVS_InvReference order by SpeciesNum'):
                f.write('\t'.join(str(x) for x in r) + '\n')
        print(case, len(rows), 'sum rows')
