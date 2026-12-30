#!/usr/bin/env python3
"""Regenerate the goldens of test/integration/test_fires.jl (several SIMFIREs, PILEBURN + SIMFIRE, FUELMODL / DEFULMOD records).
Run from this directory:  python3 make_goldens.py [oracle dir]     (default: the strict oracles FVS<v>_up)
Each case <name>.key.in (variant = the name's prefix) runs with so_stands.db here or ../kwmethods/<v>_stands.db; @OUT@ is the output
database. Writes <case>.sum.save and tables.sha256 in the format of ../cfim/make_goldens.py.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
esuckr_ht2td_unset, fmkill_sprout_age, so_first_cycle_decayx."""
import hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    q = ','.join(f'"{x}"' for x in cols)
    order = 'rowid' if table == 'FVS_Error' else q
    for row in c.execute(f"select {q} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        db = f'{v}_stands.db'
        own = os.path.join(here, db)
        shutil.copy(own if os.path.exists(own) else os.path.join(here, '..', 'kwmethods', db), td)
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 60 {ODIR}/FVS{v}_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20, 30), f'{case}: oracle rc {r.returncode}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        new, dst = open(os.path.join(td, f'{case}.sum')).read(), os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
            open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
