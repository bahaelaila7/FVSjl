#!/usr/bin/env python3
"""Regenerate Ontario's goldens: *_live.rows (the rows of the .sum file) and *_tl_live.csv (FVS_TreeList_East_Metric, the numbers as stored).
Run from this directory:  python3 make_goldens.py [folder of FVSon_up]     (default: the shared stock program)
The files in the repository come from the repaired reference (test/harness/sweep/reference): on_htgf_two_years (B34 in docs/FVS_SOURCE_BUGS.md) changes the
height growth of Ontario, so that stock FVS gives other rows after the first cycle. FVSDataHardwood.db is the database of FVS's own Ontario test."""
import os, re, shutil, sqlite3, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); EXE = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles') + '/FVSon_up'
f10 = lambda *a: a[0].ljust(10) + ''.join(x.rjust(10) for x in a[1:]) + '\n'
THIN = f10('THINBTA', '2014', '500.0', '1.0') + f10('THINBBA', '2034', '10.0', '0.8')
THIN_C950 = f10('THINBTA', '2014', '940.0', '1.0')
KEEP = {'hardwood.key', 'hardwood_2cyc.key', 'ont01_tl.key'}                                   # keyword files that run as they are

def run(stem, ncyc=None, extra=''):
    """(rows of the .sum file, its tree list as {column: values}) of a stand with `ncyc` cycles and `extra` ahead of TREEDATA."""
    key = open(f'{HERE}/{stem}.key').read()
    if stem + '.key' not in KEEP:
        if ncyc: key = re.sub(r'(?m)^NUMCYCLE.*$', 'NUMCYCLE' + f'{float(ncyc)}'.rjust(13), key)
        key = key.replace('TREEDATA', extra + 'TREEDATA', 1).replace('TREEDATA\n', 'TREEDATA\nTREELIST           0\n', 1).replace('PROCESS', 'DATABASE\nSUMMARY\nTREELIDB\nEND\nPROCESS', 1)
        l = key.split('\n'); key = '\n'.join(l[:2] + ['DATABASE', 'DSNout', 'x.db', 'END'] + l[2:])
    with tempfile.TemporaryDirectory() as d:
        open(f'{d}/{stem}.key', 'w').write(key)
        for f, g in ((stem.removesuffix('_tl') + '.tre', stem + '.tre'), ('FVSDataHardwood.db',) * 2):
            if os.path.exists(f'{HERE}/{f}'): shutil.copy(f'{HERE}/{f}', f'{d}/{g}')
        subprocess.run(['bash', '-c', f'ulimit -c 0; exec timeout 60 {EXE} --keywordfile={stem}.key'], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        rows = [l.rstrip('\n') for l in open(f'{d}/{stem}.sum') if re.match(r'\d{4} ', l)] if os.path.exists(f'{d}/{stem}.sum') else []; tl = []
        for f in os.listdir(d):
            if f.endswith('.db') and f != 'FVSDataHardwood.db':
                c = sqlite3.connect(f'{d}/{f}'); c.row_factory = sqlite3.Row
                if c.execute("select 1 from sqlite_master where name='FVS_TreeList_East_Metric'").fetchone(): tl = c.execute('select *, SpeciesFVS as Species from FVS_TreeList_East_Metric order by Year, TreeIndex, rowid').fetchall()
                c.close()
    return rows, tl

def rows(name, r): open(f'{HERE}/{name}_live.rows', 'w').write('\n'.join(r) + '\n')
def csv(name, tl, first=0):
    p = f'{HERE}/{name}_tl_live.csv'; head = open(p).read().split('\n')[:2]; col = head[1].split(',')
    head[0] = re.sub(r'(LIVE )?FVSon_\w+( \(live\))?', 'FVSon (make_goldens.py)', head[0], count=1)
    cell = lambda c, v: str(v).strip() if c in ('Year', 'TreeIndex', 'Species') else repr(float(v))
    open(p, 'w').write('\n'.join(head + [','.join(cell(c, q[c]) for c in col) for q in tl if q['Year'] >= first]) + '\n')

if __name__ == '__main__':
    for s in ('ont01', 'ont_all', 'ont_big', 'ont_lite', 'ont_mh', 'ont_sm'):
        rows(s, run(s)[0]); r, tl = run(s, 5); rows(s + '_5cyc', r)
        if s == 'ont_all': csv('ont_all_5cyc', tl)
        if s in ('ont01', 'ont_lite', 'ont_all', 'ont_sm'):
            r, tl = run(s, 5, THIN); rows(s + '_thin', r)
            if s in ('ont_lite', 'ont_sm'): csv(s + '_thin', tl, 2034 if s == 'ont_lite' else 0)
    csv('ont01', run('ont01_tl')[1]); rows('ont_c1100', run('ont_c1100', 2)[0]); r, tl = run('ont_c950', 2); rows('ont_c950', r); csv('ont_c950', tl)
    rows('ont_c950_thin', run('ont_c950', 3, THIN_C950)[0]); rows('hardwood', run('hardwood')[0]); csv('hardwood_2cyc', run('hardwood_2cyc')[1])
