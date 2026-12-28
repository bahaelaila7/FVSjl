# =============================================================================
# nvel_r1tap.jl — R1TAP (volume/NVEL/r1tap.f) and PROFILE's (profile.f) handling of the Region-1 numbers 100JB2W<fia>. Lodgepole pine
# (108) has Byrne's stem profile by national forest; the other five species have total and merch cubic equations (Chojnacky and Cutler)
# and take their logs, and so their board feet, from the lodgepole profile. Stock FVS stops at the first tree with one of these numbers;
# FVSjl gives what the two guards of docs/patches/livecrash_nvel_jb2_dib_unset.patch give (docs/FVS_SOURCE_BUGS.md):
#   profile.f:1376-1403  DIB is 0 where R1TAP returns only a volume;
#   r1tap.f:252-254      a negative squared diameter is 1E-10, as the routine sets its other two (:205-213).
# =============================================================================

# Inside-bark rows of the DATA statements, by INF(forest) (r1tap.f:82-128). REAL constants held in REAL*8 arrays.
const _R1LP_B3 = Float64.((87.581032f0, 107.321047f0, 151.829574f0, 94.950201f0, 126.84759f0, 114.481775f0, 136.118702f0, 65.952319f0, 35.653746f0, 122.918998f0))
const _R1LP_B4 = Float64.((-1.796996f0, -1.521593f0, -1.728852f0, -2.173816f0, -1.409475f0, -1.395119f0, -1.63385f0, -2.143552f0, -1.752816f0, -1.596440f0))
const _R1LP_A1 = Float64.((0.070748f0, 0.060751f0, 0.057501f0, 0.069205f0, 0.061861f0, 0.061968f0, 0.062308f0, 0.067756f0, 0.096783f0, 0.060819f0))
const _R1LP_A2 = Float64.((0.739554f0, 0.760857f0, 0.761893f0, 0.784304f0, 0.755763f0, 0.760022f0, 0.766816f0, 0.748691f0, 0.770176f0, 0.753617f0))
const _R1LP_F1 = Float64.((-2.585776f0, -2.983474f0, -2.556167f0, -3.499448f0, -2.291195f0, -2.348082f0, -2.522793f0, -3.663878f0, -1.648043f0, -2.751331f0))
const _R1LP_F2 = Float64.((-55.801456f0, -21.001845f0, -70.582552f0, -40.100715f0, -53.651279f0, -55.398448f0, -68.942489f0, -25.991574f0, -140.676896f0, -36.714040f0))
const _R1LP_F3 = Float64.((0.76375f0, 1.068502f0, 0.711984f0, 1.241977f0, 0.644969f0, 0.669119f0, 0.650101f0, 1.494773f0, -0.086302f0, 0.941067f0))
const _R1LP_F4 = Float64.((51.814019f0, 28.238012f0, 67.492926f0, 41.73976f0, 51.495002f0, 52.05634f0, 69.332948f0, 27.351039f0, 122.920199f0, 36.462619f0))
# INF: the coefficient row of forests 2-20; every other forest takes the combined profile, row 10 (r1tap.f:73-79, :159-163)
const _R1TAP_INF = (1, 6, 2, 2, 2, 2, 4, 1, 3, 4, 4, 2, 5, 4, 6, 7, 2, 8, 9)
@inline r1tap_row(forest::Integer) = 2 <= forest <= 20 ? _R1TAP_INF[forest-1] : 10

# (FA0:2), (FB0:2), (FC0:2) of species 119, 070/073, 202, 017, 122 (r1tap.f:132-142; FC is for a merch height, which FVS never gives)
# 100JB2W019 is a valid number (voleqdef.f:207) without a row in R1TAP. It takes the grand fir's, because Region 1's other cubic volume
# routine does the same: r1allen.f:240-251, "ASSUMED SPECIES CORRESPONDENCE", 9 SUBALPINE FIR -> GRAND FIR.
const _R1OTH = Dict(s => (Float64.(a), Float64.(b)) for (s, a, b) in (
    ("119", (0.1592f0, 1.661f0, 1.256f0), (0.620f0, 3.358f0, 3.137f0)), ("073", (0.0964f0, 1.756f0, 1.283f0), (1.133f0, 3.561f0, 3.418f0)),
    ("202", (0.1655f0, 1.703f0, 1.217f0), (0.709f0, 3.475f0, 3.229f0)), ("017", (0.1255f0, 1.662f0, 1.328f0), (0.592f0, 3.595f0, 3.329f0)),
    ("122", (0.1720f0, 1.860f0, 1.089f0), (1.047f0, 3.450f0, 3.290f0))))

# B1, B2 (r1tap.f:174-176)
@inline function _r1lp_b(nf::Int, d::Float32, h::Float32)
    doverh = Float64((d / 12f0) / h)
    return _R1LP_F1[nf] + _R1LP_F2[nf] * doverh, _R1LP_F3[nf] + _R1LP_F4[nf] * doverh
end

"Lodgepole pine: volume as a fraction of a cylinder (MFLAG 0, r1tap.f:180-183)."
function r1tap_cff(nf::Int, d::Float32, h::Float32)::Float32
    b1, b2 = _r1lp_b(nf, d, h); a1 = _R1LP_A1[nf]; a2 = _R1LP_A2[nf]
    return Float32(b2 / 3.0 + b1 / 2.0 - b1 - b2 + (_R1LP_B3[nf] / 3.0) * (a1 * a1 * a1) + (_R1LP_B4[nf] / 3.0) * (a2 * a2 * a2))
end

"Lodgepole pine: height to the inside-bark diameter `top` (MFLAG 1, r1tap.f:205-240)."
function r1tap_ht(nf::Int, d::Float32, h::Float32, top::Float32)::Float32
    b1, b2 = _r1lp_b(nf, d, h); a1 = _R1LP_A1[nf]; a2 = _R1LP_A2[nf]; b3 = _R1LP_B3[nf]; b4 = _R1LP_B4[nf]
    q1 = b1 * (a1 - 1.0) + b2 * (a1 * a1 - 1.0) + b4 * ((a2 - a1) * (a2 - a1))
    q1 <= 0.0 && (q1 = Float64(1f-10))
    q2 = b1 * (a2 - 1.0) + b2 * (a2 * a2 - 1.0)
    q2 <= 0.0 && (q2 = Float64(1f-10))
    j1 = top >= d * sqrt(q1) ? 1.0 : 0.0
    j2 = top >= d * sqrt(q2) ? 1.0 : 0.0
    a = b2 + b3 * j1 + b4 * j2
    b = b1 - 2.0 * a1 * b3 * j1 - 2.0 * a2 * b4 * j2
    r = top / d
    c = -(b1 + b2) + b3 * (a1 * a1) * j1 + b4 * (a2 * a2) * j2 - Float64(r * r)
    disc = b * b - 4.0 * a * c
    return Float32((h / (2.0 * a)) * (-b - dpow(disc, 0.5)))
end

"Lodgepole pine: inside-bark diameter at height `ht` (MFLAG 2, r1tap.f:246-256)."
function r1tap_dib(nf::Int, d::Float32, h::Float32, ht::Float32)::Float32
    b1, b2 = _r1lp_b(nf, d, h); a1 = _R1LP_A1[nf]; a2 = _R1LP_A2[nf]
    x = Float64(ht / h)
    i1 = x <= a1 ? 1.0 : 0.0; i2 = x <= a2 ? 1.0 : 0.0
    q = b1 * (x - 1.0) + b2 * (x * x - 1.0) + _R1LP_B3[nf] * i1 * ((a1 - x) * (a1 - x)) + _R1LP_B4[nf] * i2 * ((a2 - x) * (a2 - x))
    q <= 0.0 && (q = Float64(1f-10))
    return Float32(d * dpow(q, 0.5))
end

"Another species: total cubic, and merch cubic to the inside-bark diameter `top` (r1tap.f:270-296)."
function r1tap_other(sp::AbstractString, d::Float32, h::Float32, top::Float32)
    fa, fb = _R1OTH[sp == "070" ? "073" : sp == "019" ? "017" : sp]
    tot = Float32(Float64(0.01f0) * fa[1] * dpow(Float64(d), fa[2]) * dpow(Float64(h), fa[3]))
    top < d || return tot, 0f0
    return tot, Float32((1.0 - (fb[1] * dpow(Float64(top), fb[2]) / dpow(Float64(d), fb[3]))) * tot)
end

"""
    nvel_jb2_vol(eq, reg, forest, d, h; board, mtopp, stump, log_bf, log_ft3, intl) -> (VOL1, VOL2, VOL4, HT1PRD)

PROFILE (volume/NVEL/profile.f) for a 100JB2W<fia> number: one NATCRS call, with the board feet when `board`. Region 1's log rules for these
numbers are 20-ft logs of 10 ft or more (mrules.f). `reg` differs from 1 only when the forest is set after the card.
"""
function nvel_jb2_vol(eq::AbstractString, reg::Int, forest::Int, d::Float32, h::Float32; board::Bool, mtopp::Float32, stump::Float32,
                      log_bf = nothing, log_ft3 = nothing, intl = nothing)
    (d < 1f0 || h < 5f0) && return (0f0, 0f0, 0f0, 0f0)
    sp = String(SubString(eq, 8, 10)); lp = sp == "108"; nf = r1tap_row(forest)
    if reg == 1                                                      # mrules.f, REGN 1, the ELSE branch
        cor = 'Y'; opt = 12; maxl = 20f0; minl = 10f0; merl = 10f0
        mtopp <= 0f0 && (mtopp = 5.6f0); stump <= 0f0 && (stump = 1f0)
    else
        cor, opt = _west_logrule(reg); maxl = _NVB_R3_MAXLEN; minl = _cr_merch_minlen(reg); merl = _cr_merch_merchl(reg)
        mtopp <= 0f0 && (mtopp = reg == 6 ? 2f0 : 6f0); reg != 6 && stump <= 0f0 && (stump = 1f0)
    end
    trim = _NVB_R3_TRIM; evod = _NVB_R3_EVOD
    tot, mer = lp ? (0f0, 0f0) : r1tap_other(sp, d, h, mtopp)
    lp && (tot = 0.005454154f0 * r1tap_cff(nf, d, h) * d * d * h)    # TCUBIC, profile.f:931-934
    x = tot * 10f0; v1 = Float32(round(Int, x, RoundNearestTiesAway)) * 1f-1
    v1 = max(v1, 0f0)                                                # volinit.f VOL(1) < 0
    lmerch = max(r1tap_ht(nf, d, h, mtopp) - stump, 0f0)             # MERLEN, profile.f:1008-1010, :1052
    ht1 = lmerch + stump
    (lmerch < merl || _nvel_over20logs(lmerch, maxl, trim)) && return (v1, 0f0, 0f0, ht1)
    numseg = _nvb_numlog(opt, evod, lmerch, maxl, minl, trim)
    loglen, numseg = _nvb_segmnt(opt, evod, lmerch, maxl, minl, trim, numseg)
    dibat(z) = _nvel_taper_cap(r1tap_dib(nf, d, h, z), d)
    dia = zeros(Float32, 21)                                         # GETDIB: LOGDIA(.,1)
    stump > 4.5f0 || (dia[1] = _fw2_dclass(dibat(4.5f0)))
    ht2 = stump
    for i in 1:numseg
        ht2 = ht2 + trim + loglen[i]
        x = dibat(ht2)
        dia[i+1] = _fw2_dclass(i == numseg ? max(x, mtopp) : x)
    end
    v2 = 0f0; v4 = 0f0; v10 = Ref(0f0); cubv = 0f0
    for i in 1:numseg
        logv = 0.00272708f0 * (dia[i] * dia[i] + dia[i+1] * dia[i+1]) * loglen[i]
        cubv = cubv + logv                                           # VOLRATIO's CUBV (profile.f:1320-1327)
        l4 = _anint10(logv); v4 = v4 + l4
        log_ft3 === nothing || push!(log_ft3, (dia[i+1], l4))
        board || continue
        s = _scrib(dia[i+1], loglen[i], cor); l1 = cor == 'Y' ? s * 10f0 : _nint(s)
        v2 = v2 + l1; intl_add!(v10, dia[i+1], loglen[i])
        log_bf === nothing || push!(log_bf, (dia[i+1], l1))
    end
    if !lp                                                           # profile.f:547-556, :642-651: the ratio of the two cubics; VOL(4) unrounded
        board && numseg > 0 && (v2 = mer * (v2 / cubv); v10[] = mer * (v10[] / cubv))
        v4 = mer
    end
    intl === nothing || (intl[] += max(v10[], 0f0))
    return (v1, max(v2, 0f0), max(v4, 0f0), ht1)
end
