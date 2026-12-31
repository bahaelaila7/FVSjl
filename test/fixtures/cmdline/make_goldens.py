#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_cmdline.jl: the command line, the stop points and the restart of FVS.
Run from this directory:  python3 make_goldens.py [/path/to/oracles]     (a folder of FVS<v>_up)
<case>.key.in: stands of ../tiered/<v>/stands.db (copied as s.db).
The goldens come from the repaired reference (test/harness/sweep/reference), its programs as FVS<v>_up. It changes the keyword file name of plain.key in
commands.txt.gz (D17 in docs/FVS_SOURCE_BUGS.md) and the fire of ie_fire (esfltr_last_plot).
Writes, with version, date and time masked,
  <case>.out.gz .sum.gz .trl.gz .scr.gz    report, summary, tree lists and terminal text of the run without a stop
  tables.sha256                            its output tables (as in ../whole_runs)
  stops.txt.gz                             for each STOPS entry: exit status and terminal text of the stopped run and of the restarted one, and whether the
                                           files of the two together have the lines of the run without a stop (FVS loses some of its state, see
                                           docs/FVS_SOURCE_BUGS.md); then the hash of its report, where they do
  commands.txt.gz                          exit status and terminal text of the COMMANDS, and the files they leave"""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
BIN = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
STOPS = [l.split() for l in open(f'{here}/stops.in') if l.strip() and l[0] != '#']
COMMANDS = [l.rstrip('\n').split('|') for l in open(f'{here}/commands.in') if l.strip() and l[0] != '#']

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
def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION [0-9a-f]{8}| \d{8}(?= +\d+ *$)', '#', l).rstrip() for l in t.split('\n'))
def rd(f): return mask(open(f, errors='replace').read()) if os.path.exists(f) else ''
def gz(name, text):
    with open(f'{here}/{name}.gz', 'wb') as f:
        with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(text.encode())
def run(td, v, args, ask=''):
    p = subprocess.run([ 'bash', '-c', 'ulimit -c 0; ulimit -f 200000; exec timeout 100 "$@"', 'x', f'{BIN}/FVS{v}_up'] + args, cwd=td, input=ask.encode(), capture_output=True)
    # the heading before the questions has two zero bytes for the variant (not in ON): FVSjl prints its code
    return p.returncode, mask(p.stdout.decode(errors='replace').replace('\0\0 FVS ', v.upper() + ' FVS ').replace('\0', '')), p.stderr.decode(errors='replace')
def setup(td, case, name='s.key'):
    v = case.split('_')[0]
    os.makedirs(os.path.dirname(f'{td}/{name}') or td, exist_ok=True)
    shutil.copy(f'{here}/{case}.key.in', f'{td}/{name}'); shutil.copy(f'{here}/../tiered/{v}/stands.db', f'{td}/s.db'); os.chmod(f'{td}/s.db', 0o644)
    return v
def srt(t): return sorted(t.split('\n'))
def misplaced(o):
    # after a restart FVS prints the regeneration reports of all stored stands under the first one (they are on one scratch file); FVSjl prints each under its own
    own = None; nxt = False
    for l in o.split('\n'):
        nxt |= 'REGENERATION ESTABLISHMENT MODEL' in l
        m = re.search(r'STAND ID: +(\S+) +(MGMT|MANAGEMENT)', l)
        if m and nxt and m[1] != own: return True
        if m: nxt = False; own = m[1]
    return False

full = {}; tab = []
for case in sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in')):
    with tempfile.TemporaryDirectory() as td:
        v = setup(td, case); rc, scr, _ = run(td, v, ['--keywordfile=s.key'])
        assert rc in (0, 10, 20), f'{case}: {rc}'
        t = tables(f'{td}/out.db'); full[case] = (rd(f'{td}/s.out'), rd(f'{td}/s.sum'), rd(f'{td}/s.trl'), t)
        gz(case + '.scr', f'{rc}\n{scr}')
        for x, k in zip(full[case], ('out', 'sum', 'trl')): gz(f'{case}.{k}', x)
        tab += [f'{case} {k} {h}' for k, h in t.items()]
open(f'{here}/tables.sha256', 'w').write('\n'.join(tab) + '\n')

L = []
for case, code, year in STOPS:
    with tempfile.TemporaryDirectory() as td:
        v = setup(td, case)
        rc1, scr1, _ = run(td, v, ['--keywordfile=s.key', f'--stoppoint={code},{year},st.fvs'])
        rc2, scr2, _ = run(td, v, ['--restart=st.fvs'])
        o, s, tr = (rd(f'{td}/s.{k}') for k in ('out', 'sum', 'trl')); F = full[case]
        same = [srt(o) == srt(F[0]), s == F[1], srt(tr) == srt(F[2]), tables(f'{td}/out.db') == F[3]]
        L += [f'$ {case} {code} {year}', f'rc {rc1} {rc2}', 'same ' + ' '.join(str(int(x)) for x in same), 'out ' + (hashlib.sha256(o.encode()).hexdigest() if same[0] and not misplaced(o) else '-'),
              '<', scr1.rstrip('\n'), '>', scr2.rstrip('\n')]
        print(case, code, year, rc1, rc2, same, 'lost', len(srt(F[0])) - len(srt(o)))
gz('stops.txt', '\n'.join(L) + '\n')

L = []
for case, key, args, ask in COMMANDS:
    with tempfile.TemporaryDirectory() as td:
        v = setup(td, case, key); before = set(os.listdir(td))
        rc, scr, err = run(td, v, args.split(' ') if args else [], ask.replace('\\n', '\n'))
        if 'Fortran runtime error' in err: scr = 'Fortran runtime error'
        files = sorted(f for f in os.listdir(td) if f not in before and not f.startswith('fort.') and f != 'FVS_Data.db')
        L += [f'$ {case}|{key}|{args}|{ask}', f'rc {rc}', 'files ' + ' '.join(files), scr.rstrip('\n')]
        print(args, ask, rc, files)
gz('commands.txt', '\n'.join(L) + '\n')
