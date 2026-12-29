#!/usr/bin/env python3
"""FVS's soil heating model (fire/fofem/*.c), called directly: python3 make_goldens.py <libfofem.so>

The library is the unchanged C source of FVS without ansi_mai.c:
    gcc -shared -fPIC -O2 -w -std=gnu17 -DCMPgcc -DANSI -Dunix -o libfofem.so <fvs>/fire/fofem/*.c -lm
Each line of cases.txt: fofem_input(1:30) as the bits of REAL*4 (hex) | the message, or the 16 outputs."""
import ctypes, os, random, struct, sys
lib = ctypes.CDLL(sys.argv[1]); lib.fm_fofem_.restype = ctypes.c_int
rnd = random.Random(1228); here = os.path.dirname(os.path.abspath(__file__))

def run(x):
    a = (ctypes.c_float * 32)(*([100.0] + x + [0.0])); out = (ctypes.c_float * 30)(); msg = ctypes.create_string_buffer(4000)
    rc = lib.fm_fofem_(a, out, msg)
    bits = ' '.join('%08x' % struct.unpack('<I', struct.pack('<f', v))[0] for v in a[1:31])
    res = 'M ' + msg.raw[:rc].decode().replace('\n', '\\n') if rc > 0 else 'T ' + ' '.join(str(int(v)) for v in out[:16])
    return bits + ' | ' + res

def load(hi, zero=0.15):
    return 0.0 if rnd.random() < zero else hi * rnd.random() ** 2

def case(**kw):
    duff = max(0.45, load(40)); mduff = rnd.uniform(15, 190); m10 = rnd.choice([rnd.uniform(4, 30), rnd.uniform(4, 30), rnd.uniform(30, 250)])
    region = rnd.randint(1, 4)
    d = dict(dw1=load(3), dw10=load(6), dw100=load(12), s3=load(8), s6=load(8), s9=load(10), s20=load(15), r3=load(4), r6=load(4), r9=load(5),
             r20=load(8), duff=duff, dufdep=duff / 12, lit=load(5), herb=load(1), shrub=load(5), fol=load(6), bra=load(6),
             pc=rnd.choice([0.0, 100.0, rnd.uniform(0, 100)]), m10=m10, m1k=rnd.uniform(5, 150), mduff=mduff, msoil=rnd.uniform(5, 25),
             cond=rnd.randint(1, 4), soil=rnd.randint(1, 5), mm=1, season=rnd.randint(1, 3), region=region, cat=1,
             cover=rnd.choice([5, 7, 8]) if region == 4 else 5)
    d.update(kw); return [float(v) for v in d.values()]

cases = [case() for _ in range(160)]
# few fuels: does anything ignite?  Litter alone, sticks alone, over the moistures at which the answer changes
none = dict(dw1=0, dw10=0, dw100=0, s3=0, s6=0, s9=0, s20=0, r3=0, r6=0, r9=0, r20=0, lit=0)
for k in ('dw1', 'dw10', 'dw100', 's3', 'r3', 'r20', 'lit'):
    for m in (4, 12, 25, 60, 120, 200, 290):
        cases.append(case(**{**none, k: 2.0, 'm10': m, 'm1k': m}))
# the limits of each input, on both sides
for k, vs in dict(herb=(-1, 999, 1000), shrub=(1000,), fol=(999, 1001), bra=(1001,), pc=(-1, 101), duff=(0.4, 0.446, 356, 357), dufdep=(0, 999.5),
                  mduff=(9, 10, 197, 198), m10=(2.5, 3, 298, 299), m1k=(0.5, 1, 300, 301), lit=(-1, 1000), dw1=(-1, 1000), dw10=(1000,),
                  dw100=(1000,), s3=(1000,), s6=(1000,), s9=(1000,), s20=(1000,), r3=(1000,), r6=(1000,), r9=(1000,), r20=(1000,)).items():
    cases += [case(**{k: v}) for v in vs]
# the consumed loads together: the combined limit of 999 tons/acre
for pc in (0, 1, 50, 100):
    for r in (1, 3): cases.append(case(herb=500, shrub=300, fol=400, bra=400, pc=pc, region=r))
open(os.path.join(here, 'cases.txt'), 'w').write('\n'.join(run(x) for x in cases) + '\n')
