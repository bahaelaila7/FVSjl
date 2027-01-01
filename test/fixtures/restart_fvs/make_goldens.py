#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_restart_fvs.jl: restart files exchanged with the Fortran programs.
Run from this directory:  JULIA='julia --project=../../..' python3 make_goldens.py [/path/to/oracles]     (reference: the shared FVS<v>_up)
For each line of cases.in (<case> = variant_regime_stop+years, or +year):
  <case>.fvs.gz          the restart file FVS<v> has written at the stop point
  <case>.out.gz .sum.gz  report and summary of FVS<v> restarted from it in an empty folder, with version, date and time masked
  tables.sha256          the output tables of that run (as in ../whole_runs)
  names.txt              the variables of the restart file that differ in the one FVSjl writes at the same stop. FVS<v> goes on from FVSjl's file, too,
                         and must leave the same report, summary and tables; if it does not, this script fails. So nothing of the run depends on them.
With WORK=<folder> the runs stay there, and the files FVSjl has written there before are taken again. CASES=<regular expression>: only these cases; the lines of the others stay.
The values are those of the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up). OC and OP need programs built without
organon_maxtre.patch (build.py with BASE=<a copy of its base with this patch taken out>): it enlarges the common blocks of ORGANON, and the file would have another layout
than that of live FVS, which FVSjl reads and writes."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
BIN = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
JULIA = os.environ.get('JULIA', 'julia --project=../../..').split()

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)
def table_hash(c, table):
    cols = ','.join(r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID')
    h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"): h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()
def tables(db):
    if not os.path.exists(db): return {}
    c = sqlite3.connect(db)
    return {t: table_hash(c, t) for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'})}
def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (ON \()?[0-9a-f]{8}| \d{8}(?= +\d+ *$)|(?<=ENTERING FMPOFL CYCLE =  \d IYR= \d{4} FMD=)[* \d]{4} *$', '#', l).rstrip() for l in t.split('\n'))
def rd(f): return mask(open(f, errors='replace').read()) if os.path.exists(f) else ''
def gz(name, b):
    with open(f'{here}/{name}.gz', 'wb') as f:
        with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(b)
def run(td, v, *args):
    return subprocess.run(['bash', '-c', 'ulimit -c 0; ulimit -f 400000; exec timeout 100 "$@"', 'x', f'{BIN}/FVS{v}_up', *args], cwd=td, capture_output=True).returncode
def goes_on(td, v, st):
    "FVS<v> restarted from `st` in an empty folder"
    d = tempfile.mkdtemp(dir=td); shutil.copy(st, f'{d}/st.fvs'); shutil.copy(f'{td}/s.db', f'{d}/s.db')
    return run(d, v, '--restart=st.fvs'), rd(f'{d}/s.out'), rd(f'{d}/s.sum'), tables(f'{d}/out.db')

WHOLE = 'bm_crnmult_62038'     # FVS forgets a CRNMULT that it carried out before the stop, FVSjl keeps it: summary of the run without a stop
ONLY = re.compile(os.environ.get('CASES', '.')); keep = set(); cases = []; root = os.environ.get('WORK') or tempfile.mkdtemp(); T = f'{here}/../tiered'
for l in open(f'{here}/cases.in'):
    if l[0] == '#' or not l.strip(): continue
    v, stand, regime, code, dy = l.split(); td = f'{root}/{v}_{regime}_{code}{dy}'
    if not ONLY.search(os.path.basename(td)): keep.add(os.path.basename(td)); continue
    os.makedirs(td, exist_ok=True); cases.append((os.path.basename(td), td, v, code))
    if '/' in stand:
        year = dy; key = next(f for f in (f'{here}/../{stand}.key.in', f'{here}/../{stand}.key') if os.path.exists(f))
        if os.path.exists(f'{here}/../{stand}.tre'): shutil.copy(f'{here}/../{stand}.tre', f'{td}/s.tre')
    else:
        c = sqlite3.connect(f'file:{T}/{v}/stands.db?mode=ro', uri=True); key = f'{T}/{v}/{stand}_{regime}.key'
        year = int(dy) + int(c.execute('select INV_YEAR from FVS_STANDINIT_COND where STAND_CN=?', (stand,)).fetchone()[0])
    open(f'{td}/s.key', 'w').write(open(key).read().replace('\r', '').replace('stands.db', 's.db').replace('@DB@', 's.db').replace('@OUTDB@', 'out.db').replace('@OUT@', 'out.db'))
    shutil.copy(f'{T}/{v}/stands.db', f'{td}/s.db'); os.chmod(f'{td}/s.db', 0o644); open(f'{td}/stop', 'w').write(f'{v} {code} {year}')
new = [c[1] for c in cases if not os.path.exists(f'{c[1]}/st_jl.fvs')]
if new: subprocess.run([*JULIA, f'{here}/write_stops.jl', *new], check=True, cwd=here)

tab = []; names = []
for case, td, v, code in cases:
    shutil.rmtree(f'{td}/live', ignore_errors=True); d = f'{td}/live'; os.mkdir(d)
    for f in ('s.key', 's.db', 's.tre'): os.path.exists(f'{td}/{f}') and shutil.copy(f'{td}/{f}', d)
    v_, c_, year = open(f'{td}/stop').read().split()
    rc = run(d, v, '--keywordfile=s.key', f'--stoppoint={code},{year},st.fvs'); st = f'{d}/st.fvs'
    assert rc in (0, 10, 20, 30) and os.path.getsize(st) > 1000, (case, rc)
    a = goes_on(td, v, st); b = goes_on(td, v, f'{td}/st_jl.fvs')
    assert a[0] in (0, 10, 20), (case, a[0]); assert a == b, (case, [x == y for x, y in zip(a, b)])
    gz(case + '.fvs', open(st, 'rb').read())
    if case == WHOLE:
        w = f'{td}/whole'; shutil.rmtree(w, ignore_errors=True); os.mkdir(w)
        for f in ('s.key', 's.db', 's.tre'): os.path.exists(f'{td}/{f}') and shutil.copy(f'{td}/{f}', w)
        assert run(w, v, '--keywordfile=s.key') in (0, 10); a = (a[0], None, rd(f'{w}/s.sum'), {})      # its tables also have the cycles before the stop
        assert a[2] != b[2], 'the stop does not show'
    else: gz(case + '.out', a[1].encode())
    gz(case + '.sum', a[2].encode())
    tab += [f'{case} {t} {h}' for t, h in a[3].items()]; shutil.copy(st, f'{td}/st.fvs'); print(case, a[0], len(a[3]), 'tables', flush=True)
order = [f'{c[0]}_{c[2]}_{c[3]}{c[4]}' for c in (l.split() for l in open(f'{here}/cases.in') if l[0] != '#' and l.strip())]
def renew(f, new):
    "The lines of f, those of the cases run replaced, in the order of cases.in."
    old = [l for l in open(f'{here}/{f}').read().split('\n') if l and l.split()[0] in keep] if keep else []
    open(f'{here}/{f}', 'w').write('\n'.join(sorted(old + [l for l in new if l], key=lambda l: order.index(l.split()[0]))) + '\n')
renew('tables.sha256', tab)
p = subprocess.run([*JULIA, f'{here}/names.jl', *(c[1] for c in cases)], check=True, cwd=here, stdout=subprocess.PIPE)
renew('names.txt', p.stdout.decode().split('\n'))
if 'WORK' not in os.environ: shutil.rmtree(root)
