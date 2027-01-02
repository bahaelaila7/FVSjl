#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_whole_runs.jl: whole runs, most of them made to show when FVS updates a value that it keeps.
Run from this directory:  python3 make_goldens.py [/path/to/oracles]     (reference: the shared FVS<v>_up)
<v>_<n>_<setting>.key.in: stands of ../tiered/<v>/stands.db (copied as s.db). Settings:
  u-th, u-fi, v-fi   cycles of unequal length with THINBBA or two SIMFIREs (FFE annual loop, crown lift, SDI after a fire)
  z-th               a thinning that removes nothing after a fire left records without trees (CUTS deletes them first)
  z-tl               the same with a thinning that removes nothing in every cycle, whose tree lists change when DENSE's sums are formed over the shorter list
                     (cs_1_z-tl without a fire: records that lost all their trees to mortality)
  prsc               THINPRSC, then planting, then THINPRSC again (new records take over the cut code of a deleted one)
  prscnt             the same with NOTRIPLE: no tripled copies fill the freed slots, so the planted trees do get the old codes and the second THINPRSC cuts them
  one                a single tree record with STRCLASS (SSTAGE takes SDIAC of the cycle before)
  scf                a stand with FIAVBC, then the same stand with BFVOLUME cards and plain (sawlog volume left in the tree slots)
  ak_0_scf           the same with red alder of 7 to 14 inches, whose board equation ignores the 14 inch top; ak_0_scfm: with board method 5 and VOLEQNUM
<v>_rd*, <v>_k_*, <v>_m_*, <v>_o_*, <v>_d_*: root disease runs (trees in <case>.tre or in the key), for RDTOUT's input summary; ie_r_ann12 with trees in the disease patches (RRTREIN).
Cases in which a correction of 2027-01-01 shows (docs/FVS_SOURCE_BUGS.md, "Faults that were listed as unclear"): bc_3_cfim units and top height of the crown fire
  model; bc_0_2models a fuel model that burns beside one too moist; so_0_cons fuel consumption; cr_7_cover a fire in the year after the period of the cover statistics;
  ie_1_prep hemlock regeneration on prepared sites; ie_0_growth periods of GROWTH; ie_0_spore two SPORE cards; ne_0_bare fuels of a stand without trees;
  ws_5_mc mountain-mahogany in cycles of 5 years; so_4_hw small hardwoods in cycles of 5 years; sn_1_tot a volume equation that wrote into the height of the tree.
<case>.sql, where present, changes the copied stands.db first, one statement a line.
Writes <case>.txt.gz (main report, version, date and time masked) and tables.sha256 (as in ../insects).
The values are those of the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up)."""
import gzip, hashlib, os, re, shutil, sqlite3, struct, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
BIN = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = ','.join(r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID')
    h = hashlib.sha256()
    for row in c.execute(f"select {cols} from {table} order by {cols}"): h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def mask(t): return '\n'.join(re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION [0-9a-f]{8}', '#', l).rstrip() for l in t.split('\n'))

lines = []
for case in CASES:
    with tempfile.TemporaryDirectory() as td:
        v = case.split('_')[0]
        shutil.copy(f'{here}/{case}.key.in', f'{td}/s.key'); shutil.copy(f'{here}/../tiered/{v}/stands.db', f'{td}/s.db'); os.chmod(f'{td}/s.db', 0o644)
        if os.path.exists(f'{here}/{case}.tre'): shutil.copy(f'{here}/{case}.tre', f'{td}/s.tre')
        if os.path.exists(f'{here}/{case}.sql'):
            c = sqlite3.connect(f'{td}/s.db')
            for l in open(f'{here}/{case}.sql'): c.execute(l)
            c.commit(); c.close()
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 100 {BIN}/FVS{v}_up --keywordfile=s.key', shell=True, cwd=td,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20), f'{case}: reference rc {rc}'
        with open(f'{here}/{case}.txt.gz', 'wb') as f:
            with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(mask(open(f'{td}/s.out', errors='replace').read()).encode())
        if not os.path.exists(f'{td}/out.db'): continue
        c = sqlite3.connect(f'{td}/out.db')
        for t in sorted({r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases', 'FVS_Error'}): lines.append(f'{case} {t} {table_hash(c, t)}')
open(f'{here}/tables.sha256', 'w').write('\n'.join(lines) + '\n')
print(len(CASES), 'cases', len(lines), 'tables')
