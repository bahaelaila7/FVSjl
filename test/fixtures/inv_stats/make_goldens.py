#!/usr/bin/env python3
"""Goldens of test/unit/test_inv_stats_regen_ingrow_dbs.jl: the rows of FVS_Stats_Stand, FVS_Stats_Species and FVS_Regen_Ingrow. Run in this folder:
    python3 make_goldens.py [folder of the repaired reference (test/harness/sweep/reference)]
One line per row: table, then every column after CaseID and StandID. The cases are those of `_IS_CASES` in the test."""
import os, re, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); REF = sys.argv[1] if len(sys.argv) > 1 else os.environ['FVS_REPAIRED']
TEST = open(os.path.join(HERE, '../../unit/test_inv_stats_regen_ingrow_dbs.jl')).read()
KEY = re.search(r'    """(STDIDENT\n.*?STOP\n)"""', TEST, re.S).group(1)
for v, sid, folder, db, stats, n, gold in re.findall(r'^    \("[^"]*", +"(\w+)", "(\d+)", +joinpath\(_IS_(\w+), "([^"]+)"\), +"([^"]+)", (\d+), "([^"]+)"\)', TEST, re.M):
    key = KEY.replace('$standid', sid).replace('$stats', stats).replace('$(lpad(string(Float64(ncyc)), 10))', f'{float(n)}'.rjust(10)).replace('$db', os.path.normpath(os.path.join(HERE, '../west_sweep' if folder == 'WS' else '.', db)))
    with tempfile.TemporaryDirectory() as d:
        open(d + '/s.key', 'w').write(key)
        subprocess.run(f'ulimit -c 0; timeout 100 {REF}/FVS{v.lower()} --keywordfile=s.key', shell=True, cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        c = sqlite3.connect(d + '/FVSOut.db'); have = {r[0] for r in c.execute("select name from sqlite_master where type='table'")}
        rows = [(t, *r[2:]) for t in ('FVS_Stats_Stand', 'FVS_Stats_Species', 'FVS_Regen_Ingrow') if t in have for r in c.execute(f'select * from {t} order by rowid')]
    open(os.path.join(HERE, gold + '.golden.csv'), 'w', newline='').write(''.join(','.join(map(str, r)) + '\r\n' for r in rows)); print(gold, len(rows))
