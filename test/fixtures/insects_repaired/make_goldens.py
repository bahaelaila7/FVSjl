#!/usr/bin/env python3
"""Regenerate the goldens of the repaired insect models (tussock moth, beetle POPDYN, budworm GENDEFOL and SETPRBIO) and of the
models that no FVS program linked in CR (Douglas-fir beetle, cr_*_dfb*) and KT (kt_*).
Run from this directory:  python3 make_goldens.py [/path/to/reference/bin [regular expression of cases]]
Reference: build_reference.sh's FVS<v>_S, FVS with the insect models linked and docs/patches/insects_*.patch applied.
*_ev_<model>: cards of the fire model and of every other extension inside IF … THEN: the activity comes when the event happens, field 1 is its
delay, and the cards of the event CYCLE EQ 9 never act.
*_hosts_<model>* are the variants that have their host tables from data/insect_hosts.csv (docs/patches/insects_hosts.patch), one case for each
variant and model and two with fire. In them, in cr_[34]_dfb* and in kt_[245]_* the TreeSQL gives the trees every species of the variant in turn.
<v>_<n>_<block>[-<setting>].key.in: one stand of ../tiered/<v>/stands.db or ../insects/<v>_stands.db; settings nt NOTRIPLE, nm NUMTRIP 2, th THINBBA, fi SIMFIRE
in cycles 1 and 3, fx the same with the fuel, snag, burn and carbon reports, t5 a 5-year first cycle, t5a 5-year cycles. The budworm's weather files are synthetic: w.dat (statistics and 25 years),
raws.fwx.gz (daily records), state.dat (stands in for the station files that FVS looks for in c:/fvsbin).
Writes <case>.txt.gz, the main report and every other text file of the run with version, date and time masked, and tables.sha256 as in
../insects; its lines `<case> fort.20 <hash>` are the unformatted file of POPDYN's plot points, byte for byte.
The programs FVS<v>_S are built on the sources of the repaired reference (test/harness/sweep/reference)."""
import gzip, os, re, shutil, sqlite3, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
BIN = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.postswap/sweep-final/ref4insS'
import hashlib, struct
ONLY = sys.argv[2] if len(sys.argv) > 2 else ''
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in') and re.search(ONLY, f[:-7]))

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ','.join(r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID')
    h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"): h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:(?:ON|BC) \()?[0-9a-f]{8}', '#', l).rstrip() for l in t.split('\n'))

def stands(v, cn):
    for p in (f'{here}/../insects/{v}_stands.db', f'{here}/../tiered/{v}/stands.db'):
        if os.path.exists(p) and sqlite3.connect(f'file:{os.path.realpath(p)}?mode=ro', uri=True).execute('select 1 from FVS_STANDINIT_COND where stand_cn=?', (cn,)).fetchone(): return p
    raise SystemExit(f'no stand {cn}')

lines = [l for l in open(f'{here}/tables.sha256').read().splitlines() if l.split()[0] not in CASES] if ONLY else []
for case in CASES:
    with tempfile.TemporaryDirectory() as td:
        v = case.split('_')[0]; os.makedirs(f'{td}/run/c:/fvsbin')
        key = open(f'{here}/{case}.key.in').read(); open(f'{td}/run/s.key', 'w').write(key)
        shutil.copy(stands(v, key.split('\n')[1].strip()), f'{td}/run/s.db'); shutil.copy(f'{here}/w.dat', f'{td}/w.dat')
        open(f'{td}/raws.fwx', 'wb').write(gzip.open(f'{here}/raws.fwx.gz').read())
        for s in ('IDAHO', 'MONTANA'): shutil.copy(f'{here}/state.dat', f'{td}/run/c:/fvsbin/{s}.DAT')
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {BIN}/FVS{v}_S --keywordfile=s.key', shell=True, cwd=f'{td}/run',
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20), f'{case}: reference rc {rc}'
        skip = {'s.key', 's.db', 'out.db', 'c:', 's.sum', 's.trl', 'fort.20', 'fort.97'}   # fort.97: the scratch file of the tussock moth, visible only because this build has it on unit 97 instead of 10
        txt = ''.join(f'==== {f}\n' + mask(open(f'{td}/run/{f}', errors='replace').read()) for f in ['s.out'] + sorted(set(os.listdir(f'{td}/run')) - skip - {'s.out'}))
        with open(f'{here}/{case}.txt.gz', 'wb') as f:
            with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(txt.encode())
        if os.path.exists(f'{td}/run/fort.20'): lines.append(f'{case} fort.20 {hashlib.sha256(open(f"{td}/run/fort.20", "rb").read()).hexdigest()}')
        c = sqlite3.connect(f'{td}/run/out.db')
        for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases', 'FVS_Error'}): lines.append(f'{case} {t} {table_hash(c, t)}')
open(f'{here}/tables.sha256', 'w').write('\n'.join(sorted(lines, key=lambda l: l.split()[0]) if ONLY else lines) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
