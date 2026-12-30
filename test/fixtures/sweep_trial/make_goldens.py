#!/usr/bin/env python3
"""Regenerate the goldens of the stands on which the trial of the final sweep (December 2026) found a fault of FVSjl.
Run from this directory:  python3 make_goldens.py [regular expression of cases]
cases.tsv has for each case its variant, the reference (live: the shared oracle; ref: the program with the patches of test/harness/sweep/reference, see test/harness/sweep/sweep.py; ins: the same with the insect models, FVS_INSECTS)
and the stop point, if the run is stopped and restarted. <case>.key.in is the keyword file, <case>.<name>.in another input file, stands.db.gz the stands.
Writes digests.sha256: a line for each table of out.db, or of another <file>.db/ (the rows sorted, without CaseID), and each other file that sweep.outputs names, with the lines that sweep.lines keeps; "excused" for a file that FVSjl need not write (sweep.excused), "units" for the tree lists of two units in one file (sweep.one_unit)."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here + '/../../harness/sweep'); sys.dont_write_bytecode = True
import sweep
ONLY = sys.argv[1] if len(sys.argv) > 1 else ''
CASES = [c for c in (l.rstrip('\n').split('\t') for l in open(here + '/cases.tsv') if not l.startswith('#')) if re.search(ONLY, c[0])]
INPUT = {'s.key', 's.tre', 'stands.db', 'stop.rst', 'out.db'}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ','.join(f'"{r[1]}"' for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID'); h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"): h.update(('|'.join(field(v) for v in row) + '\n').encode('latin-1'))
    return h.hexdigest()

def run(c):
    case, v, ref, stop = c[:4]; out = []
    with tempfile.TemporaryDirectory() as d:
        for f in os.listdir(here):
            if f.startswith(case + '.') and f.endswith('.in'): n = f[len(case) + 1:-3]; shutil.copy(f'{here}/{f}', f"{d}/{'s.key' if n == 'key' else n}")
        given = set(os.listdir(d)) | INPUT
        with gzip.open(f'{here}/stands.db.gz') as g, open(f'{d}/stands.db', 'wb') as f: shutil.copyfileobj(g, f)
        exe = (sweep.ORACLES + '/FVS%s_up' if ref == 'live' else (sweep.INSECTS if ref == 'ins' else sweep.REPAIRED) + '/FVS%s') % v.lower()
        rc, why = sweep.fvs(exe, d, dict(stop=[int(x) for x in stop.split(',')]) if stop else {}, 60); assert rc is not None, (case, why); out.append(f'{case} exit {rc}')
        key = open(d + '/s.key').read()
        if os.path.exists(d + '/s.trl') and 's.trl' not in sweep.outputs(d, key): out.append(f'{case} s.trl units')
        for f in sorted(sweep.outputs(d, key) - given):
            if f.endswith('.db'):
                c = sqlite3.connect(f'{d}/{f}'); c.text_factory = lambda b: b.decode('latin-1')
                for x in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}): out.append(f'{case} {f}/{x} {table_hash(c, x)}')
                c.close(); continue
            free = 'excused:' if sweep.excused(d, f, key) else ''                       # FVSjl may lack this file; if it has it, the text counts
            out.append(f"{case} {f} {free}{hashlib.sha256(chr(10).join(sweep.lines(d, f, key, 'latin-1')).encode('latin-1')).hexdigest()}")
        if os.path.exists(d + '/out.db'):
            c = sqlite3.connect(d + '/out.db'); c.text_factory = lambda b: b.decode('latin-1')
            for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}): out.append(f'{case} {t} {table_hash(c, t)}')
            c.close()
    return out

if __name__ == '__main__':
    names = {c[0] for c in CASES}; lines = [l for l in open(here + '/digests.sha256').read().splitlines() if l.split()[0] not in names] if ONLY else []
    with ThreadPoolExecutor(2) as p:
        for l in p.map(run, CASES): lines += l
    open(here + '/digests.sha256', 'w').write('\n'.join(sorted(lines, key=lambda l: l.split()[0])) + '\n'); print(len(CASES), 'cases,', len(lines), 'digests')
