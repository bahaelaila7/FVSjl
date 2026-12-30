# =============================================================================
# fire/fuel_model.jl — dynamic surface fuel model construction (FFE chunk F5b)
#
# Ported from: bin/FVSsn_buildDir/fmcfmd2.f (FMCFMD3, the SN custom model) +
# fmgfmv.f (the dead-herb moisture split) + the FMINIT USAV/UBD/CANMHT defaults.
#
# The SN FFE does not use a static fuel model — it builds a *custom* one each fire from
# the stand's own fuels: the down-wood pools (FireState.cwd, F3), the live herb/shrub
# load (FireState.flive, F3), and the understory crown biomass (crown_biomass, F2). The
# result (loads, SAV, depth, moisture of extinction) is exactly what the Rothermel model
# (F5) consumes — so this is the keystone that ties F2+F3 into the fire behavior and
# makes the crown-biomass chunk a live input rather than an inert one.
# =============================================================================

const _FM_USAV   = (2000f0, 1800f0, 1500f0)   # USAV: dead-1hr / live-herb / live-woody SAV (fminit.f:826)
const _FM_UBD    = (0.10f0, 0.75f0)           # UBD: fuelbed bulk-density bounds (fminit.f:829)
const _FM_CANMHT = 6.0f0                       # CANMHT: understory height threshold, ft (fminit.f:147)
const _TONS_TO_LBFT2 = 0.04591f0              # tons/acre → lb/ft²

@inline _fm_algslp2(x, x1, x2, y1, y2) =       # 2-point clamped linear interpolation (ALGSLP)
    x < x1 ? y1 : x >= x2 ? y2 : y1 + (y2 - y1) / (x2 - x1) * (x - x1)

"""
    standard_fuel_model(coef, model) -> (load, sav, depth, mext)

Rothermel inputs for one standard fire-behavior fuel model (1–13, the Anderson models,
fminit.f / `fire_fuel_models.csv`). `load[2,4]`/`sav[2,4]` are loads (lb/ft²) and surface-
area-to-volume by [1=dead/2=live, class]; the 10-hr / 100-hr / dead-herb / live-herb SAVs
take the FFE constant defaults (109 / 30 / 1500 / 1500). `depth` is bed depth (ft), `mext`
the dead moisture of extinction.
"""
# The fuel model for `model`, honoring a DEFULMOD custom override (FireState.defulmod) if one was defined,
# else the standard table (standard_fuel_model). Returns (load[2,4], sav[2,4], depth, mext).
@inline function fuel_model_resolved(s::StandState, model::Integer)
    fs = s.fire
    if fs !== nothing && !isempty(fs.defulmod)
        ov = get(fs.defulmod, Int32(model), nothing)
        ov !== nothing && return ov
    end
    # a Scott-Burgan model absent from the variant CSV (zero row of the sparse table, e.g. LS 181-185/187) is still in FMLOAD/SURFVL
    # (fminit.f "ADD IN THE 40 NEW FUEL MODELS" runs for every variant): MEASURED FVSls_tiered DEBUG FMCFMD2 DINDEX FM=181..189
    ffm = s.coef.ffe_fuel_models
    known = Int(model) <= size(ffm, 1) && ffm[Int(model), 8] != 0f0
    haskey(_SB_FUEL_MODELS, Int(model)) && !known && return _sb_fuel_model(model)
    # a model no table defines (FUELMODL accepts 1-30 / 101-109 / 121-124 / … fmusrfm.f:84-104 — e.g. 15): fminit.f:166-181
    # leaves SURFVL(I,1,2)=109, (I,1,3)=30, (I,2,·)=1500, every FMLOAD, FMDEP and MOISEX zero ⇒ FMGFMV's fatal check.
    known || return _undefined_fuel_model(get(s.control.ev_x.fm_sav11, Int32(model), 0f0))
    return standard_fuel_model(s.coef, model)
end

"""
    fmgfmv(s, model, mois) -> (load[2,4], sav[2,4], depth, mext)

FMGFMV (fmgfmv.f, identical in all 24 variants): the fuel model FMFINT actually burns. Resolves `model`
(`fuel_model_resolved`), sets the dead-herb SAV to the live-herb SAV (SURFVL(IFMD,1,4)=SURFVL(IFMD,2,2)), and —
for any model carrying live herb EXCEPT model 2, when the live-herb moisture MOIS(2,2) < 1.2 — CURES part of the
herb into the dead-herb class: WT = ALGSLP(MOIS(2,2), [.30,1.2]→[0,1]); dead herb = (1−WT)·herb, live herb =
WT·herb. The Anderson-13 table only has herb in model 2 (excluded), so this bites the Scott-Burgan grass/
grass-shrub/timber-understory models (101-204): without it jl burned GR2 with all its herb LIVE (BM juniper
449677911489998: flame 0.47 ft vs live 5.32).
"""
function fmgfmv(s::StandState, model::Integer, mois::AbstractMatrix{Float32}; year::Int = Int(current_cycle_year(s)))
    load, sav, depth, mext = fuel_model_resolved(s, model)
    herb = load[2, 2]
    sav = copy(sav); sav[1, 4] = sav[2, 2]
    if herb > 0f0 && Int(model) != 2 && mois[2, 2] < 1.2f0
        wt = _fm_algslp2(mois[2, 2], 0.30f0, 1.2f0, 0f0, 1f0)
        load = copy(load)
        load[1, 4] = (1f0 - wt) * herb
        load[2, 2] = wt * herb
    end
    # fmgfmv.f:96-133: no dead (ND) and no live (NL) class carrying a load (after the curing above), ΣSAV ≤ 0, or DEPTH ≤ 0 —
    # a model FUELMODL selected that no table or DEFULMOD defines — ⇒ ERRGRO(.FALSE.,4), "FFE: FATAL PROBLEM": the run stops
    # (MEASURED FVSsn_up FUELMODL 15: FVS04 in FVS_Error, no .sum/FVS_Summary for the stand, the FFE tables up to that
    # FMMAIN year, no later stand).
    nd = count(>(0f0), @view load[1, :]); nl = count(>(0f0), @view load[2, :])
    if (nd <= 0 && nl <= 0) || sum(sav) <= 0f0 || depth <= 0f0
        # fmgfmv.f:124-129: the slashes are inside the quotes of the formats, so they print
        rpt(s, "('/ '/'/ *** FFE: FATAL PROBLEM: YEAR = ',I4/'/ *** FFE: FUEL MODEL = ',I2/" *
               "'/ *** FFE: NO LIVE OR DEAD CLASSES, NO FUEL SURF/VOL, OR NO DEPTH DEFINED'/" *
               "'/ *** FFE: CHECK \"DEFULMOD\" AND \"FUELMODL\" KEYWORD USE'/'/ *** FFE: EXITING')", year, Int(model))
        rpt_on(s) && (_mrep(s).e[:ffe_stop] = year)
        errgro_fatal!(s, 4)
    end
    return (load, sav, depth, mext)
end

"FMINIT sets every value of a fuel model that no table defines but SURFVL(I,1,1), which stays what an earlier stand's DEFULMOD or FIRECALC gave it."
function fm_sav11_carry!(s::StandState, prev::StandState)
    d = merge!(s.control.ev_x.fm_sav11, prev.control.ev_x.fm_sav11)
    prev.fire === nothing || for (m, x) in prev.fire.defulmod; d[m] = x[2][1, 1]; end
    # FMTBA (FMCOM), too: FMCBA fills it only when there are tree records (ws/fmcba.f:417-434), so FMCFMD of a stand without
    # trees goes by the species of the stand before it.
    e = s.control.ev_x; e.fmtba = prev.fire === nothing || isempty(prev.fire.fmtba) ? prev.control.ev_x.fmtba : copy(prev.fire.fmtba)
    s.fire === nothing || !isempty(s.fire.fmtba) || (s.fire.fmtba = copy(e.fmtba))
    e.rfinal = prev.control.ev_x.rfinal                                       # RFINAL (FMFCOM): FMCFIR sets it only where there is a canopy
    return
end

function _undefined_fuel_model(sav11::Float32 = 0f0)
    load = zeros(Float32, 2, 4); sav = zeros(Float32, 2, 4); sav[1, 1] = sav11
    sav[1, 2] = 109f0; sav[1, 3] = 30f0; sav[2, 1] = 1500f0; sav[2, 2] = 1500f0
    return (load, sav, 0f0, 0f0)
end

function standard_fuel_model(coef::SpeciesCoefficients, model::Integer)
    m = @view coef.ffe_fuel_models[model, :]   # [sav_1hr, sav_lwoody, l_1hr,l_10,l_100,l_lwoody,l_lherb, depth, mext]
    load = zeros(Float32, 2, 4); sav = zeros(Float32, 2, 4)
    load[1, 1] = m[3]; load[1, 2] = m[4]; load[1, 3] = m[5]      # dead 1/10/100-hr
    load[2, 1] = m[6]; load[2, 2] = m[7]                          # live woody / herb
    sav[1, 1] = m[1]; sav[1, 2] = 109f0; sav[1, 3] = 30f0; sav[1, 4] = 1500f0
    # live-herb SAV: the FVS SURFVL(I,2,2) default is 1500, overridden per-model for the extended
    # Scott-Burgan grass/timber-understory models (fminit.f). Read from the trailing sav_lherb column
    # when present (LS); the standard 13-model CSVs omit it ⇒ the 1500 default (bit-identical).
    sav[2, 1] = m[2]; sav[2, 2] = length(m) >= 10 ? m[10] : 1500f0
    return (load, sav, m[8], m[9])
end

# The 40 Scott & Burgan (2005) fuel models (fminit.f:347-820, "ADD IN THE 40 NEW FUEL MODELS"). FVS loads
# these into SURFVL/FMLOAD/FMDEP/MOISEX alongside the original 13 (Anderson) so a stand whose FVS_StandInit
# supplies a FUEL_MODEL in the 101-204 range (a FUELMODL activity, dbsstandin.f:1081) burns on the named
# Scott-Burgan model. Row order matches the standard-13 CSV `m`: [sav_1hr, sav_lwoody, load_1hr, load_10,
# load_100, load_lwoody, load_lherb, depth, mext, sav_lherb] — loads lb/ft², SAV 1/ft, depth ft. Defaults
# (fminit.f:166-181): sav_10hr=109, sav_100hr=30, sav_lwoody=1500, sav_lherb=1500; all loads 0.
const _SB_FUEL_MODELS = Dict{Int,NTuple{10,Float32}}(
    # fminit.f's other non-Anderson models (loaded for every variant): 14 = "11A" (a modified 11, fminit.f:317-324)
    # and Ray Hermit's R5 models 25 (older plantation, shrub understory, low crown bases) and 26 (modified brush
    # model 4), fminit.f:329-346 — the CA/WS/NC FMCFMD candidates IPTR(14:15) = 25, 26.
    14 => (1500f0,1500f0,0.126f0,0.426f0,0.506f0,0f0,0f0,1.8f0,0.20f0,1500f0),
    25 => (2000f0,1500f0,0.069f0,0.069f0,0.092f0,0.207f0,0f0,3.5f0,0.25f0,1500f0),
    26 => (2000f0,1500f0,0.1242f0,0.1242f0,0.0828f0,0.1656f0,0f0,3.6f0,0.35f0,1500f0),
    101 => (2200f0,1500f0,0.00459f0,0f0,0f0,0f0,0.01377f0,0.4f0,0.15f0,2000f0),
    102 => (2000f0,1500f0,0.00459f0,0f0,0f0,0f0,0.04591f0,1f0,0.15f0,1800f0),
    103 => (1500f0,1500f0,0.00459f0,0.01837f0,0f0,0f0,0.06887f0,2f0,0.3f0,1300f0),
    104 => (2000f0,1500f0,0.01148f0,0f0,0f0,0f0,0.08724f0,2f0,0.15f0,1800f0),
    105 => (1800f0,1500f0,0.01837f0,0f0,0f0,0f0,0.11478f0,1.5f0,0.4f0,1600f0),
    106 => (2200f0,1500f0,0.00459f0,0f0,0f0,0f0,0.15611f0,1.5f0,0.4f0,2000f0),
    107 => (2000f0,1500f0,0.04591f0,0f0,0f0,0f0,0.24793f0,3f0,0.15f0,1800f0),
    108 => (1500f0,1500f0,0.02296f0,0.04591f0,0f0,0f0,0.33517f0,4f0,0.3f0,1300f0),
    109 => (1800f0,1500f0,0.04591f0,0.04591f0,0f0,0f0,0.41322f0,5f0,0.4f0,1600f0),
    121 => (2000f0,1800f0,0.00918f0,0f0,0f0,0.02984f0,0.02296f0,0.9f0,0.15f0,1800f0),
    122 => (2000f0,1800f0,0.02296f0,0.02296f0,0f0,0.04591f0,0.02755f0,1.5f0,0.15f0,1800f0),
    123 => (1800f0,1600f0,0.01377f0,0.01148f0,0f0,0.05739f0,0.06657f0,1.8f0,0.4f0,1600f0),
    124 => (1800f0,1600f0,0.08724f0,0.01377f0,0.00459f0,0.32599f0,0.15611f0,2.1f0,0.4f0,1600f0),
    141 => (2000f0,1600f0,0.01148f0,0.01148f0,0f0,0.05969f0,0.00689f0,1f0,0.15f0,1800f0),
    142 => (2000f0,1600f0,0.06189f0,0.11019f0,0.03444f0,0.17677f0,0f0,1f0,0.15f0,1500f0),
    143 => (1600f0,1400f0,0.02066f0,0.13774f0,0f0,0.28466f0,0f0,2.4f0,0.4f0,1500f0),
    144 => (2000f0,1600f0,0.03903f0,0.0528f0,0.00918f0,0.11708f0,0f0,3f0,0.3f0,1800f0),
    145 => (750f0,1600f0,0.16529f0,0.09642f0,0f0,0.13315f0,0f0,6f0,0.15f0,1500f0),
    146 => (750f0,1600f0,0.13315f0,0.06657f0,0f0,0.06428f0,0f0,2f0,0.3f0,1500f0),
    147 => (750f0,1600f0,0.1607f0,0.24334f0,0.10101f0,0.15611f0,0f0,6f0,0.15f0,1500f0),
    148 => (750f0,1600f0,0.09412f0,0.15611f0,0.03903f0,0.19972f0,0f0,3f0,0.4f0,1500f0),
    149 => (750f0,1500f0,0.20661f0,0.11249f0,0f0,0.3214f0,0.07117f0,4.4f0,0.4f0,1800f0),
    161 => (2000f0,1600f0,0.00918f0,0.04132f0,0.06887f0,0.04132f0,0.00918f0,0.6f0,0.2f0,1800f0),
    162 => (2000f0,1600f0,0.04362f0,0.08264f0,0.05739f0,0.00918f0,0f0,1f0,0.3f0,1500f0),
    163 => (1800f0,1400f0,0.05051f0,0.00689f0,0.01148f0,0.05051f0,0.02984f0,1.3f0,0.3f0,1600f0),
    164 => (2300f0,2000f0,0.20661f0,0f0,0f0,0.09183f0,0f0,0.5f0,0.12f0,1500f0),
    165 => (1500f0,750f0,0.18365f0,0.18365f0,0.13774f0,0.13774f0,0f0,1f0,0.25f0,1500f0),
    181 => (2000f0,1500f0,0.04591f0,0.10101f0,0.16529f0,0f0,0f0,0.2f0,0.3f0,1500f0),
    182 => (2000f0,1500f0,0.06428f0,0.1056f0,0.10101f0,0f0,0f0,0.2f0,0.25f0,1500f0),
    183 => (2000f0,1500f0,0.02296f0,0.10101f0,0.12856f0,0f0,0f0,0.3f0,0.2f0,1500f0),
    184 => (2000f0,1500f0,0.02296f0,0.06887f0,0.19284f0,0f0,0f0,0.4f0,0.25f0,1500f0),
    185 => (2000f0,1600f0,0.0528f0,0.11478f0,0.20202f0,0f0,0f0,0.6f0,0.25f0,1500f0),
    186 => (2000f0,1500f0,0.11019f0,0.0551f0,0.0551f0,0f0,0f0,0.3f0,0.25f0,1500f0),
    187 => (2000f0,1500f0,0.01377f0,0.06428f0,0.3719f0,0f0,0f0,0.4f0,0.25f0,1500f0),
    188 => (1800f0,1500f0,0.2663f0,0.06428f0,0.05051f0,0f0,0f0,0.3f0,0.35f0,1500f0),
    189 => (1800f0,1600f0,0.30533f0,0.15152f0,0.19054f0,0f0,0f0,0.6f0,0.35f0,1500f0),
    201 => (2000f0,1500f0,0.06887f0,0.13774f0,0.50505f0,0f0,0f0,1f0,0.25f0,1500f0),
    202 => (2000f0,1500f0,0.20661f0,0.19513f0,0.18365f0,0f0,0f0,1f0,0.25f0,1500f0),
    203 => (2000f0,1500f0,0.25253f0,0.12626f0,0.13774f0,0f0,0f0,1.2f0,0.25f0,1500f0),
    204 => (2000f0,1500f0,0.24105f0,0.1607f0,0.24105f0,0f0,0f0,2.7f0,0.25f0,1500f0),
)

# Rothermel inputs for a Scott-Burgan model (101-204), built from `_SB_FUEL_MODELS` exactly as
# `standard_fuel_model` builds the Anderson 13 from a CSV row.
function _sb_fuel_model(model::Integer)
    m = _SB_FUEL_MODELS[Int(model)]
    load = zeros(Float32, 2, 4); sav = zeros(Float32, 2, 4)
    load[1, 1] = m[3]; load[1, 2] = m[4]; load[1, 3] = m[5]
    load[2, 1] = m[6]; load[2, 2] = m[7]
    sav[1, 1] = m[1]; sav[1, 2] = 109f0; sav[1, 3] = 30f0; sav[1, 4] = 1500f0
    sav[2, 1] = m[2]; sav[2, 2] = m[10]
    return (load, sav, m[8], m[9])
end

# ----------------------------------------------------------------------------
# FMCFMD/FMDYN — weighted *standard* fuel-model selection (FFE chunk F4-select).
#
# The SN FFE's real surface-fire path is NOT the custom dynamic model above: FMBURN
# calls FMCFMD, which (a) picks a set of candidate standard fuel models from the FFE
# forest type + fuel moisture, then (b) hands them to FMDYN, which places the stand's
# (SMALL, LARGE) down-wood point in the 2-D fuel space and weights the candidate models
# by inverse perpendicular distance to each model's iso-line. FMFINT then runs Rothermel
# on each weighted model and sums the weighted flame (F4-weight). build_dynamic_fuel_model
# is only used when FUELMODL/IFLOGIC forces a static/custom model — not for snt01 stand 4.
# ----------------------------------------------------------------------------

# XPTS (fmcfmd.f:79): per-model iso-line as (SMALL-intercept, LARGE-intercept), tons/ac. PER-VARIANT (the
# model-10 intercept + candidate-set differ): SN has 14 models w/ model-10 (10,30); NE has 13 w/ model-10 (15,30).
const _FMD_XPTS = Float32[
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # models 1–7
    5  15;  5  15;                                          # models 8–9
   10  30; 15  30; 30  60; 45 100; 30  60]                  # models 10–14
const _FMD_XPTS_NE = Float32[                               # ne/fmcfmd.f:78-91 (model 10 = (15,30); no model 14)
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # models 1–7
    5  15;  5  15;                                          # models 8–9
   15  30; 15  30; 30  60; 45 100;  0   0]                  # models 10–13 (14 = degenerate/unused)
const _FMD_XPTS_CR = Float32[                               # cr/fmcfmd.f:119-131 — model 10 = (15,30); ICLSS=12
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # models 1–7
    5  15;  5  15;                                          # models 8–9
   15  30; 15  30; 30  60;                                  # models 10–12 (10 shares iso-line with 11)
    0   0;  0   0]                                          # 13,14 unused in CR (degenerate ⇒ _fmdyn skips)
const _FMD_XPTS_IE = Float32[                               # ie/fmcfmd.f:22-36 — ICLSS=14; model 10 = (15,30),
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # models 1–7    # 14 = (30,60) (shares w/ 12)
    5  15;  5  15;                                          # models 8–9
   15  30; 15  30; 30  60; 45 100; 30  60]                  # models 10–14 (IE has all 14; = kt/em/bm/ci)
fmd_xpts(::Northeast) = _FMD_XPTS_NE
fmd_xpts(::CentralRockies) = _FMD_XPTS_CR
# IE-family western XPTS (ie/fmcfmd.f). KT identical; EM/BM/CI share the XPTS breakpoints (candidate-set
# selection via NIFMHAB/IDRY differs per variant — ported with each variant's fmcfmd).
fmd_xpts(::InlandEmpire) = _FMD_XPTS_IE
fmd_xpts(::Kootenai) = _FMD_XPTS_IE
fmd_xpts(::BritishColumbia) = _FMD_XPTS_IE   # BC links fire/ie/fmcfmd.f (byte-identical to KT's)
fmd_xpts(::EasternMontana) = _FMD_XPTS_IE   # em/fmcfmd.f XPTS verified identical to ie
fmd_xpts(::CentralIdaho) = _FMD_XPTS_IE     # ci/fmcfmd.f XPTS verified identical to ie
fmd_xpts(::BlueMountains) = _FMD_XPTS_IE     # bm/fmcfmd.f ICLSS=14, XPTS identical to ie
fmd_xpts(::Teton) = _FMD_XPTS_CR            # TT/UT ICLSS=12 (models 1-12), same XPTS breakpoints as CR
fmd_xpts(::Utah) = _FMD_XPTS_CR
fmd_xpts(::SoutheastAlaska) = _FMD_XPTS_NE   # ak/fmcfmd.f ICLSS=13: models 1-9 (5,15), 10/11 (15,30), 12 (30,60), 13 (45,100)
fmd_xpts(::AbstractVariant) = _FMD_XPTS
const _FMD_ICLSS = 14

# LS (ls/fmcfmd.f) uses ICLSS=22 fuel-model classes: the standard 13 plus the extended
# Minnesota models 105/142/143/146/161/162/164/186/189 (classes 14–22), mapped to their
# printed model numbers by IPTR. XPTS (fmcfmd.f:104) iso-line intercepts (SMALL, LARGE):
# model 10/11 = (15,30), 12 = (30,60), 13 = (45,100), everything else (5,15).
const _FMD_IPTR_LS = Int[1,2,3,4,5,6,7,8,9,10,11,12,13,105,142,143,146,161,162,164,186,189]
const _FMD_XPTS_LS = Float32[
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # models 1–7
    5  15;  5  15;                                          # models 8–9
   15  30; 15  30; 30  60; 45 100;                          # models 10–13
    5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  5  15;  # 105,142,143,146,161,162,164
    5  15;  5  15]                                          # 186,189
const _FMD_ICLSS_LS = 22
const _FMD_MXFMOD = 5     # MXFMOD (FMPARM.F77)

"SMALL/LARGE down-wood loads (tons/ac): classes 1–3 + litter(10) are SMALL, 4–9 are LARGE (fmtret.f:382)."
function _small_large_fuel(fs)
    small = 0f0; large = 0f0
    @inbounds for k in 1:2, l in 1:4
        # fmtret.f:378-389: SMALL = SMALL + CWD(I,J1,K,L) one pool at a time (J1=1..3, then litter), not a pooled sum
        small = small + fs.cwd[1, k, l]; small = small + fs.cwd[2, k, l]; small = small + fs.cwd[3, k, l]
        small = small + fs.cwd[10, k, l]
        for j in 4:9
            large += fs.cwd[j, k, l]
        end
    end
    return small, large
end

"""
    fmfmov_slchng!(s)

The SLCHNG block at label 506 of FMFMOV (fmtret.f:372-400; FMFMOV reaches it every FMMAIN year, `IF (NTODO.EQ.0) GOTO 506`, and
FMMAIN calls FMCBA → FMTRET → FMFMOV), i.e. AFTER the FUELMOVE moves: OLARGE/OSMALL = the previous SMALL/LARGE, the new SMALL/LARGE
(`_small_large_fuel`, both pile pools), and SLCHNG = 100·(LARGE+SMALL−X)/X with X = OLARGE+OSMALL (0 when X ≤ 1E-6) — the ≥SLCRIT
(10%, fmvinit.f:1252) fuel jump that opens fmcfmd.f's post-activity window. The very first FMMAIN follows the initial dead-fuel load
(FMCBA); a cycle whose FMCBA has not loaded it yet is taken at the load (`fmcba!` calls this once `fuels_init` is set). Once per year.
"""
function fmfmov_slchng!(s::StandState)
    fs = s.fire
    (fs === nothing || !fs.active || !fs.fuels_init) && return s
    yr = Int32(current_cycle_year(s))
    fs.fmtret_year == yr && return s
    fs.fmtret_year = yr
    sm, lg = _small_large_fuel(fs)
    x = fs.o_large + fs.o_small
    fs.slchng = x > 1f-6 ? 100f0 * (lg + sm - x) / x : 0f0
    fs.o_large = lg; fs.o_small = sm
    return s
end

"""
    _ffe_afwt!(s, eqwt; m14=false) -> AFWT

fmcfmd.f's post-activity block (every western build, e.g. so/fmcfmd.f:633-640, ws/fmcfmd.f:391-397): AFWT =
MAX(0, 1 − (IYR−HARVYR)/5); when SLCHNG ≥ SLCRIT (10) or LATFUEL: LATFUEL = .TRUE., EQWT(11) (and EQWT(14) where the build
has it) = AFWT, and LATFUEL closes once AFWT ≤ 0; a closed window returns AFWT = 0. The caller sets EQWT(10) (and, by
build, EQWT(12)) = 1 − AFWT.
"""
function _ffe_afwt!(s::StandState, eqwt::AbstractVector{Float32}; m14::Bool = false)::Float32
    fs = s.fire
    afwt = max(0f0, 1f0 - Float32(Int(current_cycle_year(s)) - Int(fs.harvyr)) / 5f0)
    if fs.slchng >= 10f0 || fs.latfuel
        fs.latfuel = true
        eqwt[11] = afwt
        m14 && (eqwt[14] = afwt)
        afwt <= 0f0 && (fs.latfuel = false)
    end
    fs.latfuel || (afwt = 0f0)
    return afwt
end

"""
    select_fuel_models(s, mois) -> Vector{Tuple{Int,Float32}}

The SN weighted standard fuel models (FMCFMD + FMDYN) for the current stand: candidate
models chosen from the FFE forest type (`ffe_forest_type`/FMSNFT) and dead 100-hr fuel
moisture `mois[1,4]`, then weighted by the (SMALL, LARGE) down-wood point's inverse
distance to each model's iso-line. Returns up to `MXFMOD` (model, weight) pairs whose
weights sum to 1. This is the input FMFINT integrates over for the surface fire.
"""
function select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}; fire_basis::Bool = false,
                            year::Integer = 0, shrub_phase::Integer = 0, actcbh::Union{Nothing,Integer} = nothing)
    fs = s.fire; u = fs === nothing ? nothing : fs.user
    tr = dbg_any(s) && _tr_on(s)
    tr && _tr_fmcfmd_head(s, fire_basis)
    # FUELMODL (fmusrfm.f → fmcfmd.f:107-113 IF(LUSRFM)RETURN): once a forced fuel-model list is in force (from the cycle of its
    # FUELMODL activity on, until another one with model 0 / no valid pair) the FMCFMD auto-selection is skipped entirely. The
    # weights are sorted descending (RDPSRT), FMD = the top model if its weight > 1E-6 else 8, at most 4 models; STATFUEL
    # (LDYNFM=FALSE, fmusrfm.f:186-196 / fmdyn.f:423-431 / fmcfmd2.f:453) keeps only the heaviest at weight 1.
    if u !== nothing && u.lusrfm
        fw = copy(u.fwtusr); indx = zeros(Int32, 4)
        rdpsrt!(4, fw, indx, true)
        mods = [(Int(u.fmdusr[indx[i]]), fw[indx[i]]) for i in 1:4]
        out = Tuple{Int,Float32}[]
        if !(mods[1][2] > 1f-6) || mods[1][1] < 0
            push!(out, (8, 1f0)); rcdset!(s, 2)                   # FMD < 0 ⇒ model 8 + RCDSET(2) (fmusrfm.f:162-171)
        else
            for (m, w) in mods
                w > 1f-6 || break                                 # NFMODS (:175-180) goes by the weight: a model 0 (its blank weight is 1) stays in
                push!(out, (max(m, 0), w))                       # below 0 and not the heaviest: FVS reads in front of its tables
            end
        end
        u.ldynfm || (out = [(out[1][1], 1f0)])
        return out
    end
    (u !== nothing && u.iflogic != 0) && return select_iflogic_models(s)           # FIRECALC 1 (FMCFMD2) / 2 (FM 89 from the modelled loads)
    models = _select_fuel_models_core(s, mois; fire_basis = fire_basis, actcbh = actcbh)
    (u !== nothing && !u.ldynfm && !isempty(models)) && (models = [(models[1][1], 1f0)])
    tr && _tr_fmdyn(s, models)
    # FMSHRUB (nc/ws/ca/oc fmcfmd.f, after FMDYN).
    if shrub_phase > 0 && fmshrub_variant(s.variant)
        models = fmshrub!(s, year, shrub_phase, models; ldynfm = u === nothing || u.ldynfm)
    end
    tr && _tr_fmcfmd_tail(s, models)
    return models
end

"""
    fmcfmd_fmtba(s, nsp) -> Vector{Float32}

FMTBA(1:nsp) as FMCFMD reads it from FMCOM (bm/ca/ci/ec/nc/ws/vop/vpn/vut fmcfmd.f): the per-species
`FMPROB·DBH·DBH·0.0054542` the last FMCBA accumulated. Only SN re-runs FMCBA after a burn (fmburn.f:586-589), so the
post-burn FMCFMD3 (fmmain.f:189-190) still sees the PRE-fire stand (MEASURED FVSws_up 22959277010497 SIMFIRE 2017:
post-fire Fuel_Mod2 8 live vs 9 from the survivors' BA). Before any FMCBA, the live list.
"""
function fmcfmd_fmtba(s::StandState, nsp::Integer)::Vector{Float32}
    fb = s.fire.fmtba
    length(fb) >= nsp && return fb[1:nsp]
    t = s.trees; out = zeros(Float32, nsp)
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        sp = Int(t.species[i]); (1 <= sp <= nsp) || continue
        out[sp] += t.tpa[i] * t.dbh[i] * t.dbh[i] * 0.0054542f0
    end
    return out
end

function _select_fuel_models_core(s::StandState, mois::AbstractMatrix{Float32}; fire_basis::Bool = false,
                                  actcbh::Union{Nothing,Integer} = nothing)
    eqwt = zeros(Float32, _FMD_ICLSS)
    iffeft = ffe_forest_type(s)
    # An actual SIMFIRE burns on the start-of-cycle + 1-annual-step down wood (FVS interleaves the annual
    # fuel loop with FMBURN); the PotFire report and the no-stash case use the live (period-end) cwd.
    sm, lg = (fire_basis && s.fire.fire_smlg[1] >= 0f0) ? s.fire.fire_smlg : _small_large_fuel(s.fire)
    m14 = mois[1, 4]                                   # dead 100-hr (3+") moisture

    # NE FMCFMD (ne/fmcfmd.f:120-148) is a stripped-down selection (NO forest-type/moisture logic): base
    # model 9 + the natural-fuel candidates 10/12/13, resolved by the (SMALL,LARGE) point. (Model 11 = the
    # 5-yr post-activity fuel-jump candidate: `_ffe_afwt!`.)
    if s.variant isa Northeast
        # ne/fmcfmd.f:120-146: model 9 + the post-activity FM11 window (AFWT) sharing with 10, and the natural-fuel candidates 12/13
        eqwt[9] = 1f0
        afwt = _ffe_afwt!(s, eqwt)
        eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0; eqwt[13] = 1f0
        return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
    end

    # LS uses a full cover-type × PERCOV × season selection (ls/fmcfmd.f), NOT the SN forest-type path.
    if _ls_ffe(s.variant)               # ON links canada/fire/on/fmcfmd.f = ls/fmcfmd.f + the plantation species 69-72
        return ls_select_fuel_models(s, mois, sm, lg)
    end

    # CR / TT / UT share cr/fmcfmd.f's cover-type algorithm (VARACD-branched, parameterized in cr_select).
    if s.variant isa CentralRockies || s.variant isa Teton || s.variant isa Utah
        return cr_select_fuel_models(s, mois, sm, lg)
    end

    # IE-family (ie/fmcfmd.f) — the simplest western selection: MAPDRY habitat→dryness → base model +
    # natural fuels {10,12,13}. KT shares IE's fmcfmd + MAPDRY (verified identical).
    # BC links fire/ie/fmcfmd.f too; its NIFMHAB is canada/fire/bc/fmcba.f's MAPDRY (= IE's) on FMKOD = KODTYP = IBEC.
    if s.variant isa InlandEmpire || s.variant isa Kootenai || s.variant isa BritishColumbia
        return ie_select_fuel_models(s, mois, sm, lg)
    end

    # EM (em/fmcfmd.f) — same structure as IE but the two candidate models come from the habitat table
    # EMMD: (M1,M2)=MD1/MD2[IEMTYP], weighted by PERCOV, + natural fuels {10,12,13}.
    if s.variant isa EasternMontana
        return em_select_fuel_models(s, mois, sm, lg)
    end

    # CI (ci/fmcfmd.f) — cover-type-group (ICT=MAPPVG[ICINDX]) with a grand-fir-understory sub-model.
    if s.variant isa CentralIdaho
        return ci_select_fuel_models(s, mois, sm, lg)
    end

    # BM (bm/fmcfmd.f) — DF/PP-fraction weighted between a size-class-distribution path (BMSTAGE canopy
    # stratification + BMSZCLS Monte-Carlo size classes) and a PERCOV-band path.
    if s.variant isa BlueMountains
        return bm_select_fuel_models(s, mois, sm, lg; fire_basis = fire_basis)
    end

    # NC (nc/fmcfmd.f + cwhr.f) — California CWHR size×density structural-stage classification.
    if s.variant isa Klamath
        return nc_select_fuel_models(s, mois, sm, lg)
    end

    # WS (ws/fmcfmd.f + cwhr.f) — California CWHR, WS's own CWHRFMD 12×18 + 43-species forest-type + models 25/26.
    if s.variant isa WestSierra
        return ws_select_fuel_models(s, mois, sm, lg)
    end

    # CA (ca/fmcfmd.f + cwhr.f) — California CWHR, CA CWHRFMD 11×18 + 50-species forest-type; reuses _ca_cwhr.
    # OC (oc/fmcfmd.f) is BYTE-IDENTICAL to ca/fmcfmd.f (same CWHR classifier, CWHRFMD matrix, 50-species map).
    if s.variant isa CentralCalifornia || s.variant isa OregonCoast
        return ca_select_fuel_models(s, mois, sm, lg)
    end

    # WC (wc/fmcfmd.f) — the FIRE-VPN cover-type-metagroup selection (SF/DF/MH/RA/LP/WO groups), top-2 by BA,
    # QMD80 (lower-80%-BA QMD) + PERCOV + habitat forb/grass/shrub/wet weighting rules. NOT California-CWHR.
    if s.variant isa WestCascades
        return wc_select_fuel_models(s, mois, sm, lg; fire_basis = fire_basis)
    end

    # PN (pn/fmcfmd.f — BYTE-IDENTICAL to wc/fmcfmd.f) — same FIRE-VPN cover-metagroup selection; only PN's
    # fmcba.f habitat arrays (MAPFGS/MAPDRY) differ, handled inside wc_select_fuel_models by variant.
    if s.variant isa PacificNorthwest || s.variant isa Olympic   # OP FIRE-VPN == wc/fmcfmd (rules byte-identical; _op_covgrp)
        return wc_select_fuel_models(s, mois, sm, lg; fire_basis = fire_basis)
    end

    # AK (ak/fmcfmd.f): model 8 + the natural fuels {10,12,13} (EQWT(10)=1−AFWT; the ≤5-yr post-activity model 11
    # AFWT/SLCHNG/LATFUEL is `_ffe_afwt!`), resolved by FMDYN over ICLSS=13.
    if s.variant isa SoutheastAlaska
        eqwt[8] = 1f0
        afwt = _ffe_afwt!(s, eqwt)                                 # ak/fmcfmd.f:136-142
        eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0; eqwt[13] = 1f0
        return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
    end

    # EC (ec/fmcfmd.f) — the "detailed low fuel model selection": 15 cover-type metagroups, dominant ICT,
    # ALGSLP weighting by PERCOV/QMD + single-vs-multi-strata (FMSSTAGE). NOT FIRE-VPN, NOT California-CWHR.
    if s.variant isa EastCascades
        return ec_select_fuel_models(s, mois, sm, lg)
    end

    # SO (so/fmcfmd.f): the Oregon branch — 8 SORNEC plant super-groups (IPAG=IPASO(ITYPE)) → EQWT by PERCOV / ACTCBH /
    # FMSSTAGE + natural fuels {10,12,13} — and the R5-California SOSPDM branch.
    if s.variant isa SouthCentralOregon
        return so_select_fuel_models(s, mois, sm, lg; actcbh = actcbh)
    end

    # --- SN candidate-model selection (fmcfmd.f:131) ---
    if iffeft in (1, 2, 3)                             # hardwood / hwd-pine / pine-hwd
        if sm > 6f0
            eqwt[5] = 1f0
        else
            moiswt8 = 0f0; moiswt9 = 0f0
            if m14 <= 0.15f0
                moiswt9 = 1f0
            elseif m14 > 0.25f0
                moiswt8 = 1f0
            else
                moiswt9 = 1f0 - (m14 - 0.15f0) / 0.1f0
                moiswt8 = 1f0 - (0.25f0 - m14) / 0.1f0
            end
            if sm <= 4f0
                eqwt[8] = moiswt8; eqwt[9] = moiswt9
            else
                eqwt[8] = (1f0 - (sm - 4f0) / 2f0) * moiswt8
                eqwt[9] = (1f0 - (sm - 4f0) / 2f0) * moiswt9
                eqwt[5] = 1f0 - (6f0 - sm) / 2f0
            end
        end
    elseif iffeft in (4, 8)                            # pine / saint francis
        if m14 <= 0.15f0
            eqwt[9] = 1f0
        elseif m14 > 0.25f0
            eqwt[8] = 1f0
        else
            eqwt[9] = 1f0 - (m14 - 0.15f0) / 0.1f0
            eqwt[8] = 1f0 - (0.25f0 - m14) / 0.1f0
        end
    elseif iffeft in (5, 6)                            # pine bluestem / oak savannah
        eqwt[2] = 1f0
    elseif iffeft == 7                                 # eastern redcedar
        rcht = 0f0; rctpa = 0f0
        t = s.trees
        # SN counts species 2 (redcedar, sn/fmcfmd.f:88 CASE (2)); CS counts 1 AND 2 (redcedar + juniper,
        # cs/fmcfmd.f:88 CASE (1,2)) — MEASURED CS 1229648290290487 simfire 2031: live FM4 / flame 11.0 vs jl FM6 / 2.88.
        rcsp(sp) = s.variant isa CentralStates ? (sp == 1 || sp == 2) : sp == 2
        @inbounds for i in 1:t.n
            if rcsp(Int(t.species[i]))                 # redcedar
                rcht += t.height[i]; rctpa += t.tpa[i]
            end
        end
        rcht = rctpa > 0f0 ? rcht / rctpa : 0f0
        if rcht > 7.5f0
            eqwt[4] = 1f0
        elseif rcht <= 4.5f0
            eqwt[6] = 1f0
        else
            eqwt[6] = 1f0 - (rcht - 4.5f0) / 3f0
            eqwt[4] = 1f0 - (7.5f0 - rcht) / 3f0
        end
    elseif iffeft == 9
        eqwt[6] = 1f0
    end
    # models 10 & 12 are always candidates for natural fuels (fmcfmd.f:202)
    eqwt[10] = 1f0; eqwt[12] = 1f0

    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

# FINDMOD (fmcfmd.f:641): the class index whose IPTR entry is model `jmod`; 8 if not found.
@inline _ls_findmod(jmod::Integer) = (k = findfirst(==(jmod), _FMD_IPTR_LS); k === nothing ? 8 : k)

"""
    ls_select_fuel_models(s, mois, sm, lg) -> Vector{Tuple{Int,Float32}}

The Lake States weighted standard fuel models (ls/fmcfmd.f + FMDYN). LS selects candidate
models from the stand's COVER-TYPE metagroup (jack pine / northern hardwood / red-white
pine / mixed wood / oak / aspen-birch, by basal area), then a per-cover-type branch keyed
on percent cover, arithmetic mean height, burn season, understory composition, and midflame
wind; a post-selection block adds the natural-fuel candidates 10/12/13 (cover-type-limited).
`(sm, lg)` is the (SMALL, LARGE) down-wood point FMDYN resolves against.

Activity-fuel (the 5-yr post-harvest model-11 fuel jump, SLCHNG/LATFUEL/AFWT) is `_ffe_afwt!`
— natural stands take LATFUEL=false ⇒ AFWT=0.
"""
function ls_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32)
    t = s.trees; coef = s.coef; fs = s.fire
    eqwt = zeros(Float32, _FMD_ICLSS_LS)
    percov  = fs.percov
    burnseas = Int(fs.burnseas)
    fwind   = fs.swind * fire_wind_reduction(percov)      # 20-ft → midflame wind
    itype   = Int(s.plot.habitat_input)                   # ITYPE (/PLOT/, ls/habtyp.f; ON habtyp.f never sets it ⇒ 0) — FDc/FDn habitat checks
    ldry    = (let yr = Int(current_cycle_year(s)); yr >= Int(fs.user.idryb) && yr <= Int(fs.user.idrye) end)   # DROUGHT (fmcfmd.f:194-195 IYR in IDRYB..IDRYE)
    # FMAVH = ATAVH (ls/fmcfmd.f:150) — the post-thin top-40 AVH grincr.f:318 saves each cycle, NOT a TPA-weighted
    # mean of all trees (MEASURED live FVSls 104685266010661 simfire 2016: jack pine PERCOV 40 ⇒ FMAVH>25 ⇒ FM10
    # live vs FM4 jl, flame 3.29 vs 12.04).
    fmavh = s.plot.at_avg_ht

    # crown area (ft²/ac) helper for a record: forest-grown crown width (CWCALC iwho=0)
    carea(i) = begin
        # ls/fmcfmd.f:337/373/423/434/469 (canada/fire/on/fmcfmd.f the same) CWIDTH=CRWDTH(I): the width CWIDTH last stored
        # (load fvs.f:207 / gradd.f:254), carried by TRIPLE and PROB-weighted by a COMPRESS (comprs.f:922) — as FMCBA reads it.
        cw = stored_crwdth(s, i)
        3.1415927f0 * cw * cw / 4f0 * t.tpa[i]
    end

    # understory flags (fmcfmd.f:167-190): balsam-fir (sp8) / small-tree / conifer (≤14) /
    # balsam-fir-or-white-pine 1–3″ counts, each ≥500 TPA turns its flag on.
    bfc = 0f0; smc = 0f0; cnc = 0f0; bfwp = 0f0
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        sp = Int(t.species[i]); d = t.dbh[i]; p = t.tpa[i]
        (sp == 8 && 1f0 <= d <= 3f0) && (bfc += p)
        (d <= 2f0) && (smc += p)
        (sp <= 14 && 1f0 <= d <= 3f0) && (cnc += p)
        ((sp == 8 || sp == 5) && 1f0 <= d <= 3f0) && (bfwp += p)
    end
    lbfunder = bfc >= 500f0; lsmtrees = smc >= 500f0
    lcnunder = cnc >= 500f0; lbfwpund = bfwp >= 500f0
    if dbgr(s, "FMCFMD")
        trf(s, "(' FMCFMD FMAVH= ',F4.0)", fmavh); trf(s, "(' FMCFMD, LDRY=',L2,' LBFUNDER=',L2,' LSMTREES=',L2)", ldry, lbfunder, lsmtrees)
    end

    # LT3: dead surface fuel 0–3″ (down-wood size classes 1–3, tons/ac)
    lt3 = 0f0
    @inbounds for isz in 1:3, k in 1:2, l in 1:4
        lt3 += fs.cwd[isz, k, l]
    end

    # ---- cover-type metagroup basal areas (fmcfmd.f:215-253) ----
    JPCT=1; NHCT=2; RPCT=3; MWCT=4; OACT=5; ABCT=7
    ctba = zeros(Float32, 7); stndba = 0f0
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        sp = Int(t.species[i]); d = t.dbh[i]
        x = t.tpa[i] * d * d * 0.0054542f0
        if sp == 1 || sp == 69                  # canada/fire/on/fmcfmd.f:224 CASE (1,69) jack pine (+ plantation)
            ctba[JPCT] += x; stndba += x
        elseif sp in (12,18,19,25,26,27,28)
            ctba[NHCT] += x; stndba += x
        elseif sp in (3,4,5,70)                 # on/fmcfmd.f:230 CASE (3,4,5,70)
            ctba[RPCT] += x; stndba += x
        elseif sp in (24,40,41,43)
            ctba[MWCT] += x; ctba[ABCT] += x; stndba += x
        elseif sp in (6,7,8,9,71,72)            # on/fmcfmd.f:237 CASE (6,7,8,9,71,72)
            (d >= 5f0 ? ctba[MWCT] += x : ctba[ABCT] += x); stndba += x
        elseif sp in (30,31,32,33,35,36)
            ctba[OACT] += x; stndba += x
        elseif sp == 34
            ctba[NHCT] += x; ctba[OACT] += x; stndba += x
        end
    end

    # dominant metagroup ICT; combined oak+pine can override to oak or pine (fmcfmd.f:261-278)
    ict = 0
    if t.n > 0 && stndba > 0.001f0
        bamost = 0f0
        for i in 1:7
            ctba[i] > bamost && (bamost = ctba[i]; ict = i)
        end
        poct = ctba[OACT] + ctba[RPCT]
        if poct > bamost
            ict = ctba[RPCT] > ctba[OACT] ? RPCT : OACT
        end
    else
        ict = fs.covtyp_ict > 0 ? Int(fs.covtyp_ict) : RPCT   # OLDICT, FMVINIT default RPCT
    end
    fs.covtyp_ict = Int32(ict)

    # ---- detailed low-fuel-model selection per cover type (fmcfmd.f:280-537) ----
    if ict == JPCT
        if percov <= 70f0
            if fmavh <= 25f0
                eqwt[4] = 1f0
            elseif lbfunder
                burnseas <= 2 ? (eqwt[10] = 1f0) : (eqwt[_ls_findmod(162)] = 1f0)
            elseif itype == 6 || itype == 7
                eqwt[2] = 1f0
            else
                burnseas <= 2 ? (eqwt[10] = 1f0) : (eqwt[_ls_findmod(161)] = 1f0)
            end
        else
            if fmavh <= 15f0
                eqwt[4] = 1f0
            elseif fwind <= 4f0
                eqwt[8] = 1f0
            else
                eqwt[10] = 1f0
            end
        end
    elseif ict == NHCT
        mapbasba = 0f0; oakba = 0f0; asbiba = 0f0; hembary = 0f0; hemcra = 0f0; sba = 0f0
        @inbounds for i in 1:t.n
            t.tpa[i] > 0f0 || continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = t.tpa[i]*d*d*0.0054542f0
            if sp in (18,19,25,26,27); mapbasba += x; sba += x
            elseif sp in (30,31,32,33,34,35,36); oakba += x; sba += x
            elseif sp in (24,40,41,43); asbiba += x; sba += x
            elseif sp == 12; hembary += x; sba += x; hemcra += carea(i)
            elseif sp == 28; sba += x
            end
        end
        hemcov = (1f0 - fexp(-hemcra/43560f0)) * 100f0
        if hemcov >= 30f0 || asbiba > 0f0
            eqwt[8] = 1f0
        elseif sba > 0f0
            if mapbasba/sba >= 0.5f0
                eqwt[_ls_findmod(186)] = 1f0
            else
                burnseas == 4 ? (eqwt[9] = 1f0) : (eqwt[8] = 1f0)
            end
        else
            eqwt[8] = 1f0
        end
    elseif ict == RPCT
        sba = 0f0; rpba = 0f0; wpba = 0f0; pinecra = 0f0; hardba = 0f0
        @inbounds for i in 1:t.n
            t.tpa[i] > 0f0 || continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = t.tpa[i]*d*d*0.0054542f0
            sba += x
            (3 <= sp <= 5) && (pinecra += carea(i))
            if sp in (3,4); rpba += x
            elseif sp == 5 || sp == 70; wpba += x       # on/fmcfmd.f:380 CASE (5,70)
            elseif 15 <= sp <= 68; hardba += x          # CASE (15:68) — the ON plantation 69-72 are not hardwoods
            end
        end
        pinecov = (1f0 - fexp(-pinecra/43560f0)) * 100f0
        if lt3 >= 5f0
            eqwt[10] = 1f0
        elseif percov <= 0f0
            eqwt[8] = 1f0
        elseif pinecov/percov < 0.5f0 && hardba > 0f0
            eqwt[8] = 1f0
        elseif itype == 4 || itype == 10
            ldry ? (eqwt[_ls_findmod(146)] = 1f0) : (eqwt[_ls_findmod(143)] = 1f0)
        elseif lbfunder || lbfwpund
            fwind <= 4f0 ? (eqwt[10] = 1f0) : (eqwt[_ls_findmod(146)] = 1f0)
        elseif percov >= 50f0
            eqwt[9] = 1f0
        elseif percov <= 30f0 && rpba > wpba
            eqwt[2] = 1f0
        else
            eqwt[9] = 1f0
        end
    elseif ict == MWCT
        sba = 0f0; birba = 0f0; concra = 0f0; overcra = 0f0
        @inbounds for i in 1:t.n
            t.tpa[i] > 0f0 || continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = t.tpa[i]*d*d*0.0054542f0
            (d >= 5f0) && (overcra += carea(i))
            if sp in (24,43); birba += x; sba += x
            elseif 1 <= sp <= 14 || 69 <= sp <= 72; sba += x; (d >= 5f0) && (concra += carea(i))   # on/fmcfmd.f:431
            elseif sp in (40,41); sba += x
            end
        end
        overcov = (1f0 - fexp(-overcra/43560f0)) * 100f0
        concov  = (1f0 - fexp(-concra/43560f0)) * 100f0
        if sba <= 0f0
            eqwt[8] = 1f0
        elseif birba/sba >= 0.5f0
            eqwt[9] = 1f0
        elseif overcov > 0f0
            concov/overcov >= 0.30f0 ? (eqwt[10] = 1f0) : (eqwt[8] = 1f0)
        else
            eqwt[8] = 1f0
        end
    elseif ict == OACT
        sba = 0f0; oakba = 0f0; overcra = 0f0
        @inbounds for i in 1:t.n
            t.tpa[i] > 0f0 || continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = t.tpa[i]*d*d*0.0054542f0
            sba += x
            (d >= 5f0) && (overcra += carea(i))
            (sp == 30 || sp == 35) && (oakba += x)
        end
        overcov = (1f0 - fexp(-overcra/43560f0)) * 100f0
        if overcov >= 45f0
            if burnseas == 1
                mois[1,1] < 0.08f0 ? (eqwt[_ls_findmod(186)] = 1f0) : (eqwt[8] = 1f0)
            elseif sba <= 0f0
                eqwt[9] = 1f0
            elseif oakba/sba >= 0.30f0
                eqwt[_ls_findmod(189)] = 1f0
            else
                eqwt[9] = 1f0
            end
        elseif overcov >= 15f0
            lsmtrees ? (eqwt[_ls_findmod(142)] = 1f0) : (eqwt[2] = 1f0)
        else
            lsmtrees ? (eqwt[_ls_findmod(142)] = 1f0) : (eqwt[_ls_findmod(105)] = 1f0)
        end
    elseif ict == ABCT
        aspba = 0f0; birba = 0f0
        @inbounds for i in 1:t.n
            t.tpa[i] > 0f0 || continue
            sp = Int(t.species[i]); d = t.dbh[i]; x = t.tpa[i]*d*d*0.0054542f0
            (sp == 40 || sp == 41) && (aspba += x)
            (sp == 24 || sp == 43) && (birba += x)
        end
        if lt3 >= 5f0
            eqwt[10] = 1f0
        elseif !lcnunder
            birba > aspba ? (eqwt[9] = 1f0) : (eqwt[8] = 1f0)
        elseif fwind > 4f0
            eqwt[_ls_findmod(164)] = 1f0
        else
            birba > aspba ? (eqwt[9] = 1f0) : (eqwt[8] = 1f0)
        end
    end

    # ---- post-selection natural-fuel candidates (fmcfmd.f:541-620) ----
    # Activity fuel (model 11): `_ffe_afwt!`; LATFUEL=false ⇒ AFWT=0 on natural stands.
    u = fs.user; cyr = Int(current_cycle_year(s)); hy = Int(fs.harvyr)
    if ict in (JPCT, MWCT, OACT)
        afwt = _ffe_afwt!(s, eqwt)                       # ls/fmcfmd.f:541-565
        eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0; eqwt[13] = 1f0
        ict == OACT && (eqwt[12] = 0f0; eqwt[13] = 0f0)   # oak never gets 12 or 13
    elseif ict == NHCT
        # northern hardwoods never get FM 10/12/13, and FM11 only with activity fuel (fmcfmd.f:567-580)
        afwt = max(0f0, 1f0 - Float32(cyr - hy) / 5f0)
        if fs.slchng >= 10f0 || fs.latfuel
            fs.latfuel = true
            afwt <= 0f0 && (fs.latfuel = false)
        end
        eqwt[11] = fs.latfuel ? 1f0 : 0f0
        eqwt[10] = 0f0; eqwt[12] = 0f0; eqwt[13] = 0f0
    elseif ict == RPCT
        # red/white pine: FM12 (red slash, <=2 yr) then FM11 (older slash, <=5 yr), else the natural fuels (fmcfmd.f:582-612)
        afwt = max(0f0, 1f0 - Float32(cyr - hy) / 5f0)
        if fs.slchng >= 10f0 || fs.latfuel
            fs.latfuel = true
            if (cyr - hy) <= 2
                eqwt[12] = 1f0; eqwt[11] = 0f0; eqwt[10] = 0f0; eqwt[13] = 0f0
            elseif (cyr - hy) > 2 && (cyr - hy) <= 5
                eqwt[11] = 1f0; eqwt[12] = 0f0; eqwt[10] = 0f0; eqwt[13] = 0f0
            else
                eqwt[10] = 1f0; eqwt[11] = 0f0; eqwt[12] = 1f0; eqwt[13] = 1f0
            end
            afwt <= 0f0 && (fs.latfuel = false)
        else
            eqwt[10] = 1f0; eqwt[11] = 0f0; eqwt[12] = 1f0; eqwt[13] = 1f0
        end
    elseif ict == ABCT
        eqwt[10] = 1f0; eqwt[11] = 0f0; eqwt[12] = 0f0; eqwt[13] = 0f0
    end

    return _fmdyn(sm, lg, eqwt, _FMD_XPTS_LS; iptr = _FMD_IPTR_LS, st = s)
end

# CR species → fuel-model cover-type metagroup (cr/fmcfmd.f:281-315). 1=OBCT oak-brush,
# 2=PJCT pinyon-juniper, 3=PPCT ponderosa, 4=WSCT white-spruce, 5=SFCT spruce-fir,
# 6=LPCT lodgepole, 7=MCCT mixed-conifer, 8=ASCT aspen.
@inline function _cr_fm_covtype(sp::Int)::Int
    (23 <= sp <= 27)                        && return 1   # OBCT oak brush
    (sp == 12 || sp == 16 || 29 <= sp <= 35) && return 2  # PJCT pinyon-juniper
    (sp == 13 || sp == 36)                  && return 3   # PPCT ponderosa, chihuahua pine
    (sp == 19)                              && return 4   # WSCT white spruce
    (sp == 1 || sp == 17 || sp == 18)       && return 5   # SFCT spruce-fir
    (sp == 11)                              && return 6   # LPCT lodgepole
    (sp in (2, 3, 4, 5, 6, 7, 8, 9, 10, 14, 15, 37)) && return 7  # MCCT mixed conifer
    (sp in (20, 21, 22, 28, 38))            && return 8   # ASCT aspen
    return 7                                              # default mixed conifer
end

# TT/UT share cr's fmcfmd algorithm (VARACD-branched); only the species→covtype map + a few species-role
# indices differ (tt/ut fmcfmd.f SELECT CASE(ISP)). Groups: OBCT1 PJCT2 PPCT3 WSCT4 SFCT5 LPCT6 MCCT7 ASCT8.
@inline function _tt_fm_covtype(sp::Int)::Int   # TT (18 sp): no OBCT/WSCT
    (sp == 4 || sp == 11 || sp == 12)       && return 2   # PJCT pinyon-juniper (PM,UJ,RM)
    (sp == 10)                              && return 3   # PPCT ponderosa
    (sp == 5 || sp == 8 || sp == 9)         && return 5   # SFCT spruce-fir (BS,ES,AF)
    (sp == 7)                               && return 6   # LPCT lodgepole
    (sp in (1, 2, 3, 17))                   && return 7   # MCCT mixed conifer (WB,LM,DF,OS)
    (sp in (6, 13, 14, 15, 16, 18))         && return 8   # ASCT aspen/hardwoods
    return 7
end
@inline function _ut_fm_covtype(sp::Int)::Int   # UT (24 sp): +OBCT oak
    (sp == 13)                              && return 1   # OBCT oak brush
    (sp in (11, 12, 14, 15, 16))            && return 2   # PJCT pinyon-juniper
    (sp == 10)                              && return 3   # PPCT ponderosa
    (sp == 5 || sp == 8 || sp == 9)         && return 5   # SFCT spruce-fir
    (sp == 7)                               && return 6   # LPCT lodgepole
    (sp in (1, 2, 3, 4, 17, 23))            && return 7   # MCCT mixed conifer
    (sp in (6, 18, 19, 20, 21, 22, 24))     && return 8   # ASCT aspen/hardwoods
    return 7
end
# Western fmcfmd per-variant role params (cr_select_fuel_models generalization).
@inline _fm_covtype(v::AbstractVariant, sp::Int) =
    v isa Teton ? _tt_fm_covtype(sp) : v isa Utah ? _ut_fm_covtype(sp) : _cr_fm_covtype(sp)
@inline _fm_ppct_sp(v::AbstractVariant) = (v isa Teton || v isa Utah) ? 10 : 13   # ponderosa index (lppdom)
# ASCT lcundr crown-cover EXCLUSION set (tt/ut/cr fmcfmd ASCT SELECT CASE(ISP)): species skipped in the CVR10 sum.
@inline _fm_asct_excl(v::AbstractVariant, sp::Int) =
    v isa Teton ? (sp in (4, 6, 11, 12, 13, 14, 15, 16, 18)) :
    v isa Utah  ? (sp == 6 || (11 <= sp <= 16) || (18 <= sp <= 22) || sp == 24) :
                  (sp == 12 || sp == 16 || (20 <= sp <= 35) || sp == 38)

# The snag biomass BD of the TT/UT/CR fuel-model rules (vut/fmcfmd.f:484-496 OBCT, :588-600 PPCT): per snag record,
# each still-standing pool at its own CURRENT height — SNVIH = FMSVOL(I,HTIH)·DENIH if HTIH ≤ USHT, SNVIS likewise on
# HTIS — then BD += (SNVIS+SNVIH)·V2T(SPS). FMSVOL is the death-form (DBHS,HTDEAD) volume top-killed at the current
# height (`ffe_west_snag_vol_at`, as FMDOUT uses). A snag whose top broke below USHT (inventory snags break at entry)
# counts even though its death height is above it. `usht = Inf32` drops the height test (OBCT).
function _fmcfmd_snag_bd(s::StandState, usht::Float32)::Float32
    sn = s.fire.snags; v2t = coef_col(s.coef, :v2t); bd = 0f0; tr = dbgr_vol(s, "FMCFMD")
    @inbounds for k in eachindex(sn.sp)
        snvis = 0f0; snvih = 0f0
        sp = Int(sn.sp[k])
        if sn.den_hard[k] > 0f0 && sn.htcur[k] <= usht
            tr && _tr_fmsvol(s, sp, sn.dbh[k], sn.height[k], sn.htcur[k]; own = dbg(s, "FMCFMD"))
            snvih = ffe_west_snag_vol_at(s, sp, sn.dbh[k], sn.height[k], sn.htcur[k]; always = true) * sn.den_hard[k]
        end
        if sn.den_soft[k] > 0f0 && sn.htcur_soft[k] <= usht
            tr && _tr_fmsvol(s, sp, sn.dbh[k], sn.height[k], sn.htcur_soft[k]; own = dbg(s, "FMCFMD"))
            snvis = ffe_west_snag_vol_at(s, sp, sn.dbh[k], sn.height[k], sn.htcur_soft[k]; always = true) * sn.den_soft[k]
        end
        bd += (snvis + snvih) * (v2t[sp] / 2000f0)     # V2T rescaled /2000 at fmvinit.f:1094
    end
    return bd
end

# FMAVH (fire/vut/fmcfmd.f:166-178; CR, TT, UT): the mean height of the 40 TALLEST trees per acre. AVHT40 takes the 40 thickest.
function _fmcfmd_avh(s::StandState)
    t = s.trees; t.n == 0 && return 0f0
    idx = view(s.scratch.stat_idx, 1:t.n); _rdpsrt!(view(t.height, 1:t.n), idx)
    ssumn = 0f0; avh = 0f0
    @inbounds for i in idx
        p = t.tpa[i]
        ssumn + p > 40f0 && (p = 40f0 - ssumn)
        ssumn += p; avh += t.height[i] * p
        ssumn >= 40f0 && break
    end
    return ssumn > 0f0 ? avh / ssumn : 0f0
end

"""
    cr_select_fuel_models(s, mois, sm, lg) -> [(model, weight)]

CR FFE fuel-model selection (cr/fmcfmd.f `CASE('CR')`). CR is COVER-TYPE based (like the
western TT/UT variants), NOT forest-type like SN: accumulate BA into 8 metagroups, pick the
dominant cover type (>50% BA, else mixed conifer), then per-cover-type rules build the
candidate `eqwt`, plus the always-added natural-fuel candidates 10 & 12; `_fmdyn` resolves
by the actual (SMALL,LARGE) fuel load. IN PROGRESS: MCCT (mixed conifer) fully ported +
validated (crt01); the biomass-heavy cover types (OB/PP/WS/SF/LP/AS) and the exact FMSSTAGE
structure class (`sstage.f`) are follow-ups — see docs/archive/ports/CR.md.
"""
function cr_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32)
    t = s.trees; fs = s.fire
    percov = fs.percov
    fwind = fs.swind * fire_wind_reduction(percov)
    ldry = (let yr = Int(current_cycle_year(s)); yr >= Int(s.fire.user.idryb) && yr <= Int(s.fire.user.idrye) end)   # DROUGHT (IDRYB..IDRYE)
    NSP = nspecies(s.variant)                       # CR=38, UT=24, TT=18 (fmcfmd shared, VARACD-branched)
    fmavh = _fmcfmd_avh(s); usht = 0.5f0 * fmavh   # UNDERSTORY = HT ≤ 0.5·FMAVH (fmcfmd.f:182)
    ctba = zeros(Float32, 8)                        # per-cover-type BA (CTBA)
    usba = zeros(Float32, 8)                        # per-cover-type UNDERSTORY BA (USBA, HT≤USHT; for LCUNDR)
    fmtba = zeros(Float32, NSP)                     # per-species BA (FMTBA — LPPDOM)
    sumtpa = 0f0; sumd = 0f0; sumd2 = 0f0           # ΣFMPROB, Σ(FMPROB·DBH), Σ(FMPROB·DBH²) — avg DBH / QMD
    @inbounds for i in 1:t.n
        t.tpa[i] > 0f0 || continue
        sp = Int(t.species[i]); d = t.dbh[i]
        x = t.tpa[i] * d * d * 0.0054542f0
        ct = _fm_covtype(s.variant, sp)
        ctba[ct] += x
        t.height[i] <= usht && (usba[ct] += x)     # understory BA (fmcfmd.f:203-231)
        (1 <= sp <= NSP) && (fmtba[sp] += x)
        sumtpa += t.tpa[i]; sumd += t.tpa[i] * d; sumd2 += t.tpa[i] * d * d
    end
    # LCUNDR: coniferous understory present (fmcfmd.f:368) — PPCT+WSCT+SFCT+LPCT+MCCT understory BA > 1
    lcundr = (usba[3] + usba[4] + usba[5] + usba[6] + usba[7]) > 1f0
    avgdbh = sumtpa > 1f-6 ? sumd / sumtpa : 0f0
    qmd = sumtpa > 1f-6 ? sqrt(sumd2 / sumtpa) : 0f0
    stndba = 0f0; @inbounds for k in eachindex(ctba); stndba += ctba[k]; end   # fmcfmd.f:327-330 left-to-right (Base.sum reassociates)
    # dominant cover-type metagroup: first > 50% BA, else mixed conifer (MCCT=7) (fmcfmd.f:331-343); with no trees /
    # no BA the PREVIOUS call's ICT (OLDICT — fmvinit.f initialises it to 6, lodgepole). jl used MCCT on bare stands
    # (MEASURED FVStt_g16 3333677010690 1992: live ICT 6 ⇒ FMD 2, jl ICT 7 ⇒ FMD 8; flame 12.7 / 1.97).
    ict = 7
    if t.n > 0 && stndba > 0.001f0
        for i in 1:8
            if ctba[i] / stndba > 0.5f0
                ict = i; break
            end
        end
    else
        ict = fs.covtyp_ict > 0 ? Int(fs.covtyp_ict) : 6          # OLDICT (cr|tt|ut/fmvinit.f OLDICT = 6)
    end
    fs.covtyp_ict = Int32(ict)                                      # fmcfmd.f label 10: OLDICT = ICT
    # LPPDOM: is ponderosa the single highest-BA species? (fmcfmd.f:811-822; CR J=13, UT/TT J=10)
    pp_sp = _fm_ppct_sp(s.variant)
    # FMTBA is the FMCOM array FMCBA filled (stale after a fire kill: CTBA is rebuilt from the now-zero FMPROB, FMTBA is not).
    fmtba_c = length(fs.fmtba) >= NSP ? fs.fmtba : fmtba
    lppdom = true
    @inbounds for i in 1:NSP
        (i != pp_sp && fmtba_c[i] > fmtba_c[pp_sp]) && (lppdom = false)
    end
    # IFMST structure class = FMSSTAGE (sstage.f) — already ported + validated bit-exact vs the SSTAGE
    # "Structural statistics" report as `structure_class`. Called with the CR fmcfmd params
    # (fmcfmd.f:388-398): GAPPCT=20, SSDBH=5, SAWDBH=18 (12 for lodgepole ICT=6), CCMIN=5, TPAMIN=200,
    # PCTSMX=30 — distinct from the STRCLASS-report defaults (gappct=30, sawdbh=25). (The crown-width fix
    # in fmcba/structure_class — cr_cwcalc, not the 0.5-default crown_width — makes this return the right
    # class, e.g. crt01 MCCT → IFMST 3 → model 10.)
    sawdbh = ict == 6 ? 12f0 : 18f0
    uttt = s.variant isa Teton || s.variant isa Utah
    # tt/ut fmcfmd.f:381-383: UT/TT call FMSSTAGE with the common TPAMIN/CCMIN/PCTSMX/SAWDBH/SSDBH/GAPPCT (the
    # STRCLASS/KSSTAG values), only CR hard-codes the Oct-04 workshop set (:388-398).
    dbgr(s, "FMCFMD") && trf(s, "(' IN FMCFMD, ICT,LCUNDR=',I3,L2,' CTBA=',8F6.2/' USBA=',8F6.2)", ict, lcundr, ctba, usba)   # fmcfmd.f:371, ahead of FMSSTAGE
    ifmst = uttt ? structure_class(s; ffe = true).class :
                   structure_class(s; ffe = true, thresh = (20f0, 5f0, sawdbh, 5f0, 200f0, 30f0)).class
    tiny = 0f0                                     # TINY: set on a loopback into PJCT when SMALL ≤ 0
    imodty = Int(s.plot.model_type)
    # USCT = dominant UNDERSTORY cover-type group (fmcfmd.f:348-364): argmax(USBA), else ICT.
    usct = ict; ybest = -1f0; usbatot = 0f0
    for i in 1:8; usbatot += usba[i]; end
    if usbatot > 0f0
        for i in 1:8
            usba[i] > ybest && (usct = i; ybest = usba[i])
        end
    end
    if dbgr(s, "FMCFMD")
        trl(s, "IFMST=", ifmst)
    end
    eqwt = zeros(Float32, _FMD_ICLSS)
    # GOTO-111 loopback (fmcfmd.f:407): some cover-type rules reassign ICT and re-dispatch.
    # eqwt is NOT reset on loopback (the triggering branch sets nothing before GOTO 111), so a
    # loopback is simply re-running the dispatch with the new ICT. Bounded pass count = backstop.
    for _pass in 1:5
    redo_ict = 0                                   # >0 ⇒ loop back and re-dispatch with this ICT
    if ict == 1                                    # OBCT oak-brush (fmcfmd.f:413-518, CR)
        if fwind <= 7f0
            eqwt[8] = 1f0                           # low wind ⇒ model 8 (the common case)
        elseif ctba[1] <= 0f0                       # CTBA(OBCT)==0 ⇒ model 5
            eqwt[5] = 1f0
        else
            p2t = _FM_P2T; v2t = coef_col(s.coef, :v2t)
            # X: the mean height of the oaks (UT species 13, CR 23-27; TT has none: GO TO 60 with X = 0), over IND1. CR's loop
            # has IND1(J) with J the species (vut/fmcfmd.f:450): docs/patches/cr_fmcfmd_oak_height.patch.
            xh = 0f0; psum = 0f0; bl = 0f0; bd = 0f0
            if !(s.variant isa Teton)
                ut = s.variant isa Utah; ind1 = _ind1_order(s)
                @inbounds for i in ind1
                    j = Int(t.species[i]); (ut ? j == 13 : 23 <= j <= 27) || continue
                    xh += t.height[i] * t.tpa[i]; psum += t.tpa[i]
                end
            end
            @inbounds for i in 1:t.n
                t.tpa[i] > 0f0 || continue
                spi = Int(t.species[i]); dd = t.dbh[i]; hh2 = t.height[i]; pr = t.tpa[i]
                xv = _ffe_crownw(s, i, spi, dd, hh2, Int(t.crown_pct[i]))   # BL over ALL trees (NO USHT filter)
                bl += xv[1] * pr * p2t
                for j in 2:6
                    bl += (xv[j] + t.ffe_oldcrw[j - 1, i]) * pr * p2t
                end
                dbgr_vol(s) && _tr_fmsvol(s, spi, dd, hh2; dead = false, own = false)
                bl += pr * v2t[spi] * p2t * _fmsvl2_live_total(s, i, spi, dd, hh2)  # bole; v2t RAW ⇒ ·P2T
            end
            x = psum > 1f-6 ? xh / psum : 0f0
            bd += _fmcfmd_snag_bd(s, Inf32)                                # snags (NO height filter for OBCT)
            bd = bd + lg + sm                                               # + LARGE + SMALL down-wood
            y = (bd + bl) > 1f-6 ? 100f0 * bd / (bd + bl) : 0f0
            if x <= 2f0 || y <= 50f0
                eqwt[5] = 1f0
            elseif x > 6f0 && y > 50f0
                eqwt[4] = 1f0
            else                                                           # 2<X≤6, Y>50: model 4/5 blend
                w4 = _fm_algslp2(x, 2f0, 6f0, 0f0, 1f0); eqwt[4] = w4; eqwt[5] = 1f0 - w4
            end
        end
    elseif ict == 2 && uttt                        # PJCT, UT/TT (tt/fmcfmd.f:545-555)
        if (sm + lg + tiny) > 0f0 && fwind > 7f0 && percov > 20f0
            eqwt[ldry ? 6 : 5] = 1f0
        else
            eqwt[8] = 1f0
        end
    elseif ict == 2                                # PJCT pinyon-juniper (fmcfmd.f:530-543, CR) — pure PERCOV
        if percov <= 25f0
            eqwt[2] = 1f0
        elseif percov <= 35f0
            eqwt[2] = 1f0 - (percov - 25f0) / 10f0; eqwt[5] = 1f0 - (35f0 - percov) / 10f0
        elseif percov <= 45f0
            eqwt[5] = 1f0
        elseif percov <= 55f0
            eqwt[5] = 1f0 - (percov - 45f0) / 10f0; eqwt[6] = 1f0 - (55f0 - percov) / 10f0
        else
            eqwt[6] = 1f0
        end
    elseif ict == 4                                # WSCT white spruce (fmcfmd.f:671-690, CR)
        if percov <= 40f0
            eqwt[2] = 1f0
        else
            (ifmst >= 4 && avgdbh > 12f0) ? (eqwt[10] = 1f0) : (eqwt[8] = 1f0)
        end
    elseif ict == 5 && uttt                        # SFCT, UT/TT (tt/fmcfmd.f:727-733)
        eqwt[ifmst <= 2 ? 2 : 8] = 1f0
    elseif ict == 6 && uttt                        # LPCT, UT/TT (tt/fmcfmd.f:754-783)
        sifm = unsafe_trunc(Int, s.plot.sp_site_index[7])          # SIFM = INT(SITEAR(7)), SIBRK = 20
        if sifm < 20
            eqwt[5] = 1f0
        elseif sumtpa > 1000f0
            eqwt[(fmavh <= 10f0 || fwind > 7f0) ? 5 : 8] = 1f0
        else
            eqwt[ifmst <= 2 ? 2 : 8] = 1f0
        end
    elseif ict == 5                                # SFCT spruce-fir (fmcfmd.f:695-727, CR)
        if ifmst == 0
            eqwt[2] = 1f0
        elseif ifmst == 1
            qmd > 1f0 ? (eqwt[5] = 1f0) : (eqwt[2] = 1f0)
        elseif ifmst == 2
            eqwt[8] = 1f0
        else                                       # IFMST 3–6
            eqwt[10] = 1f0
        end
    elseif ict == 6                                # LPCT lodgepole (fmcfmd.f:742-759, CR)
        if ifmst == 0 || ifmst == 1 || ifmst == 5
            eqwt[5] = 1f0
        elseif ifmst == 2
            eqwt[8] = 1f0
        else                                       # IFMST 3,4,6
            eqwt[10] = 1f0
        end
    elseif ict == 7 && uttt                        # MCCT, UT/TT (tt/fmcfmd.f:873-930)
        if percov <= 50f0
            if sumtpa > 1000f0
                eqwt[ldry ? 2 : (fmavh <= 10f0 ? 5 : 8)] = 1f0
            else
                # UT: pinyon-juniper present with spruce-fir or white fir (sp 4, LWFOK) ⇒ 5 (6 dry)
                lwfok = s.variant isa Utah && any(i -> t.tpa[i] > 0f0 && t.species[i] == 4, 1:t.n)
                if s.variant isa Utah && ctba[2] > 0f0 && (ctba[5] > 0f0 || lwfok)
                    eqwt[ldry ? 6 : 5] = 1f0
                else
                    eqwt[ldry ? 2 : 8] = 1f0
                end
            end
        else
            eqwt[lppdom ? 9 : 8] = 1f0
        end
    elseif ict == 7                                # MCCT mixed conifer (fmcfmd.f:827-869, CR)
        if lppdom
            eqwt[9] = 1f0
        elseif ifmst == 0
            ldry ? (eqwt[1] = 1f0) : (eqwt[2] = 1f0)
        elseif ifmst == 1
            ldry ? (eqwt[6] = 1f0) : (eqwt[5] = 1f0)
        elseif ifmst == 2
            ldry ? (eqwt[6] = 1f0) : (eqwt[8] = 1f0)
        elseif ifmst == 3 || ifmst == 4 || ifmst == 6
            eqwt[10] = 1f0
        elseif ifmst == 5
            if percov >= 55f0
                eqwt[8] = 1f0
            elseif percov < 45f0
                eqwt[2] = 1f0
            else
                eqwt[2] = 1f0 - (percov - 45f0) / 10f0
                eqwt[8] = 1f0 - (55f0 - percov) / 10f0
            end
        end
    elseif ict == 8                                # ASCT aspen (fmcfmd.f:936-1020, CR)
        if ctba[8] / max(1f-3, stndba) > 0.80f0    # aspen-DOMINANT (>80% BA)
            # (VARACD≠UT ∧ ≠TT ∧ IMODTY==1) → model 2 (CR SW-mixed), ELSE model 5 (fmcfmd.f ASCT)
            (s.variant isa CentralRockies && imodty == 1) ? (eqwt[2] = 1f0) : (eqwt[5] = 1f0)
        elseif lcundr                              # conifer understory present ⇒ COVOLP crown cover CVR10
            # Sum crown area (sq ft/ac) of trees HT>10 EXCLUDING sp {12,16,20:35,38} (fmcfmd.f:988-1000),
            # then COVOLP (canopy cover %). CVR10>40 ⇒ model 8, else model 2.
            cccoef = Float32(s.control.cc_coef)
            area = 0f0
            @inbounds for i in 1:t.n
                (t.tpa[i] > 0f0 && t.height[i] > 10f0) || continue
                spi = Int(t.species[i])
                _fm_asct_excl(s.variant, spi) && continue    # per-variant CVR10 exclusion set
                cw = stored_crwdth(s, i)   # XW=CRWDTH(I) (clamped [0.5,99.9])
                area += ((cw * cw) * t.tpa[i]) * 0.785398f0     # XWID(J) = XW*XW*FMPROB(I)*0.785398 (REAL)
            end
            cvr10 = covolp(cccoef, area)                    # fmcfmd.f:1002 CALL COVOLP
            eqwt[cvr10 > 40f0 ? 8 : 2] = 1f0
        elseif (ctba[3] + ctba[4] + ctba[5] + ctba[6] + ctba[7]) > 1f0   # PPCT+WSCT+SFCT+LPCT+MCCT
            redo_ict = 7                           # ⇒ reprocess as MCCT (GOTO 111)
        elseif ctba[1] > 1f0
            redo_ict = 1                           # ⇒ reprocess as OBCT
        elseif ctba[2] > 1f0
            redo_ict = 2                           # ⇒ reprocess as PJCT
            sm <= 0f0 && (tiny = 1f-3)
        end
    elseif ict == 3                                # PPCT ponderosa (fmcfmd.f:562-665, CR)
        if percov > 60f0                           # PERCOV>60 branch (fmcfmd.f:643-665) — no understory biomass
            if fwind > 7f0
                if ctba[2] / max(1f-3, stndba) > 0.2f0    # PJCT pinyon-juniper component
                    eqwt[ldry ? 6 : 5] = 1f0
                elseif ifmst == 6
                    eqwt[lcundr ? 5 : 2] = 1f0
                else
                    eqwt[9] = 1f0
                end
            else
                eqwt[9] = 1f0
            end
        else                                       # PERCOV≤60 branch (fmcfmd.f:571-631) — understory BL/BD biomass
            p2t = _FM_P2T; v2t = coef_col(s.coef, :v2t)
            bl = 0f0; bd = 0f0; tr = dbgr_vol(s, "FMCFMD")
            @inbounds for i in 1:t.n
                t.height[i] <= usht || continue
                tr && _tr_fmsvol(s, Int(t.species[i]), t.dbh[i], t.height[i]; dead = false, own = dbg(s, "FMCFMD"))
                t.tpa[i] > 0f0 || continue
                spi = Int(t.species[i]); dd = t.dbh[i]; hh2 = t.height[i]
                xv = _ffe_crownw(s, i, spi, dd, hh2, Int(t.crown_pct[i]))   # (0..5) crown biomass (pounds)
                bl += xv[1] * t.tpa[i] * p2t                                # foliage (current crown only)
                for j in 2:6
                    bl += (xv[j] + t.ffe_oldcrw[j - 1, i]) * t.tpa[i] * p2t # wood j: current + OLDCRW(j-1)
                end
                bl += t.tpa[i] * v2t[spi] * p2t * _fmsvl2_live_total(s, i, spi, dd, hh2)  # bole; v2t is RAW ⇒ ·P2T
            end
            bd = _fmcfmd_snag_bd(s, usht)                              # understory snags, by current height
            y = (bd + bl) > 1f-6 ? 100f0 * bd / (bd + bl) : 0f0
            if (bd + bl) > 0f0
                if fwind > 7f0
                    if y <= 50f0
                        (usct == 1 || usct == 2) ? (redo_ict = usct) : (eqwt[5] = 1f0)  # OBCT/PJCT loopback
                        (redo_ict == 2 && sm <= 0f0) && (tiny = 1f-3)
                    else
                        eqwt[6] = 1f0
                    end
                else
                    eqwt[uttt ? 8 : 5] = 1f0       # tt/fmcfmd.f:632-636: UT/TT model 8, CR model 5
                end
            else
                eqwt[2] = 1f0
            end
        end
    end
    redo_ict == 0 && break
    ict = redo_ict
    end                                            # end GOTO-111 loopback loop
    # ALL CR cover-type fuel-model rules are now ported: OBCT/PJCT/PPCT(both PERCOV branches)/WSCT/SFCT/
    # LPCT/MCCT/ASCT(dominant + LCUNDR-COVOLP + MCCT/OBCT/PJCT loopback), plus the GOTO-111 loopback infra
    # (PPCT FWIND>7 Y≤50 → USCT OBCT/PJCT; ASCT → MCCT/OBCT/PJCT). SFCT/WSCT residuals near the model-8-vs-10 boundary track the F3 down-wood-fuel
    # magnitude (jl cwd pools), not these rules.
    # Post-activity window (cr/fmcfmd.f:1033-1039) and the always-added natural-fuel candidates (:1045-1046).
    afwt = _ffe_afwt!(s, eqwt)
    eqwt[10] = 1f0 - afwt
    eqwt[12] = 1f0
    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

# MAPDRY (ie/fmcba.f:82) habitat KODTYP → IDRY class (1=dry grassy, 2=dry shrubby); absent ⇒ 0 (other).
# IE and KT are bit-identical (verified). EM/BM/CI pass their own MAPDRY when their FFE lands.
const _IE_MAPDRY = Dict{Int,Int}(
    130 => 1, 140 => 1, 210 => 1, 220 => 1, 230 => 1,                       # dry grassy (PIPO/PSME grass)
    161 => 2, 170 => 2, 171 => 2, 172 => 2, 180 => 2, 181 => 2, 182 => 2,   # dry shrubby (PIPO/PSME shrub)
    310 => 2, 311 => 2, 312 => 2, 313 => 2)

"""
    ie_dry_class(s)

IE, KT and BC, {ie,kt,bc}/fmcba.f, first year: the dryness class of the stand's habitat, kept in IDRYB. A SETSITE later on does not
change it. FMKOD = KODTYP at FMSDIT (fmsdit.f:70), and ie/kt habtyp.f end with KODTYP = MTYPE(ITYPE) (ie:147, kt:121): the
representative habitat code of the stand's ITYPE group, NOT the input code (jl kept the KT KKTYPE index 41 where the live FMKOD is
310: KT 4718785010690 fuel model 8 vs live 9). BC's KODTYP is IBEC (becset.f:1100)."""
function ie_dry_class(s::StandState)::Int32
    it = Int(s.plot.habitat_input)
    fmkod = s.variant isa Kootenai && 1 <= it <= length(KT_MTYPE) ? Int(KT_MTYPE[it]) :
            s.variant isa InlandEmpire && 1 <= it <= length(IE_MTYPE) ? Int(IE_MTYPE[it]) : Int(s.plot.habitat_code)
    return Int32(get(_IE_MAPDRY, fmkod, 0))
end

"""IE-family FMCFMD candidate selection (ie/fmcfmd.f): MAPDRY habitat→dryness class → a base fuel model
weighted by canopy cover, plus the always-added natural-fuel candidates {10,12,13}. FMDYN then resolves
the (SMALL,LARGE) down-wood point among the weighted models. Activity fuels (models 11/14 via
AFWT/SLCHNG/LATFUEL) come from `_ffe_afwt!` — natural stands take LATFUEL=false ⇒ AFWT=0 (same as SN/NE/CR)."""
function ie_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32)
    percov = s.fire.percov
    eqwt = zeros(Float32, _FMD_ICLSS)
    idry = s.fire.user.idryb                                     # NIFMHAB: the class FMCBA found in its first year (`ie_dry_class`)
    # Canopy-cover split: ALGSLP(PERCOV, X=[30,50], Y=[0,1]) — high-cover weight → model 9 (fmcfmd.f:61-77).
    wt9 = _fm_algslp2(percov, 30f0, 50f0, 0f0, 1f0)   # ALGSLP: Y1+((Y2-Y1)/(X2-X1))*(XX-X1) = (1/20)·(PERCOV−30), not /20
    wt_lo = 1f0 - wt9
    if idry == 1                                                 # dry grassy: model 1 (low cover) + 9 (high)
        eqwt[1] = wt_lo; eqwt[9] = wt9
    elseif idry == 2                                             # dry shrubby: model 2 + 9
        eqwt[2] = wt_lo; eqwt[9] = wt9
    else                                                         # all other habitats: model 8
        eqwt[8] = 1f0
    end
    # Post-activity window (ie/fmcfmd.f:170-177, EQWT(11)/(14)) and the natural-fuel candidates 10/12 = 1−AFWT, 13.
    afwt = _ffe_afwt!(s, eqwt; m14 = true)
    eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0 - afwt; eqwt[13] = 1f0
    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

"""EM FMCFMD candidate selection (em/fmcfmd.f): the two candidate models come from the habitat table
EMMD ((M1,M2)=MD1/MD2[IEMTYP]), split by PERCOV via ALGSLP([30,50]) — WT1(1)→M1, WT1(2)→M2 — plus the
natural-fuel candidates {10,12,13}. IEMTYP (the EM habitat subscript 1..122) is recomputed from the stand's
habitat code via the growth-port em_habtyp. Activity fuels (11/14): `_ffe_afwt!`."""
function em_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32)
    percov = s.fire.percov
    eqwt = zeros(Float32, _FMD_ICLSS)
    # fmcba.f:451 ENTRY EMMD: M1=MD1(IEMTYP). em_site_index_setup! already stores IEMTYP (em/habtyp.f's JTYPE
    # subscript) in p.habitat_code (site_index.jl:174) — re-running em_habtyp on it double-mapped (hab 323 →
    # IEMTYP 48 → em_habtyp(48) → 1 ⇒ MD1/MD2 = 8/8 instead of 2/8), dropping live's model-2 candidate.
    iemtyp = Int(s.plot.habitat_code)
    m1, m2 = em_md_models(iemtyp)                               # EMMD: (MD1,MD2)[iemtyp]
    wt2 = _fm_algslp2(percov, 30f0, 50f0, 0f0, 1f0)   # ALGSLP(PERCOV,[30,50],[0,1]) = (1/20)·(PERCOV−30) (algslp.f), not /20
    eqwt[m1] += 1f0 - wt2                                        # WT1(1) → M1 (low cover)
    eqwt[m2] += wt2                                              # WT1(2) → M2 (high cover)
    afwt = _ffe_afwt!(s, eqwt; m14 = true)                       # em/fmcfmd.f post-activity window (EQWT(11)/(14))
    eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0 - afwt; eqwt[13] = 1f0  # natural fuels ASSIGNED (overwrite M1/M2 if 10/12/13)
    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

"""CI FMCFMD candidate selection (ci/fmcfmd.f) — cover-type-group (ICT=MAPPVG[ICINDX], 1..11) based, with a
grand-fir-understory sub-model for ICT 5:6. ICINDX is stashed in p.habitat_input by the CI site setup.
PRLONG = BA-fraction in long-needle pines (sp 1,10). Activity fuels (11/14): `_ffe_afwt!`."""
function ci_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32)
    t = s.trees; coef = s.coef; percov = s.fire.percov
    eqwt = zeros(Float32, _FMD_ICLSS)
    icindx = Int(s.plot.habitat_input); ict = ci_pvg(icindx)
    # PRLONG: BA-fraction in sp {1,10} (long-needle pines). FMTBA = per-species BA (ci/fmcba.f uses 0.0054542·D²·TPA).
    # ci/fmcba.f:332 FMTBA(KSP) += FMPROB·DBH·DBH·0.0054542 per record, then ci/fmcfmd.f:124-132 STNDBA/PRLONG sum
    # FMTBA over SPECIES 1..MAXSP (not per record) — the Float32 association of the BM fix (bm/fmcfmd.f:130).
    fmtba = fmcfmd_fmtba(s, nspecies(s.variant))
    prlong = 0f0; stndba = 0f0
    @inbounds for sp in 1:length(fmtba)
        stndba += fmtba[sp]
        (sp == 1 || sp == 10) && (prlong += fmtba[sp])
    end
    prlong = (prlong > 0.01f0 && stndba > 0.01f0) ? prlong / stndba : 0f0
    alg(v, x1, x2) = _cr_algslp2(Float32(v), Float32(x1), Float32(x2), 0f0, 1f0)   # ALGSLP(v,[x1,x2],[0,1])
    if 1 <= ict <= 4
        k = ict == 1 ? 1 : ict == 2 ? (ci_s9b(icindx) == 1 ? 5 : 2) : ict == 3 ? 5 : 2
        w2 = alg(percov, 30, 50); w1 = 1f0 - w2
        w1 > 0f0 && (eqwt[k] += w1)
        w2 > 0f0 && (eqwt[9] += w2 * prlong; eqwt[8] += w2 * (1f0 - prlong))
    elseif ict == 5 || ict == 6
        k = ict == 5 ? 2 : 5
        # grand-fir (sp 4) sapling (DBH≤3) understory: avg crown ratio CRGF (%) + crown-cover CCGF (%).
        crgf = 0f0; fmtpa = 0f0; totcra = 0f0
        @inbounds for i in 1:t.n
            (t.tpa[i] > 0f0 && t.species[i] == 4 && t.dbh[i] <= 3f0) || continue
            crgf += t.tpa[i] * Float32(t.crown_pct[i]); fmtpa += t.tpa[i]
            cw = crown_width(coef, s.species.code2[4], t.dbh[i], t.height[i], Float32(t.crown_pct[i]), 0,
                             s.plot.latitude, s.plot.longitude, s.plot.elevation)
            totcra += 3.1415927f0 * cw * cw / 4f0 * t.tpa[i]
        end
        crgf = fmtpa > 0f0 ? crgf / fmtpa : 0f0
        lcrgf = crgf >= 75f0
        ccgf = 100f0 * (1f0 - fexp(-totcra / 43560f0))
        if lcrgf
            w2 = alg(ccgf, 50, 70); w1 = 1f0 - w2       # WT1 on CCGF
            if w1 > 0f0
                u2 = alg(percov, 40, 60); u1 = 1f0 - u2  # WT2 on PERCOV
                u1 > 0f0 && (eqwt[k] += w1 * u1)
                u2 > 0f0 && (eqwt[9] += w1 * u2 * prlong; eqwt[8] += w1 * u2 * (1f0 - prlong))
            end
            if w2 > 0f0
                if w2 == 1f0
                    eqwt[5] += w2
                else
                    u2 = alg(percov, 40, 60); u1 = 1f0 - u2
                    u1 > 0f0 && (eqwt[5] += w2 * u1)
                    u2 > 0f0 && (eqwt[9] += w2 * u2 * prlong; eqwt[8] += w2 * u2 * (1f0 - prlong))
                end
            end
        else                                              # no significant long-crown GF understory
            w2 = alg(percov, 40, 60); w1 = 1f0 - w2
            w1 > 0f0 && (eqwt[k] += w1)
            w2 > 0f0 && (eqwt[9] += w2 * prlong; eqwt[8] += w2 * (1f0 - prlong))
        end
    else                                                  # ICT 7:11
        eqwt[8] = 1f0
    end
    afwt = _ffe_afwt!(s, eqwt; m14 = true)                 # ci/fmcfmd.f:334-341 post-activity window (EQWT(11)/(14))
    eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0 - afwt; eqwt[13] = 1f0
    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

# COVOLP (covolp.f): canopy cover % from a set of per-tree crown areas CRAREA over idx[lo:hi].
@inline function _bm_covolp(idx::Vector{Int}, lo::Int, hi::Int, wk6::Vector{Float32}, cccoef::Float32)::Float32
    hi < lo && return 0f0
    ssum = 0f0
    @inbounds for ii in lo:hi; ssum += wk6[idx[ii]]; end
    return covolp(cccoef, ssum)
end

"""
    bm_stage(s) -> (cova, covb, la)

BMSTAGE (bm/fmcfmd.f:337): a stripped SSTAGE that stratifies the stand into at most two canopy layers by
the largest height gap (>= max(10ft, 30% of the taller tree), ladder trees < 2 TPA absorbed), returns the
upper/lower stratum canopy cover (COVA/COVB, %) via COVOLP and a per-tree upper-layer membership flag LA.
CRWDTH is the stored CWIDTH array.
"""
function bm_stage(s::StandState; prob::AbstractVector{Float32} = s.trees.tpa)
    t = s.trees; n = t.n
    cccoef = Float32(s.control.cc_coef)
    la = falses(n)
    wk6 = zeros(Float32, n)
    # bm/fmcfmd.f BMSTAGE `WK6(I)=CRWDTH(I)`: the width the last CWIDTH stored (fvs.f:217 / gradd.f:254), not one from the
    # current DBH/BA — REGENT has already moved a sub-4.5-ft record's DBH when a fire burns
    cwof(i) = stored_crwdth(s, i)
    idx = Int[]; sprob = 0f0
    @inbounds for i in 1:n
        sprob += prob[i]
        prob[i] > 0.00001f0 && push!(idx, i)
    end
    ntrees = length(idx)
    ntrees == 0 && return (0f0, 0f0, la)
    ht = t.height
    crs1 = 0f0; crs2 = 0f0
    is1i1 = 1; is1i2 = ntrees; is2i1 = 0; is2i2 = ntrees
    if ntrees <= 1
        i = idx[1]; w = cwof(i)
        crs1 = w * w * prob[i] * 0.785398f0 / 43560f0
        is1i1 = 1; is1i2 = 1
    else
        rdpsrt!(ntrees, ht, idx, false)                     # HT descending; idx[1] = tallest
        @inbounds for ii in 1:ntrees
            i = idx[ii]; w = cwof(i)
            wk6[i] = w * w * prob[i] * 0.785398f0          # crown area (sqft/ac)
        end
        diff1 = -1f20; id1i1 = 0; id1i2 = 0
        iilg = 1; ilarge = idx[iilg]; sumprb = 0f0
        @inbounds for ii in 2:ntrees
            ismall = idx[ii]
            x = max(10f0, ht[ilarge] * 30f0 * 0.01f0)
            if ht[ismall] < ht[ilarge] - x
                if prob[ismall] + sumprb < 2f0
                    sumprb += prob[ismall]
                else
                    dff = ht[ilarge] - ht[ismall]
                    if dff > diff1
                        diff1 = dff; id1i1 = iilg; id1i2 = ii
                    end
                    ilarge = ismall; iilg = ii; sumprb = 0f0
                end
            else
                if prob[ismall] + sumprb < 2f0
                    sumprb += prob[ismall]
                else
                    ilarge = ismall; iilg = ii; sumprb = 0f0
                end
            end
        end
        nstr = 1
        if id1i1 > 0
            nstr = 2; is1i2 = id1i1; is2i1 = id1i2; is2i2 = ntrees
        end
        is1i2 = max(is1i2, is2i1 - 1)
        crs1 = _bm_covolp(idx, is1i1, is1i2, wk6, cccoef)
        is1ok = crs1 > 5f0 ? 1 : 0
        is2ok = 0
        if nstr >= 2
            crs2 = _bm_covolp(idx, is2i1, is2i2, wk6, cccoef)
            is2ok = crs2 > 5f0 ? 1 : 0
        end
        nstr = is1ok + is2ok
        if nstr == 0 && sprob >= 200f0
            crs2 = 0f0; is1i1 = 1; is1i2 = ntrees
            crs1 = _bm_covolp(idx, is1i1, is1i2, wk6, cccoef)
        end
    end
    @inbounds for ii in is1i1:is1i2
        (1 <= ii <= ntrees) && (la[idx[ii]] = true)
    end
    return (crs1, crs2, la)
end

# BMSZCLS complexity index per composite size category (bm/fmcfmd.f C(13)).
const _BM_SZ_CC = (1,1,1,1,1,1,1, 2,2,2, 3,3,2)

"""
    bm_szcls(s, la) -> Vector{Float32}(13)

BMSZCLS (bm/fmcfmd.f:549): BA-weighted dominant size-class distribution over the 13 BM size categories,
Monte-Carlo averaged over 50 passes of +/-20% jittered DBH (upper-layer trees LA only). Each pass bins the
jittered BA into 7 basic + 6 composite categories, picks the max-BA category (ties -> lowest complexity),
and adds 1/50 to that category's WDOM. RANN is bracketed by RANNGET/RANNPUT so it consumes ZERO net RNG.
"""
function bm_szcls(s::StandState, la::AbstractVector{Bool})
    t = s.trees; n = t.n
    wdom = zeros(Float32, 13)
    pass = 50; jitter = 0.2f0
    saveso = rannget(s.rng)
    for _j in 1:pass
        sa = zeros(Float32, 13)
        @inbounds for i in 1:n
            la[i] || continue
            xran = rann!(s.rng)
            dt = t.dbh[i] * (1f0 + jitter * ((xran * 2f0) - 1f0))
            ba = dt * dt * t.tpa[i]
            if dt < 1f0;        sa[1] += ba
            elseif dt < 5f0;    sa[2] += ba
            elseif dt < 9f0;    sa[3] += ba
            elseif dt < 15f0;   sa[4] += ba
            elseif dt < 21f0;   sa[5] += ba
            elseif dt < 32f0;   sa[6] += ba
            else                sa[7] += ba
            end
        end
        sa[8]  = sa[1] + sa[2]
        sa[9]  = sa[2] + sa[3]
        sa[10] = sa[4] + sa[5]
        sa[11] = sa[3] + sa[10]
        sa[12] = sa[10] + sa[6]
        sa[13] = sa[6] + sa[7]
        icls = 0; ccls = 4; swt = -1f0
        @inbounds for i in 1:13
            if sa[i] == swt
                _BM_SZ_CC[i] < ccls && (ccls = _BM_SZ_CC[i]; icls = i)
            elseif sa[i] > swt
                swt = sa[i]; ccls = _BM_SZ_CC[i]; icls = i
            end
        end
        icls >= 1 && (wdom[icls] += 1f0 / Float32(pass))
    end
    rannput!(s.rng, saveso)
    return wdom
end

const _BM_SCLAB = (1f0,2f0,3f0,4f0,5f0,6f0,6.5f0,7f0,7.5f0,8f0,9f0,10f0,11f0)

"""BM FMCFMD candidate selection (bm/fmcfmd.f). WT1 splits the stand by max(PRDF,PRPP) (DF sp3 / PP sp10
BA fraction) over ALGSLP([0.40,0.60]). WT1(1) (neither dominates) drives a size-class-distribution path
(BMSTAGE + BMSZCLS) weighting models 5/8/10 by size class x PERCOV x stratum cover; WT1(2) (DF/PP dominant)
drives a PERCOV-band path (models 1/2/9/10 + a PRPP/(PRPP+PRDF) split). Natural fuels {10,12,13} always
ASSIGNED last (overwriting any 10 accumulation). Activity fuels (11/14): `_ffe_afwt!`."""
function bm_select_fuel_models(s::StandState, mois::AbstractMatrix{Float32}, sm::Float32, lg::Float32;
                               fire_basis::Bool = false)
    t = s.trees; fs = s.fire
    percov = fs.percov
    # After this year's burn (fire_basis: FMMAIN's post-FMBURN FMCFMD3→FMCFMD, fmmain.f:189) FMTBA is still FMCBA's
    # year-start sum and BMSTAGE reads PROB, which keeps the pre-fire density until FMKILL; only BMSZCLS reads the
    # post-kill FMPROB. MEASURED FVSbm_g16 12827438010497 simfire 2015 PotFire fuel models 5/2 at 56/42 (= the
    # no-fire run); jl's post-kill density gave 79/17.
    pre = (fire_basis && length(fs.prob_prefire) == t.n) ? fs.prob_prefire : t.tpa
    fmtba = fmcfmd_fmtba(s, 18); stndba = 0f0
    # bm/fmcfmd.f:128-131 STNDBA = Σ FMTBA(I) over the species (DO I=1,MAXSP), not a running per-record total
    # (MEASURED FVSbm_g16 12827438010497 2005: the record-order sum moved PRDF/PRPP ⇒ WT1 ⇒ EQWT(2)/(5) 2 ULP ⇒ FMDYN
    # weights 3 ULP ⇒ Torch_Index 69.88524 vs live 69.88519).
    @inbounds for sp in 1:18; stndba += fmtba[sp]; end
    prdf = stndba > 0.01f0 ? fmtba[3] / stndba : 0f0
    prpp = stndba > 0.01f0 ? fmtba[10] / stndba : 0f0
    eqwt = zeros(Float32, _FMD_ICLSS)
    wt1b = _fm_algslp2(max(prdf, prpp), 0.40f0, 0.60f0, 0f0, 1f0)   # WT1(2)
    wt1a = 1f0 - wt1b                                               # WT1(1)

    if wt1a > 0f0                                                   # CASE 1: neither DF nor PP dominates
        cova, covb, la = bm_stage(s; prob = pre)
        wd = bm_szcls(s, la)
        @inbounds for k in 1:13
            wd[k] > 0f0 || continue
            szcls = _BM_SCLAB[k]
            if szcls <= 3f0
                eqwt[5] += wt1a * wd[k]
            elseif szcls < 7f0
                w2b = _fm_algslp2(percov, 25f0, 35f0, 0f0, 1f0); w2a = 1f0 - w2b
                w2a > 0f0 && (eqwt[5] += wt1a * w2a * wd[k])
                w2b > 0f0 && (eqwt[8] += wt1a * w2b * wd[k])
            else                                                    # szcls > 7
                w2b = _fm_algslp2(percov, 25f0, 35f0, 0f0, 1f0); w2a = 1f0 - w2b
                w2a > 0f0 && (eqwt[5] += wt1a * w2a * wd[k])
                if w2b > 0f0
                    w3b = _fm_algslp2(cova, 25f0, 35f0, 0f0, 1f0); w3a = 1f0 - w3b
                    w4b = _fm_algslp2(covb, 10f0, 20f0, 0f0, 1f0); w4a = 1f0 - w4b
                    eqwt[8]  += wt1a * w2b * w3a * w4a * wd[k]
                    eqwt[8]  += wt1a * w2b * w3a * w4b * wd[k]
                    eqwt[8]  += wt1a * w2b * w3b * w4a * wd[k]
                    eqwt[10] += wt1a * w2b * w3b * w4b * wd[k]
                end
            end
        end
    end

    if wt1b > 0f0                                                  # CASE 2: DF or PP dominates BA
        wt2 = zeros(Float32, 4)
        if percov < 15f0
            v = _fm_algslp2(percov, 5f0, 15f0, 0f0, 1f0); wt2[2] = v; wt2[1] = 1f0 - v
        elseif percov < 35f0
            v = _fm_algslp2(percov, 25f0, 35f0, 0f0, 1f0); wt2[3] = v; wt2[2] = 1f0 - v
        else
            v = _fm_algslp2(percov, 45f0, 55f0, 0f0, 1f0); wt2[4] = v; wt2[3] = 1f0 - v
        end
        wt2[1] > 0f0 && (eqwt[1] += wt1b * wt2[1])
        wt2[2] > 0f0 && (eqwt[2] += wt1b * wt2[2])
        if wt2[3] > 0f0
            denom = prpp + prdf
            w3b = _fm_algslp2(denom > 0f0 ? prpp / denom : 0f0, 0.40f0, 0.60f0, 0f0, 1f0)
            w3a = 1f0 - w3b
            w3a > 0f0 && (eqwt[10] += wt1b * wt2[3] * w3a)
            w3b > 0f0 && (eqwt[2]  += wt1b * wt2[3] * w3b)
        end
        wt2[4] > 0f0 && (eqwt[9] += wt1b * wt2[4])
    end

    # Post-activity window (EQWT(11)/(14)) and the natural-fuel candidates (bm/fmcfmd.f:318-320): 10/12 = 1−AFWT, 13 = 1.
    afwt = _ffe_afwt!(s, eqwt; m14 = true)
    eqwt[10] = 1f0 - afwt; eqwt[12] = 1f0 - afwt; eqwt[13] = 1f0
    return _fmdyn(sm, lg, eqwt, fmd_xpts(s.variant); st = s)
end

"NFMODS (fmdyn.f:412-419, fmusrfm.f:173-181): the models before the first with a weight of at most 1E-6; the reports list only these."
_nfmods(models) = min(4, something(findfirst(m -> m[2] <= 1f-6, models), length(models) + 1) - 1)

"""
    _fmdyn(sm, lg, eqwt) -> Vector{Tuple{Int,Float32}}

FMDYN (fmdyn.f): resolve candidate fuel models (`eqwt[i] > 0`) into weighted models by
the inverse perpendicular distance from the point `(sm, lg)` to each model's iso-line.
All SN iso-lines are sloped (ITYP≡0), so only the sloped-line geometry is ported.
Collinear candidates (identical XPTS — e.g. the litter models 1–9) share their bracket's
weight in proportion to `eqwt`. Returns up to `MXFMOD` (model, weight) pairs summing to 1.
"""
function _fmdyn(sm::Float32, lg::Float32, eqwt::Vector{Float32}, xpts::AbstractMatrix{Float32} = _FMD_XPTS;
               iptr::Union{Nothing,Vector{Int}} = nothing, st::Union{Nothing,StandState} = nothing)
    ic = length(eqwt); mx = _FMD_MXFMOD
    out = Tuple{Int,Float32}[]
    if sm < 0f0 || lg < 0f0                                  # GOTO 999 ⇒ nothing weighted ⇒ FMD=-1 ⇒ model 8 + RCDSET(2)
        st === nothing || rcdset!(st, 2)                      # (fmdyn.f:104 → :336 → :399-408)
        return push!(out, (8, 1f0))
    end

    lok = falses(ic)
    for i in 1:ic
        eqwt[i] > 0f0 && (lok[i] = true)
    end
    # unset candidates with a zero intercept (degenerate line) — none in the SN table
    for i in 1:ic
        if lok[i] && (xpts[i, 1] == 0f0 || xpts[i, 2] == 0f0)
            lok[i] = false; eqwt[i] = 0f0
        end
    end
    # EQMOD: tag each candidate with the first candidate sharing its iso-line (collinear)
    eqmod = zeros(Int, ic)
    for i in 1:ic
        lok[i] || continue
        for j in i:ic
            if eqmod[j] == 0 && lok[j] && xpts[i, 1] == xpts[j, 1] && xpts[i, 2] == xpts[j, 2]
                eqmod[j] = i
            end
        end
    end
    # rescale each collinear group's eqwt to sum to 1
    for i in 1:ic
        lok[i] || continue
        xwt = 0f0
        for j in i:ic
            (lok[j] && eqmod[j] == i) && (xwt += eqwt[j])
        end
        if xwt > 1f-6
            for j in i:ic
                (lok[j] && eqmod[j] == i) && (eqwt[j] /= xwt)
            end
        end
    end
    # XD/YD: signed distance from the point to where each line crosses its LARGE / SMALL
    xd = zeros(Float32, ic); yd = zeros(Float32, ic)
    for i in 1:ic
        lok[i] || continue
        m1 = xpts[i, 2] / (-xpts[i, 1]); b1 = xpts[i, 2]
        xd[i] = (lg - b1) / m1 - sm
        yd[i] = (m1 * sm + b1) - lg
    end
    # nearest left/right (xd) and below/above (yd) candidate lines
    nbr = zeros(Int, 4)
    prv = Float32[-9.99f30, 9.99f30, -9.99f30, 9.99f30]
    for i in 1:ic
        lok[i] || continue
        if xd[i] < 0f0 && xd[i] > prv[1]
            prv[1] = xd[i]; nbr[1] = i
        elseif xd[i] >= 0f0 && xd[i] < prv[2]
            prv[2] = xd[i]; nbr[2] = i
        end
        if yd[i] < 0f0 && yd[i] > prv[3]
            prv[3] = yd[i]; nbr[3] = i
        elseif yd[i] >= 0f0 && yd[i] < prv[4]
            prv[4] = yd[i]; nbr[4] = i
        end
    end
    # perpendicular distance from the point to each neighbor line
    wt = zeros(Float32, 4)
    for k in 1:4
        i = nbr[k]; (i == 0 || !lok[i]) && continue
        m1 = xpts[i, 2] / (-xpts[i, 1]); b1 = xpts[i, 2]
        m2 = -(1f0 / m1); b2 = lg - m2 * sm
        npt1 = (b2 - b1) / (m1 - m2); npt2 = m2 * npt1 + b2
        wt[k] = sqrt((lg - npt2)^2 + (sm - npt1)^2)
    end
    # merge duplicate neighbors, accumulating distance into fmod/fwt
    fmod = zeros(Int, mx); fwt = zeros(Float32, mx); k2 = 0
    for i in 1:4
        nbr[i] == 0 && continue
        k2 += 1; k = k2; found = false
        for j in 1:i
            if fmod[j] == nbr[i]
                k = j; found = true; break
            end
        end
        !found && k <= mx && (fmod[k] = nbr[i])
        k <= mx && (fwt[k] += wt[i])
    end
    # weight by inverse distance, normalize
    xwt = 0f0
    for i in 1:mx
        fmod[i] == 0 && continue
        fwt[i] = 1f0 / (fwt[i] + 1f-6); xwt += fwt[i]
    end
    for i in 1:mx
        fmod[i] != 0 && (fwt[i] /= xwt)
    end
    # compact nonzero entries to the top
    k = 0
    for i in 1:mx
        fmod[i] == 0 && continue
        k += 1
        if i != k && k <= mx
            fmod[k] = fmod[i]; fwt[k] = fwt[i]; fmod[i] = 0; fwt[i] = 0f0
        end
    end
    # split each bracket's weight among its collinear models in proportion to eqwt
    fmod2 = zeros(Int, mx); fwt2 = zeros(Float32, mx); k = 1
    for i in 1:mx
        fmod[i] == 0 && continue
        ii = fmod[i]; xw = fwt[i]
        if eqmod[ii] == 0 && k <= mx
            fwt2[k] = fwt[i]; fmod2[k] = fmod[i]; k += 1
        else
            for j in 1:ic
                if eqmod[j] == eqmod[ii] && eqwt[j] > 0f0 && k <= mx
                    fwt2[k] += eqwt[j] * xw; fmod2[k] = j; k += 1
                end
            end
        end
    end
    # merge any duplicate models that arose from collinear additions
    fmod = zeros(Int, mx); fwt = zeros(Float32, mx); k2 = 0
    for i in 1:mx
        fmod2[i] == 0 && continue
        k2 += 1; k = k2
        for j in 1:i
            if fmod[j] == fmod2[i]
                k = j; break
            end
        end
        k <= mx && fmod[k] == 0 && (fmod[k] = fmod2[i])
        k <= mx && (fwt[k] += fwt2[i])
    end
    return _fmdyn_tail!(out, fmod, fwt, iptr; st = st)
end

# FMDYN tail (fmdyn.f label 75 onward): map through IPTR, sort by weight DESCENDING with RDPSRT (so the
# reported FMOD order — FVS_BurnReport FuelModl1..4 — is heaviest first), keep and renormalize the top 4
# (XWT over FWT(1:4), rest zeroed), fall back to model 8 at weight 1 when nothing is weighted (FMD=-1, also
# the SMALL/LARGE<0 GOTO 999 path). The list is FMOD(1:4) whole: NFMODS (the leading entries with FWT > 1E-6) limits only the
# potential-fire report's severe models (fmpofl.f:230-236). FMFINT (fmfint.f:130) burns every model with FWT > 0, so one with a
# weight near 1E-7 can decide FLAG(1), and DBSFMBURN writes it (MEASURED FVSsn_up 3196569010661, 1000-hr moisture 25 %:
# MOISWT(9) = 1.2E-7, FuelModl4 9 with weight 0, and the 2008 fire does not carry).
function _fmdyn_tail!(out, fmod::Vector{Int}, fwt::Vector{Float32}, iptr; st::Union{Nothing,StandState} = nothing)
    mx = length(fmod)
    for i in 1:mx
        fmod[i] != 0 && iptr !== nothing && (fmod[i] = iptr[fmod[i]])
    end
    indx = zeros(Int32, mx)
    rdpsrt!(mx, fwt, indx, true)
    f2 = [fmod[indx[i]] for i in 1:mx]; w2 = [fwt[indx[i]] for i in 1:mx]
    xwt = 0f0
    for i in 1:min(4, mx); xwt += w2[i]; end
    if xwt > 1f-6
        for i in 1:min(4, mx); w2[i] = w2[i] / xwt; end
        for i in 5:mx; f2[i] = 0; w2[i] = 0f0; end
    end
    empty!(out)
    if !(w2[1] > 1f-6)
        push!(out, (8, 1f0))
        st === nothing || rcdset!(st, 2)                      # fmdyn.f:399-408 FMD<0 failsafe: CALL RCDSET(2,.TRUE.)
        return out
    end
    for i in 1:min(mx, 4)
        f2[i] == 0 && break
        push!(out, (f2[i], w2[i]))
    end
    return out
end

"""
    build_dynamic_fuel_model(s, mois) -> (load, sav, depth, mext)

Construct the SN dynamic surface fuel model (FMCFMD3, fmcfmd2.f) from the stand's fuel
state. `load[2,4]`/`sav[2,4]` are loads (lb/ft²) and surface-area-to-volume by
[1=dead/2=live, class], `depth` the fuel-bed depth (ft), `mext` the dead moisture of
extinction. Dead loads come from the down-wood pools (`fire.cwd`, with the 1-hr class =
0–.25" + litter), the live-woody load from the understory crown biomass (foliage +
½·fine for trees ≤ CANMHT) plus the live shrub, and the live-herb load from `fire.flive`.
A moisture-dependent share of the live herb is moved to a dead-herb class (fmgfmv.f).
`mois` is the fuel-moisture matrix from `fuel_moisture`.
"""
function build_dynamic_fuel_model(s::StandState, mois::AbstractMatrix{Float32})
    fs = s.fire; t = s.trees
    # down-wood pools → load by size class (tons/ac → lb/ft²)
    currcwd = zeros(Float32, 11)
    @inbounds for j in 1:11, k in 1:2, l in 1:4
        currcwd[j] += fs.cwd[j, k, l] * _TONS_TO_LBFT2
    end
    herb = fs.flive[1] * _TONS_TO_LBFT2
    # understory live-woody load: crown foliage + ½ of the 0–.25" crown for trees ≤ CANMHT
    woody = 0f0
    @inbounds for i in 1:t.n
        (t.tpa[i] > 0f0 && t.height[i] <= _FM_CANMHT) || continue
        xv = _ffe_crownw(s, i, t.species[i], t.dbh[i], t.height[i], Int(t.crown_pct[i]))
        woody += (xv[1] + 0.5f0 * xv[2]) * t.tpa[i] * _FM_P2T    # ×P2T undoes crown_biomass's /P2T
    end
    woody = (woody + fs.flive[2]) * _TONS_TO_LBFT2

    load = zeros(Float32, 2, 4); sav = zeros(Float32, 2, 4)
    load[1, 1] = max(0f0, currcwd[1] + currcwd[10])  # 1-hr: 0–.25" + litter
    load[1, 2] = max(0f0, currcwd[2])                # 10-hr
    load[1, 3] = max(0f0, currcwd[3])                # 100-hr
    load[2, 1] = max(0f0, woody)                     # live woody
    load[2, 2] = max(0f0, herb)                      # live herb
    sav[1, 1] = _FM_USAV[1]; sav[1, 2] = 109f0; sav[1, 3] = 30f0
    sav[2, 1] = _FM_USAV[3]; sav[2, 2] = _FM_USAV[2]

    # dead-herb split: when herb is dry (moisture < 1.2) move part of the live herb into a
    # dead-herb class, which takes the live-herb SAV (fmgfmv.f:79/88-97).
    if load[2, 2] > 0f0 && mois[2, 2] < 1.2f0
        wt = _fm_algslp2(mois[2, 2], 0.30f0, 1.2f0, 0f0, 1f0)
        load[1, 4] = (1f0 - wt) * load[2, 2]; sav[1, 4] = sav[2, 2]
        load[2, 2] = wt * load[2, 2]
    end

    # fuel-bed depth from a load-weighted bulk density; moisture of extinction (fmcfmd2.f:582)
    fdfl = currcwd[1] + currcwd[10]
    ffl  = fdfl + herb + woody
    wf   = ffl > 0f0 ? fdfl / ffl : 0f0
    bdavg = _FM_UBD[1] + wf * (_FM_UBD[2] - _FM_UBD[1])
    depth = bdavg > 0f0 ? (ffl + currcwd[2] + currcwd[3]) / bdavg : 0f0
    mext  = (12f0 + 480f0 * bdavg / 32f0) / 100f0
    return (load, sav, depth, mext)
end
