# =============================================================================
# htdbh.jl (westsierra) — WS Curtis-Arney height↔diameter (ws/htdbh.f). Chunk 4b.
#
# MODE=1 (H→D) inverse Curtis-Arney, used by regent (ws/regent.f:530-534) for the CA-surrogate regen
# species' DK/DKK breast-height crossing — and it fires even with LHTDRG=false (regent condition
# `.NOT.LHTDRG .OR. (LHTDRG.AND.IABFLG=1)` is TRUE when LHTDRG is false). CURARN(43,3)=P2/P3/P4, SPLINE(43)=Z.
# Nonzero only for the CA-surrogate/GS/RW/MC species (the WS-native main species use the linear DK=AX+BX·HK
# in regent, not this). MODE 0 (D→H, ws_htcalc-style) is a follow-on (not needed by regent's H→D path).
# =============================================================================

# ws/htdbh.f DATA CURARN(43,3) — Curtis-Arney P2 (col1), P3 (col2), P4 (col3); index = ISPC.
const WS_HTDBH_P2 = Float32[
  0,0,0,595.1068,0, 0,0,0,99.1568,99.1568, 0,101.5170,0,101.5170,101.5170,
  101.5170,101.5170,0,101.5170,101.5170, 0,0,595.1068,0,101.5170,
  101.5170,101.5170,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 1709.7229,0,0]
const WS_HTDBH_P3 = Float32[
  0,0,0,5.8103,0, 0,0,0,12.1300,12.1300, 0,4.7066,0,4.7066,4.7066,
  4.7066,4.7066,0,4.7066,4.7066, 0,0,5.8103,0,4.7066,
  4.7066,4.7066,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 5.8887,0,0]
const WS_HTDBH_P4 = Float32[
  0,0,0,-0.3821,0, 0,0,0,-1.3272,-1.3272, 0,-0.9540,0,-0.9540,-0.9540,
  -0.9540,-0.9540,0,-0.9540,-0.9540, 0,0,-0.3821,0,-0.9540,
  -0.9540,-0.9540,0,0,0, 0,0,0,0,0, 0,0,0,0,0, -0.2286,0,0]
const WS_HTDBH_SPLINE = Float32[
  0,0,0,3,0, 0,0,0,5,5, 0,2,0,2,2, 2,2,0,2,2, 0,0,3,0,2,
  2,2,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 3,0,0]

# ws/htdbh.f MODE=0 (D→H). Returns predicted total height (ft) for DBH d. Curtis-Arney with the SPLINE(Z)
# small-tree linear tie to (0.3, 4.51). Used by cratet.f dubbing for the LHTDRG-false surrogate species
# (their CURARN P2/P3/P4 are nonzero); native species dub via the Wykoff HT-DBH (ht1/ht2), not this.
@inline function ws_htdbh_height(ifor::Int, sp::Int, d::Float32)::Float32
    p2 = WS_HTDBH_P2[sp]; p3 = WS_HTDBH_P3[sp]; p4 = WS_HTDBH_P4[sp]; z = WS_HTDBH_SPLINE[sp]
    if d >= z
        return 4.5f0 + p2 * fexp(-1f0 * p3 * fpow(d, p4))
    else
        return ((4.5f0 + p2 * fexp(-1f0 * p3 * fpow(z, p4)) - 4.51f0) * (d - 0.3f0) / (z - 0.3f0)) + 4.51f0
    end
end

# ws/htdbh.f MODE=1 (H→D). Returns predicted DBH for total height h (ft). ifor unused (matches Fortran).
@inline function ws_htdbh_dbh(ifor::Int, sp::Int, h::Float32)::Float32
    p2 = WS_HTDBH_P2[sp]; p3 = WS_HTDBH_P3[sp]; p4 = WS_HTDBH_P4[sp]; z = WS_HTDBH_SPLINE[sp]
    hatz = 4.5f0 + p2 * fexp(-1f0 * p3 * fpow(z, p4))
    if h >= hatz
        return fexp(flog((flog(h - 4.5f0) - flog(p2)) / (-1f0 * p3)) * 1f0 / p4)   # ALOG(..)*1./P4, left to right
    else
        return (((h - 4.51f0) * (z - 0.3f0)) / (4.5f0 + p2 * fexp(-1f0 * p3 * fpow(z, p4)) - 4.51f0)) + 0.3f0
    end
end

# ws/blkdat.f:247-266 — the BLOCKDATA Wykoff HT-DBH HT1/HT2 (cratet.f AX=HT1(ISPC) unless IABFLG==0, BX=HT2(ISPC)).
const WS_BLK_HT1 = Float32[
    4.86039, 4.86039, 4.86039, 5.3401, 4.86039, 4.86039, 4.86039, 4.86039, 4.8358, 4.8358,
    4.86039, 4.6843, 4.86039, 4.6843, 4.6843, 4.6843, 4.6843, 4.86039, 4.6843, 4.6843,
    4.1920, 4.86039, 5.3401, 4.86039, 4.6843, 4.6843, 4.6843, 4.80420, 4.80420, 4.80420,
    4.80420, 4.80420, 4.80420, 4.80420, 4.80420, 4.80420, 4.80420, 4.80420, 4.80420, 4.80420,
    5.1520, 4.86039, 4.80420]
const WS_BLK_HT2 = Float32[
    -9.32795, -9.32795, -9.32795, -15.9354, -9.32795, -9.32795, -9.32795, -9.32795, -9.2077, -9.2077,
    -9.32795, -6.5516, -9.32795, -6.5516, -6.5516, -6.5516, -6.5516, -9.32795, -6.5516, -6.5516,
    -5.1651, -9.32795, -15.9354, -9.32795, -6.5516, -6.5516, -6.5516, -9.92422, -9.92422, -9.92422,
    -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422,
    -13.5760, -9.32795, -9.92422]
# ws/cratet.f:71-73 DATA A/B/C — the R5 large-tree dub coefficients AHATR5/BHATR5/CHATR5 = A/B/C(IFOR); forkod.f's
# final SELECT folds IFOR 7..13 back into 1..6 (_ws_forkod_remap), so IFOR stays in range.
const WS_R5_A = Float32[-17.7893, -17.2775, -16.5610, -15.4964, -12.4808, -14.7932]
const WS_R5_B = Float32[8.4685, 10.4642, 8.8542, 9.7091, 7.7915, 8.3094]
const WS_R5_C = Float32[7.6272, 6.2137, 7.3138, 6.4437, 7.1568, 6.9113]

"""
    ws_cratet_dub(ifor, sp, d, ax, iabflg1, lhtdrg, r5si, dead) -> H

ws/cratet.f DO 130 (live, :432-496) / DO 145 (dead, :550-618) missing / broken-top height for D>0.1. AX = AA when
IABFLG==0 else the blkdat HT1, BX = blkdat HT2. CA-surrogate species (4,9:10,12,14:17,19:20,23,25:27) and MC (41, its
own D<5 line) take the Wykoff value and then HTDBH MODE 0 overrides it unless calibrated. The native conifers/oaks
(CASE DEFAULT) keep the Wykoff value — they never call HTDBH. With IABFLG==1 and a site (R5SI=SITEAR(ISPC)>0), the R5
dub H=A+B√D+C√D√(6−SC) replaces it for D>3 and the listed species (the dead loop's list adds IC=4), and IC(5) is ×0.76.
Floor 4.5. FIA WS 22958823010497: broken-top SP D31.7 normal height 101.54 (Wykoff) → R5, Ht2TDCF 120.3 live.
"""
function ws_cratet_dub(ifor::Int, sp::Int, d::Float32, ax::Float32, iabflg1::Bool, lhtdrg::Bool,
                       r5si::Float32, dead::Bool)::Float32
    bx = WS_BLK_HT2[sp]
    surr = sp == 4 || sp == 9 || sp == 10 || sp == 12 || (14 <= sp <= 17) || sp == 19 || sp == 20 || sp == 23 ||
           (25 <= sp <= 27)
    h = if surr
        fexp(ax + bx / (d + 1f0)) + 4.5f0
    elseif sp == 41
        d < 5f0 ? 0.0994f0 + 4.9767f0 * d : fexp(ax + bx / (d + 1f0)) + 4.5f0
    else
        fexp(ax + bx / (d + 1f0)) + 4.5f0
    end
    (surr || sp == 41) && (!lhtdrg || iabflg1) && (h = ws_htdbh_height(ifor, sp, d))
    if iabflg1 && r5si > 0f0
        sc = r5si <= 45f0 ? 5f0 : r5si <= 55f0 ? 4f0 : r5si <= 70f0 ? 3f0 : r5si <= 85f0 ? 2f0 : r5si <= 100f0 ? 1f0 : 0f0
        if d > 3f0
            r5sp = (1 <= sp <= 3) || (5 <= sp <= 8) || sp == 11 || sp == 18 || sp == 22 || sp == 24 || sp == 42 ||
                   (dead && sp == 4)
            if r5sp
                sq = sqrt(d)
                h = (WS_R5_A[ifor] + WS_R5_B[ifor] * sq) + (WS_R5_C[ifor] * sq) * sqrt(6f0 - sc)
            end
        end
        sp == 5 && (h = h * 0.76f0)
    end
    return h < 4.5f0 ? 4.5f0 : h
end
