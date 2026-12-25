#!/usr/bin/env python3
"""Bracket bmkill.f (WWPB beetle kill -> FVS WK2) with BMSDMP PRE/PST state dumps plus BMKDMT tree
inputs/outputs (WK2, SAVEd DMX) and the SVMORT(2) argument BTKL, gated on WWPB_DMP=BMKILL."""
import sys
src = open(sys.argv[1]).read().split('\n')
out = []
done_pre = done_pst = False
for l in src:
    if l.rstrip() == '      CALL SVMORT (2, BTKL, MIY(ICYC))':
        out += ["      CALL BMSDMP('PST_BMKILL',IBMSTD,MIY(MICYC-1))",
                "      CALL BMKDMT('PST',IBMSTD,MIY(MICYC-1),DMX)",
                "      CALL BMKBTK(IBMSTD,MIY(MICYC-1),BTKL,MAXTREE)"]
        done_pst = True
    out.append(l)
    if (not done_pre) and l.startswith('      IF (IBMSTD .LE. 0 .OR. (.NOT.STOCK(IBMSTD))) GOTO 150'):
        out += ["      CALL BMSDMP('PRE_BMKILL',IBMSTD,MIY(MICYC-1))",
                "      CALL BMKDMT('PRE',IBMSTD,MIY(MICYC-1),DMX)"]
        done_pre = True
assert done_pre and done_pst
open(sys.argv[2], 'w').write('\n'.join(out))
