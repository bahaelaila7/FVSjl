#!/usr/bin/env python3
"""Regenerate the SETSITE / WRD-carryover / multi-method CUTS goldens from the strict FVS<v>_up oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Three case families (key files are written here first):
    rd_*   the rdin_kw/big.tre stand (464 records) cleared in 2003, regenerated (AUTOES, or a 2005 PLANT where the variant has
           none), with two annosus centers whose RDCNTL carryover (rd/rdcntl.f DO 462) leaves /PLOT/ ITYPE = 3; plus SETSITE
           (base/grincr.f:92-200: HABTYP + CALL RCON), SIMFIRE and PLANT cards after it
    ss_*   SETSITE on an FIA stand of ../tiered/<v>/stands.db, no root disease
    cut_*  several cut methods due in one year (vbase/cuts.f DO 1100 per method, label 1400, one DO 1700), with WRD (`_rd`),
           ECON (`E`) or FFE (`F`) active, or none
    crn_*  CI stands without a record at the cycle-1 SDICAL (grincr.f:332): planted after a clearcut, or on bare ground. SDICAL's XMAX = 1
           leaves the common BAMAX 0.4636 (or 46.36, PMSDIU still a percent), the RELSDI = BA/BAMAX of ci/crown.f:219
    sdi_*  SDIMAX field 6 (PMSDIU, a percent) with a user BAMAX, whose SDIDEF = BAMAX/(0.5454154*PMSDIU/100) ({v}/sitset.f)
Writes <case>.key, <case>.sum.save, tables.sha256 (`case table hash`: SHA-256 over every column but CaseID/StandID in rowid order,
encoded as in ../rdin_kw/make_goldens.py; every table the oracle wrote but FVS_Cases) and cases.map (`case variant tree-file`).
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
setsite_habitat_group, setsite_card_habitat_index, esuckr_ht2td_unset."""
import hashlib, os, shutil, sqlite3, struct, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
fix = os.path.join(here, '..')

def kw(n, *f): return (n.ljust(10) + ''.join(str(x).rjust(10) for x in f)).rstrip()
FMT = ['TREEFMT', '(I4,I6,F8.3,I1,A3,F6.1,F5.2,F6.1,F6.1,F5.1,I3,6I2,2I1,5I1,F4.0)', '']
def head(v, name, ncyc):
    loc, hab = LOC[v][:2]
    return ['DATABASE', 'DSNOUT', 'out.db', 'END', 'STDIDENT', name, kw('STDINFO', loc, hab, 60, 0, 30, 40),
            kw('DESIGN', -1.0, 1.0, 999.0, 50.0), kw('INVYEAR', 2002), kw('NUMCYCLE', ncyc)] + FMT

# ---- rd_*: (forest, habitat, SETSITE habitat)
LOC = {'ie': ('118', '570', 260), 'em': ('118', '570', 260), 'kt': ('118', '570', 260), 'ci': ('402', '570', 260), 'bm': ('614', '', 20),
       'ec': ('608', '', 20), 'so': ('601', '', 20), 'wc': ('603', '', 20), 'pn': ('612', '', 20), 'tt': ('403', '', 260)}
ANN = [kw('RRTYPE', 1, 2), kw('RRINIT', 0, 1, 10, 20, 0.1, 0.2, 1), kw('RRINIT', 0, 1, 10, 20, 0.1, 0.2, 2), kw('SAREA', 100)]
def ffe(y): return ['FMIN', 'BURNREPT', 'FUELOUT', 'SNAGOUT', 'POTFIRE', 'SNAGSUM', kw('SIMFIRE', y, 8, 1, 70, 1, 70, 1), 'END']
def rd_key(v, name, form):
    auto = v in ('ie', 'em', 'kt')
    plant = [] if auto else ['ESTAB       2003', kw('PLANT', 2005, 'DF', 200, 90, 2, 0.5),
                             kw('PLANT', 2005, 'WL' if v == 'bm' else 'DF', 100, 90, 2, 0.8), 'END']
    late = ['NOAUTOES', kw('NUMTRIP', 12), 'ESTAB       2033', kw('PLANT', 2035, 'DF', 200, 90, 2, 0.5),
            kw('PLANT', 2035, 'WL', 100, 90, 2, 0.8), 'END']
    hab = LOC[v][2]
    cs = {'ctl': [], 'n': [kw('SETSITE', 2052)], 'si': [kw('SETSITE', 2052, '', '', 'ALL', 80)], 'h': [kw('SETSITE', 2052, hab)],
          'hb': [kw('SETSITE', 2032, hab)], 'ff': ffe(2042), 'ffh': ffe(2062) + [kw('SETSITE', 2052, hab)],
          'pl': late, 'pln': late + [kw('SETSITE', 2052)]}[form]
    fire = ['BURNREDB       2', 'FUELSOUT       2', 'SNAGOUDB       2', 'SNAGSUDB       2', 'POTFIRDB       2', 'FUELREDB       2',
            'MORTREDB       2'] if 'FMIN' in cs else []
    return '\n'.join(head(v, name, 9) + [kw('THINBTA', 2003, 0.0)] + plant + cs + ['RDIN'] + ANN + ['END', 'DATABASE', 'SUMMARY', 'RDSUM',
                     'TREELIDB       2'] + fire + ['END', 'TREELIST       0', 'ECHOSUM', 'TREEDATA', 'PROCESS', 'STOP']) + '\n'

# ---- ss_*: variant: (stand, forms); the SETSITE fires 20 years after the inventory
SS = {'CR': ('5278473010690', 'hh'), 'sn': ('210838699010854', 'h ba'), 'ak': ('251006657489998', 'ba'), 'cr': ('2463020010690', 'h'), 'ie': ('11855985010690', 'h'),
      'em': ('3006831010690', 'h si'), 'kt': ('1627650292290487', 'h'), 'ci': ('12276084010690', 'ba'), 'bm': ('645155287126144', 'si'),
      'tt': ('275429817489998', 'si'), 'ec': ('504392203126144', 'si'), 'wc': ('850579142290487', 'si'), 'pn': ('248879504489998', 'si sd ba'),
      'nc': ('449511803489998', 'si'), 'ca': ('374401353489998', 'si'), 'so': ('850566877290487', 'si'), 'ws': ('446847010497', 'si'),
      'oc': ('30193600010497', 'si'), 'op': ('24491988010900', 'si ba')}
SSHAB = {'ie': 530, 'kt': 530, 'em': 250, 'cr': 20, 'sn': 20}
def ss_key(v, stand, form):
    d = os.path.join(fix, 'tiered', v)
    c = sqlite3.connect(f'file:{d}/stands.db?mode=ro', uri=True)
    y0 = int(c.execute('select INV_YEAR from FVS_STANDINIT_COND where cast(STAND_CN as text)=?', (stand,)).fetchone()[0]); c.close()
    f = {'si': ('', '', '', 80, 0), 'ba': ('', 150, '', '', ''), 'sd': ('', '', '', '', '', 400), 'h': (SSHAB.get(v, ''), '', '', '', '')}[form[0] if form == 'hh' else form]
    two = [kw('SETSITE', y0 + 30, SSHAB[v] + 1)] if form == 'hh' else []     # two unknown habitats: one FVS14 (PCOMX = '2NDPASS')
    return open(f'{d}/{stand}_none.key').read().replace('NUMCYCLE', '\n'.join([kw('SETSITE', y0 + 20, *f)] + two + ['NUMCYCLE']), 1)

# ---- cut_*: the methods, all due in one year
def cuts(form, y):
    dbh = lambda e: kw('THINDBH', y, 0, 999, e, 0, 0, 0)
    return {'eff': [dbh(0.5), kw('THINBTA', y, 0.0)],                         # every tree gone by the second method
            'eff3': [dbh(0.4), dbh(0.4), kw('THINBTA', y, 0.004)],            # 0 < TREES-TCUT < 0.01 left by three methods (label 1400)
            'half': [dbh(0.4), dbh(0.4)],                                     # the second DO 1100 reads WK4 of the first
            'small': [dbh(0.9999), kw('THINATA', y, 0.006)],
            'two': [kw('THINBTA', y, 30.0), kw('THINATA', y, 0.005)],
            'sdi': [kw('THINSDI', y, 100, 1.0, 0, 0, 999, 0), kw('THINBBA', y, 10.0)],
            'sdi0': [kw('THINSDI', y, 100, 1.0, 0, 0, 999, 0)], 'sdi1': [kw('THINSDI', y, 50, 1.0, 0, 0, 999, 1)],
            'sdi2': [kw('THINSDI', y, 40, 1.0, 0, 0, 999, 2)],
            'minh': [kw('MINHARV', y, 1000, 0, 0, 0), kw('THINBTA', y, 100.0), kw('THINATA', y, 50.0)],
            'yard': [kw('YARDLOSS', y, 0.3, 0.4, 0.6), kw('THINBBA', y, 60.0), kw('YARDLOSS', y, 0.1, 0.5, 0.8), kw('THINATA', y, 0.005)],
            'auto': [kw('THINAUTO', y, 30, 50, 1.0), kw('THINBBA', y, 60.0)],  # LNOAUT in that cycle, THINAUTO in the later ones
            'mid': [kw('THINAUTO', 1979, 30, 50, 1.0)],                       # a date inside the 1977-1982 cycle
            'dup': [kw('THINAUTO', 1977, 30, 50, 1.0), kw('THINAUTO', 1982, 10, 15, 1.0)]}[form]  # the later card's parameters
CUT = {'SN': '157577477010854 mid dup', 'ie': 'eff_rd eff3_rd half_rd small_rd effE_rd effF_rd eff3_no half_no auto_no', 'bm': 'eff3_rd half_rd half_no',
       'sn': '156207237010854 half small sdi auto', 'cs': '1813567613290487 eff3 minh auto', 'ne': '17955726010661 two yard',
       'ak': '10706662010497 small auto', 'on': '1803293564290487 eff eff3 half two',
       'ON': '21769405010661 sdi sdi0 sdi1 sdi2'}
# canada/on/grinit.f never sets CCCOEF/CCCOEF2, so every ON THINSDI divides by zero at vbase/cuts.f:860 in FVSon_up (docs/FVS_SOURCE_BUGS.md).
# These cases come from a private build whose only change is `IF(CCC.EQ.0.)CCC=1.` after cuts.f:851 (docs/patches/livecrash_on_thinsdi_ccc_zero.patch).
PRIVATE = {c: '/workspace/.fvsup/tmp/oncccoef1225/bin/FVSon_guard' for c in ('cut_on_sdi', 'cut_on_sdi0', 'cut_on_sdi1', 'cut_on_sdi2')}
def cut_key(v, name, form, stand=None):
    if stand:
        base = open(os.path.join(fix, 'tiered', v, f'{stand}_thinbba.key')).read()
        l = [x for x in base.split('\n') if x.startswith('THINBBA')][0]
        return base.replace(l, '\n'.join(cuts(form, '2.0')) + '\nTREELIST           0').replace('CUTLIDB', 'CUTLIDB\nTREELIDB')
    form, rd = form.split('_')
    ext = form[-1] if form[-1] in 'EF' else ''
    ec = ['ECON', kw('ANNUCST', 10.0), kw('HRVRVN', 30.0, 3, 0.0, 'ALL'), 'END'] if ext == 'E' else ['FMIN', 'END'] if ext == 'F' else []
    r = ['RDIN', kw('RRTYPE', 1, 2), kw('RRINIT', 0, 10, 10, 20, 0.1, 30, 1), kw('RRINIT', 0, 10, 10, 20, 0.1, 30, 2),
         kw('SAREA', 100), 'END'] if rd == 'rd' else []
    return '\n'.join(head(v, name, 5) + cuts(form[:-1] if ext else form, 2003) + r + ec + ['CUTLIST            0', 'TREELIST       0', 'DATABASE', 'SUMMARY'] +
                     (['RDSUM'] if r else []) + (['ECONRPTS'] if ext == 'E' else []) +
                     ['TREELIDB       2', 'CUTLIDB        2', 'END', 'ECHOSUM', 'TREEDATA', 'PROCESS', 'STOP']) + '\n'

RD = {'ie': 'n si h ffh pl pln', 'kt': 'n h ffh', 'em': 'n h ff ffh', 'ci': 'n h ff', 'bm': 'ctl n ff', 'ec': 'ff', 'so': 'ff h', 'wc': 'ff', 'pn': 'ff ffh',
      'tt': 'n ff'}
def cases():
    for v, fs in RD.items():
        for f in fs.split(): yield f'rd_{v}_{f}', v, 'big', rd_key(v, f'{v}_{f}', f)
    for v, (st, fs) in SS.items():
        v = v.lower()
        for f in fs.split(): yield f'ss_{v}_{f}', v, '-', ss_key(v, st, f)
    for f in ('cut', 'bare'): yield f'crn_ci_{f}', 'ci', 'big', crn_key(f'ci_{f}', f)
    for v, st in SDI.items(): yield f'sdi_{v}_ba', v, '-', sdi_key(v, st)
    yield 'sdi_ci_pct', 'ci', '-', sdi_key('ci', SDI['ci'], False)     # ci/morts.f, crown.f: the default BAMAX
    for v, fs in CUT.items():
        v = v.lower()
        fs = fs.split(); st = fs.pop(0) if fs[0].isdigit() else None
        for f in fs: yield f'cut_{v}_{f}', v, '-' if st else 'big', cut_key(v, f'{v}_{f}', f, st)

def crn_key(name, form):
    wl = [kw('PLANT', 2005, 'DF', 200, 90, 2, 0.5), kw('PLANT', 2005, 'WL', 100, 90, 2, 0.8), 'END']
    pre = ['NOTREES', 'ESTAB       2002'] if form == 'bare' else [kw('THINBTA', 2003, 0.0), 'ESTAB       2003']
    return '\n'.join(head('ci', name, 5) + pre + wl + ['DATABASE', 'SUMMARY', 'TREELIDB       2', 'END', 'TREELIST       0', 'ECHOSUM'] +
                     (['TREEDATA'] if form != 'bare' else []) + ['PROCESS', 'STOP']) + '\n'
SDI = {'ci': '12276084010690', 'ls': '103337570010661', 'on': '1803293564290487', 'tt': '275429817489998', 'bc': 'Fir.20'}
def sdi_key(v, stand, ba=True):
    return open(f'{fix}/tiered/{v}/{stand}_none.key').read().replace('NUMCYCLE', '\n'.join([kw('SDIMAX', '', '', '', '', '', 60), *([kw('BAMAX', 30 if v in ('on', 'bc') else 150)] if ba else []), 'NUMCYCLE']), 1)

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)
def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] not in ('CaseID', 'StandID')]
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by rowid"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

if __name__ == '__main__':
    lines, cmap = [], []
    for name, v, tre, txt in cases():
        open(os.path.join(here, f'{name}.key'), 'w').write(txt); cmap.append(f'{name} {v} {tre}')
        with tempfile.TemporaryDirectory() as td:
            open(os.path.join(td, 's.key'), 'w').write(txt)
            if tre == '-': shutil.copy(os.path.join(fix, 'tiered', v, 'stands.db'), td)
            else: shutil.copy(os.path.join(fix, 'rdin_kw', tre + '.tre'), os.path.join(td, 's.tre'))
            r = subprocess.run(f'ulimit -c 0; timeout 300 {PRIVATE.get(name, f'{ORA}/FVS{v}_up')} --keywordfile=s.key', shell=True, cwd=td,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if r.returncode not in (0, 10, 20) or not os.path.exists(os.path.join(td, 's.sum')):
                sys.exit(f'{name}: oracle rc {r.returncode}')
            shutil.copy(os.path.join(td, 's.sum'), os.path.join(here, f'{name}.sum.save'))
            c = sqlite3.connect(os.path.join(td, 'out.db'))
            for (t,) in sorted(c.execute("select name from sqlite_master where type='table'")):
                if t != 'FVS_Cases': lines.append(f'{name} {t} {table_hash(c, t)}')
            c.close()
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    open(os.path.join(here, 'cases.map'), 'w').write('\n'.join(cmap) + '\n')
    print(len(cmap), 'cases', len(lines), 'tables')
