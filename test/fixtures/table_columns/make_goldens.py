#!/usr/bin/env python3
"""Names and types of the columns of every output table, from live FVS, for test/integration/test_table_columns.jl.
cases.txt, one case a line: name, variant, keyword file (relative to test/fixtures), and pairs of the name under which the case reads a file
and that file (relative to test/fixtures). The other input files in the keyword file's folder are there too. The cases are keyword files of
other tests, chosen so that together they write every table that FVS{v} can write. columns.txt gets one line per case and table:
case, table, and name:type of each column (as declared), separated by tabs.
No live program writes the four tables of the Westwide Pine Beetle: their names come from the CREATE statements in the source, dbs/dbsbm*.f (names only).
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]"""
import os, re, shutil, sqlite3, subprocess, sys, tempfile
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(here)
SKIP = ('.save', '.csv', '.py', '.key', '.key.in', '.sha256', '.gz')
out = []
for l in open(os.path.join(here, 'cases.txt')):
    name, v, key, *link = l.split(); src = os.path.join(R, os.path.dirname(key)); d = tempfile.mkdtemp()
    files = {f: os.path.join(src, f) for f in os.listdir(src) if not f.endswith(SKIP) and os.path.isfile(os.path.join(src, f))}
    own = os.path.join(R, key.split('.key')[0] + '.tre')
    if os.path.exists(own): files['zz.tre'] = own
    files.update({link[i]: os.path.join(R, link[i + 1]) for i in range(0, len(link), 2)})
    for q, f in files.items(): os.symlink(f, os.path.join(d, q))
    t = open(os.path.join(R, key)).read()
    for a, b in (('@OUT@', 'out.db'), ('@DB@', 'stands.db')): t = t.replace(a, b)
    open(os.path.join(d, 'zz.key'), 'w').write(t)
    rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; exec timeout 120 {ODIR}/FVS{v}_up --keywordfile=zz.key', shell=True, cwd=d,
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    assert rc in (0, 10, 20, 30), f'{name}: exit code {rc}'
    db = [f for f in ('out.db', 'FVSOut.db') if os.path.isfile(os.path.join(d, f))][0]
    c = sqlite3.connect(os.path.join(d, db))
    for (n,) in c.execute("select name from sqlite_master where type='table' order by name").fetchall():
        out.append('\t'.join([name, n] + [f'{r[1]}:{r[2]}' for r in c.execute(f'pragma table_info({n})')]))
    shutil.rmtree(d)
SRC = '/workspace/.fvsup/tmp/strict/fvs/dbs'
for t in ('Main', 'Tree', 'Vol', 'BKP'):
    # three statements for three kinds of database; the last is the one without ACCESS and EXCEL types
    s = re.split(r'CREATE TABLE FVS_BM_\w+ ?\(', open(f'{SRC}/dbsbm{t.lower()}.f', errors='replace').read())[-1]
    out.append('\t'.join(['source', f'FVS_BM_{t}'] + re.findall(r"' *(\w+) +(?:char|int|real)", s.split("null)'")[0] + "null)'", re.I)))
open(os.path.join(here, 'columns.txt'), 'w').write('\n'.join(out) + '\n')
print(len({l.split('\t')[1] for l in out}), 'tables')
