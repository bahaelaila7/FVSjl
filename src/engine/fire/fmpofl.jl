# =============================================================================
# fire/fmpofl.jl — the Potential Fire Report (FMPOFL, fire/vbase/fmpofl.f) for every FFE variant
#
# FMPOFL (called from FMMAIN every FFE year after FMBURN/FMPOCR, fmmain.f:188-194) burns two hypothetical
# fires — SEVERE (FMOIS=1, PREWND(1)/POTEMP(1)) and MODERATE (FMOIS=3, PREWND(2)/POTEMP(2)) — without touching
# the stand, and reports (DBSFMPF / DBSFMPFC):
#   surface + total flame, fire type, torching probability, torching/crowning index (FMCFIR, not SN/CS),
#   crown base height ACTCBH + crown bulk density CBD (FMPOCR), potential mortality (FMEFF ICALL=1: % of basal
#   area and the cubic volume killed), potential PM2.5 smoke (FMCONS ICALL=1) and the fuel models/weights.
# The routines it calls are mirrored here in their FMPOFL shape (FMFINT's weighted intermediates, FMCFIR,
# FMEFF's ICALL=1 accumulation, FMCONS's ICALL=1 smoke, FMPOFL_FMPTRH); they reuse the shared primitives
# (rothermel_surface_fire, fmgfmv, fire_tree_mortality, …) and never mutate the stand.
# =============================================================================

# fmpofl.f:118-119 SWIND = INT(PREWND(IDPL)); POTF* keyword overrides (fs.params.potf) replace the defaults.
const _POFL_FOLMC = 100f0                         # fminit.f:150 FOLMC (foliar moisture, %)

"""
    _pofl_fmfint(s, models, mois, fwind, dpmod) -> NamedTuple

FMFINT's weighted pass over the selected fuel models (fmfint.f:73-419, the FTYP≠2 / ICALL=2 branch): Byram
intensity, flame from the WEIGHTED Byram, and the weighted Rothermel intermediates SSIGMA/SRHOBQ/SXIR/SIRXI/
SPHIS/SFRATE/SCBE, plus HPA = SXIR·384/SSIGMA — each accumulated `x·FWT` in model order, in REAL*4.
"""
function _pofl_fmfint(s::StandState, models, mois::AbstractMatrix{Float32}, fwind::Float32, dpmod::Float32; year::Int = Int(current_cycle_year(s)))
    byram = 0f0; ssig = 0f0; srho = 0f0; sxir = 0f0; sirxi = 0f0; sphis = 0f0; sfrate = 0f0; scbe = 0f0
    dlast = 0f0                                                        # the common DEPTH FMFINT's last FMGFMV leaves
    for (fm, w) in models
        (fm == 0 || w <= 0f0) && continue                              # fmfint.f:89
        load, sav, depth, mext = fmgfmv(s, fm, mois; year = year)
        s.control.fatal && break                                       # fmgfmv.f:130-132 ⇒ RETURN (fmfint.f IRTNCD test)
        depth *= dpmod; dlast = depth
        r = rothermel_surface_fire(load, sav, depth, mext, mois; wind = fwind, slope_tan = s.plot.slope, lhv = _fm_lhv(s, fm))
        byram += r.byram * w; ssig += r.sigma * w; srho += r.rhobqig * w; sxir += r.xir * w
        sirxi += r.xio * w; sphis += r.phis * w; sfrate += r.spread * w; scbe += r.scbe * w
    end
    flame = 0.45f0 * fpow(byram / 60f0, 0.46f0)                         # fmfint.f:810
    hpa = ssig != 0f0 ? sxir * 384f0 / ssig : 0f0
    return (; byram, flame, ssigma = ssig, srhobq = srho, sxir, sirxi, sphis, sfrate, scbe, hpa, depth = dlast)
end

# FMFINT(…, FTYP=2, …, ICALL=2): only the weighted spread SFRATE(2) is used by FMCFIR's bisection/passive steps.
function _pofl_sfrate(s::StandState, models, mois, fwind::Float32, dpmod::Float32)
    dbg_any(s) && _tr_fmfint(s, models, mois, fwind, dpmod, 2, 2)
    return _pofl_fmfint(s, models, mois, fwind, dpmod).sfrate
end

"""
    _pofl_fmcfir(s, models, mois, f, swind, wmult, cbd, actcbh, dpmod) -> NamedTuple

FMCFIR (fire/base/fmcfir.f, byte-identical in every variant build) for one FMPOFL scenario: the crowning index
OACT1 from the FM10 reference model at the fixed midflame wind SWIND·0.4, the torching index OINIT1 (analytic
start, then fmcfir.f's 1000-step bisection of the weighted surface spread against RINIT1), the fire type and the
crown fraction burned CRBURN / final spread RFINAL. `f` is the scenario's FMFINT (slot FMOIS) and `swind` the
INTEGER 20-ft wind.
"""
function _pofl_fmcfir(s::StandState, models, mois::AbstractMatrix{Float32}, f, swind::Int, wmult::Float32,
                      cbd::Float32, actcbh::Integer, dpmod::Float32; fmois::Int = 1)
    d = dbgr(s, "FMCFIR")
    d && trf(s, "(' ENTERING FMCFIR CYCLE=',I3,' FMOIS=',I2,' CBD=',F7.3)", dbg_icyc(s), fmois, cbd)
    cbd <= 0f0 && return (; cftype = "SURFACE", crburn = 0f0, oinit = -1f0, oact = -1f0, rfinal = f.sfrate)
    init1 = 0f0
    if actcbh != -1
        init1 = (460f0 + 25.9f0 * s.fire.user.folmc) * 0.001333f0                    # fmcfir.f:94 (FOLMC: CANCALC field 5)
        init1 = fpow(init1 * Float32(actcbh), 3f0 / 2f0)
    end
    # FM10 at FWIND = SWIND·0.4 (fmcfir.f:122-143: FMFINT(…,2,HPA2,1) ⇒ FMGFMV(IYR,10), no interpolation)
    dbg_any(s) && _tr_fmfint(s, models, mois, Float32(swind) * 0.4f0, dpmod, 2, 1)
    load, sav, depth, mext = _fm10(s); depth *= dpmod            # FMGFMV(IYR,10) too applies DEPTH = DEPTH*DPMOD (fmgfmv.f:138)
    r10 = rothermel_surface_fire(load, sav, depth, mext, mois; wind = Float32(swind) * 0.4f0, slope_tan = s.plot.slope, lhv = _fm10_lhv(s, models))
    b = 0.02526f0 * fpow(f.ssigma, 0.54f0)                                            # fmcfir.f:146
    oact = 0f0
    if r10.xio < 1f0                                                                   # `IF (SIRXI(2) .LT. 00001)` — integer 1
        oact = -1f0
    else
        oact = ((2.95f0 * r10.rhobqig / (r10.xio * cbd)) - r10.phis - 1f0) / 0.001612f0
        oact = oact > 0f0 ? fpow(oact, 0.7f0) * 0.01137f0 / 0.4f0 : 0f0
    end
    ract = 3.34f0 * r10.spread
    rinit1 = f.hpa > 0f0 ? 60f0 * init1 / f.hpa : 0f0
    oinit = -1f0; sfr2 = r10.spread; iter = 4; diff = 0f0       # trace: I is 4 after `DO I = 1,3`, SFRATE(2) the last FMFINT's
    if actcbh != -1 && f.hpa > 0f0
        oinit = ((60f0 * init1 * f.srhobq / (f.hpa * f.sirxi)) - f.sphis - 1f0) / f.scbe  # fmcfir.f:180
        oinit = oinit > 0f0 ? fpow(oinit, 1f0 / b) * 0.01137f0 / wmult : 0f0
        sfr2 = _pofl_sfrate(s, models, mois, 999f0 * wmult, dpmod)
        if sfr2 < rinit1
            oinit = 999f0
        else
            oinit >= 999f0 && (oinit = 999f0)
            sfr2 = _pofl_sfrate(s, models, mois, oinit * wmult, dpmod); diff = sfr2 - rinit1
            if !(diff <= 0.001f0 && diff >= -0.001f0)
                boundl = 0f0; boundu = 0f0; iter = 1001
                for i in 1:1000                                                        # fmcfir.f DO 200
                    if i == 1
                        diff > 0.001f0 ? (boundl = 0f0; boundu = oinit) : (boundl = oinit; boundu = 999f0)
                    end
                    oinit = (boundu + boundl) / 2f0
                    sfr2 = _pofl_sfrate(s, models, mois, oinit * wmult, dpmod); diff = sfr2 - rinit1
                    d && (trl(s, "ITER NUMBER = ", i); trl(s, "BOUNDL = ", boundl); trl(s, "BOUNDU = ", boundu))
                    (diff <= 0.001f0 && diff >= -0.001f0) && (iter = i; break)
                    diff > 0.001f0 && (boundu = oinit)
                    diff < -0.001f0 && (boundl = oinit)
                    boundu <= 0f0 && (iter = i; break)
                    if boundu > 0f0 && boundu < 0.00000000001f0
                        oinit = 0f0; iter = i; break
                    end
                end
            end
        end
        d && (trl(s, "ITER NUMBER = ", iter); trl(s, "DIFF = ", diff); trl(s, "SFRATE(2) = ", sfr2))
        oinit = min(oinit, 999f0)
    end
    sw = Float32(swind)
    cftype = "SURFACE"; crburn = 0f0; rfinal = f.sfrate
    if oinit > sw
        oact > sw ? (cftype = "SURFACE"; crburn = 0f0; rfinal = f.sfrate) :
                    (cftype = "COND_CRN"; crburn = 1f0; rfinal = ract)
    elseif oact > sw
        cftype = "PASSIVE"
    else
        cftype = "ACTIVE"; crburn = 1f0; rfinal = ract
    end
    if oinit == -1f0 || oact == -1f0
        cftype = "SURFACE"; crburn = 0f0; rfinal = f.sfrate
    end
    if cftype == "PASSIVE"                                                             # fmcfir.f:347-359
        sfr2 = _pofl_sfrate(s, models, mois, oact * wmult, dpmod)
        cfb = (f.sfrate - rinit1) / (sfr2 - rinit1)
        rfinal = f.sfrate + cfb * (ract - f.sfrate)
        crburn = min(cfb, 1f0)
    end
    if d
        for (a, b) in (("SFRATE(FMOIS) = ", f.sfrate), ("SFRATE(2) = ", sfr2), ("RACT = ", ract), ("RINIT1 = ", rinit1), ("CRBURN = ", crburn)); trl(s, a, b); end
        trf(s, "(' FMCFIR FMOIS=',I2,' CFTMP=',A,' OINIT1=',F13.3,' OACT1=',F13.3,' RFINAL=',F13.3)", fmois, rpad(cftype, 8), oinit, oact, rfinal)
    end
    s.control.ev_x.firtype = cftype == "PASSIVE" ? 2 : cftype == "SURFACE" ? 3 : 1
    return (; cftype, crburn, oinit, oact, rfinal)
end

"""
    _pofl_fmeff(s, flame, sch, crburn, burnseas, psburn, year, cyclen) -> (pomort, pvolkl, bcrown)

FMEFF with ICALL=1 (fmeff.f): per record a RANN draw against PSBURN (the stream is restored, RANNGET/RANNPUT), the
FMEFF mortality PMORT for burned records, POMORT = PMORT·FMPROB plus the crown-fire share CRBURN·(FMPROB−POMORT),
accumulated as BA (DBH/24)² and volume (MCFV for CS/LS/NE/SN, CFV elsewhere). Returns POMORT = BAMORT/TOTBA, the
volume killed PVOLKL and the potential crown material burned PBRNCR (BCROWN, tons/ac) that FMCONS smokes.
`bcrown0` is the snag-crown (CWD2B/CWD2B2) head of BCROWN, taken by `_pofl_bcrown_cwd2b` on the FMPOFL year's pools.
"""
function _pofl_fmeff(s::StandState, flame::Float32, sch::Float32, crburn::Float32, burnseas::Integer,
                     psburn::Float32, year::Integer, cyclen::Real, bcrown0::Float32 = _pofl_bcrown_cwd2b(s.fire, crburn, psburn))
    fs = s.fire; t = s.trees; coef = s.coef
    bcrown = bcrown0; de = dbgr(s, "FMEFF")
    saved = rannget(s.rng)                                                             # fmeff.f:143
    bamort = 0f0; totba = 0f0; pvolkl = 0f0; pomort = 0f0
    merch = _fm_volkill_merch(s.variant)
    @inbounds for i in 1:t.n
        pmort = 0f0
        xran = rann!(s.rng); lpsburn = !(xran * 100f0 > psburn)
        de && _tr_fmeff_tree(s, i, Int(year), xran, psburn)
        fmprob = t.tpa[i]; d = t.dbh[i]
        if lpsburn && fmprob > 0f0
            # FMEFF CRL = HT·FMICR/100 (fmeff.f:167): after a burn FMICR is the fire-shortened crown (FMKILL hands it back later)
            icr = length(fs.fmicr) == t.n ? Int(fs.fmicr[i]) : Int(t.crown_pct[i])
            csv = crown_volume_scorched(sch, t.height[i], icr)
            sp = Int(t.species[i])
            pmort = fire_tree_mortality(coef, sp, d, flame, csv, s.variant)
            pmort = fire_mortality_adjust(pmort, sp, d, burnseas, s.variant)
            (d <= 1f0 && csv > 50f0) && (pmort = 1f0)
            pmort *= active_fmort_mult(s.control, sp, year, d)
            pmort = clamp(pmort, 0f0, 1f0)
            bcrown = _fm_bcrown(bcrown, s, i, crburn, sch, cyclen, true; icr = icr)
        end
        pomort = pmort * fmprob                                                        # fmeff.f:556-564
        lpsburn && (pomort = pomort + crburn * (fmprob - pomort))
        bamort = bamort + pomort * ((d / 24f0) * (d / 24f0))
        totba = totba + fmprob * ((d / 24f0) * (d / 24f0))
        pvolkl = pvolkl + (merch ? t.merch_cuft_vol[i] : t.cuft_vol[i]) * pomort
    end
    rannput!(s.rng, saved)
    totba != 0f0 && (pomort = bamort / totba)                                          # fmeff.f:603
    return (pomort, pvolkl, bcrown)
end

# FMEFF's first BCROWN term (fmeff.f:118-138): the crown of pre-existing snags still waiting to fall (CWD2B, CWD2B2)
# burned by the crown-fire share, ISZ-major / IDC / ITM order. FMPOFL calls FMEFF inside the FMMAIN year (fmmain.f:196)
# BEFORE that year's FMSNAG/FMCWD/FMCADD (fmmain.f:232-241) drop the year's crown fall, so the pools are the
# FMPOFL-year ones — jl's non-fire path runs FMEFF later at the FMMAIN seam, after the cycle's fuel years advanced
# CWD2B, so the head is taken at report time (MEASURED FVSie 11855985010690 salvage 2016 sev: live CWD2B head
# 0.19410081 t/ac, seam-time pools gave 0.0017268 ⇒ Pot_Smoke_Sev 0.31296 live vs 0.31091).
function _pofl_bcrown_cwd2b(fs, crburn::Float32, psburn::Float32)::Float32
    bcrown = 0f0
    if crburn > 0f0
        @inbounds for isz in axes(fs.cwd2b, 2), idc in axes(fs.cwd2b, 1), itm in axes(fs.cwd2b, 3)
            bcrown += crburn * fs.cwd2b[idc, isz, itm] * psburn / 100f0 * _FM_P2T
            bcrown += crburn * fs.cwd2b2[idc, isz, itm] * psburn / 100f0 * _FM_P2T
        end
    end
    return bcrown
end

# FMCONS ICALL=1 (fmcons.f:196-360, BTYPE=0, IPM=1): TSMOKE = Σ PRBURN·BURNZ·EMMFAC over the fuel classes, then
# PLVBRN·FLIVE·EMFACL for herb and shrub one at a time — the pools are not touched. PBRNCR·EMFACL(4) is added by
# `_pofl_smoke` once FMEFF has produced PBRNCR (the FMMAIN seam), and PSMOKE·P2T is what DBSFMPF reports.
function _pofl_tsmoke_base(fs, mois::AbstractMatrix{Float32}, psburn::Float32; so::Bool = false, activity::Bool = false,
                           fmslop::Float32 = 0f0, fwind::Float32 = 0f0, depth::Float32 = 0f0, cfim = nothing)::Float32
    pr0, _ = fmcons_prburn(fs, mois; so = so, activity = activity, fmslop = fmslop, fwind = fwind, depth = depth, cfim = cfim)
    m4 = mois[1, 4]
    im = m4 <= 0.20f0 ? 3 : m4 <= 0.375f0 ? 2 : 1
    ts = 0f0
    @inbounds for il in 1:11
        z = 0f0
        for k in 1:2, l in 1:4; z += fs.cwd[il, k, l]; end
        f = pr0[il] * psburn / 100f0
        ts = ts + f * z * _FM_EMMFAC[im, il, 1]
    end
    ts = ts + (1f0 * psburn / 100f0) * fs.flive[1] * _FM_EMFACL[1]
    ts = ts + (0.6f0 * psburn / 100f0) * fs.flive[2] * _FM_EMFACL[1]
    return ts
end
_pofl_smoke(tsbase::Float32, pbrncr::Float32) = (tsbase + pbrncr * _FM_EMFACL[1]) * _FM_P2T

# FMPOFL_NPROB (fmpofl.f, Adams 1969 Algorithm 39): returns Q, the upper-tail probability (FMPOFL calls it as
# NPROB(Z,Q,PT,PDF), so PT receives the routine's Q).
function _pofl_nprob_upper(z::Float64)::Float64
    zabs = abs(z)
    zabs > 12.7 && return z < 0 ? 1.0 : 0.0
    y = 0.5 * z * z
    pdf = dexp(-y) * 0.398942280385                    # DOUBLE PRECISION EXP ⇒ glibc exp
    q = zabs > 1.28 ?
        pdf / (zabs - 3.8052e-8 + 1.00000615302 / (zabs + 3.98064794e-4 + 1.98615381364 / (zabs - 0.151679116635 +
               5.29330324926 / (zabs + 4.8385912808 - 15.1508972451 / (zabs + 0.742380924027 + 30.789933034 /
               (zabs + 3.99019417011)))))) :
        0.5 - zabs * (0.398942280444 - 0.399903438504 * y / (y + 5.75885480458 - 29.8213557808 /
               (y + 2.62433121679 + 48.6959930692 / (y + 5.92885724438))))
    return z < 0 ? 1.0 - q : q
end

"""
    _pofl_fmptrh(s, year, flm1, flm2) -> (ptr1, ptr2)

FMPOFL_FMPTRH (fmpofl.f:446-651): the probability of torching for the severe and moderate SURFACE flames. Crown
base heights sorted DESCENDING (RDPSRT), MOD(IYR,10) discarded draws, 30 virtual 0.025-ac plots (one RANN per
record in sorted order), the lowest ignitable crown per plot, then the NPROB upper tail on the log scale
(σ .25) averaged over the reps in mixed REAL/DOUBLE as FVS sums it. The RNG state is restored (RANNGET/RANNPUT).
"""
function _pofl_fmptrh(s::StandState, year::Integer, flm1::Float32, flm2::Float32)
    t = s.trees; mxi = t.n
    (mxi <= 0 || (flm1 <= 0f0 && flm2 <= 0f0)) && return (0f0, 0f0)
    prb = t.tpa; ht = t.height
    cbh = Float32[ht[i] * (1f0 - (Float32(t.crown_pct[i]) * 0.01f0)) for i in 1:mxi]
    indx = zeros(Int, max(mxi, 30))
    rdpsrt!(mxi, cbh, view(indx, 1:mxi), true)
    saved = rannget(s.rng)
    for _ in 1:mod(Int(year), 10); rann!(s.rng); end
    avht = 0f0; ssum = 0f0
    lim, cap = _metric_variant(s.variant) ? (40.47f0, 40.57f0) : (40f0, 40f0)          # metric/fire/vbase/fmpofl.f:674-677 (BC, ON)
    @inbounds for i in 1:mxi                                                           # record order
        p = prb[i]
        ssum + p > lim && (p = cap - ssum)
        ssum = ssum + p
        avht = avht + ht[i] * p
        ssum >= lim && break
    end
    ssum > 0f0 && (avht = avht / ssum)
    crit = max(5f0, min(0.5f0 * avht, 50f0))
    mincb = fill(-1f0, 30); yes = zeros(Int, mxi)
    for irep in 1:30
        itop = false; nyes = 0
        @inbounds for ii in 1:mxi
            i = indx[ii]
            ran = rann!(s.rng)
            if prb[i] > 1000f0 || ran > fexp(-prb[i] * 0.025f0)   # fmpofl.f:544 REAL EXP ⇒ glibc expf
                nyes += 1; yes[nyes] = i
                ht[i] >= crit && (itop = true)
            end
        end
        mincb[irep] = -1f0
        itop || continue
        @inbounds for ii in nyes:-1:1
            i = yes[ii]
            if ht[i] >= crit
                mincb[irep] = cbh[i]; break
            else
                if ii > 1
                    mxht = ht[i]
                    for jj in (ii - 1):-1:1
                        j = yes[jj]
                        if mxht * 1.25f0 > cbh[j]
                            mxht < ht[j] && (mxht = ht[j])
                            if mxht >= crit
                                mincb[irep] = cbh[i]; break
                            end
                        end
                    end
                end
                mincb[irep] > -1f0 && break
            end
        end
    end
    sel = [i for i in 1:30 if mincb[i] != -1f0]
    lmin = Float32[flog(mincb[i]) for i in sel]       # fmpofl.f:605-611 REAL LOG ⇒ glibc logf
    p = 1f0 / 30f0
    ptr(flm) = begin
        acc = 0f0
        if flm > 0.0001f0
            mxnt = flog(fpow(flm / 0.0775f0, 1.45f0) / 30.5f0)
            for lm in lmin
                z = Float64(lm - mxnt) / 0.25
                pt = _pofl_nprob_upper(z)
                pt < 1e-7 && (pt = 0.0)
                acc = Float32(Float64(acc) + pt * Float64(p))
            end
        end
        acc
    end
    r1 = ptr(flm1); r2 = ptr(flm2)
    rannput!(s.rng, saved)
    return (r1, r2)
end

# FVS calls FMMAIN from GRADD after GRINCR's increment draws and after TRIPLE (grincr.f:543): FMEFF's potential
# kill and FMPTRH run over that TRIPLEd record list at that RNG state. jl's non-fire path reaches the FMMAIN seam
# before it triples, so the seam runs them on a scratch copy tripled from the cycle's stash (same records FVS has).
# The scratch tripling must not reach the per-record extension state that TRIPLE also splits (BRTRIP, SVTRIP): SVS's
# live objects would be re-pointed at scratch records (MEASURED SN 156207237010854 SVS+FMIN: objects 23-31 moved from
# record 1 to 12 ⇒ SVRMOV killed 42 objects at the cycle-1 SVMORT, live 9).
function _pofl_with_fmmain_trees(f, s::StandState, stash)
    stash === nothing && return f()
    t0 = s.trees; w0 = s.wpbr; v0 = s.svs
    s.trees = deepcopy(t0); s.wpbr = nothing; s.svs = nothing
    try
        triple_records!(s, stash)
        return f()
    finally
        s.trees = t0; s.wpbr = w0; s.svs = v0
    end
end

# SN/CS skip FMCFIR (CRBURN=0, OINIT1=OACT1=−1); CR/CS/LS/SN/TT/UT re-select the fuel models under each scenario's
# moisture (fmpofl.f:133-139), every other variant keeps the year's FMCFMD3 selection (moisture-independent).
_pofl_east(v) = v isa Southern || v isa CentralStates
# ON (metric/fire/vbase/fmpofl.f:154-161 and fire/vbase/fmcfmd2.f:654-661 FMCFMD3 both leave 'ON' out of their FMCFMD
# lists; only canada/fire/bc/fmburn.f:396-404 selects ON's fuel models, inside an actual burn): the potential-fire
# report of a no-burn year runs with NFMODS=0 — zero surface flame/mortality, no fuel models. Since FVS 5315d09e the
# report/DB rows exist for every year (MEASURED new oracle FVSon_up 21197892010661 SIMFIRE: Fuel_Mod1 8 / Flame_Len_Sev
# 0.6367 m in the 1984 burn year only, 0 / 0.0 in 1974, 1994-2014). In a burn year the report keeps the burn's own
# FMBURN selection (burn moisture/wind) for both scenarios (MEASURED 21769405010661 SIMFIRE 1997: 10/55 9/45 as the
# FVS_BurnReport, where a re-selection on the severe potential moisture gives 10/55 8/45). A FUELMODL list in force
# (FMCFMD3 returns at LUSRFM, fmcfmd2.f:502) or FIRECALC 1/2 (FMCFMD3 → FMCFMD2 / model 89 for every variant,
# fmcfmd2.f:528,662) select the models as in every other variant (MEASURED FVSon_up kwcov_on ffe_fuelmodl/firecalc*).
function _on_pofl_models(fs, year::Int)
    for b in Iterators.reverse(fs.burn_reports)
        b.year == year && return [(Int(m[1]), Float32(m[2])) for m in b.models]
    end
    return Tuple{Int,Float32}[]
end
_pofl_reselect(v) = v isa CentralRockies || v isa CentralStates || v isa LakeStates || v isa Southern ||
                    v isa Teton || v isa Utah

"""
    fmpofl_report(s, year; cyclen, fire_basis, seam) -> NamedTuple

One FMPOFL year: the DBSFMPF row values (surface/total flame, fire types, PTORCH, OINIT1(1)/OACT1(1), ACTCBH,
CBD, INT(POKILL·100), INT(POVOLK), PSMOKE·P2T, the severe (SFMOD/SFWT) and current (FMOD/FWT) fuel models with
weights INT(W·100+.5)) and the DBSFMPFC conditions (wind PREWND, INT(POTEMP), 100·MOIS) per scenario.
`seam=false` samples the fire behaviour on the year-start fuels and leaves FMEFF/FMPTRH (tree list + RNG) to
`fmpofl_fmmain`, called at the FMMAIN seam; `seam=true` (a SIMFIRE cycle's post-fire hook, already at the seam
on the tripled list) does both. `fire_basis`: a fire burned this FMMAIN year — FMCFMD3 re-selects the models
after FMBURN (fmmain.f:189) but on FMTRET's year-start SMALL/LARGE (fmtret.f:371-387, before the consumption).
"""
function fmpofl_report(s::StandState, year::Integer; cyclen::Real = 5, fire_basis::Bool = false, seam::Bool = true,
                       vtrip::Bool = false)
    fs = s.fire
    (fs === nothing || !fs.active) && return nothing
    wmult = fire_wind_reduction(fs.percov)
    # FMPOCR (fmmain.f:188) walks FMMAIN's list: the TRIPLEd one in a tripling cycle (`vtrip` when sampled pre-TRIPLE), and
    # after a burn the fire-shortened FMICR (MEASURED FVSsn_g16 216786838010854 2004 CBD 0.019078491 live vs 0.019078489
    # on the untripled list).
    cf = canopy_bulk_density(s; vtrip = vtrip, fmicr = length(fs.fmicr) == s.trees.n ? fs.fmicr : nothing)
    dpmod = _fueltret_dpmod(s, Int(year))
    tr = dbg_any(s) && _tr_on(s)
    env = potfire_env(s.variant)                     # (PREWND(1), POTEMP(1), PREWND(2), POTEMP(2))
    east = _pofl_east(s.variant)
    base_models = nothing
    # FMMAIN calls FMCFMD3 a second time only with BURNYR = IYR (fmmain.f:189), which a fire sets when its scorch height is over PBSCOR
    # (fmburn.f:414, 478): after a weaker fire the report has the fuel models of the fire.
    kept = nothing
    if fire_basis && Int(fs.burnyr) != Int(year) && !fs.user.lusrfm && !(fs.user.iflogic == 0 && _pofl_reselect(s.variant))
        kept = _on_pofl_models(fs, Int(year)); isempty(kept) && (kept = nothing)
    end
    sc = Vector{Any}(undef, 2)
    rfin = s.control.ev_x.rfinal                     # FFE COMMON RFINAL: FMCFIR sets it only past its CBD>0 return
    rfk = Float32[0f0, 0f0]
    for (k, fmois) in enumerate((1, 3))
        pc = fs.params.potf[k]
        mois = pc.mois[1] >= 0f0 ? _moisture_matrix(pc.mois) : fuel_moisture(fmois, s.variant)
        prewnd = pc.wind >= 0f0 ? pc.wind : env[2k - 1]
        potemp = pc.temp >= 0f0 ? pc.temp : env[2k]
        burnseas = pc.season > 0 ? Int(pc.season) : 1
        psburn = pc.pab >= 0f0 ? pc.pab : 100f0
        swind = unsafe_trunc(Int, prewnd)                                             # SWIND = INT(PREWND)
        fwind = Float32(swind) * wmult
        # fmpofl.f:125-136 sets the common FWIND = SWIND(FMOIS)·WMULT before CALL FMCFMD, so the dynamic fuel-model logic
        # that reads FWIND (CR/TT/UT LP, PP, MC branches) sees the SCENARIO wind, not the SIMFIRE/default fs.swind
        # (MEASURED FVStt_g16 1856089798290487 SALVAGE 2033: LP cover, >1000 TPA, FMAVH>10 — severe FMD 5, moderate FMD 8
        # live; jl took the severe wind for both ⇒ moderate Fuel_Mod1 5).
        swind_save = fs.swind; seas_save = fs.burnseas
        fs.swind = typeof(fs.swind)(swind); fs.burnseas = Int32(burnseas)      # and BURNSEAS = POTSEAS (LS's fuel models read it)
        tr && _tr_fmmois(s)
        models = tr_mute(s, tr && !(fs.user.iflogic == 0 && _pofl_reselect(s.variant))) do      # the others keep FMCFMD3's
        (s.variant isa Ontario && !fs.user.lusrfm && fs.user.iflogic == 0) ? _on_pofl_models(fs, Int(year)) :
                 kept !== nothing ? kept :
                 (_pofl_reselect(s.variant) || base_models === nothing) ?
                 select_fuel_models(s, mois; fire_basis = fire_basis, year = year,
                                    shrub_phase = fire_basis ? 2 : 1, actcbh = cf.actcbh) : base_models   # post-burn FMCFMD3 (fmmain.f:190) = call 2
        end
        fs.swind = swind_save; fs.burnseas = seas_save
        if tr
            dbg(s, "FMPOFL") && trf(s, "(' IN FMPOFL CALLING FMFINT, FMOIS=',I2)", fmois)
            _tr_fmfint(s, models, mois, fwind, dpmod, fmois, 1; year = Int(year))
        end
        base_models === nothing && (base_models = models)
        f = _pofl_fmfint(s, models, mois, fwind, dpmod; year = Int(year))
        s.control.fatal && return nothing         # fmpofl.f:148-150 FMFINT's FMGFMV ERRGRO(.FALSE.,4) ⇒ RETURN, no DBSFMPF row
        # USECFIM (metric/fire/vbase/fmpofl.f:174-185): FMCONS for the consumption, then CFIM's intensity, flame and ignition
        cs = s.control.cfim; ci = nothing
        if cs.on
            fmcons_prburn(fs, mois; activity = Int(year) - Int(fs.harvyr) <= 5, cfim = cs)
            tr && _tr_cfim_cons(s, mois, Int(year) - Int(fs.harvyr) <= 5, psburn)
            ci = fmcfim!(s, models, mois, Float32(swind), cf.actcbh, fire_basis ? cs.avh : s.plot.avg_height,
                         fire_basis ? cs.atemp : 70f0)
        end
        surf = ci === nothing ? f.flame : ci.flame; pflam = surf
        by = (ci === nothing ? f.byram : ci.byram) / 60f0
        sch = (63f0 / _sch_den(potemp)) * (fpow(by, 7f0 / 6f0) / fpow(by + fpow(fwind, 3f0), 0.5f0))
        cfir = east ? (; cftype = "SURFACE", crburn = 0f0, oinit = -1f0, oact = -1f0, rfinal = f.sfrate) :
                      _pofl_fmcfir(s, models, mois, f, swind, wmult, cf.cbd, cf.actcbh, dpmod; fmois = fmois)
        if ci !== nothing                              # FMCANC replaces FMCFIR's crown fire; no torching / crowning index
            cfir = (; fmcanc(cf.cbd, ci.canburn, ci.ros, fwind, mois[1, 1]; fuel = cs.input[25], tcload = Float32(cf.tcload))..., oinit = -1f0, oact = -1f0)
            tr && _tr_fmcanc(s, fmois, cf.cbd, cfir)
            rfin = cfir.rfinal                         # set whatever CBD is
        end
        (!east && cf.cbd > 0f0) && (rfin = cfir.rfinal)
        rfk[k] = rfin
        if cfir.crburn > 0f0                                                           # fmpofl.f:188-196
            finten = (f.hpa + cf.tcload * 7744.8f0 * cfir.crburn) * cfir.rfinal / 60f0
            flb = 0.45f0 * fpow(finten, 0.46f0)
            flt = 0.2f0 * fpow(finten, 0.667f0)
            pflam = flb + cfir.crburn * (flt - flb)
            sch = (63f0 / _sch_den(potemp)) * (fpow(finten, 7f0 / 6f0) / fpow(finten + fpow(fwind, 3f0), 0.5f0))
        end
        if tr
            dbg(s, "FMPOFL") && trl(s, "SCH = ", sch)
            _tr_pofl_eff(s, Int(year), isempty(models) ? 0 : Int(models[1][1]), pflam, sch, cfir.crburn, burnseas, psburn, cyclen, mois, fwind, f.depth)
        end
        if k == 2                                       # EXPOSR stays in FMCOM for a later fire that does not carry
            _, prduf = fmcons_prburn(fs, mois; so = s.variant isa SouthCentralOregon, activity = Int(year) - Int(fs.harvyr) <= 5,
                                     fmslop = s.plot.slope, fwind = fwind, depth = f.depth, cfim = cs)
            fs.exposr_last = (prduf < 10f0 ? 0f0 : (-8.98f0 + 0.899f0 * prduf)) * psburn / 100f0
        end
        sc[k] = (; surf, pflam, sch, crburn = cfir.crburn, burnseas, psburn, cftype = cfir.cftype, oinit = cfir.oinit,
                 oact = cfir.oact, tsbase = _pofl_tsmoke_base(fs, mois, psburn; so = s.variant isa SouthCentralOregon,
                                           activity = Int(year) - Int(fs.harvyr) <= 5,    # fmcons.f:121 (IYR-HARVYR)
                                           fmslop = s.plot.slope, fwind = fwind, depth = f.depth, cfim = cs),
                 bcrown0 = _pofl_bcrown_cwd2b(fs, cfir.crburn, psburn), models = collect(models), prewnd,
                 sfrate = f.sfrate, sxir = f.sxir,
                 cfim = ci === nothing ? nothing : (; ros = ci.ros * 0.3048f0, byram = ci.byram / 0.3048f0, fcls = cfir.fcls),   # PROS, PBYRAM, PFCLS
                 potemp, mois)
    end
    # DBSFMPF gets the severe models copied up to NFMODS (fmpofl.f:230-236) but the whole common FMOD for the moderate ones.
    mw(m) = (ntuple(i -> i <= length(m) ? Int(m[i][1]) : 0, 4),
             ntuple(i -> i <= length(m) ? Float64(unsafe_trunc(Int, m[i][2] * 100f0 + 0.5f0)) : 0.0, 4))
    smod, swt = mw(filter(x -> x[2] > 1f-6, sc[1].models)); fmod, fwt = mw(sc[2].models)
    s.control.ev_x.rfinal = rfin
    # FVS_PotFire_Cond moistures: the metric FMPOFL (:324, BC and ON) tests PRESVL(IDPL,1) with the IDPL the scenario loop left, 2:
    # both rows take the POTFMOIS values only when the moderate scenario has some, else the default moistures.
    cmois = !_metric_variant(s.variant) ? (sc[1].mois, sc[2].mois) :
            fs.params.potf[2].mois[1] >= 0f0 ?
            ntuple(k -> fs.params.potf[k].mois[1] >= 0f0 ? sc[k].mois : zeros(Float32, size(sc[k].mois)), 2) :
            (fuel_moisture(1, s.variant), fuel_moisture(3, s.variant))
    row = (; surf_sev = sc[1].surf, surf_mod = sc[2].surf, tot_sev = sc[1].pflam, tot_mod = sc[2].pflam,
            type_sev = sc[1].cftype, type_mod = sc[2].cftype, ptorch_sev = 0f0, ptorch_mod = 0f0,
            torch_index = sc[1].oinit, crown_index = sc[1].oact, canopy_ht = Int(cf.actcbh), cbd = cf.cbd,
            mort_ba_sev = 0, mort_ba_mod = 0, mort_vol_sev = 0, mort_vol_mod = 0,
            smoke_sev = _pofl_smoke(sc[1].tsbase, 0f0), smoke_mod = _pofl_smoke(sc[2].tsbase, 0f0),
            smod, swt, fmod, fwt, year = Int(year), cyclen = cyclen,
            eff = ((sc[1].pflam, sc[1].sch, sc[1].crburn, sc[1].burnseas, sc[1].psburn, sc[1].tsbase, sc[1].bcrown0),
                   (sc[2].pflam, sc[2].sch, sc[2].crburn, sc[2].burnseas, sc[2].psburn, sc[2].tsbase, sc[2].bcrown0)),
            cfim_sev = sc[1].cfim, cfim_mod = sc[2].cfim,
            snfmods = _nfmods(sc[1].models),
            nfmods = isempty(sc[2].models) ? s.control.cfim.nfmods : _nfmods(sc[2].models),   # ON without a fire: FMUSRFM zeroed FMOD, NFMODS stays
            povolk_sev = 0f0, povolk_mod = 0f0,                                  # raw POVOLK (metric DBSFMPF converts)
            # the FMPOFL COMMON the POTSRATE/POTREINT/POTFTYPE/FUELMODS event-monitor functions read (fmpofl.f:207-220):
            # SFRATE, RFINAL (SN/CS never run FMCFIR and a CBD≤0 FMCFIR returns early ⇒ RFINAL keeps its last value, zero COMMON
    # init; a SIMFIRE's FMBURN→FMCFIR assignment is not tracked), SXIR, CFTYPE (blank for SN/CS ⇒ POTTYP unset), and the
            # FMOD/FWT the last (moderate) FMCFMD call left; POTKIL is merged by fmpofl_fmmain.
            ev = (; sfrate = (sc[1].sfrate, sc[2].sfrate), rfinal = (rfk[1], rfk[2]),
                  sxir = (sc[1].sxir, sc[2].sxir), cftype = east ? ("", "") : (sc[1].cftype, sc[2].cftype),
                  fmods = sc[2].models, potkil = (0f0, 0f0)),
            tmois = (sc[1].mois, sc[2].mois),             # the text report's conditions rows; the metric table has its own (cmois)
            cond = ntuple(k -> (m = cmois[k];
                                (; wind = sc[k].prewnd, temp = unsafe_trunc(Int, sc[k].potemp), potemp = Float32(sc[k].potemp),
                                 mois = (100f0 * m[1, 1], 100f0 * m[1, 2], 100f0 * m[1, 3], 100f0 * m[1, 4], 100f0 * m[1, 5],
                                         100f0 * m[2, 1], 100f0 * m[2, 2]))), 2))
    return seam ? fmpofl_fmmain(s, row) : row
end

"""
    fmpofl_fmmain(s, row) -> NamedTuple

The tree-list half of FMPOFL at the FMMAIN seam (FVS's RNG state, the TRIPLEd records): FMEFF ICALL=1 for each
scenario (INT(POKILL·100), INT(POVOLK), PBRNCR into the smoke) and FMPOFL_FMPTRH on the two surface flames.
"""
function fmpofl_fmmain(s::StandState, row)
    pom = zeros(Float32, 2); pvk = zeros(Float32, 2); smk = zeros(Float32, 2)
    for k in 1:2
        pflam, sch, crburn, burnseas, psburn, tsbase, bcrown0 = row.eff[k]
        pom[k], pvk[k], pbrncr = tr_mute(() -> _pofl_fmeff(s, pflam, sch, crburn, burnseas, psburn, row.year, row.cyclen, bcrown0), s, dbg_any(s))
        smk[k] = _pofl_smoke(tsbase, pbrncr)
    end
    pt = _pofl_fmptrh(s, row.year, row.surf_sev, row.surf_mod)
    return merge(row, (; ptorch_sev = pt[1], ptorch_mod = pt[2],
                       mort_ba_sev = unsafe_trunc(Int, pom[1] * 100f0), mort_ba_mod = unsafe_trunc(Int, pom[2] * 100f0),
                       mort_vol_sev = unsafe_trunc(Int, pvk[1]), mort_vol_mod = unsafe_trunc(Int, pvk[2]),
                       povolk_sev = pvk[1], povolk_mod = pvk[2],
                       smoke_sev = smk[1], smoke_mod = smk[2], ev = merge(row.ev, (; potkil = (pom[1], pom[2])))))
end
