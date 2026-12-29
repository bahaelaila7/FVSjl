# =============================================================================
# sprout.jl — stump-sprout regeneration sub-routines (NSPREC / SPRTHT / ESSPRT)
#
# Ported from: bin/FVSsn_buildDir/essprt.f (SN-variant SELECT CASE blocks).
# These are the three pure helpers consumed by ESUCKR (esuckr.f) when a harvested
# stump regenerates as stump/root sprouts:
#
#   nsprec_sn  — number of sprouts produced per stump   (species + stump DBH)
#   sprtht_sn  — sprout height at a given sprout age     (species + site index)
#   essprt_sn  — per-record survival multiplier on the carried sprout TPA (PREM)
#
# Each is bit-faithful to the Fortran SN block. The ESSPRT per-species coefficient
# blob lives in data/southern/sprout_essprt.csv (loaded as the per-species columns
# essprt_kind / essprt_p1 / essprt_p2 / essprt_fsp). NSPREC and SPRTHT are tiny
# piecewise rules, so they stay inline rather than in a CSV.
#
# Status: pure functions, unit-tested in isolation. Wired into the ESUCKR
# generation loop in Chunk C (until then they have no .sum effect).
# =============================================================================

"""
    nsprec_sn(ispc, dstmp) -> Int

Number of sprouts produced by one cut stump (`NSPREC`, essprt.f:1102-1120, SN).
`dstmp` is the stump diameter (in). Most species yield a single sprout; species
5 yields one only below 7 in, and the oak/sweetgum group {33,61,80,82} ramps
1→3 over the 5–10 in stump-DBH range.
"""
function nsprec_sn(ispc::Integer, dstmp::Float32)::Int
    if ispc == 5
        return dstmp < 7f0 ? 1 : 0
    elseif ispc == 33 || ispc == 61 || ispc == 80 || ispc == 82
        if dstmp < 5f0
            return 1
        elseif dstmp <= 10f0                       # 5.0 ≤ DSTMP ≤ 10.0
            return Int(nint(-1f0 + 0.4f0 * dstmp)) # NINT (ties away from zero)
        else
            return 3
        end
    else
        return 1
    end
end

"SPRTHT SN species set that uses the `(0.1 + SI/50)·age` curve (essprt.f:1389)."
@inline _sprtht_sn_curve(ispc::Integer) =
    ispc == 5 || ispc == 15 || ispc == 16 ||
    (18 <= ispc <= 57) || (59 <= ispc <= 87)

"""
    sprtht_sn(ispc, si, iag) -> Float32

Sprout height (ft) at sprout age `iag` for site index `si` (`SPRTHT`,
essprt.f:1387-1393, SN). The sprouting hardwoods use `(0.1 + SI/50)·age`;
everything else falls back to the original NI regen rule `0.5 + 0.5·age`.
"""
@inline function sprtht_sn(ispc::Integer, si::Float32, iag::Real)::Float32
    a = Float32(iag)
    return _sprtht_sn_curve(ispc) ? (0.1f0 + si / 50f0) * a : 0.5f0 + 0.5f0 * a
end

"""
    sprout_dbh(coef, ispc, ht) -> Float32

Sprout DBH (in) from sprout height `ht` (ft) via the ESUCKR Wykoff height–diameter
inverse (esuckr.f:296-307): `DBH = HT2/(ln(HT−4.5) − AX) − 1`, floored at 0.1.

`AX = HT1` (the default coefficient) in the standard case: `IABFLG` defaults 1
(grinit.f:105) and CRATET only re-fits it (`IABFLG=0`, `AX=AA`) when the species'
height–diameter regression is enabled — `LHTDRG`, off by default (grinit.f:104),
flipped only by an explicit HT-DBH keyword. So for an ordinary SPROUT stand the
per-stand AA fit never runs and the Wykoff defaults `HT1`/`HT2` (sitset.f, in
`sprout_htdbh_wykoff.csv`) apply directly. Heights ≤ 4.5 ft get the 0.1-in floor.
"""
@inline function sprout_dbh(coef::SpeciesCoefficients, ispc::Integer, ht::Float32)::Float32
    ht > 4.5f0 || return 0.1f0
    ax = coef_col(coef, :wykoff_ht1)[ispc]
    bx = coef_col(coef, :wykoff_ht2)[ispc]
    d = bx / (flog(ht - 4.5f0) - ax) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end

"""
    sprtht_ne(ispc, si, iag) -> Float32

NE sprout height (essprt.f ENTRY SPRTHT, `CASE('NE')`, lines 1302-1308): the sprouting
hardwoods {26-70, 72-97, 99-108} use the site-driven curve `(0.1 + SI/50)·age`; every
other (sproutable) species uses the flat `0.5 + 0.5·age`. (Same formula as SN's branch,
different species set.) `iag` = sprout age (ISHAG).
"""
@inline function sprtht_ne(ispc::Integer, si::Float32, iag::Real)::Float32
    a = Float32(iag)
    tall = (26 <= ispc <= 70) || (72 <= ispc <= 97) || (99 <= ispc <= 108)
    return tall ? (0.1f0 + si / 50f0) * a : 0.5f0 + 0.5f0 * a
end

"""
    sprtht_ls(ispc, si, iag) -> Float32

LS sprout height (essprt.f ENTRY SPRTHT `CASE('LS','ON')`): sprouting hardwoods {15-43, 45-48,
50-68} use `(0.1 + SI/50)·age`; every other species uses `0.5 + 0.5·age`. `iag` = sprout age (ISHAG).
"""
@inline function sprtht_ls(ispc::Integer, si::Float32, iag::Real)::Float32
    a = Float32(iag)
    tall = (15 <= ispc <= 43) || (45 <= ispc <= 48) || (50 <= ispc <= 68)
    return tall ? (0.1f0 + si / 50f0) * a : 0.5f0 + 0.5f0 * a
end

"""
    eastern_sprout_dbh(s, ispc, ht) -> Float32

SN/CS/LS/NE sprout DBH (strp/esuckr.f:296-307, the source all four link): HT>4.5 ⇒ BX=HT2(ISSP), AX=HT1(ISSP) when
IABFLG=1 (the default) else the cratet NOHTDREG fit AA(ISSP); DBH = BX/(ALOG(HT−4.5)−AX) − 1 floored 0.1; HT≤4.5 ⇒ 0.1.
HT1/HT2 as SITSET/BLOCKDATA leave them (`eastern_wykoff_sp`: SN Fort Bragg and NE Allegheny overrides). ALOG = logf.
MEASURED live FVSne 68474457010538 simfire post-fire sprouts (Allegheny): RM DBH 1.0904, RO 2.0393 (base HT1/HT2 gave
0.8845 / 1.4325).
"""
@inline function eastern_sprout_dbh(s::StandState, ispc::Integer, ht::Float32)::Float32
    ht > 4.5f0 || return 0.1f0
    ht1, bx = eastern_wykoff_sp(s, ispc)
    ax = s.calib.ht_dbh_iabflg[ispc] == 1 ? ht1 : s.calib.ht_dbh_aa[ispc]
    d = bx / (flog(ht - 4.5f0) - ax) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end

# canada/on/blkdat.f DATA HT1/HT2 (72 species; 1-68 = LS's, 69-72 the planted JP/WP/SP/BP rows).
const ON_HT1 = Float32[
 4.5084, 4.5457, 4.5084, 4.5084, 4.6090, 4.5084, 4.5084, 4.5084, 4.5084, 4.5084, 4.5084, 4.5084,
 4.0374, 4.4718, 4.6155, 4.6155, 4.9396, 4.5991, 4.3379, 4.3286, 4.6008, 4.6238, 4.3744, 4.4388,
 4.5820, 4.4834, 4.4834, 4.4772, 4.5959, 4.5463, 4.7342, 4.5225, 4.3420, 4.5202, 4.4747, 4.5225,
 4.5128, 4.5128, 4.5128, 4.9396, 4.5128, 4.5959, 4.4388, 4.4834, 4.5018, 4.5018, 4.0322, 4.4299,
 4.4207, 4.5018, 4.4207, 4.4207, 4.0322, 4.9396, 4.4207, 3.7301, 4.4207, 3.9678, 4.3802, 4.6355,
 4.4207, 4.4207, 3.9678, 4.4911, 4.4911, 4.4207, 4.3383, 4.4207, 4.5084, 4.6090, 4.5084, 4.5084]
const ON_HT2 = Float32[
 -6.0116, -6.8000, -6.0116, -6.0116, -6.1896, -6.0116, -6.0116, -6.0116, -6.0116, -6.0116, -6.0116, -6.0116,
 -4.2964, -5.0078, -6.2945, -6.2945, -8.1838, -6.6706, -3.8214, -4.0922, -7.2732, -7.4847, -4.5257, -4.0872,
 -5.0903, -4.5431, -4.5431, -4.7206, -6.4497, -5.2287, -6.2674, -4.9401, -5.1193, -4.8896, -4.8698, -4.9401,
 -4.9918, -4.9918, -4.9918, -8.1838, -4.9918, -6.4497, -4.0872, -4.5431, -5.6123, -5.6123, -3.0833, -4.9920,
 -5.1435, -5.6123, -5.1435, -5.1435, -3.0833, -8.1838, -5.1435, -2.7758, -5.1435, -3.2510, -4.7903, -5.2776,
 -5.1435, -5.1435, -3.2510, -5.7928, -5.7928, -5.1435, -4.5018, -5.1435, -6.0116, -6.1896, -6.0116, -6.0116]
# canada/on/blkdat.f DATA ISPSPE: the stump-sprouting species (ESTUMP records only these; esuckr.f DO 200 maps back)
const ON_SPROUT_SPP = Set(vcat(15:43, 45:48, 50:68))
"""
    on_sprout_dbh(s, ispc, ht) -> Float32

canada/on/esuckr.f sprout DBH: HT>4.5 ⇒ DBH=(BX/(ALOG(HT−4.5)−AX))−1 with BX=HT2(ISSP) and AX=HT1(ISSP), or the
NOHTDREG-calibrated AA(ISSP) when IABFLG=0, floored at 0.1; else 0.1.
"""
@inline function on_sprout_dbh(s::StandState, ispc::Integer, ht::Float32)::Float32
    ht > 4.5f0 || return 0.1f0
    ax = s.calib.ht_dbh_iabflg[ispc] == 1 ? ON_HT1[ispc] : s.calib.ht_dbh_aa[ispc]
    d = (ON_HT2[ispc] / (on_logf(ht - 4.5f0) - ax)) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end

"""
    nsprec_ne(issp, dstmp) -> Int

NSPREC NE branch (essprt.f:1006, `CASE('NE')`): number of sprout records produced by one cut stump,
by species and stump DBH (DSTMP). NINT = round-half-away (all branch values are ≥0 ⇒ `floor(x+0.5)`).
"""
@inline function nsprec_ne(issp::Integer, dstmp::Float32)::Int
    nint(x) = floor(Int, x + 0.5f0)
    if issp == 49
        return 2
    elseif issp == 51
        return dstmp < 25f0 ? 1 : 0
    elseif issp == 53
        return dstmp < 12f0 ? 1 : 0
    elseif issp in (72, 73, 75, 78)
        return dstmp < 8f0 ? 1 : 0
    elseif issp in (26, 27, 28, 29, 43, 45, 59, 60, 61, 67, 68, 70, 86, 90, 102, 104)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    elseif issp in (40, 46, 50, 52, 82, 87, 92, 93, 94, 101)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    else
        return 1
    end
end

"""
    essprt_ne(issp, prem, dstmp) -> Float32

ESSPRT NE branch (essprt.f:362, `CASE('NE')`): the per-stump sprout survival multiplier applied to the
removed TPA (PREM), by species and stump DBH. Logistic forms kept in the exact FVS expression
(`exp(z)/(1+exp(z))` or `1/(1+exp(−w))`) for bit-exactness.
"""
@inline function essprt_ne(issp::Integer, prem::Float32, dstmp::Float32)::Float32
    logi(a, b, x) = (e = fexp(a + b * x); e / (1f0 + e))   # gfortran EXP ⇒ glibc expf (Julia `exp` differs by 1 ULP at some arguments)
    if issp in (26, 29, 41, 42, 43, 44, 45, 46, 54)
        return prem * (dstmp < 12f0 ? 0.80f0 : 0.50f0)
    elseif issp == 27 || issp == 28
        return dstmp < 34.1f0 ? prem * ((89.191f0 - 2.611f0 * dstmp) / 100f0) : 0f0
    elseif issp in (30, 78, 100)
        return prem * 0.3f0
    elseif issp in (31, 32, 34, 47, 48, 57, 62, 76, 88, 95, 96, 97, 102, 103, 105, 107, 108)
        return prem * 0.70f0
    elseif issp in (33, 84, 85, 86, 90, 91)
        return prem * 0.90f0
    elseif issp in (35, 38, 39)
        return prem * (dstmp < 24f0 ? 0.95f0 : 0.60f0)
    elseif issp in (36, 37)
        return prem * (dstmp < 24f0 ? 0.75f0 : 0.50f0)
    elseif issp == 40
        return prem * 0.93f0
    elseif issp == 50
        return prem * (dstmp < 25f0 ? 0.80f0 : 0.50f0)
    elseif issp == 51 || issp == 53
        return prem * 0.40f0
    elseif issp in (52, 56, 63, 80, 82, 87, 92, 93, 94, 101, 106)
        return prem * 0.80f0
    elseif issp == 55
        return prem * logi(1.6134f0, -0.0184f0, ((dstmp / 0.7788f0) - 0.4403f0) * 2.54f0)
    elseif issp == 58
        return prem * (1f0 / (1f0 + fexp(-(-2.8058f0 + 22.6839f0 * (1f0 / ((dstmp / 0.7788f0) - 0.4403f0))))))
    elseif issp in (59, 60, 61, 67, 70)
        return prem * ((57.3f0 - 0.0032f0 * dstmp^3) / 100f0)
    elseif issp == 64 || issp == 66
        return prem * logi(6.4205f0, -0.1097f0, ((dstmp / 0.8188f0) - 0.23065f0) * 2.54f0)
    elseif issp == 68 || issp == 89
        return prem * (dstmp < 10f0 ? 0.80f0 : 0.50f0)
    elseif issp == 69
        return prem * logi(6.0065f0, -0.0777f0, (dstmp / 0.7801f0) * 2.54f0)
    elseif issp in (72, 73, 75)
        return prem * 0.40f0
    elseif issp in (74, 77, 83)
        return prem * 0.50f0
    elseif issp == 79
        return prem * (dstmp < 8f0 ? 0.80f0 : 0.50f0)
    elseif issp == 81    # essprt.f:472 `PREM * 1. / (1. + EXP(…))` = (PREM*1.)/(1.+EXP) left to right — not PREM*(1/(…))
        return prem / (1f0 + fexp(-(2.7386f0 + (-0.1076f0 * dstmp))))
    elseif issp == 99
        return prem * (dstmp < 15f0 ? 0.60f0 : 0.30f0)
    elseif issp == 104
        return prem * (dstmp < 8f0 ? 0.70f0 : 0.90f0)
    else
        return prem
    end
end

# ── CS sprouting (cs/essprt.f `CASE('CS')` blocks; cs/esuckr.f structure == NE) ──────────────────

"""
    nsprec_cs(issp, dstmp) -> Int

Number of CS sprout records (NMSPRC) for species `issp`, stump DBH `dstmp` (NSPREC,
essprt.f:862-908, `CASE('CS')`). Aspen (sp 76) always 2; most species 1.
"""
@inline function nsprec_cs(issp::Integer, dstmp::Float32)::Int
    nint(x) = floor(Int, x + 0.5f0)
    if issp == 3
        return dstmp < 7f0 ? 1 : 0
    elseif issp == 9 || issp == 63 || issp == 70
        return dstmp < 8f0 ? 1 : 0
    elseif issp == 24
        return dstmp < 4f0 ? 1 : 0
    elseif issp in (25, 26, 27, 31, 43, 48, 61, 62, 77, 88, 96)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    elseif issp == 28
        return dstmp < 25f0 ? 1 : 0
    elseif issp in (29, 41, 42, 69, 74, 75, 93)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    elseif issp == 76
        return 2
    else
        return 1
    end
end

"""
    nsprec_ls(issp, dstmp) -> Int

LS number of sprout records per cut stump (ls/essprt.f ENTRY NSPREC `CASE('LS')`). DEFAULT = 1.
"""
@inline function nsprec_ls(issp::Integer, dstmp::Float32)::Int
    nint(x) = floor(Int, x + 0.5f0)
    if issp == 17
        return dstmp < 25f0 ? 1 : 0
    elseif issp == 28
        return dstmp < 4f0 ? 1 : 0
    elseif issp == 41
        return 2
    elseif issp == 45
        return dstmp < 8f0 ? 1 : 0
    elseif issp in (15, 18, 19, 26, 27, 34, 48, 56, 68)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    elseif issp in (25, 40, 42, 62, 67)
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    else
        return 1
    end
end

"""
    essprt_cs(issp, prem, dstmp) -> Float32

CS per-stump sprout-survival multiplier applied to the removed TPA `prem` (ESSPRT,
essprt.f:120-237, `CASE('CS')`), by species and stump DBH. Logistic/polynomial forms
kept in the exact FVS expression for bit-exactness.
"""
@inline function essprt_cs(issp::Integer, prem::Float32, dstmp::Float32)::Float32
    logi(a, b, x) = (e = fexp(a + b * x); e / (1f0 + e))   # gfortran EXP ⇒ glibc expf (Julia `exp` differs by 1 ULP at some arguments)
    d = dstmp
    if issp == 3
        return prem * 0.42f0
    elseif issp == 8
        return prem * (d < 8f0 ? 0.8f0 : 0.5f0)
    elseif issp == 9
        return prem * 0.3f0
    elseif issp in (10, 11, 12, 13, 77, 83, 84, 96)
        return prem * 0.9f0
    elseif issp in (14, 15, 17, 19, 20, 21, 22, 23)
        return prem * (d < 24f0 ? 0.95f0 : 0.60f0)
    elseif issp == 16 || issp == 18
        return prem * (d < 24f0 ? 0.75f0 : 0.50f0)
    elseif issp == 24
        return prem * 0.50f0
    elseif issp in (25, 26, 27, 31, 32, 44, 45, 46, 80)
        return prem * (d < 12f0 ? 0.80f0 : 0.50f0)
    elseif issp == 28
        return prem * 0.40f0
    elseif issp == 29
        return prem * (d < 12f0 ? 0.80f0 : 0.60f0)
    elseif issp == 30
        return prem * (d < 15f0 ? 0.60f0 : 0.30f0)
    elseif issp in (33, 36, 37, 38, 39, 40, 53, 64, 72, 73, 79, 81, 82, 86, 89, 90, 92)
        return prem * 0.70f0
    elseif issp in (34, 42, 55, 60, 69, 75, 87, 91, 93, 94, 95)
        return prem * 0.80f0
    elseif issp == 35
        return prem * (d < 8f0 ? 0.40f0 : 0.20f0)
    elseif issp == 41 || issp == 74
        return prem * (d < 25f0 ? 0.80f0 : 0.50f0)
    elseif issp == 43
        return prem * ((89.191f0 - 2.611f0 * d) / 100f0)
    elseif issp == 47
        return prem * logi(1.6134f0, -0.0184f0, ((d / 0.7788f0) - 0.4403f0) * 2.54f0)
    elseif issp in (48, 51, 61, 62)
        return prem * ((57.3f0 - 0.0032f0 * d^3) / 100f0)
    elseif issp in (49, 65, 66)
        return prem * (d < 10f0 ? 0.80f0 : 0.50f0)
    elseif issp == 50
        return prem * logi(6.0065f0, -0.0777f0, (d / 0.7801f0) * 2.54f0)
    elseif issp == 52    # essprt.f:205-206 `PREM * 1. / (1. + EXP(…))` = PREM/(1.+EXP) left to right (MEASURED FVScs_up
        # 1229648290290487 SIMFIRE 2: ISSP 52 sprout PROB 0x3EC23CC8; PREM*(1/(…)) was 1 ULP off on 10 of 27 records)
        return prem / (1f0 + fexp(-(2.3656f0 + (-0.2781f0 * (d / 0.7801f0)))))
    elseif issp == 54
        return 0.9f0 * (prem * logi(1.6134f0, -0.0184f0, ((d / 0.7788f0) - 0.4403f0) * 2.54f0))
    elseif issp == 56 || issp == 59
        return prem * logi(6.4205f0, -0.1097f0, ((d / 0.8188f0) - 0.23065f0) * 2.54f0)
    elseif issp == 57 || issp == 58
        return prem * (1f0 / (1f0 + fexp(-(-2.8058f0 + 22.6839f0 * (1f0 / ((d / 0.7788f0) - 0.4403f0))))))
    elseif issp == 63 || issp == 70
        return prem * 0.40f0
    elseif issp == 67
        return prem * (d < 10f0 ? 0.60f0 : 0.30f0)
    elseif issp == 88
        return prem * (d < 8f0 ? 0.70f0 : 0.90f0)
    else
        return prem
    end
end

"""
    essprt_ls(issp, prem, dstmp) -> Float32

LS per-record sprout-survival multiplier on the carried sprout TPA (PREM), by species and stump
DBH (ls/essprt.f `CASE('LS','ON')`, essprt.f:256-345). DEFAULT keeps PREM unchanged (×1).
"""
@inline function essprt_ls(issp::Integer, prem::Float32, dstmp::Float32)::Float32
    logi(a, b, x) = (e = fexp(a + b * x); e / (1f0 + e))   # gfortran EXP ⇒ glibc expf (Julia `exp` can differ 1 ULP)
    d = dstmp
    if issp in (15, 16, 18, 19, 20, 29)
        return prem * (d < 12f0 ? 0.80f0 : 0.50f0)
    elseif issp == 17
        return prem * 0.40f0
    elseif issp in (21, 22, 23, 33, 43, 52, 53, 57, 60, 61, 63, 68)
        return prem * 0.70f0
    elseif issp == 24 || issp == 45
        return prem * 0.30f0
    elseif issp in (25, 32, 36, 40, 47, 54, 62, 67)
        return prem * 0.80f0
    elseif issp == 26 || issp == 27
        return d < 34.1f0 ? prem * ((89.191f0 - 2.611f0 * d) / 100f0) : 0f0
    elseif issp == 28 || issp == 58
        return prem * 0.50f0
    elseif issp == 30
        return prem * logi(1.6134f0, -0.0184f0, ((d / 0.7788f0) - 0.4403f0) * 2.54f0)
    elseif issp == 31
        return 0.9f0 * (prem * logi(1.6134f0, -0.0184f0, ((d / 0.7788f0) - 0.4403f0) * 2.54f0))
    elseif issp == 34
        return prem * ((57.3f0 - 0.0032f0 * d^3) / 100f0)
    elseif issp == 35
        return prem * logi(6.0065f0, -0.0777f0, (d / 0.7801f0) * 2.54f0)
    elseif issp == 37 || issp == 39
        return prem * (d < 24f0 ? 0.95f0 : 0.60f0)
    elseif issp == 38
        return prem * (d < 24f0 ? 0.75f0 : 0.50f0)
    elseif issp == 42
        return prem * (d < 25f0 ? 0.80f0 : 0.50f0)
    elseif issp == 46
        return prem * (d < 8f0 ? 0.80f0 : 0.50f0)
    elseif issp in (48, 59, 64, 65, 66)
        return prem * 0.90f0
    elseif issp == 50
        return prem * (d < 15f0 ? 0.60f0 : 0.30f0)
    elseif issp == 55
        return prem * (d < 8f0 ? 0.40f0 : 0.20f0)
    elseif issp == 56
        return prem * (d < 8f0 ? 0.70f0 : 0.90f0)
    else
        return prem
    end
end

"CS sprout-height species set using the `(0.1+SI/50)·age` curve (essprt.f:1311, `CASE('CS')`)."
@inline _sprtht_cs_curve(issp::Integer) =
    issp == 3 || (8 <= issp <= 67) || (69 <= issp <= 77) ||
    (79 <= issp <= 84) || (86 <= issp <= 96)

"CS sprout height (ft) at sprout age `iag`, site index `si` (SPRTHT, essprt.f:1309-1314, `CASE('CS')`)."
@inline function sprtht_cs(issp::Integer, si::Float32, iag::Real)::Float32
    a = Float32(iag)
    return _sprtht_cs_curve(issp) ? (0.1f0 + si / 50f0) * a : 0.5f0 + 0.5f0 * a
end

"Special-establishment forests (R8/R9 NFs) that trigger the ESSPRT overrides."
@inline _es_special_forest(isefor::Integer) =
    isefor == 809 || isefor == 810 || isefor == 905 || isefor == 908

"""
    essprt_sn(coef, ispc, prem, dstmp, isefor) -> Float32

Apply the per-record sprout-survival multiplier to `prem` (carried sprout TPA)
for species `ispc` and stump diameter `dstmp` (`ESSPRT`, essprt.f:514-590, SN).

Most species use either a constant multiplier or a logistic in stump DBH,
`1/(1 + exp(-(a + b·DSTMP)))`; both forms (plus a per-species flag) are read
from `sprout_essprt.csv`. Five species (64/66/70/75/77) carry a distinct
special-forest variant (forests 809/810/905/908) handled explicitly here; for
all other forests their CSV row already holds the common-forest (ELSE) form.
"""
function essprt_sn(coef::SpeciesCoefficients, ispc::Integer, prem::Float32,
                   dstmp::Float32, isefor::Integer)::Float32
    # REAL*4 association is part of the result: essprt.f writes `PREM = PREM * 1. / (1. + EXP(...))`, which
    # gfortran evaluates left-to-right as (PREM*1.)/(1.+EXPF(...)) = PREM/(1+e) — NOT PREM*(1/(1+e)) (1-ULP off on
    # SN 238813815010854 thinbba sprout TPA 166.51021 vs live 166.51022). Only CASE(77)'s special-forest form is
    # parenthesised as PREM*(1./(…)). EXP is expf (fexp).
    if coef_col(coef, :essprt_fsp)[ispc] == 1f0 && _es_special_forest(isefor)
        d = dstmp
        if ispc == 64 || ispc == 66 || ispc == 75
            return prem * ((57.3f0 - 0.0032f0 * d^3) / 100f0)                   # essprt.f:547/554/571
        elseif ispc == 70
            return prem / (1f0 + fexp(-(2.3656f0 + (-0.2781f0 * (d / 0.7801f0)))))  # :561
        else # ispc == 77
            return prem * (1f0 / (1f0 + fexp(-(-2.8058f0 +
                                    22.6839f0 * (1f0 / ((d / 0.7788f0) - 0.4403f0))))))  # :578
        end
    end
    kind = coef_col(coef, :essprt_kind)[ispc]
    p1 = coef_col(coef, :essprt_p1)[ispc]
    if kind == 0f0
        return prem * p1                                    # constant multiplier
    end
    p2 = coef_col(coef, :essprt_p2)[ispc]
    return prem / (1f0 + fexp(-(p1 + p2 * dstmp)))          # logistic in DSTMP: (PREM*1.)/(1.+EXP(-(P1+P2*DSTMP)))
end

# --- CR sprout tables (cr/essprt.f CASE('CR'): NSPREC count, ESSPRT survival, SPRTHT height). CR sprouters =
# blkdat ISPSPE {20 aspen, 21-22 cottonwood, 23-27 oak, 28 birch, 29 alligator juniper, 36 Chihuahua pine}. ---
@inline function nsprec_cr(issp::Integer, dstmp::Float32)::Int
    nint(x) = floor(Int, x + 0.5f0)
    if issp == 15
        return 2
    elseif 23 <= issp <= 27                              # oaks
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    elseif issp == 21 || issp == 22                      # cottonwoods
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    else
        return 1
    end
end
@inline function essprt_cr(issp::Integer, prem::Float32, dstmp::Float32)::Float32
    if issp == 24 || issp == 28
        return prem * 0.70f0
    elseif issp in (21, 23, 25, 26)
        return prem * 0.80f0
    elseif issp == 22 || issp == 27
        return prem * 0.90f0
    elseif issp == 29                                    # alligator juniper (DBH-declining survival)
        return dstmp < 41.4f0 ? prem * ((97.4603f0 - 2.3492f0 * dstmp) / 100f0) : 0f0
    elseif issp == 36
        return prem * 0.30f0
    else
        return prem
    end
end
@inline function sprtht_cr(issp::Integer, si::Float32, iag::Integer)::Float32
    if (21 <= issp <= 29) || issp == 36
        return (0.1f0 + si / 100f0) * Float32(iag)
    elseif issp == 20                                    # aspen
        return (0.1f0 + si / 80f0) * Float32(iag)
    else
        return 0.5f0 + 0.5f0 * Float32(iag)
    end
end

# --- TT (Teton) sprout entries (tt/essprt.f CASE('TT')). Sprouters ISPSPE {6=AS,13=BI,14=MM,15=NC}. ---
@inline function nsprec_tt(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('TT') essprt.f:1150
    nint(x) = floor(Int, x + 0.5f0)
    issp == 6 && return 2
    issp == 15 && return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_tt(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # PSPROB CASE('TT') essprt.f:615
    (issp == 13 || issp == 14) && return prem * 0.70f0
    issp == 15 && return prem * 0.90f0
    return prem
end
@inline function sprtht_tt(issp::Integer, si::Float32, iag::Integer)::Float32      # ENTRY SPRTHT CASE('TT') :1416
    (issp == 13 || issp == 15) && return (0.1f0 + si / 100f0) * Float32(iag)
    (issp == 6 || issp == 14) && return (0.1f0 + si / 80f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end
# TT/UT (strp/esuckr.f:296-307): BX=HT2(ISSP); AX=HT1(ISSP) when IABFLG=1, else the CRATET LHTDRG fit AA (MEASURED
# FVStt_g16 2750433010690 THINBBA: aspen sprout DBH 0.5540 live / 0.5892 jl with AX=HT1).
@inline function tt_sprout_dbh(s::StandState, coef::SpeciesCoefficients, ispc::Integer, ht::Float32)::Float32
    ht > 4.5f0 || return 0.1f0
    ax = s.calib.ht_dbh_iabflg[ispc] == 1 ? coef_col(coef, :ht1)[ispc] : s.calib.ht_dbh_aa[ispc]
    bx = coef_col(coef, :wykoff_ht2)[ispc]
    bx == 0f0 && return 0.1f0
    d = bx / (flog(ht - 4.5f0) - ax) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end
# --- SO (SouthCentralOregon) sprout entries (so/essprt.f CASE('SO')). Sprouters ISPSPE
# {20,21,22,23,24,25,26,27,28,29,31}; aspen (ASSPTN) index = 24. ---
@inline function nsprec_so(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('SO') essprt.f:1124
    nint(x) = floor(Int, x + 0.5f0)
    issp == 24 && return 2
    issp == 27 && return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    (issp == 23 || issp == 25 || issp == 26 || issp == 29) &&
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_so(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # PSPROB CASE('SO') essprt.f:595
    issp == 20 && return prem * 0.40f0
    (issp == 21 || issp == 22) && return dstmp < 25.9f0 ? prem * ((99.9999f0 - 3.8462f0 * dstmp) / 100f0) : 0f0
    issp == 31 && return prem * 0.70f0
    (issp == 23 || (25 <= issp <= 29)) && return prem * 0.90f0
    return prem
end
@inline function sprtht_so(issp::Integer, si::Float32, iag::Integer)::Float32      # ENTRY SPRTHT CASE('SO') :1399
    (issp == 20 || issp == 21 || issp == 23 || issp == 25 || issp == 26 ||
     issp == 28 || issp == 29 || issp == 31) && return (0.1f0 + si / 100f0) * Float32(iag)
    issp == 24 && return (0.1f0 + si / 80f0) * Float32(iag)
    issp == 27 && return (0.1f0 + si / 50f0) * Float32(iag)
    issp == 22 && return (0.1f0 + si / 20f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end
# --- UT sprout tables (canonical FVSut = strp/esuckr.f + vstrp/essprt.f CASE('UT'); NOT the vestigial
# ut/esuckr.f, which FVSut's sourceList does not compile). aspen=sp6 (ESASID CASE('TT','UT')=6), sprouters
# gated upstream by the :is_sprouting coef (cuts.jl). NSPREC/ESSPRT/SPRTHT each have a distinct CASE('UT').
@inline function nsprec_ut(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('UT') vstrp/essprt.f:1168
    nint(x) = floor(Int, x + 0.5f0)
    issp == 6 && return 2
    (issp == 13 || issp == 22) && return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    (issp == 18 || issp == 19) && return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_ut(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # PSPROB CASE('UT') vstrp/essprt.f:627
    issp == 22 && return prem * 0.50f0
    issp == 21 && return prem * 0.70f0
    (issp == 13 || issp == 18 || issp == 19) && return prem * 0.80f0
    return prem
end
@inline function sprtht_ut(issp::Integer, si::Float32, iag::Integer)::Float32      # ENTRY SPRTHT CASE('UT') vstrp/essprt.f:1429
    (issp == 13 || issp == 18 || issp == 19 || issp == 21 || issp == 22) && return (0.1f0 + si / 100f0) * Float32(iag)
    issp == 6 && return (0.1f0 + si / 80f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end

# --- NC (Klamath) sprout entries (nc uses vstrp/essprt.f CASE('NC') + strp/esuckr.f). Sprouters ISPSPE
# {5=MA madrone, 7=BO black oak, 8=TO tanoak, 12=RW redwood} (nc/blkdat.f:76). No aspen (ESASID DEFAULT=9999). ---
@inline function nsprec_nc(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('NC') essprt.f:982
    nint(x) = floor(Int, x + 0.5f0)
    if issp == 7
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(0.2f0 * dstmp) : 2)
    elseif issp == 5 || issp == 8 || issp == 12
        return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    else
        return 1
    end
end
@inline function essprt_nc(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # ESSPRT CASE('NC') essprt.f:346
    if issp == 5 || issp == 7 || issp == 8
        return prem * 0.90f0
    elseif issp == 12                                         # RW (redwood) — DBH-declining survival
        return dstmp < 216.7f0 ? prem * ((93.2669f0 - 0.4303f0 * dstmp) / 100f0) : 0f0
    else
        return prem
    end
end
@inline function sprtht_nc(issp::Integer, si::Float32, iag::Integer)::Float32      # ENTRY SPRTHT CASE('NC') essprt.f:1348
    (issp == 5 || issp == 7 || issp == 8) && return (0.1f0 + si / 50f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end

# --- CI (CentralIdaho) sprout entries (vestb/essprt.f CASE('CI')). Sprouters ISPSPE {12,13,17} = {PY,AS,CW}
#     (ci/blkdat.f:118); aspen (ESASID CASE('CI')) index = 13 (essprt.f:138-139). ---
@inline function nsprec_ci(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('CI') essprt.f:187-201
    nint(x) = floor(Int, x + 0.5f0)
    issp == 12 && return 1
    issp == 13 && return 2
    issp == 17 && return dstmp < 5f0 ? 1 : (dstmp < 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_ci(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # ESSPRT CASE('CI') essprt.f:82-90
    issp == 12 && return prem * 0.40f0
    issp == 17 && return prem * 0.90f0
    return prem
end
@inline function sprtht_ci(issp::Integer, si::Float32, iag::Integer)::Float32      # SPRTHT CASE('CI') essprt.f:309-319
    issp == 13 && return (0.1f0 + si / 80f0) * Float32(iag)
    (issp == 12 || issp == 17) && return (0.1f0 + si / 100f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end

# --- IE (InlandEmpire) sprout entries (ie/essprt.f CASE('IE')). Sprouters ISPSPE {17,18,19,20,21}
#     = {PY,AS,CO,MM,PB} (blkdat.f:65); aspen (ASSPTN/ESASID) index = 18. ---
@inline function nsprec_ie(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('IE') essprt.f:221
    nint(x) = floor(Int, x + 0.5f0)
    issp == 18 && return 2
    issp == 19 && return dstmp < 5f0 ? 1 : (dstmp < 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_ie(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # ESSPRT CASE('IE') essprt.f:70
    issp == 17 && return prem * 0.40f0
    issp == 19 && return prem * 0.90f0
    (issp == 20 || issp == 21) && return prem * 0.70f0
    return prem
end
@inline function sprtht_ie(issp::Integer, si::Float32, iag::Integer)::Float32      # SPRTHT CASE('IE') essprt.f:329
    issp == 18 && return (0.1f0 + si / 80f0) * Float32(iag)
    (issp == 17 || (19 <= issp <= 21)) && return (0.1f0 + si / 100f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end

# --- EM (EasternMontana) sprout entries (em essprt.f CASE('EM')). Sprouters ISPSPE {11,12,13,14,15,16,17}
#     = {GA,AS,CW,BA,PW,NC,PB} (em/blkdat.f:120); aspen (ASSPTN/ESASID) index = 12. ---
@inline function nsprec_em(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('EM') essprt.f:205
    nint(x) = floor(Int, x + 0.5f0)
    issp == 12 && return 2
    (13 <= issp <= 16) && return dstmp < 5f0 ? 1 : (dstmp < 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_em(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # ESSPRT CASE('EM') essprt.f:92
    issp == 11 && return dstmp <= 12f0 ? prem * 0.80f0 : prem * 0.50f0
    (issp == 13 || issp == 15) && return prem * 0.90f0
    issp == 14 && return dstmp <= 25f0 ? prem * 0.80f0 : prem * 0.50f0
    issp == 16 && return prem * 0.80f0
    issp == 17 && return prem * 0.70f0
    return prem
end
@inline function sprtht_em(issp::Integer, si::Float32, iag::Integer)::Float32      # SPRTHT CASE('EM') essprt.f:316
    (issp == 12 || issp == 17) && return (0.1f0 + si / 80f0) * Float32(iag)
    (issp == 11 || (13 <= issp <= 16)) && return (0.1f0 + si / 100f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end
# --- BM (BlueMountains) sprout entries (bm essprt.f CASE('BM')). Sprouters ISPSPE {13,15,16} = {PY,AS,CW}
#     (bm/blkdat.f:82); aspen (ASSPTN/ESASID) index = 15 (essprt.f:686-687). ---
@inline function nsprec_bm(issp::Integer, dstmp::Float32)::Int    # ENTRY NSPREC CASE('BM') essprt.f:792-806
    nint(x) = floor(Int, x + 0.5f0)
    issp == 15 && return 2
    issp == 16 && return dstmp < 5f0 ? 1 : (dstmp <= 10f0 ? nint(-1f0 + 0.4f0 * dstmp) : 3)
    return 1
end
@inline function essprt_bm(issp::Integer, prem::Float32, dstmp::Float32)::Float32  # ESSPRT CASE('BM') essprt.f:44-52
    issp == 13 && return prem * 0.40f0
    issp == 16 && return prem * 0.90f0
    return prem
end
@inline function sprtht_bm(issp::Integer, si::Float32, iag::Integer)::Float32      # SPRTHT CASE('BM') essprt.f:1259-1267
    (issp == 13 || issp == 16) && return (0.1f0 + si / 100f0) * Float32(iag)
    issp == 15 && return (0.1f0 + si / 80f0) * Float32(iag)
    return 0.5f0 + 0.5f0 * Float32(iag)
end
# IE/EM/BM sprout DBH — inverse-Wykoff off the BLKDAT HT-DBH coeffs (esuckr.f:296-307): BX=HT2(ISSP);
# AX=HT1(ISSP) when IABFLG(ISSP)==1 else the calibrated AA(ISSP). Reads s.calib (IABFLG/AA) + s.coef (HT1/HT2).
# CI's blkdat HT1/HT2 are not the CSV :ht1/:ht2 columns (CI_BLK_HT1/HT2, centralidaho/site_index.jl) ⇒ passed in.
@inline function ie_em_sprout_dbh(s::StandState, ispc::Integer, ht::Float32;
                                  ht1 = coef_col(s.coef, :ht1), ht2 = coef_col(s.coef, :ht2))::Float32
    ht > 4.5f0 || return 0.1f0
    bx = ht2[ispc]
    ax = s.calib.ht_dbh_iabflg[ispc] == 1 ? ht1[ispc] : s.calib.ht_dbh_aa[ispc]
    d = bx / (flog(ht - 4.5f0) - ax) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end

# --- strp/essprt.f CASE('PN','WC'), ('OP'), ('CA','OC'), ('WS'), ('EC') and estb/essprt.f CASE('AK'): ESSPRT survival,
#     NSPREC record count, SPRTHT height; ESASID aspen = 26 (PN/WC/OP/EC), 44 (CA/OC), 36 (WS), 19 (AK). These builds had
#     no jl sprout tables, so a cut sprouting species fell to the SN form (KeyError :essprt_fsp). The sprout DBH is
#     strp|estb/esuckr.f:296-310: BX=HT2(ISSP), AX = HT1(ISSP) when IABFLG=1 else the calibrated AA, floor 0.1. ---
const _SPR_HT1_CA = Float32[4.7874, 5.2052, 4.7874, 5.218, 5.2973, 5.2973, 5.3076, 4.7874, 4.7874, 4.7874, 4.6843, 4.8358, 4.7874, 4.7874, 5.1419, 5.3371, 5.2649, 5.382, 4.7874, 4.6236, 4.7874, 4.7874, 5.3401, 4.7874, 4.7874, 4.6618, 4.6618, 4.6618, 4.6618, 3.8314, 4.4907, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.4809, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 4.6618, 5.3401]   # ca/blkdat.f DATA HT1
const _SPR_HT2_CA = Float32[-7.317, -20.1443, -7.317, -14.8682, -17.2042, -17.2042, -14.474, -7.317, -7.317, -7.317, -6.5516, -9.2077, -7.317, -7.317, -19.8143, -19.3151, -15.5907, -20.4097, -7.317, -13.0049, -7.317, -7.317, -15.9354, -7.317, -7.317, -8.3312, -8.3312, -8.3312, -8.3312, -4.8221, -7.703, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -7.5989, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -8.3312, -15.9354]   # ca/blkdat.f DATA HT2
const _SPR_HT1_OP = Float32[5.487, 5.308, 5.308, 5.313, 5.313, 5.517, 5.327, 5.143, 5.188, 5.188, 4.865, 5.333, 5.382, 5.382, 5.333, 5.563, 5.3401, 5.233, 5.355, 5.081, 4.7, 4.875, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.188, 5.188, 5.188, 5.188, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152]   # op/blkdat.f DATA HT1
const _SPR_HT2_OP = Float32[-16.701, -13.624, -13.624, -15.321, -15.321, -17.944, -15.45, -13.497, -13.801, -13.801, -9.305, -17.762, -15.866, -15.866, -17.762, -16.475, -15.9354, -14.737, -13.878, -13.43, -6.326, -8.639, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.801, -13.801, -13.801, -13.801, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576]   # op/blkdat.f DATA HT2
const _SPR_HT1_AK = Float32[5.047089, 5.047089, 4.683932, 4.35032, 4.633182, 4.633182, 4.35032, 5.047089, 4.513771, 4.716522, 5.007972, 4.701229, 4.633182, 4.622461, 4.542755, 4.393426, 4.393426, 4.622461, 4.479633, 4.622461, 4.622461, 4.622461, 4.622461]   # ak/blkdat.f DATA HT1
const _SPR_HT2_AK = Float32[-12.629014, -12.629014, -10.690737, -5.776563, -6.81926, -6.81926, -5.776563, -12.629014, -10.853785, -11.426736, -12.085418, -12.133655, -6.81926, -6.696442, -6.654068, -3.968868, -3.968868, -6.696442, -5.03023, -6.696442, -6.696442, -6.696442, -6.696442]   # ak/blkdat.f DATA HT2
const _SPR_HT1_WS = Float32[4.86039, 4.86039, 4.86039, 5.3401, 4.86039, 4.86039, 4.86039, 4.86039, 4.8358, 4.8358, 4.86039, 4.6843, 4.86039, 4.6843, 4.6843, 4.6843, 4.6843, 4.86039, 4.6843, 4.6843, 4.192, 4.86039, 5.3401, 4.86039, 4.6843, 4.6843, 4.6843, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 4.8042, 5.152, 4.86039, 4.8042]   # ws/blkdat.f DATA HT1
const _SPR_HT2_WS = Float32[-9.32795, -9.32795, -9.32795, -15.9354, -9.32795, -9.32795, -9.32795, -9.32795, -9.2077, -9.2077, -9.32795, -6.5516, -9.32795, -6.5516, -6.5516, -6.5516, -6.5516, -9.32795, -6.5516, -6.5516, -5.1651, -9.32795, -15.9354, -9.32795, -6.5516, -6.5516, -6.5516, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -9.92422, -13.576, -9.32795, -9.92422]   # ws/blkdat.f DATA HT2
const _SPR_HT1_WC = Float32[5.288, 5.308, 5.308, 5.313, 5.313, 5.313, 5.327, 5.143, 5.188, 5.188, 4.865, 5.333, 5.382, 5.382, 5.333, 5.288, 5.3401, 5.271, 5.298, 5.081, 4.7, 4.886, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.188, 5.188, 5.188, 5.188, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152]   # wc/blkdat.f DATA HT1
const _SPR_HT2_WC = Float32[-14.147, -13.624, -13.624, -15.321, -15.321, -15.321, -15.45, -13.497, -13.801, -13.801, -9.305, -17.762, -15.866, -15.866, -17.762, -14.147, -15.9354, -14.996, -13.24, -13.43, -6.326, -8.792, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.801, -13.801, -13.801, -13.801, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576]   # wc/blkdat.f DATA HT2
const _SPR_HT1_PN = Float32[5.487, 5.308, 5.308, 5.313, 5.313, 5.517, 5.327, 5.143, 5.188, 5.188, 4.865, 5.333, 5.382, 5.382, 5.333, 5.563, 5.3401, 5.233, 5.355, 5.081, 4.7, 4.875, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.188, 5.188, 5.188, 5.188, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152]   # pn/blkdat.f DATA HT1
const _SPR_HT2_PN = Float32[-16.701, -13.624, -13.624, -15.321, -15.321, -17.944, -15.45, -13.497, -13.801, -13.801, -9.305, -17.762, -15.866, -15.866, -17.762, -16.475, -15.9354, -14.737, -13.878, -13.43, -6.326, -8.639, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.801, -13.801, -13.801, -13.801, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576]   # pn/blkdat.f DATA HT2
const _SPR_HT1_EC = Float32[5.035, 4.961, 4.92, 5.032, 4.896, 5.032, 4.854, 4.948, 4.834, 4.884, 5.298, 3.9715, 5.188, 5.188, 5.327, 5.032, 5.188, 5.143, 5.152, 4.7, 4.7, 4.886, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 5.152, 3.9715, 5.152]   # ec/blkdat.f DATA HT1
const _SPR_HT2_EC = Float32[-10.674, -8.247, -9.003, -10.482, -8.391, -10.482, -8.296, -9.041, -9.042, -9.741, -13.24, -6.7145, -13.801, -13.801, -15.45, -10.482, -13.801, -13.497, -13.576, -6.326, -6.326, -8.792, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -13.576, -6.7145, -13.576]   # ec/blkdat.f DATA HT2

@inline _spr_lin(prem::Float32, d::Float32, lim::Float32, a::Float32, b::Float32) =
    d < lim ? prem * ((a - b * d) / 100f0) : 0f0                      # IF(DSTMP.LT.lim) PREM*((a-b*DSTMP)/100.) ELSE 0
@inline function essprt_west(v::Symbol, issp::Integer, prem::Float32, d::Float32)::Float32
    if v === :wcpn || v === :op
        issp == 17 && return _spr_lin(prem, d, 216.7f0, 93.2669f0, 0.4303f0)
        issp == 22 && return _spr_lin(prem, d, 25.9f0, 99.9999f0, 3.8462f0)
        v === :wcpn && issp == 24 && return prem * 0.70f0
        v === :op && issp == 24 && return prem * 0.90f0
        issp in (21, 23, 25, 27, 28, 34, 36, 37) && return prem * 0.90f0
        issp == 35 && return prem * 0.70f0
        issp == 33 && return prem * 0.40f0
        return prem * 1f0
    elseif v === :caoc
        issp == 24 && return prem * 0.40f0
        issp in (26, 27, 33) && return prem * 0.50f0
        issp == 28 && return _spr_lin(prem, d, 27.1f0, 70.7857f0, 2.6071f0)
        (29 <= issp <= 32 || issp == 34 || 37 <= issp <= 39 || issp in (42, 45, 46, 48)) && return prem * 0.90f0
        issp in (35, 40, 47) && return prem * 0.80f0
        issp == 36 && return _spr_lin(prem, d, 25.9f0, 99.9999f0, 3.8462f0)
        issp == 41 && return d < 8f0 ? prem * 0.8f0 : prem * 0.5f0
        issp == 43 && return prem * 0.70f0
        issp == 50 && return _spr_lin(prem, d, 216.7f0, 93.2669f0, 0.4303f0)
        return prem * 1f0
    elseif v === :ws
        issp == 23 && return _spr_lin(prem, d, 216.7f0, 93.2669f0, 0.4303f0)
        issp in (28, 29, 33) && return prem * 0.50f0
        issp == 30 && return _spr_lin(prem, d, 27.1f0, 70.7857f0, 2.6071f0)
        (issp in (31, 32, 34, 35) || 37 <= issp <= 40) && return prem * 0.90f0
        return prem * 1f0
    elseif v === :ec
        issp == 22 && return _spr_lin(prem, d, 25.9f0, 99.9999f0, 3.8462f0)
        issp in (23, 29) && return prem * 0.70f0
        issp in (20, 21, 24, 25, 27, 28, 30) && return prem * 0.90f0
        return prem * 1f0
    elseif v === :bc                                                     # vstrp/essprt.f: no CASE('BC') ⇒ DEFAULT
        return prem * 1f0
    else # :ak (estb/essprt.f:40-68)
        (issp == 14 || issp == 15) && return _spr_lin(prem, d, 25.9f0, 99.9999f0, 3.8462f0)
        if issp == 16 || issp == 17
            return d < 6f0 ? prem * 0.92f0 : (d < 9f0 ? prem * (-0.13333f0 * d + 1.70f0) : prem * 0.50f0)
        elseif issp == 18 || issp == 20
            return d < 6.25f0 ? prem * 0.39f0 : (d < 8.75f0 ? prem * 0.32f0 : prem * 0.25f0)
        end
        (issp == 21 || issp == 22) && return prem * 0.90f0
        return prem * 1f0
    end
end
@inline function nsprec_west(v::Symbol, issp::Integer, d::Float32)::Int
    nint(x) = floor(Int, x + 0.5f0)
    two(d)   = d < 5f0 ? 1 : (d <= 10f0 ? nint(0.2f0 * d) : 2)            # NINT(0.2*DSTMP), 2 above 10"
    three(d) = d < 5f0 ? 1 : (d <= 10f0 ? nint(-1f0 + 0.4f0 * d) : 3)     # NINT(-1+0.4*DSTMP), 3 above 10"
    if v === :wcpn || v === :op
        issp == 26 && return 2
        (issp == 28 || issp == 34) && return two(d)
        (issp in (17, 21, 23, 25, 27, 36) || (v === :op && issp == 24)) && return three(d)
        return 1
    elseif v === :caoc
        ((26 <= issp <= 33) || issp in (35, 39, 40)) && return two(d)
        issp in (34, 37, 38, 42, 45, 48, 50) && return three(d)
        issp == 44 && return 2
        return 1
    elseif v === :ws
        issp == 36 && return 2
        ((28 <= issp <= 33) || issp == 39) && return two(d)
        issp in (23, 34, 35, 37, 38, 40) && return three(d)
        return 1
    elseif v === :ec
        issp in (20, 21, 24, 27) && return three(d)
        (issp == 25 || issp == 28) && return two(d)
        issp == 26 && return 2
        return 1
    elseif v === :bc                                                     # vstrp/essprt.f NSPREC: no CASE('BC') ⇒ DEFAULT 2
        return 2
    else # :ak — estb/essprt.f:171-185 (the middle band is DSTMP.LT.10.0)
        (issp == 18 || issp == 20) && return d < 5f0 ? 1 : (d < 10f0 ? nint(-1f0 + 0.4f0 * d) : 3)
        issp == 19 && return 2
        return 1
    end
end
@inline function sprtht_west(v::Symbol, issp::Integer, si::Float32, iag::Integer)::Float32
    a = Float32(iag)
    if v === :wcpn || v === :op
        (issp == 17 || issp == 21 || (23 <= issp <= 27) || (33 <= issp <= 37)) && return (0.1f0 + si / 100f0) * a
        issp == 28 && return (0.1f0 + si / 300f0) * a
        issp == 22 && return (0.1f0 + si / 20f0) * a
    elseif v === :caoc
        (issp == 24 || (26 <= issp <= 48)) && return (0.1f0 + si / 50f0) * a
    elseif v === :ws
        (issp == 23 || (28 <= issp <= 40)) && return (0.1f0 + si / 50f0) * a
    elseif v === :ak
        (14 <= issp <= 22) && return (0.1f0 + si / 100f0) * a
    end                                                                  # BC: no CASE('BC') ⇒ default                                                                  # EC: CASE(99999) only ⇒ default
    return 0.5f0 + 0.5f0 * a
end
@inline function west_sprout_dbh(s::StandState, v::Symbol, issp::Integer, ht::Float32)::Float32
    ht > 4.5f0 || return 0.1f0
    # BC: COMMON HT1/HT2 as canada/bc becset.f leaves them (BEC-zone Wykoff), the same arrays cratet.f's dub reads.
    v === :bc && return let (h1, h2) = bc_ht_coefs(s)
        ax = s.calib.ht_dbh_iabflg[issp] == 1 ? h1[issp] : s.calib.ht_dbh_aa[issp]
        d = (h2[issp] / (flog(ht - 4.5f0) - ax)) - 1f0
        d < 0.1f0 ? 0.1f0 : d
    end
    h1, h2 = v === :wcpn ? (s.variant isa PacificNorthwest ? (_SPR_HT1_PN, _SPR_HT2_PN) : (_SPR_HT1_WC, _SPR_HT2_WC)) :
             v === :op ? (_SPR_HT1_OP, _SPR_HT2_OP) : v === :caoc ? (_SPR_HT1_CA, _SPR_HT2_CA) :
             v === :ws ? (_SPR_HT1_WS, _SPR_HT2_WS) : v === :ec ? (_SPR_HT1_EC, _SPR_HT2_EC) : (_SPR_HT1_AK, _SPR_HT2_AK)
    bx = h2[issp]
    ax = s.calib.ht_dbh_iabflg[issp] == 1 ? h1[issp] : s.calib.ht_dbh_aa[issp]
    d = (bx / (flog(ht - 4.5f0) - ax)) - 1f0
    return d < 0.1f0 ? 0.1f0 : d
end
_west_sprout_kind(v) = (v isa WestCascades || v isa PacificNorthwest) ? :wcpn : v isa Olympic ? :op :
                       (v isa CentralCalifornia || v isa OregonCoast) ? :caoc : v isa WestSierra ? :ws :
                       v isa EastCascades ? :ec : v isa SoutheastAlaska ? :ak :
                       v isa BritishColumbia ? :bc : :none   # BC: metric/strp/esuckr.f + vstrp/essprt.f (blkdat ISPSPE 11,12,13,15)

"""
    esuckr!(s; fint) -> Bool

Stump/root-sprout regeneration (ESUCKR, esuckr.f:156-349). For each cut record logged
by `_log_cut!` this cycle (a sprouting species, in removal order) create its sprouts:
`nsprec_sn` gives the number of sprout records, `essprt_sn` the survival-adjusted
carried TPA, `sprtht_sn` the height (× HMULT, plus a clamped `BACHLO(0,0.5)` `:estab`
deviation scaled by HT/5.5), and `sprout_dbh` the Wykoff DBH. New records carry
`IMC=2`, `ICR=70`, `ABIRTH=ISHAG`, and `PROB = PREM·SMULT`.

Runs in the ESNUTR phase (GRADD order, esnutr.f:113) *before* `establish!` — both draw
the `:estab` stream, and ESUCKR consumes it first. Gated on LSPRUT; a no-op when
sprouting is off or nothing was cut, so the default (LSPRUT off) path is untouched.
SMULT/HMULT come from the SPROUT activities dated in this cycle (esuckr.f:96-150), 1 without one.
"""
function esuckr!(s::StandState; fint::Float32 = 5f0)::Bool
    (s.control.lsprut && !isempty(s.control.cut_log)) || return false
    # the SPROUT activities (450) of this cycle: (species code, SMULT, HMULT, lower DBH, upper DBH) (esuckr.f:99-150)
    ovr = NTuple{5,Float32}[s.control.schedule[i].params[1:5] for i in _esnutr_opfind(s, Int32(450), Int(s.control.cycle) + 1)]
    t = s.trees; coef = s.coef
    # IFORDI = KODFOR÷100 (forkod.f:183) — the 3-digit district index the special-forest gate (809/810/905/908)
    # keys on, NOT the 5-digit KODFOR. (forkod's SELECT CASE remaps a few non-canonical aliases, e.g. 7207→809;
    # those rare cases would need the full forkod port — see INDEX.) snt01=80106 ⇒ IFORDI=801 (not special).
    isefor = Int(s.plot.user_forest_code) ÷ 100
    # sn/forkod.f CASE (905,908) sets ISEFOR=0 (every 905xx/908xx collapses into it), so essprt.f's 905/908 test never fires
    (s.variant isa Southern && isefor in (905, 908)) && (isefor = 0)
    icyc = Int(s.control.cycle) + 1   # FVS ICYC (1-based) of this cycle — ESNUTR runs inside GRADD of cycle ICYC
    ne = s.variant isa Northeast     # NE ESUCKR (NSPREC/ESSPRT NE tables + SPRTHT/Wykoff DBH) vs SN model
    cs = s.variant isa CentralStates # CS ESUCKR (cs/essprt.f CASE('CS') tables; structure == NE, aspen=sp76)
    ls = s.variant isa LakeStates    # LS ESUCKR (ls/essprt.f CASE('LS','ON') tables; structure == NE/CS, aspen=sp41)
    on = s.variant isa Ontario       # ON ESUCKR (canada/on/esuckr.f == LS logic): ESSPRT/SPRTHT/ESASID share CASE('LS','ON')
                                     # (aspen PT = sp41), but NSPREC has no 'ON' case ⇒ CASE DEFAULT NMSPRC=2 for every species,
                                     # and the sprout DBH inverts ON's own HT1/HT2 Wykoff curve (canada/on/blkdat.f)
    ls = ls || on
    cr = s.variant isa CentralRockies # CR ESUCKR (cr/essprt.f CASE('CR') tables; aspen=sp20)
    tt = s.variant isa Teton          # TT ESUCKR (tt/essprt.f CASE('TT') tables; aspen=sp6, sprouters {6,13,14,15})
    ut = s.variant isa Utah           # UT ESUCKR (canonical = strp/esuckr.f + vstrp/essprt.f CASE('UT'); aspen=sp6)
    so = s.variant isa SouthCentralOregon # SO ESUCKR (so/essprt.f CASE('SO'); aspen=sp24, sprouters {20:29,31})
    nc = s.variant isa Klamath        # NC ESUCKR (nc essprt.f CASE('NC') tables; sprouters {5,7,8,12}; no aspen)
    ci = s.variant isa CentralIdaho   # CI ESUCKR (vestb/essprt.f CASE('CI'); aspen=sp13, sprouters {12,13,17})
    ie = s.variant isa InlandEmpire   # IE ESUCKR (ie/essprt.f CASE('IE'); aspen=sp18, sprouters {17,18,19,20,21})
    em = s.variant isa EasternMontana # EM ESUCKR (em/essprt.f CASE('EM'); aspen=sp12, sprouters {11:17})
    bm = s.variant isa BlueMountains  # BM ESUCKR (bm essprt.f CASE('BM'); aspen=sp15, sprouters {13,15,16})
    wv = _west_sprout_kind(s.variant) # PN/WC/OP/CA/OC/WS/EC (strp essprt.f) and AK (estb essprt.f) tables
    west = wv !== :none
    # NE/CS aspen suckering (ASSPTN, essprt.f:1228): each aspen sprout's TPA depends on the TOTAL cut-aspen
    # BA/TPA (estump.f:110-111, summed over ALL cut aspen records). Accumulate up front (ESASID=49 NE / 76 CS).
    asp_idx = ne ? 49 : cs ? 76 : ls ? 41 : cr ? 20 : (tt || ut) ? 6 : so ? 24 : ie ? 18 : ci ? 13 : em ? 12 : bm ? 15 :
              (wv === :wcpn || wv === :op || wv === :ec) ? 26 : wv === :caoc ? 44 : wv === :ws ? 36 : wv === :ak ? 19 : wv === :bc ? 12 : -1 # ESASID(VAR) aspen species index
    asbar = 0f0; astpar = 0f0
    if ne || cs || ls || cr || tt || ut || so || ie || ci || em || bm || west
        @inbounds for rec in s.control.cut_log
            Int(rec.species) == asp_idx || continue
            astpar += rec.prem
            asbar += 0.0054542f0 * rec.prem * fpow(rec.dstmp, 2f0)   # estump.f:111 DBH**2. = powf
        end
    end
    # UT sprouter species are already gated upstream (cuts.jl only pushes :is_sprouting==1 records to cut_log),
    # so every cut_log record here is a genuine UT sprouter; no per-record species gate needed below.
    created = false
    # esnutr.f:113-118: room for the sprouts — IF (ITRN+ITRNRM > MAXTRE) ESCPRS(MAX(MAXTRE−ITRNRM, NCLAS)), NCLAS =
    # INT(MAXTRE·0.4) (esnutr.f:35).
    itrnrm = length(s.control.cut_log); maxtre = length(t.dbh)
    tr = dbg(s, "ESUCKR"); tr0 = dbg(s, "ESNUTR"); vcd = variant_code(s.variant); met = _metric_estab(s.variant) ? " " : ""
    rd_estb_sync!(s)                                   # records an earlier ESTAB booked keep their RDESTB entry
    # The IND1 gradd.f:192 DENSE walked (BAAA/OVER for the ESTAB that follows): the SPESRT below re-sorts it. Not kept
    # across the room ESCPRS (the records it merges no longer index that DENSE).
    _dense_ind1 = (itrnrm >= 1 && t.n + itrnrm <= maxtre) ? collect(_ind1_order(s)) : Int32[]
    if itrnrm >= 1 && t.n == 0                         # that DENSE had no tree: BAAA, OVER, BA, AVH and RMSQD are 0 for ESTAB, not those of the sprouts
        s.estab.dense_snap = EstabDenseSnap(Int32[], Float32[], Float32[], Int32[], Int32[], 0f0, 0f0, 0f0,
                                            s.variant isa Northeast ? zeros(Float32, 50) : Float32[], s.variant isa Olympic ? zeros(Float32, length(s.density.point_ba)) : Float32[])
    end
    t.n + itrnrm > maxtre && escprs!(s, max(maxtre - itrnrm, trunc(Int, Float32(maxtre) * 0.4f0)); rank = 115, debug = tr0)
    tr && rpt(s, string("('", met, "IN ESUCKR: OPTS NTODO,ITRNRM=',I2,2X,", _estb_build(s.variant) ? "I2)" : "I4)"), length(ovr), itrnrm)
    mxrr = _rdescp(s)                                  # esuckr.f:193 RDESCP(MAXTRE, MXRR)
    # esuckr.f:84-90 COUNTR/TPASUM/HTAVE (per sprouting-species position ISPSTO — ESTUMP's first ISPSPE match, ISPSPE ascending
    # ⇒ species order) and TPATOT, for the sprout report (:355-379, DBSSPRT).
    _srpt = (s.control.dbs_regrepts || rpt_on(s)) ? (zeros(Float32, MAXSP), zeros(Float32, MAXSP), zeros(Float32, MAXSP), Ref(0f0)) : nothing
    @inbounds for (irm, rec) in enumerate(s.control.cut_log)
        prem = rec.prem
        tr && !_estb_build(s.variant) && rptl(s, "I,ITRNRM,DSTMP,PREM= ", irm, itrnrm, rec.dstmp, prem)
        prem < 0.001f0 && continue                     # esuckr.f:170
        issp = Int(rec.species); dstmp = rec.dstmp
        ishag = Int(rec.ishag); iplot = Int(rec.plot)
        tr && rpt(s, string("('", met, "IN ESUCKR: I=',I5,'; IPLOT=',I5,'; ISSP=',I5,'; ICL=',I5,'; PREM=',F6.2)"), irm, min(iplot, 9999), issp, _estump_icl(dstmp), prem)
        # SPROUT keyword multipliers, looked up by the PARENT species + stump DBH (esuckr.f:197-205, DO 450):
        # default 1/1, then each matching activity (species match AND DSTMP ∈ [dmin,dmax)) overwrites; last wins.
        smult = 1f0; hmult = 1f0
        @inbounds for (code, sm, hm, dmn, dmx) in ovr
            matched = code > 0f0 ? (Int(code) == issp) :
                      code == 0f0 ? true :
                      (let g = -Int(code); 1 <= g <= length(s.control.sp_groups) && (Int32(issp) in s.control.sp_groups[g]) end)
            (matched && dstmp >= dmn && dstmp < dmx) && (smult = sm; hmult = hm)
        end
        tr && rptl(s, "IT,ISPSTO,DSTMP,ISSP,SMULT= ", length(ovr) + 1, _ispsto(s, issp), dstmp, issp, smult)
        smult <= 0f0 && continue                       # esuckr.f:211 — SMULT≤0 ⇒ no sprouts for this stump
        # NE and SN share the ESUCKR structure: NUMSPR=NSPREC records, each PREM reduced by ESSPRT survival
        # (both VARACD-branched in essprt.f). NE uses its own CASE('NE') tables (nsprec_ne / essprt_ne); SN
        # uses nsprec_sn / essprt_sn. Aspen (NE ESASID=49 and the other variants' asp_idx) goes through ASSPTN below.
        numspr = on ? 2 : ne ? nsprec_ne(issp, dstmp) : cs ? nsprec_cs(issp, dstmp) : ls ? nsprec_ls(issp, dstmp) : cr ? nsprec_cr(issp, dstmp) : tt ? nsprec_tt(issp, dstmp) : ut ? nsprec_ut(issp, dstmp) : so ? nsprec_so(issp, dstmp) : nc ? nsprec_nc(issp, dstmp) : ie ? nsprec_ie(issp, dstmp) : ci ? nsprec_ci(issp, dstmp) : em ? nsprec_em(issp, dstmp) : bm ? nsprec_bm(issp, dstmp) : west ? nsprec_west(wv, issp, dstmp) : nsprec_sn(issp, dstmp)
        tr && rptl(s, string(met, "AFTER NSPREC NUMSPR = "), numspr)
        # NE/CS aspen: ASSPTN replaces PREM with the Crouch-polynomial sucker TPA (per cut aspen) BEFORE
        # ESSPRT (esuckr.f:225-228). SPA = poly(ISHAG) clamped [2608,30125], scaled by cut-aspen BA/198.
        if (ne || cs || ls || cr || tt || ut || so || ie || ci || em || bm || west) && issp == asp_idx && astpar > 0f0
            rshag = Float32(ishag)
            spa = 40100.45f0 - 3574.02f0 * fpow(rshag, 2f0) + 554.02f0 * fpow(rshag, 3f0) -   # essprt.f:1278-1279 RSHAG**2.0 … = powf
                  3.5208f0 * fpow(rshag, 5f0) + 0.011797f0 * fpow(rshag, 7f0)
            spa = clamp(spa, 2608f0, 30125f0) * asbar / 198f0
            prem = (prem / (astpar * 2f0)) * spa
        end
        if tr
            rptl(s, string(met, "AFTER ASSPTN INDXAS,ASPRTR= "), asp_idx < 0 ? 9999 : asp_idx, issp == asp_idx ? prem : 0f0)
            rptl(s, "CALLING ESSPRT VARACD,ISSP,NUMSPR,PREM,  DSTMP= ", vcd, issp, numspr, prem, dstmp)
        end
        prem = ne ? essprt_ne(issp, prem, dstmp) :
               cs ? essprt_cs(issp, prem, dstmp) :
               ls ? essprt_ls(issp, prem, dstmp) :
               cr ? essprt_cr(issp, prem, dstmp) :
               tt ? essprt_tt(issp, prem, dstmp) :
               ut ? essprt_ut(issp, prem, dstmp) :
               so ? essprt_so(issp, prem, dstmp) :
               nc ? essprt_nc(issp, prem, dstmp) :
               ie ? essprt_ie(issp, prem, dstmp) :
               ci ? essprt_ci(issp, prem, dstmp) :
               em ? essprt_em(issp, prem, dstmp) :
               bm ? essprt_bm(issp, prem, dstmp) :
               west ? essprt_west(wv, issp, prem, dstmp) : essprt_sn(coef, issp, prem, dstmp, isefor)
        tr && rptl(s, "AFTER ESSPRT PREM= ", prem)
        prem < 0.001f0 && (tr && rptl(s, "***NO TREE RECORD CREATED***"); continue)      # esuckr.f:170/244
        si = s.plot.sp_site_index[issp]                # SITEAR(ISSP)
        sp2 = s.species.code2[issp]      # 2-char alpha code (for CWCALC)
        prob = prem * smult                            # PROB(ITRN)
        for _ in 1:numspr
            # esuckr.f:252-256: a full list (ITRN ≥ MXRR) is compressed to MAX(ITRNRM−I, INT(MXRR·0.7)) before the record
            # is added (LS 21863944010661 SIMFIRE: 1404 fire-killed sprouting records fill 3000 twice ⇒ two COMPRESS to 2100).
            # (RDCMPR inside that ESCPRS merges the sprouts booked so far — sized here without RDESTB: rd_sprout_sync!)
            t.n >= mxrr && (rd_sprout_sync!(s); escprs!(s, max(itrnrm - irm, trunc(Int, Float32(mxrr) * 0.70f0)); rank = 116, debug = tr))
            n = t.n + 1; n + Int(t.ndead) > length(t.dbh) && break    # list-overflow guard (the t.n+1…t.n+ndead dead block)
            t.n = n
            # height: SPRTHT × HMULT + clamped BACHLO(0,0.5,ESRANN) deviation (× HT/5.5). NE & SN share the
            # SPRTHT formula but differ in the per-variant sprouting-species set (and the DBH coef columns).
            tr && rptl(s, string(met, "BEFORE SPRTHT VARACD,ISSP,SI,ISHAG= "), vcd, issp, si, ishag)
            ht = (ne ? sprtht_ne(issp, si, ishag) :
                  cs ? sprtht_cs(issp, si, ishag) :
                  ls ? sprtht_ls(issp, si, ishag) :
                  cr ? sprtht_cr(issp, si, ishag) :
                  tt ? sprtht_tt(issp, si, ishag) :
                  ut ? sprtht_ut(issp, si, ishag) :
                  so ? sprtht_so(issp, si, ishag) :
                  nc ? sprtht_nc(issp, si, ishag) :
                  ie ? sprtht_ie(issp, si, ishag) :
                  ci ? sprtht_ci(issp, si, ishag) :
                  em ? sprtht_em(issp, si, ishag) :
                  bm ? sprtht_bm(issp, si, ishag) :
                  west ? sprtht_west(wv, issp, si, ishag) : sprtht_sn(issp, si, ishag))
            tr && rptl(s, string(met, "AFTER SPRTHT HTI= "), ht)
            ht *= hmult
            randev = 0f0
            while true
                randev = bachlo(s.rng, 0f0, 0.5f0; stream = :estab)
                -1f0 <= randev <= 1f0 && break
            end
            ht += randev * ht / 5.5f0
            dbh = on ? on_sprout_dbh(s, issp, ht) :
                  (ne || cs || ls || s.variant isa Southern) ? eastern_sprout_dbh(s, issp, ht) :   # strp/esuckr.f:296-307
                  cr ? ie_em_sprout_dbh(s, issp, ht) :   # cr/esuckr.f:296-307 AX=HT1 (IABFLG=1) else the cratet AA fit
                  tt ? tt_sprout_dbh(s, coef, issp, ht) :
                  ut ? tt_sprout_dbh(s, coef, issp, ht) :
                  so ? ie_em_sprout_dbh(s, issp, ht; ht1 = coef_col(coef, :sprout_ht1), ht2 = coef_col(coef, :sprout_ht2)) :  # so/blkdat HT1/HT2
                  nc ? ie_em_sprout_dbh(s, issp, ht) :   # strp/esuckr.f:296-307, nc/blkdat HT1/HT2
                  (ie || em || bm) ? ie_em_sprout_dbh(s, issp, ht) :
                  ci ? ie_em_sprout_dbh(s, issp, ht; ht1 = CI_BLK_HT1, ht2 = CI_BLK_HT2) :   # estb/esuckr.f:296-307 (ci/blkdat.f HT1/HT2)
                  west ? west_sprout_dbh(s, wv, issp, ht) : sprout_dbh(coef, issp, ht)  # UT ht-dbh = Wykoff BX/(ln(HT-4.5)-AX)-1 (strp/esuckr.f:303), same form as TT
            # CWCALC's CR arg is the dummy CRDUM=1.0 (esuckr.f:317), NOT the record's ICR=70 (that is the
            # discarded 6th arg IICR, cwcalc.f). Passing 70 inflated sprout CrWidth by cr_coef·69 for Bechtold spp.
            dbg_any(s) && dbg_cwcalc!(s, issp, dbh)
            cw = cwcalc_crwdth(s, issp, dbh, ht, 1f0)    # CRWDTH(ITRN)=CW (esuckr.f:314-316) — CWCALC, not CWEQN; western ⇒ variant cwcalc
            # tree-record initialization (esuckr.f:258-343)
            t.mort_code[n]   = Int32(2)                # IMC = 2 (sprout regeneration)
            t.species[n]     = Int32(issp)
            t.plot_id[n]     = Int32(iplot)
            t.tpa[n]         = prob
            t.dbh[n]         = dbh
            t.height[n]      = ht
            t.crown_pct[n]   = Int32(70)               # ICR
            t.crown_ratio[n] = 0f0                     # PCT=0 (esuckr.f:320)
            t.crown_width[n] = cw
            t.iestat[n] = Int32(0)                  # esuckr.f:330 IESTAT(ITRN)=0 (slot may be reused)
            t.zrand[n] = -999f0                     # esuckr.f:347 ZRAND(ITRN)=-999.
            t.norm_ht[n]     = Int32(0)
            t.trunc[n]       = Int32(0)
            t.birth_age[n]   = Float32(ishag)          # ABIRTH
            # IDTREE=10000000+ICYC*10000+ITRN (esuckr.f:332) ⇒ TreeList "ES<ICYC><ITRN>" (MEASURED FVSem_g16
            # 888512560290487 simfire: the cycle-2 fire's aspen suckers are ES020037…, jl wrote ES010037…)
            t.tree_id[n]     = Int32(10000000 + icyc * 10000 + n)
            t.sort_key[n]    = Float64(n)
            # zero the carried-over fields (the slot may hold a previously-deleted record)
            t.diam_growth[n] = 0f0; t.ht_growth[n] = 0f0; zero_prev!(t, n)
            t.cuft_vol[n]    = 0f0; t.merch_cuft_vol[n] = 0f0
            t.saw_cuft_vol[n] = 0f0; t.bdft_vol[n] = 0f0
            # HT2TD(ITRN,·) is never written by esuckr.f (strp, estb): the slot keeps the 0 of the last VOLS (vols.f:86-104; MEASURED
            # FVSoc_tiered 24061836010900) or, after an ESCPRS of this ESUCKR, what the TREDEL swap left there (MEASURED FVSls_up
            # 1536031362290487, three SIMFIREs: 2052 QA suckers with Ht2TDCF up to 71 ft on 1.9 inch stems).
            t.merch_top_cf[n] = t.stale_ht2cf[n]; t.merch_top_bf[n] = t.stale_ht2bf[n]
            t.defect[n]      = Int32(0); t.special[n] = Int32(0)
            t.cut_code[n]    = t.stale_cut[n]      # KUTKOD(ITRN) is not set: the slot's old code
            t.cull[n]        = 0f0; t.decay_code[n] = Int32(0); t.woodland_stems[n] = Int32(0)
            zero_fiavbc_bio!(t, n)   # estab.f:1216-1224 / esuckr.f: ABVGRD_BIO … FOLI_CARB, CARB_FRAC = 0
            t.old_random[n]  = 0f0; t.old_crown_pct[n] = 0f0
            # esuckr.f:321-328 WK1=WK2=WK4=0 + MISPUTZ(ITRN,0): a reused slot must not carry the deleted record's
            # prior-DG / MortPA (FVS_TreeList MortPA of the birth year is 0) / HTIMLT / mistletoe rating.
            t.dg_prev[n] = 0f0; t.wk1[n] = 0f0; t.mort_pa[n] = 0f0; t.htimlt[n] = 0f0; t.dmr[n] = Int32(0)
            dbg_any(s) && _tr_misput(s, true)     # MISPUTZ(ITRN,0)
            if _srpt !== nothing                       # esuckr.f:349-352
                _srpt[1][issp] += 1f0; _srpt[2][issp] += prob; _srpt[4][] += prob; _srpt[3][issp] += ht
            end
            created = true
        end
    end
    _srpt === nothing || esuckr_report!(s, _srpt...)
    # ESUCKR consumes the whole removed-tree pool this cycle and resets ITRNRM=0 (esuckr.f:380), so the
    # sprout records are one-shot. cuts! clears the log at cycle start, but only when a thin actually runs
    # (it returns early with no scheduled cuts). A FIRE appends fire-kill records (fmburn.jl) even in a
    # cut-free cycle — without this reset those persist and RE-sprout every subsequent cycle. Clear here so
    # the pool is drained exactly once, matching FVS.
    empty!(s.control.cut_log)
    rd_sprout_sync!(s)                                 # ESUCKR never calls RDESTB (rd_sprout_sync!)
    # esnutr.f:119-125 (every variant build): after ESUCKR, whenever ITRNRM>=1, "IREC1=ITRN; CALL SPESRT TO
    # REESTABLISH THE SPECIES ORDER SORT" — LNKCHN/SETUP relist each species in ASCENDING physical record order,
    # discarding the post-TRIPLE REASS lineage interleave. The next cycle's DGDRIV/DGSCOR (and DENSE) walk that
    # IND1, so the stale lineage key hands each tree another tree's BACHLO draw (SN 238813815010854 thinbba cyc-3
    # WN records drew in order 3,1,4,5,2,6 vs live 1..6; ON ont_sm THINBTA 2014 cycle-3 DGSCOR visits PJ 2,3,4,8,…).
    # MEASURED FVSci_up forest 117 SIMFIRE 2000 + AUTALLY (aspen sprouts ⇒ this SPESRT): the 2009 tally's point-8 BAAA
    # sums species 13 in the lineage order 724,220,725,410,63,… = 200.683624; the post-SPESRT ascending walk gives
    # 200.683594 ⇒ ESTOCK PN/PROB1 1 ULP ⇒ the point's regen TPA 1 ULP.
    isempty(_dense_ind1) || (s.estab.dense_ind1 = _dense_ind1)
    spesrt_reorder!(t)
    created && compute_density!(s)
    return created
end

"""
    esuckr_report!(s, countr, tpasum, htave, tpatot)

The sprout report of ESUCKR (strp|estb/esuckr.f:355-379, metric/strp/esuckr.f the per-hectare form), IPRINT ≠ 0: per
sprouting species with TPASUM > 0 (species order) HTAVE = HTAVE/(COUNTR+1e-5), WTAVEHT += HTAVE·TPASUM and a DBSSPRT
row (NINT(TPASUM), HTAVE); then the "ALL" row (NINT(TPATOT), WTAVEHT/TPATOT). Year = IY(ICYC+1).
"""
function esuckr_report!(s::StandState, countr, tpasum, htave, tpatot::Base.RefValue{Float32})
    c = s.control
    c.es_iprint != 0 || return
    db = c.dbs_regrepts; lines = Tuple{Int,Float32,Float32}[]
    met = s.variant isa BritishColumbia || s.variant isa Ontario
    acr = 0.4046945f0; ftm = 0.3048f0                  # METRIC.F77 ACRtoHA, FTtoM
    iyear = Int(cycle_year_at(c, Int(c.cycle) + 1)) - 1
    wt = 0f0; tt = tpatot[]
    for i in eachindex(tpasum)
        h = htave[i] / (countr[i] + 0.00001f0)
        tpasum[i] > 0f0 || continue
        wt = h * tpasum[i] + wt
        tp, hh = met ? (tpasum[i] / acr, h * ftm) : (tpasum[i], h)
        push!(lines, (i, tp, hh))
        db && push!(c.regen_rows, (:sprout, (sp = i, iyear = iyear, tpa = Int(round(tp, RoundNearestTiesAway)), ht = hh)))
    end
    wt = tt == 0f0 ? 0f0 : wt / tt                     # strp/esuckr.f:369-373
    tp, hh = met ? (tt / acr, wt * ftm) : (tt, wt)
    mr_sprout_report!(s, iyear, lines, tp)
    db && push!(c.regen_rows, (:sprout, (sp = 0, iyear = iyear, tpa = Int(round(tp, RoundNearestTiesAway)), ht = hh)))
    return
end
