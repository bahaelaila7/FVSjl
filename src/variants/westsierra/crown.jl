# =============================================================================
# crown.jl (westsierra) — WS crown ratio (ws/crown.f + ws/ccfcal.f). Chunk 5.
#
# Rank-based Weibull crown ratio, SAME framework as SO/EC/WC/PN (crown_ratio_update! mirrors so_crown), with
# WS-specific coefficients and — the key MEASURE catch — a SPECIES-GROUPED SCALE (ws/crown.f:364-371):
#   CASE(9:10,12,14:17,19:20,25:27) SCALE = 1.5 − RELSDI
#   CASE(1:8,11,13,18,22:24,28:40,42:43) SCALE = 1 − 0.00333·(RELDEN−50)   ← MAIN group (SP/DF/WF/RF …)
#   CASE(41) SCALE = 1 − 0.00167·(RELDEN−100)
# (NOT SO's single 1−0.00167·(RELDEN−100).) B floor 3, C floor 2; rank X=ISORT/ITRN·SCALE clamp[.05,.95];
# CRNEW=(A+B·(−ln(1−X))^(1/C))·10; ±1%/yr change limit; CRMAX cap; NORMHT topkill. GB(21) = CL=−0.59373+
# 0.67703·HF form; GS/RW(4,23) = logistic on ln(HDR)/PRD/(D/QMDPLT). DBH<1"@LSTART → ws/dubscr.f (ws_dubscr,
# below). RELDEN = stand CCF via ws_tree_ccf (ws/ccfcal.f).
# MEASURED vs FVSws_g16 crown per-tree ICR.
# =============================================================================

# ── WS per-species Weibull crown coefficients (ws/crown.f CRCONS DATA, index = ISPC).
const WS_CROWN_WEIBA = Float32[
  0,0,0,0,0, 2.0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0]
const WS_CROWN_WEIBB0 = Float32[
  0.32957,0.39996,0.17606,0.32957,0.155, -1.2458,0.16601,0.20199,-0.13121,-0.13121,
  0.32957,0.16267,0.17606,0.16267,0.16267, 0.16267,0.16267,0.20199,0.16267,0.16267,
  0,0.39996,0.32957,0.32957,0.16267, 0.16267,0.16267,-0.14217,-0.14217,-0.14217,
  -0.14217,-0.14217,-0.14217,-0.14217,-0.14217, -0.14217,-0.14217,-0.14217,-0.14217,-0.14217,
  -0.23830,-0.098,-0.14217]
const WS_CROWN_WEIBB1 = Float32[
  1.03916,1.03150,1.07984,1.03916,1.08747, 0.94476,1.08150,1.07198,1.15976,1.15976,
  1.03916,1.07340,1.07984,1.07340,1.07340, 1.07340,1.07340,1.07198,1.07340,1.07340,
  0,1.03150,1.03916,1.03916,1.07340, 1.07340,1.07340,1.15448,1.15448,1.15448,
  1.15448,1.15448,1.15448,1.15448,1.15448, 1.15448,1.15448,1.15448,1.15448,1.15448,
  1.18016,1.11809,1.15448]
const WS_CROWN_WEIBC0 = Float32[
  -0.83314,-0.98287,-0.89140,-0.83314,0.85877, -10.54490,0.91420,0.75409,2.59824,2.59824,
  -0.83314,3.28850,-0.89140,3.28850,3.28850, 3.28850,3.28850,0.75409,3.28850,3.28850,
  0,-0.98287,-0.83314,-0.83314,3.28850, 3.28850,3.28850,0.59185,0.59185,0.59185,
  0.59185,0.59185,0.59185,0.59185,0.59185, 0.59185,0.59185,0.59185,0.59185,0.59185,
  3.04,4.05181,0.59185]
const WS_CROWN_WEIBC1 = Float32[
  0.91493,0.88449,0.76518,0.91493,0.40125, 2.45822,0.45768,0.52191,0,0,
  0.91493,0,0.76518,0,0, 0,0,0.52191,0,0,
  0,0.88449,0.91493,0.91493,0, 0,0,0.37245,0.37245,0.37245,
  0.37245,0.37245,0.37245,0.37245,0.37245, 0.37245,0.37245,0.37245,0.37245,0.37245,
  0,0,0.37245]
const WS_CROWN_C0 = Float32[
  7.12189,5.91609,6.86237,7.12189,6.32336, 7.33055,6.14578,6.15172,4.89032,4.89032,
  7.12189,6.48494,6.86237,6.48494,6.48494, 6.48494,6.48494,6.15172,6.48494,6.48494,
  0,5.91609,7.12189,7.12189,6.48494, 6.48494,6.48494,4.00579,4.00579,4.00579,
  4.00579,4.00579,4.00579,4.00579,4.00579, 4.00579,4.00579,4.00579,4.00579,4.00579,
  4.62512,6.35669,4.00579]
const WS_CROWN_C1 = Float32[
  -0.02817,-0.00943,-0.03278,-0.02817,-0.02987, -0.01539,-0.02781,-0.01994,-0.01884,-0.01884,
  -0.02817,-0.02325,-0.03278,-0.02325,-0.02325, -0.02325,-0.02325,-0.01994,-0.02325,-0.02325,
  0,-0.00943,-0.02817,-0.02817,-0.02325, -0.02325,-0.02325,-0.00522,-0.00522,-0.00522,
  -0.00522,-0.00522,-0.00522,-0.00522,-0.00522, -0.00522,-0.00522,-0.00522,-0.00522,-0.00522,
  -0.01604,-0.00846,-0.00522]

# ws/ccfcal.f DATA — per-species tree-CCF (crown-width² form for the WS-native species).
const WS_CCF_RD1 = Float32[
  6.74,6.81,5.82,5.82,7.11, 3.10,6.71,5.13,0,0, 6.74,0,5.82,0,0, 0,0,5.13,0,0,
  0,6.81,5.82,6.74,0, 0,0,10,10,10, 10,10,10,10,10, 10,10,10,10,10, 0,7.07,10]
const WS_CCF_RD2 = Float32[
  0.623,0.732,0.591,0.591,0.470, 0.839,0.421,0.658,0,0, 0.623,0,0.591,0,0, 0,0,0.658,0,0,
  0,0.732,0.591,0.623,0, 0,0,1.200,1.200,1.200, 1.200,1.200,1.200,1.050,1.050,
  1.050,1.050,1.050,1.050,1.200, 0,0.551,1.200]
const WS_CCF_RDA = Float32[
  0.007244,0.017299,0.015248,0.011109,0.008915, 0.007875,0.011402,0.007813,0,0,
  0.007244,0,0.015248,0,0, 0,0,0.007813,0,0, 0,0.017299,0.011109,0.007244,0,
  0,0,0.009187,0.009187,0.009187, 0.009187,0.009187,0.009187,0.011109,0.011109,
  0.011109,0.011109,0.011109,0.011109,0.009187, 0,0.009884,0.009187]
const WS_CCF_RDB = Float32[
  1.8182,1.5571,1.7333,1.7250,1.7800, 1.7360,1.7560,1.7780,0,0, 1.8182,0,1.7333,0,0, 0,0,1.7780,0,0,
  0,1.5571,1.7250,1.8182,0, 0,0,1.7600,1.7600,1.7600, 1.7600,1.7600,1.7600,1.7250,1.7250,
  1.7250,1.7250,1.7250,1.7250,1.7600, 0,1.6667,1.7600]

# CA-variant surrogate species: R5CRWD crown width (ws_r5crwd) for their CCF / crown SCALE.
const WS_CROWN_CA_SURR = Set{Int}([9,10,12,14,15,16,17,19,20,25,26,27])

# ws/ccfcal.f MODE=1 CCFT (per tree, before ×P). WS-native species use crown-width²; GB(21)/MC(41) specials.
@inline function ws_tree_ccf(sp::Integer, d::Real, h::Real)::Float32
    (sp < 1 || sp > 43) && return 0f0
    D = Float32(d)
    if sp == 41                                            # MC (SO surrogate)
        D < 1f0 && return D * (0.0204f0 + 0.0246f0 + 0.0074f0)
        return 0.0204f0 + 0.0246f0 * D + 0.0074f0 * fpow(D, 2.0f0)       # ws/ccfcal.f:225 D**2.0 = powf
    elseif sp == 21                                        # GB (UT surrogate)
        D >= 10f0 && return 0.01925f0 + 0.01676f0 * D + 0.00365f0 * D * D
        D > 0.1f0 && return 0.009187f0 * fpow(D, 1.7600f0)
        return 0.001f0
    elseif sp in WS_CROWN_CA_SURR                          # ws/ccfcal.f CASE(9,10,12,14:17,19,20,25:27)
        cw = ws_r5crwd(Int(sp), D, Float32(h))             # R5CRWD crown width (was a 0.001 stub ⇒ CCF low)
        return cw * cw * 0.001803f0
    end
    # CASE DEFAULT (WS-native, incl SP/DF/WF/RF): crown-width² (RD1+D·RD2)² · 0.001803
    D >= 1f0 && return fpow(WS_CCF_RD1[sp] + D * WS_CCF_RD2[sp], 2.0f0) * 0.001803f0   # ws/ccfcal.f:243 (..)**2.0 = powf
    D > 0.1f0 && return WS_CCF_RDA[sp] * fpow(D, WS_CCF_RDB[sp])
    return 0.001f0
end

# ws/ccfcal.f:252 `IF(P .GT. 0.)CCFT = CCFT * P` — WS alone guards the PROB scaling, so a record still in the tree
# list with PROB=0 (a tripled copy mortality emptied) adds its UNSCALED per-tree CCF to DENSE's RELDEN and PCCF.
@inline ws_ccft(sp::Integer, d::Real, h::Real, p::Real)::Float32 =
    p > 0 ? ws_tree_ccf(sp, d, h) * Float32(p) : ws_tree_ccf(sp, d, h)

# ws/crown.f — rank-based Weibull crown ratio. sdiac = SDIAC (stand SDI); RELDEN = stand CCF.
# ws/dubscr.f DATA (43 species each) — generated from the Fortran source, not hand-transcribed.
const WS_DUB_BCR0 = Float32[-1.669490, -0.426688, -0.426688, -0.426688, -0.426688, -0.426688, -0.426688, -1.669490, 6.489813, 6.489813, -1.669490, 6.489813, -0.426688, 6.489813, 6.489813, 6.489813, 6.489813, -1.669490, 6.489813, 6.489813, 6.489813, -0.426688, -0.426688, -1.669490, 6.489813, 6.489813, 6.489813, -1.669490, -1.669490, -1.669490, -1.669490, -1.669490, -1.669490, -2.19723, -2.19723, -2.19723, -2.19723, -2.19723, -2.19723, -1.669490, 5.0, -1.669490, -1.669490]
const WS_DUB_BCR1 = Float32[-0.209765, -0.093105, -0.093105, -0.093105, -0.093105, -0.093105, -0.093105, -0.209765, 0.0, 0.0, -0.209765, 0.0, -0.093105, 0.0, 0.0, 0.0, 0.0, -0.209765, 0.0, 0.0, 0.0, -0.093105, -0.093105, -0.209765, 0.0, 0.0, 0.0, -0.209765, -0.209765, -0.209765, -0.209765, -0.209765, -0.209765, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -0.209765, 0.0, -0.209765, -0.209765]
const WS_DUB_BCR2 = Float32[0.0, 0.022409, 0.022409, 0.022409, 0.022409, 0.022409, 0.022409, 0.0, -0.029815, -0.029815, 0.0, -0.029815, 0.022409, -0.029815, -0.029815, -0.029815, -0.029815, 0.0, -0.029815, -0.029815, -0.029815, 0.022409, 0.022409, 0.0, -0.029815, -0.029815, -0.029815, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const WS_DUB_BCR3 = Float32[0.003359, 0.002633, 0.002633, 0.002633, 0.002633, 0.002633, 0.002633, 0.003359, -0.009276, -0.009276, 0.003359, -0.009276, 0.002633, -0.009276, -0.009276, -0.009276, -0.009276, 0.003359, -0.009276, -0.009276, -0.009276, 0.002633, 0.002633, 0.003359, -0.009276, -0.009276, -0.009276, 0.003359, 0.003359, 0.003359, 0.003359, 0.003359, 0.003359, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.003359, 0.0, 0.003359, 0.003359]
const WS_DUB_BCR5 = Float32[0.011032, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.011032, 0.0, 0.0, 0.011032, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.011032, 0.0, 0.0, 0.0, 0.0, 0.0, 0.011032, 0.0, 0.0, 0.0, 0.011032, 0.011032, 0.011032, 0.011032, 0.011032, 0.011032, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.011032, 0.0, 0.011032, 0.011032]
const WS_DUB_BCR6 = Float32[0.0, -0.045532, -0.045532, -0.045532, -0.045532, -0.045532, -0.045532, 0.0, 0.0, 0.0, 0.0, 0.0, -0.045532, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -0.045532, -0.045532, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const WS_DUB_BCR8 = Float32[0.017727, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.017727, 0.0, 0.0, 0.017727, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.017727, 0.0, 0.0, 0.0, 0.0, 0.0, 0.017727, 0.0, 0.0, 0.0, 0.017727, 0.017727, 0.017727, 0.017727, 0.017727, 0.017727, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.017727, 0.0, 0.017727, 0.017727]
const WS_DUB_BCR9 = Float32[-0.000053, 0.000022, 0.000022, 0.000022, 0.000022, 0.000022, 0.000022, -0.000053, 0.0, 0.0, -0.000053, 0.0, 0.000022, 0.0, 0.0, 0.0, 0.0, -0.000053, 0.0, 0.0, 0.0, 0.000022, 0.000022, -0.000053, 0.0, 0.0, 0.0, -0.000053, -0.000053, -0.000053, -0.000053, -0.000053, -0.000053, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -0.000053, 0.0, -0.000053, -0.000053]
const WS_DUB_BCR10 = Float32[0.014098, -0.013115, -0.013115, -0.013115, -0.013115, -0.013115, -0.013115, 0.014098, 0.0, 0.0, 0.014098, 0.0, -0.013115, 0.0, 0.0, 0.0, 0.0, 0.014098, 0.0, 0.0, 0.0, -0.013115, -0.013115, 0.014098, 0.0, 0.0, 0.0, 0.014098, 0.014098, 0.014098, 0.014098, 0.014098, 0.014098, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.014098, 0.0, 0.014098, 0.014098]
const WS_DUB_CRSD = Float32[0.5, 0.6957, 0.6957, 0.15, 0.9310, 0.6957, 0.6957, 0.4942, 2.0426, 2.0426, 0.5, 2.0426, 0.6957, 2.0426, 2.0426, 2.0426, 2.0426, 0.4942, 2.0426, 2.0426, 2.0426, 0.6957, 0.15, 0.5, 2.0426, 2.0426, 2.0426, 0.6124, 0.6124, 0.6124, 0.6124, 0.6124, 0.6124, 0.2, 0.2, 0.2, 0.2, 0.2, 0.2, 0.6124, 0.5, 0.5, 0.6124]

# ws/crown.f:301-313 QMDPLT: point QMD from PTBAA/PTPA (shared point_qmdplt; PTBAA per crown_ptbaa — at LSTART the
# CRATET dead-inclusive current-DBH PTBAL).
_ws_qmdplt(s::StandState, dens, pt::Int; lstart::Bool = false)::Float32 = point_qmdplt(crown_ptbaa(s; lstart = lstart), dens, pt)

"""
    ws_dubscr(rng, sp, d, h, prd, qmdplt, ba, tpccf, avh, rmai) -> CR fraction

ws/dubscr.f — crown for a DBH<1" live seedling or a cycle-0 dead record with a missing crown. GS/RW (4,23) take
the logistic HDR/PRD/QMDPLT form, all others the BCR regression; then ONE rejection-bounded BACHLO(0,CRSD) draw
(|FCR|≤SD) and the species-grouped transform. Replaces a fixed-10 stub that consumed no draw, which shifted every
later DGSCOR draw on any WS stand with a missing crown (WRD fixture S248112: FRM off by 3 draws, BA −18 by 2000).
"""
function ws_dubscr(rng, sp::Integer, d::Float32, h::Float32, prd::Float32, qmdplt::Float32,
                   ba::Float32, tpccf::Float32, avh::Float32, rmai::Float32, st = nothing)::Float32
    local cr::Float32
    if sp == 4 || sp == 23
        hdr = (h * 12f0) / d
        cr = -1.021064f0 + 0.309296f0 * flog(hdr) + 0.869720f0 * prd - 0.116274f0 * (d / qmdplt)
    else
        cr = WS_DUB_BCR0[sp] + WS_DUB_BCR1[sp] * d + WS_DUB_BCR2[sp] * h + WS_DUB_BCR3[sp] * ba +
             WS_DUB_BCR5[sp] * tpccf + WS_DUB_BCR6[sp] * (avh / h) + WS_DUB_BCR8[sp] * avh +
             WS_DUB_BCR9[sp] * (ba * tpccf) + WS_DUB_BCR10[sp] * rmai
    end
    cr0 = cr; sd = WS_DUB_CRSD[sp]; fcr = 0f0
    while true; fcr = bachlo(rng, 0f0, sd); abs(fcr) > sd && continue; break; end
    if sp == 4 || sp == 23
        cr = 1f0 / (1f0 + fexp(cr + fcr))
    elseif sp in (9, 10, 12, 14, 15, 16, 17, 19, 20, 25, 26, 27)
        cr = cr + fcr
        cr = ((cr - 1f0) * 10f0 + 1f0) / 100f0
    elseif sp == 41
        cr = ((cr - 1f0) * 10f0 + 1f0) / 100f0
    else
        abs(cr + fcr) >= 86f0 && (cr = 86f0)
        cr = 1f0 / (1f0 + fexp(cr + fcr))
    end
    cr > 0.95f0 && (cr = 0.95f0); cr < 0.05f0 && (cr = 0.05f0)
    st === nothing || dbg_dubscr!(st, sp, Float32(d), Float32(h), Float32(ba), cr0, fcr, cr; tpccf = Float32(tpccf), avh = Float32(avh), rmai = Float32(rmai), prd = Float32(prd), qmd = Float32(qmdplt))
    return cr
end

function crown_ratio_update!(s::StandState, ::WestSierra; fint::Float32 = 10.0f0, lstart::Bool = false,
                             crown_sdi::Float32 = 0f0, kwargs...)
    p, t = s.plot, s.trees
    sd = s.coef.species
    relden = p.relative_density; sdiac = crown_sdi
    dens = s.density
    prdf = ws_point_prd_fn(s)                                     # ZRD/XMAXPT per point (ws/crown.f:160,321)
    n = t.n
    if n == 0
        # crown.f:174 IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74 — a stand with only dead inventory records still
        # dubs their missing crowns (the BACHLO draws are consumed before DGDRIV's); jl returned here, leaving
        # PctCr 0 (WS 7689156010901: dead trees 29/10/53 live) and the RNG stream short by the draws.
        lstart && _ws_dead_crown_dub!(s, p, dens, prdf)
        return s
    end
    # rank trees by projected DBH (ws/crown.f ISORT via RDPSRT on D+DG/BARK), descending → ISORT[i] ∈ 1..n
    # crown.f ISORT: whole-stand descending-DBH rank on the CURRENT DBH (grown at cycling,
    # as-read at LSTART) — shared crown_isort, see crown_init.jl.
    isort = crown_isort(s; lstart = lstart)
    # crown.f DO 70 ISPC … I=IND1(I3): SPECIES-MAJOR — the DUBSCR/RANN draws follow this order, not storage.
    # ws/crown.f CRNMULT block (a scheduled activity) overwrites CRNMLT/DLOW/DHI per species.
    cur_year = current_cycle_year(s)
    # ws/crown.f DO 60 walks every record in ISCT (ITRN), PROB=0 ones included (no PROB test) — they get a crown too.
    @inbounds for i in species_major_order(s)
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        (sp < 1 || sp > 43) && continue
        (lstart && t.crown_pct[i] > 0) && continue         # crown present → bypass
        dbg_any(s) && dbg_crow!(s, i)
        icr = Int(t.crown_pct[i])
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        inband = cdlow <= d <= cdhi                       # `.GE. DLOW .AND. .LE. DHI`
        # RELSDI (per-species SDImax = sp_sdi_def, chunk 2b)
        relsdi = p.sp_sdi_def[sp] > 0f0 ? sdiac / p.sp_sdi_def[sp] : 1f0
        relsdi > 1.5f0 && (relsdi = 1.5f0)
        acrnew = WS_CROWN_C0[sp] + WS_CROWN_C1[sp] * relsdi * 100f0
        A = WS_CROWN_WEIBA[sp]
        B = WS_CROWN_WEIBB0[sp] + WS_CROWN_WEIBB1[sp] * acrnew; B < 3f0 && (B = 3f0)
        C = WS_CROWN_WEIBC0[sp] + WS_CROWN_WEIBC1[sp] * acrnew; C < 2f0 && (C = 2f0)

        if d < 1f0 && lstart                               # ws/crown.f:327 → DUBSCR (ws_dubscr) / GB CL
            icr != 0 && continue
            if sp == 21
                hf = h + t.ht_growth[i]
                cl = -0.59373f0 + 0.67703f0 * hf
                cl < 1f0 && (cl = 1f0); cl > hf && (cl = hf)
                icri = trunc(Int, (cl / hf) * 100f0 + 0.5f0)
                dbg_any(s) && dbg_crown_hf!(s, i, hf, cl, 0f0)
            else                                           # ws/crown.f:469-473 CASE DEFAULT → DUBSCR
                pt_i = Int(t.plot_id[i])
                tpccf = (1 <= pt_i <= length(dens.point_ccf)) ? dens.point_ccf[pt_i] : 0f0
                cr = ws_dubscr(s.rng, sp, d, h, prdf(pt_i), _ws_qmdplt(s, dens, pt_i; lstart = true),
                               p.basal_area, tpccf, p.avg_height, p.mai_adj, s)
                dbg_any(s) && dbg_crown_dub!(s, i, cr)
                icri = trunc(Int, cr * 100f0 + 0.5f0)
                inband && (icri = trunc(Int, Float32(icri) * cmult))   # DUBSCR band scaling
            end
            icri > 95 && (icri = 95); (cmult == 1f0 && icri < 10) && (icri = 10); icri < 1 && (icri = 1)
            t.crown_pct[i] = Int32(icri); continue
        end

        if sp == 21                                        # GB — CL form
            hf = h + t.ht_growth[i]
            cl = -0.59373f0 + 0.67703f0 * hf
            cl < 1f0 && (cl = 1f0); cl > hf && (cl = hf)
            crnew = (cl / hf) * 100f0
            dbg_any(s) && dbg_crown_hf!(s, i, hf, cl, crnew)
        elseif sp == 4 || sp == 23                         # GS/RW — logistic (PRD/QMDPLT/HDR)
            pt_i = Int(t.plot_id[i])
            # ws/crown.f:283-293 PTBAA/PTPA; at LSTART PTBAA is PTBAL's of CRATET, the measured diameters of live and dead records.
            # MEASURED FVSws_up, a GS and an RW with blank crowns on a list with dead records: QMDPLT 8.906 (jl 8.379).
            qmdplt = _ws_qmdplt(s, dens, pt_i; lstart = lstart)
            prd = prdf(pt_i)
            hdr = (h * 12f0) / d
            x = -1.021064f0 + 0.309296f0 * flog(hdr) + 0.869720f0 * prd - 0.116274f0 * (d / qmdplt)
            x = 1f0 / (1f0 + fexp(x))
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crnew = x * 100f0
            dbg_any(s) && dbg_crown_rw!(s, i, prd, qmdplt)
        else                                               # CASE DEFAULT — rank-Weibull w/ grouped SCALE
            scale = if sp in WS_CROWN_CA_SURR
                1.5f0 - relsdi
            elseif sp == 41
                1f0 - 0.00167f0 * (relden - 100f0)
            else                                           # MAIN group: SP/DF/WF/RF …
                1f0 - 0.00333f0 * (relden - 50f0)
            end
            scale > 1f0 && (scale = 1f0); scale < 0.30f0 && (scale = 0.30f0)
            x = d > 0f0 ? (Float32(isort[i]) / Float32(n)) * scale : rann!(s.rng) * scale
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crn = A + B * fpow(-flog(1f0 - x), 1f0 / C)
            dbg_any(s) && dbg_crown_x!(s, i, x, crn, icr, lstart)
            crnew = crn * 10f0
        end

        dbg_any(s) && dbg_crown_tree!(s, i, crnew, icr, cmult, inband, lstart, fint)
        if !(lstart || icr == 0)                           # crown CHANGE, ±1%/yr limit
            chg = crnew - Float32(icr); pdifpy = chg / Float32(icr) / fint
            pdifpy > 0.01f0 && (chg = Float32(icr) * 0.01f0 * fint)
            pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint)
            crnew = Float32(icr) + (inband ? chg * cmult : chg)   # stmt 41
        end
        icri = trunc(Int, crnew + 0.5f0)
        ((lstart || icr == 0) && inband) && (icri = trunc(Int, Float32(icri) * cmult))   # 9052
        if !(lstart || icr == 0)                           # CRMAX crown-length cap
            htg = t.ht_growth[i]; crln = h * Float32(icr) / 100f0
            crmax = (crln + htg) / (h + htg) * 100f0
            (cmult == 1f0 && icri < 10) && (icri = trunc(Int, crmax + 0.5f0))
            Float32(icri) > crmax && (icri = trunc(Int, crmax + 0.5f0))
        end
        lstart && (icri = topkill_icri(t, i, icri))   # crown.f stmt 55 (crown_init.jl)
        icri > 95 && (icri = 95); (cmult == 1f0 && icri < 10) && (icri = 10); icri < 1 && (icri = 1)
        t.crown_pct[i] = Int32(icri)
    end
    lstart && _ws_dead_crown_dub!(s, p, dens, prdf)
    return s
end

# ws/crown.f:500-560 DO 79 — cycle-0 dead-record crown dub (point PRD/QMDPLT; TPCCF = PCCF(ITRE(I))).
function _ws_dead_crown_dub!(s::StandState, p, dens, prdf)
    t = s.trees
    dub_dead_crowns!(s) do i
        # ws/crown.f:535-541 CASE(21) GB: CL=−0.59373+0.67703·H (H, not HF), no DUBSCR draw (FIA WS 177191361020004:
        # dead GB H 41 ⇒ ICR 66 live; jl sent it to DUBSCR ⇒ 10, and its BACHLO draw shifted the next dead dub).
        if Int(t.species[i]) == 21
            h = t.height[i]
            cl = -0.59373f0 + 0.67703f0 * h
            cl < 1f0 && (cl = 1f0); cl > h && (cl = h)
            (k = trunc(Int, (cl / h) * 100f0 + 0.5f0); dbg_any(s) && dbg_crown_hdead!(s, i, cl, k); return k)
        end
        pt = Int(t.plot_id[i])
        tpccf = (1 <= pt <= length(dens.point_ccf)) ? dens.point_ccf[pt] : 0f0
        icri_round(ws_dubscr(s.rng, Int(t.species[i]), t.dbh[i], t.height[i], prdf(pt), _ws_qmdplt(s, dens, pt; lstart = true),
                  p.basal_area, tpccf, p.avg_height, p.mai_adj, s))
    end
    return s
end

# ---------------------------------------------------------------------------
# WS FFE crown-biomass species map (ws/fmcrow.f:108 DATA ISPMAP) — the Jenkins/FMCROWE
# crown-biomass group per species. ws/fmcrow.f:165 routes CASE(36,39,41)=AS/DG/MC → FMCROWE
# (eastern Jenkins TOTABV), all others → FMCROWW (western crown-width, shared cr_crownw). WS FFE chunk-0.
# ---------------------------------------------------------------------------
const WS_ISPMAP = Int[
  15, 3, 4, 19, 20, 15, 4, 13, 11, 14,
  15, 12, 4, 11, 11, 11, 11, 13, 11, 11,
   9, 3, 19, 24, 16, 16, 16, 17, 17, 21,
  21, 21, 17, 17, 17, 41, 17, 10, 56, 5,
  41, 11, 21]
@inline ws_uses_fmcrowe(sp::Integer) = (sp == 36 || sp == 39 || sp == 41)
