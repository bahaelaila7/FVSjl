#!/usr/bin/env python3
"""Regenerate the goldens of the stands on which the trial of the final sweep (December 2026) found a fault of FVSjl.
Run from this directory:  python3 make_goldens.py [regular expression of cases]
cases.tsv has for each case its variant, the reference (live: the shared oracle; ref: the program with the patches of test/harness/sweep/reference, see test/harness/sweep/sweep.py)
and the stop point, if the run is stopped and restarted. <case>.key.in is the keyword file, <case>.<name>.in another input file, stands.db.gz the stands.
Writes digests.sha256: a line for each table (the rows sorted, without CaseID) and each other output file (what differs between any two runs masked by sweep.plain)."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here + '/../../harness/sweep'); sys.dont_write_bytecode = True
import sweep
ONLY = sys.argv[1] if len(sys.argv) > 1 else ''
CASES = [c for c in (l.rstrip('\n').split('\t') for l in open(here + '/cases.tsv') if not l.startswith('#')) if re.search(ONLY, c[0])]
INPUT = {'s.key', 's.tre', 'stands.db', 'stop.rst', 'out.db', 'fort.2', 'fort.13'}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ','.join(f'"{r[1]}"' for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID'); h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"): h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def run(c):
    case, v, ref, stop = c[:4]; out = []
    with tempfile.TemporaryDirectory() as d:
        for f in os.listdir(here):
            if f.startswith(case + '.') and f.endswith('.in'): n = f[len(case) + 1:-3]; shutil.copy(f'{here}/{f}', f"{d}/{'s.key' if n == 'key' else n}")
        given = set(os.listdir(d)) | INPUT
        with gzip.open(f'{here}/stands.db.gz') as g, open(f'{d}/stands.db', 'wb') as f: shutil.copyfileobj(g, f)
        exe = (sweep.ORACLES + '/FVS%s_up' if ref == 'live' else sweep.REPAIRED + '/FVS%s') % v.lower()
        rc, why = sweep.fvs(exe, d, dict(stop=[int(x) for x in stop.split(',')]) if stop else {}, 60); assert rc is not None, (case, why); out.append(f'{case} exit {rc}')
        for f in sorted(set(os.listdir(d)) - given):
            if stop and f == 's_genrpt.txt' or f.endswith('_RegenRpt.txt') and os.path.getsize(f'{d}/{f}') == 0: continue
            if f == 's.trl' and len(sweep.list_units(open(d + '/s.key').read())) > 1: continue
            out.append(f"{case} {f} {hashlib.sha256(chr(10).join(sweep.plain(open(f'{d}/{f}', errors='replace').read())).encode()).hexdigest()}")
        if os.path.exists(d + '/out.db'):
            c = sqlite3.connect(d + '/out.db')
            for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}): out.append(f'{case} {t} {table_hash(c, t)}')
            c.close()
    return out

if __name__ == '__main__':
    names = {c[0] for c in CASES}; lines = [l for l in open(here + '/digests.sha256').read().splitlines() if l.split()[0] not in names] if ONLY else []
    with ThreadPoolExecutor(2) as p:
        for l in p.map(run, CASES): lines += l
    open(here + '/digests.sha256', 'w').write('\n'.join(sorted(lines, key=lambda l: l.split()[0])) + '\n'); print(len(CASES), 'cases,', len(lines), 'digests')
