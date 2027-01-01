#!/usr/bin/env python3
"""Regenerate the kwfields goldens (keyword / database fields) from the strict live oracles (FVS<v>_up).
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Each case <v>_<name>.key.in runs with <case>.tre or else the shared <v>.tre, <case>.inp (ORGANON INPFILE) and <case>.db or else
<v>_stands.db (copied as stands.db, read by DSNin); @OUT@ is the output database. Writes <case>.sum.save and tables.sha256: one line per case x output
table (every table the oracle writes but FVS_Cases, and FVS_Error) with the SHA-256 over the table's rows ordered by every
column (CaseID excluded) - FVS_Error in its INSERT (rowid) order; REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT
verbatim, NULL 'N'; fields '|'-joined, rows newline-terminated; 'absent' when the case writes no such table.
test/integration/test_kwfields.jl hashes FVSjl the same way. Oracle exit codes 0/10/20 (warnings / FVS01) are kept.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
so_smhtgf_percentile, morts_mortmult_species_group, opexpn_iseqdn, opnewc_short_parms_lists."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ['"%s"' % r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    order = 'rowid' if table == 'FVS_Error' else ','.join(cols)
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        for src, dst in ((f'{v}.tre', f'{case}.tre'), (f'{case}.tre', f'{case}.tre'), (f'{case}.inp', f'{case}.inp'),
                         (f'{v}_stands.db', 'stands.db'), (f'{case}.db', 'stands.db')):
            os.path.exists(os.path.join(here, src)) and shutil.copy(os.path.join(here, src), os.path.join(td, dst))
        r = subprocess.run(f'ulimit -c 0; {ODIR}/FVS{v}_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20), f'{case}: oracle rc {r.returncode}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        sf, dst = os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save')
        if os.path.exists(sf):                       # NOTREES probes without ECHOSUM write no .sum
            new = open(sf).read()
            if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
                open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
