#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_thinqfa_direction.jl: THINQFA with an SDI target after another thinning of the same cycle, with and without a direction.
Run from this directory:  python3 make_goldens.py <folder with FVSie and FVSne of the repaired reference> [folder of the live FVS<v>_up]
The reference (test/harness/sweep/reference) contains docs/patches/cuts_thinqfa_icut_unset.patch. In live FVS the direction of the earlier thinning stays in force for the THINQFA (cuts.f:894).
Two THINQFA of one cycle: *_twice (cutqfa_sdi_after_cuts.patch), *_cancelled_first (cutqfa_no_excess.patch).
The earlier thinning asks for more than the stand has, so that it cuts nothing (`none_*`), or cuts (`cut_*`). *_ba has a basal area target, which does not read the direction: the same in live FVS.
Stands: ../tiered/ie/stands.db, ../thin_species/ne_qfa_sdi.tre. Writes <case>.key and rows.txt (the rows of the .sum files), and prints the cases that differ in live FVS."""
import os, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); REF = sys.argv[1]; UP = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/oracles'
f = lambda *a: ''.join(str(x).rjust(10) for x in a)
base = {'ie': open(f'{here}/../thin_species/ie_sdi_then_qfa.key').read().split('\n'), 'ne': open(f'{here}/../thin_species/ne_qfa_sdi.key').read().split('\n')}
K = lambda kw, target, direction: kw.ljust(10) + f(2, target, '1.0', 0, '0.0', '999.0', direction)
C = {'alone': [], 'none_all': [K('THINSDI', 9999, 0)], 'none_below': [K('THINSDI', 9999, 1)], 'none_above': [K('THINSDI', 9999, 2)], 'none_cc_below': [K('THINCC', 99, 1)], 'none_rden_above': [K('THINRDEN', 999, 2)],
     'cut_below': [K('THINSDI', 150, 1)], 'below_ba': [K('THINSDI', 9999, 1)], 'twice': [], 'cancelled_first': []}
def key(v, c):
    L = [l for l in base[v] if not l.startswith('THINSDI')]; j = [k for k, l in enumerate(L) if l.startswith('THINQFA')][0]
    if c.endswith('_ba'): L[j + 1] = '0'
    if c == 'twice': L[j:j] = L[j:j + 2]                                     # the same card twice
    if c == 'cancelled_first': L[j:j] = [L[j][:70] + '    9999.0', L[j + 1]]   # more than the stand has: cancelled, the second is not
    return '\n'.join(L[:j] + C[c] + L[j:])
def rows(exe, v, n):
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/{n}.key', td)
        shutil.copy(f'{here}/../tiered/ie/stands.db', td) if v == 'ie' else shutil.copy(f'{here}/../thin_species/ne_qfa_sdi.tre', f'{td}/{n}.tre')
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {exe} --keywordfile={n}.key', shell=True, cwd=td, capture_output=True); assert r.returncode in (0, 10, 20), (n, r.returncode)
        return [f'{n} {l.rstrip()}' for l in open(f'{td}/{n}.sum') if l[:4].isdigit()]
out = []; unlike = []
for v in base:
    for c in C:
        n = f'{v}_{c}'; open(f'{here}/{n}.key', 'w').write(key(v, c)); a = rows(f'{REF}/FVS{v}', v, n); assert len(a) > 3; out += a
        if a != rows(f'{UP}/FVS{v}_up', v, n): unlike.append(n)
open(f'{here}/rows.txt', 'w').write('\n'.join(out) + '\n'); print(len(out), 'rows; not the same in live FVS:', *unlike)
