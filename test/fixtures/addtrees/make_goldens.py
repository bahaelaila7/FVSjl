#!/usr/bin/env python3
"""Live main reports for test/integration/test_addtrees_answer.jl: python3 make_goldens.py [oracle dir]
addtrees.key has an ADDTREES card (IE, 2002) whose program is `true`; <case>.es2.in is laid ready as the program's answer.
  empty  a file without a line        other  a block of another stand only     none  the stand's block without an activity
  ok     one PLANT activity           two    another stand's block first       noend the block does not end with End
Writes <case>.out.gz without the lines that hold the version, date or time."""
import gzip, os, re, shutil, subprocess, sys, tempfile
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
for f in sorted(os.listdir(here)):
    if not f.endswith('.es2.in'): continue
    case = f[:-7]
    with tempfile.TemporaryDirectory() as d:
        shutil.copy(os.path.join(here, 'addtrees.key'), os.path.join(d, 'addtrees.key'))
        shutil.copy(os.path.join(here, '../tiered/ie/stands.db'), d)
        shutil.copy(os.path.join(here, f), os.path.join(d, 'addtrees_3356357010690_2011_IE.es2'))
        r = subprocess.run(f'ulimit -c 0; {ODIR}/FVSie_up --keywordfile=addtrees.key', shell=True, cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=100)
        kept = os.path.exists(os.path.join(d, 'addtrees_3356357010690_2011_IE.es2'))
        t = open(os.path.join(d, 'addtrees.out'), errors='replace').read()
    lines = [l.rstrip() for l in t.split('\n') if not re.search(r'RV:|VERSION|\d\d-\d\d-\d{4}', l)]
    while not lines[-1]: lines.pop()
    with gzip.GzipFile(os.path.join(here, case + '.out.gz'), 'wb', mtime=0) as g: g.write(('\n'.join([f'kept {kept}'] + lines)).encode())
    print(case, r.returncode, kept, len(lines))
