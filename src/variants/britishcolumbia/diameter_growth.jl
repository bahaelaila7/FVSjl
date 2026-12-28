# =============================================================================
# diameter_growth.jl (britishcolumbia) — BC large-tree DG engine hooks (canada/bc/dgf.f, V3 metric).
#
# Two hooks (KT/LS/IE pattern):
#   bc_dgcons!(s)             — per-species DGCON setup (dgf.f ENTRY DGCONS): resolve IP/JP by BEC
#                               PrettyName, then DGCON = SSKONST%CON + ZNKONST%CON + elev/aspect/slope.
#   dgf!(s, ::BritishColumbia)— per-tree WK2 = DDS (dgf.f main body, V3 metric path).
#
# Coefficients/matcher/DDS/bark in dg_coefficients.jl (VALIDATED: matcher 15/15, DDS 97.1% bit-exact,
# DGCON = oracle CONSPP on all_BC). Wiring MEASURED: BAL uses FVS PCT = jl `t.crown_ratio` (trees.jl:51
# "(PCT)"); CR = `t.crown_pct`·0.01. The V2 regime (ESSF/MS/PP) is bc_v2_dgcons!/bc_v2_dgf! (v2_diameter_growth.jl).
#
# ⚠ PENDING full engine-run validation (needs BEC zone on StandState + RELDEN/BA/PCT from engine).
# TEMP: bc_stand_zone hardcodes all_BC (ICH/ICHmw2/01) until chunk-2 becset habitat→zone is ported.
# =============================================================================

"""Stand BEC zone + site-series. TEMP hardcode (all_BC) until chunk-2 (becset.f) populates StandState."""
function bc_stand_zone(s::StandState)
    z, _, _, pretty = bc_becset(s)   # habtyp parse of STDINFO BEC string; default ICH/ICHmw2/01 (becset.jl)
    return (z, pretty)
end

"""BC DGCONS — resolve per-species DGCON once/stand (canada/bc/dgf.f:2185-2230)."""
function bc_dgcons!(s::StandState)
    c = s.calib; p = s.plot
    zone, series = bc_stand_zone(s)
    bc_lv2atv(zone) && return bc_v2_dgcons!(s)   # V2 regime (ESSF/MS/PP): IE-form NI-branch DGCON (chunk 2b)
    elev = p.elevation; asp = p.aspect; slope = p.slope
    @inbounds for sp in 1:nspecies(BritishColumbia())
        ip, jp = bc_resolve_ipjp(sp, series, zone)
        if ip < 1 || jp < 1
            # dgf.f:2187-2191: DGCON(I)=0.0, then GOTO 11 — ATTEN and the /DGCOEFFS/ slopes keep what the last DGCONS
            # (an earlier stand of the run, V2 or V3) stored: c.atten / c.bc_dg_ip are carried by run_keyfile (0 fresh).
            c.dg_const[sp] = 0f0
            continue
        end
        c.bc_dg_ip[sp] = Int32(ip)                                  # dgf.f:2207-2214 DGCCF1…DGDBAL2 = ZNKONST(IP)
        dgcon = bc_dgcon(ip, jp, Float32(elev), asp, slope; wp = sp == 1)
        (s.control.dg_cor2_on && s.control.dg_cor2[sp] > 0f0) && (dgcon += flog(s.control.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        c.atten[sp] = BC_ZNKONST[ip].OBSERV   # DGSCOR empirical-Bayes shrinkage prior (dgf.f:2215 ATTEN=ZNKONST%OBSERV)
    end
    return s
end

"""BC `dgf!` hook — fill scratch.wk[2,i] with per-tree DDS (V3 metric, canada/bc/dgf.f main body)."""
function dgf!(s::StandState, ::BritishColumbia)
    p, t, c = s.plot, s.trees, s.calib
    wk2 = view(s.scratch.wk, 2, :)
    relden = p.relative_density; ba = p.basal_area
    zone, series = bc_stand_zone(s)
    bc_lv2atv(zone) && return bc_v2_dgf!(s)      # V2 regime (ESSF/MS/PP): imperial IE-form DDS (chunk 2b)
    inICH = occursin("ICH", zone); inIDF = occursin("IDF", zone)
    nsp = nspecies(BritishColumbia())
    # DGCONS populates DGCCF1 and the slope arrays only for a species with BOTH a ZNKONST and an SSKONST block
    # (dgf.f:2194 GOTO 11); the others run with what /DGCOEFFS/ holds — the block an earlier stand of the run loaded
    # (c.bc_dg_ip, carried by run_keyfile), else zeros (BC_ZN_ZERO): every species of an SBS/SBPS stand.
    ip = zeros(Int, nsp); dgccf1 = zeros(Float32, nsp)
    @inbounds for sp in 1:nsp
        i, j = bc_resolve_ipjp(sp, series, zone)
        (i > 0 && j > 0) || (i = Int(c.bc_dg_ip[sp]))
        i > 0 || continue
        ip[sp] = i
        dgccf1[sp] = BC_ZNKONST[i].CCFA
    end
    dds_prev = c.bc_dgf_dds                     # DGF's SAVEd local DDS (-fno-automatic) as the last call left it
    D = dbg(s, "DGF")
    @inbounds for i in species_major_order(s)   # DO 20 ISPC / DO 10 I3=I1,I2 (IND1) — the order the stale DDS follows
        d = t.dbh[i]
        d <= 0f0 && continue
        sp = Int(t.species[i])
        (sp < 1 || sp > nsp) && continue
        # RELDN2: per-species CCF floors (dgf.f:1888-1903)
        reldn2 = relden
        (sp == 5 && inICH) && (reldn2 = max(100f0, relden))
        (sp == 7 && inIDF) && (reldn2 = max(100f0, relden))
        (sp == 9 && inICH) && (reldn2 = max(125f0, relden))
        ((sp == 11 || sp == 15) && (inICH || inIDF)) && (reldn2 = max(100f0, relden))
        conspp = c.dg_const[sp] + c.dg_cor[sp] + dgccf1[sp] * reldn2 * 0.01f0
        pct = t.crown_ratio[i]                                 # FVS PCT (trees.jl:51)
        bal = (1f0 - pct / 100f0) * ba * BC_FT2pACRtoM2pHA
        cr  = Float32(t.crown_pct[i]) * 0.01f0
        # crown caps in ICH/IDF for HW/BL/EP-OH (dgf.f:1925-1935)
        ((sp == 5 && inICH) || ((sp == 11 || sp == 15) && (inICH || inIDF))) && (cr = min(0.8f0, cr))
        wk2[i] = dds_prev = bc_v3_dds(sp, ip[sp], zone, d, bal, cr, conspp, bc_bratio(sp), dds_prev)
        D && rpt(s, _F_DGF_CCF, i, sp, d * 2.54f0, bal, cr, relden, ba, wk2[i])          # dgf.f:2000: D in cm, BAL in m2/ha
    end
    c.bc_dgf_dds = dds_prev
    return s
end
