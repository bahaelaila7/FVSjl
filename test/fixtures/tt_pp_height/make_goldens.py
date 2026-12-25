#!/usr/bin/env python3
"""Regenerate the goldens of TT ponderosa pine that loses height under dense stands (tt/regent.f:753, docs/FVS_SOURCE_BUGS.md).
    python3 make_goldens.py <stock FVStt_up> <guarded FVStt_up>      (ONLY=<case,...>: just those, printed, not stored)
The guarded build is the stock source plus docs/patches/livecrash_tt_pp_negative_height.patch. Every case runs on both builds. Where
stock finishes the two must agree and the golden is stock's; where stock stops (SIGFPE, 136, cwcalc.f:1767, from CWIDTH or for a new record from ESTAB) it is the guarded build's.
Writes <case>.key.in (@OUT@ = output database), <case>.tre and tables.sha256: `<case> stock <exit code>`, `<case> rc <code>` of the
build the golden is from, and `<case> <table> <sha256>` for each FVS_* table except FVS_Cases (rows in rowid order, every column but
CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N', '|'-joined, '\\n'-ended)."""
import hashlib, math, os, shutil, sqlite3, struct, subprocess, sys, tempfile
STOCK, GUARDED = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
def kw(n, *f): return (n.ljust(10) + ''.join(str(x).rjust(10) for x in f)).rstrip() + '\n'
FMT = 'TREEFMT\n(I4,I4,F6.0,I1,A3,F5.1,F5.1,F5.1,F5.1,F5.1,I2,6I2,I1,I1,\n5I4,F4.0)\n'
DBOUT = 'DATABASE\nSUMMARY            2\nREGREPTS\nTREELIDB           2\nEND\n'
CASES = {}
def rec(plot, tree, tpa, ith, sp, d, h, cr, imc=1):
    return f'{plot:4d}{tree:4d}{tpa:6.1f}{ith:1d}{sp:<3s}{str(d):>5s}{"":5s}{str(h):>5s}{"":10s}{str(cr):>2s}{"":12s}{imc:1d}'.rstrip() + '\n'
def key(design, body, ncyc=4, estab='', reg=''):
    return ('STDIDENT\nTTPP\nDATABASE\nDSNout\n@OUT@\nEND\n' + kw('STDINFO', 405, 260, 60, 200, 35, 45) + kw('INVYEAR', 2000) + design +
            kw('NUMCYCLE', ncyc) + body + FMT + 'TREEDATA\n' + kw('TREELIST', 0) + ('ESTAB\n' + estab + 'END\n' if estab else '') + DBOUT + 'PROCESS\nSTOP\n')
def stand(c, ba, pp, body='', **k):
    """one fully stocked 1-acre plot: 15-in spruce and fir of basal area ba (crown class 4) and small PP (tpa, dbh, ht, crown class)"""
    n = ba / (math.pi * 225 / 576) / 2
    t = [(n, 'ES', 15.0, '', 4), (n, 'AF', 15.0, '', 4)] + [(p, 'PP', d, h, cr) for p, d, h, cr in pp]
    CASES[c] = (key(kw('DESIGN', 0, 1, 999, 1), body, **k), ''.join(rec(1, i, p, 1, sp, d, h, cr) for i, (p, sp, d, h, cr) in enumerate(t, 1)) + '-999\n')
SEED = [(100, 0.1, 1.0, 2), (50, 0.1, 2.0, 2)]
SMALL = SEED + [(20, 2.9, 1.5, 1), (20, 3.0, 1.2, 1), (20, 4.0, 1.2, 2), (20, 1.5, 9.0, 1)]
CWEQN = kw('CWEQN', 'PP', 5) + ''.join(f'{x:10.3f}' for x in (1, 1, 0, 0, 1, 1, 0, 0)) + '\n'
FIX = lambda f, *yr: ''.join(kw('FIXHTG', y, 'PP', f) for y in yr)
PLANT = lambda *yr: ''.join(kw('PLANT', y, 'PP', 300) for y in yr)
YRS = (2000, 2010, 2020, 2030)
# --- heights fall but stay above zero, or no crown width is computed from them: stock finishes
stand('shrink', 330, SEED)
stand('grow', 250, SMALL)                                          # below 290 ft2/ac nothing shrinks
stand('cweqn', 500, SMALL, CWEQN)                                  # negative heights to the end
stand('cweqn_plant', 600, SEED, CWEQN, estab=PLANT(2000, 2004))
stand('fixhtg_small', 400, SEED, FIX(0.1, *YRS))                   # REGENT's height is negative, UPDATE's is not
# --- a height of zero or less: stock stops
stand('dense', 400, SEED)                                          # an ordinary spruce-fir stand with natural PP seedlings
stand('dense_small', 600, SMALL, ncyc=5)
stand('fixhtg_large', 330, SEED, FIX(2.0, *YRS))                   # REGENT's height is positive, UPDATE's is not
stand('timeint', 340, SEED, kw('TIMEINT', 0, 20))                  # 20-year cycles: SCALE = 4
stand('plant', 600, [], estab=PLANT(2000))                         # falls in the cycles after planting
CYC30 = kw('TIMEINT', 0, 30)                                       # SCALE = 5 in the planting cycle (ESGENT)
stand('plant_born', 600, [], CYC30, estab=PLANT(2000, 2030))       # a birth height of zero or less
stand('plant_late', 600, [], CYC30 + FIX(0.0, 2030, 2060, 2090), estab=PLANT(2026, 2057))   # in a cycle's last 5 years HTIMLT = 0: no growth
stand('born_cweqn', 600, [], CWEQN + CYC30, estab=PLANT(2000, 2004))   # ESTAB calls CWCALC with a CWEQN too
stand('plant_fixhtg', 600, SEED, FIX(0.0, *YRS), estab=PLANT(2000, 2014))
def nonstk(per=4):
    """the stand of the first report: DESIGN counts 8 of 9 plots nonstockable, so its basal area reads 1260"""
    s, t, SP = '', 0, ('DF', 'LP', 'ES', 'AF', 'PP')
    for p in range(1, 10):
        if p < 9: t += 1; s += rec(p, t, 0, 0, '', '', '', '', 8)
        for k in range(per):
            t += 1; s += rec(p, t, 1, 1, SP[(p + k) % 5], round(2.0 + ((p * 7 + k * 5) % 11) * 1.5, 1), '', '')
        t += 1; s += rec(p, t, 2, 1, SP[p % 5], 0.1, 2.0, '')
    return s + '-999\n'
CASES['nonstk'] = (key(kw('DESIGN', 40, 300, 5, 9, 8), kw('THINBTA', 2010, 60), ncyc=5), nonstk())

def field(x):
    if x is None: return 'N'
    return struct.pack('>d', x).hex() if isinstance(x, float) else str(x)
def tables(db):
    c = sqlite3.connect(db); out = {}
    for (t,) in c.execute("select name from sqlite_master where type='table' and name like 'FVS_%' and name<>'FVS_Cases' order by name").fetchall():
        cols = [r[1] for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID']; h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from {t} order by rowid"): h.update(('|'.join(map(field, row)) + '\n').encode())
        out[t] = h.hexdigest()
    c.close(); return out
def run(exe, case):
    td = tempfile.mkdtemp(dir=os.environ.get('KEEP')); k, tre = CASES[case]
    open(os.path.join(td, f'{case}.tre'), 'w').write(tre); open(os.path.join(td, f'{case}.key'), 'w').write(k.replace('@OUT@', 'out.db'))
    rc = subprocess.run(f'ulimit -c 0; timeout 120 {os.path.abspath(exe)} --keywordfile={case}.key', shell=True, cwd=td, stdin=subprocess.DEVNULL,
                        stdout=subprocess.DEVNULL, stderr=open(os.path.join(td, 'err'), 'w')).returncode
    err = open(os.path.join(td, 'err')).read(); t = tables(os.path.join(td, 'out.db'))
    if os.environ.get('KEEP'): print(case, os.path.basename(os.path.dirname(exe)), td)
    else: shutil.rmtree(td)
    return rc, t, err
lines, only = [], os.environ.get('ONLY')
for case in sorted(CASES):
    if only and case not in only.split(','): continue
    (rs, ts, err), (rg, tg, _) = run(STOCK, case), run(GUARDED, case)
    if rs == 136: assert 'cwcalc.f:1767' in err, (case, err)
    else: assert (rs, ts) == (rg, tg), f'{case}: the guard changes a run that stock finishes'
    assert rg in (0, 10), (case, rg)
    lines += [f'{case} stock {rs}', f'{case} rc {rg}'] + [f'{case} {t} {h}' for t, h in tg.items()]
    if not only:
        open(os.path.join(here, f'{case}.key.in'), 'w').write(CASES[case][0]); open(os.path.join(here, f'{case}.tre'), 'w').write(CASES[case][1])
if not only: open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
