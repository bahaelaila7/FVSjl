#!/usr/bin/env python3
"""AK (ak/estab.f) cross-stand XSTORE goldens from the strict oracle (python3 make_goldens.py [/path/to/FVSak_up]).
ak/estab.f:1121-1122: a TALLYONE (NTALLY 1) stores the STEP-5 TPP draw in XSTORE(NCOUNT) and a continuation tally reads it
back -- but a STOCKADJ < 0.0001 tally skips STEP 5 (:1092-1112) and writes nothing, and XSTORE (ESCOMN) is never reset per
stand. Stand S2 (STOCKADJ 1995 0.0 + TALLYONE 1995; STOCKADJ 2005 1.0 + TALLYTWO 2005) therefore reads whatever the previous
stand left. alone = S2 by itself (zero slots), after = S1 (TALLYONE + STOCKADJ 1.0) then S2 in one run (stand.tre twice,
-999 between). MEASURED FVSak_up: S2 2010 TPA 142 alone vs 190 after S1. Golden <case>.sum.save = the oracle .sum year rows."""
import os, re, subprocess, sys, shutil, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSak_up'
HERE = os.path.dirname(os.path.abspath(__file__))
YR = re.compile(r'^\s*(19|20)\d\d ')
TRE = open(os.path.join(HERE, 'stand.tre')).read().rstrip('\n') + '\n'
for case, tre in (('alone', TRE), ('after', TRE + '-999\n' + TRE)):
    with tempfile.TemporaryDirectory(dir=HERE) as td:
        shutil.copy(os.path.join(HERE, case + '.key.in'), os.path.join(td, 'c.key'))
        open(os.path.join(td, 'c.tre'), 'w').write(tre)
        subprocess.run(f'ulimit -c 0; timeout 300 {ORA} --keywordfile=c.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l for l in open(os.path.join(td, 'c.sum')).read().splitlines() if YR.match(l)]
        open(os.path.join(HERE, case + '.sum.save'), 'w').write('\n'.join(rows) + '\n')
        print(case, len(rows))
