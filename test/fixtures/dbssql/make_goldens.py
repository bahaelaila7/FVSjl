#!/usr/bin/env python3
"""Regenerate the DBS user-SQL goldens (SQLIN / SQLOUT: dbsqlite/dbsin.f options 16 / 3, DBSIN_GETCMD, DBSEXECSQL,
DBSPRSSQL; scheduled activities 101 / 102 run by EVTSTV through dbsevm.f) from the strict FVSsn_up oracle. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Cases (<case>.key.in, @DB@ = the SN tiered stands.db, @OUT@ = the output DB), stand 156207237010854:
  sn_sql   immediate SQLIN (split over records with a blank record and a ';' tail: INTEGER > 2^31 through sqlite3_column_int,
           TEXT '12.5abc' through sscanf, NULL); SQLIN at cycle 2 with %BBA% (ALGKEY-known => NULL, FVS's inverted test) and
           %ZZQQ% (unknown => the stale EVLDX RVAL = BBA); SQLOUT cycle 3 CREATE TABLE with %StandID%/%Variant%; SQLOUT cycle 4
           SELECT from that table; COMPUTEs reading every loaded variable.
  sn_long  the same with the immediate SQLIN on one 160-character record: DBSIN_GETCMD reads CHARACTER*140, so %StandID% is
           cut, DBSPRSSQL fails (RCDSET 2,.TRUE.: exit code only) and the run goes on.
  sn_standin  STANDIN (its column list always ends in the ';' DBSIN_GETCMD appends, so the statement fails: no effect) and a
           TreeSQL with no StandSQL — the trees load under the default stand attributes (dbsin.f option 12 runs on its own).
  sn_parms  a name that nothing defines in PARMS: ALGCMP enters it like a COMPUTE's, so FVS_Compute has a column for it, NULL.
Writes tables.sha256 (SHA-256 over FVS_Compute / UserT / FVS_Summary rows, every column but CaseID; REAL
big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended). test/integration/
test_dbssql.jl hashes FVSjl alike.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
dbsprssql_event_monitor_names, dbsin_standin_semicolon."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
CASES = ['sn_sql', 'sn_long', 'sn_standin', 'sn_parms']
TABLES = [('FVS_Compute', 'Year'), ('UserT', 'S'), ('FVS_Summary', 'Year')]

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

lines = []
for case in CASES:
    txt = open(os.path.join(here, f'{case}.key.in')).read()
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(os.path.join(here, '..', 'tiered', 'sn', 'stands.db'), os.path.join(td, 'stands.db'))
        open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
        subprocess.run(f'ulimit -c 0; {os.path.join(ORA, "FVSsn_up")} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, o in TABLES:
            lines.append(f'{case} {t} {table_hash(c, t, o)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
