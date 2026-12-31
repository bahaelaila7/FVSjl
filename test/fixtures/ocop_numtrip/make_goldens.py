#!/usr/bin/env python3
"""Goldens of NUMTRIP in OC and OP, of DGSTDEV there, of NOTRIPLE with NUMTRIP in IE, and of the attenuation of COR in OC and OP. Run in this directory:
    python3 make_goldens.py [folder of FVS<v>_up] [folder of FVS<v>_orgt]
cases.txt holds the keyword files ('== name variant program'); the stands are those of ../tiered/<variant>/stands.db. Program `stock` is the
shared FVS<v>_up, `patched` the build of build_oracle.sh (docs/patches/organon_tripling.patch): stock FVS loses ORGANON's results for the
copies of a tree, so it is the reference only where no ORGANON tree triples.
Writes sums.txt (.sum rows), tables.txt (table, rows, SHA-256 of the rows as test_ocop_numtrip.jl makes it) and <case>.txt.gz, the DEBUG text.
oc1r_ti10 and oc5r_size are values of the repaired reference (test/harness/sweep/reference; oc_morts_organon_limit, htgf_size_cap_copies)."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
UP = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
PT = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/tmp/orgt1228'
here = os.path.dirname(os.path.abspath(__file__))

def field(v):
    if v is None: return 'N'
    return struct.pack('>d', v).hex() if isinstance(v, float) else str(v)

def debug_text(name, p):
    """The DEBUG text from the first call of DGF on, without page heads; of the c_ cases the lines of COR alone (formats 9002 and 9011)."""
    ls = [l.rstrip() for l in open(p, encoding='latin-1')]
    if 'c_' in name:
        ls = [l for l in ls if re.search(r'NEW DGCOR|^( +-?[0-9]+[.][0-9]{5}){1,11}$', l)]
    else:
        ls = ls[next(i for i, l in enumerate(ls) if re.search(r'AFTER DGF|ENTERING|IN DGDRIV', l)):]
    return '\n'.join(l for l in ls if 'VERSION ' not in l and 'PROCESSED' not in l) + '\n'

cases = [c.split('\n', 1) for c in ('\n' + open(f'{here}/cases.txt').read()).split('\n== ')[1:]]
sums, tabs = [], []
for head, key in cases:
    name, v, prog = head.split()
    exe = f'{UP}/FVS{v}_up' if prog == 'stock' else f'{PT}/FVS{v}_orgt'
    with tempfile.TemporaryDirectory() as d:
        open(f'{d}/s.key', 'w').write(key.rstrip('\n') + '\n'); shutil.copy(f'{here}/../tiered/{v}/stands.db', d)
        subprocess.run(f'ulimit -c 0; ulimit -f 400000; timeout 100 {exe} --keywordfile=s.key > scr 2>&1', shell=True, cwd=d)
        sums += [f'{name} {l.rstrip()}' for l in open(f'{d}/s.sum') if not l.startswith('-999')]
        c = sqlite3.connect(f'{d}/out.db')
        for (t,) in c.execute("select name from sqlite_master where type='table' order by name").fetchall():
            if t in ('FVS_Cases', 'FVS_InvReference', 'FVS_Error'): continue
            cols = ','.join(f'"{r[1]}"' for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID')
            rows = c.execute(f'select {cols} from {t} order by rowid').fetchall()
            h = hashlib.sha256(''.join('|'.join(map(field, r)) + '\n' for r in rows).encode()).hexdigest()
            tabs.append(f'{name} {t} {len(rows)} {h}')
        if '\nDEBUG' in key:
            open(f'{here}/{name}.txt.gz', 'wb').write(gzip.compress(debug_text(name, f'{d}/s.out').encode('latin-1'), 9, mtime=0))
open(f'{here}/sums.txt', 'w').write('\n'.join(sums) + '\n'); open(f'{here}/tables.txt', 'w').write('\n'.join(tabs) + '\n')
