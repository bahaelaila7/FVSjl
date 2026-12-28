# =============================================================================
# debug_regen.jl — FORMATs and small helpers of the DEBUG trace of REGENT and of the establishment and sprouting routines
# (docs/DEBUG_TRACE_REGENERATION.md). The WRITE statements themselves stand in the routines.
# =============================================================================

# FORMATs of REGENT's trace, the same text in several variants
const _RG_9980 = "('ENTERING SUBROUTINE REGENT  CYCLE =',I5)"
const _RG_8996 = "('IN REGENT, LESTB = ',L1,', LSKIPH = ',L1,', ITRN = ',I4,', ITRNIN = ',I4,', SCALE2 = ',F6.3,', NPER = ',I3)"
const _RG_8997 = "('UPDATE DENSITY: TREE = ',I4,', D2 = ',F8.4,', BANEXT(J+1) = ',F8.2,', RDNEXT(J+1) = ',F8.2)"
const _RG_9000 = "('IN REGENT LOOP 2, I=',I4,', K=',I4,', ISPC=',I3,', CUR HT=',F7.2,', HT INC=',F7.4/T19,'NEW HT=',F7.2,', CUR DBH=',F7.2,', 10-YR DBH INC=',F7.4)"
const _RG_9001 = "('NPLT=',A26,',  I=',I5,',  ISPC=',I3,',  H=',F6.1,',  DBH=',F5.1,',  ICR',I5,',  PCT=',F6.1,',  RELDEN=',F6.1 / 12X,'RHCON=',F10.3,',  EDH=',F10.3,', TERM=',F10.3)"
const _RG_9010 = "(/'SUMS FOR SPECIES ',I2,':  SNP=',F10.2,';   SNX=',F10.2,';   SNY=',F10.2)"
const _RG_9986 = "('IN REGENT 9986 FORMAT AX,BX,ISPC,HK',' BARK,XRDGRO,DK,DKK= '/T12, F10.3,2X,F10.3,2X,I5,2X,5F10.3)"
const _IE_8999 = "('IN REGENT L1: SUBC=',I2,', KPER=',I2,', SP=',I2,', I=',I4,', H1=',F8.4,', H2=',F8.4,', BCCF=',F8.4/T4,'RDJ=',F8.4,', BBAL=',F8.4,', BAL=',F8.4,', BAJ=',F8.4,', PCT=',F8.4)"
const _FINDAG_50 = "(' LEAVING SUBROUTINE FINDAG I,SITAGE,SITHT =',I5,2F10.3)"
_nplt(s) = rpad(first(String(s.plot.stand_id), 26), 26)               # NPLT*26

# regent.f:218-222 TEMBA, TEMCCF, TEMAHT: GRINCR's stand after the thinning (ATBA, ATCCF, ATAVH), before the first cycle the current BA and RELDEN.
# Only the trace takes them from here; REGENT itself gets them from its caller where it uses them.
function _rg_tem(s, ba::Float32, relden::Float32)
    a = get(_mrep(s).e, :rg_at, (0f0, 0f0, 0f0))::NTuple{3,Float32}
    return a[1] <= 0f0 ? ba : a[1], a[2] <= 0f0 ? relden : a[2], a[3]
end

# {v}/cratet.f:129-138: without a live record CRATET calls REGENT ahead of its headings, and once more after them if there are dead ones.
rg_cratet_bare(s) = (s.trees.n == 0 && s.trees.ndead > 0 && dbg(s, "REGENT")) ? rg_head(s, s.variant, 0f0, 0f0) : nothing
rg_head(s, ::AbstractVariant, ba, relden) = nothing
