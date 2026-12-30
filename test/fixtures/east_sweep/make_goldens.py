#!/usr/bin/env python3
"""Recheck <base>.live.sum of ../east_sweep and ../west_sweep against the strict FVS<v>_up oracles:  python3 make_goldens.py [oracle dir]
Runs the key file test/unit/test_east_sweep_mort.jl builds and rewrites a golden only when a data row changed (the header line carries
the run's date). <base> = <variant>_<STAND_CN>[@regime]; <base>.kw = the regime's keyword block.
so_644959130126144 (so_smhtgf_percentile) and ws_7689598010901 (ws_htgf_mahogany_copies) come from the repaired reference (test/harness/sweep/reference; pass a
folder with its programs as FVS<v>_up)."""
import glob, os, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
def rows(t): return [l.rstrip() for l in t.split('\n') if len(l.split()) >= 20 and l.split()[0].isdigit() and int(l.split()[0]) >= 1000]
def run(f):
    base = f[:-len('.live.sum')]; v, rest = os.path.basename(base).split('_', 1); old = open(f).read()
    kw = open(base + '.kw').read() if os.path.exists(base + '.kw') else ''
    q = "SELECT * FROM FVS_%s_COND WHERE STAND_CN = '%%StandID%%'"
    key = (f"STDIDENT\n{rest.split('@')[0]}\nDATABASE\nDSNin\ns.db\nStandSQL\n{q % 'STANDINIT'}\nEndSQL\nTreeSQL\n{q % 'TREEINIT'}\nEndSQL\nEND\n"
           f"NUMCYCLE         {len(rows(old)) - 1}.0\n{kw}ECHOSUM\nPROCESS\nSTOP\n")
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(base + '.db', td + '/s.db'); open(td + '/s.key', 'w').write(key)
        r = subprocess.run(['bash', '-c', f'ulimit -c 0; exec timeout 120 {ORA}/FVS{v}_up --keywordfile=s.key'], cwd=td, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        new = open(td + '/s.sum').read() if os.path.exists(td + '/s.sum') else ''
    if r not in (0, 10, 20): return f'{os.path.basename(base)}: oracle rc {r}, golden kept'
    if rows(new) == rows(old): return None
    open(f, 'w').write(new)
    return f'{os.path.basename(base)}: {sum(a != b for a, b in zip(rows(old), rows(new)))} of {len(rows(old))} rows changed'
if __name__ == '__main__':
    fs = sorted(glob.glob(f'{here}/../*_sweep/*.live.sum'))
    with ThreadPoolExecutor(3) as ex: res = list(ex.map(run, fs))
    print(len(fs), 'goldens'); print('\n'.join(r for r in res if r))
