#!/usr/bin/env python3
"""The keyword cards of BC and ON whose units FVS got wrong and FVSjl corrects (docs/FVS_SOURCE_BUGS.md), and their goldens from the repaired reference
(test/harness/sweep/reference/README.md), never from FVSjl.
    python3 make_goldens.py <folder with the programs FVS<v>> [<folder with the unrepaired programs>]
Writes cases_<v>.txt: for each case `@@CASE <group>/<name>`, its cards, `@@ROWS` and the rows of its tables (all columns but CaseID, REAL as float.hex) and of its report.
All cases of a group are the same plan in other words (the card, PARMS( ), a sibling card with the same effect) and must give the same tables; a name with `!` must not.
Writes stop_<case>.fvs.gz, too: the restart file the repaired reference leaves the year before a THINQFA; the run that goes on from it must end as the straight run.
With the second folder it prints the cases whose tables or report the unrepaired programs give differently."""
import gzip, os, re, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
def card(k, *a): return k.ljust(10) + ''.join(('' if x is None else str(x)).rjust(10) for x in a)
def parms(k, y, *a):
    l = k.ljust(10) + str(y).rjust(10) + 'PARMS(' + ','.join(map(str, a)) + ')'; return l if len(l) <= 80 else l[:l.rindex(',', 0, 76) + 1] + ' &\n' + l[l.rindex(',', 0, 76) + 1:]
def block(k, *c): return '\n'.join([k, *c, 'END'])
FM = lambda *c: block('FMIN', *c); COMP = block(card('COMPUTE', 0), 'XTPH = ATPA', 'XBA = ABA')
STAND = {'bc': ('YSM029-271', 2018), 'on': ('21769405010661', 1987)}
TAKES = {'bc': (16.47, 9.07, 38.09, 10), 'on': (193.11, 24.33, 207.42, 190)}        # what THINABA leaving 12 m2/ha takes: merchantable volume, basal area, total volume; a merchantable volume that the stand passes on the way
C = {}                                                              # (variant, group, name) => (stand, cards, cycles)
def add(v, g, n, *c, s=None, cyc=3): C[v, g, n] = (s or STAND[v][0], '\n'.join(c), cyc)
def both(v, g, k, a, w=lambda x: (x,), m=(), **o):                  # the card and PARMS( ); `w` puts the cards around them, `m`: more parameters for PARMS( )
    add(v, g, 'card', COMP, *w(card(k, *a)), **o); add(v, g, 'parms', COMP, *w(parms(k, *a, *m)), **o)
for v, (s, y0) in STAND.items():
    y = y0 + 10; f = y0 + 10; fire = card('SIMFIRE', f, 20, 3, 25, 1, 100, 1); add(v, 'plain', 'card', COMP)
    # thinning by height, by point; the target of THINPT is in trees or basal area by SETPTHIN
    both(v, 'thinht', 'THINHT', (y, 8, 14, 1, 0, 0, 0)); add(v, 'thinht', 'thinata', COMP, card('THINATA', y, 0, 1, 0, 999, 8, 14)); both(v, 'thinht_trees', 'THINHT', (y, 8, 14, 1, 0, 300, 0)); both(v, 'thinht_ba', 'THINHT', (y, 8, 14, 1, 0, 0, 4))
    for g, k, t, sib in (('thinpt_trees', 1, 600, 'THINBTA'), ('thinpt_ba', 2, 9, 'THINBBA')):
        both(v, g, 'THINPT', (y, t, 1, 0, 0, 999, 1), lambda x, k=k, y=y: (card('SETPTHIN', y, 0, k), x))
        add(v, g, sib.lower(), COMP, card(sib, y, t, 1, 0, 999))
    for g, k, a in (('thinsdi', 'THINSDI', (y, 200, 1, 0, 5, 60, 1)), ('thincc', 'THINCC', (y, 30, 1, 0, 5, 60, 1)), ('thinrden', 'THINRDEN', (y, 4, 1, 0, 5, 60, 1))): both(v, g, k, a)
    for g, t, i in (('thinqfa_ba', 8, 0), ('thinqfa_trees', 250, 1)):
        a = (y, 9.7, 40.3, 0, 1.4, 5, t); add(v, g, 'card', COMP, card('THINQFA', *a), str(i)); add(v, g, 'parms', COMP, parms('THINQFA', *a, i))
    # SETSITE beside the cards BAMAX, SDIMAX and SITECODE of the whole run
    both(v, 'setsite_bamax', 'SETSITE', (y0, 0, 18, 0, 0, 0, 0)); add(v, 'setsite_bamax', 'bamax', COMP, card('BAMAX', 18))
    both(v, 'setsite_sdi', 'SETSITE', (y0, 0, 0, 0, 0, 0, 600)); v == 'bc' and add(v, 'setsite_sdi', 'sdimax', COMP, card('SDIMAX', 0, 600))      # ON: the calibration knows the card already
    if v == 'on': both(v, 'setsite_site', 'SETSITE', (y0, 0, 0, 0, 12, 0, 0)); both(v, 'setsite_percent', 'SETSITE', (y0, 0, 0, 0, 25, 1, 0))      # BC: the site index has no effect on these trees
    # fire: the default surface to volume ratios per metre, the multiplier with its limits, the temperature, a fuel model
    add(v, 'firecalc', 'blank', COMP, FM(card('FIRECALC', f, 2, 2), fire)); both(v, 'firecalc', 'FIRECALC', (f, 2, 2, 6561.68, 5905.512, 4921.26, 1.6018, 12.0139, 18607), lambda x: (FM(x, fire),))
    both(v, 'fmortmlt', 'FMORTMLT', (f, 0.5, 0, 0, 999), lambda x: (FM(x, fire),)); both(v, 'fmortmlt_class', 'FMORTMLT', (f, 0.3, 0, 10, 60), lambda x: (FM(x, fire),))
    for t in (-10, 25): both(v, f'simfire_{t}'.replace('-', 'm'), 'SIMFIRE', (f, 20, 3, t, 1, 100, 1), lambda x: (FM(x),))
    V = (10, 6000, 400, 120, 5000, 0.7, 0.5, 1.2, 0.4, 0.3, 0.25, 4900, 0.1); m10 = card('FUELMODL', f, 10, 1.0) + '\n'
    add(v, 'defulmod', 'card', COMP, FM(m10, card('DEFULMOD', f, *V[:6]), ''.join(str(x).rjust(10) for x in V[6:]), fire))
    add(v, 'defulmod', 'parms', COMP, FM(m10, 'DEFULMOD'.ljust(10) + str(f).rjust(10) + 'PARMS(' + ','.join(map(str, V[:6])) + ', &\n' + ','.join(map(str, V[6:])) + ')', fire))
    # MINHARV (merchantable, board, basal area, total): 10 % below what the thinning takes as without the card, 10 % above as without the thinning; the volumes and MAI of the Event Monitor
    cut = card('THINABA', y, 12); VOL = COMP[:-3] + '\n'.join(f'X{q} = {q}' for q in ('BMCUFT', 'AMCUFT', 'RMCUFT', 'BTCUFT', 'RTCUFT', 'BBDFT', 'MAI')) + '\nEND'
    for n, i, took in zip(('merch', 'ba', 'total'), (0, 2, 3), TAKES[v]):
        for g, f_ in (('met', 0.9), ('above', 1.1)):
            a = [0] * 4; a[i] = round(took * f_, 1); both(v, f'minharv_{n}_{g}', 'MINHARV', (y, *a), lambda x: (cut, x)); add(v, f'minharv_{n}_{g}', 'plan', COMP, *([cut] if g == 'met' else []))
    add(v, 'volume', 'card', VOL, cut); add(v, 'volume_if', 'card', VOL, 'IF', f'BMCUFT GT {TAKES[v][3]}', 'THEN', card('THINBBA', 0, 8), 'ENDIF')
    both(v, 'mcdefect', 'MCDEFECT', (y0, 0, 0.5, 0.5, 0.5, 0.5, 0.5))
T = f'{HERE}/../tiered/bc/'
def of(k): t = open(T + k).read().replace('\r', ''); return t[t.index('NUMCYCLE') + 20:].split('DATABASE')[0].strip('\n')
clim = of('Fir.20_climate.key'); rd = of('YSM029-246_rootdis.key')
for n, x in (('card', card('AUTOESTB', 2030, 50, 900, 2)), ('parms', parms('AUTOESTB', 2030, 50, 900, 2))): add('bc', 'autoestb', n, COMP + '\n' + card('THINBTA', 2030, 100), re.sub(r'(?i)\nEND$', '\nCLIMREPT\n' + x + '\nEND', clim), s='Fir.20')
B = 'YSM029-246'; y = 2028; RD = lambda *c: re.sub(r'(?i)\nEND$', ''.join('\n' + x for x in c) + '\nEND', rd)
add('bc', 'windthr', 'card', COMP, RD(card('WINDTHR', y, 0.3, 25)), s=B); add('bc', 'windthr_none', 'card', COMP, RD(card('WINDTHR', y, 0.3, 50)), s=B)        # trees fall up to 30 per ha; the model takes no PARMS( )
for g, a in (('dnscalc', 500), ('dnscalc_none', 600)):                 # an outbreak from an SDI of 500 on: the exponent -1.605 is the default
    for n, d in (('blank', ()), ('card', (-1.605,))): add('bc', g, n, COMP, RD(card('DNSCALC', 1, 0, 0, *d), card('BBTYPE1', y, 'PL', 10, a, 0.88, 1)), s=B)
both('bc', 'thinmist', 'THINMIST', (2028, 0, 10, 30, 1), lambda x: (block('MISTOE', card('MISTPINF', 2018, 0, 1.0, 3)), x))

HEAD = "NOSCREEN\nSTDIDENT\n{s}\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nEND\n"
TAIL = 'ECHOSUM\nDATABASE\nSUMMARY\nCOMPUTDB\nBURNREDB\nMORTREDB\nCLIMREDB\nEND\nPROCESS\nSTOP\n'
def key(s, cards, cyc): return HEAD.format(s=s) + card('NUMCYCLE', cyc) + '\n' + cards + '\n' + TAIL
def run(prog, v, k, *opt, files={}):
    d = tempfile.mkdtemp(); open(d + '/s.key', 'w').write(k); open(d + '/stands.db', 'wb').write(open(f'{HERE}/../tiered/{v}/stands.db', 'rb').read())
    for n, b in files.items(): open(f'{d}/{n}', 'wb').write(b)
    r = subprocess.run(['bash', '-c', 'ulimit -c 0; ulimit -f 400000; exec timeout 100 "$@"', 'x', f'{prog}/FVS{v}', *(opt or ['--keywordfile=s.key'])], cwd=d, stdin=subprocess.DEVNULL, capture_output=True).returncode
    assert r in (0, 10, 20, 30), (prog, v, r); return d
def cell(x): return 'N' if x is None else x.hex() if isinstance(x, float) else str(x)
def near(a, b):
    """Two rows equal but for the last digits: PARMS( ) divides by the inverse constant (km/h: 0.62137 and 1/1.609, two parts in 10,000), THINATA takes the trees in another order."""
    a, b = a.split('|'), b.split('|'); f = lambda x: float.fromhex(x) if '0x' in x else x
    return len(a) == len(b) and all(x == y or ('0x' in x and '0x' in y and abs(f(x) - f(y)) <= 1e-3 * abs(f(x))) or (i > 8 and x.isdigit() and y.isdigit() and abs(int(x) - int(y)) == 1) for i, (x, y) in enumerate(zip(a, b)))      # a volume without decimals may round the other way
def tables(d):
    b = sqlite3.connect(d + '/out.db'); out = []
    for (t,) in b.execute("select name from sqlite_master where type='table' and name not in ('FVS_Cases', 'FVS_Error', 'FVS_InvReference', 'sqlite_sequence') order by name").fetchall():
        cols = ','.join(f'"{r[1]}"' for r in b.execute(f'pragma table_info({t})') if r[1] != 'CaseID'); out += ['|'.join([t, *map(cell, r)]) for r in b.execute(f'select {cols} from {t} order by rowid')]
    return out
def report(d, k):
    """The echo of the cards and their lines in the list of activities, as printed (blanks at the end cut)."""
    names = [l.split()[0] for l in k.split('\n') if l[:1].isalpha() and l.split()[0] in KW]; L = [l.rstrip() for l in open(d + '/s.out', encoding='latin-1').read().split('\n')]; out = []
    for i, l in enumerate(L):
        w = l.split()
        if l[:1] != ' ' and w and w[0] in names:                    # the card and what follows it up to the next blank line
            while i < len(L) and L[i].strip(): out.append('out|' + L[i]); i += 1
        elif re.match(r'\d{4}   \S\S( +-?[\d.]+){9}$', l): out.append('out|' + l)             # the climate report: per hectare
        elif len(w) > 1 and w[1] in names and w[0] in ('BASE', 'FIRE', 'CLIM', 'RDIS', 'RROT'): out.append('out|' + l)
    return out
KW = set('THINHT THINPT THINSDI THINCC THINRDEN THINQFA SETSITE FIRECALC FMORTMLT SIMFIRE DEFULMOD MCDEFECT AUTOESTB WINDTHR DNSCALC THINMIST MINHARV'.split())
if __name__ == '__main__':
    ref = sys.argv[1]; old = sys.argv[2] if len(sys.argv) > 2 else None; R = {}
    for v in STAND:
        out = []
        for (w, g, n), (s, c, cyc) in C.items():
            if w != v: continue
            k = key(s, c, cyc); d = run(ref, v, k); t = tables(d); p = report(d, c); R[v, g, n] = t; out += [f'@@CASE {g}/{n}', *k.rstrip('\n').split('\n'), '@@ROWS', *t, *p]
            if old: e = run(old, v, k); print(v, f'{g}/{n:8}', 'tables', 'differ' if tables(e) != t else '=', 'report', 'differs' if report(e, c) != p else '=', flush=True)
        open(f'{HERE}/cases_{v}.txt', 'w', encoding='latin-1').write('\n'.join(out) + '\n')
        for g in dict.fromkeys(g for (w, g, _) in C if w == v):
            q = [R[v, g, n] for (w, h, n) in C if (w, h) == (v, g)]
            for x in q[1:]: assert len(x) == len(q[0]) and all(near(a, b) for a, b in zip(x, q[0])), (v, g)
            if g != 'plain' and not g.endswith(('_none', '_above')) and q[0] == R[v, 'plain', 'card'] : print(v, g, 'WITHOUT EFFECT')
        for g, i, t in (('ba', 0, 8), ('trees', 1, 250), ('sdi', 2, 100 if v == 'bc' else 60)):       # the restart file of the year before a THINQFA, and the tables of FVS going on from it
            s0, y0 = STAND[v]; k = key(s0, COMP + '\n' + card('THINQFA', y0 + 20, 9.7, 40.3, 0, 1.4, 5, t) + f'\n{i}', 4); a = run(ref, v, k, '--keywordfile=s.key', f'--stoppoint=1,{y0 + 10},st.fvs'); f = open(a + '/st.fvs', 'rb').read()
            t = tables(run(ref, v, k, '--restart=st.fvs', files={'st.fvs': f, 'out.db': open(a + '/out.db', 'rb').read()})); u = tables(run(ref, v, k)); print(v, 'restart', g, 'as the straight run' if t == u else 'the straight run differs', len(t), 'rows')
            with open(f'{HERE}/stop_{g}_{v}.fvs.gz', 'wb') as o, gzip.GzipFile(fileobj=o, mode='wb', mtime=0, filename='') as z: z.write(f)
            open(f'{HERE}/stop_{g}_{v}.txt', 'w').write('\n'.join(t) + '\n')
