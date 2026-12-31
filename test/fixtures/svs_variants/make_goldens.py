#!/usr/bin/env python3
"""Oracle goldens for test/integration/test_svs_variants.jl.

Each <v>_<case>.key here is one tiered FIA stand (test/fixtures/tiered/<v>/stands.db) projected with the SVS keyword on.
The key runs in a scratch directory next to a copy of that stands.db through the strict live oracle
/workspace/.fvsup/oracles/FVS<v>_up (built from /workspace/.fvsup/tmp/strict/fvs):
    cd <dir> && sh -c 'ulimit -c 0; exec FVS<v>_up --keywordfile=<case>.key'
golden.txt then gets one line per SVS output file (every picture <case>_NNN.svs, the index <case>_index.svs and any
ground file *.grd), "<key stem> <file> <sha256>", so the test checks the whole file set and every byte; rc.txt gets
"<key stem> <oracle exit status>" (main.f90 STOP 10*ICCODE: e.g. 20 for the OP stands past MXSVOB, svestb.f:361 RCDSET 2).

Usage: python3 make_goldens.py [folder of FVS<v>_up]   (the present goldens: the repaired reference, test/harness/sweep/reference;
scratch goes to /workspace/.svsvar_scr, removed afterwards)
"""
import hashlib, os, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TIERED = os.path.normpath(os.path.join(HERE, '..', 'tiered'))
SCR = '/workspace/.svsvar_scr'
ORACLES = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'


def main():
    keys = sorted(f for f in os.listdir(HERE) if f.endswith('.key'))
    out, rcs = [], []
    os.makedirs(SCR, exist_ok=True)
    try:
        for k in keys:
            stem = k[:-4]
            v = stem.split('_', 1)[0]
            d = os.path.join(SCR, stem)
            shutil.rmtree(d, ignore_errors=True)
            os.makedirs(d)
            shutil.copy(os.path.join(TIERED, v, 'stands.db'), d)
            shutil.copy(os.path.join(HERE, k), os.path.join(d, 'case.key'))
            exe = f'{ORACLES}/FVS{v}_up'
            r = subprocess.run(['sh', '-c', f'ulimit -c 0; exec {exe} --keywordfile=case.key'], cwd=d,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if r.returncode not in (0, 10, 20, 30):
                sys.exit(f'{stem}: oracle exit status {r.returncode}')
            rcs.append(f'{stem} {r.returncode}')
            files = sorted(f for f in os.listdir(d) if f.endswith('.svs') or f.endswith('.grd'))
            if not files:
                sys.exit(f'{stem}: the oracle wrote no SVS output')
            for f in files:
                h = hashlib.sha256(open(os.path.join(d, f), 'rb').read()).hexdigest()
                out.append(f'{stem} {f} {h}')
            print(stem, len(files))
    finally:
        shutil.rmtree(SCR, ignore_errors=True)
    with open(os.path.join(HERE, 'golden.txt'), 'w') as g:
        g.write('\n'.join(out) + '\n')
    with open(os.path.join(HERE, 'rc.txt'), 'w') as g:
        g.write('\n'.join(rcs) + '\n')


if __name__ == '__main__':
    main()
