#!/usr/bin/env python3
"""Small stands that reach thirteen faults of FVS which FVSjl and docs/patches correct (docs/FVS_SOURCE_BUGS.md), and their goldens from the
repaired reference (test/harness/sweep/reference/README.md: upstream FVS with the patches of patches.txt), never from FVSjl.
    python3 make_goldens.py <folder with the programs FVS<v>> [<folder with the unrepaired programs>]
ONLY=<case>,<case> limits it. Writes <case>.key and <case>.txt (the rows of the tables named in CASES, all columns but CaseID, REAL as float.hex). With the second folder
it prints how many rows of each case the unrepaired program gives differently (they must not be 0)."""
import os, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
FMT = 'TREEFMT\n(I4,I4,F6.0,I1,A3,F5.0,F5.0,F5.0,F5.0,F5.0,I1,6I2,I1,I1,\n5I1,F3.0)\n'
def tree(pt, n, tpa, sp, d, h=0, dg=0, hist=1, cr=0, htg=0):
    f = lambda x, w: (f'{x:{w}.1f}' if x else ' ' * w)
    return f'{pt:4d}{n:4d}{tpa:6.1f}{hist}{sp:<3}{d:5.1f}{f(dg, 5)}{f(h, 5)}{"":5}{f(htg, 5)}{cr or " "}'
def stand(name, info, trees, cards, db, cycles=2, points=1, year=1990):
    return (f'STDIDENT\n{name}\nDATABASE\nDSNOUT\nout.db\nSUMMARY            1\n{db}END\nINVYEAR   {year:10d}\nSTDINFO   {info}\n'
            f'DESIGN    {-1:10d}{1:10d}{999:10d}{points:10d}\nNUMCYCLE  {cycles:10d}\n{cards}TREELIST           0\n{FMT}TREEDATA          15\n' + '\n'.join(trees) + '\n-999\nECHOSUM\nPROCESS\nSTOP\n')
TL = 'TREELIDB           2\n'
def card(k, *a): return f'{k:<10}' + ''.join(f'{str(x):>10}' for x in a) + '\n'
MIX = lambda sps, ds, **k: [tree(1 + i % k.get('pts', 1), i + 1, k.get('tpa', 8.0), s, d, dg=k.get('dg', lambda i: 0)(i), cr=k.get('cr', 5)) for i, (s, d) in enumerate((s, d) for d in ds for s in sps)]
CASES = {}
E1 = open(HERE + '/Example1A.key').read()
CASES['econ_example1a'] = ('ie', E1.replace('Screen\n', 'DATABASE\nDSNOUT\nout.db\nECONRPTS           1\nEND\n'), ('FVS_EconSummary',))
eco = ('ESTAB\nNOAUTALY\nNOINGROW\nEND\n' + card('THINDBH', 2000, 0, 6, 0.9) + card('THINBBA', 2020, 60) + 'ECON\n' + card('STRTECON', 1990, 4, 0, 1) + card('PCTSPEC', 7, 2, 500) + card('PCTFXCST', 50)
       + card('PCTVRCST', 0.4, 1, 0, 3) + card('PCTVRCST', 1.1, 1, 3, 999) + card('HRVVRCST', 90, 2, 6, 12) + card('HRVVRCST', 70, 2, 12, 999) + card('HRVRVN', 250, 2, 6, 'ALL') + 'END\n')
CASES['econ_pct'] = ('ie', stand('ECONPCT', '     118.0     530.0      60.0       0.0      30.0      34.0', MIX(['DF', 'GF', 'LP'], [2, 3, 4, 5, 8, 11, 14], tpa=40.0), eco, 'ECONRPTS           1\n', cycles=4), ('FVS_EconSummary',))
long = 'ESTAB\nNOAUTALY\nNOINGROW\nEND\nECON\n' + card('STRTECON', 1990, 4, 0, 1) + card('ANNUCST', 1) + card('ANNURVN', 5) + 'END\n'       # 400 years, a return above any rate tried
CASES['econ_long'] = ('ie', stand('ECONLONG', '     118.0     530.0      60.0       0.0      30.0      34.0', MIX(['DF', 'GF', 'LP'], [2, 5, 8, 11], tpa=40.0), long, 'ECONRPTS           1\n', cycles=40), ('FVS_EconSummary',))
CASES['auto_ne'] = ('ne', stand('AUTONE', '     922.0                60.0       0.0       5.0      10.0', MIX(['PB', 'RO', 'RM'], [4, 6, 8, 10], tpa=60.0), card('THINAUTO', 2000, 40, 55), TL), ('FVS_TreeList', 'FVS_Summary'))
prune = 'FMIN\nFUELOUT\nEND\n' + card('PRUNE', 2000, 4, '', 0.5)                                     # half of each crown
for n, info, sps, more in (('prune_ie', '     118.0     530.0      60.0       0.0      30.0      34.0', ['DF', 'GF', 'LP'], ''), ('prune_cut_ie', '     118.0     530.0      60.0       0.0      30.0      34.0', ['DF', 'GF', 'LP'], card('THINBBA', 2000, 70)),
                           ('prune_sn', '     80106   231BA        60.0       0.0       5.0       6.0', ['LP', 'SU', 'WO'], card('THINBBA', 2000, 70)), ('prune_on', '     915.0                60.0       0.0       5.0     300.0', ['PJ', 'PW', 'SB'], card('THINBTA', 2000, 250))):
    CASES[n] = (n[-2:], stand('PRUNE', info, MIX(sps, [13, 20, 28, 36] if n == 'prune_on' else [5, 8, 11, 14], tpa=20.0), more + prune, 'FUELSOUT           1\n', cycles=3),
                ('FVS_Fuels_Metric', 'FVS_Summary_East_Metric') if n == 'prune_on' else ('FVS_Fuels', 'FVS_Summary'))
lm = lambda s: [tree(1, i + 1, 20.0, s[i % len(s)], 0.2 + 0.1 * i, h=3 + i, cr=(0 if i % 3 else 5)) for i in range(18)]
CASES['lm_site_ie'] = ('ie', stand('LMSITE', '     118.0     530.0      60.0       0.0      30.0      50.0', lm(['LM', 'PY', 'LM']), card('SITECODE', 'LM', 230), TL), ('FVS_TreeList', 'FVS_Summary'))
CASES['lm_site_ci'] = ('ci', stand('LMSITE', '     402.0     530.0      60.0       0.0      30.0      50.0', lm(['LM', 'WB', 'PY']), card('SITECODE', 'LM', 230), TL), ('FVS_TreeList', 'FVS_Summary'))
ev = (card('THINBBA', 2000, 70) + 'COMPUTE            0\nTALL = SPMCDBH(5,0,0,0,999,0,ABTA)\nNUM = SPMCDBH(1,0,0,0,999,0,ATTA)\nEND\n').replace('ABTA', 'ATOPHT').replace('ATTA', 'ABA')
CASES['evt_last'] = ('sn', stand('EVLAST', '     80106   231BA        60.0       0.0       5.0       6.0', MIX(['LP', 'SU', 'WO'], [3, 5, 7, 9, 12, 15], tpa=20.0), ev, 'COMPUTDB           0\n', cycles=4), ('FVS_Compute',))
CASES['qmd_ls'] = ('ls', stand('QMDLS', '     903.0                60.0       0.0       5.0      10.0', MIX(['JP', 'WP', 'WS', 'QA'], [9, 13, 17, 21], tpa=9.0), '', TL), ('FVS_TreeList', 'FVS_Summary'))
CASES['qmd_cs'] = ('cs', stand('QMDCS', '     905.0                60.0       0.0       5.0      10.0', MIX(['SP', 'SO', 'PO', 'HK'], [9, 13, 17, 21], tpa=9.0), '', TL), ('FVS_TreeList', 'FVS_Summary'))
dg = lambda i: 0.6 + 0.23 * (i * 7 % 11)
for v, info, sps in (('pn', '     612.0       52.0      60.0       0.0      30.0      15.0', ['DF', 'RC', 'NF']), ('wc', '     606.0       52.0      60.0       0.0      30.0      25.0', ['DF', 'RC', 'NF']), ('op', '     612.0       52.0      60.0       0.0      30.0      15.0', ['SF', 'ES', 'NF'])):
    CASES['atten_' + v] = (v, stand('ATTEN', info, MIX(sps, [6, 8, 10, 12, 14, 16, 18, 20], dg=dg), card('GROWTH', 0) + (card('DGSTDEV', 2) if v == 'op' else ''), TL), ('FVS_TreeList', 'FVS_Summary'))
CASES['bark_on'] = ('on', stand('ONBARK', '     915.0                60.0       0.0       5.0     300.0', MIX(['PJ', 'PW', 'SB', 'MH'], [12, 18, 25, 33], tpa=20.0), '', TL), ('FVS_TreeList_East_Metric', 'FVS_Summary_East_Metric'))
CASES['tt_dead'] = ('tt', stand('TTDEAD', '     403.0       450.0     60.0       0.0      30.0      70.0', [tree(1 + i % 3, i + 1, (4.0, 30.0, 90.0)[i % 3], 'DF' if i % 2 else 'LP', 4.0 + i * 0.5, cr=4) for i in range(18)]
    + [tree(1 + i % 3, 40 + i, 12.0, 'LM' if i % 2 else 'AS', 2.0 + 0.5 * i, h=12 + 2 * i, hist=8) for i in range(9)], '', TL, points=3), ('FVS_TreeList', 'FVS_Summary'))
for v, info in (('bm', '     616.0                60.0       0.0      30.0      60.0'), ('so', '     601.0                60.0       0.0      30.0      60.0')):
    CASES['copy_crown_' + v] = (v, stand('COPYCR', info, [tree(1, i + 1, 40.0, 'WB' if i % 3 else 'LP', 0.3 + 0.2 * i, h=5 + i, cr=6) for i in range(14)], '', TL), ('FVS_TreeList', 'FVS_Summary'))
CASES['best_trees'] = ('ie', stand('BEST', '     118.0     530.0      60.0       0.0      30.0      34.0', [tree(p, 10 * p + k, 60.0, s, d, h=h, cr=5) for p in (1, 2) for k, (s, d, h) in enumerate((('DF', 1.5, 12), ('GF', 1.2, 10), ('LP', 2.0, 15), ('DF', 14.0, 80), ('GF', 12.0, 70), ('DF', 11.0, 70), ('DF', 13.0, 75)))],
    'ESTAB           1988\n' + card('TALLYONE', 1992, 1988) + 'END\n', TL, points=2), ('FVS_TreeList', 'FVS_Summary'))
BC = '''STDIDENT
kamdk03
DATABASE
DSNOUT
out.db
DSNIN
stands.db
STANDSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
ENDSQL
TREESQL
SELECT Stand_CN,Stand_ID,Tree_ID,Tree_Count,'OC' AS Species,
DBH,Ht,CrRatio FROM FVS_TREEINIT_COND
WHERE STAND_CN = 'V2big' AND DBH > 30 LIMIT 60
ENDSQL
SUMMARY
TREELIDB
END
NUMCYCLE         2.0
TREELIST           0
ECHOSUM
PROCESS
STOP
'''
CASES['bc_oc'] = ('bc', BC, ('FVS_TreeList_Metric', 'FVS_Summary_Metric'))
MB = BC.replace("'OC' AS Species,", "'PL' AS Species, 30 AS Damage1,\n4 AS Severity1,").replace('DBH > 30 LIMIT 60', 'DBH > 10 LIMIT 40')
CASES['mist_bc'] = ('bc', MB, ('FVS_TreeList_Metric', 'FVS_Summary_Metric'))
# MISTHMOD gives the factors that FVS does not set in BC, so this case shows the diameter classes alone
CASES['classes_bc'] = ('bc', MB.replace('NUMCYCLE ', 'MISTOE\nMISTPRT\n' + card('MISTHMOD', 2020, 0) + ''.join(f'{1.0:10.1f}' for _ in range(6)) + '\nEND\nNUMCYCLE ').replace('TREELIDB\n', 'TREELIDB\nMISRPTS\n'),
    ('FVS_DM_Sz_Sum_Metric',))
# The stands of one run, each with its own results: without trees, with trees, without trees again, and cut down in the second period (fire/<v>/fmcba.f, FMINIT)
def several(*keys): return ''.join(k[:-len('STOP\n')] for k in keys) + 'STOP\n'
for v, cn in (('ws', '23762384010900'), ('bm', '41136808010497')):
    st = lambda name, trees, c='': (f"STDIDENT\n{name}\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '{cn}'\nENDSQL\n" + (f"TREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '{cn}'\nENDSQL\n" if trees else '')
        + 'SUMMARY            1\nPOTFIRDB           2\nEND\nNUMCYCLE           3\n' + c + 'FMIN\nPOTFIRE\nEND\nPROCESS\nSTOP\n')
    CASES['stands_' + v] = (v, several(st('BARE1', False), st('TREES', True), st('BARE2', False), st('CLEARCUT', True, card('THINBBA', 2, 0))), ('FVS_PotFire', 'FVS_Summary'))
# FIXMORT with a proportion above 1 and an option it does not have: no tree dies twice (base/gradd.f)
fix = card('FIXMORT', 1995, 'ALL', 2.0, 5, 999, 4.5) + 'FMIN\nSNAGSUM\nCARBREPT\nEND\n'
CASES['limit_ie'] = ('ie', stand('LIMIT', '     118.0     530.0      60.0       0.0      30.0      34.0', MIX(['DF', 'GF', 'LP'], [3, 7, 11, 15], tpa=20.0), fix, TL + 'SNAGSUDB           2\nCARBREDB           2\n', cycles=2), ('FVS_TreeList', 'FVS_SnagSum', 'FVS_Carbon', 'FVS_Summary'))
CASES['netvol_on'] = ('on', stand('ONNET', '     915.0                60.0       0.0       5.0     300.0', MIX(['PJ', 'PW', 'SB', 'MH'], [12, 18, 25, 33], tpa=20.0), card('THINBBA', 2000, 10), 'SUMMARY            2\n', cycles=3), ('FVS_Summary2_East_Metric',))
# After a thinning new trees take the places of inventory trees with a known age: planted (estb/estab.f, strp/estab.f) and sprouts (esuckr.f) have none
for n, cn, sp, more in (('age_kt', '3021216010690', 'DF', ''), ('age_ut', '42642675010690', 'DF', ''), ('age_pn', '720634155290487', 'DF', ''), ('age_ws', '850400255290487', 'DF', '')):
    CASES[n] = (n[-2:], f"STDIDENT\n{n}\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '{cn}'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '{cn}'\nENDSQL\n" + TL + 'END\nNUMCYCLE           3\n'
        + card('THINBBA', 2, 20) + 'ESTAB\n' + card('PLANT', 2, sp, 200, 90) + 'END\nTREELIST           0\nPROCESS\nSTOP\n', ('FVS_TreeList',))
def cell(x): return 'N' if x is None else x.hex() if isinstance(x, float) else str(x)
def rows(prog, key, tables, db):
    with tempfile.TemporaryDirectory() as d:
        open(d + '/s.key', 'w').write(key); os.symlink(f'{HERE}/../{db}/stands.db', d + '/stands.db')
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {prog} --keywordfile=s.key', shell=True, cwd=d, capture_output=True, text=True, errors='replace')
        c = sqlite3.connect(d + '/out.db'); have = {t for (t,) in c.execute("select name from sqlite_master where type='table'")}; out = []
        for t in tables:
            if t not in have: out.append(f'{t} absent'); continue
            cols = [x[1] for x in c.execute(f'pragma table_info({t})') if x[1].lower() != 'caseid']
            out += [f'{t}|' + '|'.join(map(cell, q)) for q in c.execute(f'select {",".join(chr(34) + k + chr(34) for k in cols)} from {t} order by rowid')]
        return out, r.returncode
if __name__ == '__main__':
    ref = os.path.abspath(sys.argv[1]); old = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else None
    for n, (v, key, tables) in CASES.items():
        db = 'tiered/' + v if n.startswith(('stands_', 'age_')) else 'bcv2sei'
        if n not in os.environ.get('ONLY', n).split(','): continue
        if not os.path.exists(f'{ref}/FVS{v}'): print(n, 'no program'); continue
        a, rc = rows(f'{ref}/FVS{v}', key, tables, db)
        open(f'{HERE}/{n}.key', 'w').write(key); open(f'{HERE}/{n}.txt', 'w').write('\n'.join(a) + '\n'); m = ''
        if old: b, rb = rows(f'{old}/FVS{v}', key, tables, db); m = f'{sum(x != y for x, y in zip(a, b)) + abs(len(a) - len(b))} rows differ without the repairs (exit {rb})'
        print(n, v, len(a), 'rows, exit', rc, m, flush=True)
