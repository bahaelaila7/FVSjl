#!/usr/bin/env python3
"""Goldens of the older fixtures that have no make_goldens.py of their own, from the repaired reference (FVS with the corrections of docs/patches that FVSjl has; docs/testing/FINAL_SWEEP.md).
Run from this directory:  FVS_REPAIRED=<folder of FVS<v>> python3 make_repaired.py [set ...]
Every set runs its key files as the test does and rewrites a golden only if a row changed: timeint5, svs_engine, treeszcp, kwgap, westside_volume, escprs, tiered_ti10, mainout;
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
def rows(t): return [l.rstrip() for l in t.split('\n') if re.match(r'\d{4} ', l)]
def put(p, new, old=None, key=lambda t: t):
    if os.path.exists(p) and key(text(p)) == key(new): return
    open(p, 'w', encoding='latin-1', newline='').write(new); print(os.path.relpath(p, HERE))
def num(x): return '' if x is None else repr(x) if isinstance(x, float) else str(x)

def timeint5():
    for f in sorted(glob.glob(HERE + '/timeint5/*t01_t5_live.rows') + [HERE + '/timeint5/ttpp_t5_live.rows']):
        s = os.path.basename(f)[:-10]; k = f'{HERE}/timeint5/{s}'; d = run(s[:2], text(k + '.key'), [k + '.tre'], s)
        put(f, '\n'.join(rows(text(f'{d}/{s}.sum'))) + '\n', key=rows)

def svs_engine():
    for k in sorted(glob.glob(HERE + '/svs_engine/so/*.key')):
        s = k[:-4]; n = os.path.basename(s); d = run('so', text(k), [s + '.tre'], n)
        for o in sorted(glob.glob(f'{s}_*.oracle')):
            q = [p for p in glob.glob(f'{d}/**/{os.path.basename(o)[:-7]}', recursive=True)]; assert len(q) == 1, o
            put(o, text(q[0]), key=lambda t: re.sub(r'\d\d-\d\d-\d{4} +\d\d:\d\d:\d\d', '', t))

def treeszcp():
    b = HERE + '/../harness/scenarios/treeszcp_htcap'; d = run('sn', text(b + '.key'), [b + '.tre'], 'treeszcp_htcap'); put(b + '.sum.save', text(f'{d}/treeszcp_htcap.sum'), key=rows)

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
        if v == 'oc': subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', j], check=True)
        for c in sorted(glob.glob(s + '.*.csv')): v == 'oc' and put(c, text(f"{d}/{c.split('.')[-2]}.csv"))

def cells(folder, pattern='.'):
    """cells:<folder>[:<regular expression>], for example cells:tiered/bc:mistletoe or cells:kwcov_on/on: the .live.sum and the tables of each key file."""
    v = os.path.basename(folder); base = f'{HERE}/{folder}'; w = tempfile.mkdtemp(); done = {}
    for k in sorted(glob.glob(base + '/*.key')):
        s = os.path.basename(k)[:-4]
        if not re.search(pattern, s) or not os.path.exists(f'{base}/{s}.live.sum') or text(f'{base}/{s}.live.sum').startswith('#'): continue
        done[s] = run(v, text(k), [f for f in (base + '/stands.db', f'{base}/{s}.tre', f'{base}/{s}.trl') if os.path.exists(f)])
        put(f'{base}/{s}.live.sum', '\n'.join(rows(text(done[s] + '/s.sum'))) + '\n', key=rows)
    open(w + '/list', 'w').write(''.join(f'{s}\t{d}\n' for s, d in done.items()))
    j = f'''include("{HERE}/../harness/tiered/tiered_common.jl"); for l in eachline("{w}/list"); s, d = split(l, '\\t'); isfile("$d/out.db") || continue
        for x in db_tables("$d/out.db"); h, r = db_table_rows("$d/out.db", x); write_csv("$d/$x.csv", h, r); end; end'''
    subprocess.run(['julia', '--startup-file=no', f'--project={PROJECT}', '-e', j], check=True)
    for s, d in done.items():
        for c in sorted(glob.glob(f'{base}/{s}.*.csv')):
            n = c.split('.')[-2]; put(c, text(f'{d}/{n}.csv')) if os.path.exists(f'{d}/{n}.csv') else print(s, n, 'not in the reference')
        shutil.rmtree(d)

OTHER = r'(br|df|mp|bw|tm|cf|un)\d$'                # blister rust, insects, CFIM and the like: from the programs that echo_ext/make_golden.py names

def mainout():
    """The packed reports of echo_base and echo_ext: each key of a <v>.golden runs again; its text between @@KW and the next mark is replaced if the repaired reference prints another one."""
    for part in ('echo_base', 'echo_ext'):
        w = tempfile.mkdtemp(); os.makedirs(w + '/k'); os.makedirs(w + '/live')
        for g in sorted(glob.glob(f'{HERE}/mainout/{part}/*.golden')):
            v = os.path.basename(g)[:2]; T = f'{HERE}/tiered/{v}/stands.db'
            for m in re.finditer(r'(?ms)^@@KEY (\S+)\n(.*?)\n(?:@@AUX\n(.*?)\n)?@@KW$', text(g)):
                if part == 'echo_ext' and re.search(OTHER, m[1]): continue
                d = tempfile.mkdtemp(); shutil.copy(T, d + '/stands.db'); os.chmod(d + '/stands.db', 0o644)
                for n, t in (('x.key', m[2] + '\n'), ('x.aux', (m[3] or '') + '\n'), ('add.kcp', 'THINBTA          2       100\n'), ('add2.kcp', 'THINABA          2       100\nCOMMENT\nx\nEND\n')): open(f'{d}/{n}', 'w', encoding='latin-1', newline='').write(t)
                if not m[3]: os.remove(d + '/x.aux')
                if part == 'echo_base': os.rename(d + '/x.key', d + '/s.key')
                n = 's' if part == 'echo_base' else 'x'
                subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 400000; exec timeout 100 {REF}/FVS{v} --keywordfile={n}.key'], cwd=d, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                shutil.copy(f'{d}/{n}.out', f'{w}/live/{v}_{m[1]}.' + ('out' if n == 's' else 'live')); open(f'{w}/k/{v}_{m[1]}.key', 'w', encoding='latin-1', newline='').write(m[2] + '\n')
                if m[3]: open(f'{w}/k/{v}_{m[1]}.aux', 'w', encoding='latin-1', newline='').write(m[3] + '\n')
        subprocess.run([sys.executable, f'{HERE}/mainout/{part}/make_golden.py', w + '/k', w + '/live'], cwd=w, check=True)
        kw = lambda t: {m[1]: m[2] for m in re.finditer(r'(?ms)^@@KEY (\S+)\n.*?^@@KW\n(.*?)(?=^@@|\Z)', t)}
        for g in sorted(glob.glob(f'{HERE}/mainout/{part}/*.golden')):
            if not os.path.exists(f'{w}/{os.path.basename(g)}'): continue
            old = text(g); new = kw(text(f'{w}/{os.path.basename(g)}')); o = kw(old)
            for k in new:
                if new[k].rstrip() == o[k].rstrip(): continue
                i = re.search(rf'(?m)^@@KEY {re.escape(k)}$', old).start(); j = old.index('\n@@KW\n', i) + 6; assert old[j:j + len(o[k])] == o[k]; old = old[:j] + new[k] + old[j + len(o[k]):]; print(part, os.path.basename(g), k)
            open(g, 'w', encoding='latin-1', newline='').write(old)

if __name__ == '__main__':
    for s in sys.argv[1:] or ['timeint5', 'svs_engine', 'treeszcp', 'kwgap', 'westside_volume', 'escprs', 'tiered_ti10', 'mainout']: print('==', s); f, *a = s.split(':'); globals()[f](*a)
