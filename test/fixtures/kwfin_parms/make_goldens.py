#!/usr/bin/env python3
"""Regenerate the activity-keyword PARMS goldens from the strict live oracles (FVS<v>_up). Run from this directory:
    python3 make_goldens.py [/path/to/oracle/dir]
Each case <name>.key.in (variant = the name's prefix) runs with its <name>.tre; @OUT@ is the output database. Writes
<case>.sum.save and tables.sha256: one line per case x output table (every table the oracle writes but FVS_Cases, and FVS_Error) with the SHA-256 over the table's rows ordered by every
column (CaseID excluded); REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields
'|'-joined, rows '\\n'-terminated; 'absent' when the case writes no such table. test/integration/test_kwfin_parms.jl
hashes FVSjl the same way. A PARMS keyword must supply every parameter its consumer reads: a short list leaves the
consumer's PRM uninitialised and the strict oracles trap (SIGFPE)."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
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
    for row in c.execute(f"select {','.join(cols)} from {table} order by {','.join(cols)}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        shutil.copy(os.path.join(here, f'{case}.tre'), td)
        r = subprocess.run(f'ulimit -c 0; {ODIR}/FVS{v}_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode == 0, f'{case}: oracle rc {r.returncode}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        new, dst = open(os.path.join(td, f'{case}.sum')).read(), os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
            open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
