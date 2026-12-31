#!/usr/bin/env python3
"""Writes factors.txt: the factors of metric/base/mcnvrt.f (repaired: docs/patches/metric_mcnvrt_*.patch and the patches of the single cards) for every activity code.
    python3 make_factors.py <FVS source tree with the patches> [gfortran]
A small program calls MCNVRT(code, 2, P, X) with P(7) = 0, 1 and 2 (the second record of THINQFA). OPKEY, which gives MCNVRT the option number, is replaced by the tables ITRSL1 and ITRSL2 of metric/base/oplist.f."""
import glob, os, re, struct, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); F = os.path.join(os.path.abspath(sys.argv[1]), ''); GF = sys.argv[2] if len(sys.argv) > 2 else 'gfortran-16'
L = [l.rstrip('\r') for l in open(F + 'metric/base/oplist.f', encoding='latin1').read().split('\n')]; J = ''.join('\x01' + l if l[:1] in 'Cc*!' or len(l) < 6 or l[5] in ' 0' or l[:5].strip() else l[6:72] for l in L if l[:1] not in 'Cc*!').split('\x01')
def itr(n): return [int(x) for l in J for m in [re.match(r'\s*DATA\s*\(?\s*' + n + r'\b[^/]*/([^/]*)/', l)] if m for x in re.findall(r'-?\d+', m[1])]
A, B = itr('ITRSL1'), itr('ITRSL2'); assert len(A) == len(B) > 100
f = lambda name, v: ''.join(f'      DATA {name}({i + 1})/{x}/\n' for i, x in enumerate(v))
SRC = f"""      PROGRAM DRV
      INTEGER A({len(A)}),I,J,K
      REAL X(100),P(100)
{f('A', A)}      DO I=1,{len(A)}
      DO J=0,2
      P=0.
      P(7)=J
      X=1.
      CALL MCNVRT(A(I),2,P,X)
      WRITE(*,'(2I6,20Z9.8)') A(I),J,(X(K),K=1,13)
      ENDDO
      ENDDO
      END
      SUBROUTINE OPKEY(IKEY)
      INTEGER A({len(A)}),B({len(A)}),I,IKEY,N
{f('A', A)}{f('B', B)}      N=IKEY
      IKEY=0
      DO I=1,{len(A)}
      IF (A(I).EQ.N) IKEY=B(I)
      ENDDO
      END
"""
with tempfile.TemporaryDirectory() as d:
    open(d + '/drv.f', 'w').write(SRC); inc = os.path.dirname(glob.glob(F + '**/METRIC.F77', recursive=True)[0])
    subprocess.run([GF, '-std=legacy', '-w', '-I', inc, '-o', d + '/drv', d + '/drv.f', F + 'metric/base/mcnvrt.f'], check=True); O = subprocess.run([d + '/drv'], capture_output=True, text=True, check=True).stdout
out = ['# Activity code, second record of THINQFA (0 to 2), 13 factors: value on the card = value in the model * factor. From metric/base/mcnvrt.f with the patches: make_factors.py.']
for l in O.split('\n'):
    w = l.split()
    if not w or (w[1] != '0' and w[0] != '237'): continue
    x = [struct.unpack('>f', bytes.fromhex(h))[0] for h in w[2:]]
    if any(v != 1 for v in x): out.append(' '.join(w[:2] + ['1' if v == 1 else v.hex() for v in x]))
open(HERE + '/factors.txt', 'w').write('\n'.join(out) + '\n'); print(len(out) - 1, 'lines')
