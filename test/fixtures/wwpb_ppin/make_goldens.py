#!/usr/bin/env python3
"""Regenerate the WWPB BMPPIN (wwpb/bmppin.f) parse goldens from the live PPE+BM+WWPB oracle.
    python3 make_goldens.py [/path/to/FVSppbmp_dmp]
Oracle: FVSppbmp = the historical bc6e2377^ PPE + Blue Mountains + Westwide Pine Beetle link
(bin/oldmakefile target FVSppbmp), built by build_fvsppbmp.sh (sources /workspace/.ppework, read-only);
FVSppbmp_dmp = the same objects with bmppin.f label 900 calling BMPDMP (bmpdmp.f, build_dmp.sh), which
appends every BMCOM/BMRRCM/BMPCOM/BMRCOM/PPGPCM variable BMPPIN can set to bmppin.dump (REAL as Z8.8 hex).
Each <case>.key is a PPE master keyfile (AREALOCS + BMPPIN..END blocks + ADDSTAND stands on lpst.tre).
Writes <case>.dump (the dump; one CALL section per BMPPIN block). The oracle runs in a scratch dir next
to this file (removed afterwards). PPE stdin response: 3 DA scratch files, keyword/tree/out/tls/sum/cheapo."""
import os, shutil, subprocess, sys, tempfile
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/ppbmp/dmp/FVSppbmp_dmp'
here = os.path.dirname(os.path.abspath(__file__))
cases = sorted(f[:-4] for f in os.listdir(here) if f.endswith('.key'))
with tempfile.TemporaryDirectory(prefix='.mkgold_', dir=here) as td:
    shutil.copy(os.path.join(here, 'lpst.tre'), td)
    for case in cases:
        shutil.copy(os.path.join(here, f'{case}.key'), td)
        rsp = '\n'.join([f'{case}.f95', f'{case}.f94', f'{case}.f14', f'{case}.key', 'lpst.tre',
                         f'{case}.out', f'{case}.tls', f'{case}.sum', 'NULL']) + '\n'
        dump = os.path.join(td, 'bmppin.dump')
        if os.path.exists(dump): os.remove(dump)
        r = subprocess.run(f'ulimit -c 0; timeout 300 {ORACLE}', shell=True, cwd=td, input=rsp.encode(),
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(dump, os.path.join(here, f'{case}.dump'))
        print(case, 'exit', r.returncode)
