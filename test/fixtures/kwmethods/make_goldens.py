#!/usr/bin/env python3
"""Regenerate the kwmethods goldens from the strict live oracles (FVS<v>_up).
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Each case <name>.key.in (variant = the name's prefix) runs with this directory's input databases (<v>_stands.db, read by
DSNin); @OUT@ is the output database. Writes <case>.sum.save, tables.sha256 (one line per case x output table but FVS_Cases:
SHA-256 over the rows ordered by every column, CaseID excluded, FVS_Error in rowid order; REAL as big-endian IEEE-754 double
hex, INTEGER decimal, TEXT verbatim, NULL 'N'; 'absent' without the table) and, for the COVER cases, <case>.cover.save: the
CVOUT tables from x.out (page heads, STAND ID lines and blank lines dropped, right-trimmed) followed by the CVNOHEAD records
of fort.47. test/integration/test_kwmethods.jl reads FVSjl the same way.
The NOTRAP cases stop the trapping oracle (SIGFPE: an underflow in SNAGBRK, fmin.f:540-560; FUELPOOL by species group leaves an
integer in a REAL array, fmcwd.f / fmcba.f), so they run with the traps off: LD_PRELOAD of a library whose
_gfortran_set_fpe does nothing ($NOTRAP).  docs/FVS_SOURCE_BUGS.md, "Species groups on the fire model's snag keywords".
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
fmsvl2_arguments, ws_htgf_mahogany_copies, fmin_snag_keywords_species_group, metric_dbsmis_begin, opexpn_iseqdn, fvs_tree_values_of_earlier_stand (ci_carrypct)."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

NOTRAP = {f'{v}_{c}' for v in ('sn', 'ie', 'wc') for c in ('spfcode', 'spfpool')} | {'ie_spfgrp15', 'ie_spfblk50'}
NOTRAP_SO = os.environ.get('NOTRAP', '/workspace/.fvsup/tmp/notrap/notrap.so')

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    q = ','.join(f'"{x}"' for x in cols)           # FVS_DM_Sz_Sum_Metric has a column 0-5cm
    order = 'rowid' if table == 'FVS_Error' else q
    for row in c.execute(f"select {q} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def cover(txt):                                    # every CVOUT table, up to the next page head or keyword listing
    out, on = [], False
    for l in (l.rstrip() for l in txt.replace('\x0c', '\n').split('\n')):
        if re.match(r'^-{40,}  (CANOPY COVER STAT|SHRUB MODEL CALIB|SHRUB STATISTICS|CANOPY AND SHRUBS|SHRUB-SMALL CON)', l): on = True
        elif 'FOREST VEGETATION SIMULATOR' in l or 'OPTIONS SELECTED BY INPUT' in l or l.startswith('Structural statistics'): on = False
        if on and l and not l.startswith('STAND ID:'): out.append(l)
    return out

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        for f in os.listdir(here):
            f.endswith('.db') and shutil.copy(os.path.join(here, f), td)
        pre = f'LD_PRELOAD={NOTRAP_SO} ' if case in NOTRAP else ''
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; {pre}timeout 300 {ODIR}/FVS{v}_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20, 30), f'{case}: oracle rc {r.returncode}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        sf, dst = os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save')
        if os.path.exists(sf):                       # NOTREES probes without ECHOSUM write no .sum
            new = open(sf).read()
            if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
                open(dst, 'w').write(new)
        cv = cover(open(os.path.join(td, f'{case}.out'), errors='replace').read())
        f47 = os.path.join(td, 'fort.47')
        if os.path.exists(f47): cv += [l.rstrip() for l in open(f47)]; os.remove(f47)
        if cv: open(os.path.join(here, f'{case}.cover.save'), 'w').write('\n'.join(cv) + '\n')
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
