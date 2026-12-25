#!/usr/bin/env python3
"""Bracket bmsdit.f (FVS->WWPB tree bridge) with BMSDMP PRE/PST state dumps plus its tree inputs:
'T' per tree in the routine's own ISCT/IND1 (species-major) order, 'H' the HSPEC host flags per species."""
import sys
src = open(sys.argv[1]).read().split('\n')
out = []
done_pre = False
for i, l in enumerate(src):
    if l.rstrip() == '      RETURN' and i > 300:
        out.append("      CALL BMSDMP('PST_BMSDIT',IBMSTD,MIY(MICYC-1))")
    out.append(l)
    if (not done_pre) and l.startswith('      IF ((IBMSTD .LE. 0) .OR. (.NOT.STOCK(IBMSTD))) RETURN'):
        out += ["      CALL BMSDMP('PRE_BMSDIT',IBMSTD,MIY(MICYC-1))",
                "      CALL BMSDMT(IBMSTD,MIY(MICYC-1))"]
        done_pre = True
assert done_pre and any('PST_BMSDIT' in x for x in out)
open(sys.argv[2], 'w').write('\n'.join(out))
