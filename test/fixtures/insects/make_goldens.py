#!/usr/bin/env python3
"""Regenerate the insects goldens (Douglas-fir beetle, mountain pine beetle, western spruce budworm DEFOL).
Run from this directory:  python3 make_goldens.py [/path/to/reference/bin]
The released FVS links stubs (ex*.f) for these models, so the oracle is build_reference.sh's FVS<v>s: today's sources with the insect
models of the last source lists that had them (bin/FVS<v>x_sourceList.txt at bebb2771), static locals.
<v>_<stand>_<block>[-<setting>].key.in: the stand of ../tiered/<v>/stands.db (UT, CR: <v>_stands.db here) + one insect block; settings nt NOTRIPLE, th THINBBA,
fi SIMFIRE in cycles 1 and 3, t5 a 5-year first cycle, mi introduced mistletoe, mifi both, au2 THINAUTO in cycle 2.
Writes <case>.sum.save and tables.sha256: one line per case x output table with the SHA-256 over the rows ordered by every column
(CaseID excluded); REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile
BIN = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/insref/bin'
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ','.join(r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID')
    h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        if not os.path.exists(f'{td}/{v}.db'): os.symlink(next(p for p in (f'{here}/{v}_stands.db', os.path.realpath(f'{here}/../tiered/{v}/stands.db')) if os.path.exists(p)), f'{td}/{v}.db')
        key = open(f'{here}/{case}.key.in').read().replace('@OUT@', f'{case}.out.db').replace('@IN@', f'{v}.db')
        open(f'{td}/{case}.key', 'w').write(key)
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 60 {BIN}/FVS{v}s --keywordfile={case}.key', shell=True, cwd=td,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20), f'{case}: reference rc {rc}'
        rows = [l for l in open(f'{td}/{case}.sum').read().splitlines() if re.match(r'^(19|20)\d\d ', l)]
        open(f'{here}/{case}.sum.save', 'w').write('\n'.join(rows) + '\n')
        c = sqlite3.connect(f'{td}/{case}.out.db')
        for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases', 'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(f'{here}/tables.sha256', 'w').write('\n'.join(lines) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
