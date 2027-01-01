#!/usr/bin/env python3
"""Regenerate the FIAVBC goldens from the strict live oracles (FVS<v>_up).
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Each case <name>.key.in (variant = the name's prefix) runs with its <name>.tre when present and its <name>.stand.db
(DSNin, made by make_stand_dbs.py) when present; @OUT@ is the output database. Writes <case>.sum.save and tables.sha256:
one line per case x output table (every table the oracle writes but FVS_Cases, and FVS_Error) with the SHA-256 over the
table's rows ordered by every column (CaseID excluded) — FVS_Error in its INSERT (rowid) order; REAL as big-endian
IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows newline-terminated; 'absent'
when the case writes no such table. test/integration/test_fiavbc.jl hashes FVSjl the same way.
Oracle exit codes 0/10 (warnings) are kept (20 for the BC/ON FVS01 cases and ie_m, ie_m2).
The NOTRAP cases (several stands in one run, FIAVBC in some of them) stop the trapping oracle (SIGFPE in gradd.f, cuts.f, stats.f
or fvs.f), so they run with the traps off: LD_PRELOAD of a library whose _gfortran_set_fpe does nothing ($NOTRAP).
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
triple_biomass_slot, organon_cubsaw_carb_subscript, vols_scfv_earlier_stand, so_smhtgf_percentile, so_first_cycle_decayx, opexpn_iseqdn."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
# Every variant, BC included, uses the strict FVS<v>_up (FVSbc_up writes the metric DB tables; the old private
# FVSbc_dbfix is stale: 1-ULP TreeList_Metric drift vs FVSbc_up, which FVSjl matches).
ORACLE = {}
STRICT = '/workspace/.fvsup/tmp/strict'
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

# Species without a carbon factor (SO 478, AK LS): CARBFACTOR is a local that is never set (upstream issue 111), so the columns
# made with it hold whatever was in memory. They are left out of the hashes of these cases, in test_fiavbc.jl too.
NOCARB = {'so_r5', 'so_r7', 'so_all', 'so_mb'}
CARB = {'CarbFrac', 'MerchCarb', 'SawCarb', 'RMerchCarb', 'RSawCarb'}
NOTRAP = NOCARB | {'ak_m', 'ec_m', 'ec_m2', 'ie_m', 'ie_m2', 'oc_m', 'op_m', 'wc_m', 'so_def', 'so_f'}
NOTRAP_SO = os.environ.get('NOTRAP', '/workspace/.fvsup/tmp/notrap/notrap.so')

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, skip=()):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID' and r[1] not in skip]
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
        for ext in ('.tre', '.stand.db'):
            f = os.path.join(here, case + ext)
            os.path.exists(f) and shutil.copy(f, td)
        exe = ORACLE.get(v, f'{ODIR}/FVS{v}_up')
        pre = f'LD_PRELOAD={NOTRAP_SO} ' if case in NOTRAP else ''
        r = subprocess.run(f'ulimit -c 0; ulimit -f 200000; {pre}timeout 300 {exe} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # bc_proc, on_proc: these programs refuse FIAVBC and the VBC*DB records with FVS01 (exit 20); the stand runs without them
        assert r.returncode in ((0, 10, 20) if case in ('bc_proc', 'on_proc', 'ie_m', 'ie_m2') else (0, 10)), f'{case}: oracle rc {r.returncode}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        new = open(os.path.join(td, f'{case}.sum')).read()
        dst = os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
            open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t, CARB if case in NOCARB else ())}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
# nvbc_drv.f: NVBC called directly (the 4-digit-species VOLEQ path no FVS build reaches), linked against the objects of
# the strict SN oracle (main.o replaced by the driver); its output (hex REALs) is nvbc_drv.golden.
with tempfile.TemporaryDirectory() as td:
    objs = sorted(os.path.join(STRICT, 'work/sn/obj', f) for f in os.listdir(os.path.join(STRICT, 'work/sn/obj'))
                  if f.endswith('.o') and f != 'main.o')
    subprocess.run(['gfortran-16', '-c', '-std=legacy', '-w', os.path.join(here, 'nvbc_drv.f'), '-o', f'{td}/drv.o'], check=True)
    subprocess.run(['gfortran-16', '-o', f'{td}/drv', f'{td}/drv.o', *objs, f'{STRICT}/shims/isoc23_shim.o',
                    '-lpthread', '-ldl'], check=True)
    out = subprocess.run(f'ulimit -c 0; {td}/drv', shell=True, check=True, capture_output=True, text=True).stdout
    open(os.path.join(here, 'nvbc_drv.golden'), 'w').write(out)
# ecoprov_drv.f: NVB_EcoProv for every region, forest and district, and NVB_AvgCR for every division.
with tempfile.TemporaryDirectory() as td:
    subprocess.run(['gfortran-16', '-c', '-std=legacy', '-w', os.path.join(here, 'ecoprov_drv.f'), '-o', f'{td}/drv.o'], check=True)
    subprocess.run(['gfortran-16', '-o', f'{td}/drv', f'{td}/drv.o', *objs, f'{STRICT}/shims/isoc23_shim.o',
                    '-lpthread', '-ldl'], check=True)
    out = subprocess.run(f'ulimit -c 0; {td}/drv', shell=True, check=True, capture_output=True, text=True).stdout
    open(os.path.join(here, 'ecoprov_drv.golden'), 'w').write(out)
print('\n'.join(lines))
