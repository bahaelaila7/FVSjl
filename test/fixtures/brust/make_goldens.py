#!/usr/bin/env python3
"""Regenerate the BRUST goldens from FVS<v>s, the strict oracle relinked with the wpbr sources (build_oracle.sh <v> <dir>).
Run from this directory:  python3 make_goldens.py <dir of FVSies FVScrs FVSsos>
Each case <v>_<name>.key.in runs with <v>_stands.db (read by DSNin) and the canker file named in it; @OUT@ is the output
database. Writes tables.sha256: one line per case x output table but FVS_Cases, hashed as in ../kwmethods/make_goldens.py.
test/integration/test_brust.jl reads FVSjl the same way."""
import hashlib, os, shutil, sqlite3, struct, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1])

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256(); q = ','.join(f'"{x}"' for x in cols)
    for row in c.execute(f"select {q} from {table} order by {'rowid' if table == 'FVS_Error' else q}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []; cases = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))
for case in cases:
    with tempfile.TemporaryDirectory() as td:
        for f in os.listdir(here):
            if f.endswith(('.db', '.can')): shutil.copy(os.path.join(here, f), td)
        open(f'{td}/{case}.key', 'w').write(open(f'{here}/{case}.key.in').read().replace('@OUT@', 'out.db'))
        r = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 60 {odir}/FVS{case.split('_')[0]}s --keywordfile={case}.key",
                           shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20), f'{case}: rc {r.returncode}'
        c = sqlite3.connect(f'{td}/out.db')
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        lines += [f'{case} {t} {table_hash(c, t)}' for t in sorted(tabs | {'FVS_Error'})]
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print(len(cases), 'cases', len(lines), 'tables')
