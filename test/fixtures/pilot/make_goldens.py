#!/usr/bin/env python3
"""Regenerate the goldens of the stands on which the pilot of the final sweep (December 2026) found a fault.
Run from this directory:  python3 make_goldens.py [regular expression of cases]
<v>_<n>.key.in is one stand of stands.db.gz with a random mix of keywords; README.md names the fault each case showed.
Reference: the program of the variant with the repairs of docs/patches, without which some of these runs stop or read unset memory
($FVS_REPAIRED, the second reference of the final sweep: docs/testing/FINAL_SWEEP.md).
Writes <case>.txt.gz, the main report with version, date and time masked, and tables.sha256 as in ../insects."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
here = os.path.dirname(os.path.abspath(__file__))
REF = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/ref4') + '/FVS%s'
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

def run(case):
    v = case.split('_')[0]; lines = []
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/{case}.key.in', f'{td}/s.key')
        with gzip.open(f'{here}/stands.db.gz') as g, open(f'{td}/stands.db', 'wb') as f: shutil.copyfileobj(g, f)
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {REF % v} --keywordfile=s.key', shell=True, cwd=td,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20, 30), f'{case}: reference rc {rc}'
        with open(f'{here}/{case}.txt.gz', 'wb') as f:
            with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(mask(open(f'{td}/s.out', errors='replace').read()).encode())
        c = sqlite3.connect(f'{td}/out.db')
        for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases', 'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
    return lines

if __name__ == '__main__':
    lines = [l for l in open(f'{here}/tables.sha256').read().splitlines() if l.split()[0] not in CASES] if ONLY else []
    with ThreadPoolExecutor(4) as p:
        for l in p.map(run, CASES): lines += l
    open(f'{here}/tables.sha256', 'w').write('\n'.join(sorted(lines, key=lambda l: l.split()[0])) + '\n')
    print(len(CASES), 'cases', len(lines), 'tables')
