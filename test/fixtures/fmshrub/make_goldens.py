#!/usr/bin/env python3
"""FMSHRUB (the NC/WS/CA/OC shrub-delay model, ws/fmshrub.f) + FMCFMD's FMCBA-time FMTBA goldens from the strict FVSws_up.
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
1. Extracts the WS FIA stands below READ-ONLY from /workspace/fia_restore/FIADB_FVS.db into stands.db (FVS_STANDINIT_COND +
   FVS_TREEINIT_COND, source DDL).
2. Writes <case>.key from CASES (@OUT@ = <case>.out.db) and runs FVSws_up on it (one stand per run: FVS leaks HTG/WK4 work
   arrays from one stand to the next, docs/FVS_SOURCE_BUGS.md, so a chained keyfile is order-dependent).
3. Writes <case>.sum.save, tables.sha256 (one line per case x output table, the test_fiavbc.jl SHA-256 row scheme) and
   rc.txt (the oracle's exit status, main.f90 STOP 10*ICCODE — compared with run_keyfile(...; status)).
Trigger stands found with a private probe build (FVSws_shrub: fmshrub.f + one WRITE when LATSHRB is set), 2026-12-24."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
FIA = '/workspace/fia_restore/FIADB_FVS.db'
here = os.path.dirname(os.path.abspath(__file__))
HEAD = """STDIDENT
{sid}
DATABASE
DSNout
@OUT@
DSNin
stands.db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE        {ncyc}
"""
TAIL = """DATABASE
SUMMARY
{dbs}END
ECHOSUM
PROCESS
STOP
"""
# case: (stand, cycles, activities + FMIN block, DATABASE output records)
CASES = {
    # THINBBA to 40 ft2 in cycle 2: CCCHNG 56% with the selection moving FM8/9 -> 5/26 (FM89YR 2022), shrub shift 2022-2042
    'ws_shrub_thin': ('177227368020004', 6, 'THINBBA          2.0      40.0\nFMIN\nPOTFIRE\nEND\n', 'POTFIRDB\n'),
    # THINBTA 60 TPA in cycle 2: trigger 2027 (CCCHNG 53%), FM5 -> 8/9 delay still active in 2037
    'ws_shrub_thinlo': ('551915655126144', 5, 'THINBTA          2.0      60.0\nFMIN\nPOTFIRE\nEND\n', 'POTFIRDB\n'),
    # the same without a PotFire report, burned in the thinning cycle: the trigger needs LPRV89 from cycle 1's FMCFMD call,
    # which FVS makes at every FMMAIN (FMBURN's FMCFMD3) — jl's per-cycle FMSHRUB tick; the burn (JYR 0) runs on FM5's weight
    # moved back to 8/9 (FVS_BurnReport fuel models / flame)
    'ws_shrub_tick': ('551915655126144', 3, 'THINBTA          2.0      60.0\nFMIN\nSIMFIRE          2.0\nBURNREPT\nEND\n',
                      'BURNREDB\n'),
    # post-burn FMCFMD3 classifies the PRE-fire FMTBA (only SN re-runs FMCBA after a burn): Fuel_Mod2 8, not 9
    'ws_fmtba_fire': ('22959277010497', 3, 'FMIN\nSIMFIRE          2.0     10.00         1      50.0\nPOTFIRE\nEND\n',
                      'POTFIRDB\n'),
}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    order = 'rowid' if table == 'FVS_Error' else ','.join(cols)
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

dst = os.path.join(here, 'stands.db')
os.path.exists(dst) and os.remove(dst)
out = sqlite3.connect(dst)
out.execute(f"ATTACH 'file:{FIA}?mode=ro' AS src")
for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
    ddl = out.execute("select sql from src.sqlite_master where type='table' and name=?", (t,)).fetchone()[0]
    out.execute(ddl.replace(f'CREATE TABLE {t}', f'CREATE TABLE main.{t}', 1).replace(f'CREATE TABLE "{t}"', f'CREATE TABLE main."{t}"', 1))
    for sid in sorted({c[0] for c in CASES.values()}):
        out.execute(f'INSERT INTO main.{t} SELECT * FROM src.{t} WHERE STAND_CN = ?', (sid,))
out.commit(); out.execute('DETACH src'); out.close()

lines, rcs = [], []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(dst, td)
    for case, (sid, ncyc, act, dbs) in sorted(CASES.items()):
        key = HEAD.format(sid=sid, ncyc=f'{ncyc}.0') + act + TAIL.format(dbs=dbs)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(key)
        open(os.path.join(td, f'{case}.key'), 'w').write(key.replace('@OUT@', f'{case}.out.db'))
        r = subprocess.run(f'ulimit -c 0; timeout 600 {ODIR}/FVSws_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20), f'{case}: oracle rc {r.returncode}'
        rcs.append(f'{case} {r.returncode}')
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        new = open(os.path.join(td, f'{case}.sum')).read()
        sv = os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(sv) and rows(open(sv).read()) == rows(new)):
            open(sv, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
        print(case, r.returncode)
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
open(os.path.join(here, 'rc.txt'), 'w').write('\n'.join(rcs) + '\n')
