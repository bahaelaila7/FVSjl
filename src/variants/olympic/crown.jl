# =============================================================================
# crown.jl (olympic) — OP crown ratio (op/crown.f + op/dubscr.f), COOPERATING with ORGANON.
#
# Rank-based Weibull crown-ratio (Wykoff/Prognosis) for the FVS-native (IORG=0) trees; the valid-
# ORGANON (IORG=1) trees take CRNEW = ANINT(CR2·100) from the stashed ORGANON crown (op/crown.f:279-286).
# Coefficients indexed by the 17 crown groups (op/crown.f IMAP[39]); crown-group order:
#   1=SF 2=WF 3=RF 4=NF 5=WP 6=PP 7=DF 8=RC 9=WH 10=MH 11=RW 12=BM 13=RA 14=OH 15=IC 16=LP 17=SS.
# Per FVS-native tree:  X = (ISORT/ITRN)·SCALE, SCALE = clamp(1 − 0.00167·(RELDEN−100), 0.30, 1.0)
#   [op/crown.f:306 — the WC RELDEN form]; CRNEW = (A + B·(−ln(1−X))^(1/C))·10 ; ±1%/yr limit; CRMAX
#   cap; [1,95]. RW (sp17) uses the logistic HDR/PRD/(D/QMDPLT) form (no RW in S248112). d<1" at LSTART
#   → op/dubscr.f (WC 6-BCR groups + RW logistic).
# =============================================================================

# op/crown.f DATA IMAP — 39 species → 17 crown groups.
const OP_CROWN_IMAP = Int[
    1,2,2,3,3,17,4,15,11,11,16,6,5,5,6,7,11,8,9,10,12,13,14,14,14,14,14,14,14,11,11,11,11,14,14,14,14,14,14]

# op/crown.f CRCONS 17-group coefficients (DATA WEIBA/WEIBB0/WEIBB1/WEIBC0/WEIBC1/C0/C1).
const OP_WEIBA  = Float32[0.0,0.0,1.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,1.0,0.0,0.0,1.0,0.0,0.0]
const OP_WEIBB0 = Float32[-0.171680,0.130939,-0.981113,-0.135807,0.019948,-0.036696,-0.012061,-0.062693,0.073435,0.162672,0.196054,-0.818809,0.035786,-0.238295,-0.811424,-0.131210,-0.107413]
const OP_WEIBB1 = Float32[1.161549,1.093406,1.092273,1.147712,1.108738,1.132792,1.119712,1.139657,1.107183,1.073404,1.073909,1.054176,1.121389,1.180163,1.056190,1.159760,1.140775]
const OP_WEIBC0 = Float32[2.8263,1.355139,1.326047,3.017494,2.621230,2.876094,3.2126,1.7664,2.6237,3.288501,0.345647,-2.366108,2.0408,3.044134,-3.831124,2.598238,3.0712]
const OP_WEIBC1 = Float32[0.0,0.350472,0.318386,0.0,0.186734,0.0,0.0,0.0,0.0,0.0,0.620145,1.202413,0.0,0.0,1.401938,0.0,0.0]
const OP_CRC0   = Float32[5.073342,5.212394,4.860467,5.568864,4.279655,5.073273,5.666442,4.481330,5.671345,6.484942,5.417431,4.420000,4.656659,4.625125,5.200550,4.890318,5.812879]
const OP_CRC1   = Float32[-0.011430,-0.011623,-0.006173,-0.021293,-0.002484,-0.020988,-0.025199,-0.018092,-0.023463,-0.023248,-0.011608,-0.010660,-0.022612,-0.016042,-0.014890,-0.018837,-0.028504]

# op/dubscr.f (WC copy) — 39 species → 6 BCR groups; RW (sp17) uses the logistic branch instead.
const OP_DUB_IMAP = Int32[1,1,1,1,1,1,1,3,3,1,4,4,4,4,4,2,2,3,3,3,5,5,5,5,5,5,5,5,6,4,4,4,4,5,5,5,5,5,5]
const OP_DUB_BCR0 = Float32[8.042774,8.477025,7.558538,6.489813,5.0,9.0]
const OP_DUB_BCR1 = Float32[0.007198,-0.018033,-0.015637,-0.029815,0.0,0.0]
const OP_DUB_BCR2 = Float32[-0.016163,-0.018140,-0.009064,-0.009276,0.0,0.0]
const OP_DUB_CRSD = Float32[1.3167,1.3756,1.9658,2.0426,0.5,0.5]

"op/dubscr.f — d<1\" (or dead) missing-crown dub. Draws BACHLO(0,SD,RANN) rejecting |FCR|>SD."
@inline function _op_dubscr(rng, sp::Integer, d::Real, h::Real, ba::Real, prd::Real, qmdplt::Real, st = nothing)::Float32
    if sp == 17                                            # RW — logistic (op/dubscr.f:21-24)
        hdr = Float32(h) * 12f0 / Float32(d)
        cr = -1.021064f0 + 0.309296f0 * flog(max(hdr, 1f-6)) + 0.869720f0 * Float32(prd) -
             0.116274f0 * (Float32(d) / Float32(qmdplt))
        cr0 = cr; sd = 0.15f0
        fcr = 0f0
        while true
            fcr = bachlo(rng, 0f0, sd); abs(fcr) > sd && continue; break
        end
        cr = 1f0 / (1f0 + fexp(cr + fcr))
    else
        g = Int(OP_DUB_IMAP[sp])
        cr = OP_DUB_BCR0[g] + OP_DUB_BCR1[g] * Float32(h) + OP_DUB_BCR2[g] * Float32(ba)
        cr0 = cr; sd = OP_DUB_CRSD[g]
        fcr = 0f0
        while true
            fcr = bachlo(rng, 0f0, sd); abs(fcr) > sd && continue; break
        end
        cr = ((cr + fcr) - 1f0) * 10f0 / 100f0 + 1f0 / 100f0    # ((CR-1)*10+1)/100
    end
    cr > 0.95f0 && (cr = 0.95f0); cr < 0.05f0 && (cr = 0.05f0)
    st === nothing || dbg_dubscr!(st, sp, Float32(d), Float32(h), Float32(ba), cr0, fcr, cr; prd = Float32(prd), qmd = Float32(qmdplt))
    return cr
end

function crown_ratio_update!(s::StandState, ::Olympic; fint::Float32 = 5.0f0, lstart::Bool = false,
                             crown_sdi::Float32 = 0f0, kwargs...)
    p, t, c = s.plot, s.trees, s.calib
    n = t.n
    if n == 0
        # op/crown.f:122 IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74: an all-dead inventory still dubs the dead records' crowns.
        lstart && t.ndead > 0 && _op_dead_crown_dub!(s)
        return s
    end
    relden = p.relative_density
    sdiac = crown_sdi
    ba = p.basal_area
    org_ran = length(c.op_iorg) >= 1                      # slot-indexed IORG (stale beyond the last DGDRIV ITRN, organon_hook_op.jl)
    # crown.f ISORT: whole-stand descending-DBH rank on the CURRENT DBH (grown at cycling,
    # as-read at LSTART) — shared crown_isort, see crown_init.jl.
    isort = crown_isort(s; lstart = lstart)
    # op/crown.f:87-107 SDICAL+SDICLS and :248-270 per record: PRD = ZRD(ITRE)/XMAXPT(ITRE), QMDPLT = SQRT((PTBAA/PTPA)/
    # 0.005454) ≥ 1 of the record's inventory POINT — read only by the RW (17) CR form and RW DUBSCR, so computed only
    # when a RW record is present.
    rwpt = any(i -> t.species[i] == 17, 1:n) ? point_crown_inputs(s; lstart = lstart) : nothing
    # crown.f DO 70 ISPC … I=IND1(I3): SPECIES-MAJOR — the DUBSCR/RANN draws follow this order, not storage.
    cur_year = current_cycle_year(s)   # op/crown.f:149-172 CRNMULT block overwrites CRNMLT/DLOW/DHI per species
    @inbounds for i in species_major_order(s)
        # op/crown.f DO 60 I3=I1,I2 visits EVERY record of ITRN (SPESRT lists them all), including one whose PROB MORTS/UPDATE just
        # took to 0 this cycle — its crown still changes and prints in FVS_TreeList. MEASURED FVSop_tiered 30194263010497 TIMEINT 10:
        # WH 336/338 (TPA 99.95 → 0) PctCr 12/21 live vs 10/20 when skipped.
        (lstart && t.tpa[i] <= 0f0) && continue
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        (sp < 1 || sp > 39) && continue
        (lstart && t.crown_pct[i] > 0) && continue          # op/crown.f:226 keep inventory crown
        dbg_any(s) && dbg_crow!(s, i)
        icr = Int(t.crown_pct[i])
        iorg = org_ran && i <= length(c.op_iorg) && c.op_iorg[i] == 1
        if rwpt === nothing
            prd = 0f0; qmdplt = 1f0                         # unused off the RW branches
        else
            pt = Int(t.plot_id[i]); prd = rwpt[1](pt); qmdplt = rwpt[2](pt)
        end
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        inband = cdlow <= d <= cdhi                         # op/crown.f `.GE. DLOW .AND. .LE. DHI`
        # op/crown.f:275 — d<1" at LSTART routes to statement 58 (DUBSCR).
        if d < 1f0 && lstart
            icr != 0 && continue                            # op/crown.f:407 IF(ICR.NE.0) GO TO 60
            cr = _op_dubscr(s.rng, sp, d, h, ba, prd, qmdplt, s)
            dbg_any(s) && dbg_crown_dub!(s, i, cr)
            icri = trunc(Int, cr * 100f0 + 0.5f0)
            inband && (icri = trunc(Int, Float32(icri) * cmult))            # op/crown.f:412-414 DUBSCR band
            icri > 95 && (icri = 95)
            (!s.control.lorganon && icri < 10 && cmult == 1f0) && (icri = 10)   # op/crown.f:426-428 — ORGOFF only
            icri < 1 && (icri = 1)
            t.crown_pct[i] = Int32(icri)
            continue
        end
        grp = OP_CROWN_IMAP[sp]
        relsdi = p.sp_sdi_def[sp] > 0f0 ? sdiac / p.sp_sdi_def[sp] : 1f0
        relsdi > 1.5f0 && (relsdi = 1.5f0)
        acrnew = OP_CRC0[grp] + OP_CRC1[grp] * relsdi * 100f0
        local crnew::Float32
        local chg::Float32 = 0f0; crw = 0f0
        if iorg                                             # ORGANON crown (op/crown.f:279-286)
            cr2 = organon_cr2_slot(c, i, i <= length(c.op_cr2))      # COMMON CR2 beyond the stash (organon_cr2_slot)
            dbg_any(s) && dbg_crown_org!(s, i, cr2, icr, lstart)
            crnew = round(cr2 * 100f0, RoundNearestTiesAway)   # ANINT(CR2*100)
            chg = crnew - Float32(icr)
        elseif sp == 17                                     # RW logistic (op/crown.f CASE(17))
            hdr = d > 0f0 ? h * 12f0 / d : 1f0
            xl = -1.021064f0 + 0.309296f0 * flog(max(hdr, 1f-6)) + 0.869720f0 * prd - 0.116274f0 * (d / qmdplt)
            x = 1f0 / (1f0 + fexp(xl))
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crnew = x * 10f0                                # CASE(17): CRNEW = X*10
            dbg_any(s) && (dbg_crown_rw!(s, i, prd, qmdplt); dbg_crown_x!(s, i, x, crnew, icr, lstart))
            crnew *= 10f0; crw = crnew
            if !(lstart || icr == 0)
                chg = crnew - Float32(icr)
                pdifpy = chg / Float32(icr) / fint
                pdifpy > 0.01f0 && (chg = Float32(icr) * 0.01f0 * fint)
                pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint)
            end
        else                                                # DEFAULT Weibull (op/crown.f:305-314)
            A = OP_WEIBA[grp]
            B = OP_WEIBB0[grp] + OP_WEIBB1[grp] * acrnew; B < 3f0 && (B = 3f0)
            C = OP_WEIBC0[grp] + OP_WEIBC1[grp] * acrnew; C < 2f0 && (C = 2f0)
            scale = 1f0 - 0.00167f0 * (relden - 100f0)      # op/crown.f:306 (WC RELDEN form)
            scale > 1f0 && (scale = 1f0); scale < 0.30f0 && (scale = 0.30f0)
            x = d > 0f0 ? (Float32(isort[i]) / Float32(n)) * scale : rann!(s.rng) * scale   # RANN path (d=0) inert here
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crnew = A + B * fpow(-flog(1f0 - x), 1f0 / C)   # op/crown.f:324 A+B*((-1.0*ALOG(1-X))**(1.0/C)) — logf/powf
            dbg_any(s) && dbg_crown_x!(s, i, x, crnew, icr, lstart)
            crnew *= 10f0; crw = crnew
            if !(lstart || icr == 0)
                chg = crnew - Float32(icr)
                pdifpy = chg / Float32(icr) / fint
                pdifpy > 0.01f0 && (chg = Float32(icr) * 0.01f0 * fint)
                pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint)
            end
        end
        # op/crown.f:347-352 statement 41 — CRNEW = ICR + CHG·CRNMLT in the DLOW/DHI band, else ICR + CHG.
        iorg || dbg_any(s) && dbg_crown_tree!(s, i, crw, icr, cmult, inband, lstart, fint)
        if !(lstart || icr == 0) || iorg
            crnew = Float32(icr) + (inband ? chg * cmult : chg)
        end
        icri = trunc(Int, crnew + 0.5f0)                    # 9052
        ((lstart || icr == 0) && inband) && (icri = trunc(Int, Float32(icri) * cmult))   # op/crown.f:354-357
        # CRMAX cap (op/crown.f:365-378, cycling with ICR>0).
        if !(lstart || icr == 0)
            htg = t.ht_growth[i]
            crln = h * Float32(icr) / 100f0
            crmax = (crln + htg) / (h + htg) * 100f0
            # op/crown.f:385 `IF((.NOT. LORGANON) .AND. (IORG(I) .NE. 1))` — LORGANON=.TRUE. (op/grinit.f:340) for every run, so the
            # ICRI<10 ⇒ CRMAX bump never applies (not even to the non-ORGANON trees): a scorched LP stays at ICR 1 (MEASURED
            # FVSop_tiered 24164991010900 2017 TreeList PctCr 1 live, 10 jl).
            Float32(icri) > crmax && (icri = trunc(Int, crmax + 0.5f0))
            (!s.control.lorganon && !iorg && icri < 10 && cmult == 1f0) && (icri = trunc(Int, crmax + 0.5f0))   # op/crown.f:383-385 (ORGOFF)
        end
        lstart && (icri = topkill_icri(t, i, icri))   # crown.f stmt 55 (crown_init.jl)
        icri > 95 && (icri = 95)                            # statement 59
        (!s.control.lorganon && !iorg && icri < 10 && cmult == 1f0) && (icri = 10)   # op/crown.f:426-428 — ORGOFF only
        icri < 1 && (icri = 1)
        t.crown_pct[i] = Int32(icri)
    end
    lstart && t.ndead > 0 && _op_dead_crown_dub!(s)
    return s
end

# op/crown.f DO 79 — cycle-0 dead-record DUBSCR with the record's point PRD/QMDPLT.
function _op_dead_crown_dub!(s::StandState)
    t = s.trees
    prd, qmdplt, _ = point_crown_inputs(s; lstart = true)
    dub_dead_crowns!(s) do i
        pt = Int(t.plot_id[i])
        icri_round(_op_dubscr(s.rng, Int(t.species[i]), t.dbh[i], t.height[i], s.plot.basal_area, prd(pt), qmdplt(pt), s))
    end
    return s
end
