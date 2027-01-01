#!/usr/bin/env python3
"""Regenerate the direct-VARMRT goldens (test/unit/test_varmrt_search.jl).

The mortality-rate search (cs/varmrt.f, tt/ttmrt.f, ut/utmrt.f, canada/on/varmrt.f) is called directly by a small
Fortran driver (vmdrv.f below) on random tree lists. <v>.in is the driver input: exact REAL*4 bits of AVH, TOKILL and
each record's ISP, ICR, HT, PCT, PROB; ON (whose EFFTR is the Penner equation) also BA, DQ10, SITEAR(1..MAXSP) and DBH. <v>.out is what the FIXED routine returns (SUMKIL and every WK2, as hex). <v>.tags records
what the routine WITHOUT the 2026-12-25 guards does with the case, built without FP traps: 'same', 'diff' (a
different kill) or 'hang' (the search never ends: no result in 3 s). A search that never ends eventually wraps NPASS and
returns NaN kills ('diff'), so the hang/diff split depends on machine speed; <v>.in/<v>.out do not.

    python3 make_goldens.py <fixed_fvs_src> <unfixed_fvs_src> [variant ...]

<fixed_fvs_src> = the oracle source with docs/patches/livecrash_varmrt_search.patch applied (/workspace/.fvsup/tmp/strict/fvs
after 2026-12-25); <unfixed_fvs_src> = the same without it (/workspace/.fvsup/tmp/varmrt1225/orig holds the 16 files;
the include files are read from <fixed_fvs_src>, they are the same in both).
The driver is built with the upstream makefile's FFLAGS (FP traps on); the fixed routine finishes every case.

    python3 make_goldens.py --out <fvs_src> <v> <routine.f>

writes only <v>.out: what <routine.f> returns for the committed <v>.in. on.out is from canada/on/varmrt.f with
docs/patches/mortality_limit.patch as well (the last trees of a record are what the passes before left: no record loses
more trees than it has).
Kept from a 1500-case pool (seed 11): every 'diff' case, the first 80 'hang' and the first 150 'same' cases.
"""
import os, random, shutil, struct, subprocess, sys, tempfile

AGAIN = sys.argv[1] == '--out'        # --out <fvs_src> <v> <routine.f>
FIXED, UNFIXED, ONLY = (sys.argv[2], None, [sys.argv[3]]) if AGAIN else (sys.argv[1], sys.argv[2], sys.argv[3:])
here = os.path.dirname(os.path.abspath(__file__))
ROUTINES = {'cs': ('cs/varmrt.f', 'VARMRT', 96), 'tt': ('tt/ttmrt.f', 'TTMRT', 18), 'ut': ('ut/utmrt.f', 'UTMRT', 24),
            'on': ('canada/on/varmrt.f', 'VARMRT', 72)}
INCS = {'on': ['canada/on', 'common']}
NPOOL, SEED, NSAME, NHANG = 1500, 11, 150, 80
STOCK = '-fPIC -g -cpp -DCMPgcc -Wall -Wno-integer-division -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w'
NOTRAP = '-fPIC -g -cpp -DCMPgcc -w'
DRIVER = """      PROGRAM VMDRV
      IMPLICIT NONE
      INCLUDE 'PRGPRM.F77'
      INCLUDE 'ARRAYS.F77'
      INCLUDE 'CONTRL.F77'
      INCLUDE 'OUTCOM.F77'
      INCLUDE 'PLOT.F77'
      INCLUDE 'COEFFS.F77'
      INCLUDE 'ESTREE.F77'
      INCLUDE 'MULTCM.F77'
      INCLUDE 'PDEN.F77'
      REAL TOKILL,SUMKIL
      INTEGER I,K,NC,IB,IB2,IB3
      JOSTND=6
      ICYC=1
      READ(5,*) NC
      DO K=1,NC
        READ(5,*) ITRN,IB,IB2
        AVH=TRANSFER(IB,1.0)
        TOKILL=TRANSFER(IB2,1.0)
        DO I=1,ITRN
          READ(5,*) ISP(I),ICR(I),IB,IB2,IB3
          HT(I)=TRANSFER(IB,1.0)
          PCT(I)=TRANSFER(IB2,1.0)
          PROB(I)=TRANSFER(IB3,1.0)
          WK2(I)=0.
        ENDDO
        CALL SUBNAM(TOKILL,.FALSE.,SUMKIL)
        WRITE(6,'(A,I8,1X,Z8.8)') 'C',K,TRANSFER(SUMKIL,1)
        WRITE(6,'(10(Z8.8,1X))') (TRANSFER(WK2(I),1),I=1,ITRN)
        FLUSH(6)
      ENDDO
      END
"""
f2i = lambda x: struct.unpack('<i', struct.pack('<f', x))[0]
i2f = lambda h: struct.unpack('>f', bytes.fromhex(h))[0]
r32 = lambda x: struct.unpack('<f', struct.pack('<f', x))[0]
# ON: header adds BA and DQ10 (the routine's 4th argument), then a line of SITEAR, and each record adds DBH
DRIVER_ON = (DRIVER.replace("      REAL TOKILL,SUMKIL", "      REAL TOKILL,SUMKIL,DQ10")
             .replace("      INTEGER I,K,NC,IB,IB2,IB3", "      INTEGER I,K,NC,IB,IB2,IB3,IB4,IB5,IS(MAXSP)")
             .replace("        READ(5,*) ITRN,IB,IB2\n", "        READ(5,*) ITRN,IB,IB2,IB4,IB5\n        BA=TRANSFER(IB4,1.0)\n"
                      "        DQ10=TRANSFER(IB5,1.0)\n        READ(5,*) (IS(I),I=1,MAXSP)\n"
                      "        DO I=1,MAXSP\n          SITEAR(I)=TRANSFER(IS(I),1.0)\n        ENDDO\n")
             .replace("          READ(5,*) ISP(I),ICR(I),IB,IB2,IB3\n", "          READ(5,*) ISP(I),ICR(I),IB,IB2,IB3,IB4\n"
                      "          DBH(I)=TRANSFER(IB4,1.0)\n")
             .replace("CALL SUBNAM(TOKILL,.FALSE.,SUMKIL)", "CALL SUBNAM(TOKILL,.FALSE.,SUMKIL,DQ10)"))

def build(src, v, flags, wd):
    f, sub, _ = ROUTINES[v]
    os.makedirs(wd, exist_ok=True)
    drv = DRIVER_ON if v == 'on' else DRIVER
    open(os.path.join(wd, 'vmdrv.f'), 'w').write(drv.replace('SUBNAM', sub))
    shutil.copy(os.path.join(src, f), os.path.join(wd, 'rt.f'))
    inc = ' '.join(f'-I {FIXED}/{d}' for d in INCS.get(v, [f'{v}/common', 'common']))   # include files: same in both trees
    subprocess.run(f'gfortran-16 -c {flags} {inc} vmdrv.f -o vmdrv.o && gfortran-16 -c {flags} {inc} rt.f -o rt.o && '
                   f'gfortran-16 vmdrv.o rt.o -o vmdrv', shell=True, cwd=wd, check=True)
    return os.path.join(wd, 'vmdrv')

def cases(v):
    rng = random.Random(SEED); maxsp = ROUTINES[v][2]; out = []
    for _ in range(NPOOL):
        n = rng.choice([rng.randint(1, 8), rng.randint(2, 40), rng.randint(20, 200)])
        small = rng.random() < 0.6
        trees = [(rng.randint(1, maxsp), rng.randint(5, 95), r32(rng.uniform(1.0, 130.0)), r32(rng.uniform(0.0, 100.0)),
                  r32(rng.uniform(0.005, 1.5) if small else rng.uniform(0.5, 60.0))) for _ in range(n)]
        avh = r32(rng.uniform(5.0, 100.0)); tot = sum(t[4] for t in trees)
        tk = r32(tot * rng.choice([rng.uniform(0.01, 0.5), rng.uniform(0.5, 1.0), rng.uniform(0.95, 1.3), rng.uniform(1.0, 3.0)]))
        if v == 'on':      # extra draws after the shared ones, so the CS/TT/UT pools are unchanged
            trees = [t + (r32(rng.uniform(0.1, 40.0)),) for t in trees]
            extra = (r32(rng.uniform(1.0, 300.0)), r32(rng.uniform(0.5, 30.0)), [r32(rng.uniform(20.0, 120.0)) for _ in range(maxsp)])
        else:
            extra = None
        out.append((avh, tk, trees, extra))
    return out

def feed(cs):
    L = [str(len(cs))]
    for avh, tk, tr, ex in cs:
        if ex is None:
            L.append(f'{len(tr)} {f2i(avh)} {f2i(tk)}')
        else:
            L.append(f'{len(tr)} {f2i(avh)} {f2i(tk)} {f2i(ex[0])} {f2i(ex[1])}')
            L.append(' '.join(str(f2i(x)) for x in ex[2]))
        L += [f'{t[0]} {t[1]} ' + ' '.join(str(f2i(x)) for x in t[2:]) for t in tr]
    return '\n'.join(L) + '\n'

def run(exe, cs):
    """[(status, raw_lines)] per case: one driver process per case, 3 s each (a finishing search takes milliseconds,
    so a timeout is a search that never ends), 8 at a time."""
    from concurrent.futures import ThreadPoolExecutor
    def one(c):
        try:
            p = subprocess.run(f'ulimit -c 0; exec {exe}', shell=True, input=feed([c]), capture_output=True, text=True,
                               timeout=3)
        except subprocess.TimeoutExpired:
            return ('hang', None)
        if p.returncode != 0: return ('crash', None)
        return ('ok', [l for l in p.stdout.split('\n') if l.strip()])
    with ThreadPoolExecutor(8) as ex:
        return list(ex.map(one, cs))

if AGAIN:
    v = ONLY[0]
    with tempfile.TemporaryDirectory() as td:
        os.makedirs(os.path.join(td, os.path.dirname(ROUTINES[v][0]))); shutil.copy(sys.argv[4], os.path.join(td, ROUTINES[v][0]))
        p = subprocess.run(f'ulimit -c 0; exec {build(td, v, STOCK, td + "/w")}', shell=True, capture_output=True, text=True,
                           input=open(os.path.join(here, f'{v}.in')).read(), timeout=100, check=True)
    outl = [f'C {int(l.split()[1]):8d} {l.split()[2]}' if l.split()[0] == 'C' else l for l in p.stdout.split('\n') if l.strip()]
    open(os.path.join(here, f'{v}.out'), 'w').write('\n'.join(outl) + '\n')
    sys.exit()

with tempfile.TemporaryDirectory() as td:
    for v in (ONLY or ROUTINES):
        cs = cases(v)
        new = run(build(FIXED, v, STOCK, f'{td}/{v}.new'), cs)
        old = run(build(UNFIXED, v, NOTRAP, f'{td}/{v}.old'), cs)
        keep, tags, nsame, nhang = [], [], 0, 0
        for k, (a, b) in enumerate(zip(old, new)):
            assert b[0] == 'ok', f'{v} case {k}: the fixed routine did not finish ({b[0]})'
            t = 'same' if a[0] == 'ok' and a[1][1:] == b[1][1:] and a[1][0].split()[2] == b[1][0].split()[2] else \
                ('diff' if a[0] == 'ok' else a[0])
            if t == 'same':
                if nsame >= NSAME: continue
                nsame += 1
            if t == 'hang':
                if nhang >= NHANG: continue
                nhang += 1
            keep.append(k); tags.append(t)
        sub = [cs[k] for k in keep]
        open(os.path.join(here, f'{v}.in'), 'w').write(feed(sub))
        outl = []
        for j, k in enumerate(keep):
            blk = new[k][1]; h = blk[0].split()
            outl.append(f'C {j + 1:8d} {h[2]}'); outl += blk[1:]
        open(os.path.join(here, f'{v}.out'), 'w').write('\n'.join(outl) + '\n')
        open(os.path.join(here, f'{v}.tags'), 'w').write('\n'.join(tags) + '\n')
        from collections import Counter
        def short(res):                       # cases more than 0.01% short of min(TOKILL, TPA left); worst fraction
            n = 0; w = 0.0
            for (avh, tk, tr, _), r in zip(cs, res):
                if r[0] != 'ok': continue
                want = min(tk, sum(t[4] for t in tr)); got = i2f(r[1][0].split()[2])
                f = (want - got) / want if want > 0 else 0.0
                n += f > 1e-4; w = max(w, f)
            return n, round(w, 4)
        print(v, 'pool', len(cs), 'unfixed: hang', sum(r[0] == 'hang' for r in old), 'crash', sum(r[0] == 'crash' for r in old),
              'short(n,worst)', short(old), '| fixed: short(n,worst)', short(new), '| kept', len(keep), dict(Counter(tags)))
