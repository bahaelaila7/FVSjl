#!/usr/bin/env python3
"""Regenerate the per-plot site data goldens (slope, aspect, habitat, topographic position, site prep) from the strict FVS<v>_up
oracles. Run from anywhere:   python3 make_goldens.py [/path/to/oracles]      (ONLY=<case,...>: just those, printed, not stored)
The three input routes (src/engine/plotdata.jl):
  db_*   tree rows of a database (dbsqlite/dbstreesin.f:189-207, IRDPLV=2): a tiered FIA stand whose TreeSQL substitutes values
         per PLOT_ID for SLOPE/ASPECT/PV_CODE/TOPOCODE/SITEPREP
  td_*   tree records with TREEDATA field 2 (vbase/initre.f:614 IRDPLV=1; intree.f:113 IPVARS): the synthetic 9-plot stand below
  pi_*   PLOTINFO cards ({estb,strp,metric/strp}/esin.f option 10), before or after TREEDATA, from the keyword file or a unit
  ss_*   SETSITE habitats after cycle 1 (grincr.f:105-107 overwrites IPHAB; ITYPE 17 reads row 17 of 16-row tables)
Writes <case>.key.in (@OUT@ = output database, @DB@ = the tiered input database), <case>.tre / <case>.plt where the case has them,
and tables.sha256: `<case> rc <code>` and per case one line for each FVS_* table except FVS_Cases (`<case> <table> <sha256>`;
rows in rowid order, every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N',
'|'-joined, '\\n'-ended). test/integration/test_plotdata.jl hashes FVSjl's output alike.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
setsite_habitat_group, setsite_card_habitat_index, plotinfo_card_order."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
TIERED = os.environ.get('TIERED', os.path.join(here, '..', 'tiered'))

def kw(n, *f): return (n.ljust(10) + ''.join(str(x).rjust(10) for x in f)).rstrip() + '\n'
DBOUT = 'DATABASE\nSUMMARY            2\nREGREPTS\nTREELIDB           2\nEND\n'
TAIL = 'PROCESS\nSTOP\n'

# ---------------------------------------------------------------- database route
def case_of(d, els): return 'CASE PLOT_ID ' + ' '.join(f'WHEN {k} THEN {v}' for k, v in d.items()) + f' ELSE {els} END'
def db_stand(v, stand, subst, pre='', estab=None, ncyc=5, only=None):
    c = sqlite3.connect(f"file:{os.path.join(TIERED, v, 'stands.db')}?mode=ro", uri=True)
    cols = [r[1] for r in c.execute('pragma table_info(FVS_TREEINIT_COND)') if r[1].upper() not in subst and r[1].upper() not in ('PV_CODE', 'HABITAT') and (only is None or r[1] in only)]
    c.close()
    lines, cur = [], 'SELECT'
    for col in cols:
        if len(cur) + len(col) > 70: lines.append(cur); cur = ''
        cur += ' ' + col + ','
    lines.append(cur)
    for n, (col, e) in enumerate(subst.items()):         # FVS reads keyword-file records to column 80
        words, cur = e.split(' '), ''
        for w in words:
            if len(cur) + len(w) > 70: lines.append(cur); cur = ''
            cur += ' ' + w
        lines += [cur, f' AS {col.split("/")[0]}' + (',' if n < len(subst) - 1 else '')]
    key = 'STAND_CN'
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            f"SELECT * FROM FVS_STANDINIT_COND WHERE {key} = '%StandID%'\nEndSQL\nTreeSQL\n" + '\n'.join(lines) +
            f"\nFROM FVS_TREEINIT_COND WHERE {key} = '%StandID%'\nEndSQL\nEND\n" + pre + kw('NUMCYCLE', ncyc) +
            kw('TREELIST', 0) + ('ESTAB\n' + estab + 'END\n' if estab is not None else '') + DBOUT + TAIL)

# ---------------------------------------------------------------- tree-record route: a synthetic stand
FMT = 'TREEFMT\n(I4,I4,F6.0,I1,A3,F5.1,F5.1,F5.1,F5.1,F5.1,I2,6I2,I1,I1,\n5I4,F4.0)\n'
#         plot: slope, aspect, habitat, topo, prep   (blank string ⇒ blank field ⇒ 0)
SITE = {1: (30, 90, 260, 1, 1), 2: (0, 0, 0, 0, 0), 3: (55, 180, 570, 2, 2), 4: (-1, -1, 520, 3, 3), 5: (80, 350, 690, 5, 4),
        6: (10, 45, 310, 4, 7), 7: (25, 270, 999, 9, 1), 8: (45, 225, 530, 1, 2), 9: (5, 10, 850, 5, 3)}
def tre(species, plots=range(1, 10), nonstk=(), site=SITE, ids=None, per=4, scale=1.0, f0=1.5, keep=False):
    out, tid = [], 0
    for p in plots:
        pid = ids[p] if ids else p
        if p in nonstk:                                   # IMC1=8 on the plot's first record: nonstockable
            tid += 1; out.append((pid, tid, 0, 0, '', '', '', 8, p))
        if keep or p not in nonstk:                       # keep: the nonstockable plot has trees all the same
            for k in range(per):
                tid += 1
                d = round((2.0 + ((p * 7 + k * 5) % 11) * f0) * scale, 1)
                out.append((pid, tid, 1, 1, species[(p + k) % len(species)], d, '', 1, p))
            tid += 1; out.append((pid, tid, 2, 1, species[p % len(species)], 0.1 if scale < 2 else 0.3, 2.0, 1, p))   # a seedling
    s = ''
    for pid, t, n, ith, sp, d, ht, imc, p in out:
        v = site.get(p, ('',) * 5) if site else ('',) * 5
        s += (f'{pid:4d}{t:4d}{n:6.1f}{ith:1d}{sp:<3s}{str(d):>5s}{"":5s}{str(ht):>5s}{"":5s}{"":5s}{"":2s}{"":12s}{imc:1d}{"":1s}' +
              ''.join(str(x).rjust(4) for x in v)).rstrip() + '\n'
    return s + '-999\n'
SP = {'ie': ('DF', 'WL', 'GF', 'LP', 'ES', 'AF', 'PP'), 'em': ('DF', 'WL', 'LP', 'ES', 'AF', 'PP'), 'kt': ('DF', 'WL', 'GF', 'LP', 'ES', 'AF', 'PP'),
      'ci': ('DF', 'GF', 'LP', 'ES', 'AF', 'PP'), 'ak': ('SS', 'WH', 'RC', 'MH'), 'tt': ('DF', 'LP', 'ES', 'AF', 'PP'), 'sn': ('LP', 'WO', 'RM', 'SU'),
      'ls': ('JP', 'RM', 'WS', 'BF'), 'bc': ('FD', 'LW', 'SX', 'PL'), 'on': ('SW', 'BF', 'PJ', 'MH'), 'oc': ('DF', 'WF', 'IC', 'PP'), 'cr': ('DF', 'ES', 'AF', 'PP')}
LOC = {'ie': (118, 260), 'em': (110, 260), 'kt': (114, 260), 'ci': (412, 260), 'ak': (1005, ''), 'tt': (405, 260), 'sn': (80106, ''), 'ls': (903, ''),
       'bc': ('', ''), 'on': (915, ''), 'oc': (710, ''), 'cr': (303, '')}
def td_stand(v, pre='', td=None, estab=None, npt=9, nonstk=0, ncyc=5, extra='', inv=2000, loc=None, design=True, tail=TAIL, sid='PLOTDATA'):
    td = kw('TREEDATA', '', 1) if td is None else td
    l, h = loc or LOC[v]
    return (f'STDIDENT\n{sid}\nDATABASE\nDSNout\n@OUT@\nEND\n' + kw('STDINFO', l, h, 60, 200, 35, 45) + kw('INVYEAR', inv) +
            (kw('DESIGN', 40, 300, 5, npt, nonstk) if design else '') + kw('NUMCYCLE', ncyc) + pre + FMT + td + kw('TREELIST', 0) +
            ('ESTAB\n' + estab + 'END\n' if estab is not None else '') + extra + DBOUT + tail)
def card(i, s, a, h, t, p): return f'{i:>10}{str(s):>2}{str(a):>3}{str(h):>3}{str(t):>1}{str(p):>1}\n'
def cards(ids, site=SITE): return ''.join(card(i, *site[k]) for i, k in ids) + '        -1\n'
SAME = [(p, p) for p in range(1, 10)]

TALLY = kw('NOINGROW') + kw('TALLYONE', 2010, 2010)        # NOINGROW: an ingrowth call clears LOAD (estab.f:246)
CLR = kw('THINBTA', 2010, 60)
PLANT = lambda sp, n=300: kw('PLANT', 2010, sp, n)
Q = lambda s: "'" + s + "'"
CASES = {}     # case: (variant, key text, {extra file: text})
def add(c, key, **files): CASES[c] = (c.split('_')[1], key, files)

# --- database route. PV_CODE is read with fsql3_colint: the leading integer of a text (strtol-like), else 0 ⇒ ICL5
PV = {1: Q('520'), 2: Q('  690x'), 3: Q('PSME')}
MIX = {'SLOPE': case_of({1: 15, 2: -5, 3: 70}, 'NULL'), 'ASPECT': case_of({1: 200, 2: -1, 3: 355}, 'NULL'), 'PV_CODE': case_of(PV, 'NULL'),
       'TOPOCODE': case_of({1: Q('1'), 2: Q('5'), 3: Q('0')}, Q('2')), 'SITEPREP': case_of({1: 3, 2: 2, 3: 4}, 9)}
ESS = ('PLOT_ID', 'TREE_ID', 'TREE_COUNT', 'HISTORY', 'SPECIES', 'DIAMETER', 'DG', 'HT', 'HTTOPK', 'CRRATIO', 'DAMAGE1', 'SEVERITY1')
def yr(v): return {'ie': 2016}.get(v, 2)
def est(v, sp, n=300, noin=True):
    y = yr(v); return (kw('NOINGROW') if noin else '') + kw('TALLYONE', y, y) + kw('PLANT', y, sp, n) + kw('TALLYTWO', y + (10 if y > 2000 else 1), y)
add('db_ie_mix', db_stand('ie', '11855985010690', MIX, kw('THINBTA', 2016, 5.0), est('ie', 'DF')))
add('db_ie_auto', db_stand('ie', '3285544010690', MIX, kw('THINBTA', 2, 30.0), ''))
add('db_em_mix', db_stand('em', '196378260020004', MIX, kw('THINBTA', 2, 20.0), est('em', 'DF')))
add('db_kt_mix', db_stand('kt', '196396140020004', MIX, kw('THINBTA', 2, 15.0), est('kt', 'WL')))
add('db_ci_mix', db_stand('ci', '51050054020004', MIX, kw('THINBTA', 2, 20.0), est('ci', 'PP')))
add('db_tt_mix', db_stand('tt', '335002534489998', MIX, '', kw('PLANT', 2, 'PP', 300) + kw('PLANT', 2, 'DF', 100)))
# HABITAT and PV_CODE set one variable: the later column of the row wins, a NULL or blank one too
add('db_ie_hab2', db_stand('ie', '11855985010690', {**MIX, 'HABITAT': case_of({1: 690, 2: 'NULL', 3: '570.9'}, 260)}, kw('THINBTA', 2016, 5.0), est('ie', 'DF'),
                          only=ESS))   # dbsprs.f:18 SAVESTR*1000: a %name% past character 1000 of the statement is not substituted
add('db_ie_pv2', db_stand('ie', '11855985010690', {'HABITAT': case_of({1: 690, 2: 850, 3: 570}, 260), 'PV_CODE': case_of(PV, Q('')),
                                                   'SITEPREP': '2'}, kw('THINBTA', 2016, 5.0), est('ie', 'DF')))

# SN stands without an ECOREGION: HABTYP runs on the PV_CODE (dbsstandin.f), else on a blank at PROCESS (initre.f:384) ⇒ 231DD
# (sn/habtyp.f:135-144; td_sn_non is the keyword route)
def eco_stand(pv):
    c = ('STAND_CN, STAND_ID, INV_YEAR, REGION, FOREST, LOCATION, AGE,\nASPECT, SLOPE, ELEVFT, BASAL_AREA_FACTOR, INV_PLOT_SIZE,\n'
         'BRK_DBH, NUM_PLOTS, NONSTK_PLOTS, SITE_SPECIES, SITE_INDEX' + (f", '{pv}' AS PV_CODE" if pv else ''))
    k = db_stand('sn', '157577477010854', {}, ncyc=3, only=ESS); a = 'SELECT * FROM FVS_STANDINIT_COND'
    assert k.count(a) == 1
    return k.replace(a, f'SELECT {c}\nFROM FVS_STANDINIT_COND').replace(',\nFROM FVS_TREEINIT', '\nFROM FVS_TREEINIT')
add('db_sn_pv', eco_stand('M221DC')); add('db_sn_pvbad', eco_stand('XYZ')); add('db_sn_noeco', eco_stand(''))

# CI: esinit.f:73 STOADJ=0 ⇒ estab.f skips the stocking model and stops with SIGFPE on the replicate plots' unset PROB1 (:1452)
ADJ = lambda v: kw('STOCKADJ', 2010, 1.0) if v == 'ci' else ''

# --- tree-record route
for v in ('ie', 'em', 'kt', 'ci'):
    add(f'td_{v}_mix', td_stand(v, CLR, estab=TALLY + PLANT('DF') + kw('TALLYTWO', 2020, 2010)), tre=tre(SP[v]))
    add(f'td_{v}_non', td_stand(v, CLR, estab=TALLY + PLANT('LP'), nonstk=2), tre=tre(SP[v], nonstk=(3, 6)))
add('td_ci_adj', td_stand('ci', CLR, estab=TALLY + ADJ('ci') + PLANT('DF') + kw('TALLYTWO', 2020, 2010)), tre=tre(SP['ci']))
add('td_ie_auto', td_stand('ie', CLR, estab=''), tre=tre(SP['ie']))                              # AUTOES: the ingrowth calls clear LOAD
add('td_ie_nostock', td_stand('ie', CLR, estab=TALLY + kw('STOCKADJ', 2010, 0.0) + PLANT('DF')), tre=tre(SP['ie']))
add('td_ie_prep', td_stand('ie', CLR, estab=TALLY + PLANT('DF') + kw('MECHPREP', 2010, 50)), tre=tre(SP['ie']))   # keyword preps win
add('td_ie_pad', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), npt=12), tre=tre(SP['ie']))      # 3 design plots without a record
add('td_ie_padnon', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), npt=12, nonstk=2), tre=tre(SP['ie'], nonstk=(3, 6)))   # collision
add('td_ie_off', td_stand('ie', CLR, td=kw('TREEDATA'), estab=TALLY + PLANT('DF')), tre=tre(SP['ie']))          # field 2 blank
add('td_ie_zero', td_stand('ie', CLR, td=kw('TREEDATA', '', 0), estab=TALLY + PLANT('DF')), tre=tre(SP['ie']))  # 0 is not blank
add('td_ie_one', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), npt=1), tre=tre(SP['ie']))       # IPTINV=1 folds every plot
add('td_ie_allnon', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), nonstk=9), tre=tre(SP['ie'], nonstk=range(1, 10)))
add('td_ie_allkeep', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), nonstk=8), tre=tre(SP['ie'], nonstk=range(1, 10), keep=True))
add('td_ie_nonkeep', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), nonstk=2), tre=tre(SP['ie'], nonstk=(3, 6), keep=True))
add('td_ie_minp5', td_stand('ie', CLR, estab=kw('MINPLOTS', 500) + TALLY + PLANT('DF')), tre=tre(SP['ie']))   # one replicate more would pass MAXPLT
add('td_ie_minp', td_stand('ie', CLR, estab=kw('MINPLOTS', 480) + TALLY + PLANT('DF')), tre=tre(SP['ie']))
# past 20 years from the inventory (INADV=1) the aspect no longer cancels out of ESTOCK's PN
add('td_ak_late', td_stand('ak', kw('THINBTA', 2030, 60), estab=kw('NOINGROW') + kw('TALLYONE', 2030, 2030) + kw('PLANT', 2030, 'SS', 300)), tre=tre(SP['ak']))
add('td_ie_many', td_stand('ie', CLR, estab=TALLY + PLANT('DF'), npt=501), tre=tre(SP['ie'], plots=range(1, 502), per=0))   # intree.f:344 FVS13
# the tally that is not run leaves its MECHPREP undone: no ECON cost
add('td_sn_allecon', td_stand('sn', CLR + 'ECON\n' + kw('STRTECON', 2000, 4.0) + kw('MECHCST', 100.0) + kw('ANNUCST', 3.0) + 'END\n',
                              estab=kw('MECHPREP', 2010, 50) + PLANT('LP'), nonstk=8, tail='DATABASE\nECONRPTS           2\nEND\n' + TAIL),
    tre=tre(SP['sn'], nonstk=range(1, 10), keep=True))
add('td_ak_allkeep', td_stand('ak', CLR, estab=TALLY + PLANT('SS'), nonstk=8), tre=tre(SP['ak'], nonstk=range(1, 10), keep=True))
for v, sp in (('sn', 'LP'), ('ls', 'JP')):
    add(f'td_{v}_allkeep', td_stand(v, CLR, estab=PLANT(sp), nonstk=8), tre=tre(SP[v], nonstk=range(1, 10), keep=True))
add('td_ak_mix', td_stand('ak', CLR, estab=TALLY + PLANT('WH')), tre=tre(SP['ak']))
add('td_ak_non', td_stand('ak', CLR, estab=TALLY + PLANT('SS'), nonstk=2), tre=tre(SP['ak'], nonstk=(2, 6)))
for v, sp in (('tt', 'PP'), ('sn', 'LP'), ('ls', 'JP'), ('oc', 'DF'), ('cr', 'DF')):
    add(f'td_{v}_non', td_stand(v, CLR, estab=PLANT(sp), nonstk=2), tre=tre(SP[v], nonstk=(3, 6)))
for v, sp in (('bc', 'FD'), ('on', 'SW')):
    add(f'td_{v}_non', td_stand(v, CLR, estab=PLANT(sp), nonstk=2), tre=tre(SP[v], nonstk=(3, 6), scale=2.54))
    add(f'td_{v}_one', td_stand(v, CLR, estab=PLANT(sp), npt=1), tre=tre(SP[v], scale=2.54))

# canada/bc/spctrn.f: ministry codes that are not the variant's own (S SW F H L DR QG ZZ, SXW by two characters; SX above)
add('td_bc_codes', td_stand('bc', CLR, estab=PLANT('FD')), tre=tre(('S', 'SW', 'F', 'H', 'L', 'DR', 'QG', 'ZZ', 'SXW'), scale=2.54))

# --- PLOTINFO. TREEDATA before / after, ids matched in part, nonstockable plots, other units
def pi(v, sp, c, before=True, unit='', **k):
    t = tre(SP[v], site=None, nonstk=k.pop('non', ()), keep=k.pop('keep', False), scale=2.54 if v in ('bc', 'on') else 1.0)
    e = 'ESTAB\n' + kw('PLOTINFO', unit) + (c if unit == '' or unit == 15 else '') + TALLY + ADJ(v) + PLANT(sp) + 'END\n'
    td = kw('TREEDATA')
    return td_stand(v, CLR + ('' if before else e), td=td, estab=None, extra=e if before else '', **k), t
def addpi(c, sp, cd, **k):
    key, t = pi(c.split('_')[1], sp, cd, **k); f = {'tre': t}
    if k.get('unit') not in (None, '', 15): f['plt'] = cd
    CASES[c] = (c.split('_')[1], key, f)
PART = [(p, p) for p in (9, 2, 5, 1)] + [(77, 3)]
for v, sp in (('ie', 'DF'), ('em', 'DF'), ('kt', 'WL'), ('ci', 'PP'), ('ak', 'WH'), ('tt', 'PP'), ('bc', 'FD'), ('on', 'SW')):
    addpi(f'pi_{v}_all', sp, cards(SAME))
    addpi(f'pi_{v}_part', sp, cards(PART), before=False, non=(3, 6), nonstk=2)
addpi('pi_ie_after', 'DF', cards(SAME), before=False)
addpi('pi_ie_perm', 'DF', cards(SAME[::-1]))                                     # IPTIDS holds tree plots, the data stay by card
addpi('pi_ie_partb', 'DF', cards(PART), non=(3, 6), nonstk=2)
addpi('pi_ie_nona', 'DF', cards(SAME), non=(3, 6), nonstk=2)
addpi('pi_ie_nonb', 'DF', cards(SAME), non=(3, 6), nonstk=2, before=False)
addpi('pi_ie_none', 'DF', cards([(80 + p, p) for p in range(1, 10)]))            # no id matches ⇒ IPINFO 5 ⇒ stand values, LOAD 0
addpi('pi_ie_empty', 'DF', '        -1\n')
addpi('pi_ie_allnon', 'DF', cards(SAME), non=range(1, 10), nonstk=9)
addpi('pi_ie_allkeep', 'DF', cards(SAME), non=range(1, 10), nonstk=8, keep=True)  # IPINFO 4: no tally, PLANT included
addpi('pi_ie_permnon', 'DF', cards(SAME[::-1]), non=(2, 3), nonstk=2, keep=True)  # esplt2.f:129 tests card J, not the matched card I
for v, sp, pl in (('ie', 'DF', (5, 7, 9)), ('ie', 'DF', (5,)), ('bc', 'FD', (5,))):   # DESIGN 1 plot folds plots 5, 7, 9: base intree.f:328-338 keeps 5 for ESPLT1 and has 1 in IPVEC,
    CASES[f'pi_{v}_one{len(pl)}'] = (v, td_stand(v, CLR, td=kw('TREEDATA'), npt=1, estab=None,          # metric intree.f:325 reads every id as 1
        extra='ESTAB\n' + kw('PLOTINFO') + cards([(5, 3), (1, 5)]) + TALLY + PLANT(sp) + 'END\n'),
        {'tre': tre(SP[v], plots=pl, site=None, scale=2.54 if v == 'bc' else 1.0)})
addpi('pi_ie_blank', 'DF', ''.join(card(p, *(SITE[p] if p % 2 else ('', '', '', '', ''))) for p in range(1, 10)) + '        -1\n')
# every bound of esplt2.f's IEND table and the code after it (:230-238); the habitat report shows the groups
IEND = (269, 299, 319, 335, 385, 394, 399, 499, 509, 515, 519, 522, 523, 524, 529, 564, 579, 584, 589, 599, 634, 637, 644, 649, 659, 669, 689,
        699, 709, 719, 739, 744, 799)
CASES['pi_ie_iend'] = ('ie', td_stand('ie', CLR, td=kw('TREEDATA'), npt=66, ncyc=3, estab='', extra='ESTAB\n' + kw('PLOTINFO') + ''.join(
    card(k + 1, 20, 90, c, 3, 1) for k, c in enumerate(x + d for x in IEND for d in (0, 1))) + '        -1\n' + TALLY + PLANT('DF') + 'END\n'),
    {'tre': tre(SP['ie'], plots=range(1, 67), site=None, per=1)})
addpi('pi_ie_u15', 'DF', cards(SAME), unit=15)
addpi('pi_ie_nounit', 'DF', '', unit=77)                                         # nothing on the unit ⇒ FVS02
addpi('pi_ie_noneg', 'DF', cards(SAME)[:-11])                                    # no negative id: the next keyword is read as a card (Fortran I/O error)
addpi('pi_ie_many', 'DF', ''.join(card(p, *SITE[1 + p % 9]) for p in range(1, 502)) + '        -1\n')
CASES['pi_ie_eof'] = ('ie', td_stand('ie', CLR + kw('OPEN', 41, 0) + 'plots.plt\n', td=kw('TREEDATA'),
                                     estab=kw('PLOTINFO', 41) + TALLY + PLANT('DF')), {'tre': tre(SP['ie'], site=None), 'plt': cards(SAME)[:-11]})   # FVS02
CASES['pi_ie_unit'] = ('ie', td_stand('ie', CLR + kw('OPEN', 41, 0) + 'plots.plt\n', td=kw('TREEDATA'),
                                      estab=kw('PLOTINFO', 41) + TALLY + PLANT('DF')), {'tre': tre(SP['ie'], site=None), 'plt': cards(SAME)})
# two stands: /ESHAP/ arrays are not reset (esinit.f), so what the second does not set is the first's
two = lambda a, b: a.replace(TAIL, 'PROCESS\n') + b.replace('DSNout\n@OUT@\n', '')
CASES['pi_ie_two'] = ('ie', two(td_stand('ie', CLR, estab=TALLY + PLANT('DF')),
                                td_stand('ie', kw('REWIND', 2) + kw('NOTREES'), td='', estab=kw('PLOTINFO') + cards(SAME[:3]) + TALLY + PLANT('LP'), npt=66, loc=(118, 520), sid='SECOND')),
                      {'tre': tre(SP['ie'])})
CASES['td_ie_two'] = ('ie', two(td_stand('ie', CLR, estab=TALLY + PLANT('DF')),
                                td_stand('ie', kw('REWIND', 2) + CLR, td=kw('TREEDATA'), estab=TALLY + PLANT('LP'), sid='SECOND')), {'tre': tre(SP['ie'])})
# --- SETSITE: IPHAB(I)=ITYPE on every plot
for v, l in (('ie', 118), ('em', 110), ('kt', 114), ('ci', 412)):
    h17 = 580 if v == 'ci' else 570                 # ci/habtyp.f NIHMAP: ITYPE 17 = habitats 580-593 (570 is 13); em/habtyp.f has none
    for h in (570, 520, 580) if v == 'ci' else (570, 520):
        add(f'ss_{v}_{h}', td_stand(v, CLR + kw('SETSITE', 2010, h), loc=(l, 260), ncyc=6, estab=TALLY + PLANT('DF') + kw('TALLYTWO', 2020, 2010)), tre=tre(SP[v]))
    if v == 'ci': add('ss_ci_580s', td_stand(v, CLR + kw('SETSITE', 2010, 580), loc=(l, 260), ncyc=6, estab=TALLY + ADJ(v) + PLANT('DF') + kw('TALLYTWO', 2020, 2010)), tre=tre(SP[v]))
    add(f'ss_{v}_{h17}p', td_stand(v, CLR + kw('SETSITE', 2010, h17), loc=(l, 260), ncyc=4, estab=TALLY + ''.join(PLANT(x, 80) for x in SP[v])), tre=tre(SP[v]))   # ESSUBH's row 9, every species
    add(f'ss_{v}_{h17}a', td_stand(v, kw('THINBTA', 2010, 0) + kw('SETSITE', 2010, h17), loc=(l, 260), ncyc=6, estab=ADJ(v)), tre=tre(SP[v]))   # AUTOES + ingrowth

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)
def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by rowid"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()
def run(case, td):
    v, key, files = CASES[case]
    for ext, txt in files.items(): open(os.path.join(td, 'plots.plt' if ext == 'plt' else f'{case}.{ext}'), 'w').write(txt)
    if '@DB@' in key: shutil.copy(os.path.join(TIERED, v, 'stands.db'), os.path.join(td, 'stands.db'))
    open(os.path.join(td, f'{case}.key'), 'w').write(key.replace('@DB@', 'stands.db').replace('@OUT@', 'out.db'))
    return subprocess.run(f'ulimit -c 0; timeout 600 {os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key', shell=True, cwd=td,
                          stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode

if __name__ == '__main__':
    lines, only = [], os.environ.get('ONLY')
    keep = os.environ.get('KEEP')                         # KEEP=<dir>: leave the run directories there
    for case in sorted(CASES):
        if only and case not in only.split(','): continue
        if keep: td = os.path.join(keep, case); shutil.rmtree(td, ignore_errors=True); os.makedirs(td)
        else: td = tempfile.mkdtemp(dir=os.environ.get('PLOTDATA_TMP'))
        lines.append(f'{case} rc {run(case, td)}')
        if os.path.exists(os.path.join(td, 'out.db')):
            c = sqlite3.connect(os.path.join(td, 'out.db'))
            for (t,) in c.execute("select name from sqlite_master where type='table' and name like 'FVS_%' and name<>'FVS_Cases' order by name").fetchall():
                lines.append(f'{case} {t} {table_hash(c, t)}')
            c.close()
        if not keep: shutil.rmtree(td)
        if not only:
            open(os.path.join(here, f'{case}.key.in'), 'w').write(CASES[case][1])
            for ext, txt in CASES[case][2].items(): open(os.path.join(here, f'{case}.{ext}'), 'w').write(txt)
    if not only: open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
