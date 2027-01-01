#!/usr/bin/env python3
"""Regenerate the goldens of the beetle's own tables (BMIN) and of landscapes of one stand from the reference program.
    python3 make_goldens.py [/path/to/FVSppbmp]
FVSppbmp: ../build_fvsppbmp.sh, for the goldens of 0.4.4 with the patch htcalc_douglas_fir_exponent and today's order of the sum in SDICAL. b1, b2: two stands. s1: one stand (AREALOCS, BMPPIN, one ADDSTAND) of 40 acres, s1a: the same with 400 acres,
s1n: the same without AREALOCS, whose outbreak the program cancels, s1e: s1 with BMIN inside events. Writes <case>.bm? (files that are not empty) and for s* also <case>.ysum, the
stand's summary as in ../drv/make_goldens.py. b3.echo: the lines of BMIN's options in the report."""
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
        if case == 'b3':                                       # a stand's BMIN before the first BMPPIN block: unit 0
            for x, n in (('bmm', 26), ('bmb', 28)): shutil.copy(f'{td}/fort.{n}', f'{here}/{case}.{x}')        # so the program writes these two to other files
            open(f'{here}/{case}.echo', 'w').write(''.join(re.sub(' +', ' ', l) for l in open(f'{td}/{case}.out') if 'UNIT REFERENCE' in l))
        if case[0] == 's':
            t = open(f'{td}/{case}.sum').read()
            open(f'{here}/{case}.ysum', 'w').write(re.sub(r'\d\d-\d\d-\d{4} \d\d:\d\d:\d\d', 'MM-DD-YYYY HH:MM:SS', t))
        print(case, 'exit', rc)
