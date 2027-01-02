# =============================================================================
# climate.jl — Climate-FVS extension (clinit/clin/clgmult/clmorts/clmaxden/clputget/clauestb).
#
# parse_climdata = clin.f:108-239 (the CLIMDATA table), resolve_climate_indices = clin.f:210-227; the block's other cards are
# read by kw_climate! (keyword_dispatch.jl) and take effect through clim_acts!.
# =============================================================================

const MXCLYEARS = 4       # CLIMATE.F77 PARAMETER (MXCLYEARS=4) — max climate-data years (rows of ATTRS)
const MXCLATTRS = 130     # CLIMATE.F77 PARAMETER (MXCLATTRS=130) — max attributes (columns of ATTRS)

"Parsed CLIMDATA for one stand+scenario: attribute labels, the years present, and the
year×attribute value matrix (clin.f COMMON /CLIMATE/ ATTRS(MXCLYEARS,MXCLATTRS) + YEARS)."
struct ClimateData
    labels::Vector{String}          # ATTR_LABELS (dd5/mat/mtcm/… + per-species viability + DE*)
    years::Vector{Int}              # YEARS(1:NYEARS)
    attrs::Matrix{Float32}          # ATTRS[year, attr]
end

"""
Per-stand Climate-FVS state (held by `StandState.climate`, `nothing` until a CLIMATE keyword fires).
`active` = LCLIMATE (NATTRS>0 && NYEARS>0). `growmult`/`mortmult`/`mortmult2` are the per-species CLGROWMULT /
CLMRTMLT1 / CLMRTMLT2 keyword weights (GrowMult, MortMult fields 3 and 4), default 1. `plant_symbols` maps species index → PLANTS
symbol for viability-column lookup. `indices` caches the named-attribute columns (resolve_climate_indices).
"""
# Per-variant PLANTS symbols (PLNJSP) — species index → USDA PLANTS code, used to locate each
# species' climate-viability column and drive the clgmult XRELGR dispatch. IE: blkdat.f:186.
const _IE_PLNJSP = String[
    "PIMO3","LAOC","PSME","ABGR","TSHE","THPL","PICO","PIEN","ABLA","PIPO",
    "TSME","PIAL","PIFL2","LALY","PIMO","JUSC2","TABR2","POTR5","POPUL","ACGL","BEPA","2TB","2TN"]

"PLANTS symbols per species for the Climate-FVS viability lookup (empty ⇒ variant not climate-wired)."
climate_plant_symbols(::AbstractVariant) = String[]

mutable struct ClimateState <: AbstractClimateState
    active::Bool
    data::ClimateData
    indices::Dict{Symbol,Int}
    plant_symbols::Vector{String}
    growmult::Vector{Float32}
    mortmult::Vector{Float32}
    # CLMRTMLT2 (clmorts.f:223/237) — the SECOND MortMult weight (MORTMULT field 4), a per-species multiplier
    # on the SPMORT2 transfer-distance DMORT component (distinct from `mortmult`=CLMRTMLT1 on the viability
    # SPMORT1/FYRMORT component). Default 1 ⇒ inert.
    mortmult2::Vector{Float32}
    inv_year::Int
    # The dated MORTMULT / AUTOESTB / GROWMULT / MXDENMLT cards (activities 2801-2804, clin.f OPNEW/OPNEWC) and the COMMON
    # values they and the undated cards set (clinit.f defaults): each value stands until the next card changes it.
    acts::Vector{FFEAct}
    mxdenmult::Float32              # CLMXDENMULT
    aestock::Float32                # AESTOCK
    aesntrees::Float32              # AESNTREES
    nespecies::Int32                # NESPECIES
    laestb::Bool                    # LAESTB
    # SPCALIB — the first-cycle species-presence calibration (clmorts.f:57-75). Set once at ICYC=1: for a species
    # PRESENT in the inventory, SPCALIB = viab@IY(ICYC)·0.9; for an absent species, −1 (signal). Empty = not yet
    # computed. Rescales the viability→survival curve for present low-viability species so they don't over-die in
    # early cycles (clmorts.f:91-98). Persisted across cycles.
    spcalib::Vector{Float32}
    # Per-species climate mortality RATES from the last apply_climate_mort! (10-yr, for the FVS_Climate report):
    # spmort1 = viability FYRMORT (clmorts.f:103 SPMORT1); spmort2 = transfer-distance DMORT, TPA-weighted per
    # species (clmorts.f:223/266 SPMORT2). Populated each cycle so climate_report emits the APPLIED values.
    spmort1::Vector{Float32}
    spmort2::Vector{Float32}
    # SPGMULT (clgmult.f:197-209): per-species DBH²·PROB-weighted mean TREEMULT, set by THIS cycle's CLGMULT (inside
    # DGDRIV, on the pre-growth trees and pre-aging ABIRTH) — what the FVS_Climate GrowthMult column reports. 1 when the
    # species has no BA weight (SPWTS=0, incl. a bare stand), 0 if CLGMULT returned before computing it.
    spgmult::Vector{Float32}
    # The FVS_Climate rows for the current cycle, snapshotted where FVS writes them: CLAUESTB (gradd.f:223) — after
    # growth, mortality and the ABIRTH aging, BEFORE this cycle's ESNUTR/ESTAB. `nothing` until taken.
    pending_report::Union{Nothing,Vector{NamedTuple}}
end

"""
    parse_climdata(lines, nplt, climname) -> ClimateData

Port of the CLIMDATA inline read (clin.f:108-239). `lines` are the records after the
`ClimData`/scenario/`*` header (i.e. starting at the column-label line). Line 1 = header
`Stand_ID,Scenario,Year,<labels…>` (first 3 dropped, trailing blanks trimmed → NATTRS).
Subsequent rows `Stand_ID,Scenario,Year,<vals…>` are kept only when `Stand_ID==nplt` AND
`Scenario==climname` (clin.f:142-143 skip otherwise — e.g. JUNK/other-stand rows). `-999` terminates. A new year beyond
`MXCLYEARS` ends the read (clin.f:157): the record's number is returned instead.
"""
function parse_climdata(lines::AbstractVector{<:AbstractString}, nplt::AbstractString, climname::AbstractString)::Union{ClimateData,Int}
    _unq(x) = strip(x, ['"', ' '])          # strip surrounding whitespace AND quotes (file-based CSV is quoted)
    hdr = split(strip(lines[1]), ',')
    labels = String[first(_unq(x), 8) for x in hdr[4:end]]                # CHARACTER*8 ATTR_LABELS
    while !isempty(labels) && isempty(last(labels)); pop!(labels); end   # clin.f:132-136
    nattrs = length(labels)
    years = Int[]; rows = Vector{Float32}[]
    @inbounds for i in 2:length(lines)
        s = strip(lines[i])
        (isempty(s) || startswith(s, '*')) && continue
        s == "-999" && break
        f = split(s, ',')
        length(f) < 3 + nattrs && continue
        (_unq(f[1]) == nplt && _unq(f[2]) == climname) || continue       # clin.f:142-143
        yr = parse(Int, _unq(f[3]))
        row = Float32[parse(Float32, _unq(f[3 + k])) for k in 1:nattrs]
        iy = findfirst(==(yr), years)
        iy === nothing || (rows[iy] = row; continue)                      # clin.f:148-153, 182: the later row of a year stands
        length(years) >= MXCLYEARS && return i                            # clin.f:157
        push!(years, yr)
        push!(rows, row)
    end
    attrs = isempty(rows) ? zeros(Float32, 0, nattrs) : reduce(vcat, (permutedims(r) for r in rows))
    return ClimateData(labels, years, attrs)
end

"""
    algslp(xx, x, y) -> Float32

Port of `algslp.f` — piecewise-linear interpolation of the series `(x, y)` at `xx`, with FLAT
extrapolation: `xx < x[1] → y[1]`; `xx ≥ x[end] → y[end]`; else linearly interpolate between the
bracketing knots. `x` must be ascending (the climate `YEARS`). Used by clgmult/clmorts to sample
a climate attribute's time-series at the inventory / current / birth year.
"""
function algslp(xx::Real, x::AbstractVector{<:Real}, y::AbstractVector{<:Real})::Float32
    n = length(x)
    x1 = Float32(xx)
    x1 < x[1] && return Float32(y[1])
    x1 >= x[n] && return Float32(y[n])
    @inbounds for i in 1:(n - 1)
        if x1 < x[i + 1]
            return Float32(y[i] + ((y[i + 1] - y[i]) / (x[i + 1] - x[i])) * (x1 - x[i]))
        end
    end
    return Float32(y[n])
end

"""
    vscore_transform(spviab) -> Float32

Port of clgmult.f:118-123 — turn a raw species viability score (0..1, the interpolated
per-species climate-viability attribute) into the growth-viability score VSCORE:
`>0.5 → 1.0`; else `-0.66666667 + 3.3333333·spviab`; floored at 0.2.
"""
@inline function vscore_transform(spviab::Real)::Float32
    s = Float32(spviab)
    v = s > 0.5f0 ? 1.0f0 : (-0.66666667f0 + s * 3.3333333f0)
    return v < 0.2f0 ? 0.2f0 : v
end

"""
    species_vscore(cd, plant_symbol, thisyr) -> (spviab, vscore)

Port of clgmult.f:112-127 for one species: locate the species' viability column in `cd`
by its PLANTS symbol (INDXSPECIES = the label matching `plant_symbol`, clin.f:241-248),
interpolate it to `thisyr` (= IY(ICYC)+FINT/2), and apply [`vscore_transform`](@ref).
Returns `(1.0, 1.0)` when the species has no viability column (clgmult leaves VSCORE=1).
"""
function species_vscore(cd::ClimateData, plant_symbol::AbstractString, thisyr::Real)
    col = findfirst(==(plant_symbol), cd.labels)
    col === nothing && return (1.0f0, 1.0f0)
    spviab = algslp(thisyr, cd.years, view(cd.attrs, :, col))
    return (spviab, vscore_transform(spviab))
end

# --- Leites et al. (Ecol. Appl. 22(1):154-165) transfer-distance relative-growth models ---
# clgmult.f:161-197. Each returns GROW_TD1/GROW_TD0 with both terms floored at 0.05 before the ratio.
# TD = "now" minus "birth" climate (time substituted for space per the FVS note).

"XDF — Douglas-fir/lodgepole growth ratio from MTCM transfer distance (clgmult.f:161-167)."
@inline function leites_xdf(mtcm_now::Real, mtcm_birth::Real)::Float32
    td = Float32(mtcm_now) - Float32(mtcm_birth); mb = Float32(mtcm_birth)
    td0 = 373.97f0 + 38.52f0 * mb
    td1 = 373.97f0 + 6.799f0 * td - 3.726f0 * (td * td) + 38.52f0 * mb - 3.602f0 * mb * td
    max(td1, 0.05f0) / max(td0, 0.05f0)
end

"XWL — larch/spruce/hemlock growth ratio from MMIN transfer distance + DD0 (clgmult.f:176-182)."
@inline function leites_xwl(mmin_now::Real, mmin_birth::Real, dd0_birth::Real)::Float32
    td = Float32(mmin_now) - Float32(mmin_birth); db = Float32(dd0_birth)
    td0 = 542.20f0 - 0.1468f0 * db
    td1 = 542.20f0 + 17.50f0 * td - 1.215f0 * (td * td) - 0.1468f0 * db - 0.0187f0 * td * db
    max(td1, 0.05f0) / max(td0, 0.05f0)
end

"XPP — ponderosa growth ratio from SMI(=dd5/gsp) transfer distance + D100 (clgmult.f:191-197)."
@inline function leites_xpp(smi_now::Real, smi_birth::Real, d100_birth::Real)::Float32
    td = Float32(smi_now) - Float32(smi_birth); db = Float32(d100_birth)
    td0 = 551.20221f0 - 2.02135f0 * db
    td1 = 551.20221f0 - 14.88483f0 * td - 0.58027f0 * (td * td) - 2.02135f0 * db + 0.15582f0 * td * db
    max(td1, 0.05f0) / max(td0, 0.05f0)
end

"""
    clim_xgsite(psite_now, psite_invyr) -> Float32

Site-productivity growth adjustment from the pSite attribute (clgmult.f:90-106): 2.0 if the
inventory-year pSite ≤ .001; 1.0 if unchanged; else 1.5819767·(1−exp(−pSite_now/pSite_inv)),
snapped to 1.0 within .01.
"""
@inline function clim_xgsite(psite_now::Real, psite_invyr::Real)::Float32
    pi = Float32(psite_invyr); pn = Float32(psite_now)
    pi <= 0.001f0 && return 2.0f0
    abs(pn - pi) < 0.001f0 && return 1.0f0
    x = 1.5819767f0 * (1.0f0 - fexp(-(pn / pi)))              # REAL*4 EXP ⇒ glibc expf
    abs(x - 1.0f0) < 0.01f0 ? 1.0f0 : x
end

"""
    clim_xrelgr(plant_symbol, xdf, xpp, xwl) -> Float32

Per-species relative-growth dispatch (clgmult.f:199-217): PSME/PICO→XDF, PIPO→XPP,
LAOC/PIMO3/PIEN/TSHE→XWL, else the half-weighted mean of the three; snapped to 1.0 within .005.
"""
@inline function clim_xrelgr(sym::AbstractString, xdf::Real, xpp::Real, xwl::Real)::Float32
    x = (sym == "PSME" || sym == "PICO") ? Float32(xdf) :
        sym == "PIPO"                    ? Float32(xpp) :
        (sym == "LAOC" || sym == "PIMO3" || sym == "PIEN" || sym == "TSHE") ? Float32(xwl) :
        1.0f0 + (((Float32(xdf) + Float32(xpp) + Float32(xwl)) / 3.0f0 - 1.0f0) * 0.5f0)
    abs(x - 1.0f0) < 0.005f0 ? 1.0f0 : x
end

"""
    clim_treemult(xgsite, xrelgr, vscore, clgrowmult) -> (ps, treemult)

Combine into the per-tree growth multiplier (clgmult.f:222-226): PS = min(xgsite, xrelgr, vscore)
unless PS>0.99 (then max of the three), capped at 3; TREEMULT = 1+(PS−1)·CLGROWMULT, floored at 0.
`clgrowmult` is the species' GrowMult keyword weight (default 1 when GrowMult sets ALL/species).
"""
@inline function clim_treemult(xgsite::Real, xrelgr::Real, vscore::Real, clgrowmult::Real)
    ps = min(Float32(xgsite), Float32(xrelgr), Float32(vscore))
    ps > 0.99f0 && (ps = max(Float32(xgsite), Float32(xrelgr), Float32(vscore)))
    ps > 3.0f0 && (ps = 3.0f0)
    tm = 1.0f0 + (ps - 1.0f0) * Float32(clgrowmult)
    return ps, (tm < 0.0f0 ? 0.0f0 : tm)
end

"""
    climate_growth_wk4!(s, thisyr) -> Union{Nothing,Vector{Float32}}

dgdriv.f's `CALL CLGMULT(WK4)`: the per-tree TREEMULT (`clim_wk4`) plus clgmult.f's report side effect, SPGMULT =
the DBH²·PROB-weighted TREEMULT per species (clgmult.f:48 zeroes it; it stays 0 on clgmult's early return). The
DG drivers apply it as dgdriv.f:217 DDS=EXP(WK2+XDGROW)·WK4 — multiplying the DDS, never folding ln(WK4) into WK2,
because DGSCOR damps the residual on the un-multiplied WK2 (dgscor.f:25-29).
"""
function climate_growth_wk4!(s::StandState, thisyr::Real)
    c = s.climate
    (c === nothing || !c.active) && return nothing
    fill!(c.spgmult, 0f0)                                         # clgmult.f:48 SPGMULT=0 (stays 0 on the early return)
    wk4 = clim_wk4(s, thisyr)
    wk4 === nothing && return nothing
    t = s.trees; ns = length(c.plant_symbols)
    spw = zeros(Float32, ns)
    @inbounds for i in 1:t.n
        t.dbh[i] <= 0f0 && continue
        sp = Int(t.species[i]); (sp < 1 || sp > ns) && continue
        xwt = t.dbh[i] * t.dbh[i] * t.tpa[i]                    # clgmult.f:199 XWT = DBH²·PROB (BA weight)
        spw[sp] += xwt; c.spgmult[sp] += wk4[i] * xwt
    end
    @inbounds for sp in 1:ns                                      # clgmult.f:203-209
        c.spgmult[sp] = spw[sp] > 0f0 ? c.spgmult[sp] / spw[sp] : 1f0
    end
    dbg_wk4!(s, i -> wk4[i], Int(t.n))
    return wk4
end

"""
    clim_wk4(s, thisyr) -> Union{Nothing,Vector{Float32}}

CLGMULT's per-tree growth multiplier WK4 (clgmult.f:79-230) at THISYR = IY(ICYC)+FINT/2: XGSITE + per-species
VSCORE, per tree BIRTHYR = THISYR − ABIRTH, the Leites XDF/XWL/XPP, XRELGR (by PLNJSP) and `clim_treemult`.
`nothing` when climate is inactive or the required attribute columns are absent (clgmult leaves WK4 = 1). dgdriv.f
applies it as DDS=EXP(WK2+XDGROW)·WK4 (`climate_growth_wk4!`); the variants whose regent.f scales HTGR by WK4(I)
(UT/TT/CI/CR/PN/WC/EC/WS/OP) read the same vector — DGDRIV fills WK4 earlier in the same cycle and ABIRTH is not
aged until GRADD, so recomputing it at the same THISYR is identical. Pure (no report state touched).
"""
function clim_wk4(s::StandState, thisyr::Real)
    c = s.climate
    (c === nothing || !c.active) && return nothing
    cd = c.data; ix = c.indices; t = s.trees
    (ix[:mtcm] == 0 || ix[:mmin] == 0 || ix[:dd0] == 0 || ix[:d100] == 0 ||
     ix[:dd5] == 0 || ix[:gsp] == 0) && return nothing
    ty = Float32(thisyr)
    A(sym, yr) = algslp(yr, cd.years, view(cd.attrs, :, ix[sym]))
    smi(yr) = (g = A(:gsp, yr); g > 0f0 ? A(:dd5, yr) / g : 0f0)
    xgsite = ix[:pSite] > 0 ? clim_xgsite(A(:pSite, ty), A(:pSite, Float32(c.inv_year))) : 1f0
    mtcm_now = A(:mtcm, ty); mmin_now = A(:mmin, ty); smi_now = smi(ty)
    ns = length(c.plant_symbols)
    vscore = ones(Float32, ns)
    @inbounds for sp in 1:ns
        _, vscore[sp] = species_vscore(cd, c.plant_symbols[sp], ty)
    end
    wk4 = ones(Float32, t.n)
    @inbounds for i in 1:t.n
        t.dbh[i] <= 0f0 && continue
        sp = Int(t.species[i]); (sp < 1 || sp > ns) && continue
        birthyr = ty - t.birth_age[i]
        xdf = leites_xdf(mtcm_now, A(:mtcm, birthyr))
        xwl = leites_xwl(mmin_now, A(:mmin, birthyr), A(:dd0, birthyr))
        xpp = leites_xpp(smi_now, smi(birthyr), A(:d100, birthyr))
        xr  = clim_xrelgr(c.plant_symbols[sp], xdf, xpp, xwl)
        _, tm = clim_treemult(xgsite, xr, vscore[sp], c.growmult[sp])
        wk4[i] = tm
    end
    return wk4
end

# --- Climate mortality (clmorts.f) — viability → survival → mortality rate ---
# VALIDATED 8/8 IE species vs live FVSie_g16 clmorts debug (cyc1: WH XV.0585→X0→MORT1; RC .489→.9633→.0367;
# LP mult=.5). This is the base viability-mortality path (SPMORT1/FYRMORT). The SPCALIB first-cycle presence-
# calibration branch (clmorts.f:92-98) AND the SPMORT2 transfer-distance DMORT (clmorts.f:128-237, uses the DE*
# climate-distance attributes + the CLMRTMLT2 MortMult field-4 weight) are BOTH ported below (apply_climate_mort!).
const _CLM_VS = Float32[0.2f0, 0.5f0]   # clmorts.f DATA VS/.2,.5/  (viability knots)
const _CLM_SR = Float32[0.0f0, 1.0f0]   # clmorts.f DATA SR/0.,1./  (survival-rate knots)

"""
    clim_survival(xv) -> Float32

10-yr climate survival from a species' raw viability score `xv` (clmorts.f:93): interpolate `xv`
against the VS→SR curve, i.e. `xv<0.2 → 0`, `xv≥0.5 → 1`, linear between. (The SPCALIB-calibrated
branch, clmorts.f:95-97, is a first-cycle refinement — chunk C, needs the presence-calibration state.)
"""
@inline clim_survival(xv::Real)::Float32 = algslp(xv, _CLM_VS, _CLM_SR)

"""
    clim_survival_cal(xv, spcalib) -> Float32

10-yr survival with the first-cycle presence-calibration (clmorts.f:91-98). `spcalib` is the species'
SPCALIB value. If it is −1 (species absent from the inventory) or > 0.5 (present and consistent with its
viability), use the basic survival curve. Otherwise (present but low-viability) rescale the viability knots
by `2·max(0.1, spcalib)` — a more forgiving curve so a naturally-low-viability resident isn't over-killed.
"""
@inline function clim_survival_cal(xv::Real, spcalib::Real)::Float32
    (spcalib == -1f0 || spcalib > 0.5f0) && return algslp(xv, _CLM_VS, _CLM_SR)
    x = Float32(spcalib) < 0.1f0 ? 0.1f0 : Float32(spcalib)
    lo = _CLM_VS[1] * x * 2f0; hi = _CLM_VS[2] * x * 2f0     # rescaled viability knots (SR = 0..1)
    # clmorts.f:97 ALGSLP(XV,VS*X*2.,SR,2): Y(1)+((Y(2)-Y(1))/(X(2)-X(1)))*(XX-X(1)) = (1/(HI-LO))·(XV-LO), not
    # (XV-LO)/(HI-LO) (MEASURED FVSbm_g16 12827438010497 climate 2025 ViabMort 0.0319397449 live vs 0.0319396853)
    return algslp(xv, Float32[lo, hi], _CLM_SR)
end

"""
    clim_mort_rates(x, fint, mult) -> (spmort1, fyrmort)

Climate mortality from 10-yr survival `x` (clmorts.f:103-120): `spmort1 = (1−x)·mult` (10-yr, for
reporting); `fyrmort = (1 − x^(fint/10))·mult` (the applied fint-yr rate; `x→0` when `x≤1e-5`).
`mult` = the species' MortMult keyword weight `CLMRTMLT1` (default 1).
"""
function clim_mort_rates(x::Real, fint::Real, mult::Real)
    x1 = Float32(x); m = Float32(mult)
    spmort1 = (1f0 - x1) * m
    # clmorts.f:108 X=EXP(LOG(X)/10.)**FINT — REAL*4 expf/logf/powf (FINT is REAL)
    xf = x1 > 1f-5 ? clamp(fpow(fexp(flog(x1) / 10f0), Float32(fint)), 0f0, 1f0) : 0f0
    return spmort1, (1f0 - xf) * m
end

"""
    init_climate_spcalib!(s)

Set the first-cycle species-presence calibration SPCALIB ONCE at ICYC==1 (clmorts.f:57-75). FVS runs this
unconditionally at cycle 1 from the cycle-1 species presence (ISCT) sampled at IY(1) (the inventory year):
`SPCALIB(I) = present ? viability(IY(1))·0.9 : -1`. Because it must reflect the INVENTORY presence, jl calls
this at cycle 0 (grow_cycle!) — BEFORE establishment adds regen — so a stand that is empty at cycle 1 and only
establishes trees in later cycles correctly gets SPCALIB = -1 for all species (matching the oracle), instead of
being (mis-)calibrated from the later cycle's established cohort. No-op when climate is inactive or already set.
"""
function init_climate_spcalib!(s::StandState)
    c = s.climate
    (c === nothing || !c.active) && return s
    isempty(c.spcalib) || return s                            # set once (ICYC==1)
    cd = c.data; t = s.trees; ns = length(c.plant_symbols)
    c.spcalib = fill(-1f0, ns)
    present = falses(ns)
    @inbounds for i in 1:t.n                                  # ISCT(I,1)>0 = species present in the cycle-1 treelist
        (t.dbh[i] > 0f0 && t.tpa[i] > 0f0) || continue
        sp = Int(t.species[i]); (1 <= sp <= ns) && (present[sp] = true)
    end
    yr = Float32(current_cycle_year(s))                       # THISYR = IY(ICYC=1) = inventory year
    @inbounds for sp in 1:ns
        present[sp] || continue
        findfirst(==(c.plant_symbols[sp]), cd.labels) === nothing && continue
        c.spcalib[sp] = species_vscore(cd, c.plant_symbols[sp], yr)[1] * 0.9f0
    end
    return s
end

"""
    apply_climate_mort!(s, killed, thisyr, fint)

Apply Climate-FVS mortality (clmorts.f:240-259): per tree the applied mortality rate = MAX(base FVS rate,
climate rate), where the climate rate is the viability-driven `fyrmort` (clim_survival→clim_mort_rates).
If the climate rate exceeds the base, `killed[i] = tpa[i]·fyrmort[sp]` (clmorts.f:259 WK2=PROB·DMORT).
No-op when climate is inactive. (The SPMORT2 transfer-distance DMORT path, clmorts.f:145-237, needs the
DE* attributes + LDMORT gate — chunk-M2; the viability path drives the warming-scenario stand die-off.)
"""
# MORTS → CLMORTS runs even with ITRN=0 (grincr.f:535 is unconditional), so the per-species SPMORT1/SPMORT2 report
# terms are set on a bare stand too (live FVS_Climate: PP ViabMort 0.245 on a bare 1994 stand). The zero-tree return
# of each mortality! routes through here.
function _clim_mort_empty!(s::StandState, fint::Real)
    bc = dbg_any(s) && s.variant isa BritishColumbia && dbg(s, "MORTS"); bc && rptl(s, "IN MORTS: CALLING CLMORTS")
    dbg_any(s) && _tr_clmorts_off(s)
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, Float32[], Float32(current_cycle_year(s)) + Float32(fint) / 2f0, fint)
    bc && rptl(s, "IN MORTS: RETURNED CLMORTS")
    apply_fixmort!(s, Float32[], 0, Float32(fint))            # nothing to kill, but a FIXMORT due in this cycle is done
    return s
end

function apply_climate_mort!(s::StandState, killed::AbstractVector{Float32}, thisyr::Real, fint::Real)
    c = s.climate
    (c === nothing || !c.active) && return s
    clim_acts!(s, 2801)
    cd = c.data; ix = c.indices; t = s.trees; ns = length(c.plant_symbols)
    ty = Float32(thisyr); fi = Float32(fint)
    # (0) First-cycle presence calibration (clmorts.f:57-75) is set ONCE at ICYC==1 by init_climate_spcalib!
    # (called from grow_cycle! at cycle 0, so it captures the INVENTORY presence even on a stand that is empty
    # at cycle 1 and only establishes trees later). Defensive fallback if it was somehow not set yet.
    isempty(c.spcalib) && init_climate_spcalib!(s)
    # (1) Per-species viability FYRMORT (clmorts.f:79-126) — the SPMORT1/FYRMORT loop, presence-calibrated.
    dbg_any(s) && _tr_clmorts(s, killed, ty, fi)
    fy = zeros(Float32, ns)
    fill!(c.spmort1, 0f0); fill!(c.spmort2, 0f0)               # reset the report accumulators this cycle
    @inbounds for sp in 1:ns
        xv, _ = species_vscore(cd, c.plant_symbols[sp], ty)   # raw viability at THISYR
        sm1, fym = clim_mort_rates(clim_survival_cal(xv, c.spcalib[sp]), fi, c.mortmult[sp])
        fy[sp] = fym; c.spmort1[sp] = sm1                     # 10-yr SPMORT1 (report) + fint-yr FYRMORT (applied)
    end
    sp2wts = zeros(Float32, ns)                                # SPWTS = Σ DBH²·PROB per species (BA weight)
    # (2) Climate-transfer-distance DMORT (clmorts.f:133-237). LDMORT gate = all DE* + the
    # climate columns present (clmorts.f:133-138). CTHISYR = current-year climate metrics.
    A(sym, yr) = algslp(yr, cd.years, view(cd.attrs, :, ix[sym]))
    de(sym) = (j = ix[sym]; j > 0 ? cd.attrs[1, j] : 0f0)     # DE threshold = row-1 value (constant)
    ldmort = ix[:DEmtwm] > 0 && ix[:DEmtcm] > 0 && ix[:DEdd5] > 0 && ix[:DEsdi] > 0 &&
             ix[:DEdd0] > 0 && ix[:DEpdd5] > 0 && ix[:mtwm] > 0 && ix[:mtcm] > 0 &&
             ix[:dd5] > 0 && ix[:dd0] > 0 && ix[:map] > 0 && ix[:gsp] > 0 && ix[:gsdd5] > 0
    if ldmort
        ct1 = A(:mtwm, ty); ct2 = A(:mtcm, ty); ct3 = A(:dd5, ty)
        ct4 = sqrt(A(:gsdd5, ty)) / A(:gsp, ty)               # sdi = sqrt(gsdd5)/gsp
        ct5 = A(:dd0, ty); ct6 = A(:map, ty) * ct3 / 1000f0   # mapdd5 = map·dd5/1000
        de1 = de(:DEmtwm); de2 = de(:DEmtcm); de3 = de(:DEdd5)
        de4 = de(:DEsdi); de5 = de(:DEdd0); de6 = de(:DEpdd5)
        @inbounds for i in 1:t.n
            pr = t.tpa[i]; pr <= 0f0 && continue
            sp = Int(t.species[i]); (sp < 1 || sp > ns) && continue
            clmrtmlt2 = c.mortmult2[sp]                        # CLMRTMLT2 (MortMult field 4) — per-species, dflt 1
            by = ty - t.birth_age[i]                          # BIRTHYR = THISYR - ABIRTH
            # DTV = CTHISYR - CBIRTH, each normalized by its DE* threshold (1.0 if threshold ≤0)
            d1 = de1 > 0f0 ? (ct1 - A(:mtwm, by)) / de1 : 1f0
            d2 = de2 > 0f0 ? (ct2 - A(:mtcm, by)) / de2 : 1f0
            d3 = de3 > 0f0 ? (ct3 - A(:dd5, by)) / de3 : 1f0
            d4 = de4 > 0f0 ? (ct4 - sqrt(A(:gsdd5, by)) / A(:gsp, by)) / de4 : 1f0
            d5 = de5 > 0f0 ? (ct5 - A(:dd0, by)) / de5 : 1f0
            d6 = de6 > 0f0 ? (ct6 - A(:map, by) * A(:dd5, by) / 1000f0) / de6 : 1f0
            dm = (d1 + d2 + d3 + d4 + d5 + d6) / 6f0 - 1.1f0
            dm = clamp(dm, 0f0, 5.9f0)
            dm = 0.9f0 * (1f0 - fexp(-fpow(dm, 2.5f0)))       # clmorts.f:221 .9*(1-EXP(-(DMORT)**2.5)) (10-yr rate)
            xw = t.dbh[i] * t.dbh[i] * pr                      # X = DBH²·PROB (clmorts.f:222 BA weight)
            c.spmort2[sp] += dm * clmrtmlt2 * xw; sp2wts[sp] += xw   # SPMORT2 accum (10-yr, report)
            surv = 1f0 - dm                                    # → survival, then FINT-yr rate
            surv = surv > 1f-5 ? clamp(fpow(fexp(flog(surv) / 10f0), Float32(fi)), 0f0, 1f0) : 0f0   # clmorts.f:227
            dmr = (1f0 - surv) * clmrtmlt2                     # back to mortality rate ·CLMRTMLT2
            rate = max(fy[sp], dmr)                            # clmorts.f:258 DMORT = max(FYRMORT, DMORT)
            rate > killed[i] / pr && (killed[i] = pr * rate)   # clmorts.f:259 WK2 = PROB·DMORT
        end
    else
        @inbounds for i in 1:t.n                               # viability-only fallback (no DE* columns)
            pr = t.tpa[i]; pr <= 0f0 && continue
            sp = Int(t.species[i]); (sp < 1 || sp > ns) && continue
            fy[sp] > killed[i] / pr && (killed[i] = pr * fy[sp])
        end
    end
    @inbounds for sp in 1:ns                                   # SPMORT2 = BA-weighted mean (clmorts.f:264-268)
        c.spmort2[sp] = sp2wts[sp] > 1f-4 ? c.spmort2[sp] / sp2wts[sp] : 0f0
    end
    return s
end

"A CLIMATE keyword block's state before any card (clinit.f)."
function ClimateState(v::AbstractVariant, invyr::Integer)
    ns = nspecies(v)
    return ClimateState(false, ClimateData(String[], Int[], zeros(Float32, 0, 0)), resolve_climate_indices(String[]),
                        climate_plant_symbols(v), ones(Float32, ns), ones(Float32, ns), ones(Float32, ns), Int(invyr),
                        FFEAct[], 1f0, 40f0, 500f0, Int32(4), false,
                        Float32[], zeros(Float32, ns), zeros(Float32, ns), ones(Float32, ns), nothing)
end

"""
    clim_acts!(s, code)

This cycle's activities of `code`, each with its own parameter count or left alone, marked done and stored in COMMON, in the
order OPFIND gives them: 2801 MORTMULT (clmorts.f:36-51), 2802 AUTOESTB (clauestb.f:35-46), 2803 GROWMULT (clgmult.f:36-49),
2804 MXDENMLT (clmaxden.f:36-44). Species 0 = all.
"""
function clim_acts!(s::StandState, code::Integer)
    c = s.climate::ClimateState
    isempty(c.acts) && return
    code == 2804 && mr_op_cycle!(s)                                   # the cycle's first SDICAL may run before its first keyword
    for a in acts_find(s, c.acts, code)
        p = a.params
        length(p) == (code == 2803 ? 2 : code == 2804 ? 1 : 3) || continue
        ffe_done!(s, a)
        if code == 2802
            c.aestock = p[1]; c.aesntrees = p[2]; c.nespecies = unsafe_trunc(Int32, p[3]); c.laestb = true
        elseif code == 2804
            c.mxdenmult = p[1]
        else
            _clim_mult!(c, code, unsafe_trunc(Int, p[1]), p[2], code == 2801 ? p[3] : 0f0)
        end
    end
    return
end
function _clim_mult!(c::ClimateState, code::Integer, sp::Int, m1::Float32, m2::Float32)
    r = sp == 0 ? eachindex(c.growmult) : 1 <= sp <= length(c.growmult) ? (sp:sp) : (1:0)
    if code == 2803
        c.growmult[r] .= m1
    else
        c.mortmult[r] .= m1; c.mortmult2[r] .= m2
    end
    return
end

"""
    clim_maxden_mult(s, thisyr, clmxdenmult) -> Float32

Climate max-density multiplier (clmaxden.f): scales the SDI-max XMAX by the ratio of the viability-weighted
per-species SDImax between the current year and the inventory year. Per species (with a viability column)
score = clamp(−1+2.5·viab, 0, 1); FIRST/CURRENT = Σ(score·SDIDEF)/Σ(score + (1−maxscore)); XX = 1 if equal,
1.5819767 if first≈0<current, else 1.5819767·(1−exp(−curr/first)) floored 0.15; MXDENMLT = 1+(XX−1)·CLMXDENMULT
(clamped ≥0). CLMXDENMULT defaults 1 (so clmaxden runs even without a MxDenMlt keyword). Used by clim_autoestb!'s
TMAXTRS (for IE, SDI-max only feeds establishment, not the BA-based mortality).
"""
function clim_maxden_mult(s::StandState, thisyr::Real, clmxdenmult::Real)::Float32
    c = s.climate; cd = c.data; ns = length(c.plant_symbols); p = s.plot
    firstyr = Float32(c.inv_year); ty = Float32(thisyr)
    sumwf = 0f0; weisumf = 0f0; sumwc = 0f0; weisumc = 0f0; maxf = 0f0; maxc = 0f0
    anycol = false
    @inbounds for sp in 1:ns
        # clmaxden.f:55-59/68 loops only species with a viability column (INDXSPECIES(I)>0); none ⇒ RETURN (×1).
        # species_vscore returns (1,1) for a missing column, which would count it as fully viable.
        findfirst(==(c.plant_symbols[sp]), cd.labels) === nothing && continue
        anycol = true
        vf = clamp(-1f0 + 2.5f0 * species_vscore(cd, c.plant_symbols[sp], firstyr)[1], 0f0, 1f0)
        vc = clamp(-1f0 + 2.5f0 * species_vscore(cd, c.plant_symbols[sp], ty)[1], 0f0, 1f0)
        sdidef = p.sp_sdi_def[sp]
        maxf < vf && (maxf = vf); maxc < vc && (maxc = vc)
        sumwf += vf; weisumf += vf * sdidef
        sumwc += vc; weisumc += vc * sdidef
    end
    anycol || return 1f0
    dbg_any(s) && (_mrep(s).e[:tr_cmd] = (maxf, maxc))
    sumwf += (1f0 - maxf); sumwc += (1f0 - maxc)
    fscore = sumwf > 0f0 ? weisumf / sumwf : 0f0
    cscore = sumwc > 0f0 ? weisumc / sumwc : 0f0
    xx = if abs(cscore - fscore) <= 1f-5
        1f0
    elseif fscore <= 1f-10
        cscore > 1f-10 ? 1.5819767f0 : 1f0
    else
        v = 1.5819767f0 * (1f0 - fexp(-(cscore / fscore)))     # clmaxden.f:119 (REAL*4 EXP ⇒ expf)
        v < 0.15f0 ? 0.15f0 : v
    end
    dbg_any(s) && (_mrep(s).e[:tr_cmd] = (_mrep(s).e[:tr_cmd]..., fscore, cscore, xx))
    m = 1f0 + (xx - 1f0) * Float32(clmxdenmult)
    return m < 0f0 ? 0f0 : m
end

"""
    clim_sdical_xmax(s, xmax, fint; icyc = s.control.cycle + 1) -> Float32

sdical.f:216 `CALL CLMAXDEN(SDIDEF,XMAX)` — every SDICAL scales its XMAX by the climate max-density multiplier
(clmaxden.f) from the SECOND cycle on (ICYC≤1 ⇒ MXDENMLT=1), at CURRENTYEAR = IY(ICYC)+(IY(ICYC+1)−IY(ICYC))/2 in
INTEGER arithmetic, with CLMXDENMULT = the latest MxDenMult activity (≤ICYC). Identity when climate is inactive.
The morts.f SDI-max (and the BAMAX = XMAX·0.5454154·PMSDIU cap derived from it) must go through this.
"""
function clim_sdical_xmax(s::StandState, xmax::Real, fint::Real; icyc::Integer = Int(s.control.cycle) + 1,
                          cyear::Real = current_cycle_year(s))::Float32
    c = s.climate
    (c === nothing || !c.active) && return Float32(xmax)
    dbg_any(s) && _tr_clmaxden_head(s, Int(icyc), Float32(xmax))
    after = 0 < s.control.ncycle_eff < icyc                           # the last row: no cycle follows, docs/patches/fvs_last_row_sdimax.patch
    after || clim_acts!(s, 2804)                                      # before the ICYC test (clmaxden.f:36-49)
    icyc <= 1 && return Float32(xmax)
    cy = Float32(round(Int, cyear) + (after ? 0 : div(round(Int, fint), 2)))
    x = Float32(xmax) * clim_maxden_mult(s, cy, c.mxdenmult)
    dbg_any(s) && haskey(_mrep(s).e, :tr_cmd) && _tr_clmaxden_end(s, pop!(_mrep(s).e, :tr_cmd), x)
    return x
end

"SDICAL(0,XMAX) in the current cycle, as GRINCR calls it for BTSDIX and ATSDIX (grincr.f:240, :322): the maximum density with the climate multiplier of CLMAXDEN."
function sdical_xmax(s::StandState)::Float32
    c = s.climate; x = stand_sdimax(s); (c === nothing || !c.active) && return x
    return clim_sdical_xmax(s, x, cycle_period_at(s.control, clamp(Int(s.control.cycle), 0, max(Int(s.control.ncycle_eff) - 1, 0))))
end

"""
TPROB, TMAXTRS (the most trees at this mean diameter) and PTREES (the part of AESNTREES to establish) of CLAUESTB (clauestb.f:53-66). TPROB and RMSQD are those of
the DENSE ahead of stop point 6 (gradd.f:192), also when a caller has changed the trees there.
"""
function clim_stocking(s::StandState, xmax::Float32)
    swap_dense_trees!(s); tprob = stand_tprob(s); rmsqd = stand_qmd(s); swap_dense_trees!(s)
    tmaxtrs = (xmax / 0.02483133f0) * fpow(max(5f0, rmsqd), -1.605f0)
    return tprob, tmaxtrs, tmaxtrs > 1f0 ? clamp(2f0 - 4f0 * (tprob / tmaxtrs), 0f0, 1f0) : 1f0
end

"""
    clim_autoestb!(s, icyc, fint)

Climate auto-establishment (clauestb.f): once an AUTOESTB card is in force (LAESTB), schedule
NATURAL(431) regen for next cycle. TMAXTRS = (XMAX/0.02483133)·max(5,QMD)^−1.605 (max trees at current QMD);
PTREES = clamp(2−4·TPROB/TMAXTRS, 0,1) (low stocking ⇒ establish more); per-species viability POTESTAB (top
`nespecies` with viab≥0.4), scaled XX=clamp(−1+2.5·viab,0,1), normalized, trees = PTREES·TTOADD·frac (dropped
if ≤1). Skips if stocking TPROB > TMAXTRS·AESTOCK·0.01. Trees enter via jl's existing `establish!` (params =
[sp, tpa, 100%surv, age0, ht0, shade0], clauestb.f:226-232). No-op unless a CLIMATE block parsed AutoEstb.
"""
function clim_autoestb!(s::StandState, icyc::Integer, fint::Real)
    c = s.climate
    (c === nothing || !c.active) && return s
    clim_acts!(s, 2802)
    c.laestb || return s
    aestock = c.aestock; aesntrees = c.aesntrees; nespecies = Int(c.nespecies)
    t = s.trees; cd = c.data; ns = length(c.plant_symbols)
    xmax = clim_sdical_xmax(s, stand_sdimax(s), fint; icyc = icyc)     # SDICAL XMAX (+CLMAXDEN from ICYC 2)
    tprob, tmaxtrs, ptrees = clim_stocking(s, xmax)
    (ptrees * aesntrees > 0f0) || return s
    ty = Float32(current_cycle_year(s)) + Float32(fint) / 2f0
    pot = zeros(Float32, ns)
    # clauestb.f:65-72 POTESTAB = raw viability at THISYR, 0 where the species has no viability column
    # (INDXSPECIES=0) — species_vscore's 1.0 fallback would make such a species "fully viable" and establish it.
    @inbounds for sp in 1:ns
        findfirst(==(c.plant_symbols[sp]), cd.labels) === nothing && continue
        pot[sp] = species_vscore(cd, c.plant_symbols[sp], ty)[1]
    end
    order = Vector{Int32}(undef, ns); _rdpsrt!(pot, order)            # clauestb.f:75 RDPSRT(MAXSP,POTESTAB,ISPINDX,.TRUE.)
    nspec = 0
    for sp in order; pot[sp] < 0.4f0 && break; nspec += 1; end
    nspec == 0 && return s
    nspec > nespecies && (nspec = round(Int, nespecies))
    top = order[1:nspec]
    @inbounds for sp in top; pot[sp] = clamp(-1f0 + 2.5f0 * pot[sp], 0f0, 1f0); end
    ttoadd = pot[top[1]] > 0.8f0 ? aesntrees : aesntrees * pot[top[1]]
    ssum = 0f0; @inbounds for sp in top; ssum += pot[sp]; end
    ssum > 0.001f0 || return s
    tprob > tmaxtrs * aestock * 0.01f0 && return s                    # stocking gate (clauestb.f:219)
    nextyr = Int(current_cycle_year(s)) + round(Int, fint) - 1        # OPADD IY(ICYC+1)-1 — WITHIN this cycle
    @inbounds for sp in top
        trees = ptrees * ttoadd * (pot[sp] / ssum)
        trees <= 1f0 && continue
        push!(s.control.schedule, ScheduledActivity(run_dated(nextyr), Int32(431),
                                                    (Float32(sp), trees, 100f0, 0f0, 0f0, 0f0)))
        op_add!(s, nextyr, 431, 0, (sp, trees, 100f0, 0f0, 0f0, 0f0))
        s.estab.active = true    # activate the ESTAB packet so establish! processes the scheduled NATURAL regen
    end
    op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
    return s
end

"""
    climate_report(s; report_year, fint) -> Vector of per-species NamedTuples

The Climate-FVS Viability-and-Effects report (clauestb.f:178-207 → DBSCLSUM / FVS_Climate table). One row per
species passing the importance filter `SPIMP>0.05 || SPVIAB>0.4` (with a viability column). Computed at the
POST-growth stand state, sampling climate at `report_year + fint/2` (THISYR = IY(ICYC)+FINT/2, clgmult.f:81).
FVS labels the row with the cycle-START year but the data reflects the post-growth tree list + mid-cycle climate,
so callers collect this right AFTER `grow_cycle!` passing the pre-advance cycle year as `report_year`. Mort rates
(spmort1/spmort2) are READ from the ClimateState (populated by apply_climate_mort! during the just-run cycle) so
they match the APPLIED mortality exactly. Fields (dbsclsum.f order): sp, viab, ba, tpa, mort1, mort2, gmult
(Σtreemult·prob/Σprob), sitgm (xgsite^clgrowmult), mxden, potestab.
"""
function climate_report(s::StandState; report_year::Real, fint::Real)
    c = s.climate
    (c === nothing || !c.active) && return NamedTuple[]
    cd = c.data; ix = c.indices; t = s.trees; ns = length(c.plant_symbols)
    ty = Float32(report_year) + Float32(fint) / 2f0
    A(sym, yr) = algslp(yr, cd.years, view(cd.attrs, :, ix[sym]))
    smi(yr) = (g = A(:gsp, yr); g > 0f0 ? A(:dd5, yr) / g : 0f0)
    have_grow = !(ix[:mtcm] == 0 || ix[:mmin] == 0 || ix[:dd0] == 0 || ix[:d100] == 0 ||
                  ix[:dd5] == 0 || ix[:gsp] == 0)
    xgsite = ix[:pSite] > 0 ? clim_xgsite(A(:pSite, ty), A(:pSite, Float32(c.inv_year))) : 1f0
    mtcm_now = have_grow ? A(:mtcm, ty) : 0f0; mmin_now = have_grow ? A(:mmin, ty) : 0f0
    smi_now = have_grow ? smi(ty) : 0f0
    spba = zeros(Float32, ns); sptpa = zeros(Float32, ns)
    spviab = ones(Float32, ns); vscore = ones(Float32, ns)
    @inbounds for sp in 1:ns
        spviab[sp], vscore[sp] = species_vscore(cd, c.plant_symbols[sp], ty)
    end
    @inbounds for i in 1:t.n
        d = t.dbh[i]; d <= 0f0 && continue
        sp = Int(t.species[i]); (sp < 1 || sp > ns) && continue
        pr = t.tpa[i]
        spba[sp]  += d * d * pr * 0.005454154f0
        sptpa[sp] += pr
    end
    # The report is snapshotted INSIDE clauestb (pre-advance: s.control.cycle = ICYC−1) ⇒ ICYC = cycle+1. MXDENMLT is
    # the CLMAXDEN value of clauestb's own SDICAL call (CURRENTYEAR in integer arithmetic; 1 at ICYC≤1).
    icyc = Int(s.control.cycle) + 1
    mxden = clim_sdical_xmax(s, 1f0, fint; icyc = icyc, cyear = report_year)
    potestab = _climate_potestab(s, c, cd, ty, fint, icyc)
    tba = _sum_in_order(spba); ttpa = _sum_in_order(sptpa)      # clauestb.f:187-192
    spimp = zeros(Float32, ns)
    @inbounds for sp in 1:ns
        b = tba > 0f0 ? spba[sp] / tba : 0f0
        p = ttpa > 0f0 ? sptpa[sp] / ttpa : 0f0
        spimp[sp] = b + p
    end
    si = _sum_in_order(spimp); si > 0f0 && (spimp ./= si)
    out = NamedTuple[]
    @inbounds for sp in 1:ns
        (spimp[sp] > 0.05f0 || spviab[sp] > 0.4f0) && (findfirst(==(c.plant_symbols[sp]), cd.labels) !== nothing) || continue
        gm = c.spgmult[sp]                                   # this cycle's CLGMULT SPGMULT (clauestb.f:205)
        push!(out, (sp = sp, viab = spviab[sp], ba = spba[sp], tpa = sptpa[sp],
                    mort1 = c.spmort1[sp], mort2 = c.spmort2[sp], gmult = gm,
                    sitgm = fpow(Float32(xgsite), Float32(c.growmult[sp])), mxden = mxden, potestab = potestab[sp]))
    end
    isempty(out) && push!(out, (sp = 0, viab = 0f0, ba = 0f0, tpa = 0f0, mort1 = 0f0, mort2 = 0f0, gmult = 0f0, sitgm = 0f0,
                                mxden = mxden, potestab = 0f0))                  # clauestb.f:216-224 the "--" row
    return out
end

# POTESTAB(I) per species (clauestb.f:80-113), with the AUTOESTB values in force (clinit.f's defaults without a card) — clauestb
# computes the REPORT with those regardless of LAESTB.
function _climate_potestab(s::StandState, c, cd, ty::Real, fint::Real, icyc::Integer)::Vector{Float32}
    ns = length(c.plant_symbols); pot = zeros(Float32, ns)
    clim_acts!(s, 2802)
    aesntrees = c.aesntrees; nespecies = Int(c.nespecies)
    t = s.trees
    xmax = clim_sdical_xmax(s, stand_sdimax(s), fint; icyc = icyc, cyear = Float32(ty) - Float32(fint) / 2f0)   # clauestb.f:37 SDICAL
    _, _, ptrees = clim_stocking(s, xmax)
    (ptrees * aesntrees > 0f0) || return pot
    sc = zeros(Float32, ns)                                        # 0 = no viability column (clauestb.f:66 INDXSPECIES=0)
    @inbounds for sp in 1:ns
        findfirst(==(c.plant_symbols[sp]), cd.labels) === nothing && continue
        sc[sp] = species_vscore(cd, c.plant_symbols[sp], Float32(ty))[1]
    end
    order = Vector{Int32}(undef, ns); _rdpsrt!(sc, order)          # clauestb.f:75 RDPSRT(...,.TRUE.): its tie order
    nspec = 0; for sp in order; sc[sp] < 0.4f0 && break; nspec += 1; end
    nspec == 0 && return pot
    nspec > nespecies && (nspec = round(Int, nespecies))
    top = order[1:nspec]
    @inbounds for sp in top; sc[sp] = clamp(-1f0 + 2.5f0 * sc[sp], 0f0, 1f0); end
    ttoadd = sc[top[1]] > 0.8f0 ? aesntrees : aesntrees * sc[top[1]]
    ssum = 0f0; @inbounds for sp in top; ssum += sc[sp]; end
    ssum > 0.001f0 || return pot
    # (the report's POTESTAB is written BEFORE clauestb.f:219's LAESTB/stocking returns — no stocking gate here)
    @inbounds for sp in top
        xx = ptrees * ttoadd * (sc[sp] / ssum)
        xx <= 1f0 && (xx = 0f0)
        pot[sp] = xx
    end
    return pot
end

"""
    resolve_climate_indices(labels) -> Dict{Symbol,Int}

Port of clin.f:210-227 — locate the column of each named climate attribute used by the
viability/growth models (dd5/mat/map/mtcm/mtwm/gsp/d100/mmin/dd0/gsdd5/pSite and the
species-deviation DEmtwm/DEmtcm/DEdd5/DEsdi/DEdd0/DEpdd5). Returns 0 for any absent label.
"""
function resolve_climate_indices(labels::AbstractVector{<:AbstractString})::Dict{Symbol,Int}
    want = (:dd5, :mat, :map, :mtcm, :mtwm, :gsp, :d100, :mmin, :dd0, :gsdd5, :pSite,
            :DEmtwm, :DEmtcm, :DEdd5, :DEsdi, :DEdd0, :DEpdd5)
    idx = Dict{Symbol,Int}(k => 0 for k in want)
    @inbounds for (i, lab) in enumerate(labels)
        s = Symbol(strip(lab))
        haskey(idx, s) && (idx[s] = i)
        # clin.f:228-238 leaves the loop once these are found: an mtwm or map column after them stays unknown
        all(k -> k === :mtwm || k === :map || idx[k] > 0, want) && break
    end
    return idx
end
