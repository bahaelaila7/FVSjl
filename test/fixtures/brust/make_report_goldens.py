#!/usr/bin/env python3
"""Regenerate reports.sha256, the text reports of the BRUST runs, from FVS<v>s (build_oracle.sh <v> <dir>).
Run from this directory:  python3 make_report_goldens.py <dir of FVSies FVScrs FVSsos>
Two sets of runs: every <v>_<name>.key.in of this directory with BROUT, BRTLST and BRCLST added behind BRUST, and the cases of
reports/ (BROUT's fields, dated lists, unit numbers and file names, CANFMT, fire, thinning, 5-year cycles, planted hosts with
site preparation, PRUNE and EXCISE, COMPRESS, a bare stand, several stands). One line per case x text file: the SHA-256 of the
file with date, time and version masked. test/integration/test_brust_reports.jl reads FVSjl the same way."""
import hashlib, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1])
MASK = re.compile(rb'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|VERSION [0-9a-f]{8}|RV:\S+')

def key(case, extra):
    if extra: return open(f'{here}/reports/{case}.key.in').read()
    t = re.sub('@OUT@', 'out.db', open(f'{here}/{case}.key.in').read())
    return re.sub(r'(?m)^(BRUST.*)$', r'\1\nBROUT\nBRTLST           0.0\nBRCLST           0.0', t)

lines = []
sets = [(d, sorted(f[:-7] for f in os.listdir(f'{here}/{d}') if f.endswith('.key.in'))) for d in ('.', 'reports')]
for d, cases in sets:
    for case in cases:
        with tempfile.TemporaryDirectory() as td:
            given = [f for f in os.listdir(here) if f.endswith(('.db', '.can'))]
            for f in given: shutil.copy(f'{here}/{f}', td)
            shutil.copy(f'{here}/../tiered/{case[:2]}/stands.db', td)
            if case == 'so_canf': shutil.copy(f'{here}/so_canf.can', f'{td}/s.can')      # <keyword file>.can
            open(f'{td}/s.key', 'w').write(key(case, d == 'reports'))
            r = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {odir}/FVS{case[:2]}s --keywordfile=s.key",
                               shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            assert r.returncode in (0, 10, 20), f'{case}: rc {r.returncode}'
            for f in sorted(os.listdir(td)):
                if f in given or f.endswith('.db') or f in ('s.key', 's.can', 's.sum', 's.trl'): continue
                b = open(f'{td}/{f}', 'rb').read()
                lines.append(f"{d}/{case} {f} {hashlib.sha256(MASK.sub(b'#', b)).hexdigest()}")
open(f'{here}/reports.sha256', 'w').write('\n'.join(lines) + '\n')
print(sum(len(c) for _, c in sets), 'cases', len(lines), 'files')
