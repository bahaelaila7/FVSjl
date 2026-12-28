# =============================================================================
# height_growth.jl — Southern height growth (HTGF + HTCALC)
#
# Ported from: sn/htgf.f, sn/htcalc.f.
#
# HTCALC is a Chapman-Richards height/age curve: HTMAX = b1·SI^b2, and the height
# at an age is hb + HTMAX·(1−exp(b3·age))^(b4·SI^b5). HTGF inverts it to get the
# tree's age from its current height (mode 0), takes the 5-year increment from that
# age (mode 9), then scales it by crown-ratio and relative-height modifiers and the
# height calibration HTCON. Tables copied verbatim.
# =============================================================================

# HTCALC curve coefficients (ht_curve_b1..b5) and the relative-height modifier
# parameters (ht_relht_yxs/r/b) are loaded from data/southern/species_coefficients.csv.

const HTGF_RHM = 1.10f0; const HTGF_RHXS = 0.0f0; const HTGF_RHK = 1.0f0
const HTGF_CRA = 100.0f0; const HTGF_CRB = 3.0f0; const HTGF_CRC = -5.0f0
const HTGF_REGYR = 5.0f0

# b1..b5 for a species (HTCALC), with the yellow-poplar (sp 45, non-montane) special
# case. `bc` is a 5-tuple of the per-species ht_curve_b* columns.
@inline function _htcalc_coef(bc, sp::Integer, montane::Bool)
    if sp == 45 && !montane
        return (1.1789f0, 1.0f0, -0.0339f0, 0.8117f0, -0.0001f0)
    end
    (bc[1][sp], bc[2][sp], bc[3][sp], bc[4][sp], bc[5][sp])
end

htcalc_htmax(bc, sp::Integer, si::Real, montane::Bool=false) =
    (b = _htcalc_coef(bc, sp, montane); b[1] * fpow(Float32(si), b[2]))

"Height (ft) at a given age on the Chapman-Richards curve (HTCALC mode 1) — used by
ESSUBH to assign established-tree heights."
function htcalc_height(bc, sp::Integer, si::Real, age::Real, montane::Bool=false)
    b1,b2,b3,b4,b5 = _htcalc_coef(bc, sp, montane); sif = Float32(si)
    # htcalc.f SI**B2 / EXP / **(...) → FFI companion (gfortran) not native openlibm (doctrine #8).
    return (b1 * fpow(sif, b2)) * fpow(1f0 - fexp(b3 * Float32(age)), b4 * fpow(sif, b5))
end

"Solve tree age from current height (HTCALC mode 0)."
function htcalc_age(bc, sp::Integer, si::Real, h::Real, montane::Bool=false)
    b1,b2,b3,b4,b5 = _htcalc_coef(bc, sp, montane); sif = Float32(si)
    # htcalc.f:170 AGET = 1./B3*(ALOG(1-((H-HB)/B1/SI**B2)**(1./B4/SI**B5))), HB=0 — divided in turn, not by the
    # products (MEASURED FVSsn_g16 157577477010854 1972: AGET 1-2 ULP off on 10 of 35 records ⇒ HTG1). The clamp only
    # guards callers outside HTGF's HTMAX−H>1 gate.
    ratio = ((Float32(h) - 0f0) / b1) / fpow(sif, b2)
    ratio = clamp(ratio, 0f0, 1f0 - 1f-6)
    return (1f0 / b3) * flog(1f0 - fpow(ratio, (1f0 / b4) / fpow(sif, b5)))
end

"5-year height increment from a starting age (HTCALC mode 9)."
function htcalc_incr(bc, sp::Integer, si::Real, aget::Real, montane::Bool=false)
    b1,b2,b3,b4,b5 = _htcalc_coef(bc, sp, montane); sif = Float32(si); a = Float32(aget)
    hmax = b1 * fpow(sif, b2); ex = b4 * fpow(sif, b5)
    h0  = hmax * fpow(1f0 - fexp(b3 * a), ex)
    hp5 = hmax * fpow(1f0 - fexp(b3 * (a + 5f0)), ex)
    return hp5 - h0
end

"""
    height_growth!(state, ::Southern)

Variant hook: periodic height growth into `trees.ht_growth` (HTGF). For each tree,
invert the height/age curve, take the 5-yr increment, apply crown-ratio + relative-
height modifiers and HTCON calibration. `scale = FINT/YR` (1 for snt01).
"""
function height_growth!(s::StandState, ::Southern; scale::Float32 = 1f0)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    rhyxs_v = sd[:ht_relht_yxs]; rhr_v = sd[:ht_relht_r]; rhb_v = sd[:ht_relht_b]
    montane = !isempty(p.eco_unit) && p.eco_unit[1] == 'M'
    avh = p.avg_height
    # HTGMULT (MULTS kind 2): per-species height-growth multiplier — htgf.f:163,260 apply
    # XHT at HTG = HTG·XHT·SCALE·EXP(HTCON). cur_year = inventory year + cycle·period.
    cur_year = current_cycle_year(s)   # IY schedule (TIMEINT/CYCLEAT-aware)
    D = dbg(s, "HTGF"); ord = dbg_ord(s, D)
    D && rptl(s, " ENTERING HTGF, CYCLE= ", dbg_icyc(s), " BA= ", p.basal_area)
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        sp = t.species[i]; hti = t.height[i]
        t.ht_growth[i] = 0f0
        if t.tpa[i] <= 0f0
            D && dbg_mark(s, i)
            continue
        end
        xht = active_multiplier(s.control, :htg, sp, cur_year)
        si = p.sp_site_index[sp]
        htmax = htcalc_htmax(bc, sp, si, montane)
        htcon = c.htg_cor[sp]
        D && dbg_htcalc(s, s.variant, 0, sp, 0f0, hti)
        if htmax - hti <= 1f0
            D && (rptl(s, " HTI>=HTMAX , ABIRTH= ", t.birth_age[i], " XHT=", xht, " HTCON=", htcon); dbg_mark(s, i))
            t.ht_growth[i] = 0.10f0 * xht * scale * fexp(htcon)
            t.temhtg[i] = t.ht_growth[i]                   # htgf.f TEMHTG (uncapped) → tripled copies
            sc4 = s.control.sp_size_cap[sp, 4]
            (hti + t.ht_growth[i]) > sc4 && (t.ht_growth[i] = max(sc4 - hti, 0.1f0))
            continue
        end
        aget = htcalc_age(bc, sp, si, hti, montane)
        htg1 = htcalc_incr(bc, sp, si, aget, montane)
        relht = avh > 0f0 ? min(hti / avh, 1.5f0) : 0f0
        cr = Float32(t.crown_pct[i]) / 100f0
        hgmdcr = min(HTGF_CRA * fpow(cr, HTGF_CRB) * fexp(HTGF_CRC * cr), 1f0)
        rhyxs = rhyxs_v[sp]; rhr = rhr_v[sp]; rhb = rhb_v[sp]
        fctrkx = fpow(HTGF_RHK / rhyxs, HTGF_RHM - 1f0) - 1f0
        fctrrb = -1f0 * (rhr / (1f0 - rhb))
        fctrxb = fpow(relht, 1f0 - rhb) - fpow(HTGF_RHXS, 1f0 - rhb)
        fctrm  = -1f0 / (HTGF_RHM - 1f0)
        hgmdrh = HTGF_RHK * fpow(1f0 + fctrkx * fexp(fctrrb * fctrxb), fctrm)
        htgmod = clamp(0.25f0 * hgmdcr + 0.75f0 * hgmdrh, 0.1f0, 2f0)
        if D                                               # htgf.f:203, :225, :248
            dbg_htcalc(s, s.variant, 9, sp, aget, hti)
            rptl(s, " HTGF,MAIN HT CALC, AGET,HTMAX,HTG1= ", aget, htmax, htg1)
            rptl(s, " HTGF-HGMDRH FACTORS = ", sp, relht, fctrkx, fctrrb, fctrxb, fctrm)
            rptl(s, " IN HTGF, HTGMOD= ", 0.25f0 * hgmdcr + 0.75f0 * hgmdrh, "ICR=", t.crown_pct[i], " ABIRTH= ", t.birth_age[i])
        end
        htg = max(htg1 * htgmod, 0.1f0)
        t.ht_growth[i] = htg * xht * scale * fexp(htcon)
        t.temhtg[i] = t.ht_growth[i]                       # htgf.f TEMHTG (uncapped) → tripled copies
        if D                                               # :262-281, before the SIZCAP test
            fint = scale * HTGF_REGYR; g = t.ht_growth[i]
            rptl(s, " I,ISPC,XHT,HTCON,SCALE,HTG= ", i, sp, xht, htcon, scale, g)
            rptl(s, "ISPC5= ", sp, " I5= ", i, " ICYC= ", dbg_icyc(s), " FINT= ", fint)
            rpt(s, _F_SN_HTGF, g, t.dbh[i], xht, t.birth_age[i], si, hti, t.wk1[i], hti + g, htgmod, relht, avh, htmax, scale, scale, hgmdcr, hgmdrh, rhb)
            dbg_mark(s, i)
        end
        # htgf.f:286-288 — large-tree height cap (SIZCAP[4], set by TREESZCP). Default 999.
        # A tree already past the cap still crawls by the 0.1 floor (never shrinks).
        sc4 = s.control.sp_size_cap[sp, 4]
        (hti + t.ht_growth[i]) > sc4 && (t.ht_growth[i] = max(sc4 - hti, 0.1f0))
    end
    return s
end

const _F_SN_HTGF = "(' 9000HTGF,HTG=',F8.4,'D=',F8.4,' XHT=',F8.4,' AGET=',F8.4/' SI =',F8.4,' HT(I)= ',F8.4,' WK1= ',f8.4,'HTNEW= ',F8.4," *
    "' HTGMOD= ',F8.4/' RELHT= ',F8.4,' AVH= ',F8.4/' HTMAX= ',F10.3,' SCALE= ',F5.1,'SCALE2= ',F5.1,' HGMDCR=',F9.3,' HGMDRH=',F9.3,' RHB(ISPC)=',F6.2)"

"The trace of one HTCALC call (sn/htcalc.f): MODE 0 the age for height `h`, 1 the height at `aget`, 9 the 5-year increment from `aget`. DEBUG is the caller's."
function dbg_htcalc(s, ::Southern, mode::Int, sp::Integer, aget::Float32, h::Float32)
    sd, p = s.coef.species, s.plot
    bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5])
    montane = !isempty(p.eco_unit) && p.eco_unit[1] == 'M'
    si = p.sp_site_index[sp]; b = _htcalc_coef(bc, sp, montane); htmax = htcalc_htmax(bc, sp, si, montane)
    rptl(s, " ENTERING HTCALC, MODE=  ", mode)
    rptl(s, " HTCALC B1,B2,B3,B4,B5,SI= ", b..., si)
    rptl(s, " HTCALC HTMAX,H =", htmax, h)
    htmax - h <= 1f0 && return
    if mode <= 0
        rptl(s, " HTCALC H,HB,AGET= ", h, 0f0, htcalc_age(bc, sp, si, h, montane))
    elseif mode < 2
        rptl(s, " HTCALC HB,AGET,H= ", 0f0, aget, htcalc_height(bc, sp, si, aget, montane))
    else
        h0 = htcalc_height(bc, sp, si, aget, montane); h5 = htcalc_height(bc, sp, si, aget + 5f0, montane)
        rptl(s, " HTCALC HB,AGET,HTG0,HTGP5,HTG1= ", 0f0, aget, h0, h5, h5 - h0)
    end
    return
end
