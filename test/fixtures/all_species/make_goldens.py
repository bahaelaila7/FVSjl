#!/usr/bin/env python3
"""Regenerate the goldens of the faults that stands with every species of a variant showed (item 129).
Run from this directory:  python3 make_goldens.py [regular expression of cases]
<v>_<what>.key.in is one stand of ../tiered/<v>/stands.db; in most of them the TreeSQL gives the trees every species in turn.
Reference: FVS<v>_up. Some cases need a repaired program, built from copies of the sources with the patches named (REF below):
on_fire (docs/patches/on_plantation_fire.patch), oc_2000, op_2000 (organon_maxtre.patch), oc_ntrip, op_ntrip (organon_maxtre.patch and
organon_tripling.patch, ../ocop_numtrip/build_oracle.sh); FVSon_up, FVSoc_up and FVSop_up stop with SIGFPE or write past their arrays.
Writes <case>.txt.gz, the main report with version, date and time masked, and tables.sha256 as in ../insects.
The values of CA, OC and OP are those of the repaired reference (test/harness/sweep/reference)."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
UP = '/workspace/.fvsup/oracles/FVS%s_up'; REP = '/workspace/.fvsup/tmp/ins1228/rep129/'
ORGT = '/workspace/.fvsup/tmp/orgt1228/FVS%s_orgt'
REF = {'on_fire': REP + 'FVSon_r', 'oc_2000': REP + 'FVSoc_3000', 'op_2000': ORGT % 'op', 'oc_ntrip': ORGT % 'oc', 'op_ntrip': ORGT % 'op'}
ONLY = sys.argv[1] if len(sys.argv) > 1 else ''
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

lines = [l for l in open(f'{here}/tables.sha256').read().splitlines() if l.split()[0] not in CASES] if ONLY else []
for case in CASES:
    v = case.split('_')[0]
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/{case}.key.in', f'{td}/s.key'); shutil.copy(f'{here}/../tiered/{v}/stands.db', f'{td}/s.db')
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {REF.get(case) or UP % v} --keywordfile=s.key', shell=True, cwd=td,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20, 30), f'{case}: reference rc {rc}'
        assert sqlite3.connect(f'{td}/out.db').execute("select count(*) from sqlite_master where name like 'FVS_Summary%'").fetchone()[0], f'{case}: no FVS_Summary'
        with open(f'{here}/{case}.txt.gz', 'wb') as f:
            with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(mask(open(f'{td}/s.out', errors='replace').read()).encode())
        c = sqlite3.connect(f'{td}/out.db')
        for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases', 'FVS_Error'}): lines.append(f'{case} {t} {table_hash(c, t)}')
open(f'{here}/tables.sha256', 'w').write('\n'.join(sorted(lines, key=lambda l: l.split()[0])) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
