# =============================================================================
# crown.jl (oregoncoast) — OC crown-ratio CHANGE for the FVS-native (IORG=0) trees (oc/crown.f).
#
# The valid-ORGANON (IORG=1) trees take CRNEW = ANINT(CR2·100) from the ORGANON crown-recession
# (organon_crngro.jl), applied inside the growth hook (organon_hook.jl). The NON-ORGANON (IORG=0)
# trees — species ORGANON does not model (e.g. LP, and every FIA-surrogate species) — keep the
# FVS-native rank-based Weibull crown-change model (oc/crown.f CASE DEFAULT), and it must run EVERY
# cycle. Before this port `crown_ratio_update!(::OregonCoast)` was a no-op, so IORG=0 crown ratios
# were FROZEN at their cycle-0 inventory value; that starved the crown-vigor modifier CRMOD in the
# FVS-native height-growth kernel (oc/htgf.f: HTG = POTHTG·1.016605·(1−exp(−4.26558·CR))·RHMOD), so
# LP under-grew ~0.15 ft/cycle (oracle CR 0.35→0.53 over 10 cycles; jl stuck at 0.35). See
# lp_height/VALIDATION.md (work file, not kept) for the per-tree A/B vs FVSoc_clean.
#
# Coefficients (oc/crown.f CRCONS DATA) indexed by the 17 OC crown groups; species→group via IMAP.
# oc/crown.f uses LORGANON=.TRUE. for OC ⇒ the `.NOT.LORGANON`-guarded ICRI<10 bumps (crown.f:386,430)
# NEVER fire for OC, so they are omitted here. SCALE = clamp(1.5 − RELSDI, 0.30, 1.0) is the OC form
# (crown.f:312) — DISTINCT from the WestCascades/Olympic RELDEN form. ISORT is the whole-stand GROWN-
# DBH descending rank (OC grows DBH inline in the hook, so t.dbh is already the grown value here).
# =============================================================================

# oc/crown.f DATA IMAP — 50 species → 17 crown groups.
const OC_CROWN_IMAP = Int[
    6, 6, 6, 4, 9, 9, 3, 12, 12,
    13, 13, 17, 13, 13, 10, 2, 2, 10, 10,
    10, 1, 1, 1, 1, 3, 7, 7, 7, 7,
    7, 7, 7, 7, 14, 16, 15, 5, 16, 16,
    16, 16, 8, 16, 16, 16, 16, 16, 16, 16,
    1]

# oc/crown.f CRCONS 17-group coefficients (DATA WEIBA/WEIBB0/WEIBB1/WEIBC0/WEIBC1/C0/C1).
const OC_WEIBA  = Float32[0,0,0,0,0,0,0,0,0,0,0,0,0,1,1,0,0]
const OC_WEIBB0 = Float32[0.52909,0.25115,0.52909,0.48464,0.08402,0.29964,0.06607,0.25667,0.16601,0.03685,0.25667,0.49085,0.16267,-0.81881,-1.11274,-0.23830,-0.13121]
const OC_WEIBB1 = Float32[1.00677,1.05987,1.00677,1.01272,1.10297,1.05398,1.10705,1.06474,1.08150,1.09499,1.06474,1.01414,1.07340,1.05418,1.12314,1.18016,1.15976]
const OC_WEIBC0 = Float32[-3.48211,0.33383,-3.48211,-2.78353,0.91078,-1.09270,2.04714,0.11729,0.91420,4.01340,0.11729,3.16456,3.28850,-2.36611,2.53316,3.04413,2.59824]
const OC_WEIBC1 = Float32[1.38780,0.63833,1.38780,1.27283,0.45819,0.80687,0.15070,0.61681,0.45768,0.04946,0.61681,0.00000,0.00000,1.20241,0.00000,0.00000,0.00000]
const OC_CRC0   = Float32[7.48846,6.92893,7.48846,7.44422,3.64292,5.12357,6.82187,5.95912,6.14578,6.04928,5.95912,5.48853,6.48494,4.42000,4.12048,4.62512,4.89032]
const OC_CRC1   = Float32[-0.02899,-0.04053,-0.02899,-0.04779,-0.00317,-0.01042,-0.02247,-0.01812,-0.02781,-0.01091,-0.01812,-0.00717,-0.02325,-0.01066,-0.00636,-0.01604,-0.01884]

"""
    crown_ratio_update!(s, ::OregonCoast; fint, crown_sdi) -> s

oc/crown.f CASE DEFAULT — the rank-based Weibull crown-ratio CHANGE for the FVS-native (IORG=0)
trees, run at GRADD-CROWN (simulate.jl) each cycle. IORG=1 trees are skipped (their crown ratio is
already set from the ORGANON CR2 in the growth hook). `crown_sdi` is the pre-growth Reineke SDI
(SDIBC) FVS's SDICAL feeds into RELSDI. LSTART inventory dubbing is NOT here — OC dubs missing
inventory crowns in `oc_organon_prepare!`/`oc/cratet.f` at setup, so this hook is cycling-only.
"""
function crown_ratio_update!(s::StandState, ::OregonCoast; fint::Float32 = 5.0f0, lstart::Bool = false,
                             crown_sdi::Float32 = 0f0, kwargs...)
    p, t, c = s.plot, s.trees, s.calib
    n = t.n
    if n == 0
        # oc/crown.f:123 IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74: an all-dead inventory still dubs the dead records' crowns.
        lstart && t.ndead > 0 && _oc_dead_crown_dub!(s)
        return s
    end
    sdiac = crown_sdi
    nsd = length(p.sp_sdi_def)
    # oc/crown.f:250-273 — PRD and QMDPLT are INVENTORY-POINT quantities (ZRD/XMAXPT from SDICAL+SDICLS,
    # point QMD floored at 1), not stand proxies. They feed the RW/GS logistic and every DUBSCR call.
    _prd, _qmdplt, _ = point_crown_inputs(s; lstart = lstart)
    # ISORT: whole-stand GROWN-DBH descending rank (oc/crown.f:183 — ISORT(IND(JJ))=ITRN−JJ+1, so the
    # largest tree → n, smallest → 1). OC applies DBH growth inline in the hook, so t.dbh is grown.
    isort = crown_isort(s; lstart = lstart)   # shared (crown_init.jl)
    # IORG stashed by the growth hook (op_iorg is the shared ORGANON per-tree flag). A tree beyond the
    # stashed length (fresh regen added after the hook) is FVS-native ⇒ treated as IORG=0.
    org_ran = length(c.op_iorg) >= 1   # slot-indexed IORG (stale beyond the last DGDRIV ITRN, see organon_hook.jl)
    # oc/crown.f DO 70 ISPC … I=IND1(I3): species-major (the RANN d≤0 draw follows this order).
    cur_year = current_cycle_year(s)   # oc/crown.f:150-171 CRNMULT block overwrites CRNMLT/DLOW/DHI per species
    @inbounds for i in species_major_order(s)
        # oc/crown.f DO 60 I3=I1,I2 visits EVERY record of ITRN, including one whose PROB MORTS/UPDATE just took to 0 this cycle — its crown
        # still changes and prints in FVS_TreeList. MEASURED FVSoc_tiered 645182389126144 plant_cal TIMEINT 10: planted RC ES020066-75
        # (TPA → 0 in 2038-48) PctCr 68-73 live vs the unchanged 75-81 when skipped.
        (lstart && t.tpa[i] <= 0f0) && continue
        sp = Int(t.species[i]); (sp < 1 || sp > 50) && continue
        (lstart && t.crown_pct[i] > 0) && continue        # oc/crown.f:228 keep the inventory crown
        dbg_any(s) && dbg_crow!(s, i)
        iorg = org_ran && i <= length(c.op_iorg) && c.op_iorg[i] == 1
        # Cycling: the IORG=1 crown is written straight from CR2 in the growth hook, so the record is done.
        # At LSTART the hook has not run: oc/crown.f:281 still takes the ORGANON CR2 for a MISSING crown.
        icr = Int(t.crown_pct[i])
        # trees the growth hook processed (slots 1..length(op_mortexp)) already carry CR2 in crown_pct; trees ESTAB added
        # after it fall through with the STALE slot IORG and CR2=0 (oc/crown.f:281-288, execute2.f:210).
        # (A cycle that triples has done nothing inline: there the crown comes from CR2 below, for the copies too.)
        iorg && !lstart && dbg_any(s) && i <= length(c.op_mortexp) && i <= length(c.oc_cr0) &&
            dbg_crown_org!(s, i, get(get(dbg_saved(s), :oc_cr2, Dict{Int,Float32}()), i, 0f0), Int(c.oc_cr0[i]), lstart)
        (iorg && !lstart && i <= length(c.op_mortexp) && oc_inline(s)) && continue
        d = t.dbh[i]; h = t.height[i]
        pt = Int(t.plot_id[i]); prd = _prd(pt); qmdplt = _qmdplt(pt)
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart)
        inband = cdlow <= d <= cdhi                       # oc/crown.f `.GE. DLOW .AND. .LE. DHI`
        # oc/crown.f:277 — d<1" at LSTART routes to statement 58 (ca/dubscr.f, which FVSoc links verbatim:
        # bin/FVSoc_CmakeDir/FVSoc_sourceList.txt:71 `../../ca/dubscr.f`), NOT the Weibull path.
        if d < 1f0 && lstart
            icr != 0 && continue                          # oc/crown.f:409 IF(ICR.NE.0) GO TO 60
            cr = _ca_dubscr(s.rng, sp, d, h, p.basal_area, prd, qmdplt, s)
            dbg_any(s) && dbg_crown_dub!(s, i, cr)
            icri = trunc(Int, cr * 100f0 + 0.5f0)
            inband && (icri = trunc(Int, Float32(icri) * cmult))          # oc/crown.f:415-417 DUBSCR band
            icri > 95 && (icri = 95)
            (!s.control.lorganon && icri < 10 && cmult == 1f0) && (icri = 10)   # oc/crown.f:429-431 — ORGOFF only
            icri < 1 && (icri = 1)
            t.crown_pct[i] = Int32(icri)
            continue
        end
        grp = OC_CROWN_IMAP[sp]
        relsdi = (sp <= nsd && p.sp_sdi_def[sp] > 0f0) ? sdiac / p.sp_sdi_def[sp] : 1f0
        relsdi > 1.5f0 && (relsdi = 1.5f0)
        acrnew = OC_CRC0[grp] + OC_CRC1[grp] * relsdi * 100f0
        local crnew::Float32
        local chg::Float32 = 0f0
        if iorg                                           # ORGANON crown (oc/crown.f:281-288) — LSTART only
            cr2 = organon_cr2_slot(c, i, (lstart || i <= length(c.op_mortexp)) && i <= length(c.op_cr2))   # COMMON CR2 beyond the stash
            dbg_any(s) && dbg_crown_org!(s, i, cr2, icr, lstart)
            crnew = round(cr2 * 100f0, RoundNearestTiesAway)   # ANINT(CR2*100)
            chg = crnew - Float32(icr)
        elseif sp == 23 || sp == 50                       # RW/GS logistic (oc/crown.f CASE(23,50))
            hdr = d > 0f0 ? h * 12f0 / d : 1f0
            xl = -1.021064f0 + 0.309296f0 * flog(max(hdr, 1f-6)) + 0.869720f0 * prd -
                 0.116274f0 * (d / qmdplt)
            x = 1f0 / (1f0 + fexp(xl))
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crnew = x * 10f0 * 10f0                       # CASE(23,50): CRNEW = X*10, then ×10
            dbg_any(s) && (dbg_crown_rw!(s, i, prd, qmdplt); dbg_crown_x!(s, i, x, x * 10f0, icr, lstart))
        else
            A = OC_WEIBA[grp]
            B = OC_WEIBB0[grp] + OC_WEIBB1[grp] * acrnew; B < 3f0 && (B = 3f0)
            C = OC_WEIBC0[grp] + OC_WEIBC1[grp] * acrnew; C < 2f0 && (C = 2f0)
            scale = 1.5f0 - relsdi                        # oc/crown.f:312 (OC form, NOT RELDEN)
            scale > 1f0 && (scale = 1f0); scale < 0.30f0 && (scale = 0.30f0)
            x = d > 0f0 ? (Float32(isort[i]) / Float32(n)) * scale : rann!(s.rng) * scale   # RANN path (d=0)
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crn = A + B * fpow(-flog(1f0 - x), 1f0 / C); crnew = crn * 10f0   # oc/crown.f (-1.0*ALOG(1-X))**(1.0/C): powf
            dbg_any(s) && dbg_crown_x!(s, i, x, crn, icr, lstart)
        end
        iorg || dbg_any(s) && dbg_crown_tree!(s, i, crnew, icr, cmult, inband, lstart, fint)
        if !iorg && !(lstart || icr == 0)                 # ±1%/yr limit (crown.f:346-349)
            chg = crnew - Float32(icr)
            pdifpy = chg / Float32(icr) / fint
            pdifpy > 0.01f0 && (chg = Float32(icr) * 0.01f0 * fint)
            pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint)
        end
        # statement 41 — CRNEW = ICR + CHG·CRNMLT in the DLOW/DHI band, else ICR + CHG (oc/crown.f:353-358). Reached by
        # fallthrough from the ±1%/yr block AND by the ORGANON `GO TO 41`; the LSTART / ICR=0 paths jump straight to 9052.
        if iorg || !(lstart || icr == 0)
            crnew = Float32(icr) + (inband ? chg * cmult : chg)
        end
        icri = trunc(Int, crnew + 0.5f0)                  # 9052
        ((lstart || icr == 0) && inband) && (icri = trunc(Int, Float32(icri) * cmult))   # oc/crown.f:360-363
        if !(lstart || icr == 0)                          # CRMAX cap (crown.f:368-380), cycling ICR>0
            htg = t.ht_growth[i]
            crln = h * Float32(icr) / 100f0
            crmax = (crln + htg) / (h + htg) * 100f0
            Float32(icri) > crmax && (icri = trunc(Int, crmax + 0.5f0))
            (!s.control.lorganon && !iorg && icri < 10 && cmult == 1f0) && (icri = trunc(Int, crmax + 0.5f0))   # oc/crown.f:385-387 (ORGOFF)
        end
        lstart && (icri = topkill_icri(t, i, icri))   # crown.f stmt 55 (crown_init.jl)
        icri > 95 && (icri = 95)                          # statement 59
        (!s.control.lorganon && !iorg && icri < 10 && cmult == 1f0) && (icri = 10)   # oc/crown.f:429-431 — ORGOFF only
        icri < 1 && (icri = 1)
        t.crown_pct[i] = Int32(icri)
    end
    lstart && t.ndead > 0 && _oc_dead_crown_dub!(s)
    return s
end

# oc/crown.f DO 79 (:448) — cycle-0 dead-record DUBSCR with the record's own point PRD/QMDPLT.
function _oc_dead_crown_dub!(s::StandState)
    t = s.trees
    _prd, _qmdplt, _ = point_crown_inputs(s; lstart = true)
    dub_dead_crowns!(s) do i
        pt = Int(t.plot_id[i])
        icri_round(_ca_dubscr(s.rng, Int(t.species[i]), t.dbh[i], t.height[i], s.plot.basal_area,
                              _prd(pt), _qmdplt(pt), s))
    end
    return s
end
