#!/usr/bin/env python3
"""Activity dates that are neither a cycle number (1 to 40) nor a year after 1000 (opexpn.f:40-44): writes <case>.key.in and <case>.txt.gz, the main
report, .sum and every other text file FVS<v>_up makes, with dates and times masked.
Run from this directory:  python3 make_goldens.py <dir of FVS*_up> [cases]     (INSECT_BIN: the FVS<v>s of ../insects/build_reference.sh, for *_insect)
<v>_y0_*: runs without an inventory year, which start in year 0, with activities in years such as 50 and 60, and activities that events and
fires add in years below 41. <v>_early_*: runs with an inventory year and the dates 41 and 100, which are years before it, and cycle numbers past
the last cycle. <v>_zero_*: undated cards beside dated ones, and cards that act on the stands after them.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
unapplied_crown_crnmult_new_stand."""
import gzip, os, re, shutil, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1]); tiered = here + '/../tiered'
ibin = os.environ.get('INSECT_BIN', '/workspace/.fvsup/tmp/insref/bin')

def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}|\b20\d{6} ', '#', l).rstrip() for l in t.split('\n'))
def K(name, *f): return f'{name:<10}' + ''.join(f'{"" if x is None else x:>10}' for x in f) + '\n'
COLS = 'STAND_CN,LATITUDE,LONGITUDE,REGION,FOREST,ELEVFT,ASPECT,SLOPE,BASAL_AREA_FACTOR,INV_PLOT_SIZE,BRK_DBH,NUM_PLOTS,SAM_WT'
def st(cn, kw, n, y0=False): return (f"STDIDENT\n{cn}\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT {COLS if y0 else '*'}\nFROM FVS_STANDINIT_COND "
    f"WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND\n") + kw + K('NUMCYCLE', n) + 'PROCESS\n'
def stands(v):
    c = sqlite3.connect(f'file:{tiered}/{v}/stands.db?mode=ro', uri=True)
    return [r[0] for r in c.execute('select s.stand_cn from FVS_STANDINIT_COND s join FVS_TREEINIT_COND t on t.stand_cn = s.stand_cn group by 1 '
                                    'having count(*) between 10 and 400 order by count(*) desc, 1')]
def compute(d, *l): return f'COMPUTE   {d:>10}\n' + '\n'.join(l) + '\nEND\n'
def estab(*l): return 'ESTAB\n' + ''.join(l) + 'END\n'
def fire(*l): return 'FMIN\n' + ''.join(l) + 'END\n'
def event(cond, *l): return f'IF\n{cond}\nTHEN\n' + ''.join(l) + 'ENDIF\n'

CASES = {}
def cases(v, n):
    a, b, c = (stands(v) * 3)[:3]
    def y0(name, *kw): CASES[f'{v}_y0_{name}'] = ''.join(st(x, k, n, True) for x, k in zip((a, b, c, a), kw))
    def early(name, *kw): CASES[f'{v}_early_{name}'] = ''.join(st(x, k, 5) for x, k in zip((a, b, c, a), kw))
    p, q = (50, 60)
    D = {'thin': lambda p, q: K('THINBBA', p, 60) + K('THINDBH', q, 5, 30, 0.5) + K('SPECPREF', p, 3, 50) + K('YARDLOSS', q, 0.4, 0.5, 0.6),
         'auto': lambda p, q: K('THINAUTO', p, 40, 60) + K('TREELIST', q, 3) + K('COMPRESS', q, 50) + K('PRUNE', p, 2, 8, 0.5),
         'mult': lambda p, q: K('BAIMULT', p, 0, 0.5) + K('HTGMULT', q, 0, 0.6) + K('MORTMULT', p, 0, 3) + K('CRNMULT', q, 0, 0.7) + K('REGHMULT', p, 0, 2)
                              + K('FIXDG', p, 0, 1.5) + K('FIXHTG', q, 0, 1.4) + K('FIXMORT', q, 0, 0.3) + K('HTGSTOP', q, 0, 0, 99, 0.5, 0.7, 0.1),
         'site': lambda p, q: K('SETSITE', p, None, 150, 0, -30, 1, 300) + K('SETSITE', q, None, None, 0, 80) + K('VOLUME', p, 0, 9) + K('BFVOLUME', q, 0, 12) + K('RESETAGE', p, 20),
         'comp': lambda p, q: compute(p, 'XA = BBA', 'XB = YEAR') + compute(q, 'XC = XA + 1') + event('XA GT 0', K('THINBBA', 0, 50)) + K('FERTILIZ', p, 200, None, None, 1),
         'fire': lambda p, q: fire(K('SIMFIRE', p, 15, 2, 70), K('PILEBURN', q), K('SALVAGE', q, 0, 99, 10, 0, 0.8), K('FMORTMLT', p, 0.5), K('FUELTRET', p, 1, 1, 0.5),
                                   K('MORTCLAS'), K('BURNREPT'), K('FUELOUT'))}
    y0('thin', D['thin'](p, q), D['auto'](p, q), D['thin'](q, p) + D['site'](p, q))
    y0('mult', D['mult'](p, q), D['mult'](q, p), D['comp'](p, q))
    y0('estab', *(estab(*l) + K('SETSITE', q, None, None, 0, 70) for l in ((K('PLANT', p, 2, 300), K('NATURAL', q, 3, 200)), (K('PLANT', 2, 2, 300), K('PLANT', q, 3, 100)))))
    y0('late', *(D[x](12, 13) for x in ('thin', 'mult', 'site')))                                         # cycle numbers past the last cycle
    y0('event', event('CYCLE EQ 2', K('THINBBA', 0, 60), K('BAIMULT', 0, 0, 0.5), K('FERTILIZ', 10, 200, None, None, 1), 'COMPUTE            0\nXD = BBA\nEND\n', K('TREELIST', 0, 3)),
       event('CYCLE EQ 3', K('SETSITE', 10, None, None, 0, 60), K('FIXMORT', 0, 0, 0.4), K('MORTMULT', 0, 0, 2), K('THINDBH', 10, 0, 99, 0.3)),
       event('CYCLE EQ 1', K('THINBBA', 0, 70), K('THINDBH', 30, 0, 99, 0.5)))
    for x in D: early(x, D[x](41, 100), D[x](100, 2), D[x](12, 41))
    early('estab', estab(K('PLANT', 41, 2, 300), K('NATURAL', 100, 3, 200)), estab(K('PLANT', 100, 2, 300), K('PLANT', 2, 3, 100)), estab(K('PLANT', 12, 2, 300)))
    if v not in ('ie',): y0('fire', D['fire'](p, q), D['fire'](q, p))
cases('ie', 8); cases('sn', 13); cases('nc', 8)

def six(*x): return ''.join(f'{v:>10}' for v in x) + '\n'
def mistoe(p): return ('MISTOE\n' + K('MISTPREF', p, 0) + six(10, 20, 30, 40, 50, 60) + K('MISTMULT', p, 0, 2, 0.5) + K('MISTMORT', p, 0, 2) + K('MISTGMOD', p, 0)
    + six(.5, .4, .3, .2, .1, .05) + K('MISTHMOD', p, 0) + six(.9, .8, .7, .6, .5, .4) + K('MISTPINF', 1, 0, 1.0, 3.0) + K('MISTPINF', p, 0, 0.5, 2.0) + 'END\n')
def dfb(*l): return 'DFB\n' + ''.join(l) + K('MANSTART') + 'END\n'
def bw(*d): return 'WSBW\nDAMAGE\n' + ''.join(K('DEFOL', x, 0, 0, 60, 50, 40, 30) for x in d) + 'END\n'
a, b, c = stands('ie')[:3]; host = '11855985010690'                                                       # spruce, fir and lodgepole pine
CASES['ie_y0_mist'] = st(host, mistoe(50) + K('THINBBA', 50, 60) + K('THINBBA', 70, 40), 8, True) + st(a, mistoe(60) + K('THINBBA', 50, 60) + K('THINBBA', 60, 40), 8, True)
CASES['ie_early_mist'] = st(host, mistoe(100) + K('THINBBA', 2, 60), 4) + st(a, mistoe(41) + K('THINBBA', 41, 60) + K('THINBBA', 2, 40), 4)
CASES['ie_zero_mist'] = st(host, mistoe(0) + K('THINBBA', 2, 60), 4) + st(host, mistoe(0) + mistoe(2) + K('THINBBA', 1, 100) + K('THINBBA', 3, 60), 4)
Z = K('THINAUTO', 0, 40, 60) + K('SETSITE', 0, None, None, 0, -10, 1) + compute(0, 'XA = BBA') + K('FERTILIZ', 0, 200, None, None, 1)
Y = K('THINBBA', 0, 80) + K('BAIMULT', 0, 0, 0.9) + K('FIXDG', 0, 0, 1.1) + K('SETSITE', 2, None, None, 0, 50) + K('SETSITE', 0, None, None, 0, 70) + K('TREELIST', 0, 3)
CASES['ie_zero_nohost'] = st(a, 'MISTOE\n' + K('MISTMORT', 1, 0, 2) + 'END\n', 3) + st(b, 'MISTOE\n' + K('MISTMORT', 0, 0, 2) + K('MISTPINF', 2, 0, 1, 3) + 'END\n', 3)     # mistoe.f:522 DMFLAG
CASES['ie_zero_base'] = st(a, Z, 3) + st(b, Y + K('CRNMULT', 0, 0, 0.9), 3)
CASES['ie_zero_y0'] = st(a, Z, 3, True) + st(b, Y + K('MORTMULT', 0, 0, 2) + K('FIXMORT', 0, 0, 0.1), 3, True)
CASES['ie_zero_crn'] = st(a, K('CRNMULT', 2, 'DF', 0.5, 5, 20), 3) + st(b, K('CRNMULT', 2, 0, 1.2, None, 30), 3) + st(c, '', 3)     # crown.f SAVEs the multipliers
CASES['ie_zero_flag'] = st(a, K('CRNMULT', 2, 0, 0.5, 0, 99, 1), 3) + st(b, '', 3) + st(c, K('CRNMULT', 1, 'LP', 0.8), 3)
for v in ('ak', 'bm', 'cs'): a, b = stands(v)[:2]; CASES[f'{v}_zero_crn'] = st(a, K('CRNMULT', 2, 0, 0.5, 0, 12), 3) + st(b, '', 3)
a, b = stands('nc')[:2]
CASES['sn_zero_order'] = st('200267456010854', K('THINBBA', 1, 60) + K('THINMIST', 1, 0, 0, 99, 1), 2)     # base/exmist.f: IDMR = 0
CASES['nc_zero_order'] = st(a, K('THINBBA', 1, 60) + K('THINDBH', 1, 5, 30, 0.5), 2) + st(a, K('THINBBA', 1, 60) + K('THINMIST', 1, 0, 0, 99, 1), 2)
a = '450445010497'
CASES['ec_y0_insect'] = (st(a, dfb(K('MANSCHED', 50), K('WINDTHR', 60, 0.8, 0)), 8, True) + st(a, dfb(K('RANSCHED', 5, 0.5, -20)), 12, True)
    + st(a, dfb(K('MANSCHED', 2), K('WINDTHR', 0, 0.8, 500)), 8, True) + st(a, dfb(K('RANSCHED', 10, 0.99, -10)), 6, True))
CASES['ec_early_insect'] = (st(a, dfb(K('MANSCHED', 100), K('WINDTHR', 41, 0.8, 0)), 4) + st(a, dfb(K('RANSCHED', 5, 0.5, 1950)), 8)
    + st(a, dfb(K('MANSCHED', 0), K('WINDTHR', 2, 0.8, 500)), 4))
MB = lambda *d: 'MPB\n' + ''.join(K('MANSTART', x) for x in d) + K('INITMORT', 0, 0, .01, .02, .05, .1, .2) + six(.3, .35, .4) + 'END\n'
a = '22960873010497'
CASES['bm_y0_insect'] = st(a, MB(50), 8, True) + st(a, MB(12, 30), 8, True) + st(a, MB(0), 6, True)
CASES['bm_early_insect'] = st(a, MB(100), 4) + st(a, MB(41, 2), 4) + st(a, MB(12), 4)
a = '5385337010690'
CASES['ci_y0_insect'] = st(a, bw(50), 8, True) + st(a, bw(2, 60), 8, True)
CASES['ci_early_insect'] = st(a, bw(100), 5) + st(a, bw(41, 3), 5) + st(a, bw(12), 5)

if __name__ == '__main__':
    for f in os.listdir(here):
        if f.endswith(('.key.in', '.txt.gz')) and not sys.argv[2:]: os.remove(f'{here}/{f}')
    for c, key in CASES.items():
        if sys.argv[2:] and c not in sys.argv[2:]: continue
        v = c.split('_')[0]; key += 'STOP\n'; open(f'{here}/{c}.key.in', 'w').write(key)
        with tempfile.TemporaryDirectory() as td:
            shutil.copyfile(f'{tiered}/{v}/stands.db', td + '/stands.db'); open(f'{td}/s.key', 'w').write(key)
            r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {ibin + "/FVS" + v + "s" if c.endswith("insect") else odir + "/FVS" + v + "_up"} --keywordfile=s.key', shell=True, cwd=td, capture_output=True)
            if r.returncode not in (0, 10, 20): print('NOT USED:', c, r.returncode, r.stderr[-300:]); continue
            fs = [f for f in sorted(os.listdir(td)) if not (f.endswith('.db') or f == 's.key' or f.endswith('rpt.txt') or f.endswith('Rpt.txt'))]
            txt = ''.join(f'==== {f}\n' + mask(open(f'{td}/{f}', encoding='latin1').read()) for f in fs)
            with open(f'{here}/{c}.txt.gz', 'wb') as o, gzip.GzipFile(filename='', fileobj=o, mode='wb', mtime=0) as g: g.write(txt.encode('latin1'))
            print(c, 'rc', r.returncode, len(txt.split('\n')), 'lines', fs)
