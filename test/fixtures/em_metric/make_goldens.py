#!/usr/bin/env python3
"""Goldens for test_em_metric.jl: the full FVS_Compute table of each case from FVS with the repairs of docs/patches
(folder FVS_REPAIRED; metric_evldx_constants.patch: without it every number in an expression is an error in ON and BC;
metric_evldx_units.patch: the units).
golden.txt lines: `<case> <Year> <column> <value>` — value = the stored REAL as a big-endian IEEE-754 double in hex, or N
(NULL = undefined). Cases (stand DBs = test/fixtures/tiered/<v>/stands.db):
  on_vars / bc_vars  every TSTV1-4 stand variable + functions with literal arguments
  on_fn / bc_fn      literal-free function calls (C1=YES, C2=C1+C1, ...) + IF conditions with/without a literal
  on_ffe / bc_ffe    the FFE functions/variables around a cycle-2 SIMFIRE
  on_units / bc_units  every value metric_evldx_units.patch corrects, in a COMPUTE and in an IF whose limit lies between the number
                     before and after the correction (H<i> = the IF on U<i> was true, W<i> = a fire value kept for the IF); also the
                     strata and the salvaged volume. Always 0 in both variants, so without a test: BRDEN2, BSCUFT, ASCUFT, RSCUFT
  ls_ffe             the same FFE probe in an imperial build (FIRE/FIREYEAR/MINSOIL after the burn)
  bc_v2hit/bc_v2def  the bc_ffe probe on V2 stands of ../bcv2sei (kamdk03: a mapped site series, neldef: an unlisted one), whose
                     bare-stand cover after the burn is COVINI(ITYPE) by BECSET's ITYPE (fmcba.f:261)"""
import os, sqlite3, struct, subprocess, sys, tempfile, shutil
here = os.path.dirname(os.path.abspath(__file__))
tiered = os.path.join(here, '..', 'tiered')
ORA = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/ref25t') + '/FVS{}'
CASES = ['on_vars', 'bc_vars', 'on_fn', 'bc_fn', 'on_ffe', 'bc_ffe', 'on_units', 'bc_units', 'ls_ffe', 'bc_v2hit', 'bc_v2def']
V2 = {'bc_v2hit': ('kamdk03', os.path.join(here, '..', 'bcv2sei')), 'bc_v2def': ('neldef', os.path.join(here, '..', 'bcv2sei'))}
def field(v):
    return 'N' if v is None else struct.pack('>d', float(v)).hex()
out = []
for case in CASES:
    v = case.split('_')[0]; stand, db = V2.get(case, (None, os.path.join(tiered, v)))
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(os.path.join(db, 'stands.db'), os.path.join(td, 'stands.db'))
        txt = open(os.path.join(here, ('bc_ffe' if stand else case) + '.key.in')).read().replace('@OUT@', 'o.db')
        open(os.path.join(td, 'k.key'), 'w').write(txt.replace('Fir.20', stand) if stand else txt)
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
