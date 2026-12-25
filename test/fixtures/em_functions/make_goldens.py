#!/usr/bin/env python3
"""Regenerate the event-monitor function goldens from the strict live oracles (FVS<v>_up). Run from this directory:
    python3 make_goldens.py [/path/to/oracle/dir]
Each case <name>.key.in (variant = the name's prefix) runs with its <name>.tre; @OUT@ is the output database. Writes
<case>.sum.save and tables.sha256: one line per case x table with the SHA-256 over the table's rows — FVS_Compute and
FVS_Summary by Year, FVS_Error in written (rowid) order — every column but CaseID; REAL as big-endian IEEE-754 double
hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated; 'absent' when the case writes
no such table. test/integration/test_em_functions.jl hashes FVSjl the same way."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = ['sn_alg', 'sn_err', 'sn_args', 'sn_sumstat', 'sn_dist', 'sn_ffe', 'ie_ffe', 'ie_clim', 'sn_snags', 'ie_snags', 'sn_sstage', 'sn_sstage_off',
         'sn_vars', 'ie_bio', 'bm_econ', 'sn_spm', 'sn_spm2', 'ie_spm', 'ie_spm2', 'ne_spm', 'sn_parms', 'oc_org', 'op_org', 'oc_org40', 'op_org40', 'oc_h40w', 'op_h40w', 'sn_algnum', 'sn_algexp']
# sn_algnum: exponent numbers crash the strict build (algcmp.f READ of "1E-1.") ⇒ the private patched oracle
# (docs/patches/algcmp_number_read.patch; /workspace/.fvsup/tmp/algfix/build.sh sn).
PRIVATE = {'sn_algnum': '/workspace/.fvsup/tmp/algfix/sn/FVSsn_algfix'}
TABLES = [('FVS_Compute', 'Year'), ('FVS_Summary', 'Year'), ('FVS_Error', 'rowid')]

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

here = os.path.dirname(os.path.abspath(__file__))
lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        shutil.copy(os.path.join(here, f'{case}.tre'), td)
        subprocess.run(f'ulimit -c 0; {PRIVATE.get(case, f"{ODIR}/FVS{v}_up")} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # keep the committed .sum.save when only the run date/time header changed
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        new, dst = open(os.path.join(td, f'{case}.sum')).read(), os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
            open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
