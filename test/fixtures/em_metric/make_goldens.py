#!/usr/bin/env python3
"""Goldens for test_em_metric.jl: the full FVS_Compute table of each case from the strict oracles (FVS{on,bc,ls}_up).
golden.txt lines: `<case> <Year> <column> <value>` — value = the stored REAL as a big-endian IEEE-754 double in hex, or N
(NULL = undefined). Cases (stand DBs = test/fixtures/tiered/<v>/stands.db):
  on_vars / bc_vars  every TSTV1-4 stand variable + functions with literal arguments (all undefined in the metric builds)
  on_fn / bc_fn      literal-free function calls (C1=YES, C2=C1+C1, ...) + IF conditions with/without a literal
  on_ffe / bc_ffe    the FFE functions/variables around a cycle-2 SIMFIRE
  ls_ffe             the same FFE probe in an imperial build (FIRE/FIREYEAR/MINSOIL after the burn)"""
import os, sqlite3, struct, subprocess, sys, tempfile, shutil
here = os.path.dirname(os.path.abspath(__file__))
tiered = os.path.join(here, '..', 'tiered')
ORA = '/workspace/.fvsup/oracles/FVS{}_up'
CASES = ['on_vars', 'bc_vars', 'on_fn', 'bc_fn', 'on_ffe', 'bc_ffe', 'ls_ffe']
def field(v):
    return 'N' if v is None else struct.pack('>d', float(v)).hex()
out = []
for case in CASES:
    v = case.split('_')[0]
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(os.path.join(tiered, v, 'stands.db'), os.path.join(td, 'stands.db'))
        open(os.path.join(td, 'k.key'), 'w').write(open(os.path.join(here, case + '.key.in')).read().replace('@OUT@', 'o.db'))
        subprocess.run(f'ulimit -c 0; {ORA.format(v)} --keywordfile=k.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        c = sqlite3.connect(os.path.join(td, 'o.db'))
        cols = [r[1] for r in c.execute('pragma table_info(FVS_Compute)') if r[1] not in ('CaseID', 'StandID')]
        for row in c.execute(f"select {','.join(cols)} from FVS_Compute order by Year"):
            d = dict(zip(cols, row))
            for k in cols:
                if k != 'Year': out.append(f'{case} {d["Year"]} {k} {field(d[k])}')
open(os.path.join(here, 'golden.txt'), 'w').write('\n'.join(out) + '\n')
print(len(out), 'values')
