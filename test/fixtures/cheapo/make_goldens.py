#!/usr/bin/env python3
"""The text files of the CHEAPO and CALBSTAT cards (ecvols.f, ecopls.f, dgdriv.f, regent.f): writes <case>.key.in and <case>.txt.gz, every text
file FVS<v>_up makes but .out (kept where the name ends in _out) and .fst, with dates and times masked.
Run from this directory:  python3 make_goldens.py <dir of FVS*_up> [cases]
<v>_cal: four stands of ../tiered/<v>/stands.db in every variant, with the measured growth that measured.sql makes up for them (BC keeps its own;
UT also keeps its species). The other cases use the stands as they are: units and files over several stands, OPEN and CLOSE, stands without
trees or with dead ones only, units of FVS itself (2, 3, 4, 17), long ids, each kind of cut, activities, RESETAGE, fire, the debug output, NOCALIB, KT's site species, a run from year 0.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
metric_evldx_constants, unapplied_on_regent_calib_htmax, unapplied_grinit_jocalb."""
import gzip, os, re, shutil, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1]); tiered = here + '/../tiered'; LIVE = os.environ.get('FVS_ORACLES', '/workspace/.fvsup/oracles')
SKIP = ('s.key', 's.fst', 'fort.1')       # fort.1: debug lines of BC's FMSVOL

def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}|\b20\d{6} ', '#', l).rstrip() for l in t.split('\n'))
def K(name, *f): return f'{name:<10}' + ''.join(f'{"" if x is None else x:>10}' for x in f) + '\n'
def db(cn): return (f"STDIDENT\n{cn}\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\n"
                    f"TREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND\n")
def st(cn, kw, n=3): return db(cn) + kw + K('NUMCYCLE', n) + 'PROCESS\n'
def bare(sid, kw, n): return f'STDIDENT\n{sid}\nNOTREES\n' + kw + K('NUMCYCLE', n) + 'PROCESS\n'

def measured(v, p):                                                                              # the stands of a <v>_cal case, in a copy of the database
    c = sqlite3.connect(p); s = open(f'{here}/measured.sql').read()
    if v == 'ut': s = s[s.index('\n') + 1:]
    v == 'bc' or c.executescript(s)
    r = [x[0] for x in c.execute('select s.stand_cn from FVS_STANDINIT_COND s join FVS_TREEINIT_COND t on t.stand_cn = s.stand_cn group by 1 '
                                 'having count(*) between 12 and 160 order by sum(t.htg > 0) desc, count(*) desc, 1')]
    c.commit(); c.close()
    return [r[i % len(r)] for i in range(4)]
def biggest(v):
    c = sqlite3.connect(f'file:{tiered}/{v}/stands.db?mode=ro', uri=True)
    return [r[0] for r in c.execute('select s.stand_cn from FVS_STANDINIT_COND s join FVS_TREEINIT_COND t on t.stand_cn = s.stand_cn group by 1 '
                                    'having count(*) between 10 and 400 order by count(*) desc, 1')]

CASES = {}
for v in sorted(d for d in os.listdir(tiered) if os.path.isfile(f'{tiered}/{d}/stands.db')):
    with tempfile.TemporaryDirectory() as td:
        shutil.copyfile(f'{tiered}/{v}/stands.db', td + '/x.db'); q = measured(v, td + '/x.db')
    CASES[v + '_cal'] = (st(q[0], K('CALBSTAT') + K('CHEAPO') + K('THINBBA', 2, 40)) + st(q[1], K('CALBSTAT', None, 3, 3) + K('CHEAPO') + K('THINDBH', 2, 5, 12, 0.7))
                         + st(q[2], K('CALBSTAT', 44, 8, 10) + K('CHEAPO', 57) + K('THINBTA', 1, 150), 2) + st(q[3], K('CALBSTAT') + K('NOCALIB', 0), 1))
CH = K('CHEAPO'); CA = K('CALBSTAT'); A = {v: biggest(v) for v in ('sn', 'ie', 'bc', 'on', 'ak', 'nc')}
def O(u, f, status=None): return K('OPEN', u, None, status) + f + '\n'
def cases(v, *names):
    a, b, c = A[v][:3]
    allc = {
        'close': st(a, O(13, 'a.txt') + CH + CA) + st(b, K('CLOSE', 13) + CH + CA) + st(c, O(13, 'a.txt') + CH + CA) + st(a, CH)
                    + st(b, K('CLOSE', 13) + CH) + st(c, K('CLOSE', 13) + CH),
        'reopen': st(a, O(50, 'c.txt') + K('CHEAPO', 50) + CA) + st(b, O(50, 'c.txt') + CA) + st(c, CH + O(50, 'c.txt', 3) + K('CALBSTAT', 13)),
        'switch': st(a, K('CHEAPO', 50)) + st(b, O(50, 'd.txt') + CH) + st(c, O(50, 'e.txt') + CH + K('CLOSE', 50)) + st(a, CH),
        'open_out': st(a, O(50, 'c.txt', 3) + K('CHEAPO', 50)) + st(b, O(50, 'c.txt')) + st(c, O(50, 'none.txt', 2) + CH) + st(a, O(50, 'n.txt', 1) + CH)
                    + st(b, O(50, 'n.txt', 2) + CH),
        'jostnd_out': st(a, K('CHEAPO', 16, None, None, None, None, 1) + K('CALBSTAT', 16) + K('THINBBA', 2, 40)),
        'persist': st(a, K('CHEAPO', 50) + K('CALBSTAT', 51)) + st(b, '') + st(c, CA) + st(a, K('CLOSE', 51) + K('CALBSTAT', 0)) + st(b, ''),
        'bare': bare('BARE', CH + CA, 3) + bare('ABCDEFGHIJKLMNOPQRSTUVWXYZ0123', 'MGMTID\nWXYZ\n' + CH + CA + 'ESTAB\n' + K('PLANT', 2, 2, 300) + 'END\n', 4),
        'clear': st(a, CH + K('THINDBH', 2, 0, 999, 1)) + st(b, CH + K('THINDBH', 1, 0, 999, 1) + 'ESTAB\n' + K('PLANT', 2, 2, 300) + K('PLANT', 3, 3, 200) + 'END\n', 4),
        'auto_out': st(a, CH + K('THINBTA', 2, 150) + K('THINAUTO', 2, 50, 30)) + st(b, CH + K('THINAUTO', 2, 0, 10)) + st(c, CH + K('THINBBA', 2, 60)
                    + K('MINHARV', 1, None, None, 99999) + K('THINBBA', 3, 60)),
        'acts': st(a, CH + K('RESETAGE', 2, 150) + K('PRUNE', 2, 2, 8, 0.5) + 'COMPUTE            0\nPLANT = BBA*2\nPRUNE = 3\nEND\nESTAB\n' + K('MECHPREP', 1, 40)
                   + K('BURNPREP', 2, 30) + K('PLANT', 2, 2, 300, 90, 3, 1) + K('NATURAL', 2, 2, 300) + K('PLANT', 2100, 2, 300) + 'END\n'
                   + K('YARDLOSS', 2, 0.3, 0.5, 0.5) + K('THINBBA', 2, 50), 4),
        'fire': st(a, CH + CA + 'FMIN\n' + K('SIMFIRE', 2, 40, 1, 100) + K('FLAMEADJ', 2, None, 80) + 'END\n' + K('COMPRESS', 3, 50), 4) + st(b, CH + K('NUMTRIP', 0)
                   + K('FIXMORT', 2, 0, 1), 4),
        'nocal_out': st(a, CA + K('NOCALIB', 0)) + st(b, K('CALBSTAT', None, 2, 2) + K('GROWTH', 1, 10, 1, 10, 5)),
    }
    for n in names: CASES[f'{v}_{n}'] = allc[n]
cases('ie', 'close', 'open_out', 'reopen', 'switch', 'persist', 'bare', 'acts', 'auto_out')
cases('sn', 'jostnd_out', 'clear', 'fire', 'bare')
cases('bc', 'jostnd_out', 'clear', 'acts', 'nocal_out')
cases('on', 'jostnd_out', 'clear', 'nocal_out')
cases('ak', 'persist'); cases('nc', 'persist', 'nocal_out')
CASES['ie_dead'] = st('303115495489998', CA + CH + K('THINAUTO', 2, 0), 4)                        # dead trees only: DGDRIV is called twice; then FULSTK 0
SI = 'COMPUTE            0\nWHERE = SITE\nEND\nIF\nSITE GT 50\nTHEN\n' + K('THINBBA', 0, 60) + 'ENDIF\n'
SG = 'SPGROUP   PINES\nLP PP\n'
CASES['kt_dead'] = st('3021216010690', CA, 3).replace('SELECT * FROM FVS_TREEINIT_COND', 'SELECT STAND_CN, PLOT_ID, TREE_ID, TREE_COUNT, 8 AS HISTORY,\nSPECIES, DIAMETER, HT, CRRATIO FROM FVS_TREEINIT_COND')   # dead trees only: no site species before the calibration
CASES['kt_site_out'] = (st('196396140020004', CA + K('SITECODE', 0, 90) + SI, 3) + st('3021216010690', CA + K('SITECODE', 0, 90.6) + SI + K('SETSITE', 2, None, None, 0, 80), 4)
                        + bare('BARE', CA + SG + SI + K('SETSITE', 2, None, None, 'PINES', 70) + 'ESTAB\n' + K('PLANT', 1, 2, 300) + 'END\n', 4)
                        + bare('BARE2', CA + SG + SI + K('SETSITE', 1, None, None, 'PINES', 70) + 'ESTAB\n' + K('PLANT', 2, 2, 300) + 'END\n', 4))   # MBACAL's site species
# a site index between two whole numbers (metres): the line of the stand has the nearest one (canada/{bc,on}/dgdriv.f)
CASES['bc_site'] = st('YSM029-266', K('SITECODE', 'PL', 19.7, 1) + K('CALBSTAT'), 2); CASES['on_site'] = st('21769405010661', K('SITECODE', 'BF', 17.9) + K('CALBSTAT'), 2)
CASES['bc_nocalms_out'] = st('YSM029-266', CA + CH + K('NOCALIB', 0), 4)                          # measured growth under NOCALIB (dgdriv.f statement 180)
CASES['ie_year0_out'] = ''.join(st(x, CH + CA + 'COMPUTE            0\nXB = BBA\nEND\nFMIN\n' + y + 'END\n').replace('SELECT * FROM FVS_STANDINIT_COND',
    'SELECT STAND_CN,LATITUDE,LONGITUDE,REGION,FOREST,ELEVFT,ASPECT,SLOPE,BASAL_AREA_FACTOR,INV_PLOT_SIZE,BRK_DBH,NUM_PLOTS,SAM_WT\nFROM FVS_STANDINIT_COND')
    for x, y in ((A['ie'][0], K('SIMFIRE', 1, 15)), (A['ie'][1], K('PILEBURN', 1)), (A['ie'][2], 'END\n' + K('THINDBH', 1, 0, 999, 0.9) + 'FMIN\n')))   # no inventory year: the run starts in year 0 (a fire in a later cycle stops FVS there)

T = K('THINBBA', 1, 60); H = 'ECHOSUM\n'; E = lambda *x: 'ESTAB\n' + K('OUTPUT', *x) + 'END\n'; TL = K('TREELIST', 0); a, b, c = A['ie'][:3]
W = lambda u: K('CHEAPO', u) + K('CALBSTAT', u)
UNIT = {'2': st(a, W(2) + T, 2) + st(b, K('CHEAPO', 2), 2),
    '3a': st(a, K('CALBSTAT', 3) + T + TL, 2) + st(b, K('CHEAPO', 3) + TL, 2), '3b': st(a, K('CHEAPO', 3) + T + TL, 1) + st(b, K('CHEAPO', 3) + K('TREELIST', 2), 2),
    '4a': st(a, W(4) + H, 2) + st(b, K('CHEAPO', 4) + H, 2), '4b': st(a, H, 1) + st(b, W(4), 1) + st(c, H + K('CHEAPO', 4), 1),
    '4c': st(a, K('ECHOSUM', 40), 1) + st(b, O(41, 'my.txt') + K('ECHOSUM', 41) + K('CHEAPO', 41), 1) + st(c, H + K('CHEAPO', 13), 1),
    '17_out': st(a, K('CALBSTAT', 17) + T, 2) + st(b, W(17), 2) + st(c, K('CHEAPO', 17), 2), '17b_out': st(a, K('CHEAPO', 17) + T + E(0), 2) + st(b, '', 2),
    '17c': st(a, K('CHEAPO', 17) + T + E(0), 2) + st(b, K('CHEAPO', 17) + E(0), 2), '17d_out': st(a, O(17, 'q.txt') + K('CHEAPO', 17), 2) + st(b, K('CHEAPO', 40) + E(1, 40), 2)}
for n, k in UNIT.items(): CASES[f'ie_unit{n}'] = k
for v in ('sn', 'bc', 'ak'):
    a, b, c = A[v][:3]; CASES[f'{v}_unit17_out'] = st(a, K('CALBSTAT', 17) + T, 2) + st(b, W(17), 2) + st(c, K('CHEAPO', 17), 2)
TRE = 'ie_unit2t_out'                                                                                     # TREEDATA after the text on unit 2: at the end of the file, no trees
CASES[TRE] = st(A['ie'][0], K('CHEAPO', 2) + T, 2) + 'STDIDENT\nB\nINVYEAR       1990.0\nTREEDATA\n' + K('NUMCYCLE', 2) + 'PROCESS\n'

for f in os.listdir(here):
    if f.endswith(('.key.in', '.txt.gz')) and not sys.argv[2:]: os.remove(f'{here}/{f}')
for c, key in CASES.items():
    if sys.argv[2:] and c not in sys.argv[2:]: continue
    v = c.split('_')[0]; key += 'STOP\n'; open(f'{here}/{c}.key.in', 'w').write(key)
    with tempfile.TemporaryDirectory() as td:
        shutil.copyfile(f'{tiered}/{v}/stands.db', td + '/stands.db'); open(f'{td}/s.key', 'w').write(key)
        if c.endswith('_cal'): measured(v, td + '/stands.db')
        exe = LIVE if c in ('ie_unit2', TRE) else odir           # the reference refuses unit 2, FVS and FVSjl write fort.2
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {exe}/FVS{v}_up --keywordfile=s.key', shell=True, cwd=td, capture_output=True)
        assert r.returncode in (0, 10, 20), (c, r.returncode, r.stderr[-400:])
        fs = [f for f in sorted(os.listdir(td)) if not (f.endswith('.db') or f in SKIP or (f == 's_RegenRpt.txt' and os.path.getsize(td + '/' + f) == 0) or (f == 's.out' and not c.endswith('_out')))]
        txt = ''.join(f'==== {f}\n' + mask(open(f'{td}/{f}', encoding='latin1').read()) for f in fs)
        with open(f'{here}/{c}.txt.gz', 'wb') as o, gzip.GzipFile(filename='', fileobj=o, mode='wb', mtime=0) as g: g.write(txt.encode('latin1'))
        print(c, 'rc', r.returncode, len(txt.split('\n')), 'lines', fs)
