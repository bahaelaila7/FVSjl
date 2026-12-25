# =============================================================================
# engine/htdbh_calibration.jl — NOHTDREG (LHTDRG=.TRUE.) for the variants whose default is the inventory HTDBH curve:
# AK, CA, EC, NC, OC, ON, OP, PN, SO, WC. <v>/cratet.f fits the Wykoff intercept AA from three or more measured heights
# (IABFLG=0); the missing-height dub, REGENT and the sprout DBH then use EXP(AA+HT2/(D+1))+4.5 instead of HTDBH.
# The other variants carry their own dubs (engine/volume.jl dub_missing_heights!).
# =============================================================================

"COMMON HT1/HT2 (<v>/blkdat.f) of a variant that defaults to the inventory HTDBH curve; nothing for the others."
function inventory_wykoff_ht12(s::StandState)
    v = s.variant
    (v isa CentralCalifornia || v isa OregonCoast) && return (_SPR_HT1_CA, _SPR_HT2_CA)   # ca/ and oc/blkdat.f are equal
    v isa Olympic && return (_SPR_HT1_OP, _SPR_HT2_OP)
    v isa PacificNorthwest && return (_SPR_HT1_PN, _SPR_HT2_PN)
    v isa WestCascades && return (_SPR_HT1_WC, _SPR_HT2_WC)
    v isa EastCascades && return (_SPR_HT1_EC, _SPR_HT2_EC)
    v isa SoutheastAlaska && return (AK_HT1, AK_HT2)
    v isa Ontario && return (ON_HT1, ON_HT2)
    v isa Klamath && return (coef_col(s.coef, :ht1), coef_col(s.coef, :ht2))
    v isa SouthCentralOregon && return (coef_col(s.coef, :sprout_ht1), coef_col(s.coef, :sprout_ht2))
    return nothing
end

"True when species `sp` uses the fitted Wykoff intercept (LHTDRG and IABFLG=0)."
@inline ht_calibrated(s::StandState, sp::Integer) = s.control.ht_drag_sp[sp] && s.calib.ht_dbh_iabflg[sp] == 0

"(DK, DKK) of a calibrated species in REGENT: Wykoff DBH at the grown height `hk` and at the start height `h` (D if ≤4.5)."
@inline function calibrated_dk_dkk(s::StandState, sp::Int, d::Float32, h::Float32, hk::Float32,
                                   bx::Float32 = inventory_wykoff_ht12(s)[2][sp])
    ax = s.calib.ht_dbh_aa[sp]
    dk = (bx / (flog(hk - 4.5f0) - ax)) - 1f0
    dkk = h <= 4.5f0 ? d : (bx / (flog(h - 4.5f0) - ax)) - 1f0
    return (dk, dkk)
end

# Species whose HT1/HT2 apply from 5" up (<v>/cratet.f, the loop that sums SUMX); 3" for all others.
const _EC_WC_SPECIES = Set([11, 13, 14, 15, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 32])  # ec/cratet.f:336
const _SO_WC_SPECIES = Set([15, 19, 20, 21, 22, 23, 25, 26, 28, 29, 30, 31, 33])                          # so/cratet.f:295
@inline function ht_fit_min_dbh(v, sp::Int)::Float32
    (v isa WestCascades || v isa PacificNorthwest || v isa Olympic || v isa SoutheastAlaska) && return 5f0
    v isa EastCascades && return sp in _EC_WC_SPECIES ? 5f0 : 3f0
    v isa SouthCentralOregon && return sp in _SO_WC_SPECIES ? 5f0 : 3f0
    v isa BlueMountains && return (sp == 13 || sp == 14 || sp == 16 || sp == 18) ? 5f0 : 3f0              # bm/cratet.f:315
    return 3f0
end

# so/blkdat.f:368-446 HTT2(ISPC,JCR) by crown class for the SORNEC-11 species (1:8,10,12,13,32); 0.0 for every other
# species. so/cratet.f:289 fits AA with HTT2 for EVERY species, so the others are fitted with BX=0.
const _SO_HTT2_SP = Dict{Int,NTuple{9,Float32}}(
    1  => (-9.1437, -9.1437, -9.1437, -9.1437, -9.1437, -9.1437, -10.2263, -10.2263, -10.2263),
    2  => (-13.3096, -13.3096, -13.3096, -13.3096, -13.3096, -13.3096, -13.3096, -13.3096, -13.3096),
    3  => (-9.9304, -9.9304, -9.9304, -12.7011, -12.7011, -12.7011, -12.0763, -12.0763, -12.0763),
    4  => (-9.6402, -9.6402, -9.6402, -11.4936, -11.4936, -11.4936, -11.4936, -10.8669, -10.8669),
    5  => (-11.7015, -11.7015, -11.7015, -11.7015, -11.7015, -11.7015, -11.7015, -11.7015, -11.7015),
    6  => (-10.4749, -10.4749, -10.4749, -13.1891, -13.1891, -13.1891, -13.1891, -13.1891, -13.1891),
    7  => (-6.9563, -6.9563, -7.6241, -7.6241, -7.6241, -7.6241, -8.7243, -8.7243, -8.7243),
    8  => (-14.2828, -14.2828, -14.2828, -14.2828, -14.2828, -14.2828, -14.2828, -14.2828, -14.2828),
    10 => (-8.4404, -8.4404, -9.9191, -9.9191, -9.9191, -9.9191, -9.9229, -9.9229, -9.9229),
    12 => (-9.6402, -9.6402, -9.6402, -11.4936, -11.4936, -11.4936, -11.4936, -10.8669, -10.8669),
    13 => (-12.1890, -12.1890, -12.1890, -13.2189, -13.2189, -13.2189, -13.6008, -13.6008, -13.6008),
    32 => (-9.9304, -9.9304, -9.9304, -12.7011, -12.7011, -12.7011, -12.0763, -12.0763, -12.0763))
@inline so_htt2(sp::Int, jcr::Int)::Float32 = haskey(_SO_HTT2_SP, sp) ? _SO_HTT2_SP[sp][jcr] : 0f0
@inline function so_cratet_jcr(icr::Integer)::Int                       # so/cratet.f:282-288, :341-347
    icr <= 0 && return 5
    j = (Int(icr) - 1) ÷ 10 + 1
    return j > 9 ? 9 : j
end

# HTT1(ISPC,1..5) of the WC equations below 5" (wc/pn/op/ec/so blkdat.f): (const, D, CR, D², managed) by surrogate.
const _HTT1_WC = NTuple{5,Float32}[
    (1.3134, 0.3432, 0.0366, 0, 0), (1.4769, 0.3579, 0, 0, 0), (1.4769, 0.3579, 0, 0, 0), (1.4261, 0.3334, 0, 0, 0),
    (1.3526, 0.3335, 0.0367, 0, 0), (1.3526, 0.3335, 0.0367, 0, 0), (1.7100, 0.2943, 0, 0, 0.1054),
    (1.5907, 0.3040, 0, 0, 0), (1.5907, 0.3040, 0, 0, 0), (1.5907, 0.3040, 0, 0, 0), (0.9717, 0.3934, 0.0339, 0, 0.3044),
    (1.0756, 0.4369, 0, 0, 0), (0.9717, 0.3934, 0.0339, 0, 0.3044), (0.9717, 0.3934, 0.0339, 0, 0.3044),
    (1.0756, 0.4369, 0, 0, 0), (7.1391, 4.2891, -0.7150, 0.2750, 2.0393), (1.5907, 0.3040, 0, 0, 0),
    (2.3115, 0.2370, -0.0556, 0, 0.3218), (1.3608, 0.6151, 0, -0.0442, 0.0829), (1.2278, 0.4000, 0, 0, 0),
    ntuple(_ -> (0.0994f0, 4.9767f0, 0f0, 0f0, 0f0), 9)..., ntuple(_ -> (1.5907f0, 0.3040f0, 0f0, 0f0, 0f0), 4)...,
    ntuple(_ -> (0.0994f0, 4.9767f0, 0f0, 0f0, 0f0), 6)...]
@inline function _wc_small_ht(sp_wc::Int, d::Float32, icr::Integer)::Float32
    c = _HTT1_WC[sp_wc]; cr = Float32(icr <= 0 ? 40 : Int(icr))
    return (((c[1] + c[2] * d) + c[3] * cr) + (c[4] * d) * d) + c[5]
end
# EC and SO species → the WC species that carries the same HTT1 row (ec/blkdat.f:280-316, so/blkdat.f:289-333).
_ec_to_wc(sp::Int) = sp == 11 ? 19 : sp == 15 ? 7 : (sp == 13 || sp == 14 || sp == 17 || sp == 18) ? 8 : 21
_so_to_wc(sp::Int) = sp == 19 ? 19 : sp == 15 ? 7 : sp == 20 ? 8 : 21

"""
    calibrated_height_dub(s, sp, d, icr, dead, on_dens) -> Float32

The CRATET missing-height dub of a calibrated species, D > 0.1 (<v>/cratet.f DO 130 for live records, DO 145 for the
cycle-0 dead ones). The caller applies the 4.5 ft floor. `on_dens` = ON's CRATET density (`on_cratet_dead_density`).
"""
function calibrated_height_dub(s::StandState, sp::Int, d::Float32, icr::Integer, dead::Bool,
                               on_dens::NTuple{3,Float32})::Float32
    v = s.variant; ax = s.calib.ht_dbh_aa[sp]
    if v isa SouthCentralOregon
        jcr = so_cratet_jcr(icr)
        bx = haskey(_SO_HTT2_SP, sp) ? so_htt2(sp, jcr) : inventory_wykoff_ht12(s)[2][sp]
        if sp in _SO_WC_SPECIES && d < 5f0
            h = _wc_small_ht(_so_to_wc(sp), d, icr)
            # :387-388 takes EXP(H) for 19 and 20 only; the dead loop (:506-508) for ≤15, 17:20 and 30:33.
            isexp = dead ? (sp <= 15 || 17 <= sp <= 20 || 30 <= sp <= 33) : (sp == 19 || sp == 20)
            return isexp ? fexp(h) : h
        end
        sp == 10 && d < 3f0 && return 8.31485f0 + 3.03659f0 * d - 0.59200f0 * Float32(min(jcr, 7))
        return fexp(ax + bx / (d + 1f0)) + 4.5f0
    end
    bx = inventory_wykoff_ht12(s)[2][sp]
    if v isa EastCascades
        if sp in _EC_WC_SPECIES && d < 5f0                                  # ec/cratet.f:430-442
            h = _wc_small_ht(_ec_to_wc(sp), d, icr)
            return (sp == 11 || 13 <= sp <= 15 || sp == 17 || sp == 18) ? fexp(h) : h
        elseif sp == 10 && d < 3f0                                          # :451-459
            jcr = icr <= 0 ? 4 : min((Int(icr) - 1) ÷ 10 + 1, 7)
            return 8.31485f0 + 3.03659f0 * d - 0.59200f0 * Float32(jcr)
        end
    elseif v isa WestCascades || v isa PacificNorthwest || v isa Olympic
        sp == 15 && d < 4f0 && return 8.31485f0 + 3.03659f0 * d - 0.59200f0 * 6f0   # wc/cratet.f:364-367
        if d < 5f0 && (sp != 17 || dead)                                    # :346; the dead loop (:443) has no RW exception
            h = _wc_small_ht(sp, d, icr)
            return (sp <= 15 || 17 <= sp <= 20 || 30 <= sp <= 33) ? fexp(h) : h
        end
    elseif v isa Ontario
        # canada/on/cratet.f:336-354: HTONT always, HTDBH over it only for an uncalibrated species.
        return on_htont(sp, d, on_dens[1], on_dens[2], on_dens[3])
    end
    h = fexp(ax + bx / (d + 1f0)) + 4.5f0
    v isa SoutheastAlaska || return h
    return h * ((sp == 14 || sp == 21 || sp == 23) ? 0.45f0 : (sp == 22 ? 0.65f0 : 1.0f0))   # ak/cratet.f:392-399
end
