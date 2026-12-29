# =============================================================================
# organon_hook.jl — OC (Oregon Coast) ORGANON live growth hook + StandState copy-back (chunk C7).
#
# Wires the validated ORGANON EXECUTE/GROW orchestration (`organon_execute_swo`, C7 sub-step 1)
# into the shared per-cycle engine, and copies its outputs back into the `StandState` tree records
# at their FVS sites:
#   • DG  → t.diam_growth  = oc_organon_dg  (oc/dgdriv.f:536-557; the shared apply-loop then grows
#                                            the outside-bark DBH by DG/oc_bratio — DBH += ~DGRO)
#   • HTG → t.ht_growth    = HGRO           (oc/htgf.f:96, SCALE·XHT·HGRO·EXP(HTCON) = HGRO defaults)
#   • CR  → t.crown_pct    = ANINT(CR2·100) (oc/crown.f:282)
#   • MORT→ t.tpa         −= MORTEXP·(FINT/5) (oc/morts.f:499)
#
# STATUS (C7 sub-step 2 — StandState apply): `organon_apply_growth!` runs the whole ORGANON growth on
# a `StandState` and applies all four copy-backs for the valid ORGANON trees (IORG=1), bit-exact vs
# FVSoc_clean. `diameter_growth!(::OregonCoast)` drives it. The other trees (IORG=0) grow by
# FVS's own `oc/dgf.f`/`op/dgf.f` equations in the same pass.
#
# MSDI sourcing: the ORGANON max-SDI RVARS(3..5) (=815 on ocmin) is a per-stand ORGANON input;
# with `msdi` 0 SUBMAX takes its built-in value A1.
# =============================================================================

"""
    organon_dgdriv_bare!(s)

{oc,op}/dgdriv.f:129-132 (cycling only; LSTART jumps to 100 first): with no tree records "ASSUME THIS RUN IS GOING TO BE
A BARE GROUND PLANT FROM THIS POINT FORWARD" — INDS(4)=1 (even-aged) and INDS(11)=1 (overstory removed). Nothing resets
INDS(11) after grinit.f, so from then on OSTORY makes every EXECUTE re-run SUBMAX (execute2.f:327-331). MEASURED FVSop_up
(rw.db stand, THINDBH 2008 clearcut + PLANT DF): INDS(11)=1 at every later DGDRIV.
"""
function organon_dgdriv_bare!(s::StandState)
    if s.trees.n == 0
        s.control.org_inds[4] = Int32(1); s.control.org_inds[11] = Int32(1)
    end
    return s
end

"execute2.f:327-328 `OSTORY .OR. INGRO .OR. B6THIN` (INDS(11..13)): SUBMAX re-runs every cycle, not only at CYCLG ≤ 0."
organon_resubmax(s::StandState) = (i = s.control.org_inds; i[11] == 1 || i[12] == 1 || i[13] == 1)

"""
    organon_thin_update!(th, ba, cyclg) -> th

oc|op/dgdriv.f:304-327 "MANAGE THE THINNING VARIABLES": with OLDBA (grincr.f:293, pre-CUTS BA, th[12]) above the current
BA, shift YST/BART down one slot and set YST(1)=(CYCLG-1)*5, BART(1)=OLDBA-ATBA, BABT=OLDBA. Once per cycle (th[13]).
The test reads the CURRENT BA (COMCUP's DENSE, comcup.f:139, refreshes it after a PROB<=1E-5 deletion), BART(1) the ATBA
saved right after CUTS (grincr.f:320, before COMCUP). MEASURED FVSop_up dense DF/WH plantation ICYC 7: OLDBA 295.367371 >
BA 295.367340 (COMCUP dropped stubs) ⇒ the thin is booked with BART(1)=0 (ATBA=OLDBA, no cut) — jl had BART(1)=3.05E-5
⇒ HG_THIN 0.99999946.
"""
function organon_thin_update!(th::Vector{Float32}, ba::Float32, cyclg::Int; atba::Float32 = ba)
    if th[13] != Float32(cyclg) + 1f0 && th[12] > ba
        @inbounds for i in 5:-1:2
            th[i] = th[i-1]; th[5+i] = th[5+i-1]
        end
        th[1] = Float32((cyclg - 1) * 5)
        th[6] = th[12] - atba
        th[11] = th[12]
    end
    th[13] = Float32(cyclg) + 1f0
    return th
end

"{oc,op}/sitset.f:322-329 RVARS(1:5) = SITEAR and SDIDEF of the ORGANON site / max-SDI species."
_organon_rvars_sitset(s::StandState, ::OregonCoast) =
    (p = s.plot; Float32[p.sp_site_index[7], p.sp_site_index[18], p.sp_sdi_def[7], p.sp_sdi_def[4], p.sp_sdi_def[18]])
"The RVARS(1:5) setup_growth! latched (a hook called without it loads them from the plot)."
organon_rvars(s::StandState) =
    length(s.calib.organon_rvars) == 5 ? s.calib.organon_rvars : _organon_rvars_sitset(s, s.variant)

"organon/execute2.f SI_1/SI_2 = SITE_1−4.5 / SITE_2−4.5 for OC (DF site sp 7, PP site sp 18)."
@inline function _oc_organon_si(s::StandState)
    site1, site2 = organon_rvars(s)
    # organon/execute2.f:262-267 VERSION=1 SI conversion (mirrors site_setup!/C2)
    if site1 <= 0f0 && site2 > 0f0
        site1 = 1.062934f0*site2
    elseif site2 <= 0f0
        site2 = 0.940792f0*site1
    end
    return site1 - 4.5f0, site2 - 4.5f0
end

# UPDATE (update.f:65-67,115) + the IORG=1 CROWN (oc/crown.f) of one record, applied inline by `organon_apply_growth!` and redone
# by `organon_ffert_update!` when FFERT changed DG/HTG. `dg` is the YR-basis DG, `d0`/`h_old`/`nh0`/`icr_old` the pre-UPDATE
# DBH/HT/NORMHT/ICR, `bark` = oc_bratio(D_start), `dbh_direct` REGENT's own DBH(K) (oc/regent.f:285-345) or nothing.
@inline function _oc_update_record!(s::StandState, i::Int, sp::Int, d0::Float32, h_old::Float32, nh0::Int32, icr_old32::Int32,
                                    bark::Float32, dg::Float32, htg::Float32, dbh_direct::Union{Nothing,Float32},
                                    crnew_org::Float32, orgcrown::Bool, fint::Float32)
    t = s.trees
    yrscale = fint/5f0                               # SCALE=FINT/YR, YR=5 for the ORGANON variants
    t.ht_growth[i] = htg
    t.height[i] = h_old + htg
    t.diam_growth[i] = dg            # YR-basis DG: MORTS reads it so (morts.f:210 G=(DG/BARK)*(FINT/5)); gradd_dg_scale! rescales it after MORTS
    # gradd.f:67-90 (FINT≠YR): DG → FINT basis, BARK=BRATIO(D,HT) at the pre-UPDATE D — the value UPDATE then adds to DBH.
    dg_upd = dg
    if fint != 5f0
        if dg > 0f0
            ddsf = (dg * (2f0 * bark * d0 + dg)) * yrscale
            dg_upd = sqrt((d0 * bark)^2 + ddsf) - bark * d0
        else
            dg_upd = 0f0
        end
    end
    t.dbh[i] = dbh_direct === nothing ? d0 + dg_upd/bark : dbh_direct     # update.f:115 DBH=DBH+DG/BRATIO
    if orgcrown && icr_old32 >= 0      # (a negative ICR is an insect model's own crown, which crown.f:229-236 keeps)
        # oc/crown.f:281-288,368-380,426-433 for an IORG=1 tree: CRNEW=ANINT(CR2·100), CHG=CRNEW-ICR, CRNEW=ICR+CHG, ICRI=INT(CRNEW+.5), then
        # (ICR>0) the CRMAX cap CRMAX=(HT·ICR/100+HTG)/(HT+HTG)·100 on the UPDATEd HT, ICRI>CRMAX ⇒ INT(CRMAX+.5) — ORGANON trees included —
        # then ICRI ≤ 95 and ≥ 1 (LORGANON=.TRUE. ⇒ no <10 bump). MEASURED FVSoc_tiered 645182389126144 econ MA 2033: ICR 1,
        # CR2 0.02507 ⇒ ICRI 3, HT 7.954158, HTG 0.12111 ⇒ CRMAX 2.4846 ⇒ ICRI 2 live (jl wrote 3).
        # CRNMULT (oc/crown.f:353-363): in the DLOW/DHI band on the UPDATEd DBH, CRNEW = ICR + CHG·CRNMLT, and an ICR=0
        # record's ICRI is then ×CRNMLT (9052). Computed here, after the DBH update above it in FVS order.
        icr_old = Int(icr_old32)
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, current_cycle_year(s))
        inband = cdlow <= t.dbh[i] <= cdhi
        chg_o = crnew_org - Float32(icr_old)
        icri = trunc(Int, (Float32(icr_old) + (inband ? chg_o * cmult : chg_o)) + 0.5f0)
        (icr_old == 0 && inband) && (icri = trunc(Int, Float32(icri) * cmult))
        if icr_old != 0
            crln = t.height[i] * Float32(icr_old) / 100f0
            crmax = (crln + htg) / (t.height[i] + htg) * 100f0
            Float32(icri) > crmax && (icri = trunc(Int, crmax + 0.5f0))
        end
        icri > 95 && (icri = 95); icri < 1 && (icri = 1)
        t.crown_pct[i] = Int32(icri)
    end
    # Broken/dead-top trees: grow the NORMAL (NORMHT) height by the same increment as the standing
    # height (update.f:65-67 `NORMHT=INT(REAL(NORMHT)+(HTG*100.+.5))`; op order matched exactly).
    t.norm_ht[i] = nh0 > 0 ? trunc(Int32, Float32(nh0) + (htg*100f0 + 0.5f0)) : nh0
    return nothing
end

"""
    organon_ffert_update!(s, fint)

FFERT (base/ffert.f:148-166) runs in GRINCR after MORTS/TRIPLE (grincr.f:574) and changes DG/HTG on the pre-UPDATE records;
GRADD's UPDATE (gradd.f:180) and CROWN (:250) then apply them. OC applied UPDATE and the IORG=1 crown inline in the DG
driver (`organon_apply_growth!`), so after FFERT rewrote `diam_growth`/`ht_growth` each record is re-applied from the
cycle-start stash (oc_dbh0/oc_ht0/oc_nh0/oc_cr0, REGENT's direct DBH kept) with the fertilized increments. In a cycle that
triples nothing is applied inline (`oc_inline`).
"""
function organon_ffert_update!(s::StandState, fint::Float32)
    t = s.trees; c = s.calib
    (length(c.oc_dbh0) == t.n && length(c.oc_direct) == t.n) || return s
    c.oc_pest == 1 && return s                                        # GRADD's insect models run next, on the pre-UPDATE records
    _oc_redo_update!(s, fint)
    return s
end

"UPDATE and CROWN of every record from the stash and the present DG/HTG, whose basis is `fint` years (5 when gradd.f:79 has scaled them)."
function _oc_redo_update!(s::StandState, fint::Float32)
    t = s.trees; c = s.calib; orgran = c.op_org_ran
    @inbounds for i in 1:t.n
        d0 = c.oc_dbh0[i]; d0 <= 0f0 && continue                      # ffert.f:151 D ≤ 0 skipped (inline loop too)
        sp = Int(t.species[i])
        direct = c.oc_direct[i]
        _oc_update_record!(s, i, sp, d0, reinterpret(Float32, c.oc_ht0[i]), c.oc_nh0[i], c.oc_cr0[i], oc_bratio(sp, d0),
                           t.diam_growth[i], t.ht_growth[i], direct ? d0 : nothing, c.oc_crnew[i],
                           orgran && i <= length(c.op_iorg) && c.op_iorg[i] == 1, fint)
    end
    return s
end

"""
    oc_pest_stage!(f, s, fint)

Runs `f`, a GRADD stage of the insect or rust models (gradd.f:63-126). They read DBH, HT, NORMHT and ICR before UPDATE and change DG, HTG,
HT, NORMHT and ICR. OC has already applied UPDATE and the ORGANON crown, so `f` gets the cycle-start values back, what it leaves becomes the
stash, and UPDATE and CROWN are redone from it: here, or by `_oc_with_pre_dims` when the fire model's pass is under way.
"""
function oc_pest_stage!(f, s::StandState, fint::Float32)
    t = s.trees; c = s.calib; n = t.n
    (s.variant isa OregonCoast && length(c.oc_dbh0) == n && length(c.oc_direct) == n) || return f()
    @inbounds for i in 1:n
        c.oc_pre || (t.dbh[i] = c.oc_dbh0[i]; t.height[i] = reinterpret(Float32, c.oc_ht0[i]); t.crown_pct[i] = c.oc_cr0[i])
        c.oc_dbh0[i] > 0f0 && (t.norm_ht[i] = c.oc_nh0[i])
    end
    c.oc_pest = 1
    r = f()
    @inbounds for i in 1:n
        c.oc_dbh0[i] = t.dbh[i]; c.oc_ht0[i] = reinterpret(Int32, t.height[i]); c.oc_cr0[i] = t.crown_pct[i]; c.oc_nh0[i] = t.norm_ht[i]
    end
    c.oc_pest = c.oc_pre ? 2 : 0
    c.oc_pre || _oc_redo_update!(s, s.control.gradd_dg_done ? 5f0 : fint)
    return r
end

"""
    oc_inline(s) -> Bool

Did `organon_apply_growth!` grow the records in the DG driver (true), with the dimensions before in `oc_dbh0` and the like? In a cycle
that triples it only sets DG; HTGF, REGENT, TRIPLE, UPDATE and CROWN follow in FVS's order, as in every other variant.
"""
oc_inline(s::StandState) = !isempty(s.calib.oc_dbh0)

"oc/htgf.f:93-266 for one record: TEMHTG, its height growth after MISHGF and before the size cap. `hgro` counts where `org` (IORG=1)."
@inline function _oc_htgf(s::StandState, i::Int, sp::Int, d0::Float32, h_old::Float32, dg::Float32, bark::Float32, org::Bool,
                          hgro::Float32, yrscale::Float32)
    t = s.trees
    # HEIGHT (oc/htgf.f): ORGANON HGRO for IORG=1 (htgf.f:93-100 SCALE·XHT·HGRO·EXP(HTCON)); FVS-native HTGF
    # otherwise; then ×MISHGF for every record (htgf.f:266).
    mhg = mis_hg_mult(s, i)
    xht = active_multiplier(s.control, :htg, sp, current_cycle_year(s))   # oc/htgf.f:70,80 MULTS(2)→XHT=XHMULT(ISPC) (HTGMULT)
    # EXP(HTCON(ISPC)) (oc/htgf.f:96,256): HTCONS (htgf.f:323-326) sets HTCON=0, +ALOG(HCOR2) under READCORH (LHCOR2,
    # HCOR2>0). OC has no large-tree height self-calibration, so EXP(HTCON)=1 exactly unless READCORH is in effect.
    ehtcon = (s.control.htg_cor2_on && s.control.htg_cor2[sp] > 0f0) ? fexp(flog(s.control.htg_cor2[sp])) : 1f0
    dbg(s, "HTGF") && dbg_oc_htgf_note!(s, _OcHtgf((i, sp, d0, h_old, dg, Int(t.crown_pct[i]), bark, org, hgro, yrscale)))
    org && return (yrscale * xht * hgro * ehtcon) * mhg   # htgf.f:96 HTG=SCALE*XHT*HGRO*EXP(HTCON), SCALE=FINT/YR; then ×MISHGF
    pt = Int(t.plot_id[i])
    pccf = (1 <= pt <= length(s.density.point_ccf)) ? s.density.point_ccf[pt] : 0f0
    si = s.plot.sp_site_index[sp]
    return (yrscale * xht * oc_htgf_native(sp, h_old, t.crown_pct[i], s.plot.avg_height, pccf, si;
                                           ifor = Int(s.plot.forest_idx), d = d0, dg = dg, bark = bark) * ehtcon) * mhg   # htgf.f:256 SCALE·XHT·HTG·EXP(HTCON)
end

"""
oc/regent.f:157-370 for one record, or a copy of it, with D < XMAX(sp), valid ORGANON trees (`org`) included: the small-tree height
(SMHTGF·CON, blended by XWT with HTG(K) = `htg`; XWT=1 for IORG=1 so the ORGANON HTG stands), the 0.1-ft floor and SIZCAP(4); then, for
D < DGMIN(sp), the HTDBH-curve diameter step (oc_regent_dg) from DG(K) = `dg`. Returns HTG(K), DG(K) and DBH(K) or nothing.
"""
@inline function _oc_regent(s::StandState, i::Int, sp::Int, d0::Float32, h_old::Float32, htg::Float32, dg::Float32, bark::Float32,
                            org::Bool, yrscale::Float32, fint::Float32, zz::Float32 = 0f0)
    t = s.trees; sizcap = s.control.sp_size_cap
    if !org
        htg = oc_regent_htg(sp, d0, h_old, t.crown_pct[i], t.crown_ratio[i],
                            s.plot.basal_area, s.plot.avg_height, s.plot.sp_site_index[sp], s.calib.htg_cor_small[sp], htg, yrscale,
                            active_multiplier(s.control, :regh, sp, current_cycle_year(s)), zz; rhcon = _rhcon(s, sp))   # regent.f:121,164 XRHGRO
    end
    htg < 0.1f0 && (htg = 0.1f0)
    if (h_old + htg) > sizcap[sp, 4]
        htg = sizcap[sp, 4] - h_old
        htg < 0.1f0 && (htg = 0.1f0)
    end
    d0 < OC_REG_DGMIN[sp] || return htg, dg, nothing
    dg, dbh_direct = oc_regent_dg(sp, d0, h_old, htg, bark, dg, 5f0/fint, org, sizcap,
                                  active_multiplier(s.control, :regd, sp, current_cycle_year(s)),
                                  (ht_calibrated(s, sp) && h_old + htg > 4.5f0) ?
                                      calibrated_dk_dkk(s, sp, d0, h_old, h_old + htg) : nothing)   # regent.f:122,165 XRDGRO
    return htg, dg, dbh_direct
end

"""
    organon_apply_growth!(s; msdi=0f0, cyclg=0) -> OrganonGrowth

Run the ORGANON SWO per-cycle growth on the `StandState` and copy the results into the tree records
for the valid ORGANON trees (IORG=1): grow DBH by the bark-consistent `DG/oc_bratio`, HT by `HGRO`,
set crown `ANINT(CR2·100)`, and reduce TPA by `MORTEXP·(FINT/5)`. Returns the `OrganonGrowth` for
inspection. Deterministic (DGSD=0). Non-ORGANON records are left unchanged (see file header).

With `tripling` (NUMTRIP) it sets DG of the records and of their copies and keeps ORGANON's HGRO, CR2 and MORTEXP; `height_growth!`,
`small_tree_growth!`, the UPDATE loop and `crown_ratio_update!` do the rest. The second result is the copies' stash, or nothing.
"""
organon_apply_growth!(s::StandState; kwargs...) = _organon_apply_growth!(s; kwargs...)[1]
function _organon_apply_growth!(s::StandState; msdi::Float32 = 0f0, cyclg::Int = 0, tripling::Bool = false,
                                fint::Float32 = 5f0, msdi2::Float32 = msdi, msdi3::Float32 = msdi)
    t = s.trees
    # oc/dgdriv.f:494-513 COR/HCOR attenuation toward the LSTART calibration goal WCI (shared with OP). DGF below reads
    # COR (CONSPP=DGCON+COR); REGENT reads HCOR. Inert (0) when no species calibrated.
    dgdriv_attenuate_cor!(s, Float32(current_cycle_year(s) - Int(s.control.cycle_year[1])), fint)
    # oc/dgdriv.f: DGF runs for EVERY tree (WK2 = FVS-native ln DDS), on the ORIGINAL DBH, BEFORE any
    # growth is applied. Then the ORGANON EXECUTE overwrites WK2 for the valid ORGANON trees (IORG=1).
    dbg_any(s) ? rpt_quiet(() -> oc_dgcons!(s), s) : oc_dgcons!(s)   # (Fortran runs DGCONS in CRATET only)  # per-species DGCON (site constants)
    dgf!(s, s.variant)                               # WK2 = FVS-native ln(DDS) for all trees
    wk2 = view(s.scratch.wk, 2, :)
    buf = build_organon_buffer!(s)                   # IORG gate + ORGANON input buffer (original DBH)
    si_1, si_2 = _oc_organon_si(s)
    isp_fvs = Int[Int(t.species[i]) for i in 1:t.n]
    # ACALIB(1,1..18) from setup PREPARE (oc_organon_prepare!) — HTGRO2's minor-species height
    # calibration (organon/htgrowth.f:235-236). Inert (1.0) on FVS/FIA inventory unless a minor
    # ORGANON species had ≥2 measured-height trees; HTGRO1 (big-6) ignores it (htgrowth.f:56).
    # execute2.f:231-252 CALIB = the cycle-decayed ACALIB (CALH/CALD on): row 1 → HTGRO2, row 3 → DIAMGRO_RUN.
    # oc/dgdriv.f:304-327 sits after the big-6 gate (:259 GO TO 261) and the ORGOFF exit (:172 GO TO 262): a cycle in which
    # ORGANON does not run (no big-6, or no records at all after a clearcut) records no thinning.
    th = buf.runs ? organon_thin_update!(s.calib.organon_thin, s.plot.basal_area, cyclg; atba = s.plot.at_ba) : s.calib.organon_thin
    cal = organon_calib_schedule(s.calib.organon_acalib, cyclg; inds = s.control.org_inds)
    calib1 = Float32[cal[1, g] for g in 1:18]
    calib3 = Float32[cal[3, g] for g in 1:18]
    # ORGANON growth (only when a big-6 tree exists); else the whole stand is FVS-native.
    # execute2.f:153-162 EDIT_RUN: an input error stops EXECUTE before it writes anything ⇒ the stale /ORGANON/ outputs.
    stage, bhage = organon_dgdriv_ages(s)
    err = buf.runs && organon_edit_run_error(buf, Int32[oc_spgroup_swo(buf.species[i]) for i in 1:buf.ntrees], 5;
              even = s.control.org_inds[4] == 1, stage = stage, bhage = bhage, babt = th[11], bart = view(th, 6:10),
              yst = view(th, 1:5), thin = s.control.org_inds[7] == 1 || th[11] > 0f0, cyclg = cyclg,
              site_1 = organon_rvars(s)[1], site_2 = organon_rvars(s)[2], msdi_1 = msdi, msdi_2 = msdi2,
              msdi_3 = msdi3, acalib = s.calib.organon_acalib)
    g = (buf.runs && !err) ? organon_execute_swo(buf, isp_fvs; si_1=si_1, si_2=si_2,
                       msdi_1=msdi, msdi_2=msdi2, msdi_3=msdi3, cyclg=cyclg, calib1=calib1, calib3=calib3,
                       stor=s.calib.organon_stor, babt=th[11], bart=th[6:10], yt=th[1:5],
                       mort=s.control.org_inds[9] == 1, resubmax=organon_resubmax(s)) : nothing   # MORT = INDS(9) (execute2.f:116)
    organon_common_store!(s.calib, g, t.n; ran = g !== nothing, nobig6 = !buf.runs && s.control.lorganon)
    (g !== nothing && _ev_wants_org(s)) &&
        ev_organon_sog!(s, buf, g.spgrp, oc_crnclo(g.spgrp, buf.dbh1, buf.ht1or, buf.cr1, buf.expan1, buf.ntrees), 5)
    err && (g = organon_common_growth(s.calib, buf, isp_fvs, oc_organon_dds))
    D = dbg(s, "DGDRIV"); dgd = D ? zeros(Float32, t.n) : Float32[]; wkd = D ? zeros(Float32, t.n) : Float32[]
    dbd = D ? Float32[t.dbh[i] for i in 1:t.n] : Float32[]; htd = D ? Float32[t.height[i] for i in 1:t.n] : Float32[]
    D && dbg_mdg_hold!(s)
    D && dbg_organon_dgdriv!(s, buf, wk2, stage, bhage, cyclg, th, err, oc_organon_dds, 1)
    fscale = fint/5f0
    yrscale = fint/5f0                               # SCALE=FINT/YR (htgf.f:63, regent.f:197), YR=5 for the ORGANON variants
    # oc/dgdriv.f:463 CALL CLGMULT(WK4) ⇒ :536 DDS=EXP(WK2+XDGROW)·WK4 for EVERY tree (ORGANON-folded or native).
    s.climate === nothing || clim_acts!(s, 2803)            # CLGMULT's GROWMULT cards (clgmult.f:36-49), before growth
    cw = climate_growth_wk4!(s, Float32(current_cycle_year(s)) + fint / 2f0)
    dbg_any(s) && _tr_clgmult(s, Float32(current_cycle_year(s)) + Float32(fint) / 2f0, cw)
    _misdg = _dm_effects_on(s)                       # oc/dgdriv.f:562 MISDGF (misintoc.f DGPDMR)
    _mmaxsp = _mis_tables(s.variant)[4]
    _mdgp = _misdg ? _mis_dgp(s) : _mis_tables(s.variant)[2]   # misdgf.f:98-148 MISTGMOD folded at the cycle's first MISDGF
    sizcap = s.control.sp_size_cap
    stash, corr, pvmlt, vmlt = organon_trip_stash(s, tripling)
    trip = stash !== nothing; n0 = trip ? 0 : t.n
    # a DGSTDEV card: all of DGDRIV's draws, then REGENT's (none lie between); with tripling REGENT draws in `small_tree_growth!`
    frm = trip ? nothing : organon_dgscor!(i -> buf.iorg[i] == 1 && g !== nothing ? g.dds[i] : wk2[i], s, corr, pvmlt, vmlt)
    zz = trip ? nothing : organon_zzran!(s, false, OC_REG_XMAX)
    dbh0 = s.calib.oc_dbh0; resize!(dbh0, n0)
    ht0 = s.calib.oc_ht0; cr0 = s.calib.oc_cr0; resize!(ht0, n0); resize!(cr0, n0)
    @inbounds for i in 1:n0; ht0[i] = reinterpret(Int32, t.height[i]); cr0[i] = t.crown_pct[i]; end   # FFE reads PRE-growth HT/ICR
    s.calib.oc_cr0_cycle = trip ? Int32(-1) : s.control.cycle         # ORGVOLS VOLS (UPDATE) reads this cycle-start ICR too (organon_orgvol.jl)
    @inbounds for i in 1:n0; dbh0[i] = t.dbh[i]; end
    tr = dbg(s, "REGENT"); tr && (oc_rg_start!(s); _mrep(s).e[:oc_zz] = zz)
    nh0 = s.calib.oc_nh0; crn = s.calib.oc_crnew; dir = s.calib.oc_direct
    resize!(nh0, n0); resize!(crn, n0); resize!(dir, n0)
    @inbounds for i in 1:t.n
        d0 = t.dbh[i]
        if d0 <= 0f0
            trip && (t.diam_growth[i] = stash.dgU[i] = stash.dgL[i] = stash.rnU[i] = stash.rnL[i] = 0f0)
            continue
        end
        sp = isp_fvs[i]
        iorg = buf.iorg[i] == 1
        # DIAMETER: DDS from ORGANON (IORG=1) or the FVS-native DGF (IORG=0); both → DG via the shared
        # sqrt path, DBH grows outside-bark by DG/BARK (oc/dgdriv.f:536-557, update.f).
        dds = (iorg && g !== nothing) ? g.dds[i] : wk2[i]
        # oc/dgdriv.f:536-570: DDS=EXP(WK2+XDGROW)·WK4 (XDGROW=ALOG(XDMULT), the BAIMULT keyword), DG, ×MISDGF (dwarf
        # mistletoe, START-of-cycle DMR), then DGBND (oc/dgbnd.f: the SIZCAP cap only, no DGMAX envelope).
        xdgrow = flog(active_multiplier(s.control, :bai, sp, current_cycle_year(s)))
        if trip                          # label 30, then HTGF, REGENT and the rest in their own places
            organon_trip_dg!(s, stash, i, sp, d0 * oc_bratio(sp, d0), fexp(dds + xdgrow) * (cw === nothing ? 1f0 : cw[i]), corr, pvmlt, vmlt,
                             _misdg, _misdg ? ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i])) : 1f0) do g
                (d0 + g) > sizcap[sp, 1] && sizcap[sp, 3] < 1.5f0 ? max(sizcap[sp, 1] - d0, 0.01f0) : g
            end
            D && (dgd[i] = t.diam_growth[i]; wkd[i] = dds)
            continue
        end
        dg = oc_organon_dg(sp, d0, dds + xdgrow, cw === nothing ? 1f0 : cw[i], frm === nothing ? 1f0 : frm[i])
        _misdg && (dg *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))
        if (d0 + dg) > sizcap[sp, 1] && sizcap[sp, 3] < 1.5f0
            dg = sizcap[sp, 1] - d0
            dg < 0.01f0 && (dg = 0.01f0)
        end
        D && (dgd[i] = dg; wkd[i] = dds)
        bark = oc_bratio(sp, d0)
        dbh_direct = nothing
        t.vol_bark[i] = bark             # BRATIO(D_start) for CFTOPK/BFTOPK (vols.f:150); the shared
                                         # apply-loop skips OC so this pre-growth value survives.
        org = iorg && g !== nothing
        h_old = t.height[i]
        htg = _oc_htgf(s, i, sp, d0, h_old, dg, bark, org, org ? g.hgro[i] : 0f0, yrscale)
        crnew_org = 0f0                  # ANINT(CR2·100) of a valid-ORGANON tree (oc/crown.f:282), finished after the height is known (below)
        if org
            crnew_org = round(g.cr2[i]*100f0, RoundNearestTiesAway)
            dbg_any(s) && (get!(() -> Dict{Int,Float32}(), dbg_saved(s), :oc_cr2)[i] = g.cr2[i])   # crown.f's ORG CROWN line
        end
        htg = htgf_cap(htg, h_old, sizcap[sp, 4])   # oc/htgf.f:267-274 TEMHTG, then SIZCAP(ISPC,4) on HTG(I)
        if 1 <= sp <= 50 && d0 < OC_REG_XMAX[sp]
            htg0 = htg; dgk0 = dg
            htg, dg, dbh_direct = _oc_regent(s, i, sp, d0, h_old, htg, dg, bark, org, yrscale, fint, zz === nothing ? 0f0 : zz[1, i])
            tr && oc_rg_keep!(s, i, d0, h_old, htg0, dgk0, htg, dg, something(dbh_direct, d0), org, true)
        elseif tr; oc_rg_keep!(s, i, d0, h_old, htg, dg, htg, dg, d0, org, false)
        end
        nh0[i] = t.norm_ht[i]; crn[i] = crnew_org; dir[i] = dbh_direct !== nothing
        _oc_update_record!(s, i, sp, d0, h_old, nh0[i], cr0[i], bark, dg, htg, dbh_direct, crnew_org,
                           iorg && g !== nothing, fint)
        # REGENT (oc/regent.f:285-345) writes DBH(K) itself for a tree with D < DGMIN BEFORE MORTS/FMMAIN run (the rest of the growth
        # is applied at UPDATE), so the pre-UPDATE DBH those passes read is that value, not the start-of-cycle one: MEASURED FVSoc_tiered
        # 15148784010497 plant_cyc cycle 3 MORTS ES014 D=0.10667 (REGENT) vs start 0.10261 ⇒ TOKILL 7.696978 vs 7.696754.
        dbh_direct === nothing || (dbh0[i] = dbh_direct)
    end
    D && dbg_organon_dgdriv_end!(s, dbd, htd, wkd, dgd, cw, fint, stash, sp -> organon_trip_frm(s, sp, corr, pvmlt, vmlt), frm)
    # MORTALITY: stash ORGANON's MORTEXP; oc/morts.f:498-504 WK2(I)=MORTEXP(I)*(FINT/5.) for EVERY record when ORGANON
    # ran (SMORMT>0). mortality!(::OregonCoast) applies it in the MORTS slot (PROB is untouched until UPDATE in FVS).
    c0 = s.calib
    length(c0.op_mortexp) != t.n && resize!(c0.op_mortexp, t.n)
    @inbounds for i in 1:t.n; c0.op_mortexp[i] = g !== nothing ? g.deadexp[i]*fscale : 0f0; end
    c0.op_org_ran = g !== nothing
    # Stash IORG for the GRADD-CROWN pass (crown_ratio_update!(::OregonCoast)): the FVS-native rank-
    # Weibull crown-change model must run for the IORG=0 trees; the valid-ORGANON (IORG=1) crowns are
    # already set above from CR2. op_iorg is the shared ORGANON per-tree flag (also used by Olympic).
    c = s.calib
    # IORG is a SLOT-indexed COMMON array (oc/dgdriv.f:231-256 sets IORG(1..ITRN) each call and never clears the
    # rest): slots beyond this call's ITRN keep their last value, which CROWN reads for trees ESTAB adds after the
    # call (oc/crown.f:281 IF(LORGANON .AND. IORG(I).EQ.1) with CR2(I)=0 ⇒ ICR=1). Grow-only stash mirrors that.
    length(c.op_iorg) < t.n && resize!(c.op_iorg, t.n)
    @inbounds for i in 1:t.n; c.op_iorg[i] = buf.iorg[i]; end
    if trip                                   # HTGF and CROWN come later and take their part of EXECUTE's results from here
        resize!(c.op_hgro, t.n); resize!(c.op_cr2, t.n)
        @inbounds for i in 1:t.n; c.op_hgro[i] = g === nothing ? 0f0 : g.hgro[i]; c.op_cr2[i] = g === nothing ? 0f0 : g.cr2[i]; end
    end
    return g, stash
end

# --- Live growth hook (oc/dgdriv.f entry) — grow_cycle! integration ----------------------------
# C7: OregonCoast drives the ORGANON engine. Because ORGANON computes DIAMETER, HEIGHT, CROWN and
# MORTALITY together in one EXECUTE, `diameter_growth!(::OregonCoast)` is the SINGLE authority: it
# runs the whole growth and applies all four copy-backs to the StandState HERE, then ZEROS
# `diam_growth`/`ht_growth` so the shared engine's later apply-loop (`DBH += DG/bark`,
# `HT += HTG`) is a no-op — and the OC `height_growth!`/`mortality!`/`crown_ratio_update!`/
# `small_tree_growth!` hooks are no-ops (the work is already done). This avoids the double-apply the
# cooperating-hook split would risk, and is faithful: FVS's `oc/dgdriv.f`→EXECUTE likewise produces
# DG/HTG/CR/MORTEXP in one call, which FVS then copies at dgf/htgf/crown/morts. Returns `nothing`
# (ICL4=0 on OC, INDS(5)=0). A cycle that triples (NUMTRIP) cannot go that way: the copies are made after MORTS
# and grow by their own increments, so there the hooks below do their own part and the stash is returned.
function diameter_growth!(s::StandState, ::OregonCoast; tripling::Bool = false,
                          sfint::Float32 = 5f0, kwargs...)
    organon_dgdriv_bare!(s)
    # inert on ocmin (RD≤RDCC base mortality) but faithful for dense stands; sp_sdi_def from site_setup! (sitset).
    # organon/execute2.f:138-140 MSDI_1/2/3 = RVARS(3/4/5), which oc/sitset.f:327-329 loads with SDIDEF(7) (DF),
    # SDIDEF(4) (WF/GF), SDIDEF(18) (PP) — each its own value (they differ when the ecoclass gives species SDImax).
    rv = organon_rvars(s)
    # oc/dgdriv.f:177 CYCLG = ICYC-1 = the 0-based jl cycle (EXECUTE's CALIB decay, DG/HG thin + fert clocks).
    _, stash = _organon_apply_growth!(s; fint=sfint, msdi=rv[3], msdi2=rv[4], msdi3=rv[5], cyclg=Int(s.control.cycle), tripling=tripling)
    # DBH/HT/NORMHT already grown INLINE in organon_apply_growth!; the shared grow_cycle! apply-loop SKIPS OC
    # (simulate.jl) so it does NOT double-apply. We KEEP diam_growth/ht_growth (the applied increment) so the
    # FVS_TreeList DG/HtG columns are populated for OC (they were 0 on every projected cycle when zeroed here).
    return stash
end

# The records have their growth from `diameter_growth!`, except in a cycle that triples.
function height_growth!(s::StandState, ::OregonCoast; scale::Float32 = 1f0, kwargs...)
    if !oc_inline(s)
        t = s.trees; c = s.calib
        @inbounds for i in 1:t.n
            d = t.dbh[i]; sp = Int(t.species[i]); t.ht_growth[i] = 0f0
            (d <= 0f0 || t.tpa[i] <= 0f0) && continue                      # htgf.f:86-88
            org = c.op_org_ran && c.op_iorg[i] == 1
            g = _oc_htgf(s, i, sp, d, t.height[i], t.diam_growth[i], oc_bratio(sp, d), org, org ? c.op_hgro[i] : 0f0, scale)
            t.temhtg[i] = g; t.ht_growth[i] = htgf_cap(g, t.height[i], s.control.sp_size_cap[sp, 4])
        end
    end
    dbg_oc_htgf!(s)
    return s
end
function small_tree_growth!(s::StandState, stash, ::OregonCoast; fint::Float32 = 5f0, kwargs...)
    t = s.trees; c = s.calib; n = t.n; tr = dbg(s, "REGENT")
    stash === nothing && (tr && oc_rg_flush!(s, c.op_iorg, fint, get(_mrep(s).e, :oc_zz, nothing)); return s)
    zz = organon_zzran!(s, true, OC_REG_XMAX)
    @inbounds for i in 1:n
        d = t.dbh[i]; sp = Int(t.species[i]); d <= 0f0 && continue
        org = c.op_org_ran && c.op_iorg[i] == 1; h = t.height[i]
        if d >= OC_REG_XMAX[sp]
            tr && oc_rg_keep!(s, i, d, h, t.ht_growth[i], t.diam_growth[i], t.ht_growth[i], t.diam_growth[i], d, org, false)
            continue
        end
        k = Ref(0)
        organon_regent_slots!(s, stash, i, d) do lh, dgk, l
            hg, dg, db = _oc_regent(s, i, sp, d, h, lh, dgk, oc_bratio(sp, d), org, fint / 5f0, fint, zz === nothing ? 0f0 : zz[l, i])
            tr && (k[] += 1; oc_rg_keep!(s, k[] == 3 ? i : n + 2i - 2 + k[], d, h, lh, dgk, hg, dg, something(db, d), org, true))
            return (hg, dg, something(db, -1f0))
        end
    end
    tr && oc_rg_flush!(s, c.op_iorg, fint, zz)
    return s
end
# crown_ratio_update!(::OregonCoast) is the FVS-native rank-Weibull crown CHANGE for IORG=0 trees —
# see variants/oregoncoast/crown.jl (was a no-op ⇒ IORG=0 crowns frozen ⇒ LP height under-grew).

# MORTALITY snag-booking: ORGANON applied its MORTEXP inline in `diameter_growth!`
# (`organon_apply_growth!`), recording the per-record killed density in `t.mort_pa`. The DBH/HT/CR/TPA
# work is already done, so this hook does NOT re-apply mortality — but the ongoing (non-fire) ORGANON
# mortality still has to reach the FFE standing-snag pool (fmkill.f ITYP=4 → fmsadd/fmsdit), exactly as
# every Wykoff variant's `mortality!` books its `killed` density. Without this, OC booked snags only from
# input-dead + fire, so `snag_summary` decayed to ~0.1× the oracle in the tail and missed the first
# cycle's mortality pulse (ocsnag 1993 14.76 vs oracle 55.26). `book_mortality_snags!` is a no-op when the
# FFE is inactive or the SN biomass coeffs are absent, and guards on `dbh>0` so stale `mort_pa` on empty
# records is skipped. `book_snags=false` on the fire cycle: the fire path owns snag booking there.
function mortality!(s::StandState, ::OregonCoast; fint::Float32 = 5f0, book_snags::Bool = true, kwargs...)
    t = s.trees; n = t.n; c = s.calib
    n == 0 && return _clim_mort_empty!(s, fint)   # ITRN=0 ⇒ oc/morts.f still reaches CLMORTS
    # oc/morts.f:463-466 SMORMT=ΣMORTEXP: the ORGANON rates are used only when EXECUTE ran AND produced some kill.
    smormt = (c.op_org_ran && length(c.op_mortexp) == n) ? sum(view(c.op_mortexp, 1:n)) : 0f0
    if !(smormt > 0f0)
        # No big-6 tree ⇒ EXECUTE never ran (SMORMT=0): oc/morts.f takes the FVS-native SDI/background path, which is
        # ca/morts.f line for line except FINT/5 (YR=5) for FINT/10 — so it runs the shared driver the CA variant
        # uses (PMSC/PMD via IBGMAP, RI=0.5·RI, VARMRT == ca/varmrt.f, MISMRT/CLMORTS/FIXMORT/snags inside). MORTS
        # reads the pre-UPDATE DBH; the OC DG driver grew DBH inline, so run it on the stashed start-of-cycle DBH.
        d0 = c.oc_dbh0
        dend = length(d0) == n ? Float32[t.dbh[i] for i in 1:n] : Float32[]
        isempty(dend) || @inbounds(for i in 1:n; t.dbh[i] = d0[i]; end)
        invoke(mortality!, Tuple{StandState,AbstractVariant}, s, s.variant; fint = fint, book_snags = book_snags)
        isempty(dend) || @inbounds(for i in 1:n; t.dbh[i] = dend[i]; end)
        @inbounds for i in 1:n; t.mort_pa[i] = s.scratch.mort_killed[i]; end
        return s
    end
    if dbg_any(s)                                      # MORTS reads the DBH the hook has grown already
        d1 = t.dbh[1:n]; length(c.oc_dbh0) == n && copyto!(t.dbh, 1, c.oc_dbh0, 1, n); dbg_morts!(s, s.variant, fint); copyto!(t.dbh, 1, d1, 1, n)
    end
    length(s.scratch.mort_killed) < n && resize!(s.scratch.mort_killed, n)
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    # oc/morts.f:187-237: T = Σ PROB of the trees with DBH ≥ DBHSDI, in species order; T < 1 ⇒ GO TO 45, past ORGANON's kill and SIZCAP
    tt = 0f0; dd = length(c.oc_dbh0) == n ? c.oc_dbh0 : t.dbh       # (a cycle that triples has not grown the DBH yet)
    @inbounds for sp in 1:nspecies(s.variant)
        i1 = s.control.sp_count_tab[sp, 1]; i1 == 0 && continue
        for k in i1:s.control.sp_count_tab[sp, 2]
            i = s.scratch.idx1[k]; dd[i] < s.control.dbh_sdi || (tt += t.tpa[i])
        end
    end
    few = tt < 1f0
    # oc/morts.f:499 sets WK2(I)=MORTEXP(I)*(FINT/5.) UNclamped (only the local WKI is capped at PROB, :500) and nothing later
    # clamps it unless SIZCAP applies (:713-714); update.f:72-73 caps the kill, dbstrls.f:158 prints WK2 itself. `wk2_raw`
    # keeps that value for FVS_TreeList MortPA via s.scratch.mort_killed (a record with 5-yr MORTEXP·FINT/5 > PROB reports MortPA > TPA).
    wk2_raw = fill(-1f0, n)
    # oc/morts.f:493-504: ORGANON ran ⇒ WK2(I)=MORTEXP(I)·(FINT/5) for every record (the per-record ORGANON kill
    # MORTEXP stashed by the DG driver, fscale already applied). [No-big-6 stands (SMORMT=0) took the FVS-native SDI
    # path, oc/morts.f:506-546 + VARMRT, through the shared driver above.]
    if !few
        @inbounds for i in 1:n
            p = t.tpa[i]; p <= 0f0 && continue
            wki = c.op_mortexp[i]
            wki > p && (wki = p)
            killed[i] = wki
            wk2_raw[i] = c.op_mortexp[i]
        end
    end
    # SIZCAP size-limit mortality (oc/morts.f:704-717, reached by the ORGANON path too — it precedes `IF(SMORMT.GT.0.)GO TO 45`): a tree whose
    # end-of-cycle DBH D+G, G=(DG/BARK)*(FINT/5) on the pre-UPDATE D, reaches SIZCAP(1) loses at least P*SIZCAP(2)*FINT/5. MEASURED FVSoc_tiered
    # 645182389126144 TIMEINT 10: DF D21.7 → 23.22 lost 1.4502 of 6.857 TPA live (MORTEXP·2 = 0.031).
    d0v = c.oc_dbh0
    if !few
        sizcap = s.control.sp_size_cap
        @inbounds for i in 1:n
            sp = Int(t.species[i]); (sp < 1 || sp > size(sizcap, 1)) && continue
            p = t.tpa[i]; d = dd[i]
            bark = oc_bratio(sp, d)
            g = (t.diam_growth[i] / bark) * (fint / 5f0)
            if (d + g) >= sizcap[sp, 1] && trunc(Int, sizcap[sp, 3]) != 1
                kc = (p * sizcap[sp, 2] * fint) / 5f0
                killed[i] < kc && (killed[i] = kc)
                killed[i] > p && (killed[i] = p)
                wk2_raw[i] = -1f0                                      # morts.f:714 WK2 capped at P
            end
        end
    end
    # Climate-FVS mortality (oc/morts.f:801 CALL CLMORTS, after the base kill WK2, before FIXMORT): CLMORTS
    # MAX-combines each record's climate rate into WK2 against the PRE-mortality PROB.
    dbg_any(s) && _tr_clmorts_off(s)
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)
    # FIXMORT (oc/morts.f:808), after ORGANON's kill as after FVS's own, on the pre-UPDATE DBH
    if !isempty(s.control.fixmort_events)
        k0 = copy(killed)
        dend = length(d0v) == n ? t.dbh[1:n] : Float32[]
        isempty(dend) || copyto!(t.dbh, 1, d0v, 1, n)
        apply_fixmort!(s, killed, n, fint)
        isempty(dend) || copyto!(t.dbh, 1, dend, 1, n)
        @inbounds for i in 1:n; killed[i] == k0[i] || (wk2_raw[i] = -1f0); end
    end
    # MISMRT (gradd.f:96 MISTOE → mistoe.f:522 → mismrt.f:185-191, misintoc.f APMC) MAX-combines the dwarf-mistletoe
    # kill WK2=MAX(WK2,PROB·rate) on the pre-UPDATE DBH (the OC DG driver grew DBH inline; a cycle that triples does it after TRIPLE).
    if _ie_mis_variant(s.variant) && _dm_effects_on(s) && any(i -> t.dmr[i] > 0, 1:n)
        d0 = c.oc_dbh0
        dg_end = (length(d0) == n) ? Float32[t.dbh[i] for i in 1:n] : Float32[]
        isempty(dg_end) || @inbounds(for i in 1:n; t.dbh[i] = d0[i]; end)
        ie_dm_mortality_combine!(killed, s, fint, n)
        isempty(dg_end) || @inbounds(for i in 1:n; t.dbh[i] = dg_end[i]; end)
    end
    # FMKILL(2) books WK2 itself (fmkill.f:115): more snags than the record had trees where MORTEXP·FINT/5 > PROB (reproduced).
    # MEASURED FVSoc (OC-1-30, 2066): SP 7 PROB 0.0678, snags 0.1088.
    book_snags && book_mortality_snags!(s, Float32[max(killed[i], wk2_raw[i]) for i in 1:n], n, fint)
    @inbounds for i in 1:n
        t.tpa[i] = max(0f0, t.tpa[i] - killed[i])
        wk2_raw[i] > killed[i] && (killed[i] = wk2_raw[i])   # WK2: grow_cycle!'s _morts_wk2 reads this buffer for MortPA/OMORT
        t.mort_pa[i] = killed[i]
    end
    return s
end
