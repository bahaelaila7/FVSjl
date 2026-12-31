#!/usr/bin/env python3
"""Regenerate the CFIM goldens (USECFIM / CFIMCALC, test/integration/test_cfim.jl).
Run from this directory:  python3 make_goldens.py [oracle dir of bc and on [oracle dir of the other variants]]
bc and on need FVS<v>_cfim: the strict build with docs/patches/livecrash_cfim.patch. The shared FVS<v>_up stop at the USECFIM card
(its echo) and take the seed of the ignition integral from the clock. To build them, apply the patch to the strict sources, compile
fire/cfim/*.cpp (g++-16 -fPIC -DANSI -DCMPgcc -Dunix) and metric/fire/base/fmin.f like the rest of the variant and link again.
Each case <name>.key.in (variant = the name's prefix) runs with {bc,on}_stands.db (make_stands.py) and ../kwmethods/{ie,cr,sn}_stands.db;
@OUT@ is the output database. Writes <case>.sum.save and tables.sha256 (one line per case x output table but FVS_Cases: SHA-256
over the rows ordered by every column, CaseID excluded, FVS_Error in rowid order; REAL as big-endian IEEE-754 double hex, INTEGER
decimal, TEXT verbatim, NULL 'N'; 'absent' without the table). cfimdebug.save: the CFIMdebug.txt of every case
that writes one. kernel.save: see kernel_harness.cpp.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
fmsvl2_arguments, metric_fmpofl_cond_moisture."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
CDIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/cfim1225/bin'
ODIR = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/oracles'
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
    q = ','.join(f'"{x}"' for x in cols)           # FVS_DM_Sz_Sum_Metric has a column 0-5cm
    order = 'rowid' if table == 'FVS_Error' else q
    for row in c.execute(f"select {q} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []; debug = ''
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        shutil.copy(os.path.join(here if v in ('bc', 'on') else os.path.join(here, '..', 'kwmethods'), f'{v}_stands.db'), td)
        dbg = os.path.join(td, 'CFIMdebug.txt')
        if os.path.exists(dbg): os.remove(dbg)
        exe = f'{CDIR}/FVS{v}_cfim' if v in ('bc', 'on') and os.path.exists(f'{CDIR}/FVS{v}_cfim') else f'{ODIR}/FVS{v}_up'
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 300 {exe} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20, 30), f'{case}: oracle rc {r.returncode}'
        if os.path.exists(dbg): debug += f'== {case}\n' + open(dbg).read()
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        sf, dst = os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save')
        if os.path.exists(sf):
            new = open(sf).read()
            if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
                open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
open(os.path.join(here, 'cfimdebug.save'), 'w').write(debug)
print(len(CASES), 'cases', len(lines), 'tables')
