#!/usr/bin/env python3
"""Goldens of the older fixtures that have no make_goldens.py of their own, from the repaired reference (FVS with the corrections of docs/patches that FVSjl has; docs/testing/FINAL_SWEEP.md).
Run from this directory:  FVS_REPAIRED=<folder of FVS<v>> python3 make_repaired.py [set ...]
Every set runs its key files as the test does and rewrites a golden only if a row changed: timeint5, crnmult, besttree, metric_dbs, svs_engine, scenarios, kwgap, westside_volume, orgoff_fia, upstream_1220,
escprs, tiered_ti10, rd_tables, mainout, fire_activity, thinrdsl, keyword_coverage, west_estab, eastcascades, point_ba;
and cells:<folder>[:<cases>] for the folders of the tiered suite and of the keyword cases (see `cells`)."""
import csv, glob, os, re, shutil, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); REF = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/ref4'); PROJECT = os.path.abspath(HERE + '/../..')

def run(v, key, files=(), name='s'):
    """The folder of a run of FVS<v> with this key text; `files` are copied into it (or (source, name))."""
    d = tempfile.mkdtemp(); open(f'{d}/{name}.key', 'w').write(key)
    for f in files: s, n = f if isinstance(f, tuple) else (f, os.path.basename(f)); shutil.copy(s, f'{d}/{n}'); os.chmod(f'{d}/{n}', 0o644)
    r = subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 400000; exec timeout 200 {REF}/FVS{v} --keywordfile={name}.key'], cwd=d, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    if r not in (0, 10, 20, 30): raise SystemExit(f'{v} {name}: the reference stops ({r})')
    return d
def text(p): return open(p, encoding='latin-1', newline='').read()
def rows(t): return [l.rstrip() for l in t.split('\n') if re.match(r'\d{4}[ -]', l)]
def put(p, new, old=None, key=lambda t: t):
    if p.endswith('.csv') and os.path.exists(p) and '\r\n' in text(p): new = new.replace('\r', '').replace('\n', '\r\n')
    if os.path.exists(p) and key(text(p)) == key(new): return
    open(p, 'w', encoding='latin-1', newline='').write(new); print(os.path.relpath(p, HERE))
def num(x): return '' if x is None else repr(x) if isinstance(x, float) else str(x)

def timeint5():
    for f in sorted(glob.glob(HERE + '/timeint5/*t01_t5_live.rows') + [HERE + '/timeint5/ttpp_t5_live.rows']):
        s = os.path.basename(f)[:-10]; k = f'{HERE}/timeint5/{s}'; d = run(s[:2], text(k + '.key'), [k + '.tre'], s)
        put(f, '\n'.join(rows(text(f'{d}/{s}.sum'))) + '\n', key=rows)
    for k in sorted(glob.glob(HERE + '/timeint5/bc_*_t5.key')): put(k[:-4] + '_live.rows', '\n'.join(rows(text(run('bc', text(k), [HERE + '/tiered/bc/stands.db']) + '/s.sum'))) + '\n', key=rows)

def query(db, sql): return [','.join(map(num, r)) for r in sqlite3.connect(db).execute(sql)]

def crnmult():
    tests = '/workspace/ForestVegetationSimulator/tests'; b = HERE + '/crnmult'; q = 'SELECT Year,TreeId,TreeIndex,PctCr,DBH,Ht FROM %s ORDER BY Year,TreeIndex'
    def shipped(v, key):
        tre = tempfile.mkdtemp() + f'/{v}t01.tre'; open(tre, 'w', newline='').write(text(f'{tests}/FVS{v}/{v}t01.tre').replace('\r', '')); return run(v, text(key).replace('@OUT@', 'out.db'), [(tre, 's.tre'), tre])
    for g in sorted(glob.glob(b + '/shipped/*.sum.save')): v = os.path.basename(g)[:2]; put(g, text(shipped(v, g[:-9] + '.key') + '/s.sum'), key=rows)
    for k in sorted(glob.glob(b + '/fia/*.key')):
        s = k[:-4]; v = os.path.basename(k)[:2]; d = run(v, text(k).replace('@DB@', 'stands.db').replace('@OUT@', 'out.db'), [f'{HERE}/tiered/{v}/stands.db'])
        if os.path.exists(s + '.sum.save'): put(s + '.sum.save', text(d + '/s.sum'), key=rows)
        c = f'{b}/treelist/{os.path.basename(s)}.csv'
        if os.path.exists(c): put(c, '\n'.join([text(c).split('\n')[0].rstrip()] + query(d + '/out.db', q % ('FVS_TreeList_East_Metric' if v == 'on' else 'FVS_TreeList'))) + '\n')
    c = b + '/treelist/ne_shipped.csv'; put(c, '\n'.join([text(c).split('\n')[0].rstrip()] + query(shipped('ne', b + '/shipped/ne_tl.key') + '/out.db', q % 'FVS_TreeList')) + '\n')

def besttree():
    for k in sorted(glob.glob(HERE + '/besttree_immunity/*.key')):
        s = k[:-4]; v = os.path.basename(k)[:2]; d = run(v, text(k), [f'{HERE}/tiered/{v}/stands.db'], 'k'); put(s + '.live.sum', '\n'.join(l for l in text(d + '/k.sum').split('\n') if re.match(r'\d{4} ', l)) + '\n', key=rows)
        c = s + '_tl_live.csv'; put(c, '\n'.join([text(c).split('\n')[0].rstrip()] + query(d + '/out.db', 'SELECT Year,TreeIndex,%s,DBH,Ht FROM %s ORDER BY Year,TreeIndex' % (('TPH', 'FVS_TreeList_Metric') if v == 'bc' else ('TPA', 'FVS_TreeList')))) + '\n')

def metric_dbs():
    b = HERE + '/metric_dbs/'; dump = lambda p: [(n, sql, query(p, 'SELECT %s FROM "%s" ORDER BY rowid' % (','.join(f'"{c[1]}"' for c in sqlite3.connect(p).execute(f'pragma table_info("{n}")') if c[1] != 'CaseID'), n)))
                                                   for n, sql in sqlite3.connect(p).execute("select name, sql from sqlite_master where type='table' and name not in ('FVS_Cases', 'sqlite_sequence') order by name").fetchall()]
    for s in ('bcmet', 'onmet'):
        d = run(s[:2], text(b + s + '.key'), [b + s + '.tre'], s); put(f'{b}{s}_live_sum.txt', '\n'.join([l.rstrip() for l in text(f'{d}/{s}.out').split('\n') if re.match(r'\d{4}( +\d+){3}', l)]) + '\n', key=rows)
        old = dump(f'{b}{s}.live.db')
        if [x for x in dump(f'{d}/{s}.db') if x[0] in [y[0] for y in old]] != old: shutil.copy(f'{d}/{s}.db', f'{b}{s}.live.db'); print(s + '.live.db')

def svs_engine():
    """The pictures of SO (snags) and the runs of several stands in KT: each stand starts afresh."""
    for k in sorted(glob.glob(HERE + '/svs_engine/so/*.key') + glob.glob(HERE + '/svs_engine/kt/ms_*.key')):
        s = k[:-4]; n = os.path.basename(s); v = os.path.basename(os.path.dirname(k)); d = run(v, text(k), [f for f in [s + '.tre'] + glob.glob(os.path.dirname(k) + '/*.db') if os.path.exists(f)], n)
        for o in sorted(glob.glob(f'{s}_*.oracle')):
            q = [p for p in glob.glob(f'{d}/**/{os.path.basename(o)[:-7]}', recursive=True)]; assert len(q) == 1, o
            put(o, text(q[0]), key=lambda t: re.sub(r'\d\d-\d\d-\d{4} +\d\d:\d\d:\d\d', '', t))

def scenarios():
    """The keyword scenarios of ../harness/scenarios (SN, or the variant at the end of the name)."""
    for k in sorted(glob.glob(HERE + '/../harness/scenarios/*.sum.save')):
        s = k[:-9]; n = os.path.basename(s)
        if not (os.path.exists(s + '.key') and os.path.exists(s + '.tre')): continue
        d = run(n[-2:] if re.search(r'_(cs|ls|ne|oc|op)$', n) else 'op' if n == 'opnb6' else 'sn', text(s + '.key'), [s + '.tre'], n)
        if not os.path.exists(f'{d}/{n}.sum'): print(n, 'without a .sum file'); continue
        old = text(k).rstrip('\n').split('\n'); new = rows(text(f'{d}/{n}.sum')); i = iter(new)
        if len(rows('\n'.join(old))) != len(new): print(n, 'another number of rows'); continue
        put(k, '\n'.join(next(i) if re.match(r'\d{4}[ -]', l) else l for l in old) + '\n', key=rows)

def fire_activity():
    """A thinning and a fire in the same cycle (test_core_resid.jl): FVS_PotFire of the stands of the tiered suite named in the table."""
    p = HERE + '/../harness/scenarios/thin_fire_activity.live.csv'; l = text(p).split('\n'); cols = ','.join(l[0].split(',')[2:]); new = [l[0]]
    for v, cn in dict.fromkeys(tuple(x.split(',')[:2]) for x in l[1:] if x):
        k = text(f'{HERE}/tiered/{v}/{cn}_thinbba.key'); k = k[:k.index('NUMCYCLE')] + 'NUMCYCLE         5.0\nTHINBBA          2.0      40.0\nFMIn\nSIMFIRE          2.0     10.00         1      50.0\n' \
            'BURNREPT\nCARBREPT\nPOTFIRE\nEnd\nDATABASE\nSUMMARY\nPOTFIRDB\nBURNREDB\nCARBREDB\nEND\nECHOSUM\nPROCESS\nSTOP\n'
        d = run(v, k, [f'{HERE}/tiered/{v}/stands.db']); new += [f'{v},{cn},{r}' for r in query(d + '/out.db', f'SELECT {cols} FROM FVS_PotFire ORDER BY rowid')]
    put(p, '\n'.join(new) + '\n')

def thinrdsl():
    for k in sorted(glob.glob(HERE + '/thinrdsl/*.key')):
        s = k[:-4]; n = os.path.basename(s)
        d = run('sn' if n.startswith('sn_') else 'ne', text(k), [f for f in (s + '.tre', HERE + '/thinrdsl/stands.db' if n.startswith('db_') else '') if os.path.exists(f)], n); put(s + '.live.sum', text(f'{d}/{n}.sum'), key=rows)

def keyword_coverage():
    """The .sum files of ../keyword_coverage/scenarios (SN)."""
    for k in sorted(glob.glob(HERE + '/../keyword_coverage/scenarios/ft_*/*.sum')):
        s = k[:-4]; n = os.path.basename(s); d = run('sn', text(s + '.key'), [f for f in (s + '.tre',) if os.path.exists(f)], n)
        old = text(k).rstrip('\n').split('\n'); new = rows(text(f'{d}/{n}.sum')) if os.path.exists(f'{d}/{n}.sum') else []; i = iter(new)
        if len(rows('\n'.join(old))) != len(new): print(n, 'another number of rows'); continue
        put(k, '\n'.join(next(i) if re.match(r'\d{4}[ -]', l) else l for l in old) + '\n', key=rows)

def kwgap():
    b = HERE + '/kwgap/errgro/ie_errs'; d = run('ie', text(b + '.key').replace('@OUTDB@', 'out.db'), [(b + '.tre', 't.tre')], 't'); put(b + '.live.sum', text(d + '/t.sum'), key=rows)
    t = subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', f'using SQLite, DBInterface; include("{HERE}/../integration/kwgap_tables.jl"); print(kwgap_dump_tables("{d}/out.db"))'], capture_output=True, text=True)
    assert t.stdout.strip(), t.stderr[-500:]; put(b + '.live.tables', t.stdout)

def westside_volume():
    f = HERE + '/westside_volume/live_cyc0_treelist.csv'; L = text(f).rstrip('\n').split('\n'); q = "SELECT * FROM FVS_%s_COND WHERE STAND_CN = '%%StandID%%'"; out = [L[0]]
    for v in dict.fromkeys(l.split(',')[0] for l in L[1:]):
        old = [l for l in L[1:] if l.startswith(v + ',')]; cns = list(dict.fromkeys(l.split(',')[1] for l in old))
        key = '\n'.join(f"STDIDENT\n{c}\nDATABASE\nDSNin\nw.db\nStandSQL\n{q % 'STANDINIT'}\nEndSQL\nTreeSQL\n{q % 'TREEINIT'}\nEndSQL\nEND\nNUMCYCLE           1\nTREELIST           0\nDATABASE\nTREELIDB\nEND\nPROCESS" for c in cns) + '\nSTOP\n'
        c = sqlite3.connect(run(v, key, [(HERE + '/westside_volume/westside_volume.db', 'w.db')]) + '/FVSOut.db')
        new = [','.join([v, *map(num, r)]) for s in cns for r in c.execute('SELECT trim(StandID),Year,trim(TreeId),trim(SpeciesFVS),TCuFt,MCuFt,BdFt,CrWidth FROM FVS_TreeList WHERE trim(StandID)=?1 AND Year=(SELECT min(Year) FROM FVS_TreeList WHERE trim(StandID)=?1) ORDER BY rowid', (s,))]
        assert len(new) == len(old), (v, len(new), len(old)); out += old if sorted(new) == sorted(old) else new; sorted(new) == sorted(old) or print(v, len(set(old) - set(new)), 'rows')
    put(f, '\n'.join(out) + '\n')

def escprs():
    for n, stem, sql in (('ie_t1_2012_tl_live', 'ie_t1', 'TreeIndex,TPA,DBH,Ht,PctCr FROM FVS_TreeList WHERE Year=2012 ORDER BY TreeIndex'),
                         ('ak_t1_tl_live', 'ak_t1', 'Year,TreeIndex,SpeciesFVS,TPA,DBH,Ht,PctCr,Ht2TDCF,Ht2TDBF FROM FVS_TreeList WHERE Year IN (2000,2010) ORDER BY Year,TreeIndex'),
                         ('ie_t2_plant_mid_tl_live', 'ie_t2_plant_mid', 'Year,TreeIndex,TreeId,SpeciesFVS,TPA,MortPA,DBH,DG,Ht,PctCr,Ht2TDCF,Ht2TDBF FROM FVS_TreeList WHERE Year IN (2012,2022) ORDER BY Year,TreeIndex'),
                         ('ie_t1_ht2td_tl_live', 'ie_t1', 'Year,TreeIndex,TreeId,TPA,Ht2TDCF,Ht2TDBF FROM FVS_TreeList ORDER BY Year,TreeIndex')):
        k = re.sub(r'(?m)^TREEDATA', f'TREELIST           0\nDATABASE\nDSNOUT\n{stem}.db\nTREELIDB           2\nEND\nTREEDATA', text(f'{HERE}/escprs/{stem}.key')); d = run(stem[:2], k, [f'{HERE}/escprs/{stem}.tre'], stem)
        f = f'{HERE}/escprs/{n}.csv'; head = text(f).split('\n')[0]; put(f, '\n'.join([head] + [','.join(map(num, r)) for r in sqlite3.connect(f'{d}/{stem}.db').execute('SELECT ' + sql)]) + '\n')

def tiered_ti10():
    for k in sorted(glob.glob(HERE + '/tiered_ti10/*/*.key')):
        s = k[:-4]; v = os.path.basename(os.path.dirname(k)); d = run(v, text(k), [os.path.dirname(k) + '/stands.db']); put(s + '.live.sum', '\n'.join(rows(text(d + '/s.sum'))) + '\n', key=rows)
        j = f'''include("{HERE}/../harness/tiered/tiered_common.jl"); for x in db_tables("{d}/out.db"); h, r = db_table_rows("{d}/out.db", x); write_csv("{d}/$x.csv", h, r); end'''
        if v in ('oc', 'op'): subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', j], check=True)
        for c in sorted(glob.glob(s + '.*.csv')): v in ('oc', 'op') and put(c, text(f"{d}/{c.split('.')[-2]}.csv"))

def rd_tables():
    """rd_kw, rd_regen_wk1, rd_stand_entry, rd_shrink and tt_rd_simfire: the root disease summary and the tree lists with all columns, as their tests read them."""
    for k in sorted(glob.glob(HERE + '/rd_kw/*.key') + glob.glob(HERE + '/rd_regen_wk1/*.key') + glob.glob(HERE + '/rd_stand_entry/*.key') + glob.glob(HERE + '/rd_shrink/*.key') + glob.glob(HERE + '/tt_rd_simfire/*.key')):
        s = k[:-4]; n = os.path.basename(s); d = run('tt', text(k), [s + '.tre'], n); db = glob.glob(d + '/*.db')[0]; put(s + '.live.sum', '\n'.join(rows(text(f'{d}/{n}.sum'))) + '\n', key=rows)
        for t, e, order in (('FVS_RD_Sum', '.rd_sum.tsv', 'rowid'), ('FVS_TreeList', '.tl_full.tsv', 'Year,TreeIndex')):
            if not os.path.exists(s + e): continue
            old = text(s + e).split('\n'); cols = old[0].split('\t'); q = sqlite3.connect(db).execute(f'select {",".join(cols)} from {t} order by {order}'); show = repr if "'" in old[1] else str
            put(s + e, '\n'.join([old[0]] + ['\t'.join(show(x) for x in r) for r in q]) + '\n')

def eastcascades():
    b = HERE + '/eastcascades/ecvol'; put(b + '_oracle.rows', rows(text(run('ec', text(b + '.key'), [b + '.tre'], 'ecvol') + '/ecvol.sum'))[0] + '\n', key=rows)

def point_ba():
    for k in sorted(glob.glob(HERE + '/point_ba/*.key')):
        v = os.path.basename(k)[:2]; put(k[:-4] + '.live.rows', '\n'.join(rows(text(run(v, text(k), [(HERE + '/point_ba/stand.tre', 's.tre')]) + '/s.sum'))) + '\n', key=rows)

def west_estab():
    """west_estab: FVS_TreeList of the planted trees (all records from the first new one on), and the rows of the summary for KT."""
    for k in sorted(glob.glob(HERE + '/west_estab/*.key')):
        s = k[:-4]; v = os.path.basename(s)[:2]; d = run(v, text(k), [f'{HERE}/tiered/{v}/stands.db']); p = s + '_live_tl.csv'; old = text(p).split('\n'); lo = min(int(l.split(',')[1]) for l in old[1:] if l)
        q = sqlite3.connect(d + '/out.db').execute(f'select {old[0]} from FVS_TreeList where TreeIndex>={lo} order by Year,TreeIndex')
        have = {l.split(',')[0] for l in old[1:] if l}; put(p, '\n'.join([old[0]] + [','.join(str(x).strip() for x in r) for r in q if str(r[0]) in have]) + '\n')
        if os.path.exists(s + '_live.rows'): put(s + '_live.rows', '\n'.join(rows(text(f'{d}/s.sum'))) + '\n', key=rows)

def cells(folder, pattern='.'):
    """cells:<folder>[:<regular expression>], for example cells:tiered/bc:mistletoe or cells:kwcov: the .live.sum and the tables of each key file. The variant is the folder's
    name, or else the first two letters of the key file. kwcov_ext on_brust and on_wsbw: with the programs that have these models linked (FVS_REPAIRED=<that folder>)."""
    v0 = os.path.basename(folder); base = f'{HERE}/{folder}'; w = tempfile.mkdtemp(); done = {}
    for k in sorted(glob.glob(base + '/*.key')):
        s = os.path.basename(k)[:-4]
        if not re.search(pattern, s) or not os.path.exists(f'{base}/{s}.live.sum') or text(f'{base}/{s}.live.sum').startswith('#'): continue
        done[s] = run(v0 if len(v0) == 2 else s[:2], text(k).replace('@OUTDB@', 'out.db').replace('@DB@', 'stands.db'), [f for f in (base + '/stands.db', (f'{base}/{s}.db', 'stands.db'), (f'{base}/{s}.tre', 's.tre'), (f'{base}/{s}.trl', 's.trl')) if os.path.exists(f if isinstance(f, str) else f[0])])
        old = text(f'{base}/{s}.live.sum').rstrip('\n').split('\n'); new = rows(text(done[s] + '/s.sum')); assert new or not rows('\n'.join(old)), s; i = iter(new)      # the header of each stand stays
        if len(rows('\n'.join(old))) == len(new): new = [next(i) if re.match(r'\d{4}[ -]', l) else l for l in old]
        put(f'{base}/{s}.live.sum', '\n'.join(new) + '\n', key=rows)
    open(w + '/list', 'w').write(''.join(f'{s}\t{d}\n' for s, d in done.items()))
    j = f'''include("{HERE}/../harness/tiered/tiered_common.jl"); for l in eachline("{w}/list"); s, d = split(l, '\\t'); isfile("$d/out.db") || continue
        for x in db_tables("$d/out.db"); h, r = db_table_rows("$d/out.db", x); write_csv("$d/$x.csv", h, r); end; end'''
    subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', j], check=True)
    if glob.glob(base + '/*.live.tables'):
        j = f'''using SQLite, DBInterface; include("{HERE}/../integration/kwgap_tables.jl"); for l in eachline("{w}/list"); s, d = split(l, '\\t'); write("$d/tables", kwgap_dump_tables("$d/out.db")); end'''
        subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', j], check=True)
    for s, d in done.items():
        if os.path.exists(f'{base}/{s}.live.tables'): put(f'{base}/{s}.live.tables', text(d + '/tables'))
        for c in sorted(glob.glob(f'{base}/{s}.*.csv')):
            n = c.split('.')[-2]
            if os.path.exists(f'{d}/{n}.csv'): put(c, text(f'{d}/{n}.csv'))
            else: os.remove(c); print(s, n, 'not in the reference, removed')
        if os.path.exists(f'{base}/{s}.tables'): put(f'{base}/{s}.tables', ''.join(sorted(os.path.basename(c)[:-4] + '\n' for c in glob.glob(d + '/*.csv'))))      # the list of the tables; a new one fails the test until it has its .csv
        shutil.rmtree(d)

OTHER = r'(br|df|mp|bw|tm|cf|un)\d$'                # blister rust, insects, CFIM and the like: from the programs that echo_ext/make_golden.py names

def mainout():
    """The packed reports of echo_base and echo_ext: each key of a <v>.golden runs again; its text between @@KW and the next mark is replaced if the repaired reference prints another one."""
    for part in ('echo_base', 'echo_ext'):
        w = tempfile.mkdtemp(); os.makedirs(w + '/k'); os.makedirs(w + '/live')
        for g in sorted(glob.glob(f'{HERE}/mainout/{part}/*.golden')):
            v = os.path.basename(g)[:2]; T = f'{HERE}/tiered/{v}/stands.db'
            for m in re.finditer(r'(?ms)^@@KEY (\S+)\n(.*?)\n(?:@@AUX\n(.*?)\n)?@@KW$', text(g)):
                exe = REF
                if part == 'echo_ext' and re.search(OTHER, m[1]):                      # blister rust: the programs with the insect models linked
                    if not os.environ.get('FVS_INSECTS') or not re.search(r'(br|un)\d$', m[1]): continue
                    exe = os.environ['FVS_INSECTS']
                d = tempfile.mkdtemp(); shutil.copy(T, d + '/stands.db'); os.chmod(d + '/stands.db', 0o644)
                for n, t in (('x.key', m[2] + '\n'), ('x.aux', (m[3] or '') + '\n'), ('add.kcp', 'THINBTA          2       100\n'), ('add2.kcp', 'THINABA          2       100\nCOMMENT\nx\nEND\n')): open(f'{d}/{n}', 'w', encoding='latin-1', newline='').write(t)
                if not m[3]: os.remove(d + '/x.aux')
                if part == 'echo_base': os.rename(d + '/x.key', d + '/s.key')
                n = 's' if part == 'echo_base' else 'x'
                subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 400000; exec timeout 100 {exe}/FVS{v} --keywordfile={n}.key'], cwd=d, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                shutil.copy(f'{d}/{n}.out', f'{w}/live/{v}_{m[1]}.' + ('out' if n == 's' else 'live')); open(f'{w}/k/{v}_{m[1]}.key', 'w', encoding='latin-1', newline='').write(m[2] + '\n')
                if m[3]: open(f'{w}/k/{v}_{m[1]}.aux', 'w', encoding='latin-1', newline='').write(m[3] + '\n')
        subprocess.run([sys.executable, f'{HERE}/mainout/{part}/make_golden.py', w + '/k', w + '/live'], cwd=w, check=True)
        kw = lambda t: {m[1]: m[2] for m in re.finditer(r'(?ms)^@@KEY (\S+)\n.*?^@@KW\n(.*?)(?=^@@KEY|\Z)', t)}     # with the options by default (@@DFLT)
        for g in sorted(glob.glob(f'{HERE}/mainout/{part}/*.golden')):
            if not os.path.exists(f'{w}/{os.path.basename(g)}'): continue
            old = text(g); new = kw(text(f'{w}/{os.path.basename(g)}')); o = kw(old)
            for k in new:
                if new[k].rstrip() == o[k].rstrip(): continue
                i = re.search(rf'(?m)^@@KEY {re.escape(k)}$', old).start(); j = old.index('\n@@KW\n', i) + 6; assert old[j:j + len(o[k])] == o[k]; old = old[:j] + new[k] + old[j + len(o[k]):]; print(part, os.path.basename(g), k)
            open(g, 'w', encoding='latin-1', newline='').write(old)

def orgoff_fia():
    """The stands of OC and OP with ORGOFF (test_orgoff.jl, which has the key)."""
    key = re.search(r'write\(key, """\n(.*?)"""', text(PROJECT + '/test/integration/test_orgoff.jl'), re.S)[1]
    for g in sorted(glob.glob(HERE + '/orgoff_fia/*.sum.save')):
        v, cn = os.path.basename(g)[:-9].split('_', 1)
        put(g, text(run(v, key.replace('$cn', cn).replace('$(abspath(db))', 'stands.db'), [f'{HERE}/tiered/{v}/stands.db']) + '/s.sum'), key=rows)

def upstream_1220():
    """The keyword cases of test_upstream_1220.jl; its tiered cases are cells:upstream_1220/tiered/<v>."""
    for k in sorted(glob.glob(HERE + '/upstream_1220/kw/*.key')):
        s = os.path.basename(k)[:-4]; put(k[:-4] + '.live.sum', text(run(s[:2], text(k), [k[:-4] + '.tre'], s) + f'/{s}.sum'), key=rows)

if __name__ == '__main__':
    for s in sys.argv[1:] or ['timeint5', 'crnmult', 'besttree', 'metric_dbs', 'svs_engine', 'scenarios', 'kwgap', 'westside_volume', 'escprs', 'tiered_ti10', 'mainout']: print('==', s); f, *a = s.split(':'); globals()[f](*a)
