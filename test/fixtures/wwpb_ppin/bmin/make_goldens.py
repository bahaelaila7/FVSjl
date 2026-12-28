#!/usr/bin/env python3
"""Regenerate the goldens of the beetle's own tables (BMIN) and of landscapes of one stand from the reference program.
    python3 make_goldens.py [/path/to/FVSppbmp]
FVSppbmp: ../build_fvsppbmp.sh. b1, b2: two stands. s1: one stand (AREALOCS, BMPPIN, one ADDSTAND) of 40 acres, s1a: the same with 400 acres,
s1n: the same without AREALOCS, whose outbreak the program cancels. Writes <case>.bm? (files that are not empty) and for s* also <case>.ysum, the
stand's summary as in ../drv/make_goldens.py."""
import os, re, shutil, subprocess, sys, tempfile
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/ppbmp/FVSppbmp'
here = os.path.dirname(os.path.abspath(__file__))
for case in sorted(f[:-4] for f in os.listdir(here) if f.endswith('.key')):
    with tempfile.TemporaryDirectory(prefix='.mkgold_', dir=here) as td:
        shutil.copy(f'{here}/../lpst.tre', td)
        for f in ('ppst.tre', 'dmst.tre', 'gfst.tre'): shutil.copy(f'{here}/../drv/{f}', td)
        key = open(f'{here}/{case}.key').read()
        open(f'{td}/{case}.key', 'w').write(re.sub(r'PROJECT\nSTOP\n$', 'PROJECT\nCOPYSUM\nYIELDS\nSTOP\n', key))
        rsp = '\n'.join([f'{case}.f95', f'{case}.f94', f'{case}.f14', f'{case}.key', 'lpst.tre', f'{case}.out', f'{case}.tls', f'{case}.sum', 'NULL']) + '\n'
        rc = subprocess.run(f'ulimit -c 0; timeout 300 {ORACLE}', shell=True, cwd=td, input=rsp.encode(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        for x in ('bml', 'bmc', 'bmm', 'bmt', 'bmb', 'bmv'):
            f = f'{td}/{case}.{x}'
            if os.path.exists(f) and os.path.getsize(f): shutil.copy(f, here)
        if case[0] == 's':
            t = open(f'{td}/{case}.sum').read()
            open(f'{here}/{case}.ysum', 'w').write(re.sub(r'\d\d-\d\d-\d{4} \d\d:\d\d:\d\d', 'MM-DD-YYYY HH:MM:SS', t))
        print(case, 'exit', rc)
