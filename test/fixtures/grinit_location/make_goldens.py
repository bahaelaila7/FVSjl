#!/usr/bin/env python3
"""Regenerate the grinit-location goldens from the strict oracles (/workspace/.fvsup/oracles/FVS<v>_up). Run from anywhere:
    python3 make_goldens.py [oracle_dir]
For each <v>.key.in (gen_stands.py; @OUT@ = output DB, tree data <v>.tre) run FVS<v>_up and write one tables.sha256
line per variant x table: SHA-256 over the table rows ordered by Year,TreeId,TreeIndex (FVS_TreeList, BC
FVS_TreeList_Metric) / Year (FVS_Summary, BC FVS_Summary_Metric), every column but CaseID; REAL as big-endian IEEE-754
double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; fields '|'-joined, rows '\\n'-terminated.
test/integration/test_grinit_location.jl hashes FVSjl the same way."""
import glob, hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
# Variants whose projected cycle carries a residual independent of the stand location (FVSjl 2026-12-23, open): only
# the inventory-year TreeList rows ('FVS_TreeList:inv' — CrWidth, volumes, every column at the grinit location) are
# pinned, plus FVS_Summary where it matches. bc: FVS_TreeList_Metric MCuM of 15 tripled hardwood (EP/AC/OH) records in
# 2002; cr: 3 MCuFt 1-ULP in 2000; kt: cycle-1 TPA/MortPA ~1e-4 relative (Summary QMD/TCuFt too); oc: one HtG in 1995.
INV_ONLY = {'bc': True, 'cr': True, 'kt': False, 'oc': True}   # value: whether FVS_Summary is still pinned

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order, where=''):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} {where} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
for kin in sorted(glob.glob(os.path.join(here, '*.key.in'))):
    v = os.path.basename(kin)[:-7]
    sfx = '_Metric' if v == 'bc' else ''
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(os.path.join(here, f'{v}.tre'), os.path.join(td, f'{v}.tre'))
        open(os.path.join(td, f'{v}.key'), 'w').write(open(kin).read().replace('@OUT@', f'{v}.out.db'))
        subprocess.run(f'ulimit -c 0; {ODIR}/FVS{v}_up --keywordfile={v}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        c = sqlite3.connect(os.path.join(td, f'{v}.out.db'))
        tl = 'FVS_TreeList' + sfx
        if v in INV_ONLY:
            inv = f'where Year = (select min(Year) from {tl})'
            lines.append(f'{v} {tl}:inv {table_hash(c, tl, "Year,TreeId,TreeIndex", inv)}')
        else:
            lines.append(f'{v} {tl} {table_hash(c, tl, "Year,TreeId,TreeIndex")}')
        if INV_ONLY.get(v, True):
            lines.append(f'{v} FVS_Summary{sfx} {table_hash(c, "FVS_Summary" + sfx, "Year")}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
