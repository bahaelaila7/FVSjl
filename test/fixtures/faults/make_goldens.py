#!/usr/bin/env python3
"""One run for each fault of FVS that FVSjl corrects (docs/FVS_SOURCE_BUGS.md; the ids are those of test/fixtures/faults/cases.txt).

    python3 make_goldens.py <folder of the repaired reference> <folder of the strict stock programs FVS<v>_up>

cases.txt: name, variant, patch. keys/<name>.key: keyword file; stands_<v>.db (or <name>.db): its stands; other files of a case: keys/<name>.<file>.
gold.txt: for each case and table (rows in order, every column but CaseID) or text file a SHA-256 of the REPAIRED REFERENCE (test/harness/sweep/reference), then `=`
when stock FVS gives the same and `*` when it differs. A case without `*` shows nothing and is refused."""
import glob, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
def mask(t):
    t = re.sub(r'RV:[ 0-9]{8}([ A-Z]+)\d\d-\d\d-\d{4}[ A-Z]{2,4}\d\d:\d\d:\d\d', r'RV:########\1##-##-####  ##:##:##', t); t = re.sub(r'VERSION ((?:ON|BC) \()?[0-9a-f]{8}', r'VERSION \1########', t)
    return re.sub(r'\d\d-\d\d-\d{4} \d\d:\d\d:\d\d( \d{8})?', '##-##-#### ##:##:##', t)
def field(v): return 'N' if v is None else struct.pack('>d', v).hex() if isinstance(v, float) else str(v)
def hashes(d):
    o = {}
    if os.path.exists(d + '/out.db'):
        c = sqlite3.connect(d + '/out.db'); c.text_factory = lambda b: b.decode('latin-1')  # stock FVS writes bytes of memory in some columns (E02)
        for t, in c.execute("select name from sqlite_master where type='table' and name not in ('FVS_Cases','sqlite_sequence') order by name").fetchall():
            cols = [r[1] for r in c.execute(f'pragma table_info("{t}")') if r[1].lower() != 'caseid']; h = hashlib.sha256()
            for r in c.execute('select ' + ','.join(f'"{x}"' for x in cols) + f' from "{t}" order by rowid'): h.update(('|'.join(map(field, r)) + '\n').encode())
            o[t] = h.hexdigest()
    for f in ('s.out', 's.sum', 's.trl', 's.fst', 'fort.13', 's_002.svs'):
        if os.path.exists(f'{d}/{f}'): o[f] = hashlib.sha256('\n'.join(l.rstrip() for l in mask(open(f'{d}/{f}', encoding='latin-1').read()).rstrip('\n').split('\n')).encode()).hexdigest()
    return o
def run(exe, n, v):
    d = tempfile.mkdtemp(); shutil.copy(f'{HERE}/keys/{n}.key', d + '/s.key'); db = f'{HERE}/{n}.db'; shutil.copy(db if os.path.exists(db) else f'{HERE}/stands_{v}.db', d + '/stands.db')
    for f in glob.glob(f'{HERE}/keys/{n}.*'):
        if not f.endswith('.key'): shutil.copy(f, d + '/' + os.path.basename(f)[len(n) + 1:])
    subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 200000; exec timeout 60 {exe} --keywordfile=s.key'], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); h = hashes(d); shutil.rmtree(d); return h
if __name__ == '__main__':
    ref, stock = (os.path.abspath(a) for a in sys.argv[1:3]); out = []
    for l in open(HERE + '/cases.txt'):
        n, v, p = l.split(); a = run(f'{ref}/FVS{v}', n, v); b = run(f'{stock}/FVS{v}_up', n, v); d = [k for k in a if a[k] != b.get(k)] + [k + ' (stock only)' for k in b if k not in a]
        print(n, v, p, 'differs in', ' '.join(d) if d else 'NOTHING')
        if d: out += [f'{n} {k} {a[k]} {"=" if a[k] == b.get(k) else "*"}' for k in a]
    open(HERE + '/gold.txt', 'w').write('\n'.join(out) + '\n')
