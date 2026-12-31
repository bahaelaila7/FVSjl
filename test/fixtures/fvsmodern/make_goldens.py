#!/usr/bin/env python3
"""Cases found while going through the issues and PRs of advanced-forestry-systems/fvs-modern (test/unit/test_fvsmodern.jl).

    ORACLES=/workspace/.fvsup/oracles PATCHED=<dir with FVS<v>> python3 -I make_goldens.py [case ...]

Writes <case>.key/.tre and the golden <case>.sum (and <case>.csv from the output database). Every case runs on the live
oracle FVS<v>_up. The cases in CRASH stop there with SIGFPE (asserted: exit 136), so their golden comes from
PATCHED/FVS<v>: the same source with docs/patches/livecrash_htdbh_inverse_west.patch and livecrash_smhtgf_effage.patch.
The case in NOTRAP stops on the stock build's trap for a denormal operand (ak/regent.f:420, the garbage in DGSM); its golden is
the live oracle's with the traps off: NOTRAP_SO=<library with an empty _gfortran_set_fpe>, preloaded.
The cases in TABLE_END finish on the live oracle, but r6vol1.f reads past its table and the board feet are `******`; their golden
comes from PATCHED/FVS<v> with docs/patches/livecrash_r6vol1_table_end.patch as well.
The goldens are those of PATCHED, the second reference of the final sweep (docs/testing/FINAL_SWEEP.md): some cases of AK, CA, NC, OP and PN reach
faults that FVSjl has corrected since 0.4.3 (docs/FVS_SOURCE_BUGS.md); in all others it gives the same as the live oracle.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
unapplied_cwcalc_knobcone, livecrash_htdbh_inverse_west, unapplied_regent_dgsm, unapplied_spctrn_jspin_zero."""
import os, random, shutil, sqlite3, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ORACLES = os.environ.get('ORACLES', '/workspace/.fvsup/oracles')
PATCHED = os.environ.get('PATCHED', '')
NOTRAP_SO = os.environ.get('NOTRAP_SO', '/workspace/.fvsup/tmp/notrap/notrap.so')
FMT = '(I4,T1,I4,F6.0,I1,A3,F5.1,F5.1,F6.0,F3.0,F5.1,I2,\n6I2,I1,I1,5I2,F3.0)'

def std(forest, hab, age=60):
    return f'STDINFO   {forest:>10}{hab:>10}{age:>10}     315.0      30.0      20.0\n'

SITE = dict(bm=std('614.0', '32.0'), ca=std('610.0', '46.0'), oc=std('711.0', '46.0'), ec=std('606.0', '114.0'), nc=std('505.0', '0.0', 20),
            so=std('601.0', '49.0'), ws=std('511.0', '0.0'), on='', tt=std('405.0', '0.0'), ut=std('407.0', '0.0'),
            op=std('612.0', '40.0'), op7=std('708.0', '40.0'), pn=std('612.0', '40.0'), wc=std('606.0', '52.0'), ak=std('1005.0', '0.0'))

def key(name, site, ncyc=3, extra=''):
    return (f'TREEFMT\n{FMT}\nSTDIDENT\n{name}\nINVYEAR         2000\n{site}'
            'DESIGN          0.0       1.0     999.0       1.0       0.0       1.0\n'
            f'NUMCYCLE  {ncyc:10d}\nNOAUTOES\nECHOSUM\n{extra}TREEDATA\nPROCESS\nSTOP\n')

def tre(rows):
    """rows of (species, dbh, height, top-kill height, trees per acre[, history code])"""
    out = ''
    for i, (s, d, h, k, p, *c) in enumerate(rows, 1):
        hh = f'{h:6.1f}' if h else ' ' * 6
        kk = f'{k:3d}' if k else '   '
        out += f'{i:4d}{p:6.0f}{c[0] if c else 1}{s:<3s}{d:5.1f}     {hh}{kk}     {5:2d}\n\n'
    return out

def tall(sp, h, d=2.5):
    return [(sp, d, h, 0, 100)] * 4

DB = 'DATABASE\nDSNOUT\nOUT.db\nSUMMARY            2\n%sEND\n'
FFE = ('FMIN\nFUELOUT\nPOTFIRE\nSIMFIRE         2010       8.0       1.0      70.0\nEND\n')
CRASH, CASES = set(), {}
NOTRAP = {'ak_stout21'}
TABLE_END = {'ca_CP'}

def case(name, var, k, rows, crash=False, sql=None):
    CASES[name] = (var, k, rows, sql)
    if crash: CRASH.add(name)

# 1. {v}/htdbh.f (ci/tt/ut: regent.f) height -> diameter inverse, tree at the species' asymptote: ALOG(<=0)
for v, sp, h in (('bm', 'DF', 223.0), ('ca', 'BO', 123.7), ('oc', 'BO', 123.7), ('ec', 'OH', 38.3), ('nc', 'MA', 164.2),
                 ('nc', 'BO', 52.2), ('so', 'WA', 137.3), ('ws', 'WB', 102.7), ('on', 'RN', 270.0)):
    case(f'{v}_{sp}', v, key(f'{v}{sp}', SITE[v]), tall(sp, h), crash=True)
for v in ('tt', 'ut'):
    case(f'{v}_BI', v, key(f'{v}BI', SITE[v]), tall('BI', 300.0, 2.0), crash=True)
# 2. {bm,ec,so}/smhtgf.f effective age of a tree above its site curve: ALOG(<=0)
case('bm_WP', 'bm', key('bmWP', SITE['bm']), tall('WP', 300.0, 2.0), crash=True)
case('ec_WP', 'ec', key('ecWP', SITE['ec']), tall('WP', 258.0), crash=True)
case('so_WP', 'so', key('soWP', SITE['so']), tall('WP', 137.3), crash=True)
case('so_RC', 'so', key('soRC', SITE['so']), tall('RC', 300.0, 2.0), crash=True)
# 3. nc/regent.f:290-305, ak/regent.f:414-430: DGSM keeps the previous tree's value when DK or DKK is negative. Stands of stout
#    trees, so that the calibrated Wykoff curve (NOHTDREG) levels off below the height of some thin ones
def stout(seed, sps):
    r, rows = random.Random(seed), []
    for s, m in zip(sps, (5.2, 5.0, 4.6, 4.0)):
        rows += [(s, r.choice((1.0, 1.5, 2.0, 2.6)), r.choice((12, 20, 30, 40, 48, 55)), 0, 60) for _ in range(r.randint(2, 6))]
        rows += [(s, d, round(4.5 + (12 + m) * (1 - 2.718 ** (-d / 6.)) * r.uniform(.9, 1.1) * 1.6), 0, 15) for d in r.sample(range(8, 30), 8)]
    return rows
WYK = 'NOHTDREG           0         1.\n'
#    In 30 and 38 REGENT gives a tree over 1,000 in of growth: dgbnd.f holds it at the default DBH cap, 999 in, and morts.f kills it
for v, seed, sps in (*(('nc', x, ('DF', 'WF', 'PP', 'IC')) for x in (0, 16, 30, 38)), ('ak', 21, ('SS', 'WH', 'RC', 'YC'))):
    case(f'{v}_stout{seed}', v, key(f'{v}stout', SITE[v], 4, WYK), stout(seed, sps))
# 4. red alder on the Siuslaw (612) in OP: NVBM240351 is an NSVB equation (voleqdef.f:940), with and without top kill
case('op_RA', 'op', key('opRA', SITE['op'], 4, 'THINBTA         2010      150.\n'),
     [('RA', 6.2, 48, 0, 30), ('RA', 9.8, 66, 0, 25), ('RA', 14.6, 84, 0, 12), ('RA', 19.0, 95, 60, 6), ('RA', 11.5, 70, 45, 8),
      ('RA', 3.1, 25, 0, 60), ('RA', 8.0, 0, 0, 15), ('DF', 12.0, 80, 0, 30), ('DF', 18.5, 105, 0, 12), ('WH', 7.0, 45, 0, 25)])
#    ... and with a board-foot stump and top of its own: a second NATCRS call with STUMP = BFSTMP (fvsvol.f:371)
for v in ('op', 'pn'):
    case(f'{v}_RAbf', v, key(f'{v}RAbf', SITE[v], 4, 'BFVOLUME                    RA      14.0       9.0       2.5\nTHINBTA         2010      150.\n'
         + DB % 'TREELIDB           2\nCUTLIDB            2\n' + 'TREELIST           0\nCUTLIST            0\n'), CASES['op_RA'][2],
         sql='SELECT Year, TreeIndex, DBH, Ht, TCuFt, MCuFt, BdFt, Ht2TDCF, Ht2TDBF FROM FVS_TreeList ORDER BY Year, TreeIndex')
# 5. fortyp.f:516-520: a stand of species without a forest type group is nonstocked, size and stocking class 5
case('on_CH', 'on', key('onCH', ''), tall('CH', 12.0, 2.0))
# 6. vie/spctrn.f:1354 JSPIN(0): the OP codes WA and PB have no OP species, and overwrite ITYPE
mix = lambda sp: [('DF', 12.0, 80, 0, 30), ('DF', 18.5, 105, 0, 12), ('WH', 7.0, 45, 0, 25), (sp, 9., 50, 0, 40), (sp, 14., 60, 0, 15), (sp, 20., 70, 0, 6)]
for sp in ('WA', '352', 'OT'):
    case(f'op_{sp}', 'op', key(f'op{sp}', SITE['op7'], 4, DB % 'FUELSOUT           2\nPOTFIRDB           2\n' + FFE), mix(sp),
         sql='SELECT Year, Surface_Litter, Surface_Duff, Surface_lt3, Surface_ge3, Surface_Herb, Surface_Shrub, Surface_Total FROM FVS_Fuels ORDER BY Year')
# 7. vie/cwcalc.f:1516 knobcone pine, `*` at the end of the line and at the start of the continuation: `**`
for v, sp in (('pn', 'KP'), ('ca', 'KP')):
    case(f'{v}_{sp}', v, key(f'{v}{sp}', SITE[v], 2, DB % 'TREELIDB           2\n' + 'TREELIST           0\n'),
         [(sp, .5, 6, 0, 50), (sp, 3., 20, 0, 50), (sp, 8., 40, 0, 30), (sp, 14., 60, 0, 20)],
         sql='SELECT Year, TreeId, CrWidth, DBH, Ht FROM FVS_TreeList ORDER BY Year, TreeId, DBH')
# 8. a tree that reaches the default DBH cap of 999 in dies (morts.f SIZCAP loop)
for v in ('ca', 'oc'):
    case(f'{v}_DG', v, key(f'{v}DG', SITE[v], 5), tall('DG', 300.0, 2.0))
# 9. `__`, the code of the unused species slots of PN and WC, is no species: spctrn.f makes it OT
for v in ('pn', 'wc'):
    case(f'{v}_unused', v, key(f'{v}unused', SITE[v], 5), tall('__', 300.0, 2.0))
# 10. r6vol1.f:110 a log of more than 126 in: IFTR(KD+6) past the end of IFTR(132)
case('ca_CP', 'ca', key('caCP', SITE['ca'], 5), tall('CP', 300.0, 2.0))
# 11. MORTMSB (msbmrt.f walks IND) on trees of the same DBH: CRATET's order in the first cycle, gradd.f:186's later
_r = random.Random(11)
case('nc_msbtie', 'nc', key('ncmsbtie', '', 3, DB % 'TREELIDB           2\n' + 'TREELIST           0\n'
     'MORTMSB          4.4      -4.0       1.0       1.0      12.0       1.0\n'),
     [(sp, _r.choice((4.0, 5.0)), _r.choice((25, 30, 35)), 0, 40) for _ in range(8) for sp in ('DF', 'WF', 'PP', 'IC')],
     sql='SELECT Year, TreeIndex, TPA, MortPA, DBH FROM FVS_TreeList ORDER BY Year, TreeIndex')
#     ... in ON, which always runs it (canada/on/morts.f), metric stand; REGENT raises the DBH of the
#     seedlings below 4.5 ft after the sort
case('on_msbtie', 'on', key('onmsbtie', '', 3, DB % 'TREELIDB           2\n' + 'TREELIST           0\n'
     'MORTMSB         10.0      -4.0       1.0       1.0      30.0       1.0\n'),
     [(sp, _r.choice((10.0, 12.5)), _r.choice((8, 9, 10)), 0, 100) for _ in range(8) for sp in ('PR', 'SW', 'PW', 'BF')] + [('BF', .3, h, 0, 30) for h in (.2, .4, .3, .2, .5)],
     sql='SELECT Year, TreeIndex, TPH, MortPH, DBH FROM FVS_TreeList_East_Metric ORDER BY Year, TreeIndex')
# 12. BM, trees of the same DBH in a stand with a dead tree: CRATET ends on another sort (bm/cratet.f:270), and the first cycle still
#     reads that order after fvs.f has purged the dead
case('bm_deadtie', 'bm', key('bmdeadtie', SITE['bm'], 3, DB % 'TREELIDB           2\n' + 'TREELIST           0\n'),
     [(sp, _r.choice((8.0, 11.7)), _r.choice((40, 48, 56)), 0, 25) for _ in range(6) for sp in ('PP', 'DF', 'GF', 'WL')] + [('DF', 11.7, 50, 0, 25, 6)],
     sql='SELECT Year, TreeIndex, TPA, MortPA, DBH, PctCr FROM FVS_TreeList ORDER BY Year, TreeIndex')

def run(exe, name, work, env=None):
    var, k, rows, sql = CASES[name]
    d = os.path.join(work, name); shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    open(f'{d}/{name}.key', 'w').write(k); open(f'{d}/{name}.tre', 'w').write(tre(rows))
    r = subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 200000; exec timeout 60 {exe} --keywordfile={name}.key'], cwd=d, capture_output=True, env={**os.environ, **(env or {})})
    return d, r.returncode if r.returncode >= 0 else 128 - r.returncode

if __name__ == '__main__':
    work = tempfile.mkdtemp(prefix='fvsmodern_', dir='/dev/shm')
    for name in sys.argv[1:] or CASES:
        var, k, rows, sql = CASES[name]
        d, rc = run(f'{ORACLES}/FVS{var}_up', name, work)
        if name in CRASH:
            assert rc == 136, (name, 'expected SIGFPE on the live oracle', rc)
            d, rc = run(f'{PATCHED}/FVS{var}', name, work)
        if name in NOTRAP:
            assert rc == 136, (name, 'expected SIGFPE on the live oracle', rc)
            d, rc = run(f'{ORACLES}/FVS{var}_up', name, work, {'LD_PRELOAD': NOTRAP_SO})
        if name in TABLE_END:
            assert '******' in open(f'{d}/{name}.sum').read(), (name, 'expected a board-foot overflow on the live oracle')
            d, rc = run(f'{PATCHED}/FVS{var}', name, work)
        if PATCHED: d, rc = run(f'{PATCHED}/FVS{var}', name, work)          # the program with all corrections that FVSjl has
        assert rc in (0, 10, 20, 30), (name, rc)
        for e in ('key', 'tre'): shutil.copy(f'{d}/{name}.{e}', HERE)
        body = [l for l in open(f'{d}/{name}.sum') if not l.startswith('-999')]     # the header carries the date
        open(f'{HERE}/{name}.sum', 'w').writelines(body)
        if sql:
            con = sqlite3.connect(f'{d}/OUT.db'); cur = con.execute(sql)
            with open(f'{HERE}/{name}.csv', 'w') as f:
                f.write(sql + '\n')
                for row in cur: f.write(','.join('' if x is None else repr(x) for x in row) + '\n')
            con.close()
        print(name, 'patched' if name in CRASH | TABLE_END else 'live, traps off' if name in NOTRAP else 'live', rc, len(body))
    shutil.rmtree(work)
