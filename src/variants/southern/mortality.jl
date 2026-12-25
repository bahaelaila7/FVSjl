# =============================================================================
# mortality.jl — Southern periodic mortality (MORTS)
#
# Ported from: sn/morts.f.
#
# Each cycle a fraction of each tree's trees-per-acre dies. SN combines:
#   * background mortality — a Hamilton logistic of DBH: ri = 1/(1+exp(b0+b1·DBH));
#   * density (Pretzsch) — when stand density `t` exceeds PMSDIL·(max density at the
#     stand QMD), a self-thinning-line rate `rn` applies instead.
# Per tree, deaths = PROB·(1−(1−rip)^FINT). Validated vs Oracle A on snt01 cycle-1
# (SDIMAX 348.4, t 589.65, dia0 4.70, d10 5.52, tn10 559, rn 0.0109, ~29 TPA).
# Tables (b0=PMSC, b1=PMD) copied verbatim.
# =============================================================================

const SDI_EXP = -1.605f0
const PRETZSCH_SDIK = 0.02483133f0

# Mortality self-thinning trajectory growth (morts.f:225/583/690). FVS runs MORTS
# *before* GRADD's concave sqrt rescaling, so every SDI/size-cap diameter trajectory
# uses the 5-yr DG *linearly* extrapolated to FINT years: G = DG_5/BARK · FINT/5.
# We only retain the sqrt-scaled fint-year growth, so recover DG_5 from it first.
# Identity at fint=5 ⇒ snt01 and all 5-yr scenarios stay bit-exact.
# `yr` = the growth-model native period (FVS /CONTRL/ YR): 5 for SN, 10 for NE. The
# Fortran is `G = (DG/BARK)·(FINT/YR)`; this reconstructs the YR-year DG from the stored
# fint-year increment, then linearly extrapolates by FINT/YR. Identity at fint==yr.
#
# ★ This squaring+sqrt reconstruction is FAITHFUL, not a jl artifact (task #70, REFUTED 2026-07-06).
# I tried threading the clean bounded-native 5-yr DG straight through (stash `mort_dg` at growth time,
# skip the roundtrip). Result: every native 5-yr class stayed bit-exact (identity branch), but the
# NON-native cycles (timeint10/cycleat/s5/s9) REGRESSED — BA drifted off the live golden by whole trees
# (129 vs 127) that had been BIT-EXACT with this reconstruction. i.e. live FVS's own Float32 op-sequence
# matches THIS roundtrip, not the clean direct DGb (FVS's MORTS reads the FINT-scaled DG and recovers the
# linear increment the same squaring/sqrt way — the two agree in ℝ but differ ~1 ULP in Float32, and the
# knife-edge kill flips on that ULP). So the reconstruction is the correct Float32 path; do NOT "simplify"
# it to a direct native stash. The timeint10 residual is the mortality knife-edge, NOT this roundtrip.
@inline function _mort_traj_g(dg_ib_fint::Float32, dbh::Float32, bark::Float32, fint::Float32, yr::Float32 = 5f0)
    fint == yr && return dg_ib_fint / bark    # exact identity — avoid the sqrt roundtrip's 1-ULP noise
    dib  = dbh * bark
    ddsf = (dg_ib_fint + dib)^2 - dib * dib   # fint-year inside-bark DDS
    ddsy = ddsf * (yr / fint)                 # back to YR-year DDS
    dgy  = sqrt(dib * dib + ddsy) - dib       # YR-year inside-bark DG
    return (dgy / bark) * (fint / yr)         # outside-bark, linear FINT extrapolation
end
# MORTS's G for a variant whose DG is still on the YR-year basis at MORTS (gradd.f:79-90 rescales it only after
# GRINCR — _gradd_rescale): morts.f `G = (DG(I)/BARK) * (FINT/YR)` directly; otherwise jl's FINT-year DG is taken back
# to YR years first (_mort_traj_g).
@inline _mort_g(s::StandState, dg::Float32, dbh::Float32, bark::Float32, fint::Float32, yr::Float32) =
    _gradd_rescale(s.variant) ? (dg / bark) * (fint / yr) : _mort_traj_g(dg, dbh, bark, fint, yr)
# Background-mortality coefficients (PMSC/PMD) and SDIMAX defaults live in
# data/southern/species_coefficients.csv (mort_bkgd_intercept/mort_bkgd_dbh).

# stand_sdimax (general SDICAL) lives in engine/standstats.jl — shared across variants.

"""
    sdi_max_check!(state)

SDICHK (sdichk.f): if the INITIAL stand stocking exceeds 5% above the upper density
limit (TPROB > (PMSDIU+0.05)·temmax), the species SDI maxima are too low for this
stand — reset them all to a value `tem2` fitted to the observed (TPROB, QMD) so the
self-thinning mortality doesn't run away. Called once at setup. No-op for stands at or
below the limit (e.g. snt01). Without it, over-dense single-species stands over-kill.
"""
function sdi_max_check!(s::StandState)
    t = s.trees; n = t.n
    n == 0 && return s
    sdimax = stand_sdimax(s)
    sdimax < 5f0 && return s
    p = s.plot
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    zeide = s.control.zeide_sdi
    # sdichk.f:73-79 reads DENSE's stand stats: TEMD0 = RMSQD (or DR016 when LZEIDE), TEMTPA = TPROB. DENSE
    # (dense.f DO 50 ISPC / I=IND1(I3)) sums TPROB and TSUMD2 = Σ D·(D·P) over ALL live trees (no DBH threshold);
    # only the Zeide SUMDR0 is restricted to D>=DBHSDI, and DR016=(SUMDR0/TPROB)**(1./1.605) divides by the
    # ALL-tree TPROB. (jl had restricted all three to D>=DBHSTAGE ⇒ a different decision/reset CONST on stands
    # with sub-threshold trees: BM 504545927126144 CONST 46E242EA vs live 46E242DC.)
    tprob = 0f0; sumdr = 0f0; sumd2 = 0f0
    @inbounds for i in _ind1_order(s)
        d = t.dbh[i]; pr = t.tpa[i]
        tprob += pr
        sumd2 += d * (d * pr)
        d >= s.control.dbh_sdi && (sumdr += pr * fpow(d, 1.605f0))     # dense.f:185 IF(D.GE.DBHSDI)
    end
    tprob <= 0f0 && return s
    # sdichk.f:78-81 — the over-density DECISION (TEMMAX) and the SDImax RESET use the UNFLOORED
    # RMSQD/DR016 (TEMD0). The 0.3 floor (DQ0, sdichk.f:59-61) feeds ONLY TMD0→UPLIM, a cosmetic
    # warning jl doesn't emit. So dq0 here (decision + reset) must NOT be floored. (Was floored — a GAP
    # that diverged for dense sub-inch stands, QMD<0.3.)
    dq0 = zeide ? fpow(sumdr / tprob, 1f0 / 1.605f0) : sqrt(sumd2 / tprob)   # TEMD0 = DR016 : RMSQD (DENSE)
    const_v = sdimax / PRETZSCH_SDIK
    upmax = min(pmsdiu + 0.05f0, 1f0)
    temmax = const_v * fpow(dq0, SDI_EXP)                 # sdichk.f:81 CONST*(TEMD0**(-1.605))
    tprob <= upmax * temmax && return s        # not over the upper limit ⇒ keep SDIDEF
    const_v2 = fexp(flog(tprob + 1f0) + 1.605f0 * flog(dq0)) / pmsdiu   # sdichk.f:87
    tem2 = const_v2 * PRETZSCH_SDIK
    @inbounds for i in 1:MAXSP; p.sp_sdi_def[i] = tem2; end
    # sdichk.f:106 CALL ERRGRO(.TRUE.,41) — absent from metric/base/sdichk.f (BC/ON print the metric warning, no FVS_Error row)
    _metric_variant(s.variant) || errgro!(s, 41)
    return s
end

# Pretzsch self-thinning target density tn10 (morts.f:200-343). The self-thinning
# line (slope/intercept) is computed ONCE per stand and PERSISTED in `dens`
# (SLPMRT/CEPMRT, morts.f:317-322); subsequent cycles reuse it with the new d10.
function _pretzsch_tn10(dens::Density, t, dia0, d10, const_v, pmsdil, pmsdiu)
    tmd0  = min(const_v * fpow(dia0, SDI_EXP), 35000f0)          # morts.f:349 CONST*(DIA0**(-1.605))
    t85d0 = tmd0 * pmsdiu;  t55d0 = pmsdil * tmd0
    tmd10  = min(const_v * fpow(d10, SDI_EXP), 35000f0)         # morts.f:359
    t85d10 = tmd10 * pmsdiu; t55d10 = pmsdil * tmd10

    t > t85d0 && return min(t85d10, t)

    # solve the self-thinning line at a trial density → (slope, intercept)
    line(tem) = begin
        d55m = (flog(tem) - flog(pmsdil * const_v)) / SDI_EXP   # morts.f:403
        t55m = flog(tem)                                       # morts.f:404
        d85m = d55m * 1.25f0
        local slp::Float32
        while true
            d85m = clamp(d85m, 0.125f0, 5f0)
            t85m = flog(const_v * fpow(fexp(d85m), SDI_EXP) * pmsdiu)   # morts.f:409 ALOG(CONST*(EXP(D85M)**(-1.605))*PMSDIU)
            slp = (t85m - t55m) / (d85m - d55m)
            (slp > -0.5f0 && d85m < 5f0) ? (d85m += 0.1f0) : break
        end
        (slp, t55m - slp * d55m)
    end

    local slp::Float32, cept::Float32
    if t > t55d0                                   # ipath 1: converge treeit
        abs(t85d0 - t) <= 5f0 && return min(t85d10, t)
        treeit = t + 0.1f0 * t; slp = 0f0; cept = 0f0
        for _ in 1:100
            slp, cept = line(treeit)
            diff = t - fexp(cept + slp * flog(dia0))       # morts.f:420-421
            (-5f0 <= diff <= 5f0) && break
            treeit += 0.5f0 * diff
        end
    else                                           # t ≤ t55d0
        t <= t55d10 && return t
        slp, cept = line(t)                        # ipath 2
    end
    # persist the line the first time it is solved; reuse it every later cycle
    if dens.mort_slope == 0f0
        dens.mort_slope = slp; dens.mort_intercept = cept
    end
    return min(fexp(dens.mort_intercept + dens.mort_slope * flog(d10)), t85d10)   # morts.f:433-435
end

"""
    _varmrt_efftr!(efftr, s, v, t, n) -> pass1

Fill the per-tree VARMRT mortality efficiency `efftr` and return PASS1 (=Σ tpa·efftr).
SN (varmrt.f): `efftr = peff(PCT)·shade_adj·0.1`, peff from crown percentile.
NE (ne/varmrt.f): `efftr = peff(RELHT)·(1−VARADJ)·0.1`, peff from relative height.
"""
function _varmrt_efftr!(efftr, s, ::Southern, t::TreeList, n::Int)
    pct = t.crown_ratio; tpa = t.tpa; sp = t.species
    shade_adj = s.coef.species[:varmrt_shade_adj]
    pass1 = 0f0
    @inbounds for i in 1:n
        # PCT**3.0 (sn varmrt.f:146) is a FLOAT-exponent power ⇒ gfortran powf, not x*x*x; jl `^` (Float64-pow-
        # round) differs on ~26% of non-integer PCT (1-ULP PEFF ~1.5e-8) → sub-ULP EFFTR the geometric
        # progression can amplify into a different discrete kill. Route via FFI (doctrine #8) to match FVS.
        pe = clamp(0.84525f0 - 0.01074f0 * pct[i] + 0.0000002f0 * fpow(pct[i], 3f0), 0.01f0, 1f0)
        efftr[i] = pe * shade_adj[sp[i]] * 0.1f0
        pass1 += tpa[i] * efftr[i]
    end
    return pass1
end
# NE `_varmrt_efftr!(::Northeast)` lives in variants/northeast/mortality.jl (loaded after the
# Northeast singleton is defined). The shared `_varmrt!` driver below dispatches on it.

"""
    _varmrt_step_down(temsum, temkil, pass1, minstp, npass) -> step (0 ⇒ GO TO 110)

The ADJUST < 0.8 NPASS step of VARMRT, `NPASS=NPASS-MAX(MINSTP,IFIX((TEMSUM-TEMKIL)/PASS1))` ({sn,ne,cs,ls,cr,ca,ec,ws,on}/
varmrt.f, so/scomrt.f, nc/nwcmrt.f, tt/ttmrt.f, ut/utmrt.f), as patched by docs/patches/livecrash_varmrt_negpass1.patch.
The quotient overflows INTEGER*4 — SIGFPE `invalid` in the trapping builds — once a negative PASS1 (the exhausted-record
`PASS1=PASS1-EFFTR(I)`) has made NPASS very negative and TEMSUM huge: CS 224878157010661 cycle 4 NPASS −1251, TEMSUM
−1.30e11, PASS1 −0.00389 ⇒ 3.34e13; LS 224710613010661 cycle 4 NPASS −918, TEMSUM −5.27e7, PASS1 −0.00202 ⇒ 2.61e10.
A step ≥ 2^31 — or, for NPASS < 0, ≥ NPASS+2^31, where NPASS−step would wrap INTEGER*4 — gives a new NPASS ≤ 0, so the
patch goes to 110 as the NPASS ≤ 0 test would (returned as 0; a real step is ≥ MINSTP ≥ 1); a step < −2^31 is MINSTP.
That is the exact integer step for every INTEGER*4 NPASS and finite quotient, and it never hands trunc(Int, ·) a
quotient beyond Int64. (Compared in Float64, as the patch does in DOUBLE PRECISION: exact for both operands.)
"""
@inline function _varmrt_step_down(temsum, temkil, pass1, minstp, npass)
    q = (temsum - temkil) / pass1
    Float64(q) >= min(2147483648.0, npass + 2147483648.0) && return 0
    return max(minstp, q < -2147483648f0 ? 0 : trunc(Int, q))
end

# The 2026-12-25 VARMRT search guards (docs/patches/livecrash_varmrt_search.patch, all 16 copies: {sn,ne,cs,ls,cr,ca,ec,ws,
# acd}/varmrt.f, canada/on/varmrt.f, ak/seamrt.f, bm/bmtmrt.f, nc/nwcmrt.f, so/scomrt.f, tt/ttmrt.f, ut/utmrt.f). TPAREM is
# the TPA the passes can ever reach: Σ TPALFT over records with TPALFT > 0 and (1-EFFTR) < 1, the exact float limit of
# TEMSUM as NPASS grows (EFFTR ∈ [0,1] in every copy). Guard A: TEMSUM = 0 with TPAREM > 0 (NPASS = 0 after a SHORT pass
# with PASS1 < 0) ⇒ NPASS += MINSTP, ISWTCH = 2, search again (the stock "too big" step for ADJUST = +Inf); TPAREM = 0 ⇒
# no more mortality. Guard B: in the "too big" branch, TEMKIL/TPAREM > 1.2 can never reach ADJUST ≤ 1.2 (the stock search
# never ends) ⇒ TEMWK2 = TPALFT for every killable record, ADJUST = 1, apply and stop. Reported by Dr. Aaron Weiskittel
# (University of Maine).
@inline _varmrt_killable(efftr::Float32) = (1f0 - efftr) < 1f0
function _varmrt_killall!(temwk2, efftr, tpa, killed, n::Int, temkil::Float32, tparem::Float32)::Bool
    temkil / tparem > 1.2f0 || return false
    @inbounds for i in 1:n
        tpalft = tpa[i] - killed[i]
        (tpalft > 0f0 && _varmrt_killable(efftr[i])) && (temwk2[i] = tpalft)
    end
    return true
end

"""
    _varmrt!(killed, efftr, temwk2, s, v, t, n, tokill) -> sumkil

VARMRT (varmrt.f): distribute `tokill` TPA of mortality across the `n` live records
by a geometric progression weighted toward suppressed trees (efficiencies from
`_varmrt_efftr!`, variant-specific). Fills `killed[i]`; returns the total.
"""
function _varmrt!(killed::AbstractVector{Float32}, efftr::AbstractVector{Float32},
                  temwk2::AbstractVector{Float32}, s, v::AbstractVariant,
                  t::TreeList, n::Int, tokill::Float32)
    fill!(view(killed, 1:n), 0f0)
    tokill <= 0f0 && return 0f0
    tpa = t.tpa
    pass1 = _varmrt_efftr!(efftr, s, v, t, n)
    pass1 <= 0f0 && return 0f0
    # IFIX truncates toward zero (not floor): PASS1 goes NEGATIVE once exhausted records subtract their EFFTR
    # (varmrt.f:200 PASS1=PASS1-EFFTR(I)), and the stock oracles then run NPASS=IFIX(SHORT/PASS1)+1 ≤ 0, a negative
    # REAL**INTEGER guess ⇒ TEMSUM < 0 ⇒ ADJUST=TEMKIL/TEMSUM < 0 ⇒ NPASS stepped further down ⇒ GO TO 110 applies
    # XKILL = TEMWK2·ADJUST (negative × negative = an EXTRA kill). There is NO PASS1 guard and NO TEMSUM<0 guard in
    # upstream {sn,ne,cs,ls,cr}/varmrt.f / ut,nc utmrt.f. TEMSUM == 0 (the SIGFPE div-by-zero), PASS1 == 0 (SHORT/0)
    # and a step (TEMSUM-TEMKIL)/PASS1 past INTEGER*4 (IFIX invalid, see _varmrt_step_down) are crash paths; jl keeps
    # ADJUST=1 / stops / goes to the apply step there. The private oracles' crash guard is
    # `IF(TEMSUM .EQ. 0.)` (FVS upstream-1220 9f4c056d); the July patch's `.LE. 0.` also skipped this negative-TEMSUM
    # path — MEASURED FIA CS 286469543489998 cycle 4: TEMSUM −4.904, ADJUST −0.4232, NEW NPASS −42 (2054 TPA 483,
    # the .LE. build 490). MEASURED FVSls_new FIA 18655882010661
    # cycle 3 (DEBUG VARMRT): IPASS 2 JPASS 2 SHORT 4.943 PASS1 −0.2066 ⇒ NPASS −22, TEMSUM −7.371, ADJUST −0.6706,
    # NEW NPASS −81 ⇒ applied; jl broke out on PASS1 ≤ 0 ⇒ cycle mortality 3.2% short on 279 records.
    npass = trunc(Int, tokill / pass1) + 1
    sumkil = 0f0; temkil = tokill; short_v = 0f0; jpass = 0
    while true
        jpass += 1; jpass > 1 && (temkil = short_v)
        iswtch = 0; temsum = 0f0; kilal = false
        while true                                   # adjust npass into [0.8,1.2]
            temsum = 0f0; tparem = 0f0
            @inbounds for i in 1:n
                tpalft = tpa[i] - killed[i]
                if tpalft > 0f0
                    temwk2[i] = -tpalft * (fpowi(1f0 - efftr[i], npass) - 1f0)   # varmrt.f:156 REAL**INTEGER = libgcc __powisf2
                    temsum += temwk2[i]
                    _varmrt_killable(efftr[i]) && (tparem += tpalft)
                end
            end
            minstp = npass > 50 ? 5 : (npass > 20 ? 2 : 1)
            if temsum == 0f0                         # _varmrt_temsum0 (docs/patches/livecrash_varmrt_search.patch, guard A)
                tparem > 0f0 && (npass += minstp; iswtch = 2; continue)
                break
            end
            adjust = temkil / temsum
            if adjust < 0.8f0 && iswtch != 2
                st = _varmrt_step_down(temsum, temkil, pass1, minstp, npass)
                st == 0 && break                             # ⇒ GO TO 110 (patched varmrt.f:175)
                npass -= st; iswtch = 1
                npass > 0 && continue
            elseif adjust > 1.2f0 && iswtch != 1
                kilal = _varmrt_killall!(temwk2, efftr, tpa, killed, n, temkil, tparem)   # guard B
                kilal && break
                npass += max(minstp, trunc(Int, (temkil - temsum) / pass1)); iswtch = 2
                continue
            end
            break
        end
        short_v = 0f0
        adjust = (temsum == 0f0 || kilal) ? 1f0 : temkil / temsum
        @inbounds for i in 1:n
            tpalft = tpa[i] - killed[i]
            tpalft < 0.00001f0 && continue
            xkill = temwk2[i] * adjust
            if (tpa[i] - killed[i] - xkill) <= 0.00001f0
                xk = tpa[i] - killed[i]
                short_v += (xkill - tpa[i]) + killed[i]; pass1 -= efftr[i]   # varmrt.f SHORT+(XKILL-PROB(I)+WK2(I)) — left-assoc
                killed[i] += xk; sumkil += xk
            else
                killed[i] += xkill; sumkil += xkill
            end
        end
        (short_v <= 0f0 || kilal) && break           # a kill-all round ends the search (guard B)
        pass1 == 0f0 && break                        # SHORT/0 — the oracle's SIGFPE path
        npass = trunc(Int, short_v / pass1) + 1
    end
    return sumkil
end

"""
    _msbmrt!(killed, t, order, n, eff, t2kill, dlo, dhi, mflag, bark_a, bark_b, fint) -> sumkil

MSBMRT (base/msbmrt.f): "mature-stand breakup" — inflict `t2kill` TPA of EXTRA mortality on records whose
projected DBH falls in `[dlo, dhi)`, sweeping the DBH-`order` (descending) from above (mflag 1/3) or below
(mflag 2), killing a proportion `eff` of each record's surviving TPA until the target is met. Accumulates into
`killed[]` (FVS WK2). NOTE: msbmrt.f:72/93 projects DBH with `(DG/BARK)·(FINT/10)` — a different scaling from
the morts.f TPACLS pre-check (FINT/5); both are ported verbatim.
"""
@inline function _msbmrt!(killed::AbstractVector{Float32}, t::TreeList, order::AbstractVector{<:Integer},
                          n::Int, eff::Float32, t2kill::Float32, dlo::Float32, dhi::Float32, mflag::Integer,
                          bark_a, bark_b, fint::Float32)
    sumkil = 0f0
    # mflag 1/3 ⇒ from above (largest DBH first = order[1..n]); mflag 2 ⇒ from below (smallest first).
    ks = (mflag == 1 || mflag == 3) ? (1:1:n) : (n:-1:1)
    @inbounds for k in ks
        ij = order[k]
        d = t.dbh[ij]
        bark = bark_ratio(bark_a, bark_b, t.species[ij], d)
        dbhend = d + (t.diam_growth[ij] / bark) * (fint / 10f0)   # msbmrt.f:72/93 — FINT/10, not FINT/5
        (dbhend >= dlo && dbhend < dhi) || continue
        avail = t.tpa[ij] - killed[ij]
        xkill = avail * eff
        (avail - xkill < 0.00001f0) && (xkill = avail)            # take all if the remainder would be ~0
        xkill < 0f0 && (xkill = 0f0)
        (sumkil + xkill > t2kill) && (xkill = t2kill - sumkil)    # don't overshoot the target
        sumkil += xkill
        killed[ij] += xkill
        sumkil >= t2kill && break
    end
    return sumkil
end

"""
    mortality!(state, ::Southern; fint=5f0)

Compute and apply periodic mortality, reducing `trees.tpa`. Combines background
(Hamilton) and density (Pretzsch self-thinning) rates. Runs after diameter growth
(uses `trees.diam_growth` for the projected end-of-cycle QMD).
"""
function mortality!(s::StandState, v::AbstractVariant; fint::Float32 = 5f0, book_snags::Bool = true)
    p, t = s.plot, s.trees
    t.n == 0 && return _clim_mort_empty!(s, fint)   # bare stand: MORTS still reaches CLMORTS (report terms)
    pmsdil = p.pct_sdimax_mort_lo > 0f0 ? p.pct_sdimax_mort_lo : 0.55f0
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    yr = htg_period(v)                  # growth-model native period (FINT/YR in the G trajectory)
    ri_scale = mort_ri_scale(v)         # background-rate scale (NE halves it)

    # SN uses the Zeide/Reineke mean diameter for density mortality (LZEIDE):
    #   dia0 = (Σ p·d^1.605 / Σ p)^(1/1.605), and d10 the same with grown diameters.
    zeide = s.control.zeide_sdi
    dthresh = mort_dbh_threshold(s, v)  # SN: LZEIDE?DBHZEIDE:DBHSTAGE ; NE: DBHSDI
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    # Mortality-trajectory bark (morts.f `(DG/BARK)`). CR uses cr_bratio (cr/bratio.f), NOT the shared
    # bark_ratio regression — for CR the calib bark_a/bark_b are zeroed (diameter_growth.jl:343) so
    # bark_ratio(0,0,…)=0.80 floor, which inflates the self-thinning grown-QMD d10 (dg/0.80 vs dg/~0.89)
    # ⇒ lower self-thin target ⇒ ~3-8% over-kill on dense stands. Same CR-bark class as the DG/DBH fixes.
    # morts.f BRATIO(IS,D,HT(I)) — the variant's own bark (shared dispatch; was CR/BM/EC/CA-only, so SO/WS/PN/WC/
    # CI/TT/IE/AK/OP/BC/ON projected the self-thinning DQ10 with the generic linear bark).
    _mbark(sp, d, h = 0f0) = variant_bratio(s, sp, d, h)
    mort_b0 = s.coef.species[:mort_bkgd_intercept]; mort_b1 = s.coef.species[:mort_bkgd_dbh]
    # The SDI sums accumulate in FVS's SPECIES-SORTED IND1 order (morts.f:212-235: DO 20 ISPC,
    # DO 12 I3=I1,I2, I=IND1(I3)), NOT raw record order — Float32 addition is non-associative, so the
    # order is part of the bit-exact contract. Summing in raw 1:t.n order leaves a ~1-ULP residual in
    # `tt` (558.1847 vs FVS 558.1846) that accumulates through the mortality across cycles (the s5/s9
    # odd-period drift). `idx1`/`sp_count_tab` are the species-sorted index/range set by species_sort!.
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    tt = 0f0; sdq0 = 0f0; sd2sq = 0f0; sumdr0 = 0f0; sumdr10 = 0f0
    @inbounds for sp in 1:MAXSP
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        for k in i1:i2
            i = ind1[k]
            d = t.dbh[i]
            d < dthresh && continue
            pr = t.tpa[i]
            bark = _mbark(t.species[i], d, t.height[i])
            g = _mort_g(s, t.diam_growth[i], d, bark, fint, yr)   # morts.f:225 (linear FINT extrap)
            ciobds = 2f0 * d * g + g * g              # morts.f:223-224 CIOBDS=(2.0*D*G+G*G); SD2SQ+P*(D*D+CIOBDS)
            sd2sq += pr * (d * d + ciobds)            #   (d² + (2dg+g²)) — NOT Julia's left-assoc (d²+2dg)+g²
            sdq0  += pr * fpow(d, 2f0)                # morts.f:225 P*(D)**2. — REAL exponent ⇒ gfortran powf(D,2.) (≠ D·D on ~0.07% of inputs), then ·P
            sumdr0  += pr * fpow(d, 1.605f0)          # Zeide D**1.605 (morts.f) → FFI companion (gfortran powf)
            sumdr10 += pr * fpow(d + g, 1.605f0)
            tt += pr
        end
    end
    n = t.n
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    # morts.f `IF(T.LT.1.0) GO TO 45` (every variant): a (near-)empty stand skips the base mortality and the TPAMRT
    # update but still reaches label 45 on — CLMORTS (the Climate-FVS report terms), FIXMORT, the DM combine.
    tt < 1f0 && @goto morts45
    # Reset the persisted self-thinning line when the stand TPA changed materially
    # since last cycle — i.e. after a thin or ingrowth (morts.f:160, |t−TPAMRT|>1).
    # For a closed stand t≈TPAMRT so the line persists (snt01 unaffected); after a
    # from-below thin it is recomputed for the new (large-tree) QMD.
    if s.density.tpa_mort > 0f0 && abs(tt - s.density.tpa_mort) > 1f0
        s.density.mort_slope = 0f0; s.density.mort_intercept = 0f0
    end
    # DQ0/DQ10/DR0/DR10 divide by the TRUE stand TPA (morts.f:249-258); the `IF(T.GT.35000.) T=35000.` clamp comes only
    # AFTER the DIA0<0.3 reset (morts.f:328) and feeds the SDI-target logic. MEASURED live FVSls_new FIA 176140322010661
    # (35,894 TPA seedlings): D10 0.5651 (true T) vs 0.5693 (clamped) ⇒ TN10 29334.9 vs 28988.3 ⇒ −346 TPA at cycle 1.
    dia0 = zeide ? fpow(sumdr0  / tt, 1f0 / 1.605f0) : sqrt(sdq0  / tt)   # (Σ..)**(1/1.605) → FFI (gfortran)
    d10  = zeide ? fpow(sumdr10 / tt, 1f0 / 1.605f0) : sqrt(sd2sq / tt)
    dia0 < 0.3f0 && (d10 = 0.3f0 + d10 - dia0; dia0 = 0.3f0)
    tt > 35000f0 && (tt = 35000f0)

    sdimax0 = stand_sdimax(s)                             # SDICAL XMAX before CLMAXDEN (BAMAX is set from this)
    sdimax = clim_sdical_xmax(s, sdimax0, fint)   # morts.f SDICAL (+ sdical.f:216 CLMAXDEN under CLIMATE)
    # preallocated VARMRT work buffers (sliced to the live count; no per-cycle allocation in the hot path)
    efftr  = @view s.scratch.mort_efftr[1:n]
    temwk2 = @view s.scratch.mort_temwk2[1:n]

    # Background (Hamilton) mortality total — used when density mortality is off; it
    # depends only on the start-of-cycle TPA, so it is computed once.
    # MORTMULT (MULTS kind 4): per-species multiplier on the BACKGROUND rate only
    # (morts.f:520-525: X=XMORT in [D1,D2], X=1 when the density rate is in effect).
    cur_year = current_cycle_year(s)   # IY schedule (TIMEINT/CYCLEAT-aware)
    bg_tokill = 0f0
    @inbounds for i in 1:n
        pr = t.tpa[i]; pr <= 0f0 && continue
        sp = t.species[i]
        # morts.f background-mortality rate: EXP(B0+B1·D) and (1-RI)**FINT are gfortran transcendentals — route
        # via the FFI companion (doctrine #8), not native openlibm, so bg_tokill matches FVS bit-for-bit.
        ri = ri_scale / (1f0 + fexp(mort_b0[sp] + mort_b1[sp] * t.dbh[i]))   # NE halves the rate (morts.f:504)
        # ws/morts.f:560-563, ca/morts.f:486-489: the redwood / giant-sequoia RI is floored at 0.0001 BEFORE the 0.5
        # halving (RI=1/(1+EXP(B0+B1·D)); IF(RI.LT.0.0001) RI=0.0001; RI=0.5·RI). ri_scale is a power of two, so
        # ri_scale/x == ri_scale·(1/x) bitwise and the floor can be applied on the unscaled rate here.
        mort_ri_floor_sp(v, Int(sp)) && (ri / ri_scale < 0.0001f0) && (ri = ri_scale * 0.0001f0)
        ri > 1f0 && (ri = 1f0)
        xmort = active_mort_mult(s.control, sp, cur_year, t.dbh[i])  # 1 outside the DBH window
        bg_tokill += min(pr * (1f0 - fpow(1f0 - ri, fint)) * xmort, pr)
    end

    msb_d10 = d10   # the converged self-thinning QMD the MSB block reads as FVS's D10 (morts.f:618)
    if sdimax < 5f0
        _varmrt!(killed, efftr, temwk2, s, v, t, n, bg_tokill)
    else
        # MORTS QMD-convergence iteration (morts.f:184-481): solve tn10 for the
        # assumed end-of-cycle QMD d10, distribute the excess (t − tn10) by VARMRT,
        # recompute the post-mortality QMD d10n, and re-iterate with d10=d10n until it
        # converges (|d10−d10n|≤0.1) or the QMD would fall below dia0. The self-
        # thinning line is solved once (persisted in s.density) and reused each pass.
        const_v = sdimax / PRETZSCH_SDIK
        d10cur = d10
        @inbounds for ipass in 1:10
            tn10 = _pretzsch_tn10(s.density, tt, dia0, d10cur, const_v, pmsdil, pmsdiu)
            tn10 = clamp(tn10, 0f0, tt); tn10 < 0.1f0 && (tn10 = 0f0)
            rn = 1f0 - fpow(1f0 - (tt - tn10) / tt, 1f0 / fint)          # morts.f:468 **(1./FINT) → gfortran powf
            tem_v2 = min(const_v * fpow(d10cur, SDI_EXP), 35000f0) * pmsdil   # morts.f:514 D10**(-1.605)
            density_on = !(tt <= tem_v2 || rn <= 0f0)
            tokill = density_on ? max(tt - tn10, 0f0) : bg_tokill
            _varmrt!(killed, efftr, temwk2, s, v, t, n, tokill)
            # NO early exit when the density rate is off: morts.f runs the IPASS QMD-convergence test after EVERY
            # pass, background or density. A background pass (RN=0 ⇒ TN10=T) still recomputes D10N and, when
            # |D10-D10N|>0.1, re-enters the loop with D10=D10N — a larger D10 can switch the density rate on in the
            # next pass (live FVSls_new, LS 18406903010661 cycle 2: 10-pass bg/density limit cycle, final state = pass 10).
            # recompute the post-mortality QMD (d10n) from the surviving TPA
            ttn = 0f0; sdr = 0f0
            for i in 1:n
                d = t.dbh[i]; d < dthresh && continue
                pr = t.tpa[i] - killed[i]; pr <= 0f0 && continue
                bark = _mbark(t.species[i], d, t.height[i])
                # morts.f:583 — the post-mortality QMD recompute uses the SAME linear
                # FINT-extrapolated 5-yr G as the entry d10 (line 223). Using the raw
                # sqrt fint-year growth here instead understates d10n on a 10-yr cycle
                # (d10n drops below d10), forcing a spurious extra QMD iteration that FVS
                # does not do (verified vs an instrumented morts.f: FVS cycle-1 = ONE pass,
                # tn10=516.50). Identical to the old form at fint=5 (both = dg/bark), so
                # snt01 and every 5-yr scenario stay bit-exact.
                g = _mort_g(s, t.diam_growth[i], d, bark, fint, yr)
                if zeide
                    sdr += pr * fpow(d + g, 1.605f0)                    # morts.f:588 (D+G)**(1.605)
                else
                    sdr += pr * (d * d + (2f0 * d * g + g * g))        # morts.f:585-586 D*D+CIOBDS
                end
                ttn += pr
            end
            d10n = ttn <= 0f0 ? 0f0 : (zeide ? fpow(sdr / ttn, 1f0 / 1.605f0) : sqrt(sdr / ttn))   # morts.f:590/593
            # morts.f:599 `IF(IPASS .EQ. 10) GO TO 35` precedes the convergence test: the 10th pass keeps its INPUT D10
            ipass == 10 && break
            (abs(d10cur - d10n) <= 0.1f0 || d10n <= dia0) && break
            d10cur = d10n
        end
        msb_d10 = d10cur                # FVS keeps D10 = the converged input (not the survivor D10N)
    end

    # MORTMSB alternate "mature-stand breakup" mortality (morts.f:374-375 + 618-681 + msbmrt.f). Inert unless
    # the MORTMSB keyword set a non-zero self-thinning slope (msb_slope). It concentrates EXTRA kills in a DBH
    # range to break up overmature stands; FVS then forces a self-thinning-line recalibration next cycle
    # (IPATH=0) — here that happens naturally because the MSB kills lower s.density.tpa_mort (locked below), so
    # next cycle's |T−TPAMRT|>1 reset test fires. Skipped when sdimax<5 (whole-stand-kill case, morts.f:343-345).
    if s.control.msb_slope != 0f0 && sdimax >= 5f0
        # TN = post-mortality survivor total over the threshold-filtered trees (morts.f:567-585). D10 is the
        # CONVERGED self-thinning QMD (msb_d10 = FVS's loop variable D10), NOT a fresh survivor-QMD recompute —
        # with a steep SLPMSB the TMMSB curve is ~|SLPMSB|× sensitive to D10, so the ≤0.1 convergence gap matters.
        msb_tn = 0f0
        @inbounds for i in 1:n
            d = t.dbh[i]; d < dthresh && continue
            pr = t.tpa[i] - killed[i]; pr <= 0f0 && continue
            msb_tn += pr
        end
        if msb_d10 > s.control.msb_qmd && msb_tn > 0f0
            qmd = s.control.msb_qmd; slp = s.control.msb_slope
            const_v = sdimax / PRETZSCH_SDIK
            cepmsb = flog(const_v * fpow(qmd, -1.605f0)) - slp * flog(qmd)   # morts.f:371 ALOG(CONST*(QMDMSB**(-1.605)))-SLPMSB*ALOG(QMDMSB)
            tmmsb  = fexp(cepmsb + slp * flog(msb_d10))                 # morts.f:622 EXP(CEPMSB+SLPMSB*ALOG(D10))
            tmore  = max(msb_tn - tmmsb * pmsdiu, 0f0)                  # morts.f:623-625 (T85MSB = TMMSB·PMSDIU)
            dlo = s.control.msb_dlo; dhi = s.control.msb_dhi
            # TPA available in the kill DBH range — DBH projected with FINT/YR, the VARIANT-NATIVE period:
            # SN morts.f:645 = FINT/5, NE/CS morts.f:639 = FINT/10 (YR = htg_period). The old hardcoded FINT/5
            # was right for SN but over-projected DBH 2× for NE/CS ⇒ wrong tpacls ⇒ wrong MSB cancel/efficiency
            # (latent for SN, real for NE mortmsb). `_msbmrt!` separately keeps FINT/10 (base msbmrt.f:72, all variants).
            # sn/morts.f:647 TPACLS=TPACLS+PROB(I)-WK2(I): (TPACLS+PROB)-WK2 left to right in REAL*4. Inline, not a
            # closure-taking helper: a lambda capturing `t`/`_mbark` boxes them and makes all of mortality! allocate.
            tpacls = 0f0
            @inbounds for i in 1:n
                d = t.dbh[i]
                bark = _mbark(t.species[i], d, t.height[i])
                dbhend = d + (t.diam_growth[i] / bark) * Float32(fint / yr)
                (dbhend >= dlo && dbhend < dhi) && (tpacls = (tpacls + t.tpa[i]) - killed[i])
            end
            if tmore > tpacls
                @warn "MORTMSB: additional mortality target ($(round(tmore; digits=1)) TPA) exceeds the TPA in " *
                      "the DBH class ($(round(tpacls; digits=1))); alternate mortality cancelled this cycle."
            elseif tpacls > 0f0
                mflag = Int(s.control.msb_flag)
                # MFLMSB=3 ⇒ exact efficiency; else use EFFMSB but bump it if too low to reach the target (morts.f:663-677).
                temeff = mflag == 3 ? tmore / tpacls :
                         (tpacls * s.control.msb_eff < tmore ? tmore / tpacls : s.control.msb_eff)
                order = sortperm(view(t.dbh, 1:n); rev = true)         # IND: diameter-sorted, largest first
                _msbmrt!(killed, t, order, n, temeff, tmore, dlo, dhi, mflag, bark_a, bark_b, fint)
            end
        end
    end

    # Size-cap mortality (SIZCAP, morts.f:691-694): a tree whose grown DBH reaches the
    # per-species cap SIZCAP[1] (set by TREESZCP) gets a kill FLOOR of P·SIZCAP[2]·FINT/5
    # (≤ P), unless the no-mortality flag SIZCAP[3] truncates to 1. Applied after VARMRT,
    # before BAMAX. No-op unless TREESZCP set a cap (default SIZCAP[*,1]=999).
    let sc = s.control.sp_size_cap
        @inbounds for i in 1:n
            sp = t.species[i]
            (sc[sp, 1] >= 999f0 || trunc(Int, sc[sp, 3]) == 1) && continue
            d = t.dbh[i]
            # G is the OUTSIDE-bark, LINEARLY FINT-extrapolated 5-yr increment
            # (sn/morts.f:692 — `(DG/BARK)·(FINT/5)`), same trajectory as the SDI
            # self-thinning calc above. NOT the raw sqrt fint-year diam_growth.
            g = _mort_g(s, t.diam_growth[i], d, _mbark(sp, d, t.height[i]), fint, yr)
            if (d + g) >= sc[sp, 1]
                kc = min(t.tpa[i] * sc[sp, 2] * fint / yr, t.tpa[i])
                killed[i] < kc && (killed[i] = kc)
            end
        end
    end

    # BAMAX enforcement (morts.f:555-615): if the residual basal area exceeds the
    # stand maximum BAMAX = SDImax·0.5454154·PMSDIU, scale up every record's kill by
    # adjfac=(BA−BAMAX)/BAdead and re-test, iterating until BA ≤ BAMAX (max 100). This
    # caps the stand at its self-thinning BA — without it dense stands grow unbounded.
    bamax = s.control.lbamax ? s.control.ba_max : sdimax0 * 0.5454154f0 * pmsdiu   # LBAMAX keeps the user BAMAX (sdical.f:203); else sdical.f:204 BAMAX = XMAX·0.5454154·PMSDIU is set BEFORE :216 CLMAXDEN adjusts XMAX ⇒ pre-climate XMAX
    if bamax > 0f0
        @inbounds for _ in 1:100
            banew = 0f0; badead = 0f0
            for i in 1:n
                d = t.dbh[i]
                bark = _mbark(t.species[i], d, t.height[i])
                g = _mort_g(s, t.diam_growth[i], d, bark, fint, yr)   # morts.f:721 `(DG/BARK)·(FINT/YR)` (linear)
                de2 = 0.0054542f0 * fpow(d + g, 2f0)                     # morts.f:717-718 (0.0054542*(D+G)**2.) — powf
                banew  += de2 * (t.tpa[i] - killed[i])
                badead += de2 * killed[i]
            end
            ((banew - bamax) > 1f0 && badead > 0f0) || break
            adjfac = (banew - bamax) / badead
            for i in 1:n
                killed[i] = min(t.tpa[i], killed[i] * (1f0 + adjfac))
            end
        end
    end

    # TPAMRT (morts.f:772): the surviving over-threshold TPA used for next cycle's self-thinning
    # line-reset test — locked HERE, from the BA-check survivors, BEFORE FIXMORT overrides the
    # kill (the forced FIXMORT mortality must NOT move the self-thinning line).
    # TPAMRT = TNEW = Σ(PROB−WK2) over ALL trees, NO DBHSTAGE/DBHZEIDE guard (morts.f:706-712,772). The
    # reset test (morts.f:245) deliberately compares the THRESHOLD-FILTERED T (the dthresh-guarded `tt` above,
    # morts.f:233) against this UNFILTERED TPAMRT — so a stand carrying sub-threshold stems resets the
    # self-thinning line every cycle. (Was dthresh-filtered — a GAP; no-op for snt01 which has no sub-threshold
    # trees.) CAVEAT: relies on killed[i] matching FVS WK2 for sub-threshold trees — verify on a regen scenario.
    surv = 0f0
    @inbounds for i in 1:n
        surv += t.tpa[i] - killed[i]
    end
    s.density.tpa_mort = surv

    @label morts45
    # Climate-FVS mortality (morts.f:777 CALL CLMORTS, AFTER TPAMRT is locked, BEFORE FIXMORT): the
    # viability FYRMORT + transfer-distance DMORT path MAX-combined into killed[] (clmorts.f:258-259
    # WK2=PROB·max(FYRMORT,DMORT)). THISYR = IY(ICYC)+FINT/2 (clmorts.f:78). Shared across every variant
    # routing through this driver (BM/CR/…); inert unless a CLIMATE keyword built s.climate AND the variant
    # defines climate_plant_symbols (empty ⇒ ns=0 ⇒ no-op). IE has its own mortality! that wires this itself.
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)

    # FIXMORT (morts.f:781): forced-mortality override, applied AFTER the BA-check and TPAMRT.
    apply_fixmort!(s, killed, n, fint)

    # CR dwarf mistletoe mortality (mismrt.f): per-tree DM kill MAX-combined into killed[] (WK2=max(WK2,DM)),
    # using the post-spread DMR set by cr_mistoe! this cycle. No-op for other variants / uninfected trees.
    s.variant isa CentralRockies && cr_dm_mortality_combine!(killed, s, fint, n)
    _ie_mis_variant(s.variant) && ie_dm_mortality_combine!(killed, s, fint, n)   # western MISTOE mortality (mismrt.f) — shared N-Rockies model

    # FFE: trees killed by ordinary mortality become standing snags (FMSDIT). When a fire also
    # burns this cycle the caller suppresses this (book_snags=false) and books the regular snags
    # itself from only the EXCESS MORTS (WK2−FIRKIL, fmkill.f:135) so fire+regular snags don't
    # double-count — see grow_cycle!.
    book_snags && book_mortality_snags!(s, killed, n, fint)

    @inbounds for i in 1:n
        t.tpa[i] = max(0f0, t.tpa[i] - killed[i])
    end
    return s
end

"""
    book_mortality_snags!(s, basis, n)

FFE FMSDIT: turn `basis[i]` TPA of ordinary-mortality deaths (per live record) into standing
snags + crown CWD + dead coarse roots. No-op unless FFE is active. Used by `mortality!` (basis =
the full MORTS kill) and, on a fire cycle, by `grow_cycle!` (basis = the MORTS kill in EXCESS of
the fire kill, so the two snag sources don't overlap — FVS WK2=MAX(MORTS,fire), snags split as
fire=FIRKIL + regular=WK2−FIRKIL).
"""
# Standing-snag MERCH cubic (MCF = FMSVOL→CFVOL VOL2HT, LMERCH=F) for an ARBITRARY (dbh, ht) — needed to book a
# binned snag record's bole on its class-MEAN dbh/ht (fmsadd merges, then FMSVOL on DBHS/HTDEAD). VARIANT-AWARE
# (R9 Clark v4+v7 for NE/LS, R8 Clark v4+v7 + Region-8 rule for SN/CS) — MUST match the per-variant path in
# ffe_seed_input_snags! (snag.jl:476-492), because book_mortality_snags! is shared across variants (simulate.jl:331).
@inline function _snag_merch_cuft_on(s::StandState, sp::Int, d::Float32, h::Float32)::Float32
    c = s.control; coef = s.coef
    if c.fia_nvb                  # FIAVBC: NSVB NATCRS — the eastern MCF, the western MAX(X,TCF) (fmsvol.f:146-153)
        _ffe_west_vol(s.variant) && return ffe_west_snag_bole(s, sp, d, h)
        return fiavbc_fmsvol(s, sp, d, h)[2]
    end
    if _r9_east(s.variant)        # CS/LS/NE: NATCRS = R9 Clark merch cubic (CS was on SN's R8 path below ⇒ 0)
        return r9_natcrs_cuft(s, sp, d, h)[2]
    elseif s.variant isa Klamath
        # NC vol_eq are EMPTY (NVEL WO2W/DVE) ⇒ _R8CLARK_VOL returns 0 ⇒ snag bole collapses to the cone
        # floor ⇒ the >3" down-wood pool shrinks. Use NC's total cubic (FMSVOL TCF), matching compute_volumes_nc!.
        return nc_snag_bole_cuft(s, sp, d, h)
    elseif s.variant isa OregonCoast
        # OC vol_eq are BLM Behre 'B…' codes ⇒ _R8CLARK_VOL returns 0 ⇒ the snag bole was 0 ⇒ the fall fell back
        # to the full Jenkins ABOVEGROUND ⇒ ~2-3× too much large down-wood (over-heated the fuel model → cool fire).
        # oc/fmsvol.f LMERCH=.FALSE. ⇒ BLM TOTAL cubic, matching compute_volumes_oc!.
        return oc_tree_cuft(sp, d, h; ifor = Int(s.plot.forest_idx), frmcls = s.control.sp_form_class[sp])
    elseif s.variant isa Olympic
        return op_tree_cuft(sp, d, h; ifor = Int(s.plot.forest_idx), frmcls = s.control.sp_form_class[sp])   # OP BLM total cubic (op/fmsvol.f LMERCH=F)
    elseif s.variant isa BlueMountains
        # BM vol_eq are NVEL FW2/616BEHW ⇒ _R8CLARK_VOL returns 0 ⇒ the snag bole collapsed to the cone floor
        # (~40× under). fmsvol.f non-eastern: VOL2HT=MAX(X,TCF) on the BM total cubic.
        return bm_snag_bole_cuft(s, sp, d, h)
    elseif _ffe_west_vol(s.variant)
        # {v}/fmsvol.f non-eastern (IE/KT/CI/TT/UT/EM/CR): VOL2HT = MAX(X,TCF), TCF = the variant's NATCRS total cubic
        # with no top-kill. Their vol_eq are NVEL FW2/MATW/DVE/Behre codes ⇒ the R8-Clark path below returns 0 ⇒
        # the mortality snag bole collapsed to the cone floor (IE no-fire Standing_Dead flat ~1.6 vs live 12.8).
        return ffe_west_snag_bole(s, sp, d, h)
    else
        prod, stump, mtopp = d >= c.sp_scf_dbhmin[sp] ?
            ("01", c.sp_scf_stump[sp], c.sp_scf_topd[sp]) : ("02", c.sp_stump_ht[sp], c.sp_top_diam[sp])
        vv, ht1prd, _ = _R8CLARK_VOL(s.species.vol_eq[sp], d, h, mtopp, c.sp_top_diam[sp], stump, prod)
        mcuft = d >= c.sp_dbh_min[sp] ? vv[4] + vv[7] : 0f0
        (d >= c.sp_dbh_min[sp] && prod == "01" && ht1prd < 10f0) && (mcuft = vv[7])
        return mcuft
    end
end

# DBHCL = 2-inch dbh class (fmsadd.f:273-277), 19 for dbh≥36.
@inline _snag_dbhcl(d::Float32)::Int = d >= 36f0 ? 19 : trunc(Int, d / 2f0 + 1f0)

function book_mortality_snags!(s::StandState, basis::AbstractVector{Float32}, n::Int, fint::Real = 5f0;
                               firkil::Union{Nothing,AbstractVector{Float32}} = nothing)
    # ORGANON variants (OC/OP) port growth+vol only — no SN snag/biomass coeffs (:v2t/:dkr_cls); skip FFE
    # snag-booking when they are absent (FFE for those variants is a separate unported extension).
    (s.fire === nothing || !s.fire.active || !haskey(s.coef.species, :v2t)) && return s
    t = s.trees; coef = s.coef; yr = current_cycle_year(s)
    # FVS dates ordinary-mortality snags at YRDEAD = IY(ICYC+1)−1 = cycle-END−1 (fmkill.f:140), used for the
    # hard→soft DKTIME classification. jl's `year` (the fall-clock) stays cycle-START (tuned to the bit-exact
    # StandDead falldown); `yrdead` carries the true death year for snag_summary's split only.
    yrdead = yr + Int(fint) - 1
    v2t = coef_col(coef, :v2t); dkr = coef_col(coef, :dkr_cls)
    # FVS SNAG-RECORD BINNING (fmsadd.f, identical in all 24 builds): the standing-snag RECORD holds the DENSITY-WEIGHTED-
    # MEAN dbh/ht of its (sp, DBHCL, HTCL) class within THIS FMSADD call (fmsadd.f:133-153 never merges into prior-cycle
    # records), the bole (FMSVOL) and fall on that class mean; only the CROWN (FMSCRO, fmsadd.f:306) and ROOT (FMCBIO,
    # :312) are per individual. The mortality snags go through the one FMSADD port, fmsadd_bin! (ITYP=4) — species-major
    # record slots with emptied-record reuse (the R6 FMR6HTLS draws are handed out per record, and every variant's
    # FMDOUT/CWD sums run in that record order) and the zero-initialized density-weighted DBHS/HTDEAD means (fmsadd.f:
    # 233-237, 334-340: even a class's first tree is averaged, (0·0+HT·SNGNEW)/SNGNEW). carbon_snt cyc3 StandDead
    # (43 records live vs 109 per-tree); FVSie_g16 11855985010690 2016 species-major 7,8,9 records.
    items = Tuple{Int,Float32,Float32,Float32,Float32,Float32,Float32}[]
    @inbounds for i in 1:n
        (basis[i] > 0f0 && t.dbh[i] > 0f0) || continue
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]; den = basis[i]
        # CROWN (CWD2B) + ROOT are scheduled PER INDIVIDUAL TREE (fmsadd.f:306/312). FVS fmscro.f:144-147 dead-tree
        # crown = CROWNW + YRSCYC·OLDCRW·X, but the OLDCRW crown-lift term is GATED by `IF (ICALL .NE. 4)`; ordinary
        # mortality reaches FMSCRO with ITYP=4 (fmkill.f:143) ⇒ CROWNW ONLY. (Verified vs live: adding it overshoots.)
        xv = _ffe_crownw(s, i, sp, d, h, Int(round(t.crown_pct[i])))
        # fmsadd.f:300-306: the crown goes in with UNFIRE = SNGNEW − FIRKIL, and FMKILL(2) zeroes FIRKIL only AFTER
        # FMSADD — so in a fire cycle SNGNEW (= WK2 − FIRKIL, fmkill.f:119-123) loses the fire kill a second time.
        unfire = firkil === nothing ? den : (den > firkil[i] ? den - firkil[i] : 0f0)
        fmscro!(s, sp, d, xv, unfire, clamp(ffe_dkr_cls(s, sp), 1, 4); icall = 4)   # DKRCLS(SP), FUELPOOL-overridable (fmscro.f:73)   # FMKILL → FMSADD(…,4) mortality reconciliation
        _, _, rbio = jenkins_biomass(coef, sp, d)
        s.fire.bioroot += rbio * den
        push!(items, (sp, d, h, h, h, den, -1f0))
    end
    return fmsadd_bin!(s, items, yr; yrdead = yrdead, ityp = 4, bolefn = _r6_snag_bolefn(s))
end
