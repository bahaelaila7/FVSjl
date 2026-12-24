#!/usr/bin/env python3
"""Regenerate the BC V2 SEI goldens from the strict oracle (FVSbc_up). Run from this directory:
    python3 make_goldens.py [/path/to/FVSbc_up]
Writes <stand>.sum.save and treelist.sha256: one line per stand×year with the SHA-256 over that year's
FVS_TreeList_Metric rows ordered by TreeId,TreeIndex, plus one 'inv' line per stand over FVS_InvReference ordered by
SpeciesNum and one 'cal' line over FVS_CalibStats in its INSERT (rowid) order ('absent' when not written). Every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER as decimal, TEXT verbatim,
NULL as 'N'; fields '|'-joined, rows '\\n'-terminated. test/integration/test_bcv2sei.jl hashes FVSjl's output the
same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSbc_up'
# stand -> tree set (FVS_TREEINIT_COND Stand_CN): V2blank 1540 small FD; V2big 300 trees of FD/LW/PL/SE/BL at
# 20-100 cm (spans every MORTMOD SEIMORT ramp); V2py = V2blank with every 7th tree PY (pysi: PY site index 20 m).
# The V3 stands (2026-12-24): sbsmm KAM-SBSmm/03 and sbsdk KAM-SBSdk/01 (SBS zone: logistic small-tree HTG over the SBSCC
# partition, DGCONS without an SSKONST block, the EP/OH stale DDS and the unfit species of REGENT's DO 30), on SBS15 =
# V2blank with the species cycling through all 15; sbsmmh / ichh = SBS15h (SBS15 + a measured small-tree HTG on every
# record) in SBSmm/03 and NEL-ICHmw2/01, for the V3 small-tree height calibration (FVS_CalibStats 'SM' rows).
STANDS = {'msxk01': 'V2blank', 'kamdk03': 'V2blank', 'nelwm01': 'V2blank', 'carkdc': 'V2blank', 'neldef': 'V2blank',
          'kamdk01s': 'V2blank', 'bigmsdk': 'V2big', 'bigwm': 'V2big', 'pysi': 'V2py',
          'sbsmm': 'SBS15', 'sbsdk': 'V2blank', 'sbsmmh': 'SBS15h', 'ichh': 'SBS15h'}
NEW_STANDS = {'sbsmm': 'KAM-SBSmm/03', 'sbsdk': 'KAM-SBSdk/01', 'sbsmmh': 'KAM-SBSmm/03', 'ichh': 'NEL-ICHmw2/01'}
SPP15 = ['PW', 'LW', 'FD', 'BG', 'HW', 'CW', 'PL', 'SE', 'BL', 'PY', 'EP', 'AT', 'AC', 'OC', 'OH']

def ensure_rows(db):
    """Add the V3 stands (copies of kamdk01s with another Ecoregion) and the SBS15/SBS15h tree sets to stands.db once."""
    c = sqlite3.connect(db)
    scols = [r[1] for r in c.execute('pragma table_info(FVS_STANDINIT_COND)')]
    base = dict(zip(scols, c.execute("select * from FVS_STANDINIT_COND where Stand_CN='kamdk01s'").fetchone()))
    for sid, eco in NEW_STANDS.items():
        if c.execute('select count(*) from FVS_STANDINIT_COND where Stand_CN=?', (sid,)).fetchone()[0]: continue
        r = dict(base, Stand_CN=sid, Stand_ID=sid, Ecoregion=eco)
        c.execute(f"insert into FVS_STANDINIT_COND ({','.join(scols)}) values ({','.join('?' * len(scols))})", [r[k] for k in scols])
    tcols = [r[1] for r in c.execute('pragma table_info(FVS_TREEINIT_COND)')]
    rows = [dict(zip(tcols, r)) for r in c.execute("select * from FVS_TREEINIT_COND where Stand_CN='V2blank' order by Tree_ID")]
    for tset, htg in (('SBS15', False), ('SBS15h', True)):
        if c.execute('select count(*) from FVS_TREEINIT_COND where Stand_CN=?', (tset,)).fetchone()[0]: continue
        for k, r in enumerate(rows):
            r = dict(r, Stand_CN=tset, Stand_ID=tset, Species=SPP15[k % 15])
            if htg: r['HTG'] = round(0.25 + 0.05 * (k % 9), 2)      # metres, every record
            c.execute(f"insert into FVS_TREEINIT_COND ({','.join(tcols)}) values ({','.join('?' * len(tcols))})", [r[k2] for k2 in tcols])
    c.commit(); c.close()

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def year_hashes(db):
    c = sqlite3.connect(db)
    cols = [r[1] for r in c.execute("pragma table_info(FVS_TreeList_Metric)") if r[1] != 'CaseID']
    out = {}
    for (y,) in c.execute("select distinct Year from FVS_TreeList_Metric order by Year").fetchall():
        h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from FVS_TreeList_Metric where Year=? order by TreeId,TreeIndex", (y,)):
            h.update(('|'.join(field(v) for v in row) + '\n').encode())
        out[y] = h.hexdigest()
    out['inv'] = table_hash(c, 'FVS_InvReference', 'SpeciesNum')
    out['cal'] = table_hash(c, 'FVS_CalibStats', 'rowid')
    return out

here = os.path.dirname(os.path.abspath(__file__))
ensure_rows(os.path.join(here, 'stands.db'))
tmpl = open(os.path.join(here, 'stand.key.in')).read()
lines = []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(os.path.join(here, 'stands.db'), td)
    for s, trees in STANDS.items():
        key = tmpl.replace('@STAND@', s).replace('@TREES@', trees).replace('@DB@', 'stands.db').replace('@OUT@', f'{s}.out.db')
        open(os.path.join(td, f'{s}.key'), 'w').write(key)
        subprocess.run(f'ulimit -c 0; {ORACLE} --keywordfile={s}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{s}.sum'), os.path.join(here, f'{s}.sum.save'))
        for y, h in year_hashes(os.path.join(td, f'{s}.out.db')).items():
            lines.append(f'{s} {y} {h}')
open(os.path.join(here, 'treelist.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
