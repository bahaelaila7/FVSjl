# =============================================================================
# bark_and_bounds.jl — bark ratio (BRATIO) and diameter-growth bounds (DGBND)
#
# Ported from: sn/bratio.f, sn/dgbnd.f.
#
# `bark_ratio` converts outside-bark DBH to the inside-bark ratio used by the
# growth model (per-species linear, clamped [0.80, 0.99]). `dg_bound` clamps a
# predicted diameter increment by the species' large-tree taper and size cap.
# (The IFOR=20 Fort Bragg special-case bark equations are noted for later.)
# =============================================================================

# Bark + DG-bound coefficients now live in data/southern/species_coefficients.csv
# (columns bark_intercept/bark_slope, dg_bound_dbh_lo/dg_bound_dbh_hi). The kernels
# below take the loaded per-species columns so they stay pure and allocation-free.

"""
    bark_ratio(bark_a, bark_b, sp, d) -> Float32

Inside-bark / outside-bark DBH ratio for species `sp` at DBH `d` (bratio.f), where
`bark_a`/`bark_b` are the `:bark_intercept`/`:bark_slope` per-species columns.
"""
@inline function bark_ratio(bark_a, bark_b, sp::Integer, d::Real)::Float32
    df = Float32(d)
    # A zero intercept is the constant-ratio encoding (NE/CS/LS bratio.f: BRATIO = BKRAT(IS)) — return the slope
    # itself: (0 + b·d)/d is NOT b in Float32 (1 ULP off on some d; MEASURED live FVScs 66519757010661 RC 2.2":
    # REGENT DGSM 0.69037056 live vs 0.69037032 with bark 0.9499999). SN's (B0+B1·D)/D has no zero B0.
    ratio = df > 0f0 ? (bark_a[sp] == 0 ? Float32(bark_b[sp]) : (bark_a[sp] + bark_b[sp] * df) / df) : 0.99f0
    ratio > 0.99f0 && (ratio = 0.99f0)
    ratio < 0.80f0 && (ratio = 0.80f0)
    return ratio
end

"""
    variant_bratio(s, sp, d, h=0) -> Float32

The variant's own BRATIO (each <v>/bratio.f), ONE dispatch for every site that converts inside⇄outside bark DG.
DGDRIV's DDS→DG conversion (dgdriv.f DIB=DBH·BRATIO) and UPDATE's DBH+=DG/BRATIO (update.f:115) must use the SAME
bark, or the round trip mis-grows DBH. They had drifted into two hand-kept lists: UPDATE lacked SO/CA/CI/NC-RW/BC/
ON/WS and DGDRIV lacked WS/IE/OP, so those variants fell to the generic linear form, which floors at 0.80 when
the variant keeps its bark coefficients elsewhere (SO WRD fixture: DF DBH +0.18" in one cycle ⇒ DQ10 high ⇒
self-thinning over-kill, TPA −22).
"""
function variant_bratio(s::StandState, sp::Integer, d::Float32, h::Float32 = 0f0)::Float32
    v = s.variant; sd = s.coef.species; isp = Int(sp)
    v isa CentralRockies     && return cr_bratio(sd, isp, d, Int(s.plot.model_type))
    v isa Teton              && return tt_bratio(isp, d)
    v isa BritishColumbia    && return bc_bratio(isp)
    v isa BlueMountains      && return bm_bratio(sd, isp, d)
    v isa CentralIdaho       && return ci_bratio(sd, isp, d)
    (v isa WestCascades || v isa PacificNorthwest || v isa EastCascades || v isa CentralCalifornia) &&
        return wc_bratio(sd, isp, d)
    v isa SouthCentralOregon && return so_bratio(sd, isp, d)
    v isa WestSierra         && return ws_bratio(sd, isp, d)
    v isa Ontario            && return on_bratio(isp, d, h)
    v isa Olympic            && return op_bratio(isp, d)
    v isa OregonCoast        && return oc_bratio(isp, d)      # oc/bratio.f (JBARK 3-type, clamp [0.80,0.99])
    v isa InlandEmpire       && return ie_bratio(isp, d)
    v isa EasternMontana     && return em_bratio(isp, d)
    v isa Utah               && return ut_bratio(sd, isp, d)
    v isa SoutheastAlaska    && return ak_bratio(isp, d)
    v isa Kootenai           && return KT_BKRAT[isp]          # kt/bratio.f: BRATIO = BKRAT(IS) exactly ((0+b·d)/d is 1 ULP off)
    # nc/bratio.f for EVERY NC species: (D−(a+b·D))/D or (a+b·D)/D or a·D**b/D — the linear (bark_a+bark_b·D)/D cache
    # re-associates the eqtype-1 form and is 1 ULP off (MEASURED FVSnc_g16 7690091010901 DF 37.8" inventory DG
    # (DBH−PDBH)·BRATIO 0.9142477 live / 0.9142476 jl ⇒ RESLOG/OLDRN ⇒ the cycle-1 tripled DG 40 ULP).
    v isa Klamath            && return nc_bratio(sd[:bark1][isp], sd[:bark2][isp], Int(sd[:bark_imap][isp]), d)
    return bark_ratio(s.calib.bark_a, s.calib.bark_b, isp, d)
end

# Convenience: pull the bark columns straight from a coefficient container.
@inline bark_ratio(c::SpeciesCoefficients, sp::Integer, d::Real) =
    bark_ratio(c.species[:bark_intercept], c.species[:bark_slope], sp, d)

"""
    dg_bound(dlo_v, dhi_v, sp, dbh, ddg, sizcap) -> Float32

Bound a predicted diameter increment `ddg` by the species large-tree taper
(`dlo_v`/`dhi_v` = `:dg_bound_dbh_lo`/`:dg_bound_dbh_hi` columns) and the size cap
(`sizcap` = MAXSP×4 SIZCAP matrix). dgbnd.f.
"""
@inline function dg_bound(dlo_v, dhi_v, sp::Integer, dbh::Real, ddg_in::Real, sizcap::AbstractMatrix)::Float32
    ddg = Float32(ddg_in); d = Float32(dbh)
    if dlo_v !== nothing                          # SN DGBND: the dlo/dhi DBH-range adjustment (NE has none)
        dlo = dlo_v[sp]; dhi = dhi_v[sp]
        if d <= dlo
            # no adjustment
        elseif d > dhi
            ddg = 0.048f0
        else
            ddg = ddg * (1f0 + 0.90f0 * ((d - dlo) / (dlo - dhi)))
            ddg < 0.048f0 && (ddg = 0.048f0)
        end
    end
    if (d + ddg) > sizcap[sp, 1] && sizcap[sp, 3] < 1.5f0   # both variants: the SIZCAP cap (ne/dgbnd.f)
        ddg = sizcap[sp, 1] - d
        ddg < 0.01f0 && (ddg = 0.01f0)
    end
    return ddg
end

"""
    _dgbnd(dlo_v, dhi_v, sp, dbh, dg, sizcap, wcbnd, wsbnd, onbnd) -> Float32

`CALL DGBND(ISPC,DBH(I),DG(I))` (dgdriv.f) on the YR-year increment, with the variant's own dgbnd.f:
wcbnd: wc/dgbnd.f (WC/PN) — DGMAX envelope + DG≥0 floor, then the SIZCAP cap;
wsbnd: ws/dgbnd.f — the per-species DGAMAX·DBH^DGBMAX·EXP(DGCMAX·DBH) envelope (DBH≥3), then SIZCAP;
onbnd: canada/on/dgbnd.f — 6·exp(−0.03·DBH) ceiling and a 0 floor, NO SIZCAP term (TREESZCP reaches ON only through morts.f/htgf.f).
"""
@inline _dgbnd(dlo_v, dhi_v, sp::Integer, dbh::Real, dg::Real, sizcap::AbstractMatrix, wcbnd::Bool = false,
               wsbnd::Bool = false, onbnd::Bool = false)::Float32 =
    onbnd ? _on_dgbnd(Float32(dbh), Float32(dg)) :
    wcbnd ? wc_dgbnd(Int(sp), Float32(dbh), Float32(dg), sizcap[sp, 1], sizcap[sp, 3]) :
    wsbnd ? ws_dgbnd(Int(sp), Float32(dbh), Float32(dg), sizcap[sp, 1], sizcap[sp, 3]) :
            dg_bound(dlo_v, dhi_v, sp, dbh, dg, sizcap)

"""
    gradd_dg_scale!(s, fint)

gradd.f:79-90: `IF (ITRN.GT.0 .AND. FINT.NE.YR)` rescale every record's DG from the YR-year basis to FINT years:
`DDS=(DG*(2.0*BARK*D+DG))*SCALE; DG=SQRT((D*BARK)**2+DDS)-BARK*D`, `BARK=BRATIO(IS,D,HT)` (pre-UPDATE HT), `DG≤0 ⇒ 0`.
One rule for every variant: DGDRIV, HTGF, REGENT, MORTS and TRIPLE all read DG on the YR-year basis; this runs after GRINCR and before
MISTOE/UPDATE. (SN, NC, LS, NE and CS used to scale early and undo it, 1-2 ULP off with cycles other than YR years, 2026-12-25.)
"""
function gradd_dg_scale!(s::StandState, fint::Float32)
    yr = htg_period(s.variant)
    t = s.trees
    (t.n > 0 && fint != yr) || return s
    scale = fint / yr
    # OC grows DBH inline in the ORGANON hook: BARK=BRATIO(IS,D,HT) is taken at the pre-UPDATE D (the stashed start-of-cycle DBH, REGENT's
    # direct small-tree DBH included — see organon_apply_growth!), not the grown t.dbh.
    pre = s.variant isa OregonCoast && length(s.calib.oc_dbh0) == t.n
    @inbounds for i in 1:t.n
        d = pre ? s.calib.oc_dbh0[i] : t.dbh[i]
        bark = variant_bratio(s, t.species[i], d, t.height[i])
        dg = t.diam_growth[i]
        if dg > 0f0
            dds = (dg * (2f0 * bark * d + dg)) * scale
            db = d * bark
            t.diam_growth[i] = sqrt(db * db + dds) - bark * d
        else
            t.diam_growth[i] = 0f0
        end
    end
    return s
end
