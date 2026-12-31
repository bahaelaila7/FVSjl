#!/usr/bin/env python3
"""Regenerate the BC V2 SEI goldens from the strict oracle (FVSbc_up). Run from this directory:
    python3 make_goldens.py [/path/to/FVSbc_up [program for PATCHED_STANDS [program for LOG50_MULTI]]]
The present goldens come from the repaired reference (test/harness/sweep/reference), given three times.
Writes <stand>.sum.save and treelist.sha256: one line per stand×year with the SHA-256 over that year's
FVS_TreeList_Metric rows ordered by TreeId,TreeIndex, plus one 'inv' line per stand over FVS_InvReference ordered by
SpeciesNum and one 'cal' line over FVS_CalibStats in its INSERT (rowid) order ('absent' when not written). Every column but CaseID; REAL as big-endian IEEE-754 double hex, INTEGER as decimal, TEXT verbatim,
NULL as 'N'; fields '|'-joined, rows '\\n'-terminated. test/integration/test_bcv2sei.jl hashes FVSjl's output the
same way."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORACLE = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles/FVSbc_up'
# The two SBPS/SBSdw1 stands trap (SIGFPE) on the stock oracle (docs/FVS_SOURCE_BUGS.md, regent.f SBPS routing + SBS logistic
# underflow): they come from the private patched build, which is byte-identical to FVSbc_up on every stand stock completes.
# (2026-12-24 fu-1224) FVSbc_calib = FVSbc_sthgzone + the dbscalib.f RCORMULT, htgf.f V3HTG height<=0, dgf.f DDS-definedness and
# morts.f (1-RIPP)**FINT underflow guards (docs/patches/livecrash_bc_calib.patch); it reproduces FVSbc_sthgzone's sbpsmk/sbsdw1.
PATCHED = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/tmp/bc_calib/FVSbc_calib'
PATCHED_STANDS = {'sbpsmk', 'sbsdw1', 'sbscal', 'sbscal10', 'sbscal5', 'sbsepoh'}
PATCHED_MULTI = {'carry_ich_epoh', 'carry_v2_epoh'}
# carry_ich_sbs has fir records of 170 to 260 m, more than 50 logs: stock reads past its log arrays. Golden from the build with
# docs/patches/divergence_bc_log_over50.patch (as test/fixtures/fm140).
LOG50 = sys.argv[3] if len(sys.argv) > 3 else '/workspace/.fvsup/tmp/rep1228/bc/FVSbc_log50'
LOG50_MULTI = {'carry_ich_sbs'}
# stand -> tree set (FVS_TREEINIT_COND Stand_CN): V2blank 1540 small FD; V2big 300 trees of FD/LW/PL/SE/BL at
# 20-100 cm (spans every MORTMOD SEIMORT ramp); V2py = V2blank with every 7th tree PY (pysi: PY site index 20 m).
# The V3 stands (2026-12-24): sbsmm KAM-SBSmm/03 and sbsdk KAM-SBSdk/01 (SBS zone: logistic small-tree HTG over the SBSCC
# partition, DGCONS without an SSKONST block, the EP/OH stale DDS and the unfit species of REGENT's DO 30), on SBS15 =
# V2blank with the species cycling through all 15; sbsmmh / ichh = SBS15h (SBS15 + a measured small-tree HTG on every
# record) in SBSmm/03 and NEL-ICHmw2/01, for the V3 small-tree height calibration (FVS_CalibStats 'SM' rows).
STANDS = {'msxk01': 'V2blank', 'kamdk03': 'V2blank', 'nelwm01': 'V2blank', 'carkdc': 'V2blank', 'neldef': 'V2blank',
          'kamdk01s': 'V2blank', 'bigmsdk': 'V2big', 'bigwm': 'V2big', 'pysi': 'V2py',
          'sbsmm': 'SBS15', 'sbsdk': 'V2blank', 'sbsmmh': 'SBS15h', 'ichh': 'SBS15h',
          'sbpsmk': 'SBS15', 'sbsdw1': 'SBS15', 'sbsmmh10': 'SBS15h', 'ichh10': 'SBS15hd', 'msdkh10': 'SBS15hd',
          'sbscal': 'SBS15hd', 'sbscal10': 'SBS15hd', 'sbscal5': 'SBS15hd', 'sbsepoh': 'BIGEPOH'}
NEW_STANDS = {'sbsmm': 'KAM-SBSmm/03', 'sbsdk': 'KAM-SBSdk/01', 'sbsmmh': 'KAM-SBSmm/03', 'ichh': 'NEL-ICHmw2/01',
              'sbpsmk': 'CAR-SBPSmk/01', 'sbsdw1': 'CAR-SBSdw1/01', 'sbsmmh10': 'KAM-SBSmm/03', 'ichh10': 'NEL-ICHmw2/01',
              'msdkh10': 'KAM-MSdk/01', 'sbscal': 'KAM-SBSmm/03', 'sbscal10': 'KAM-SBSmm/03', 'sbscal5': 'KAM-SBSmm/03',
              'sbsepoh': 'KAM-SBSmm/03'}
# (2026-12-24 gaps-1224) sbpsmk / sbsdw1: SBPS and SBSdw1 on SBS15 (PATCHED oracle). sbsmmh10 / ichh10 / msdkh10: GROWTH with a
# 10-year small-tree height-growth period (FINTH 10 ⇒ NPER 2 in the regent.f:1705-1734 calibration density projection) in an
# SBS, an ICH and a V2 (MSdk) stand; ichh10/msdkh10 on SBS15hd = SBS15h + a measured DG on every record (the DO 49 BA/CCF
# projection reads it), sbsmmh10 on SBS15h: with measured DG an SBS stand traps in stock dbsqlite/dbscalib.f:180 (open).
# BIGDG = V2big + a measured DG on every record.
EXTRA = {k: 'GROWTH             0        10         0        10        10\n' for k in ('sbsmmh10', 'ichh10', 'msdkh10', 'sbscal10')}
# (2026-12-24 fu-1224) sbscal / sbscal10 / sbscal5: an SBS stand with a measured DG (SBS15hd) — the large-tree calibration aborts
# AT/AC (POOR SELECTION, WCI 0), which stock FVSbc_up then traps on in dbsqlite/dbscalib.f:180; default periods, FINT/FINTH 10, and
# FINT 5 + FINTH 10 (IFINT 5 ⇒ the inventory TreeList PrdLen). sbsepoh: EP/OH only (BIGEPOH) in SBS, the dgf.f CASE (11,15)
# DDS read before any record of the DGF call set it (DATA DDS/0.0/ in the private oracle; stock reads a stack value).
EXTRA['sbscal5'] = 'GROWTH             0         5         0        10         5\n'
# Multi-stand keyfiles (cross-stand COMMON carry): case -> [(stand row, tree set), ...], all in one run and one output DB.
MULTI = {'carry_ich_sbs': [('ichh', 'SBS15'), ('sbsmm', 'SBS15')],       # /DGCOEFFS/ + STG%SD of the ICH stand reach SBS
         'carry_v2_sbs': [('bigmsdk', 'BIGDG'), ('sbsmm', 'BIGDG')],     # ATTEN of the V2 stand reaches SBS's calibration
         # DGF's DDS left by the previous stand's last record (V3 ICH / V2 MSdk) is what the EP/OH-only SBS stand reads first
         'carry_ich_epoh': [('ichh', 'SBS15'), ('sbsmm', 'EPOH')],
         'carry_v2_epoh': [('bigmsdk', 'V2big'), ('sbsmm', 'BIGEPOH')]}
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
    for tset, htg, dg in (('SBS15', False, False), ('SBS15h', True, False), ('SBS15hd', True, True)):
        if c.execute('select count(*) from FVS_TREEINIT_COND where Stand_CN=?', (tset,)).fetchone()[0]: continue
        for k, r in enumerate(rows):
            r = dict(r, Stand_CN=tset, Stand_ID=tset, Species=SPP15[k % 15])
            if htg: r['HTG'] = round(0.25 + 0.05 * (k % 9), 2)      # metres, every record
            if dg: r['DG'] = round(0.5 + 0.1 * (k % 10), 2)          # cm, every record
            c.execute(f"insert into FVS_TREEINIT_COND ({','.join(tcols)}) values ({','.join('?' * len(tcols))})", [r[k2] for k2 in tcols])
    for src, dst in (('V2blank', 'EPOH'), ('V2big', 'BIGEPOH')):   # EP/OH only (alternating), small / large trees
        if c.execute('select count(*) from FVS_TREEINIT_COND where Stand_CN=?', (dst,)).fetchone()[0]: continue
        for k, r in enumerate([dict(zip(tcols, r)) for r in c.execute("select * from FVS_TREEINIT_COND where Stand_CN=? order by Tree_ID", (src,))]):
            r = dict(r, Stand_CN=dst, Stand_ID=dst, Species=('EP', 'OH')[k % 2])
            c.execute(f"insert into FVS_TREEINIT_COND ({','.join(tcols)}) values ({','.join('?' * len(tcols))})", [r[k2] for k2 in tcols])
    if not c.execute("select count(*) from FVS_TREEINIT_COND where Stand_CN='BIGDG'").fetchone()[0]:
        for k, r in enumerate(dict(zip(tcols, r)) for r in c.execute("select * from FVS_TREEINIT_COND where Stand_CN='V2big' order by Tree_ID").fetchall()):
            r = dict(r, Stand_CN='BIGDG', Stand_ID='BIGDG', DG=round(1.0 + 0.1 * (k % 20), 2))
            c.execute(f"insert into FVS_TREEINIT_COND ({','.join(tcols)}) values ({','.join('?' * len(tcols))})", [r[k2] for k2 in tcols])
    c.commit(); c.close()

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order, where=''):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} {'where ' + where if where else ''} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

def year_hashes(db, stand=None):
    """stand: restrict every table to that StandID (multi-stand runs); the row filter is not part of the hashed fields."""
    c = sqlite3.connect(db)
    cols = [r[1] for r in c.execute("pragma table_info(FVS_TreeList_Metric)") if r[1] != 'CaseID']
    w = f"StandID='{stand}' and " if stand else ''
    out = {}
    for (y,) in c.execute(f"select distinct Year from FVS_TreeList_Metric where {w}1 order by Year").fetchall():
        h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from FVS_TreeList_Metric where {w}Year=? order by TreeId,TreeIndex", (y,)):
            h.update(('|'.join(field(v) for v in row) + '\n').encode())
        out[y] = h.hexdigest()
    out['inv'] = table_hash(c, 'FVS_InvReference', 'SpeciesNum', w[:-5] if w else '')
    out['cal'] = table_hash(c, 'FVS_CalibStats', 'rowid', w[:-5] if w else '')
    return out

here = os.path.dirname(os.path.abspath(__file__))
ensure_rows(os.path.join(here, 'stands.db'))
tmpl = open(os.path.join(here, 'stand.key.in')).read()
lines = []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(os.path.join(here, 'stands.db'), td)
    def stand_key(s, trees, out):
        return (tmpl.replace('@STAND@', s).replace('@TREES@', trees).replace('@DB@', 'stands.db').replace('@OUT@', out)
                .replace('@EXTRA@\n', EXTRA.get(s, '')))
    def run(name, key, oracle):
        open(os.path.join(td, f'{name}.key'), 'w').write(key)
        r = subprocess.run(f'ulimit -c 0; timeout 600 {oracle} --keywordfile={name}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20), f'{name}: oracle rc {r.returncode}'
        shutil.copy(os.path.join(td, f'{name}.sum'), os.path.join(here, f'{name}.sum.save'))
    for s, trees in STANDS.items():
        run(s, stand_key(s, trees, f'{s}.out.db'), PATCHED if s in PATCHED_STANDS else ORACLE)
        for y, h in year_hashes(os.path.join(td, f'{s}.out.db')).items():
            lines.append(f'{s} {y} {h}')
    for case, stands in MULTI.items():                 # one keyfile: the stand blocks in order, one STOP
        key = ''.join(stand_key(s, trees, f'{case}.out.db').replace('STOP\n', '') for s, trees in stands) + 'STOP\n'
        run(case, key, PATCHED if case in PATCHED_MULTI else LOG50 if case in LOG50_MULTI else ORACLE)
        for s, _ in stands:
            for y, h in year_hashes(os.path.join(td, f'{case}.out.db'), s).items():
                lines.append(f'{case}:{s} {y} {h}')
open(os.path.join(here, 'treelist.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
