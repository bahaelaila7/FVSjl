# =============================================================================
# crown_ratio.jl (northeast) — NE per-cycle crown-ratio update (ne/crown.f)
#
# NE uses the TWIGS crown model (GTR NC-125), NOT SN's Weibull-percentile model:
#
#   CRNEW = 10·( BCR1/(1 + BCR2·BA) + BCR3·(1 − exp(BCR4·D)) )            (crown.f:179)
#
# where BA is the stand basal area per acre and D the tree DBH. BCR1..BCR4 are per
# species (data/northeast/species_coefficients.csv crown_bcr1..4). The change-limit
# (±1%/yr), CRNMLT DBH-window multiplier, crown-length cap, top-kill reduction, and
# the 1/10/95 bounds are the SAME structure as SN's CROWN.
# =============================================================================

# CS shares NE's TWIGS crown model (cs/crown.f ≡ ne/crown.f modulo the BCR4 sign, which CS
# data folds in as a negated `crown_bcr4` so the same `exp(bcr4·d)` kernel reproduces CS's
# `exp(-BCR4·d)`). One method serves both eastern variants.
function crown_ratio_update!(s::StandState, ::Union{Northeast,CentralStates,LakeStates}; kwargs...)
    return _twigs_crown_update!(s; kwargs...)
end

# The shared TWIGS NC-125 crown kernel (ne/cs/ls/canada-on crown.f). Variant-agnostic — it reads
# BCR1..4 from the per-species coefficient dict, so it serves ON (canada/on/crown.f) verbatim too.
# ON's crown.f is the same model; the Ontario method (variants/ontario/crown.jl) dispatches here.
function _twigs_crown_update!(s::StandState; fint::Float32 = 10f0,
                             crown_sdi::Float32 = -1f0, relden_override::Float32 = -1f0,
                             ba_override::Float32 = -1f0, lstart::Bool = false)
    t = s.trees; sd = s.coef.species; n = t.n
    n == 0 && return s
    # crown.f COMMON BA = the RAW per-acre total basal area (live-stamped: cst01 ICYC1 BA=109.10 == jl raw
    # basal_area), read POST-growth (the gradd.f DENSE-before-CROWN refresh in simulate.jl). ★ 2026-07-06: a live
    # base/dgscor.f stamp PROVED the DGSCOR frm is bit-exact (0/27) and the FVS_TreeList PctCr stamp traced the CS
    # grown-cycle residual to THIS: the former NE/CS `/gross_space` band-aid gave cst01 id-11 crown 50 vs live 49,
    # cascading to a 2010 DBH diff. RAW basal_area gives crown 49==live and DBH 11.37337==live BIT-EXACT. LS already
    # used raw; all eastern variants now use raw (doctrine #3/#4 — the deferred `/gross_space` was masking, not
    # fixing). The "7 CS all-species monoculture" regression the old note feared is the UNMASKED bug to chase next.
    ba = ba_override >= 0f0 ? ba_override : s.plot.basal_area
    bcr1 = sd[:crown_bcr1]; bcr2 = sd[:crown_bcr2]; bcr3 = sd[:crown_bcr3]; bcr4 = sd[:crown_bcr4]
    cur_year = current_cycle_year(s)
    @inbounds for i in 1:n
        sp = t.species[i]
        icr_old = t.crown_pct[i]
        # crown.f:164 — at init, a tree with an inventory crown is left untouched.
        lstart && icr_old > 0 && continue
        dbg_any(s) && dbg_crow!(s, i)
        # crown.f:171 — a negative crown means a pest extension already set the change; restore sign.
        if !lstart && icr_old < 0
            t.crown_pct[i] = -icr_old
            continue
        end
        d = t.dbh[i]
        den = 1f0 + bcr2[sp] * ba
        crnew = 10f0 * (bcr1[sp] / den + bcr3[sp] * (1f0 - fexp(bcr4[sp] * d)))  # gfortran-identical exp (doctrine #8)
        # CRNMLT (crown.f:193-201): the per-species crown-change multiplier, applied only inside its DBH window
        # [DLOW, DHI]; the two ICRI<10 bumps are gated on the RAW CRNMLT(ISPC)==1 (whatever this tree's DBH), and a
        # DUB-FLAG entry scales the LSTART dub only (crown.f stmt 60 one-shot) — crn_mult_band handles both.
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        cm = (cdlow <= d <= cdhi) ? cmult : 1f0
        dbg_any(s) && dbg_crown_tree!(s, i, crnew, icr_old, cmult, cdlow <= d <= cdhi, lstart, fint)
        change_branch = !(lstart || icr_old == 0)
        if change_branch
            chg = crnew - Float32(icr_old)
            pdifpy = chg / Float32(icr_old) / fint
            pdifpy >  0.01f0 && (chg = Float32(icr_old) *  0.01f0 * fint)
            pdifpy < -0.01f0 && (chg = Float32(icr_old) * -0.01f0 * fint)
            crnew = Float32(icr_old) + chg * cm   # cm==1 outside the CRNMLT window
        end
        icri = trunc(Int32, crnew + 0.5f0)
        if !change_branch                          # crown.f:199-202 — init/dub: scale by CRNMLT in window
            icri = trunc(Int32, Float32(icri) * cm)
        end
        # Crown-length cap (crown.f:206-220) — skipped at init / for dubbed (icr_old==0) trees.
        if change_branch
            crln = t.height[i] * Float32(icr_old) / 100f0
            crmax = (crln + t.ht_growth[i]) / (t.height[i] + t.ht_growth[i]) * 100f0
            Float32(icri) > crmax && (icri = trunc(Int32, crmax + 0.5f0))
            (icri < 10 && cmult == 1f0) && (icri = trunc(Int32, crmax + 0.5f0))
        end
        # Top-kill reduction at init (crown.f:224-228).
        if lstart && t.trunc[i] != 0
            hn = Float32(t.norm_ht[i]) / 100f0
            if hn > 0f0
                hd = hn - Float32(t.trunc[i]) / 100f0
                cl = (Float32(icri) / 100f0) * hn - hd
                icri = trunc(Int32, cl * 100f0 / hn + 0.5f0)
            end
        end
        icri > 95 && (icri = Int32(95))
        (icri < 10 && cmult == 1f0) && (icri = Int32(10))
        icri < 1 && (icri = Int32(1))
        t.crown_pct[i] = icri
    end
    return s
end
