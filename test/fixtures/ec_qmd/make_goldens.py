#!/usr/bin/env python3
"""Potential fire reports of EC stands of spruce and larch, whose fuel model depends on the quadratic mean diameter (fire/ec/fmcfmd.f:172, C08).
Run from this directory:  python3 make_goldens.py <folder of FVS<v>, the repaired reference (test/harness/sweep/reference)>
Writes rows.txt, the rows of FVS_PotFire. The three stands in stands.db are from the FIA database. In live FVS (/workspace/.fvsup/oracles/FVSec_up)
1, 1 and 4 of the 8 rows of each stand are other (stands with 4, 23 and 66 trees), because it takes the diameter of record 14."""
import os, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); exe = os.path.abspath(sys.argv[1]) + '/FVSec'
def run(exe, cn):
    with tempfile.TemporaryDirectory() as d:
        os.symlink(here + '/stands.db', d + '/stands.db'); open(d + '/s.key', 'w').write(open(here + '/stand.key.in').read().replace('@CN@', cn))
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 60 {exe} --keywordfile=s.key', shell=True, cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20), (cn, rc)
        return [r[1:] for r in sqlite3.connect(d + '/out.db').execute('select * from FVS_PotFire')]
S = [r[0] for r in sqlite3.connect(here + '/stands.db').execute('select STAND_CN from FVS_STANDINIT_COND order by 1')]; out = []; live = '/workspace/.fvsup/oracles/FVSec_up'
for cn in S:
    a = run(exe, cn); out += ['|'.join(map(str, r)) for r in a]
    if os.path.exists(live): print(cn, len(a), 'rows, other in live FVS:', sum(x != y for x, y in zip(a, run(live, cn))))
open(here + '/rows.txt', 'w').write('\n'.join(out) + '\n')
