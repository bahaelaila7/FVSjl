# =============================================================================
# organon_orgvol.jl — ORGANON OSU volume equations behind the ORGVOLS keyword (LORGVOLS), OC and OP.
#
# Ported from the strict upstream sources (one implementation for both variants — organon/ is linked by OC and OP):
#   organon/vols.f:180-237   the LORGVOLS branch of VOLS (VOLCAL per record, then GO TO 200)
#   organon/orgvol.f:4-47    VOLCAL (spec defaults → EDIT_VOL → CF → SCRIB_VOL)
#   organon/orgvol.f:49-157  EDIT_VOL (volume-spec + tree errors; the warnings feed only DEBUG writes)
#   organon/orgvol.f:159-205 SPGROUP_VOL, :207-245 CKSP
#   organon/voleqns.f        CF, SWO_/NWO_DIB, SWO_/NWO_DIB1FT, SWO_/NWO_CCFV, SWO_/NWO_HCFV, SCRIB_VOL, LOGVOL,
#                            SWO_/NWO_TAPER
# VERSION = IMODTY: OC 1 (SWO, oc/grinit.f:250; ORGINFO forces 1), OP 2 (NWO) unless ORGINFO set 3 (SMC, which shares
# the NWO volume equations — voleqns.f CASE(2,3)); op/sitset.f:60-70. An OC INPFILE header stores its model type unchecked
# (org_intree.f:136): 2/3 = the NWO equations, 4 = red alder plantations (RAP_*, RA_SCRIB, RA_MH, TAPER_RA: reached only that
# way; op/sitset.f makes it 2 in OP), above 4 = 1 (orgvol.f:31). LOG_TABLE (orgvol.f:252) and woodqual.f/woodq2.f are not
# called on this path.
#
# The cedar CCFV EXP underflow (fvs-20) needs no guard here: Julia does not trap, and 1−EXP(<−87) is exactly 1.
# SCRIB_VOL carries the fvs-17 guard (upstream_reports/fvs-17-voleqns-scrib-exp-underflow.md): the NWO taper's
# A3·(HABH/DOB)² falls below −87 for tall slender trees and upstream SIGFPEs (EXP underflow trap). The patched oracle
# (FVSop_fvs17) takes PP1=AA1 there; AA2·EXP(arg) is far below one ULP of AA1, so this equals the untrapped value.
# =============================================================================

_orgv_tab(s::AbstractString, nr::Int, nc::Int) = reshape(parse.(Float32, split(s)), nr, nc)   # DATA column-major

# organon/orgvol.f:166-176 SCODE1 (SWO, 19) / SCODE2 (NWO+SMC, 11)
const _ORGV_SCODE1 = (202, 15, 17, 122, 117, 81, 263, 242, 231, 361, 431, 631, 805, 312, 815, 818, 351, 492, 920)
const _ORGV_SCODE2 = (202, 17, 263, 242, 231, 361, 312, 815, 351, 492, 920)
const _ORGV_SCODE3 = (351, 202, 263, 242, 312, 492, 920)                   # RAP

# voleqns.f SWO_DIB BTPAR(18,3) / NWO_DIB BTPAR(11,3) — bark thickness
const _SWO_BTPAR = _orgv_tab("""
 0.92443655  0.92162494  0.80860026  0.85897904  0.87875535  0.933707 0.9497 0.97 0.96317 0.94448
 0.859151 0.910499 0.97059 0.878457 0.889703 0.947 0.94448 0.94448
 0.98886654 1.0 1.01742589 1.0 1.0 1.0 1.0 1.0 1.0 0.9875170
 1.0178109 1.01475 0.993585 1.02393 1.0104062 1.0 0.9875170 0.9875170
 -0.03414550 -0.03415396 0.0 0.0 -0.07696055 0.0 0.0 0.0 0.0 0.0
 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0""", 18, 3)
const _NWO_BTPAR = _orgv_tab("""
 0.971330 0.92162494 0.933707 0.9497 0.97 0.96317 0.97059 0.878457 0.947 0.94448 0.94448
 0.966365 1.0 1.0 1.0 1.0 1.0 0.993585 1.02393 1.0 0.987517 0.987517
 0.0 -0.03415396 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0""", 11, 3)

const _RAP_BTPAR = _orgv_tab("""
 0.947 0.971330 0.933707 0.9497 0.97059 0.94448 0.94448
 1.0 0.966365 1.0 1.0 0.993585 0.987517 0.987517
 0.0 0.0 0.0 0.0 0.0 0.0 0.0""", 7, 3)                                     # RAP_DIB has no crown term

# voleqns.f SWO_DIB1FT SDPAR(18,5) / NWO_DIB1FT SDPAR(11,5) — stump (1-ft) diameter
const _SWO_SDPAR = _orgv_tab("""
 0.149809111 0.393048214 0.0 0.0 0.451569966 0.0 0.451569966 0.451569966 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
 0.900790279 0.729932627 1.0 1.04030514 0.831752493 0.989819 0.831752493 0.831752493 1.0 1.0 1.0 1.0 1.0 1.0 1.0
 1.0 1.0 1.0
 0.133648456 0.120814754 0.0 0.0 0.216216295 0.0 0.216216295 0.216216295 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0
 3.67532829 1.0 1.0 1.0 7.00446878 1.0 7.00446878 7.00446878 1.0 1.0 1.0 1.0 1.0 1.0 1.0 1.0 1.0 1.0
 1.0213663112 1.097851010 1.0 1.0 1.0560026859 1.0 1.056002686 1.056002686 1.0 1.0 1.0 1.0 1.0 1.0 1.0 1.0 1.0
 1.0""", 18, 5)
const _NWO_SDPAR = _orgv_tab("""
 0.149809111 0.393048214 0.0 0.451569966 0.451569966 0.0 0.0 0.0 0.0 0.0 0.0
 0.900790279 0.729932627 0.989819 0.831752493 0.831752493 1.0 1.0 1.0 1.0 1.0 1.0
 0.133648456 0.120814754 0.0 0.216216295 0.216216295 0.0 0.0 0.0 0.0 0.0 0.0
 3.67532829 1.0 1.0 7.00446878 7.00446878 1.0 1.0 1.0 1.0 1.0 1.0
 1.0213663112 1.097851010 1.0 1.0560026859 1.0560026859 1.0 1.0 1.0 1.0 1.0 1.0""", 11, 5)

const _RAP_SDPAR = _orgv_tab("""
 0.0 0.149809111 0.0 0.451569966 0.0 0.0 0.0
 1.0 0.900790279 0.989819 0.831752493 1.0 1.0 1.0
 0.0 0.133648456 0.0 0.216216295 0.0 0.0 0.0
 1.0 3.67532829 1.0 7.00446878 1.0 1.0 1.0
 1.0 1.0213663112 1.0 1.0560026859 1.0 1.0 1.0""", 7, 5)

# voleqns.f SWO_CCFV CCVPAR(8,8)+CMVPAR(8,6) / NWO_CCFV CCVPAR(5,8)+CMVPAR(5,6) — conifer cubic volume
const _SWO_CCVPAR = _orgv_tab("""
 1.24485628 1.33397259 1.27677676 0.855844369 0.90763281 1.168 0.887 0.887
 0.346490193 0.357808283 0.162198194 0.388366991 0.34284673 0.265430 0.367622 0.367622
 -0.56574969 -0.755355039 0.0 0.0 -0.63865388 0.0 0.0 0.0
 0.632239239 0.5 0.0 0.0 1.5857204 0.0 0.0 0.0
 -0.152406551 -0.261766125 0.0 0.0 0.0 0.0 0.0 0.0
 4.55802463 1.0 1.0 1.0 1.0 1.0 1.0 1.0
 -0.051186711 0.0 0.0 0.0 0.0 0.0 0.0 0.0
 1.0 1.0 0.0 0.0 1.0 0.0 0.0 0.0""", 8, 8)
const _SWO_CMVPAR = _orgv_tab("""
 -3.39101798 -0.76519904 -4.87435933 -4.87435933 -3.75729892 0.930057 0.885038 0.885038
 0.918583494 0.25 1.19484691 1.27588884 1.23328561 3.74152 3.29655 3.29655
 1.3330217 3.80136398 0.634341265 0.63434126 1.17859869 0.0 0.0 0.0
 -0.935974246 -1.7902001 0.0 0.0 -0.45135743 0.0 0.0 0.0
 3.0 1.0 1.0 1.0 2.0 0.0 0.0 0.0
 1.0 1.0 1.0 1.0 1.0 0.0 0.0 0.0""", 8, 6)
const _NWO_CCVPAR = _orgv_tab("""
 1.24485628 1.33397259 1.168 0.90763281 0.90763281
 0.346490193 0.357808283 0.265430 0.34284673 0.34284673
 -0.56574969 -0.755355039 0.0 -0.63865388 -0.63865388
 0.632239239 0.5 0.0 1.5857204 1.5857204
 -0.152406551 -0.261766125 0.0 0.0 0.0
 4.55802463 1.0 1.0 1.0 1.0
 -0.051186711 0.0 0.0 0.0 0.0
 1.0 1.0 0.0 1.0 1.0""", 5, 8)
const _NWO_CMVPAR = _orgv_tab("""
 -3.39101798 -0.76519904 0.930057 -3.75729892 -3.75729892
 0.918583494 0.25 3.74152 1.23328561 1.23328561
 1.3330217 3.80136398 0.0 1.17859869 1.17859869
 -0.935974246 -1.7902001 0.0 -0.45135743 -0.45135743
 3.0 1.0 0.0 2.0 2.0
 1.0 1.0 0.0 1.0 1.0""", 5, 6)

# RAP_CCFV CCVPAR(3,8), CMVPAR(3,6): rows DF, WH, RC. sic: voleqns.f:526-539 index them with SPGRP (2, 3, 4), not with the
# ISPGRP = SPGRP-1 it computes: Douglas-fir gets the hemlock row, hemlock the redcedar row, and redcedar reads past the rows, which
# stops FVS (a negative number to a power; FVS_SOURCE_BUGS.md). Redcedar gets its own row here.
const _RAP_CCVPAR = _orgv_tab("""
 1.24485628 1.168 0.90763281  0.346490193 0.265430 0.34284673  -0.56574969 0.0 -0.63865388  0.632239239 0.0 1.5857204
 -0.152406551 0.0 0.0  4.55802463 1.0 1.0  -0.051186711 0.0 0.0  1.0 0.0 1.0""", 3, 8)
const _RAP_CMVPAR = _orgv_tab("""
 -3.39101798 0.930057 -3.75729892  0.918583494 3.74152 1.23328561  1.3330217 0.0 1.17859869  -0.935974246 0.0 -0.45135743
 3.0 1.0 2.0  1.0 0.0 1.0""", 3, 6)

# voleqns.f SWO_HCFV HCVPAR(10,2)+HMVPAR(10,3) / NWO_HCFV HCVPAR(6,2)+HMVPAR(6,3) — hardwood cubic volume
const _SWO_HCVPAR = _orgv_tab("""
 0.09515994 0.04969879 0.06345756 0.06345756 0.06345756 0.06345756 0.06345756 0.04969879 0.04969879 0.04969879
 0.00247940 0.00247940 0.00208240 0.00208240 0.00208240 0.00208240 0.00208240 0.00247940 0.00247940 0.00247940""",
 10, 2)
const _SWO_HMVPAR = _orgv_tab("""
 -0.2391 -0.3741 -0.2792 -0.3741 -0.4270 -0.3741 -0.3741 -0.4280 -0.3741 -0.3741
 2.951 3.642 3.038 3.642 2.348 3.642 3.642 3.465 3.642 3.642
 -2.512 -3.406 -2.603 -3.406 -2.276 -3.406 -3.406 -3.269 -3.406 -3.406""", 10, 3)
const _NWO_HCVPAR = _orgv_tab("""
 0.09515994 0.06345756 0.06345756 0.04969879 0.04969879 0.04969879
 0.00247940 0.00208240 0.00208240 0.00247940 0.00247940 0.00247940""", 6, 2)
const _NWO_HMVPAR = _orgv_tab("""
 -0.2391 -0.4270 -0.3741 -0.4280 -0.3741 -0.3741
 2.951 2.348 3.642 3.465 3.642 3.642
 -2.512 -2.276 -3.406 -3.269 -3.406 -3.406""", 6, 3)

const _RAP_HCVPAR = _orgv_tab("0.06345756 0.04969879 0.04969879 0.00208240 0.00247940 0.00247940", 3, 2)
const _RAP_HMVPAR = _orgv_tab("-0.4270 -0.3741 -0.3741 2.348 3.642 3.642 -2.276 -3.406 -3.406", 3, 3)

# voleqns.f SWO_TAPER TPAR(8,5) (A3 = TPAR/100) / NWO_TAPER TPAR(5,5) — conifer taper
const _SWO_TPAR = _orgv_tab("""
 -0.55029801 -0.342017552 -0.595823501 -0.6 -0.596278066 -0.55029801 -0.596278066 -0.596278066
 -0.69479837 -0.777574201 -1.25803662 -0.48435806 -0.83987883 -0.69479837 -0.83987883 -0.83987883
 -6.13100423 -4.33569876 -13.867406 -3.3249206 -6.85768402 -6.13100423 -6.85768402 -6.85768402
 0.35697451 0.672963393 0.0998711245 0.10862035 0.134178717 0.35697451 0.134178717 0.134178717
 0.5 0.33 0.6 0.74 0.71 0.5 0.71 0.71""", 8, 5)
const _NWO_TPAR = _orgv_tab("""
 -0.55029801 -0.342017552 -0.55029801 -0.596278066 -0.596278066
 -0.69479837 -0.777574201 -0.69479837 -0.83987883 -0.83987883
 -6.13100423 -4.33569876 -6.13100423 -6.85768402 -6.85768402
 0.35697451 0.672963393 0.35697451 0.134178717 0.134178717
 0.5 0.33 0.5 0.71 0.71""", 5, 5)

const _RAP_TPAR = _orgv_tab("""
 -0.55029801 -0.55029801 -0.596278066  -0.69479837 -0.69479837 -0.83987883  -6.13100423 -6.13100423 -6.85768402
 0.35697451 0.35697451 0.134178717  0.5 0.5 0.71""", 3, 5)

# voleqns.f LOGVOL SVTBL(80) / SVTBL16(6) / SVTBL32(6) — Scribner board feet per foot of log by small-end DIB
const _ORGV_SVTBL = parse.(Float32, split("""
 0. .143 .39 .676 1.07 1.160 1.4 1.501 2.084 3.126 3.749 4.9 6.043 7.14 8.88 10. 11.528 13.29 14.99 17.499 18.99
 20.88 23.51 25.218 28.677 31.249 34.22 36.376 38.04 41.06 44.376 45.975 48.99 50. 54.688 57.66 64.319 66.73 70.
 75.24 79.48 83.91 87.19 92.501 94.99 99.075 103.501 107.97 112.292 116.99 121.65 126.525 131.51 136.51 141.61
 146.912 152.21 157.71 163.288 168.99 174.85 180.749 186.623 193.17 199.12 205.685 211.81 218.501 225.685 232.499
 239.317 246.615 254.04 261.525 269.04 276.63 284.26 292.501 300.655 308.97"""))
const _ORGV_SVTBL16 = parse.(Float32, split("1.249 1.608 1.854 2.410 3.542 4.167"))
const _ORGV_SVTBL32 = parse.(Float32, split("1.57 1.8 2.2 2.9 3.815 4.499"))

"orgvol.f:159-205 SPGROUP_VOL: ORGANON species group of FIA code `spp` (SWO folds 15/17 into group 2); −9999 if absent."
function orgv_spgroup(vers::Int, spp::Integer)
    if vers == 1
        j = findfirst(==(spp), _ORGV_SCODE1)
        j === nothing && return -9999
        return j > 2 ? j - 1 : j
    elseif vers == 2 || vers == 3
        j = findfirst(==(spp), _ORGV_SCODE2)
        return j === nothing ? -9999 : j
    elseif vers == 4
        j = findfirst(==(spp), _ORGV_SCODE3)
        return j === nothing ? -9999 : j
    end
    return -9999
end

# voleqns.f SWO_DIB (:57-91) / NWO_DIB (:93-123): DIB = E1·DBH^E2·EXP(E3·(1−CR)^0.5)
@inline function _orgv_dib(vers::Int, g::Int, dbh::Float32, cr::Float32)
    if vers == 1
        e1 = _SWO_BTPAR[g, 1]; e2 = _SWO_BTPAR[g, 2]; e3 = _SWO_BTPAR[g, 3]
    elseif vers == 4                                # RAP_DIB (:118-136)
        return _RAP_BTPAR[g, 1] * fpow(dbh, _RAP_BTPAR[g, 2])
    elseif g == 1                                   # NWO_DIB:115-118 DF
        e1 = 0.903563f0; e2 = 0.989388f0; e3 = 0f0
    else
        e1 = _NWO_BTPAR[g, 1]; e2 = _NWO_BTPAR[g, 2]; e3 = _NWO_BTPAR[g, 3]
    end
    return e1 * fpow(dbh, e2) * fexp(e3 * fpow(1f0 - cr, 0.5f0))
end

# voleqns.f SWO_DIB1FT (:144-191) / NWO_DIB1FT (:193-232): DIB1FT = G0 + G1·EXP(G2·CR^G3)·DBH^G4
@inline function _orgv_dib1ft(vers::Int, g::Int, dbh::Float32, cr::Float32)
    p = vers == 1 ? _SWO_SDPAR : vers == 4 ? _RAP_SDPAR : _NWO_SDPAR
    return p[g, 1] + p[g, 2] * fexp(p[g, 3] * fpow(cr, p[g, 4])) * fpow(dbh, p[g, 5])
end

# The stump (below-1-ft) section terms shared by *_CCFV:357-365 and *_HCFV:637-640 (CFSH polynomial).
@inline function _orgv_stump_poly(dibd::Float32, cfsh::Float32)
    a = 4.5f0 - dibd; b = 1f0 - dibd
    return (1f0 / 6174f0) * (fpowi(a, 3) * cfsh - 1.5f0 * fpowi(a, 2) * b * fpowi(cfsh, 2) +
                             a * fpowi(b, 2) * fpowi(cfsh, 3) - 0.25f0 * fpowi(b, 3) * fpowi(cfsh, 4))
end

# voleqns.f SWO_CCFV (:272-368) / NWO_CCFV (:370-460): conifer cubic volume above + below breast height.
function _orgv_ccfv(vers::Int, g::Int, dbh::Float32, ht::Float32, cr::Float32, dib::Float32, dib1ft::Float32,
                    cftd::Float32, cfsh::Float32)
    cm = vers == 1 ? _SWO_CMVPAR : vers == 4 ? _RAP_CMVPAR : _NWO_CMVPAR
    cc = vers == 1 ? _SWO_CCVPAR : vers == 4 ? _RAP_CCVPAR : _NWO_CCVPAR
    vers == 4 && (g = min(g, 3))                                     # see _RAP_CCVPAR
    a1 = cm[g, 1]; a2 = cm[g, 2]; a3 = cm[g, 3]; a4 = cm[g, 4]; a5 = cm[g, 5]; eqno1 = cm[g, 6]
    b1 = cc[g, 1] / 1000f0; b2 = cc[g, 2]; b3 = cc[g, 3]; b4 = cc[g, 4]; b5 = cc[g, 5]; b6 = cc[g, 6]; b7 = cc[g, 7]
    eqno2 = cc[g, 8]
    vabh = 0f0; vbbh = 0f0
    pi = 3.14159265f0
    hcb = ht - cr * ht                                               # :337-342 crown ratio above breast height
    crabh = hcb > 4.5f0 ? (ht - hcb) / (ht - 4.5f0) : 1f0
    if !(dib <= cftd)                                                # :346 IF(DIB.LE.CFTD) GO TO 20
        rat = eqno1 < 0.5f0 ? 1f0 - a1 * fpow(cftd / dib, a2) :
              1f0 - fexp(a1 * fpow(1f0 - cftd / dib, a2)) * fpow(cftd / dib, a3 + a4 * fpow(cr, a5))
        # fvs-20 (upstream_reports): for a cedar (IC/RC/PY B3=−0.639, B4=1.586) over ~22" B3·DBH^B4 < −87 and upstream
        # SIGFPEs on the EXP underflow; the patched oracle takes X1 = (..)^B2, which is what 1−EXP(→0) = 1 gives here.
        x1 = fpow((ht - 4.5f0) / dbh, b2 * fpow(1f0 - fexp(b3 * fpow(dbh, b4)), eqno2))
        x2 = fexp(b5 * fpow(crabh, b6))
        x3 = fpow(dbh, b7)
        vabh = rat * (b1 * x1 * x2 * x3 * fpowi(dbh, 2) * (ht - 4.5f0))
    end
    dibd = fpow(dib / dib1ft, 2f0 / 3f0)                            # :358 label 20
    sdib = fpow((4.5f0 - dibd - cfsh * (1f0 - dibd)) / 3.5f0, 1.5f0) * dib1ft
    if !(sdib <= cftd)                                               # :360 IF(SDIB.LE.CFTD) GO TO 10
        r = dib / dib1ft
        vbbh = (0.25f0 * pi * fpowi(dib1ft, 2)) * ((1f0 / 43904f0) * (729f0 + 81f0 * dibd +
               297f0 * fpow(r, 4f0 / 3f0) + 265f0 * fpowi(r, 2)) - _orgv_stump_poly(dibd, cfsh))
    end
    valu = vabh + vbbh                                               # :367 label 10
    return valu < 0f0 ? 0f0 : valu
end

# voleqns.f SWO_HCFV (:552-622) / NWO_HCFV (:624-686): hardwood cubic (Snell & Little 1983) less the stump.
function _orgv_hcfv(vers::Int, g::Int, dbh::Float32, ht::Float32, dib::Float32, dib1ft::Float32,
                    cftd::Float32, cfsh::Float32)
    pi = 3.14159265f0
    vers == 4 && g == 1 && return 0.04969879f0 + 0.00247940f0 * fpowi(dbh, 2) * ht      # RAP red alder: total volume, whatever the top (:752-756)
    k = vers == 1 ? g - 8 : vers == 4 ? g - 4 : g - 5                # INDSPG = SPGRP−8 (SWO) / −4 (RAP) / −5 (NWO)
    hm = vers == 1 ? _SWO_HMVPAR : vers == 4 ? _RAP_HMVPAR : _NWO_HMVPAR
    hc = vers == 1 ? _SWO_HCVPAR : vers == 4 ? _RAP_HCVPAR : _NWO_HCVPAR
    a1 = hm[k, 1]; a2 = hm[k, 2]; a3 = hm[k, 3]; b0 = hc[k, 1]; b1 = hc[k, 2]
    cvts = b0 + b1 * fpowi(dbh, 2) * ht
    cvm = cvts * (1f0 + a1 * fpow(cftd, a2) * fpow(dbh, a3))
    cvm < 0f0 && (cvm = 0f0)
    dibd = fpow(dib / dib1ft, 2f0 / 3f0)
    sdib = fpow((4.5f0 - dibd - cfsh * (1f0 - dibd)) / 3.5f0, 1.5f0) * dib1ft
    sdib <= cftd && return 0f0                                       # :605-608
    cvs = (0.25f0 * pi * fpowi(dib1ft, 2)) * _orgv_stump_poly(dibd, cfsh)
    valu = cvm - cvs
    return valu < 0f0 ? 0f0 : valu
end

"voleqns.f:4-55 CF: the tree's OSU cubic volume to top DIB `cftd` above stump `cfsh` (VERSION 1 SWO, 2/3 NWO, 4 RAP)."
function orgv_cf(vers::Int, spp::Integer, g::Int, dbh::Float32, ht::Float32, cr::Float32, cftd::Float32,
                 cfsh::Float32)
    dib = _orgv_dib(vers, g, dbh, cr)
    dib1ft = _orgv_dib1ft(vers, g, dbh, cr)
    return spp <= 300 ? _orgv_ccfv(vers, g, dbh, ht, cr, dib, dib1ft, cftd, cfsh) :
                        _orgv_hcfv(vers, g, dbh, ht, dib, dib1ft, cftd, cfsh)
end

# voleqns.f LOGVOL (:938-1020), the N = 1/3/4 paths SCRIB_VOL uses (N=2's NL/LVOL/TOTS tallies feed only LOG_TABLE).
# Returns (DI, V): the taper DIB at height `h` and, for N = 3, the log's Scribner volume (EX = 1).
@inline function _orgv_logvol(n::Int, logll::Int, wlt::Float32, h::Float32, habh::Float32, pp1::Float32,
                              pp2::Float32, pdib::Float32, d::Float32, tll::Float32)
    rh = n == 1 ? wlt : (h - 4.5f0) / habh
    i2 = wlt <= 0f0 ? 0f0 : 1f0
    i1 = (rh >= 0f0 && rh <= wlt) ? 0f0 : 1f0
    jp1 = (rh - 1f0) / (wlt - 1f0)
    jp2 = (wlt - rh) / (wlt - 1f0)
    a = 1f0 - rh + i2 * (rh + i1 * (jp1 * (1f0 + jp2) - 1f0)) - (rh - 1f0) * (rh - i2 * rh)
    b = pp1 * (i2 * (rh + i1 * (jp1 * (rh + wlt * jp2) - rh)) - (rh - 1f0) * (rh - i2 * rh))
    c = pp2 * i2 * (fpowi(rh, 2) + i1 * (jp1 * wlt * (2f0 * rh - wlt + wlt * jp2) - fpowi(rh, 2)))
    di = pdib * (a + b + c)
    (n == 1 || n == 4) && return di, 0f0
    return di, _orgv_svlog(di, d, tll, logll)
end
# The Scribner table of LOGVOL (:998-1015) and RA_LOGVOL: a log of small-end diameter `di`, EX = 1.
function _orgv_svlog(di::Float32, d::Float32, tll::Float32, logll::Int)::Float32
    len = (d < 1f0 || d > 1f0) ? trunc(Int, tll) : logll            # :998-1002
    dii = trunc(Int, di)
    if 6 <= dii <= 11
        return 16 <= len <= 31 ? _ORGV_SVTBL16[dii - 5] * Float32(len) :
               32 <= len <= 40 ? _ORGV_SVTBL32[dii - 5] * Float32(len) : _ORGV_SVTBL[dii] * Float32(len)
    end
    return _ORGV_SVTBL[dii] * Float32(len)
end

# voleqns.f TAPER_RA: red alder's inside-bark diameter at height `hi`
function _orgv_taper_ra(dbh::Float32, ht::Float32, cr::Float32, hi::Float32)::Float32
    d140 = 0.000585f0 + 0.997212f0 * dbh
    z = hi / ht; p = 4.5f0 / ht
    x = (1f0 - fpow(z, 0.5f0)) / (1f0 - fpow(p, 0.5f0))
    c = 0.2623f0 * (1.364409f0 * fpow(d140, 0.3333333f0) * fexp(-18.7695f0 * z) +
                    fexp(3.1931f0 * fpow(cr, 0.1631f0) * fpow(d140 / ht, 0.4180f0) * z))
    return 0.9113f0 * fpow(d140, 1.0160f0) * fpow(x, c)
end
# voleqns.f RA_MH: the height, in steps of 0.1 ft from the top, where the diameter first reaches `td`
function _orgv_ra_mh(dbh::Float32, ht::Float32, cr::Float32, td::Float32)::Float32
    td <= 0f0 && return ht
    _orgv_taper_ra(dbh, ht, cr, 0f0) <= td && return 0f0
    for i in 1:(trunc(Int, round(10f0 * ht, RoundNearestTiesAway)) - 1)
        hi = ht - 0.1f0 * Float32(i)
        _orgv_taper_ra(dbh, ht, cr, hi) >= td && return hi
    end
    return 0f0
end
# voleqns.f RA_SCRIB: Scribner board feet of a red alder
function _orgv_ra_scrib(logll::Int, logtd::Float32, logsh::Float32, logta::Float32, logml::Float32, dob::Float32, ht::Float32, cr::Float32)::Float32
    mh = _orgv_ra_mh(dob, ht, cr, logtd)
    (mh == 0f0 || mh <= logsh) && return 0f0
    fll = Float32(logll); valu = 0f0
    nw = max(trunc(Int, (mh - logsh) / (fll + logta)), 0)
    tll = mh - logsh - Float32(nw) * (fll + logta)
    h = logsh
    for _ in 1:nw
        h = h + fll + logta
        valu += _orgv_svlog(_orgv_taper_ra(dob, ht, cr, h), 1f0, tll, logll)
    end
    if tll >= logml + logta
        tll = Float32(trunc(Int, tll - logta)) + logta
        h += tll
        valu += _orgv_svlog(_orgv_taper_ra(dob, ht, cr, h), tll / fll, tll, logll)
    end
    return max(valu, 0f0)
end

"""
    orgv_scrib(vers, spp, g, logll, logtd, logsh, logta, logml, dob, ht, cr) -> Float32

voleqns.f:798-936 SCRIB_VOL: Scribner board feet of a conifer (`spp ≤ 300`; hardwoods 0) bucked into `logll`-ft logs
(trim `logta` FEET — VOLCAL passes LOGTA/12) from stump `logsh` up to the merchantable height where the taper DIB
reaches `logtd`, plus a top log of ≥ `logml`+trim. Carries the fvs-17 EXP-underflow guard (header).
"""
function orgv_scrib(vers::Int, spp::Integer, g::Int, logll::Int, logtd::Float32, logsh::Float32, logta::Float32,
                    logml::Float32, dob::Float32, ht::Float32, cr::Float32)
    d = 0f0; tll = 0f0; valu = 0f0
    (vers == 4 && spp == 351) && return _orgv_ra_scrib(logll, logtd, logsh, logta, logml, dob, ht, cr)
    spp > 300 && return 0f0                                          # :829
    hcb = (1f0 - cr) * ht
    habh = ht - 4.5f0
    if vers == 1                                                     # SWO_DIB + SWO_TAPER (A3 = TPAR/100)
        pdib = _orgv_dib(1, g, dob, cr)
        aa1 = _SWO_TPAR[g, 1]; aa2 = _SWO_TPAR[g, 2]; a3 = _SWO_TPAR[g, 3] / 100f0; a4 = _SWO_TPAR[g, 4]
        alp = _SWO_TPAR[g, 5]
    elseif vers == 4                                                 # RAP_DIB + RAP_TAPER (A3 as NWO)
        pdib = _orgv_dib(4, g, dob, cr); aa1, aa2, a3, a4, alp = ntuple(j -> _RAP_TPAR[g-1, j], 5)
    else                                                             # NWO_DIB + NWO_TAPER
        pdib = _orgv_dib(vers, g, dob, cr)
        aa1 = _NWO_TPAR[g, 1]; aa2 = _NWO_TPAR[g, 2]; a3 = _NWO_TPAR[g, 3]; a4 = _NWO_TPAR[g, 4]
        alp = _NWO_TPAR[g, 5]
    end
    wlt = (alp * hcb - 4.5f0) / habh
    texp = a3 * fpowi(habh / dob, 2)                                 # fvs-17: TEXP < −87 ⇒ PP1 = AA1
    pp1 = texp < -87f0 ? aa1 : aa1 + aa2 * fexp(texp)
    pp2 = a4
    pdib <= logtd && return 0f0                                      # :845 GO TO 10 (VALU = 0)
    # merchantable height (:849-907)
    di, _ = _orgv_logvol(1, logll, wlt, alp * hcb, habh, pp1, pp2, pdib, d, tll)
    if wlt <= 0f0
        a = -(pp1 + 1f0) / fpowi(habh, 2); b = pp1 / habh; c = 1f0 - logtd / pdib
    elseif wlt > 0f0 && di <= logtd
        a = pp2 / fpowi(habh, 2); b = pp1 / habh; c = 1f0 - logtd / pdib
    else
        a = (pp2 * fpowi(wlt, 2) - pp1 - 2f0 * pp2 * wlt - 1f0) / (fpowi(habh, 2) * fpowi(wlt - 1f0, 2))
        b = ((2f0 * wlt - 1f0 + pp2 * fpowi(wlt, 2) + pp1 * fpowi(wlt, 2)) - (pp2 * fpowi(wlt, 2) - pp1 -
             2f0 * pp2 * wlt - 1f0)) / (habh * fpowi(wlt - 1f0, 2))
        c = -(logtd / pdib + (2f0 * wlt - 1f0 + pp2 * fpowi(wlt, 2) + pp1 * fpowi(wlt, 2)) / fpowi(wlt - 1f0, 2))
    end
    root = fpowi(b, 2) - 4f0 * a * c
    mh = 0f0
    if !(root < 0f0)
        hm1 = (-b + sqrt(root)) / (2f0 * a)
        hm2 = (-b - sqrt(root)) / (2f0 * a)
        nlogtd = round(Int, logtd * 10f0, RoundNearestTiesAway)
        if hm1 > 0f0 && hm1 <= habh                                  # :883-890 top-diameter check
            di, _ = _orgv_logvol(4, logll, wlt, hm1 + 4.5f0, habh, pp1, pp2, pdib, d, tll)
            round(Int, di * 10f0, RoundNearestTiesAway) != nlogtd && (hm1 = 0f0)
        else
            hm1 = 0f0
        end
        if hm2 > 0f0 && hm2 <= habh
            di, _ = _orgv_logvol(4, logll, wlt, hm2 + 4.5f0, habh, pp1, pp2, pdib, d, tll)
            round(Int, di * 10f0, RoundNearestTiesAway) != nlogtd && (hm2 = 0f0)
        else
            hm2 = 0f0
        end
        ok = true
        if hm1 <= 0f0 || hm1 > habh                                  # :899-906
            if hm2 <= 0f0 || hm2 > habh
                ok = false
            else
                mh = hm2
            end
        elseif hm2 < 0f0 || hm2 > habh
            mh = hm1
        else
            mh = max(hm1, hm2)
        end
        ok && (mh = mh + 4.5f0)
    end
    # label 21: log volumes (:911-933)
    fll = Float32(logll)
    nw = trunc(Int, (mh - logsh) / (fll + logta))
    nw < 0 && (nw = 0)
    tll = mh - logsh - Float32(nw) * (fll + logta)
    h = logsh
    for _ in 1:nw
        h = h + fll + logta
        _, volg = _orgv_logvol(3, logll, wlt, h, habh, pp1, pp2, pdib, 1f0, tll)
        valu = valu + volg
    end
    if tll >= logml + logta                                          # top log
        j = trunc(Int, tll - logta)
        tll = Float32(j) + logta
        d = tll / fll
        h = h + tll
        _, volg = _orgv_logvol(3, logll, wlt, h, habh, pp1, pp2, pdib, d, tll)
        valu = valu + volg
    end
    return valu < 0f0 ? 0f0 : valu                                   # label 10
end

"""
    orgv_volcal!(c::Control, vers, spp, tcftd, dbh, ht, cr) -> (ok, cfvol, bfvol)

orgvol.f:4-47 VOLCAL. The spec defaults (:23-29) write back into the ORGANON common (CFSH/LOGTD/LOGSH/LOGTA/LOGLL/LOGML
are passed by reference from vols.f; CFTD is VOLS's local TCFTD). EDIT_VOL (:49-157) errors ⇒ `ok = false`, nothing
computed (VOLS then keeps MCF = 0 and its stale BBFV). The EDIT_VOL warnings only feed VOLS's DEBUG writes.
"""
function orgv_volcal!(c, vers0::Int, spp::Integer, tcftd::Float32, dbh::Float32, ht::Float32, cr::Float32)
    cftd = tcftd < 0f0 ? 0f0 : tcftd
    c.org_cfsh < 0f0 && (c.org_cfsh = 0f0)
    c.org_logtd <= 0f0 && (c.org_logtd = 6f0)
    c.org_logsh <= 0f0 && (c.org_logsh = 0.5f0)
    c.org_logta <= 0f0 && (c.org_logta = 8f0)
    c.org_logll <= 0f0 && (c.org_logll = 32f0)
    c.org_logml <= 0f0 && (c.org_logml = 8f0)
    vers = (vers0 < 1 || vers0 > 4) ? 1 : vers0
    cfsh = c.org_cfsh; logtd = c.org_logtd; logsh = c.org_logsh; logta = c.org_logta
    logll = c.org_logll; logml = c.org_logml
    # EDIT_VOL volume-specification errors (:72-91)
    (cfsh > 4.5f0 || logml > logll || (logtd > 0f0 && logtd < 1f0) || logsh > 4.5f0 ||
     (logta > 0f0 && logta < 1f0)) && return (false, 0f0, 0f0)
    # tree errors (:95-111): CKSP, DBH ≤ 0.09, HT ≤ 4.5, CR ∉ [0,1]
    g = orgv_spgroup(vers, spp)
    (g < 0 || dbh <= 0.09f0 || ht <= 4.5f0 || cr < 0f0 || cr > 1f0) && return (false, 0f0, 0f0)
    cfvol = orgv_cf(vers, spp, g, dbh, ht, cr, cftd, cfsh)
    bfvol = orgv_scrib(vers, spp, g, trunc(Int, logll), logtd, logsh, logta / 12f0, logml, dbh, ht, cr)
    return (true, cfvol, bfvol)
end

"""
    compute_volumes_orgvols!(s)

organon/vols.f:180-237, the LORGVOLS branch of VOLS (OC/OP with ORGVOLS 1). For every record with PROB > 0 — live
records then the cycle-0 dead ones (IPASS 2), in FVS record order — VOLCAL gives MCF and BBFV, and VOLS stores
CFV = MCFV = MCF, BFV = BBFV, SCFV = 0, then GO TO 200: no HT2TD (zeroed at entry, vols.f:85-90), no WK5 accretion,
no defect correction and no DEFECT repack. BBFV is a VOLS local that this branch never resets, so a record VOLCAL
rejects (HT ≤ 4.5, DBH ≤ 0.09, CR outside [0,1]) keeps the board feet of the previous record VOLCAL accepted.
D is the end-of-cycle DBH (vols.f:175 D+DG/BARK — the jl record already holds it) and H is HT(I), not NORMHT.
FCR = ICR/100 is the crown FVS holds at UPDATE (`_orgv_vols_icr`).
"""
function compute_volumes_orgvols!(s::StandState)
    c = s.control; t = s.trees
    op = s.variant isa Olympic
    vers = op ? op_organon_version(s) : max(Int(c.org_imodty), 1)    # IMODTY: op/sitset.f:60-70; oc/grinit.f:250 (0 here = 1)
    fill!(t.merch_top_cf, 0f0); fill!(t.merch_top_bf, 0f0)          # vols.f:85-90 HT2TD = 0
    byp = s.fire === nothing ? Int32[] : s.fire.crown_bypass
    pre = (!op && s.calib.oc_cr0_cycle == c.cycle) ? s.calib.oc_cr0 : Int32[]
    bbfv = 0f0                                                       # vols.f BBFV (stale across rejected records)
    # IPASS 1: I = 1..ITRN; IPASS 2: I = IREC2..MAXTRE — the dead records were stored from MAXTRE DOWN as read, so in jl's
    # read order (t.n+1 … t.n+t.ndead) that is the last-read first. The order matters only for the stale BBFV.
    nl = t.n; nd = t.ndead
    D = dbg(s, "VOLS")
    ecl = econ_log_capture(s)                                        # organon/vols.f:290-291 ECVOL (no NVEL logs)
    @inbounds for k in 1:(nl + nd)
        i = k <= nl ? k : nl + nd - (k - nl - 1)
        t.tpa[i] > 0f0 || continue                                   # vols.f:132 IF(P.LE.0.0) GO TO 200
        sp = Int(t.species[i])
        spp = op ? op_organon_fia(sp) : orgspc(sp)                   # vols.f:203 ORGSPC
        fcr = Float32(_orgv_vols_icr(t, i, byp, pre)) / 100f0        # vols.f:214 REAL(ICR)/100.0
        tcftd = spp >= 300 ? c.org_cftdhw : c.org_cftd               # vols.f:219-220
        ir = k <= nl ? i : MAXTRE + 1 - (i - nl)
        D && dbg_volcal!(s, ir, spp, tcftd, t.dbh[i], t.height[i], fcr)
        ok, mcf, bf = orgv_volcal!(c, vers, spp, tcftd, t.dbh[i], t.height[i], fcr)
        ok || (mcf = 0f0)
        ok && (bbfv = bf)
        D && dbg_volcal_flags!(s, ir, vers, spp, t.dbh[i], t.height[i], fcr, bbfv)
        t.cuft_vol[i] = mcf                                          # vols.f:280-283 TCF = MCF; CFV = TCF
        t.merch_cuft_vol[i] = mcf
        t.saw_cuft_vol[i] = 0f0                                      # vols.f:194 SCFV(I) = 0
        t.bdft_vol[i] = bbfv
        # VOLCAL has no logs: CFLDIA/BFLDIA were cleared per record (vols.f:153-157), so ECVOL zeroes the slots.
        econ_log_store!(ecl, i, bbfv, mcf, nothing, nothing)
    end
    return s
end

# ICR(I) as FVS holds it when UPDATE calls VOLS (gradd.f:180), before GRADD's CROWN (gradd.f:254):
#   - FMKILL's crown hand-back (fmkill.f:92-94) left ICR = −FMICR; jl keeps FMICR in s.fire.crown_bypass (crown_pct = +FMICR);
#   - HTGSTP (htgstp.f:189, gradd.f:158) left ICR = −NEW; jl stores that negative in crown_pct too;
#   - otherwise the cycle-start crown. OP's crown_pct still holds it (CR2 is applied at CROWN). OC's growth hook writes the
#     ORGANON CR2 crown inline, so OC reads the hook's cycle-start stash oc_cr0 (a cycle that triples has none: ICR is still the old one).
# A negative ICR fails VOLCAL's CR test (orgvol.f:105 TERROR(4)) — MCF = 0 and the stale BBFV.
@inline function _orgv_vols_icr(t, i::Int, byp::Vector{Int32}, pre::Vector{Int32})
    i <= length(byp) && byp[i] != 0 && return -Int(byp[i])
    icr = Int(t.crown_pct[i])
    icr < 0 && return icr
    return i <= t.n && i <= length(pre) ? Int(pre[i]) : icr
end
