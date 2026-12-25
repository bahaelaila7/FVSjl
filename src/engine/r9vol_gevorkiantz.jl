# =============================================================================
# r9vol_gevorkiantz.jl — the R9 Gevorkiantz volume model ('90xDVEE', NVEL r9vol.f R9VOL)
#
# Ported from volume/NVEL/{r9vol.f R9VOL, r9init.f R9_MHTS + R9INIT, voleqdef.f R9_EQN, dvest.f DVEST}.
#
# FVS selects it in CS/LS/NE when VOLUME field 7 (METHC) or BFVOLUME field 7 (METHB) is 5
# (cs/ls/ne sitset.f build VEQNNC = '900DVEE', VEQNNB = '90tDVEE' with the board-table digit t
# per variant/forest; R9_EQN maps the FIA code to the volume species VOLEQ(8:10)). The caller
# (compute_volumes_ne!) reproduces fvsvol.f NATCRS around it: BFPFLG, the separate board call
# and the HT2TD merch-height stores.
#
# Float semantics follow the -O0 strict oracle: REAL arithmetic left-to-right, integer powers
# expanded to products (x**3 = x*x*x, x**4 = x²·x²), constant prefixes folded in REAL, R9VOL's
# sawtimber term1..3 REAL*8 (r9vol.f:23), libm expf/powf via fmath.
# =============================================================================

# R9INIT height coefficients B(1..6) per (volume species VOLEQ(8:10), region∈{"LS","CS","NE"}) — r9init.f
# SPEC_LIST × {LS,CS,NE}_B1..B6 (149 species × 3 regions).
const _DVEE_HTCOEF = let
    path = joinpath(@__DIR__, "..", "..", "data", "centralstates", "dvee_r9_height_coef.csv")
    d = Dict{Tuple{Int,String},NTuple{6,Float32}}()
    for (k, line) in enumerate(eachline(path))
        k == 1 && continue
        f = split(strip(line), ',')
        (isempty(f[1]) || length(f) < 8) && continue
        g(i) = parse(Float32, f[i])
        d[(parse(Int, f[1]), String(f[2]))] = (g(3), g(4), g(5), g(6), g(7), g(8))
    end
    d
end

# R9_EQN '900DVEE' species tables per variant: (xxFIA ascending, xxSP) — voleqdef.f DATA LSFIA/LSSP, CSFIA/CSSP,
# NEFIA/NESP, extracted verbatim to data/centralstates/dvee_r9_species_map.csv.
const _DVEE_SPMAP = let
    path = joinpath(@__DIR__, "..", "..", "data", "centralstates", "dvee_r9_species_map.csv")
    d = Dict{String,Tuple{Vector{Int},Vector{Int}}}()
    for line in eachline(path)
        (startswith(line, "#") || startswith(line, "variant")) && continue
        f = split(strip(line), ',')
        length(f) == 3 || continue
        fs, ss = get!(() -> (Int[], Int[]), d, String(f[1]))
        push!(fs, parse(Int, f[2])); push!(ss, parse(Int, f[3]))
    end
    d
end

"""
    r9_dvee_volspp(var, fia) -> Int

R9_EQN's DVEE branch (voleqdef.f:2250-2310): the volume species VOLEQ(8:10) for FIA code `fia` in variant
`var` ("LS"/"CS"/"NE"), by the routine's own binary search (`FIRST = HALF` on a low probe). A code not in the
table sets ERRFLAG and falls to the LAST table entry.
"""
function r9_dvee_volspp(var::AbstractString, fia::Int)::Int
    fias, sps = _DVEE_SPMAP[var]
    first = 1; last = length(fias); done = 0
    while done == 0
        half = (last - first + 1) ÷ 2 + first
        if fias[half] == fia
            done = half
        elseif first == last
            done = -1
        elseif fias[half] < fia
            first = half
        else
            last = half - 1
        end
    end
    done < 0 && (done = length(fias))
    return sps[done]
end

"IFORST → R9_MHTS region flag VFLAG (r9init.f:15-28): LS / CS / NE, and its SI default (SIDUM=0 from fvsvol)."
function _dvee_region(iforst::Int)::String
    iforst in (2, 3, 4, 6, 7, 9, 10) && return "LS"
    iforst in (5, 8, 12)             && return "CS"
    return "NE"
end
_dvee_si_default(region::String) = region == "LS" ? 60 : region == "CS" ? 65 : 55

# R9_MHTS's ESTxHT = 4.5+B1·(1−e^(−B2·D))^B3·SI^B4·(1.00001−F)^B5·BA^B6, evaluated left to right (r9init.f:117).
@inline _dvee_estht(b::NTuple{6,Float32}, dbh::Float32, sif::Float32, baf::Float32, factor::Float32) =
    4.5f0 + b[1] * fpow(1.0f0 - fexp(-(b[2] * dbh)), b[3]) * fpow(sif, b[4]) *
            fpow(1.00001f0 - factor, b[5]) * fpow(baf, b[6])

"""
    _r9_mhts(volspp, iforst, dbh, httot, prod01, mtopp) -> (ht1prd, ht2prd)

R9_MHTS (r9init.f:4-150): the sawlog (HT1PRD, to the BFTOPD top) and pulpwood (HT2PRD, to a 4" top) merch
heights in 8⅓-ft logs from total height, scaled by HTTOT/ESTTHT. SI and BA are the region default and 90
(fvsvol passes SIDUM = BADUM = 0). DBHMIN/BFMIND are R9_MHTS's own per-forest/softwood-hardwood specs — not the
FVS merch standards. A volume species without R9INIT coefficients (ERRFLAG=1) or a stem below that DBHMIN gets 0/0.
"""
function _r9_mhts(volspp::Int, iforst::Int, dbh::Float32, httot::Float32, prod01::Bool, mtopp::Float32)
    region = _dvee_region(iforst)
    sif = Float32(_dvee_si_default(region)); baf = 90f0
    if volspp < 300                                       # VOLEQ(8:10) .LT. "300": softwood
        dbhmin = (iforst == 3 || iforst == 5) ? 4f0 : 5f0
        bfmind = 9f0
        mtopp < 0.1f0 && (mtopp = 7.6f0)
    else
        hw = volspp in (746, 741, 743)
        if iforst in (4, 10, 13, 21)
            dbhmin = 5f0; bfmind = 11f0
        elseif iforst == 3
            bfmind = hw ? 11f0 : 9f0; dbhmin = 5f0
        elseif iforst == 5
            bfmind = 9f0; dbhmin = 5f0
        elseif iforst == 7
            bfmind = hw ? 9f0 : 11f0; dbhmin = 5f0
        elseif iforst == 20
            bfmind = volspp == 375 ? 9f0 : 11f0; dbhmin = 8f0
        elseif iforst == 22
            bfmind = volspp == 375 ? 8f0 : 11f0; dbhmin = 5f0
        else
            dbhmin = 6f0; bfmind = 11f0
        end
        mtopp < 0.1f0 && (mtopp = 9.6f0)
    end
    bftopd = mtopp; topd = 4f0
    b = get(_DVEE_HTCOEF, (volspp, region), nothing)
    (dbh < dbhmin || b === nothing) && return (0f0, 0f0)
    esttht = _dvee_estht(b, dbh, sif, baf, 0f0)
    httot <= 0f0 && (httot = esttht)
    factor = min(topd / dbh, 1f0)
    pulbol = _dvee_estht(b, dbh, sif, baf, factor) * (httot / esttht)
    h2 = Float32(unsafe_trunc(Int32, pulbol / 8.333333f0))
    (dbh < bfmind || !prod01) && return (0f0, h2)
    factor = min(bftopd / dbh, 1f0)
    sawbol = _dvee_estht(b, dbh, sif, baf, factor) * (httot / esttht)
    h1 = Float32(unsafe_trunc(Int32, sawbol / 8.333333f0))
    (h1 <= 0f0 && h2 > 1f0) && (h1 = 1f0)
    return (h1, h2)
end

# Board-foot TABLES A–F (r9vol.f:86-305) as (c0, k_VC, k_D, k_H, k_D²H, k_H², k_VC², k_D², k_D²H², k_D²H³, k_D⁴H²);
# the Fortran's `a−(b·x)` is written here as `a+(−b)·x` (bitwise identical in IEEE).
const _DVEE_BF_TABLES = (
    (5.527702f0, -4.22f0, -2.4082f0, 5.4072f0, 0.2114f0, -0.48097f0, -0.00605f0, 0.291865f0, 0.00501f0,
     -0.00039606323f0, 0.0000013109952f0),                                                      # A
    (-0.092685f0, -5.98f0, -2.9715f0, 16.7022f0, 0.2471f0, -0.91751f0, -0.00876f0, 0.351046f0, 0.00451f0,
     -0.00030183475f0, 0.0000019222413f0),                                                      # B
    (12.900801f0, 4.48f0, 1.2218f0, -18.267f0, 0.1993f0, -0.37290f0, 0.02714f0, -0.15071f0, -0.01703f0,
     0.00039033000f0, -0.0000066236f0),                                                         # C
    (-3.592279f0, -2.74f0, -0.6274f0, 1.5333f0, 0.2697f0, 0.10400f0, 0.00009f0, 0.14129f0, -0.01104f0,
     0.00029155f0, -0.00000007493f0),                                                           # D
    (16.775055f0, 4.06f0, 0.8709f0, -18.343f0, 0.1940f0, -0.19833f0, 0.02401f0, -0.13224f0, -0.0163f0,
     0.00037154f0, -0.0000057358f0),                                                            # E
    (14.522237f0, -9.40f0, -0.415f0, 15.639f0, 0.3655f0, 0.00563f0, -0.01959f0, 0.3088f0, -0.00844f0,
     0.00030875f0, 0.0000055105f0))                                                             # F

"R9VOL board table (1=A … 6=F, 0=none) from VOLEQ(1:3) (`eqtab`) or IFORST, first match wins (r9vol.f:91-279)."
function _dvee_bf_table(eqtab::Int, iforst::Int, volspp::Int)::Int
    (eqtab == 901 || iforst in (2, 3, 6, 7, 9, 10, 13)) && return 1
    (eqtab == 902 || iforst in (4, 5, 8, 11, 12, 14, 24)) && return 2
    (eqtab == 903 || iforst == 19) && return 3
    (eqtab == 904 || iforst in (20, 22, 30)) && return 4
    (eqtab == 905 || (iforst == 21 && volspp >= 300)) && return 5
    (eqtab == 906 || (iforst == 21 && volspp < 300)) && return 6
    return 0
end

"The board table's correction factor CF; `cf` (=1.0 on R9VOL entry) is returned unchanged when no branch sets it."
function _dvee_bf_cf(tab::Int, s::Int, iforst::Int, cf::Float32)::Float32
    if tab == 1
        s == 94 && return 0.90f0
        s == 105 && return 0.92f0
        s == 125 && return iforst == 3 ? 0.91f0 : 0.96f0
        s == 129 && return iforst == 3 ? 0.90f0 : 0.96f0
        s == 241 && return 0.80f0
        s == 261 && return 0.95f0
        s == 318 && return 0.98f0
        s == 375 && return 0.93f0
        s == 531 && return 1.15f0
        s == 541 && return 1.03f0
        s == 951 && return 0.97f0
        s == 970 && return 1.05f0
    elseif tab == 2
        s == 400 && return 1.06f0
        s == 602 && return 0.90f0
        s == 621 && return 1.10f0
        s == 694 && return 1.15f0
        s == 731 && return 0.93f0
        s == 742 && return 0.97f0
        s == 824 && return 0.80f0
        s == 830 && return 0.96f0
        s == 832 && return 1.03f0
        (s == 68 && iforst != 4) && return 0.80f0
        (s == 110 && (iforst == 8 || iforst == 5)) && return 0.95f0
        (s == 125 && iforst == 4) && return 0.96f0
        if s == 129
            iforst in (11, 14, 12) && return 0.95f0
            iforst == 4 && return 0.96f0
            return cf
        end
        (s == 241 && iforst == 4) && return 0.80f0
        if s == 802
            iforst == 8 && return 1.08f0
            iforst == 5 && return 0.96f0
            return cf
        end
        s == 806 && return iforst == 5 ? 1.03f0 : 1.10f0
        s == 833 && return iforst == 8 ? 1.11f0 : 1.06f0
        s == 835 && return iforst == 5 ? 0.94f0 : 0.98f0
        if s == 837
            iforst == 8 && return 1.05f0
            iforst == 5 && return 0.96f0
            iforst == 4 && return 0.95f0
        end
    elseif tab == 3
        s == 129 && return 1.06f0
        s == 261 && return 0.88f0
        s == 531 && return 1.09f0
        s in (541, 543, 621, 951) && return 0.91f0
        s in (806, 813, 823, 824, 830, 833, 835, 837) && return 0.97f0
    elseif tab == 4
        s in (12, 261) && return 0.86f0
        s in (94, 97, 125, 129) && return 0.97f0
        s in (316, 746, 762, 833, 951, 970) && return 0.94f0
        s in (375, 541, 376) && return 0.92f0
        if s == 371
            iforst == 20 && return 0.92f0
            iforst == 22 && return 0.97f0
        end
    elseif tab == 5
        s in (316, 371, 802, 951) && return 1.03f0
        s == 318 && return 1.09f0
        s == 373 && return 0.94f0
        s == 531 && return 1.12f0
        s == 541 && return 0.97f0
        s in (621, 651, 261) && return 1.06f0
        s == 833 && return 0.91f0
    elseif tab == 6
        s == 97 && return 1.15f0
        s == 129 && return 0.94f0
    end
    return cf
end

"The sawtimber merch-cubic CF chain (r9vol.f:320-380); falls through with `cf` (possibly the board table's)."
function _dvee_saw_cf(s::Int, dbh::Float32, cf::Float32)::Float32
    s in (71, 94, 95, 97, 105, 241, 460, 543, 601, 602, 731, 742, 823, 824) && return 0.95f0
    s in (400, 404, 651, 694, 813, 830) && return 1.05f0
    s == 531 && return 1.10f0
    s == 920 && return 0.90f0
    s == 970 && return 1.08f0
    (dbh < 13f0 && s == 110) && return 1.06f0
    if dbh < 15f0
        s in (621, 746) && return 1.03f0
        s == 125 && return 1.04f0
        s == 837 && return 1.05f0
        s in (835, 951) && return 1.06f0
        s in (371, 833) && return 1.08f0
        s in (129, 318, 802) && return 1.10f0
        s == 806 && return 1.11f0
        s == 375 && return 1.12f0
        s == 762 && return 1.16f0
        s == 316 && return 1.18f0
    else
        s == 746 && return 0.95f0
        s == 129 && return 0.96f0
        s == 835 && return 1.01f0
        s == 371 && return 1.03f0
        s in (318, 375, 951) && return 1.04f0
        s == 833 && return 1.05f0
        s == 837 && return 1.06f0
        s == 802 && return 1.07f0
        s == 621 && return 1.08f0
        s in (762, 806) && return 1.09f0
        s == 316 && return 1.12f0
    end
    return cf
end

# The pulpwood polynomial (r9vol.f:314 VOL(4), :418 GCB): (0.001·D²)·(1.9+0.01·D)·(0.208·H2 − 0.009984·H2² + 0.04/H2)·79
@inline _dvee_gcb(dbh::Float32, h2::Float32) =
    0.001f0 * (dbh * dbh) * (1.9f0 + 0.01f0 * dbh) * (0.208f0 * h2 - 0.009984f0 * (h2 * h2) + 0.04f0 / h2) * 79f0

# VOL(1) = 0.42·3.141592·(1/144)·(1/4)·D·D·H (r9vol.f:35); the all-constant prefix is folded in REAL by gfortran.
const _DVEE_V1C = 0.42f0 * 3.141592f0 * (1f0 / 144f0) * (1f0 / 4f0)

"""
    r9vol_dvee(volspp, eqtab, iforst, dbh, httot, prod01, mtopp; bfpflg, spflg)
        -> (vol1, vol2, vol4, vol7, vol10, ht1prd, ht2prd)

One VOLINIT→DVEST→R9VOL call (CTYPE 'F', CUPFLG=1, CDPFLG=0) for volume species `volspp` and equation table
`eqtab` = VOLEQ(1:3) (900…906): total cubic VOL(1), board feet VOL(2)/VOL(10) (DVEST ANINT), the merch cubic VOL(4)
(pulp polynomial for PROD '02', sawlog polynomial for PROD '01') and the topwood VOL(7), plus R9_MHTS's log
counts. `prod01` is PROD='01'; `mtopp` the top passed as VOLINIT's MTOPP.
"""
function r9vol_dvee(volspp::Int, eqtab::Int, iforst::Int, dbh::Float32, httot::Float32, prod01::Bool,
                    mtopp::Float32; bfpflg::Bool, spflg::Bool, bolts::NTuple{2,Float32} = (0f0, 0f0), dvest::Bool = true)
    # `bolts`: HT1PRD/HT2PRD given in logs (HTTYPE 'L', ls/gvrvol.f NBOLT); 0/0 ⇒ R9_MHTS. `dvest` = false: R9VOL called
    # directly, without DVEST's ANINT.
    dbh < 1f0 && return (0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0)          # r9vol.f:28 ERRFLAG=3
    v1 = httot > 0f0 ? _DVEE_V1C * dbh * dbh * httot : 0f0
    h1, h2 = (bolts[1] <= 0f0 && bolts[2] <= 0f0) ? _r9_mhts(volspp, iforst, dbh, httot, prod01, mtopp) : bolts   # CTYPE 'F'
    cf = 1f0
    d2 = dbh * dbh
    v2 = 0f0; v10 = 0f0
    if bfpflg && h1 > 0f0
        tab = _dvee_bf_table(eqtab, iforst, volspp)
        if tab > 0
            r = (h1 * dbh - 3.75f0) / (24.0f0 * h1 - 10.5f0)
            vc = h1 * (1.0757f0 + 3.002f0 * r + 8.3776f0 * (r * r))
            cf = _dvee_bf_cf(tab, volspp, iforst, cf)
            k = _DVEE_BF_TABLES[tab]
            h1sq = h1 * h1
            v = k[1] + k[2] * vc + k[3] * dbh + k[4] * h1
            v = v + k[5] * (d2 * h1) + k[6] * h1sq + k[7] * (vc * vc) + k[8] * d2 +
                k[9] * (d2 * h1sq) + k[10] * (d2 * (h1sq * h1)) + k[11] * ((d2 * d2) * h1sq)
            v2 = v * cf
            tab > 1 && (v10 = v2)                                    # TABLE A leaves VOL(10)=0
        end
    end
    v4 = 0f0
    if (!prod01 || eqtab == 911) && h2 > 0f0                         # r9vol.f:311
        v4 = _dvee_gcb(dbh, h2)
    elseif prod01 && h1 > 0f0
        cf = _dvee_saw_cf(volspp, dbh, cf)
        d3 = d2 * dbh; d4 = d2 * d2; h1sq = h1 * h1; h1cu = h1sq * h1
        term1 = -1.70774f0 + 0.051321f0 * dbh + 0.58857f0 * h1 + 0.0193547f0 * d2 + 0.0237324f0 * h1 * d2
        term2 = -(0.04821f0 * h1sq) - 0.0002174f0 * d2 * h1sq - 0.0000239f0 * d2 * h1cu + 0.00000795f0 * d3 * h1sq
        term3 = -(0.00000057f0 * d3 * h1cu) - 0.000000035f0 * d4 * h1sq
        v4 = Float32((Float64(term1) + Float64(term2) + Float64(term3)) * Float64(cf))   # REAL*8 terms
    end
    v7 = 0f0
    if spflg && h2 > 0f0 && prod01
        gcb = _dvee_gcb(dbh, h2)
        if h1 > 0f0
            p = h1 / h2 * 100f0
            pt = (98.461f0 - 1.394f0 * p + 0.004f0 * (p * p)) * 0.01f0
            v7 = pt * gcb
        else
            v7 = gcb
        end
        v7 < 0f0 && (v7 = 0f0)
    end
    dvest && (v2 = round(v2, RoundNearestTiesAway); v10 = round(v10, RoundNearestTiesAway))   # dvest.f:142-147 ANINT
    return (v1, v2, v4, v7, v10, h1, h2)
end

"""
    r9_dvee_bf_eqtab(s, sp) -> Int

VOLEQ(1:3) of the METHB=5 board equation VEQNNB (cs/ls/ne sitset.f): CS 900; LS 902 on KFORST 4/24 else 901; NE
903 (19), 902 (11,14), 904 (20,22,30), 906/905 (21; ISPC≤25 / >25); 0 = an NE forest with no DVEE board table,
where VOLEQ stays blank and R9_EQN falls back to '900CLKE' (the Clark board).
"""
function r9_dvee_bf_eqtab(s, sp::Int)::Int
    v = s.variant
    v isa CentralStates && return 900
    kf = _r9_iforst(s.plot.user_forest_code)
    v isa LakeStates && return (kf == 4 || kf == 24) ? 902 : 901
    kf == 19 && return 903
    (kf == 11 || kf == 14) && return 902
    kf in (20, 22, 30) && return 904
    kf == 21 && return sp <= 25 ? 906 : 905
    return 0
end

_r9_var(v) = v isa CentralStates ? "CS" : v isa LakeStates ? "LS" : "NE"
_r9_fia(s, sp::Int) = (f = strip(string(s.coef.code_fia[sp])); isempty(f) ? 0 : parse(Int, f))
"The DVEE volume species VOLEQ(8:10) of species `sp` (R9_EQN on the species' FIA code)."
r9_dvee_volspp(s, sp::Int) = r9_dvee_volspp(_r9_var(s.variant), _r9_fia(s, sp))
