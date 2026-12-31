#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_point_status.jl: the status and the place of point thinnings (SETPTHIN, THINPT) in the activity summary.
Run from this directory:  python3 make_goldens.py [folder of FVS<v>_up]        (reference: the shared FVS<v>_up, live FVS)
OPDONE gives an activity a new running number and OPDEL1 does not (base/opfind.f:166, :182), so the place of a cancelled THINPT among the activities of its year shows whether FVS had marked it as
done before (cuts.f:1008: a point is still to come) or not. Stands: ../stand_second_read/stands.db. Writes <case>.key and activities.txt, for each case the lines of the activity summary and the rows of the .sum file.
ie_all_cut, ie_one_all: the last point has nothing to cut but an earlier one has; live FVS calls that cancelled, so the goldens come from the repaired reference (docs/patches/cuts_point_thinning_status.patch,
test/harness/sweep/reference); the other 246 of the 248 lines are the same in live FVS."""
import os, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); UP = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
f = lambda *a: ''.join(str(x).rjust(10) for x in a)
S = {'ie': '3320329010690', 'bm': '850487098290487'}
one = [(1, 1)]
C = {'all_none': ('', [(0, 1)], 9999), 'one_none': ('', one, 9999), 'group_none': ('PTGROUP   grp1\n1 2 3\n', [(-1, 1)], 9999), 'group_absent': ('', [(-2, 1)], 40), 'all_noattr': ('', [(0, 7)], 40),
     'one_noattr': ('', [(1, 7)], 40), 'all_cover': ('', [(0, 4)], 100), 'all_cut': ('', [(0, 1)], 5), 'one_cut': ('', one, 5), 'one_all': ('', one + [(0, 1)], 5), 'one_bad': ('', one + [(50, 1)], 5),
     'one_badgroup': ('', one + [(-2, 1)], 5), 'one_bad_sdi': ('', one + [(50, 3)], 5), 'one_bad_cover': ('', one + [(50, 4)], 5), 'one_bad_rd': ('', one + [(50, 5)], 5)}
def key(v, c):
    g, P, r = C[c]; q = lambda t: f"SELECT * FROM {t} WHERE STAND_CN = '%StandID%'\nENDSQL\n"
    return f"STDIDENT\n{S[v]}\nDATABASE\nDSNIN\nstands.db\nSTANDSQL\n" + q('FVS_STANDINIT_COND') + 'TREESQL\n' + q('FVS_TREEINIT_COND') + f'END\nNUMCYCLE         3.0\nNOAUTOES\n{g}' + \
        ''.join('SETPTHIN  ' + f(2, *p) + '\n' for p in P) + 'THINPT    ' + f(2, r) + '\nTREELIST  ' + f(2) + '\nCUTLIST   ' + f(2) + '\nECHOSUM\nPROCESS\nSTOP\n'
out = []
for v in S:
    for c in C:
        n = f'{v}_{c}'; open(f'{here}/{n}.key', 'w').write(key(v, c))
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(f'{here}/../stand_second_read/stands.db', td); shutil.copy(f'{here}/{n}.key', td)
            r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {UP}/FVS{v}_up --keywordfile={n}.key', shell=True, cwd=td, capture_output=True); assert r.returncode in (0, 10, 20), (n, r.returncode)
            t = open(f'{td}/{n}.out', errors='replace').read(); t = t[t.index('ACTIVITY SUMMARY'):]; out += [f'{n} {l.strip()}' for l in t.split('\n') if l.startswith(' ' * 15 + 'BASE')]
            out += [f'{n} {l.rstrip()}' for l in open(f'{td}/{n}.sum') if l[:4].isdigit()]
open(f'{here}/activities.txt', 'w').write('\n'.join(out) + '\n'); print(len(out), 'lines')
