#!/usr/bin/env python3
"""Regenerate the FVS03 / DSNOUT goldens from the strict oracles (python3 make_goldens.py [/path/to/oracles]).

probe_<v>.key.in : one NOTREES stand per forest code (STDINFO field 1; the last stand's field is blank) — codes the
                   variant's forkod.f accepts and rejects, ascending (AK's SAVEd FORFOUND makes order matter).
dsn_after_warn   : OP, STDINFO with an unknown forest BEFORE the DATABASE block ⇒ FVS03/FVS14 force the case into the
                   default FVSOut.db and the later DSNOUT is refused (FVS16); every table lands in FVSOut.db.
two_stand        : OP, DATABASE (DSNOUT+SUMMARY+TREELIDB+CUTLIDB) before stand 1 only; stand 2 adds just its case + FVS14
                   row to the carried DSNOUT (DBSINIT resets the table flags per stand, never DSNOUT).
Golden <case>.rows: sorted 'table|StandID|<cols>' lines for FVS_Error (Message), FVS_Cases (StandID) and per-stand row
counts of FVS_Summary/FVS_TreeList/FVS_CutList, from the DB the oracle actually wrote (FVSOut.db or the DSNOUT)."""
import os, sqlite3, subprocess, sys, shutil, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
HERE = os.path.dirname(os.path.abspath(__file__))
VAR = {f[6:-7]: f[6:-7] for f in os.listdir(HERE) if f.startswith('probe_') and f.endswith('.key.in')}

def rows(db):
    c = sqlite3.connect(db); out = []
    tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")}
    if 'FVS_Error' in tabs:
        out += [f'FVS_Error|{s.strip()}|{m.rstrip()}' for s, m in c.execute('select StandID, Message from FVS_Error')]
    if 'FVS_Cases' in tabs:
        out += [f'FVS_Cases|{s.strip()}' for (s,) in c.execute('select StandID from FVS_Cases')]
    for t in ('FVS_Summary', 'FVS_TreeList', 'FVS_CutList'):
        if t in tabs:
            out += [f'{t}|{s.strip()}|{n}' for s, n in c.execute(f'select StandID, count(*) from {t} group by StandID')]
    return sorted(out)

def run(case, exe, outname):
    with tempfile.TemporaryDirectory() as td:
        key = open(os.path.join(HERE, f'{case}.key.in')).read().replace('@OUT@', outname)
        open(os.path.join(td, 'c.key'), 'w').write(key)
        tre = os.path.join(HERE, f'{case}.tre')
        os.path.exists(tre) and shutil.copy(tre, os.path.join(td, 'c.tre'))
        subprocess.run(f'ulimit -c 0; {exe} --keywordfile=c.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        dbs = sorted(f for f in os.listdir(td) if f.endswith('.db'))
        lines = [f'#files {" ".join(dbs)}'] + [l for d in dbs for l in [f'#db {d}'] + rows(os.path.join(td, d))]
        open(os.path.join(HERE, f'{case}.rows'), 'w').write('\n'.join(lines) + '\n')
        print(case, dbs, len(lines))

for v in sorted(VAR):
    run(f'probe_{v}', os.path.join(ORA, f'FVS{v}_up'), 'out.db')
run('dsn_after_warn', os.path.join(ORA, 'FVSop_up'), 'named.db')
run('two_stand', os.path.join(ORA, 'FVSop_up'), 'named.db')
