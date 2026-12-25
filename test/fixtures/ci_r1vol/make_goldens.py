#!/usr/bin/env python3
"""Regenerate the CI region-1 (Nez Perce, KODFOR 117) volume goldens from the strict oracle (FVSci_up). Run from anywhere:
    python3 make_goldens.py [/path/to/FVSci_up]
Cases (<case>.key.in with @OUT@ = output DB, tree data <case>.tre):
  nezperce  the 30-tree S248112 stand on forest 117 (conifers incl. a dead-top 96 and broken-top 97 record), 6 cycles.
  allsp     every CI species (gen_trees.py) on forest 117 + top-killed / broken-top / standing-dead records, 3 cycles,
            with FFE CARBREPT + SNAGSUM (FVS_Carbon / FVS_SnagSum use the FMSVOL NATCRS volumes).
  allsp412  the allsp list and keywords on region-4 forest 412 (allsp.tre): the CI crown widths (Hopkins index from the
            ci/grinit.f TLAT/TLONG default) and growth are forest-independent, the volumes take the region-4 table.
  woodbig   western juniper / curl-leaf mountain mahogany at DBH 92-112 on forest 412 (gen_trees.py woodbig): the
            ci/htgf.f CASE(14)/(15) height growth, reached only above the ci/regent.f XMIN of 90.
Writes <case>.sum.save and tables.sha256: one line per case x table with the SHA-256 over the table rows (every column but
CaseID); REAL as big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows
'\\n'-terminated. test/integration/test_ci_r1vol.jl hashes FVSjl the same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSci_up'
CASES = {
    'nezperce': [('FVS_TreeList', None, 'Year,TreeId,TreeIndex'), ('FVS_Summary', None, 'Year'),
                 ('FVS_InvReference', None, 'rowid')],
    'allsp': [('FVS_TreeList', None, 'Year,TreeId,TreeIndex'), ('FVS_Summary', None, 'Year'),
              ('FVS_InvReference', None, 'rowid'), ('FVS_Carbon', None, 'Year'), ('FVS_SnagSum', None, 'Year')],
}
CASES['allsp412'] = CASES['allsp']          # the same list on region-4 forest 412 (Boise): crown width / growth off R1
# WJ/MC at DBH >= 90 on forest 412: ci/htgf.f CASE(14) HTG=0.1 and CASE(15) the FINDAG + SO-variant MC model (woodbig.tre
# from gen_trees.py woodbig.tre woodbig), 4 cycles
CASES['woodbig'] = [('FVS_TreeList', None, 'Year,TreeId,TreeIndex'), ('FVS_Summary', None, 'Year')]
TRE = {'allsp412': 'allsp'}                  # case -> tree-data stem (default: the case name)

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, cols, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

here = os.path.dirname(os.path.abspath(__file__))
lines = []
with tempfile.TemporaryDirectory() as td:
    for case, tables in CASES.items():
        shutil.copy(os.path.join(here, f'{TRE.get(case, case)}.tre'), os.path.join(td, f'{case}.tre'))
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(td, f'{case}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, cols, order in tables:
            lines.append(f'{case} {t} {table_hash(c, t, cols, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
