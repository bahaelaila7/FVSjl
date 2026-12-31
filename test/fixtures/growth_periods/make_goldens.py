#!/usr/bin/env python3
"""Regenerate the growth_periods goldens (GROWTH measurement periods on an inventory with dead trees) from live FVS.
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
<v>_fint7: GROWTH 0 7 0 7 5 (IDG 0, FINT 7, FINTM 5) + 7-year cycles; <v>_idg2: GROWTH 2 5 2 5 5 (IDG/IHTG 2 = no backdating) +
5-year cycles; both on <v>_dead.db, one FIA stand with measured growth and HISTORY 6/8 records added.
Oracle = the shared strict FVS<v>_up. Where that stops on a documented live crash (docs/FVS_SOURCE_BUGS.md: dgdriv.f CSNXX = 0, TT ponderosa
height loss, dbscalib.f:180 LOG(1)/0) the case runs on a private build with those committed patches, floating-point traps off
(GUARD below); dbscalib's 0/0 then stores NULL in FVS_CalibStats.ReadCorMult, where FVSjl writes the 1.0 the formula has for
an uncorrected species: hashed as 1.0 here.
Writes <case>.sum.save and tables.sha256: one line per case x output table with the SHA-256 over the rows ordered by every column
(CaseID excluded); REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
so_smhtgf_percentile, ws_htgf_mahogany_copies, oc_morts_organon_limit."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
GUARD = '/workspace/.fvsup/tmp'     # grow1225/FVS{tt,em,ut} (patched), guarded/FVS<v> (shared oracle), both with notrap.so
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
    order = ','.join(cols)
    sel = ','.join('ifnull(ReadCorMult,1.0)' if k == 'ReadCorMult' else k for k in cols)
    for row in c.execute(f"select {sel} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        shutil.copy(os.path.join(here, f'{v}_dead.db'), td)
        run = lambda cmd: subprocess.run(f'ulimit -c 0; {cmd} --keywordfile={case}.key', shell=True, cwd=td,
                                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        rc = run(f'{ODIR}/FVS{v}_up')
        if rc not in (0, 10, 20):
            out = os.path.join(td, f'{case}.out.db'); os.path.exists(out) and os.remove(out)
            exe = f'{GUARD}/grow1225/FVS{v}' if os.path.exists(f'{GUARD}/grow1225/FVS{v}') else f'{GUARD}/guarded/FVS{v}'
            print(f'# {case}: shared oracle rc {rc}, using {exe}')
            rc = run(f'LD_PRELOAD={GUARD}/notrap/notrap.so {exe}' if 'grow1225' in exe else exe)
        assert rc in (0, 10, 20), f'{case}: oracle rc {rc}'
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        sf, dst = os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save')
        if os.path.exists(sf):                       # NOTREES probes without ECHOSUM write no .sum
            new = open(sf).read()
            if not (os.path.exists(dst) and rows(open(dst).read()) == rows(new)):
                open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs - {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
