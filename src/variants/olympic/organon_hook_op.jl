# =============================================================================
# organon_hook_op.jl — OP (Olympic) COOPERATING ORGANON/Wykoff growth driver.
#
# OP couples ORGANON-NWO (grows the IORG=1 valid-ORGANON trees) with op-native Wykoff growth (grows
# the IORG=0 trees). Faithful to op/dgdriv.f: DGF loads WK2=ln(DDS) for EVERY tree on the ORIGINAL
# DBH, then the ORGANON EXECUTE overwrites WK2 for the IORG=1 trees (op/dgdriv.f:432-441), and the
# shared FVS diameter path grows everyone from WK2. This is COOPERATING HOOKS (each of DG/HT/crown
# runs natively for IORG=0 and consumes stashed ORGANON outputs for IORG=1); MORTALITY is the one
# exception — op/morts.f uses ORGANON MORTEXP for ALL trees whenever ORGANON ran (SMORMT>0).
#
#   op_organon_prepare!(s)          — LSTART PREPARE (op/cratet.f) : dub missing HT/CR for the
#                                     valid-ORGANON trees, compute + store ACALIB. Mirrors OC.
#   diameter_growth!(s,::Olympic)   — the per-cycle DGDRIV driver: op_dgcons!+dgf! (IORG=0 WK2),
#                                     op_execute_nwo (IORG=1), fold DGRO→WK2, DDS→DG for all + DGBND;
#                                     stash HGRO/CR2/MORTEXP on s.calib for the other hooks.
#
# OP is DGSD=0 AND ICL4=0 (op/grinit.f) ⇒ FULLY DETERMINISTIC: no OLDRN serial-correlation, no record
# tripling, and DGSCOR returns FRM=1 (base/dgscor.f, DGSD<1). So the DDS→DG conversion is the plain
# DG=sqrt(d_ib²+exp(WK2+ln XDMULT))−d_ib with d_ib=DBH·op_bratio. Validated vs live FVSop_clean/g16.
# =============================================================================

_organon_rvars_sitset(s::StandState, ::Olympic) =
    (p = s.plot; Float32[p.sp_site_index[16], p.sp_site_index[19], p.sp_sdi_def[16], p.sp_sdi_def[3], p.sp_sdi_def[19]])

"op/dgdriv.f RVARS: SITE_1=SITEAR(16=DF), SITE_2=SITEAR(19=WH). Returns the RAW site indices."
_op_organon_site(s::StandState) = (r = organon_rvars(s); (r[1], r[2]))

"op/sitset.f:325-327 RVARS(3/4/5) = SDIDEF(16=DF), SDIDEF(3=GF), SDIDEF(19=WH) (MSDI_1/2/3)."
_op_organon_msdi(s::StandState) = (r = organon_rvars(s); (r[3], r[4], r[5]))

"""
    op_organon_prepare!(s)

op/cratet.f LSTART ORGANON PREPARE (VERSION=2) — the setup-time pass that (1) gates on a big-6 tree,
(2) marshals ALL live records into the /ORGANON/ PREPARE buffer, (3) calls `op_prepare_nwo` to dub
missing HT/CR for the valid-ORGANON (IORG=1) records and compute the ACALIB calibration, and (4)
stores ACALIB on `s.calib.organon_acalib` for the growth path. No-op unless the stand has a big-6
(GF/DF) tree. Mirrors `oc_organon_prepare!`. Deterministic (DGSD=0). Even-aged (op/grinit.f INDS(4)=1).
"""
function op_organon_prepare!(s::StandState)
    t = s.trees; n = t.n
    dbg_prepare_open!(s, s.control.lorgprep)
    n == 0 && return nothing
    # --- CRATET setup-time eligibility gate (op/cratet.f:160-209) ---
    iorg = zeros(Int32, n); nbig6 = 0
    @inbounds for i in 1:n
        sp = Int(t.species[i]); h = t.height[i]
        ihflag = (h == 0f0) || (h > 4.5f0)                 # measured-HT lower limit OR missing (cratet.f:167)
        if t.dbh[i] >= 0.1f0 && ihflag
            (sp in OP_ORGANON_BIG6) && (nbig6 += 1)
            iorg[i] = (sp in OP_ORGANON_VALID) ? Int32(1) : Int32(0)
        end
    end
    # op/cratet.f:160-189 writes the slot-indexed IORG(1..IREC1) (zeroed again at :204-208 with no big-6); ORGOFF and INPFILE's
    # LORGPREP skip it (:139 GO TO 261). Nothing rewrites a slot until DGDRIV runs with ITRN ≥ it, so after a clearcut the records
    # ESTAB adds read the INVENTORY record's flag in CROWN (op/crown.f:279, CR2=0 ⇒ ICR 1). MEASURED FVSop_up rw.db stand
    # THINDBH 2008 + PLANT DF: RW stump sprouts in slots whose inventory tree was a valid ORGANON species print PctCr 1.
    if s.control.lorganon && !s.control.lorgprep
        c = s.calib
        length(c.op_iorg) < n && resize!(c.op_iorg, n)
        @inbounds for i in 1:n; c.op_iorg[i] = nbig6 == 0 ? Int32(0) : iorg[i]; end
    end
    # no big-6 ⇒ PREPARE skipped (cratet.f:204-208); ORGOFF / INPFILE's LORGPREP: op/cratet.f:139 GO TO 261
    s.control.lorganon && !s.control.lorgprep && dbg_prepare_in!(s, count(==(1), iorg), nbig6)
    (nbig6 == 0 || !s.control.lorganon || s.control.lorgprep) && return nothing
    # --- marshal ALL live records into the PREPARE buffer (op/cratet.f:216-241) ---
    species = Vector{Int32}(undef, n); dbh1 = Vector{Float32}(undef, n)
    ht1or   = Vector{Float32}(undef, n); cr1 = Vector{Float32}(undef, n)
    expan1  = Vector{Float32}(undef, n); radgro = zeros(Float32, n)
    pival = s.plot.pi > 0f0 ? s.plot.pi : 1f0               # PI = FLOAT(IPTINV)
    @inbounds for i in 1:n
        species[i] = op_organon_fia(Int(t.species[i]))      # ORGSPC
        d = t.dbh[i]; d < 0.1f0 && (d = 0.1f0); dbh1[i] = d
        h = t.height[i]; (h > 0f0 && h < 4.6f0) && (h = 4.6f0)   # floor to 4.6 ONLY when HT>0 (cratet.f:223)
        ht1or[i] = h
        cr1[i] = Float32(t.crown_pct[i]) / 100f0
        expan1[i] = t.tpa[i] * pival                        # EXPAN1 = PROB·PI (cratet.f:225)
        radgro[i] = t.diam_growth[i] / 2f0                  # RADGRO = DG/2 (cratet.f:226)
    end
    ieven = Int(s.control.org_inds[4])                      # IEVEN = INDS(4) (op/cratet.f:246-253; ORGINFO field 2)
    stage = ieven == 1 ? Int(s.plot.stand_age) : 0          # STAGE = IAGE (ICYC=1); 0 when uneven-aged
    bhage = ieven == 1 ? stage - 6 : 0                      # BREAST HEIGHT AGE (cratet.f:249)
    si_1, si_2 = _op_organon_site(s)                        # RAW SITEAR(16)/(19); PREPARE's own DF↔WH conv handles ≤0
    npts = max(1, Int(round(pival)))
    dbg_prepare_trees!(s, count(==(1), iorg), species, dbh1, ht1or, cr1, expan1, stage, bhage)
    res = op_prepare_nwo(species, dbh1, ht1or, cr1, expan1, n, npts, stage, bhage, si_1, si_2; radgro = radgro,
                         ieven = ieven, ver = op_organon_version(s))
    dbg_prepare_out!(s, count(==(1), iorg), iorg, dbh1, res.ht, res.cr, res.acalib)
    # --- write ORGANON-dubbed HT/CR back into the valid-ORGANON records that were MISSING them
    #     (op/cratet.f:338-354: only IORG=1 trees reloaded) ---
    @inbounds for i in 1:n
        iorg[i] == 1 || continue
        t.height[i] = res.ht[i]                   # op/cratet.f:345 HT(I)=HT1OR(KG) (the dub, or the passed 4.6-floored HT)
        (t.crown_pct[i] <= 0 && res.cr[i] > 0f0)  && (t.crown_pct[i] = round(Int32, res.cr[i] * 100f0, RoundNearestTiesAway))
    end
    copyto!(s.calib.organon_acalib, res.acalib)             # ACALIB → growth path (cratet.f:382-390)
    return nothing
end

# {oc,op}/dgdriv.f:494-513 (identical in both ORGANON variants): `I1=ISCT(ISPC,1); IF(I1.EQ.0) GO TO 50` precedes the
# attenuation, so a species with no records this cycle keeps its previous COR/HCOR. For LDGCAL species (all, by default)
# COR=WCI+CORMLT·WCI and HCOR=WCI+CORMLT·DIFH (DIFH=HCOR_init−WCI, set at ICYC=1), CORMLT=EXP(-0.02773·SFINT) (expf).
# SFINT=IY(ICYC+1)−IY(1) is the END-of-period clock; DGF already baked COR into WK2 before this runs, so the DG of
# cycle N reads the COR attenuated at the end of cycle N−1 (`elapsed`), while the HCOR REGENT reads later in the same
# cycle is the one just attenuated (`elapsed+sfint`) — the shared western driver's two clocks.
function _organon_cor_attenuate!(s::StandState, elapsed::Float32, sfint::Float32)
    c = s.calib
    cormlt = fexp(-0.02773f0 * elapsed)
    cormlt_h = fexp(-0.02773f0 * (elapsed + sfint))
    species_sort!(s)
    isct = s.control.sp_count_tab
    @inbounds for sp in 1:MAXSP
        (sp <= size(isct, 1) && isct[sp, 1] == 0) && continue
        c.dg_cor[sp] = c.dg_cor_goal[sp] + cormlt * c.dg_cor_goal[sp]
        c.htg_cor_small[sp] = c.dg_cor_goal[sp] + cormlt_h * (c.htg_cor_init[sp] - c.dg_cor_goal[sp])
    end
    return s
end

"""
    diameter_growth!(s, ::Olympic; sfint=5, tripling=false, kwargs...) -> nothing

op/dgdriv.f per-cycle DGDRIV — the COOPERATING diameter driver. Fills `t.diam_growth` for EVERY tree
from WK2 (op-native ln(DDS) for IORG=0; ORGANON DGRO-folded ln(DDS) for IORG=1) and stashes the
ORGANON HGRO/CR2/MORTEXP on `s.calib` for height_growth!/crown_ratio_update!/mortality!. Returns
`nothing` (no tripling: ICL4=0 on OP) so the shared `triple_records!` no-ops.
"""
function diameter_growth!(s::StandState, ::Olympic; sfint::Float32 = 5f0,
                          tripling::Bool = false, kwargs...)
    organon_dgdriv_bare!(s)                                 # op/dgdriv.f:129-132 (ITRN=0 ⇒ INDS(4)=INDS(11)=1)
    t, c, p = s.trees, s.calib, s.plot
    n = t.n
    # COR attenuation toward the calibration goal (dgdriv.f:508-513); dgf! reads c.dg_cor. Elapsed-time
    # clock from the IY schedule (cormlt=1 at the first projection cycle). Inert (COR=0) when no calibration.
    elapsed = Float32(current_cycle_year(s) - Int(s.control.cycle_year[1]))
    _organon_cor_attenuate!(s, elapsed, sfint)
    dbg_any(s) ? rpt_quiet(() -> op_dgcons!(s), s) : op_dgcons!(s)   # (Fortran runs it in CRATET only) # ENTRY DGCONS — per-species site DGCON
    dgf!(s, s.variant)                                      # WK2 = op-native ln(DDS) for IORG=0 trees
    wk2 = view(s.scratch.wk, 2, :)
    buf = op_build_organon_buffer!(s)                       # IORG gate + big-6 gate + /ORGANON/ buffer
    si1r, si2r = _op_organon_site(s)
    m1, m2, m3 = _op_organon_msdi(s)
    cyclg = Int(s.control.cycle)                            # CYCLG = ICYC-1 = jl cycle (0-based)
    isp_fvs = Int[Int(t.species[i]) for i in 1:n]
    # op/dgdriv.f:298-321 (== oc) sits after the big-6 gate (:253 GO TO 261) and the ORGOFF exit (:167 GO TO 262): no thinning
    # is recorded in a cycle ORGANON does not run (e.g. the clearcut cycle, ITRN=0). MEASURED FVSop_up rw.db THINDBH 2008 +
    # PLANT DF: INDS(7)=0, BART=0 at every later DGDRIV (jl had booked BART(1)=126 ⇒ HG_THIN/DG_THIN on the plantation).
    th = buf.runs ? organon_thin_update!(s.calib.organon_thin, s.plot.basal_area, cyclg; atba = s.plot.at_ba) : s.calib.organon_thin
    cal = organon_calib_schedule(s.calib.organon_acalib, cyclg; inds = s.control.org_inds)   # execute2.f:231-252 cycle-decayed CALIB
    calib1 = Float32[cal[1, g] for g in 1:11]
    calib2 = Float32[cal[2, g] for g in 1:11]
    calib3 = Float32[cal[3, g] for g in 1:11]
    # execute2.f:153-162 EDIT_RUN: an input error stops EXECUTE before it writes anything ⇒ the stale /ORGANON/ outputs.
    stage, bhage = organon_dgdriv_ages(s)
    err = buf.runs && organon_edit_run_error(buf, Int32[op_spgroup_nwo(Int(isp)) for isp in isp_fvs], 3;
              even = s.control.org_inds[4] == 1, stage = stage, bhage = bhage, babt = th[11], bart = view(th, 6:10),
              yst = view(th, 1:5), thin = s.control.org_inds[7] == 1 || th[11] > 0f0, cyclg = cyclg, site_1 = si1r,
              site_2 = si2r, msdi_1 = m1, msdi_2 = m2, msdi_3 = m3, acalib = s.calib.organon_acalib)
    g = (buf.runs && !err) ? op_execute_nwo(buf, isp_fvs; si_1 = si1r - 4.5f0, si_2 = si2r - 4.5f0,
                        msdi_1 = m1, msdi_2 = m2, msdi_3 = m3, calib1 = calib1, calib2 = calib2,
                        calib3 = calib3, cyclg = cyclg, stor = s.calib.organon_stor,
                        babt = th[11], bart = th[6:10], yt = th[1:5],
                        mort = s.control.org_inds[9] == 1, ver = op_organon_version(s),
                        resubmax = organon_resubmax(s)) : nothing   # MORT = INDS(9) (execute2.f:116)
    organon_common_store!(c, g, n; ran = g !== nothing, nobig6 = !buf.runs && s.control.lorganon)
    (g !== nothing && _ev_wants_org(s)) &&
        ev_organon_sog!(s, buf, g.spgrp, op_crnclo(g.spgrp, buf.dbh1, buf.ht1or, buf.cr1, buf.expan1, buf.ntrees; ver = op_organon_version(s)), 3)
    err && (g = organon_common_growth(c, buf, isp_fvs, op_organon_dds))
    D = dbg(s, "DGDRIV")
    D && dbg_organon_dgdriv!(s, buf, wk2, stage, bhage, cyclg, th, err, op_organon_dds, op_organon_version(s))
    # Fold the ORGANON DGRO→DDS into WK2 for the IORG=1 trees (op/dgdriv.f:432-441).
    if g !== nothing
        @inbounds for i in 1:n
            buf.iorg[i] == 1 && (wk2[i] = g.dds[i])
        end
    end
    # DDS→DG for EVERY tree (op/dgdriv.f:521-554): DG=sqrt(d_ib²+EXP(WK2+ln XDMULT)·WK4)−d_ib, then DGBND.
    # WK4 = CLGMULT (op/dgdriv.f:463) — Climate-FVS scales the ORGANON-folded DDS too; 1 without CLIMATE.
    sizcap = s.control.sp_size_cap
    cur_year = current_cycle_year(s)
    s.climate === nothing || clim_acts!(s, 2803)            # CLGMULT's GROWMULT cards (clgmult.f:36-49), before growth
    cw = climate_growth_wk4!(s, Float32(cur_year) + sfint / 2f0)
    dbg_any(s) && _tr_clgmult(s, Float32(cur_year) + Float32(sfint) / 2f0, cw)
    _misdg = _dm_effects_on(s)                      # dwarf mistletoe DG loss (misdgf.f, START-of-cycle DMR)
    _mmaxsp = _mis_tables(s.variant)[4]
    _mdgp = _misdg ? _mis_dgp(s) : _mis_tables(s.variant)[2]   # misdgf.f:98-148 MISTGMOD folded at the cycle's first MISDGF
    @inbounds for i in 1:n
        d = t.dbh[i]
        if d <= 0f0
            t.diam_growth[i] = 0f0; continue
        end
        sp = isp_fvs[i]
        xbai = active_multiplier(s.control, :bai, sp, cur_year)
        xdgrow = flog(xbai)
        bark = op_bratio(sp, d)
        dib = d * bark
        dds = fexp(wk2[i] + xdgrow)
        cw === nothing || (dds *= cw[i])
        dg = sqrt(dib * dib + dds) - dib
        _misdg && (dg *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))   # op/dgdriv.f:550 MISDGF before DGBND
        t.diam_growth[i] = wc_dgbnd(sp, d, dg, sizcap[sp, 1], sizcap[sp, 3])   # op links wc/dgbnd.f
    end
    D && dbg_organon_dgdriv_end!(s, view(t.dbh, 1:n), view(t.height, 1:n), Float32[wk2[i] for i in 1:n], Float32[t.diam_growth[i] for i in 1:n], cw, sfint)
    # Stash the ORGANON per-tree outputs for the cooperating hooks (op has no tripling ⇒ index-stable).
    # IORG is a SLOT-indexed COMMON array (op/dgdriv.f:231-256 sets 1..ITRN only): slots beyond this call's ITRN keep their
    # last value, which CROWN reads for trees ESTAB adds afterwards (op/crown.f:279 with CR2(I)=0, execute2.f:210) ⇒
    # ICR=1. Grow-only stash; HGRO/CR2/MORTEXP are zeroed beyond NTREES by every EXECUTE, so they track n exactly.
    length(c.op_iorg) < n && resize!(c.op_iorg, n)
    if length(c.op_hgro) != n
        resize!(c.op_hgro, n); resize!(c.op_cr2, n); resize!(c.op_mortexp, n)
    end
    @inbounds for i in 1:n
        c.op_iorg[i] = (g !== nothing) ? buf.iorg[i] : Int32(0)
        c.op_hgro[i] = (g !== nothing) ? g.hgro[i] : 0f0
        c.op_cr2[i]  = (g !== nothing) ? g.cr2[i]  : 0f0
        c.op_mortexp[i] = (g !== nothing) ? g.deadexp[i] : 0f0
    end
    c.op_org_ran = (g !== nothing)
    return nothing
end

"""ORGANON VERSION for OP (op/sitset.f:60-70 `VERSION = IMODTY`, 2 = NWO unless ORGINFO set 3 = SMC; orin.f:145-149 clamps
anything else to 2). Every NWO kernel takes it (`ver`) and switches to the *_SMC tables at 3."""
op_organon_version(s::StandState) = s.control.org_imodty == 3 ? 3 : 2
