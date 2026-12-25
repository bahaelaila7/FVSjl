#!/usr/bin/env python3
"""Regenerate the WWPB BMDRV-routine state-injection goldens from the live PPE+BM+WWPB oracle.
    python3 make_goldens.py [/path/to/FVSppbmp_sdmp]
FVSppbmp_sdmp = FVSppbmp (../build_fvsppbmp.sh, private patched oracle) with wwpb/bmdrv.f bracketed by
per-call BMCOM state dumps (../instr_bmdrv.py + ../bmsdmp.f, ../build_sdmp.sh). For each <case>.key and each
routine listed in ROUTINES[case], runs the oracle with WWPB_DMP=<routine> WWPB_DMPY=<last year> and writes
<case>.<routine>.dump (PRE_/PST_ records around every call, REAL as Z8.8 hex, BMS0 as Z16.16), plus the run's
<case>.bml/<case>.bmc output files and (SVS cases) its <case>_NNN.svs pictures / <case>_index.svs.
Each case is also run once with COPYSUM + YIELDS ahead of its final STOP: PPE writes the per-stand summary
tables only through those post-PROJECT output keywords (ppin.f options 21/26 -> yields.f SUMOUT), so <case>.ysum
holds every stand's .sum rows (no headings) - the reference for the jl per-stand .sum (OCVREM(7) RTCUFT)."""
import os, re, shutil, subprocess, sys, tempfile
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/ppbmp/dmp/FVSppbmp_sdmp'
here = os.path.dirname(os.path.abspath(__file__))
ROUTINES = {
    'd_stress':  (2001, ['BMCWIN', 'BMLITE', 'BMOBB', 'BMDFOL', 'BMQMRT', 'BMKILL']),
    'd_stress2': (2001, ['BMLITE', 'BMOBB', 'BMDFOL', 'BMQMRT', 'BMKILL']),
    'd_stress3': (2001, ['BMLITE', 'BMOBB', 'BMQMRT', 'BMAGDW']),
    'd_land':    (2001, ['BMPHER', 'BMAPH', 'BMPSTC', 'BMDRGT', 'BMAGDW']),
    'd_land2':   (2001, ['BMDRGT']),
    'd_land3':   (1995, ['BMPHER']),
    'd_nstk':    (2010, ['BMSETP']),
    'd_mgmt':    (1995, ['BMSANI', 'BMSALV', 'BMSMGT', 'BMKILL']),
    'd_fire':    (2002, ['BMFIRE']),
    'd_fire2':   (1996, ['BMFIRE']),
    'd_dam':     (2010, ['BMSDIT']),
    'd_out':     (2009, ['BMOUT']),
    'd_year':    (2010, ['BMPHER', 'BMOUT', 'BMKILL']),
    'd_cov':     (1995, ['BMLITE', 'BMOBB']),
    'd_bkpk':    (1996, ['BMCBKP']),
    'd_ow':      (1995, ['BMATCT']),
    'd_out2':    (2009, ['BMOUT']),
    'd_ips':     (1995, ['BMSETP', 'BMCBKP', 'BMIPS']),
    'd_ips3':    (1995, ['BMSETP', 'BMCBKP', 'BMIPS']),
    'd_ips4':    (1995, ['BMIPS', 'BMKILL']),
    'd_ips5':    (1995, ['BMIPS']),
    'd_core':    (1994, ['BMSETP', 'BMMORTF', 'BMCGRF', 'BMCBKP', 'BMCNUM', 'BMATCT', 'BMISTD', 'BMOUT', 'BMMORTS']),
    'd_svs':     (2010, ['BMKILL']),
    'd_dsub':    (2010, ['BMKILL']),
    'd_dsub2':   (2010, ['BMKILL']),
    'd_noloc':   (2010, []),
}
with tempfile.TemporaryDirectory(prefix='.mkgold_', dir=here) as td:
    shutil.copy(os.path.join(here, '..', 'lpst.tre'), td)
    shutil.copy(os.path.join(here, 'ppst.tre'), td)
    shutil.copy(os.path.join(here, 'dmst.tre'), td)
    shutil.copy(os.path.join(here, 'gfst.tre'), td)
    for case, (lasty, routines) in ROUTINES.items():
        rsp = '\n'.join([f'{case}.f95', f'{case}.f94', f'{case}.f14', f'{case}.key', 'lpst.tre',
                         f'{case}.out', f'{case}.tls', f'{case}.sum', 'NULL']) + '\n'
        key = open(os.path.join(here, f'{case}.key')).read()
        assert key.endswith('PROJECT\nSTOP\n')
        open(os.path.join(td, f'{case}.key'), 'w').write(key[:-len('STOP\n')] + 'COPYSUM\nYIELDS\nSTOP\n')
        p = subprocess.run(f'ulimit -c 0; timeout 300 {ORACLE}', shell=True, cwd=td, input=rsp.encode(),
                           env={k: v for k, v in os.environ.items() if k not in ('WWPB_DMP', 'WWPB_DMPY')},
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # the run date/time in the -999 heading records is the only non-reproducible field: fixed text
        ysum = re.sub(r'\d\d-\d\d-\d{4} \d\d:\d\d:\d\d', 'MM-DD-YYYY HH:MM:SS', open(os.path.join(td, f'{case}.sum')).read())
        open(os.path.join(here, f'{case}.ysum'), 'w').write(ysum)
        print(case, 'YIELDS exit', p.returncode)
        if not routines:                                       # no dumps: keep this run's output files
            for ext in ('bml', 'bmc'):
                fo = os.path.join(td, f'{case}.{ext}')
                if os.path.exists(fo): shutil.copy(fo, os.path.join(here, f'{case}.{ext}'))
        shutil.copy(os.path.join(here, f'{case}.key'), td)
        for r in routines:
            dump = os.path.join(td, 'bmstate.dump')
            if os.path.exists(dump): os.remove(dump)
            env = dict(os.environ, WWPB_DMP=r, WWPB_DMPY=str(lasty))
            p = subprocess.run(f'ulimit -c 0; timeout 300 {ORACLE}', shell=True, cwd=td, input=rsp.encode(),
                               env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(dump, os.path.join(here, f'{case}.{r}.dump'))
            # the .bml/.bmc output files (byte-exact goldens of bmout.f and of the end-to-end PPE runner; the
            # dumps do not change them, so every routine's run writes the same files)
            for ext in ('bml', 'bmc'):
                fo = os.path.join(td, f'{case}.{ext}')
                if os.path.exists(fo): shutil.copy(fo, os.path.join(here, f'{case}.{ext}'))
            for fn in sorted(os.listdir(td)):
                if fn.startswith(f'{case}_') and fn.endswith(('.svs', '.grd')): shutil.copy(os.path.join(td, fn), os.path.join(here, fn))
            print(case, r, 'exit', p.returncode)
