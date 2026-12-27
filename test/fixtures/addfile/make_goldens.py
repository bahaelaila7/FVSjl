#!/usr/bin/env python3
"""ADDFILE with a unit number (vbase/initre.f option 22): keywords read from a file that OPEN bound to the unit.
  a_basic      THINBBA and BAMAX in the added file, then back to the keyword file at its end
  b_nested     an ADDFILE inside the added file: ICL1 holds one unit only, so the keyword file is never reached again (FVS02)
  c_close      CLOSE in the added file: back to unit 15 at once, the BAMAX after it is not read
  d_rewind     two stands, the file rewound between them
  f_process    the added file ends the first stand; the next stand meets its end with ICL1 = 0 (FVS02)
  g_unopened   a unit without a file is empty
  i_block      the added file ends inside an ESTAB block (FVS02)
Two stands without the REWIND are not here: live FVS stops with a Fortran read error; FVSjl reads an empty file.
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Writes <case>.key, the added files <case>.<n>.kcp, <case>.sum.save and rc.txt."""
import os, shutil, subprocess, sys, tempfile
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
def k(n, *f): return n.ljust(10) + ''.join('%10.1f' % x for x in f) + '\n'
def op(u, f): return k('OPEN', u) + f + '\n'
def head(i): return ('STDIDENT\n' + i + '\nNOAUTOES\n' + k('DESIGN', 0, 0, 0, 11, 1).replace('       0.0', ' ' * 10)
    + 'STDINFO        80106   231Dd        60.0     315.0      30.0       7.0\nSITECODE          63      60.\n'
    + k('INVYEAR', 1990) + k('NUMCYCLE', 3) + 'ECHOSUM\n')
TREES = ('TREEFMT\n(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,\n'
         'T52,I2,T66,5I1,T54,7I1,T75,F3.0)\nTREEDATA\n')
END = 'PROCESS\nSTOP\n'; thin = k('THINBBA', 2000, 60); bamax = k('BAMAX', 120); add = k('ADDFILE', 31); rew = k('REWIND', 2)
C = {
 'a_basic': (head('A') + op(31, 'a_basic.1.kcp') + add + TREES + END, [thin + '* a comment\n' + bamax]),
 'b_nested': (head('B') + op(31, 'b_nested.1.kcp') + op(32, 'b_nested.2.kcp') + add + TREES + END,
              [thin + k('ADDFILE', 32) + k('THINBBA', 2010, 50), bamax]),
 'c_close': (head('C') + op(31, 'c_close.1.kcp') + add + TREES + END, [thin + k('CLOSE', 31) + bamax]),
 'd_rewind': (head('D1') + op(31, 'd_rewind.1.kcp') + add + TREES + 'PROCESS\n' + rew + k('REWIND', 31) + head('D2') + add + TREES + END, [thin]),
 'f_process': (head('F1') + op(31, 'f_process.1.kcp') + add + rew + head('F2') + TREES + END, [thin + TREES + 'PROCESS\n']),
 'g_unopened': (head('G') + k('ADDFILE', 33) + TREES + END, []),
 'i_block': (head('I') + op(31, 'i_block.1.kcp') + add + 'END\n' + TREES + END, [thin + 'ESTAB\n']),
}
rcs = []
for n, (key, files) in sorted(C.items()):
    open(os.path.join(here, n + '.key'), 'w').write(key)
    for i, f in enumerate(files, 1): open(os.path.join(here, f'{n}.{i}.kcp'), 'w').write(f)
    d = tempfile.mkdtemp()
    for i in range(1, len(files) + 1): shutil.copy(os.path.join(here, f'{n}.{i}.kcp'), d)
    shutil.copy(os.path.join(here, 'sn.tre'), os.path.join(d, 's.tre')); shutil.copy(os.path.join(here, n + '.key'), os.path.join(d, 's.key'))
    rc = subprocess.run('ulimit -c 0; ulimit -f 200000; exec timeout 60 %s/FVSsn_up --keywordfile=s.key' % ODIR, shell=True, cwd=d,
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    p = os.path.join(d, 's.sum'); t = open(p).read() if os.path.exists(p) else ''
    open(os.path.join(here, n + '.sum.save'), 'w').write(''.join(l + '\n' for l in t.splitlines() if l[:1] in '12'))
    rcs.append(f'{n} {rc}\n'); shutil.rmtree(d)
open(os.path.join(here, 'rc.txt'), 'w').writelines(rcs)
