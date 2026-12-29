# =============================================================================
# cuts.jl — scheduled thinning / harvest (CUTS)
#
# Ported from: base/cuts.f + base/cutstk.f (CLSSTK).
#
# Applies the management activities parsed into `control.schedule` (THIN* keywords)
# at the start of the cycle whose calendar year matches, before growth — matching
# the Fortran GRINCR order (CUTS runs before DGDRIV). Milestone scope: THINDBH
# (icflag 8), the residual-stocking DBH-class thin. Other methods land next.
# =============================================================================

const _BA_PER_TREE = 0.005454154f0   # cuts.f basal-area-per-tree factor

# RDPSRT (rdpsrt.f): real descending indirect quicksort — fill `index[1..n]` with a
# permutation so that key[index[1]] >= key[index[2]] >= … A faithful port of the
# Fortran partition (NOT Julia's `sortperm`) because the TIE-BREAK among equal keys
# must match FVS: snt01 has identical input trees that triple into exact-DBH-tied
# records, so the from-below cut's tie order decides WHICH lineage is removed — and
# the surviving lineages set the post-thin DGSCOR traversal order (and thus the RNG).
# `lseq` is FVS RDPSRT's 4th argument (rdpsrt.f LSEQ): true ⇒ initialize index=1..n (a fresh sort); false ⇒
# use the INCOMING index order (re-sort a pre-ordered index). Because RDPSRT is UNSTABLE, a `.FALSE.` re-sort
# of an already-DBH-sorted index SWAPS equal-key ties — which is exactly how FVS's cratet computes the cycle-0
# AVHT40 top-height (IND1 fresh-sorted, then RDPSRT(.FALSE.) on it). Default true keeps all existing callers.
function _rdpsrt!(key::AbstractVector{Float32}, index::AbstractVector{Int32}; lseq::Bool = true)
    n = length(key)
    lseq && @inbounds for i in 1:n; index[i] = Int32(i); end
    n < 2 && return index
    ipush = zeros(Int, 64)
    itop = 0; il = 1; iu = n
    indil = indiu = indip = indkl = indku = 0
    ip = kl = ku = jl = ju = 0
    t = 0f0
    @inbounds while true
        @label l30
        if iu <= il; @goto l40; end
        indil = Int(index[il]); indiu = Int(index[iu])
        if iu > il + 1; @goto l50; end
        if key[indil] >= key[indiu]; @goto l40; end
        index[il] = Int32(indiu); index[iu] = Int32(indil)
        @label l40
        itop == 0 && break
        il = ipush[itop-1]; iu = ipush[itop]; itop -= 2
        @goto l30
        @label l50
        ip = (il + iu) ÷ 2
        indip = Int(index[ip]); t = key[indip]
        index[ip] = Int32(indil)
        kl = il; ku = iu
        @label l60
        kl += 1
        if kl > ku; @goto l90; end
        indkl = Int(index[kl])
        if key[indkl] >= t; @goto l60; end
        @label l70
        indku = Int(index[ku])
        if ku < kl; @goto l100; end
        if key[indku] > t; @goto l80; end
        ku -= 1
        @goto l70
        @label l80
        index[kl] = Int32(indku); index[ku] = Int32(indkl); ku -= 1
        @goto l60
        @label l90
        indku = Int(index[ku])
        @label l100
        index[il] = Int32(indku); index[ku] = Int32(indip)
        if ku <= ip; @goto l110; end
        jl = il; ju = ku - 1; il = ku + 1
        @goto l120
        @label l110
        jl = ku + 1; ju = iu; iu = ku - 1
        @label l120
        itop += 2
        ipush[itop-1] = jl; ipush[itop] = ju
    end
    return index
end

"Per-acre removed totals from a thin (zeros when nothing is cut)."
const _NO_REMOVAL = (tpa = 0f0, cuft = 0f0, mcuft = 0f0, scuft = 0f0, bdft = 0f0)

"""
    cuts!(state; fint) -> removed

Run any thinning/harvest scheduled for the current cycle's year. Reduces
`trees.tpa` (PROB) in place and returns the period's removed totals (TPA + the four
volumes, summed over the cut). Call at the top of `grow_cycle!`, before growth.
"""
# ESTUMP (estump.f): log one removed tree of a *sprouting* species for stump
# sprouting, in removal order, gated on LSPRUT. `prem` is the removed TPA; the stump
# list gets it less the snags that YARDLOSS leaves standing (SSNG). The record
# carries the stump DBH (= the cut tree's DBH), the point, and the sprout age ISHAG
# (= IFINT, the cycle length). Only the 72 SN sprouting species (ISPSPE, is_sprouting
# CSV flag) are logged — ESTUMP returns immediately for any other species. Consumed
# by `esuckr!`.
@inline function _log_cut!(s::StandState, t, i::Integer, prem::Float32)
    prem > 0f0 || return
    sp = Int(t.species[i])
    # FFE harvested-wood-products: bucket this removed tree's merch biomass into the FATE accumulator
    # (FMSCUT) for the FVS_Hrv_Carbon report. Merch biomass = merch cuft × V2T × removed TPA (FFE method).
    # Needs the SN-style biomass coefficients (:v2t, decay class); variants whose coefficients omit them
    # (e.g. OC ORGANON, no FFE/biomass port) skip the FFE carbon/fuels accounting (inert for the .sum).
    if s.fire !== nothing && s.fire.active && haskey(s.coef.species, :v2t)
        # FMSCUT (fmscut.f:106-145) books the removal's FATE accrual, the dead coarse roots (BIOROOT += RBIO·(WK3−SSNG), plus
        # FMSADD's RBIO·SNGNEW) and TONRMH/BIOREM(1) per RECORD in record order from the per-record pools below — done once at
        # the end of CUTS by fmscut_removal! (cuts.f:1823).
        # ACTIVITY FUELS (FMSCUT, fmscut.f:88-96): the cut tree's CROWN slash → the surface fuel bed, for ANY
        # cut (not just YARDLOSS). Foliage (xv[1]) → litter cwd[10]; branch classes 1-5 (xv[2:6]) → woody
        # cwd[1:5]; all category 2, species decay class IDC. Scale = removed-TPA `prem` × P2T (cwd is TONS,
        # crown_biomass returns lb): CWD += CROWNW(size)·CTCRWN·P2T with CTCRWN=prem. This raises the post-thin
        # fuel load ⇒ a more-severe post-thin fire, matching live (jl previously omitted ordinary-cut crown-slash
        # ⇒ under-fueled ⇒ under-killed severe post-thin fires; cst01+THINDBH+SIMFIRE live 255→5 vs jl 255→56).
        # Corpus fires have no pre-fire cut ⇒ this is a no-op there (stays bit-exact).
        # WK3(IT) = PREM (cuts.f:1688, the DO-1700 removal) for FMSCUT; its DSNG/SSNG/CTCRWN/TKCRWN pools come from the
        # DO-1100 trial removals (_cut_yard_loss!), HARVYR from those pools at FMSCUT (fmscut.f:75-76).
        let a = get(s.fire.cut_acc, Int32(i), (0f0, 0f0, 0f0, 0f0, 0f0))
            s.fire.cut_acc[Int32(i)] = (a[1] + prem, a[2], a[3], a[4], a[5])
        end
        # The crown slash itself (CWD += CROWNW·CTCRWN·P2T) is booked by fmscut_removal! in RECORD order I=1..ITRN (fmscut.f:79-96),
        # not here in cut (IND2) order — float32 addition order matters at 1 ULP.
        # YARDLOSS cut-snags (cuts.f:1382-1386 + fmscut→FMSADD ITYP=2): of the yarding LOSS = prem·PRLOST,
        # a (1−PRDSNG) fraction becomes STANDING FFE snags (fs.snags → fall→down-wood via update_snags!) and
        # PRDSNG becomes DOWNED. Without it cut trees never enter the FFE
        # down-wood ⇒ the cwd fuel ran ~10% low ⇒ wrong dynamic fuel model ⇒ over-hot fire (D16). Book the
        # standing portion here (the ITYP=2 analog); gated on YARDLOSS (pl>0) so non-yarding cuts are untouched.
        pl = s.control.yardloss_prlost
        if pl > 0f0
            loss = prem * pl
            ssng = loss * (1f0 - s.control.yardloss_prdsng)
            # The standing portion SSNG (summed over this CUTS's methods) is seen by FMSSEE and its crowns booked by FMSADD's
            # FMSCRO once per RECORD, in record order, at the end of CUTS — fmscut_removal! (fmscut.f:79, fmsadd.f:263-306).
            # DOWNED portion (cuts.f:1384 DSNG = LOSS·PRDSNG) → HARD down-wood at cut time via CWD3
            # (fmcwd.f:258): the bole is cone-split across size classes into cwd[:,2,idc], all hard (SCNV=1).
            # CWD3 (fmcwd.f:258-290): TVOLI = FMSVL2(…,'D',LMERCH=F) of the cut tree, no top-kill — MAX(X,TCF), MAX(X,MCF)
            # for CS/LS/NE/SN (fmsvol.f) — computed fresh by _fm_tvoli for every variant.
            # (the CWD3 of the downed portion is booked by fmscut_removal!, in record order, right after the slash)
        end
    end
    s.control.lsprut || itrnrm_add!(s, sp)
    # ESTUMP cut log (sprouting species only, when sprouting is on). Variants whose coefficients define
    # no :is_sprouting column have no sprouters.
    (s.control.lsprut && (s.variant isa Ontario ? (sp in ON_SPROUT_SPP) :
                          (haskey(s.coef.species, :is_sprouting) && coef_col(s.coef, :is_sprouting)[sp] == 1f0))) || return
    # cuts.f:1713 `CALL ESTUMP(IS,D,AMAX1(0.0,PREM-SSNG(IT)),ITRE(IT),ISHAG)`: the stump list carries the removal MINUS the standing yarding-loss
    # snags (SSNG, summed over this CUTS's methods, cuts.f:1383-1385; LYARD is the YARDLOSS keyword, not FFE) — those trees were left standing.
    ssng = s.control.ev_ssng
    _stump = i <= length(ssng) ? max(0f0, prem - ssng[i]) : prem
    push!(s.control.cut_log,
          (species = Int32(sp), dstmp = t.dbh[i], prem = _stump,
           plot = Int32(t.plot_id[i]), ishag = round(Int32, s.plot.cycle_length)))
    return
end

# cuts.f:255-275 — the CUTS-entry TREDEL of the records that "GET HERE WITH ZERO PROB FROM PREVIOUS CYCLE MORTALITY"
# (PROB≤1E-10, swap-from-end, +RDTDEL/FMKILL crown carry). ONE implementation; idempotent, so it is called from cuts!
# (a cycle with activities due, ahead of the thin — the .sum driver runs cuts! before grow_cycle!) and from grow_cycle!.
function cuts_entry_tredel!(s::StandState; save_ptbal::Bool = false)
    t = s.trees; d = s.density
    # The driver's early compaction (cuts!, ahead of grow_cycle!'s start-of-cycle DENSE emulation): remember the slot-indexed
    # PTBALT of the last DENSE, which FVS leaves untouched by TREDEL/TREMOV (grow_cycle! restores it after its own density).
    if save_ptbal && d.ptbal_stale_n == 0
        n = t.n; any = false
        @inbounds for i in 1:n; t.tpa[i] <= 1f-10 && (any = true; break); end
        if any && n <= length(d.point_bal)
            copyto!(d.ptbal_stale, 1, d.point_bal, 1, n); d.ptbal_stale_n = n
            if s.control.cycle > 0                           # the sums over the shorter list would round differently
                point_density!(s)
                d.dense_stale = vcat(Float32[stand_ba(s), stand_top_height(s), stand_qmd(s), stand_ccf(s), stand_tprob(s)], d.point_ba, d.point_ccf, d.point_tpa)
            end
        end
    end
    svs_tdel!(s, 1f-10)                                      # SVTDEL (tredel.f:73)
    dl = _dub_stash_live(s)
    n0 = t.n
    dbg_vols_del!(s, 1f-10)
    r = tredel_compact!(t; thresh = 1f-10, onmove = _record_move_hook(s))
    _dub_stash_trim!(s, dl)                                  # the DO-220 stash follows its records (_record_move_hook)
    _trim_crown_bypass!(s)
    t.n < n0 && mr_ifst!(s)                                  # cuts.f:276
    if save_ptbal && d.ptbal_stale_n > 0 && t.n < n0
        resize!(d.pct_stale, t.n); copyto!(d.pct_stale, 1, t.crown_ratio, 1, t.n)
    end
    t.n < n0 && (d.ind_resorted = true)                      # cuts.f:301-302 IND re-sort after an IVAC>0 TREDEL
    return r
end

# DO 1100 commit of one method's trial removal PREM of record `it` (cuts.f:1381-1399): the yarding-loss pools
# (_cut_yard_loss!), WK4(IT) = WK4(IT) − PREM, and the CUTS-wide trial sums CFCUT/CMCUT/BFCUT/SCCUT/BACUT/TCUT that the
# label-1400 and MINHARV tests read. Every cut method's DO-1100 tail goes through here.
@inline function _do1100_commit!(s::StandState, wk4::AbstractVector{Float32}, it::Integer, prem::Float32)
    _cut_yard_loss!(s, it, prem)
    @inbounds wk4[it] -= prem
    @inbounds s.trees.yard_loss[it] += prem * s.control.yardloss_prlost
    t = s.trees; k = s.control.cuts; y = 1f0 - s.control.yardloss_prlost
    @inbounds begin
        d = t.dbh[it]
        k.cfcut += prem * t.cuft_vol[it]
        k.cmcut += prem * y * t.merch_cuft_vol[it]
        k.bfcut += prem * y * t.bdft_vol[it]
        k.sccut += prem * y * t.saw_cuft_vol[it]
        k.bacut += prem * d * d * 0.005454154f0
        k.tcut  += prem; k.this += prem
    end
    return nothing
end

# cuts.f:1381-1391 (DO 1100, per method, with the PRLOST/PRDSNG/PRCRWN in force): LOSS = PREM·PRLOST;
# DSNG += LOSS·PRDSNG, SSNG += LOSS·(1−PRDSNG), CTCRWN += PRCRWN·(PREM−LOSS) + LOSS·PRDSNG, TKCRWN += (1−PRCRWN)·(PREM−LOSS)
# (LYARD; without YARDLOSS PRLOST=0/PRCRWN=1 ⇒ CTCRWN += PREM, :1390). PREM is the method's DO-1100 trial removal (before
# DO 1700's .0005 residual rule; PROB−WK4 there can differ from it by rounding). ONE place feeds every per-record pool:
# Control.ev_dsng/ev_ssng (DO-1700 PREM2 → event-monitor removals, ECHARV via _cut_prem2), the FFE FMSCUT pools
# (fire.cut_acc DSNG/SSNG/CTCRWN/TKCRWN; CTCRWN summed left to right as cuts.f:1386-1387 writes it) and SVCUTS's.
@inline function _cut_yard_loss!(s::StandState, it::Integer, prem::Float32)
    c = s.control
    pl = c.yardloss_prlost; pd = c.yardloss_prdsng; pc = c.yardloss_prcrwn
    loss = prem * pl
    if pl > 0f0 && it <= length(c.ev_dsng)
        @inbounds c.ev_dsng[it] = c.ev_dsng[it] + loss * pd
        @inbounds c.ev_ssng[it] = c.ev_ssng[it] + loss * (1f0 - pd)
    end
    fs = s.fire
    if fs !== nothing && fs.active && haskey(s.coef.species, :v2t)
        a = get(fs.cut_acc, Int32(it), (0f0, 0f0, 0f0, 0f0, 0f0))
        fs.cut_acc[Int32(it)] = (a[1], a[2] + loss * (1f0 - pd), a[3] + loss * pd,
                                 (a[4] + (pc * (prem - loss))) + (loss * pd), a[5] + ((1f0 - pc) * (prem - loss)))
    end
    s.svs === nothing || svs_cut_record!(s, it, prem)            # SVCUTS's SSNG/DSNG/CTCRWN (svcuts.f)
    return nothing
end

# cuts.f:1651/1688 PREM2 = AMAX1(0.0, PREM − DSNG(IT) − SSNG(IT)): the removal less this CUTS's yarding loss.
@inline function _cut_prem2(s::StandState, it::Integer, prem::Float32)::Float32
    c = s.control
    it <= length(c.ev_dsng) || return max(0f0, prem)
    return @inbounds max(0f0, prem - c.ev_dsng[it] - c.ev_ssng[it])
end

# The YARDLOSS PRMS in force when CUTS reaches cut method `m`: the last activity 203 before it in OPSORT's (IDATE, ISEQ)
# order (opmerg.f), else the cuts.f:367-370 entry values. A cycle number is the cycle's start year;
# ISEQ is the keyword order (= jl schedule order). THINAUTO (jl icflag 1) is not one of the dated activities: FVS runs the
# automatic thin AFTER the whole activity list (cuts.f:1950-1956 IACTK=221, GO TO 50 — which does not reset PRLOST, that
# is :367-370 before it), so every YARDLOSS of this CUTS, whatever its date in the cycle, is in force for it.
# MEASURED FVSkt_up 196396140020004 THINAUTO 2012 + YARDLOSS 2025 (.4/.5/.7): the 2022 auto-thin's fuels move
# (FVS_Fuels 2022 Surface_lt3 2.6247528 vs 2.6192913 without the YARDLOSS).
function _yardloss_in_force!(s::StandState, acts, im::Integer, yr::Int32)
    eff(a) = Int32(act_year(s, a.year))
    km = acts[im].icflag == Int32(1) ? (typemax(Int32), typemax(Int)) : (eff(acts[im]), Int(im))
    c = s.control
    best = nothing; bk = (Int32(0), 0)
    @inbounds for (j, a) in enumerate(acts)
        a.icflag == Int32(203) || continue
        k = (eff(a), j)
        (k < km && (best === nothing || k > bk)) && (best = a; bk = k)
    end
    if best === nothing
        c.yardloss_prlost = 0f0; c.yardloss_prdsng = 0f0; c.yardloss_prcrwn = 1f0
    else
        c.yardloss_prlost = best.params[1]; c.yardloss_prdsng = best.params[2]; c.yardloss_prcrwn = best.params[3]
    end
    return nothing
end

# ICFLAGs of the cut METHODS cuts! applies (cuts.f GO TO (150,200,…) dispatch): THINAUTO 1, BTA/ATA/BBA/ABA 3-6, THINPRSC 7,
# THINDBH 8, xSALVAGE 9 (works as THINPRSC; the tussock moth schedules it), THINSDI 10, THINCC 11, THINHT 12, THINMIST 13, THINRDEN 14, THINPT 15, THINRDSL 16, THINQFA 17.
const _CUT_METHOD_FLAGS = (Int32(3), Int32(4), Int32(5), Int32(6), Int32(7), Int32(8), Int32(9), Int32(10), Int32(12), Int32(14), Int32(1),
                           Int32(11), Int32(17), Int32(15), Int32(16), Int32(13))

function cuts!(s::StandState; fint::Float32 = 5f0)
    mr_op_cuts_entry!(s)
    cheapo_vols!(s, :start)
    dbg_any(s) && dbg_wk4_cuts!(s)
    dbg_cuts_open!(s)
    dbg_any(s) && _tr_fmsalv(s)                             # cuts.f:386, called in every run
    rem = _cuts!(s; fint = fint)
    dbg_any(s) && (dbg_cuts_salv!(s, 0f0); _tr_miscpf(s))   # cuts.f:390, :423, for a CUTS without a due activity
    mr_op_autos!(s)
    # cuts.f:2000-2010: an FFE salvage (SALVTPA > 0) in a CUTS that removed no live tree (TCUT ≤ 0) gets its own SVS picture.
    sv = s.svs
    if sv isa SVSState && sv.salvtpa > 0f0
        rem.tpa <= 0f0 && svs_post_salvage!(s)
        sv.salvtpa = 0f0
    elseif sv === nothing && dbg_any(s) && pop!(_mrep(s).e, :tr_salvtpa, 0f0)::Float32 > 0f0
        rem.tpa <= 0f0 && svs_post_salvage!(s)
    end
    _cuts_prune!(s)                 # cuts.f:1870-2036 PRUNE, the last step of CUTS
    return rem
end

"""
    _cuts_prune!(s)

PRUNE (cuts.f:1870-2036, act 249; once per cycle — the .sum driver and grow_cycle! both call CUTS): for every PRUNE of
the cycle (OPFIND, OPSORT order; with no live record OPDEL1) PRMS = (method, FEET, proportion, species, DBH lo, DBH hi);
each matching record (IFIX species 0 all / <0 group, DLOW ≤ DBH < DHI) gets its crown ratio cut by the method: 1 prune to
FEET; 2/3 to FEET when that removes ≤ proportion of the crown, else (2) the proportion; 4 the proportion of the ratio;
5 FEET off the crown length; 6/7 like 2/3 on the crown length. CTCRWN(I) = 1 − (HT−new base)/(HT−old base) (≥ 0). An
activity that pruned a record calls FMPRUN (`_fmprun!`); one that pruned none is deleted.
"""
function _cuts_prune!(s::StandState)
    c = s.control
    fvscyc = Int32(Int(c.cycle) + 1)
    c.acts.prune_cycle == fvscyc && return
    c.acts.prune_cycle = fvscyc
    D = dbg(s, "CUTS"); D && dbg_cuts_close!(s, op_find!(s, 249))
    any(a -> a.icflag == Int32(249) && act_due(s, a.year), c.schedule) || return
    t = s.trees; ip = 0; op_find!(s, 249)
    for a in _cycle_acts(s, ScheduledActivity[x for x in c.schedule if x.icflag == Int32(249)])
        ip += 1
        t.n <= 0 && (op_del!(s, ip); continue)                           # OPDEL1
        imeth = unsafe_trunc(Int, a.params[1]); feet = a.params[2]; pprop = a.params[3]
        ispec = unsafe_trunc(Int, a.params[4]); dlow = a.params[5]; dhi = a.params[6]
        ctcrwn = zeros(Float32, t.n)
        iprun = 0
        D && rpt(s, "(' CUTS: PRUNE, IMETH=',I2,' FEET=',F7.2,' PPROP=',F7.2,' ISPEC=',I3,' DLOW=',F7.2,' DHI=',F7.2)", imeth, feet, pprop, ispec, dlow, dhi)
        @inbounds for i in 1:t.n
            sp_field_matches(c, ispec, t.species[i]) || continue
            (t.dbh[i] < dlow || t.dbh[i] >= dhi) && continue
            ioldcr = t.crown_pct[i]; hti = t.height[i]; cri = Float32(ioldcr)
            crlen = hti * cri / 100f0
            crbase = hti - crlen
            if imeth == 1 && feet > 0f0
                if feet > crbase
                    t.crown_pct[i] = unsafe_trunc(Int32, ((hti - feet) / hti) * 100f0 + 0.5f0)
                    (t.crown_pct[i] < 5 && ioldcr > 5) && (t.crown_pct[i] = Int32(5))
                    iprun += 1
                end
            elseif (imeth == 2 || imeth == 3) && feet > 0f0 && pprop > 0f0
                if feet > crbase
                    ftcut = feet - crbase; cutmax = crlen * pprop
                    if ftcut <= cutmax
                        t.crown_pct[i] = unsafe_trunc(Int32, ((hti - feet) / hti) * 100f0 + 0.5f0); iprun += 1
                    elseif imeth == 2
                        t.crown_pct[i] = unsafe_trunc(Int32, ((crlen - cutmax) / hti) * 100f0 + 0.5f0); iprun += 1
                    end
                end
            elseif imeth == 4 && pprop > 0f0
                t.crown_pct[i] = unsafe_trunc(Int32, cri * (1f0 - pprop) + 0.5f0); iprun += 1
            elseif imeth == 5 && feet > 0f0
                t.crown_pct[i] = unsafe_trunc(Int32, ((crlen - feet) / hti) * 100f0 + 0.5f0)
                (t.crown_pct[i] < 5 && ioldcr > 5) && (t.crown_pct[i] = Int32(5))
                iprun += 1
            elseif (imeth == 6 || imeth == 7) && feet > 0f0 && pprop > 0f0
                cutmax = crlen * pprop
                if feet <= cutmax
                    t.crown_pct[i] = unsafe_trunc(Int32, ((crlen - feet) / hti) * 100f0 + 0.5f0); iprun += 1
                elseif imeth == 6
                    t.crown_pct[i] = unsafe_trunc(Int32, ((crlen - cutmax) / hti) * 100f0 + 0.5f0); iprun += 1
                end
            end
            basnew = (1f0 - (Float32(t.crown_pct[i]) * 0.01f0)) * hti
            ctcrwn[i] = max(0f0, 1f0 - ((hti - basnew) / (hti - crbase)))
            D && rpt(s, "(' CUTS: PRUNE, I=',I4,' IOLDCR=',I3,' ICR=',I3,' DIFF=',I3,' OLD&NEW BASE HT=',2F7.1,' CTCRWN=',F6.3)", i, ioldcr, t.crown_pct[i], ioldcr - t.crown_pct[i], crbase, basnew, ctcrwn[i])
        end
        iprun > 0 && _fmprun!(s, ctcrwn)
        iprun > 0 ? op_done!(s, ip, current_cycle_year(s)) : op_del!(s, ip)
        D && rpt(s, "(' CUTS: PRUNE, IPRUN=',I4)", iprun)
    end
    return
end

# FMPRUN (fire/base/fmprun.f, every build): with FFE on, each record's pruned crown CROWNW(I,0:5)·CTCRWN(I)·P2T enters the
# category-2 down wood of its species' decay class (foliage → litter 10, sizes 1-5) — CTCRWN is the pruned crown FRACTION
# and FVS does not weight it by PROB(I) (kept) — then FMCROW recomputes CROWNW for the new crown ratios.
function _fmprun!(s::StandState, ctcrwn::Vector{Float32})
    fs = s.fire; d = dbg_any(s) && dbg(s, "FMPRUN")
    d && rpt(s, "(' ENTERING FMPRUN CYCLE = ',I2,' LFMON=',L2)", dbg_icyc(s), _tr_lfmon(s))
    (fs === nothing || !fs.active) && return
    t = s.trees
    @inbounds for i in 1:t.n
        sp = Int(t.species[i])
        xv = _ffe_crownw(s, i, sp, t.dbh[i], t.height[i], Int(t.crown_pct[i]))
        idc = ffe_dkr_cls(s, sp); x = ctcrwn[i] * _FM_P2T
        fs.cwd[10, 2, idc] += xv[1] * x
        for isz in 1:5; fs.cwd[isz, 2, idc] += xv[isz + 1] * x; end
        d && rpt(s, "(' I=',I4,' CTCRWN=',F5.3,' DBH=',F7.2,' ISP=',I3,' IDC=',I2,' X=',E10.4,' CROWNW=',6F9.2)", i, ctcrwn[i], t.dbh[i], sp, idc, x, xv...)
    end
    ffe_fmcrow!(s)
    return
end
function _cuts!(s::StandState; fint::Float32 = 5f0)
    # grincr.f:283 OLDBA=BA — the stand BA BEFORE CUTS, latched once per cycle (th[14]; cuts! may be re-entered post-thin
    # by the .sum/structure drivers). ORGANON's dgdriv.f:304-327 compares it with the post-thin BA to detect a thinning
    # (YST/BART/BABT → DG_THIN/HG_THIN). OC/OP only (the only consumers).
    if s.variant isa OregonCoast || s.variant isa Olympic
        th = s.calib.organon_thin
        if th[14] != Float32(s.control.cycle) + 1f0
            th[12] = s.plot.basal_area; th[14] = Float32(s.control.cycle) + 1f0
        end
    end
    s.control.lsprut && (s.plot.cycle_length = fint)  # IFINT (FINT) — sprout age for ESTUMP/SPRTHT
    evmon!(s)                       # EVMON phase 1 (grincr.f:270, before CUTS): fired events add this cycle's activities
    sched = s.control.schedule
    isempty(sched) && return _NO_REMOVAL
    # Year of the current cycle (matches summary_row): inventory year + cycle·period.
    # (cycle_year only stores the inventory year; later years are derived.)
    yr = Int32(current_cycle_year(s))   # IY schedule (TIMEINT/CYCLEAT-aware) = cycle START
    # Cycle END (next boundary) for OPCYCL containing-cycle bucketing: a DATED activity fires in the cycle
    # with IY(i) ≤ D < IY(i+1) (opcycl.f:58-64), NOT only when D is a cycle boundary. So a mid-cycle thin
    # (e.g. THINBBA 1995 in a 10-yr NE cycle 1990→2000) fires THIS cycle instead of never. Same gate as the
    # SIMFIRE `_fire_due` + the VOLUME-override timing. Boundary dates (SN 5-yr, D=cycle start) are unchanged.
    ce = Int32(cycle_year_at(s.control, Int(s.control.cycle) + 1))
    ce <= yr && (ce = yr + Int32(1))    # degenerate/last cycle ⇒ exact-match only
    yr in s.control.years_cut && return _NO_REMOVAL   # idempotent: already cut this year
    # Fresh ESTUMP cut log for this cycle (for ESUCKR). Cleared HERE — after the
    # idempotency guard — so the second (summary) cuts! call of the cycle, which
    # early-returns above, does not wipe the log the first call populated.
    s.control.lsprut && empty!(s.control.cut_log)
    # Effective activities this cycle: the dated ones (an IF/THEN event that fired put its activities on the
    # schedule dated IY(ICYC)+delay — evmon!).
    # THINAUTO (icflag 1) is a RECURRING auto-thin: from the cycle its date falls in (LAUTON, cuts.f:549-556) it re-evaluates the
    # AUTMAX stocking gate every cycle (:1850), with the parameters of the last THINAUTO card reached (AUTMIN/AUTMAX/AUTEFF).
    fvscyc = Int(s.control.cycle) + 1
    acts = ScheduledActivity[a for a in sched
                             if a.icflag == Int32(1) ? (a.year <= 0 || expn_date(s.control, a.year) < ce) :
                                                    a.year > 0 && opexpn_due(s.control, a.year, yr, ce, fvscyc)]
    # opexpn.f:50-100: a base activity dated ≤ 0 (a non-blank 0 date field) is copied into EVERY cycle, dated IY(ICYC) and
    # sequenced after every original (ISEQ = its copy slot) — MEASURED FVSie_up THINBBA 0.0: thinned 2007 and 2017.
    for a in sched
        (Int(a.year) <= 0 && a.icflag != Int32(1) && opexpn_due(s.control, 0, yr, ce, fvscyc)) &&      # (THINAUTO's recurring clause already has it)
            push!(acts, ScheduledActivity(run_dated(yr), a.icflag, a.params, a.aux))
    end
    # cuts.f:392-398 + :1850: any other cut method due this cycle (activities 223-237) sets LNOAUT, which suppresses THINAUTO.
    any(a -> a.icflag != Int32(1) && a.icflag in _CUT_METHOD_FLAGS, acts) && filter!(a -> a.icflag != Int32(1), acts)
    autos = filter(a -> a.icflag == Int32(1), acts)
    if length(autos) > 1
        last_auto = autos[end]
        key(a) = (act_year(s, a.year), a.year <= 0)
        for a in autos; key(a) >= key(last_auto) && (last_auto = a); end
        filter!(a -> a.icflag != Int32(1) || a === last_auto, acts)
    end
    isempty(acts) && return _NO_REMOVAL
    # OPFIND hands the cycle's activities out by date, then input order (opsort.f); THINAUTO runs after the DO 1400 loop
    # (cuts.f:1850 GO TO 50), so every modifier of the cycle precedes it whatever its date.
    sort!(acts; by = a -> a.icflag == Int32(1) ? typemax(Int) : act_year(s, a.year), alg = MergeSort)
    # SALVAGE/SALVSP/PILEBURN/FUELMOVE are FFE activities (fmsalv.f/fmtret.f/fmfmov.f), not cuts: a cycle whose only due
    # activities are those removes no tree, so the CUTS-entry zero-PROB TREDEL below must NOT run here — in FVS the start-of-
    # cycle DENSE (grincr.f) sees the uncompacted list and compaction happens later; compacting early re-ordered the
    # swap-from-end records ahead of that DENSE (RDPSRT tie order ⇒ PCT/PBAL ULPs ⇒ growth): jl SALVAGE-only AK
    # 10706662010497 Acc 63 vs live 62 while the same run without SALVAGE matched. FMSALV itself still runs here (cuts.f:386).
    # (ESTAB-only cycles — and any other cycle with no cut METHOD due — are handled by the `_CUT_METHOD_FLAGS` guard on the
    # early compaction below; one rule for the one Fortran mechanism.)
    # cuts.f:367-370: PRLOST/PRDSNG/PRCRWN are reset at every CUTS entry; a YARDLOSS (activity 203) sets them only for the
    # cut methods after it in this CUTS's date-then-input order (OPMERG → OPSORT(IDATE,ISEQ); cuts.f:1457-1463).
    cc0 = s.control
    cc0.yardloss_prlost = 0f0; cc0.yardloss_prdsng = 0f0; cc0.yardloss_prcrwn = 1f0
    if all(a -> a.icflag in (Int32(2501), Int32(2520), Int32(2523), Int32(2530), Int32(203), Int32(249)), acts)
        if rpt_on(s) && any(a -> a.icflag == Int32(203), acts)         # a YARDLOSS without a cut is done all the same (cuts.f:1457)
            ops = mr_cuts_open!(s, acts, yr)
            for (i, a) in enumerate(acts); a.icflag == Int32(203) && mr_cut_done!(s, ops, i, a, yr, true); end
        end
        (s.fire !== nothing && s.fire.active) && apply_salvage!(s)
    dbg_cuts_salv!(s, 0f0)
        return _NO_REMOVAL
    end
    # cuts.f:255-275 — CUTS ENTRY deletes the records that "GET HERE WITH ZERO PROB FROM PREVIOUS CYCLE MORTALITY"
    # (PROB≤1E-10, TREDEL swap-from-end) BEFORE any thinning is evaluated, so the cut's priority sort (IND2, RDPSRT
    # ties) and the ESTUMP stump order see the compacted list. The .sum driver calls cuts! AHEAD of grow_cycle!
    # (whose CUTS-entry TREDEL runs only after its start-of-cycle DENSE emulation), so a cycle with activities due
    # must compact here; a thin then re-DENSEs the compacted list, as FVS's post-cut density does. Idempotent.
    # Only a due cut METHOD needs that: with none due (e.g. only an ESTAB PLANT/NATURAL), FVS's CUTS removes nothing and
    # no DENSE follows, so the growth DGF reads the previous GRADD DENSE over the uncompacted list — grow_cycle!'s own
    # density emulation + CUTS-entry TREDEL reproduce that. Compacting here first re-summed BA over the compacted list:
    # MEASURED FVScs_up 152156768010661 PLANT 2017: cycle-2 BA 300.1094 (93 records) vs jl 300.10934 (27) ⇒ every EC
    # large-tree DG 1 ULP off ⇒ 2057 TCuFt 12316 vs 12317.
    # (Same cause, FVSwc_up 449724406489998 PLANT 2026: 87 cycle-2 DG off ⇒ 2036 TCuFt 8379 vs 8377. FVS calls CUTS every
    # cycle — grincr.f:302 — and re-DENSEs only when trees were removed, ONTREM(7)>0 at :318-321.)
    _cut_point_density!(s, acts)
    any(a -> a.icflag in _CUT_METHOD_FLAGS, acts) && cuts_entry_tredel!(s; save_ptbal = true)
    resize!(s.control.ev_wk3, s.trees.n); fill!(s.control.ev_wk3, 0f0)
    fill!(view(s.trees.yard_loss, 1:s.trees.n), 0f0)          # YRDLOS (cuts.f:362)
    resize!(s.control.ev_dsng, s.trees.n); fill!(s.control.ev_dsng, 0f0)   # cuts.f:358-361 DSNG/SSNG zeroed per CUTS
    resize!(s.control.ev_ssng, s.trees.n); fill!(s.control.ev_ssng, 0f0)
    (sv = s.svs) isa SVSState && (fill!(sv.ssng, 0f0); fill!(sv.dsng, 0f0); fill!(sv.ctcrwn, 0f0))   # SVCUTS's, likewise
    # FMSALV (cuts.f:386): the FFE salvage runs at CUTS entry, BEFORE this cycle's thin — so it never salvages the
    # standing yarding-loss snags the thin is about to make (FMSCUT's FMSADD at cuts.f:1823).
    (s.fire !== nothing && s.fire.active) && apply_salvage!(s)
    dbg_cuts_salv!(s, 0f0)
    # PASS 1 — MINHARV (cuts.f:400), which CUTS reads before its DO 1400 loop.
    cc = s.control
    @inbounds for act in acts
        if act.icflag == Int32(200)        # MINHARV (cuts.f:400): set the harvest-minimum thresholds
            cc.ba_min = act.params[1]; cc.tcf_min = act.params[2]; cc.cf_min = act.params[3]
            if s.variant isa Union{Southern,CentralStates,LakeStates,Northeast} || cc.fia_nvb      # SCFMIN stays 0 elsewhere
                cc.scf_min = act.params[4]
            elseif act.params[4] > 0f0
                errgro!(s, 53)
            end
            cc.bf_min = act.params[5]
        end
    end
    # ECON PRETEND (cuts.f:381 GETISPRETENDACTIVE): the trial thin is VALUED but never performed.
    pretend = _ec_cut_on(s) && s.econ.calc.is_pretend_active
    cl_armed = s.control.cutlist_capture !== nothing       # FVS_CutList sink (DBSCUTS needs WK3 = PROB − WK4)
    al_armed = s.control.atrtlist_capture !== nothing      # FVS_ATRTList sink (DBSATRTLS: post-thin PROB, pre-TREDEL layout)
    fvb_armed = s.control.fvb.cutdb != 0 || s.control.fvb.atrdb != 0   # DBS_FIAVBC_CUTLST/ATRTLS (cuts.f:1739/1741)
    s.fire === nothing || empty!(s.fire.cut_acc)            # cuts.f:358-361 SSNG/DSNG/CTCRWN/TKCRWN zeroed per CUTS
    # AUTOES (IE/EM): pre-thin stand TPA (ONTCUR) for the removal-fraction XTES=ONTREM/ONTCUR the establishment
    # scheduler reads. Captured here (before any thinning method mutates trees.tpa), stashed at the return.
    autoes_pre_tpa = 0f0
    autoes_pre_cuft = 0f0
    if s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai || s.variant isa CentralIdaho ||
       s.variant isa SoutheastAlaska   # estb/ak esnutr.f LAUTAL (see the stash below)
        ind = Vector{Int32}(undef, s.trees.n); _rdpsrt!(view(s.trees.dbh, 1:s.trees.n), ind)
        @inbounds for k in s.trees.n:-1:1                        # PCTILE sums from the smallest tree up (gradd.f:289, 315)
            i = Int(ind[k])
            autoes_pre_tpa  += s.trees.tpa[i]
            autoes_pre_cuft += s.trees.tpa[i] * s.trees.cuft_vol[i]   # ONCUR: OCVCUR(7) total cubic vol
        end
    end
    # SETPTHIN/THINPT point state for this CUTS call (cuts.f:461-462 JPNUM=0, LPTALL=.FALSE.; :315-321 LPTGROUP, JPT):
    # SETPTHIN sets it in activity order (pass 2); ITHNPN/ITHNPA persist across cycles in s.control (CONTRL).
    pst = _PtState(0, false, false, 0, 0)
    _miscpf!(s, yr, ce)                                     # cuts.f:423 CALL MISCPF(PRFMIS)
    dbg_any(s) && _tr_miscpf(s)
    # PASS 2 — cut METHODS.
    rem = _NO_REMOVAL
    applied = false
    last_ic = Int32(0)                                      # ICFLAG of the last cut method processed (cuts.f:535)
    icut = Int32(0)                                         # ICUT of the last SDI, cover or density thinning (cuts.f:791)
    # cuts.f:460 TREES=ONTCUR(7): the stand TPA before any thinning, as PCTILE summed it (smallest DBH first) — not the record-
    # order sum (MEASURED FVSie_up rdin_kw ie_o_vanish THINBTA 2003 0: TREES 41B4FC79, record order 41B4FC75 = TCUT ⇒ REMTPA 0
    # and the label-1400 rule never fired in jl).
    trees0 = _ontcur_tpa(s)
    dbg_cuts_trial!(s)
    k = s.control.cuts; _cuts_trial_begin!(k, s.trees)      # cuts.f:451-459 WK4 = PROB, CFCUT … TCUT = 0
    ops = mr_cuts_open!(s, acts, yr)                        # the report's dispositions (OPFIND, cuts.f:403-429)
    @inbounds for (ai, act) in enumerate(acts)
        ic = act.icflag
        # only CUTS methods here; establishment (427/430/431), the SPECPREF (201) and
        # SETPTHIN (248) modifiers are consumed elsewhere.
        if ic == Int32(248)                                 # SETPTHIN (cuts.f:490-528), in activity order
            _setpthin!(s, act, pst)
            mr_cut_done!(s, ops, ai, act, yr, pst.jpnum != 0 || pst.lptall)
            continue
        end
        # The modifiers take effect in activity order (cuts.f:1409-1430): one filed after a thin of the same cycle misses
        # that thin and stays in force for later cycles.
        ic == Int32(201) && _apply_specpref!(s, act)
        ic == Int32(206) && _apply_spleave!(s, act)
        if ic == Int32(202)                                 # TCONDMLT (cuts.f:1424-1428)
            p = act.params; w(k) = k <= length(p) ? p[k] : 0f0
            cc.total_wt = w(1); cc.special_wt = w(2)
            cc.thin_ba_wt = w(3); cc.thin_ccf_wt = w(4); cc.thin_tpa_wt = w(5)
        end
        ic in _CUT_METHOD_FLAGS || (mr_cut_done!(s, ops, ai, act, yr, true); continue)
        k.this = 0f0; k.chpr = NaN32; k.opdone = false
        _yardloss_in_force!(s, acts, ai, yr)                # YARDLOSS (203) processed before this method (cuts.f:1457)
        ic == Int32(15) || (pst.jpnum = 0)                  # cuts.f:536 IF(ICFLAG .NE. 15) JPNUM=0
        applied = true
        last_ic = ic
        ic in (Int32(10), Int32(11), Int32(14), Int32(15), Int32(16)) && (k.lpdbh = true; icut = unsafe_trunc(Int32, act.params[6]))   # cuts.f:791, :797
        # each method makes its trial cut (DO 1100) on the WK4 the previous ones left; nothing is removed until DO 1700
        (ic == Int32(8) || ic == Int32(12)) ? _thindbh!(s, act) : # DBH-class / HT-class residual
            (ic == Int32(7) || ic == Int32(9)) ? _thinprsc!(s, act) :                     # prescription (cut-code marked)
            ic == Int32(10) ? _thin_sdi!(s, act) :                     # THINSDI (Zeide target SDI)
            ic == Int32(14) ? _thin_rden!(s, act) :                    # THINRDEN (Curtis RD)
            ic == Int32(16) ? _thin_rdsl!(s, act) :                    # THINRDSL (SILVAH RD, NE only)
            ic == Int32(13) ? _thin_mist!(s, act) :                    # THINMIST (dwarf-mistletoe rating)
            ic == Int32(1)  ? _thin_auto!(s, act) :                    # THINAUTO (auto to normal stocking)
            ic == Int32(11) ? _thin_cc!(s, act) :                      # THINCC (crown cover)
            ic == Int32(17) ? _thin_qfa!(s, act; icut, pst) :                     # THINQFA (Q-factor distribution)
            ic == Int32(15) ? _thinpt_dispatch!(s, act, pst) :            # THINPT (point / all points / point group)
            (ic in (Int32(3), Int32(4), Int32(5), Int32(6))) ? _thin_sorted!(s, act) :  # BTA/ATA/BBA/ABA
            nothing
        ic == Int32(15) || _points_after!(s, act, pst)
        mr_cut_done!(s, ops, ai, act, yr, k.this > 0f0, k.chpr, k.opdone)
    end
    # label 1400 on: the trial cuts are complete. WK4 = what they left, PROB back in place for the MINHARV test and DO 1700.
    t = s.trees; prob0 = k.prob0
    wk4 = Float32[t.tpa[i] for i in 1:length(prob0)]
    @inbounds for i in eachindex(prob0); t.tpa[i] = prob0[i]; end
    tcut_pos = k.tcut > 0f0                                 # cuts.f:1531 IF(TCUT.LE.0.0) GO TO 1950
    if tcut_pos
        _cuts_trivial_remainder!(k, t, wk4, trees0)         # cuts.f:1532-1553
        # MINHARV (cuts.f:1566-1591): the CUTS-wide trial sums against the harvest minimums (0 by default); short of any of
        # them the whole cut is canceled. ECON PRETEND always takes the cancel branch, and only when the minimums ARE met
        # enters DO 1700, where every record jumps to 1640 (:1623) → ECHARV on PREM=PROB−WK4 → 1700 (:1675) WITHOUT being
        # removed. ICFLAG=1 (THINAUTO last) → GO TO 2000 (:1447) before that ⇒ nothing is valued.
        met = k.bacut >= cc.ba_min && k.cmcut >= cc.cf_min && k.bfcut >= cc.bf_min && k.cfcut >= cc.tcf_min &&
              k.sccut >= cc.scf_min
        if pretend || !met
            (met && last_ic != Int32(1)) && _cuts_do1700!(s, wk4; pretend = true)
            last_ic == Int32(1) || (mr_cuts_cancel!(s, ops); fill!(view(s.trees.yard_loss, 1:s.trees.n), 0f0))  # cuts.f:1569-1583
            push!(s.control.years_cut, yr)   # evaluated: the 2nd (grow_cycle!) cuts! call must not value it again
            s.fire === nothing || (empty!(s.fire.pend_cut); empty!(s.fire.cut_acc))
            return _NO_REMOVAL
        end
        dbg_cuts_1700!(s)
        _cuts_do1700!(s, wk4)
        dbg_cuts_tree!(s, 0)
    end
    if applied
        push!(s.control.years_cut, yr)
        # cuts.f:1535 IF(TCUT.LE.0.0) GO TO 1950 skips PRTRLS(2)/(3) and the FIAVBC lists: a THINBTA whose stand is already
        # below target writes no after-treatment list. MEASURED FVScr_up 742164474290487 THINBTA 2024 100 (BA < 100): no
        # FVS_ATRTList / FVS_FIAVBC_ATRTList table (jl wrote every record).
        tcut_pos && for iwho in 2:3                            # the text of PRTRLS(2)/(3) and FVSSTD(2)
            mr_op_lists!(s, iwho, Int(s.control.cycle) + 1); mr_tree_lists!(s, iwho, Int(s.control.cycle) + 1)
        end
        tcut_pos && fill!(view(s.trees.yard_loss, 1:s.trees.n), 0f0)                                                # cuts.f:1749-1751
        (cl_armed && tcut_pos) && _cutlist_capture!(s)  # PRTRLS(2) → DBSCUTS (cuts.f:1740, after DO 1700, before TREDEL)
        (al_armed && tcut_pos) && _atrtlist_capture!(s)           # PRTRLS(3) → DBSATRTLS (cuts.f:1740, right after PRTRLS(2))
        (fvb_armed && tcut_pos) && fiavbc_cut_capture!(s, prob0, yr)   # DBS_FIAVBC_CUTLST / _ATRTLS (cuts.f:1739/1741)
        (!tcut_pos || (s.svs === nothing && !dbg_any(s))) || svs_svcuts!(s)   # SVCUTS (cuts.f:1755): cut objects + "Post cutting" picture
        tcut_pos && cheapo_vols!(s, :cut)                    # ECREMS (cuts.f:1759)
        dbg_any(s) && dbg_cuts_fmscut!(s, false)
        tcut_pos && fmscut_removal!(s)              # FMSCUT TONRMH/BIOREM(1) (cuts.f:1823, before TREDEL)
        dbg_any(s) && dbg_cuts_fmscut!(s, true)
        # cuts.f:1535: with TCUT ≤ 0 CUTS leaves before PCTILE and DIST (a DIST would use up IFST = 1 and take its sample
        # trees from a removal of zero)
        tcut_pos && (rem = _cuts_pctile_removals!(s))   # ONTREM(7)/OCVREM(7)/OMCREM(7)/OSCREM(7)/OBFREM(7) (cuts.f:1772-1786)
        if rem.tpa > 0f0                            # TREDEL (+RDTDEL, +FMKILL crown carry): swap-from-end (oracle's exact post-thin layout)
            svs_tdel!(s, 0f0); dl = _dub_stash_live(s)
            n0 = s.trees.n; pct = s.variant isa SouthCentralOregon ? _cuts_pct_left(s) : nothing
            dbg_vols_del!(s, 0f0)
            mv = dbg_any(s) ? _dbg_wk4_hook(s, _record_move_hook(s)) : _record_move_hook(s)
            tredel_compact!(s.trees; onmove = pct === nothing ? mv : _pct_move_hook(pct, mv))
            pct === nothing || for i in s.trees.n+1:n0; s.trees.stale_pct[i] = pct[i]; end       # so/smhtgf.f:234 reads PCT(27) of an empty slot
            _dub_stash_trim!(s, dl)                 # cycle-1 thin: the DO-220 DG follows its record (EXTRA, ttsp1)
            s.trees.n < n0 && (s.density.ind_resorted = true)   # cuts.f:1839-1840 IND re-sort after an IVAC>0 TREDEL
            mr_residual!(s, s.trees.n < n0)
        end
    end
    # FMSCUT's FMSADD(IY(ICYC),2) (fmscut.f:157, end of CUTS): bin this cut's standing yarding-loss snags
    if s.fire !== nothing && !isempty(s.fire.pend_cut)
        pc = [(Int(x[1]), x[2], x[3], x[4], x[5], x[6], x[7]) for x in s.fire.pend_cut]
        empty!(s.fire.pend_cut)
        fmsadd_bin!(s, pc, Int(yr); ityp = 2, bolefn = _r6_snag_bolefn(s))
    end
    # AUTOES (IE/EM): stash the within-cycle removal fraction for the establishment scheduler (esnutr.f LAUTAL).
    # ★ #143 (2026-08-06): live esnutr.f:271-275 uses XTES=AMAX1(XTPA,XCUF) — the MAX of the TPA-removal fraction
    # (ONTREM(7)/ONTCUR(7)) AND the CUBIC-VOLUME-removal fraction (OCVREM(7)/OCVCUR(7)). jl previously used only the
    # TPA fraction, so an OVERSTORY thin (removes few TREES = low XTPA but high VOLUME = high XCUF) failed to trip the
    # LAUTAL removal trigger (xtes<THRES1) and fell through to the LINGRW ingrowth tally — WRONG tally type. Measured
    # repro 12343703010690: live fired NTALLY=1 (removal) at icyc2/4, jl fired ntally=99 (ingrowth). Add the XCUF term.
    # EM compiles the identical estb/esnutr.f (FVSem_buildDir == FVSie_buildDir), so its thins trip the LAUTAL tally too:
    # MEASURED FVSem_g16 196378260020004 thinbba @2022 "XTPA XCUF= 0.950 0.456" ⇒ NTALLY=1, IDSDAT=2022 — jl (IE-gated)
    # ran the post-thin tally as ingrowth (NTALLY 99, TIME=SHORTY) ⇒ 127 vs live 182 TPA at 2032.
    # AK: ak/esnutr.f:282-290 forms the same XTPA/XCUF (LONE .OR. XTPA.GE.THRES2 .OR. XCUF.GE.THRES2 — equivalent to XTES);
    # without it a thinned AK stand never tripped LAUTAL and ran the INGRO tally (ITPP capped at MAXING=3 instead of
    # MAXTPP=21): MEASURED FVSak_g16 10709344010497 thinbba 2016 regen 76.5 TPA live / 33.3 jl.
    # CI compiles the same estb/esnutr.f (FVSci_sourceList.txt): MEASURED FVSci_up forest 117 THINBTA 2000 + AUTALLY +
    # STOCKADJ 2.0 — "IN ESTAB … KDT= 2009 IDSDAT= 2000 NTALLY= 1" (jl, CI-gated out, never fired the tally: 2010 TPA 82 vs 1494).
    if (s.variant isa InlandEmpire || s.variant isa EasternMontana || s.variant isa Kootenai || s.variant isa CentralIdaho ||
        s.variant isa SoutheastAlaska) && rem.tpa > 0f0 && autoes_pre_tpa > 0f0
        xtpa = rem.tpa / autoes_pre_tpa
        xcuf = autoes_pre_cuft > 0f0 ? rem.cuft / autoes_pre_cuft : 0f0
        s.estab.last_xtes = max(xtpa, xcuf)
        dbg_any(s) && (_mrep(s).e[:esn_xtpa] = xtpa)
        s.estab.last_ontrem = rem.tpa; s.estab.last_xcuf = xcuf     # for WRD RDRDEL's ONTCUR(7) refresh (rd_rdel!)
    end
    # ONTREM(7): this cycle's removed TPA (cuts.f), read by crown.f:479's OLDPCT reset; cleared at the cycle end
    # (fvs.f:432). cuts! can run twice per cycle (the .sum writer's pre-growth call, then grow_cycle!'s idempotent one).
    rem.tpa > 0f0 && (s.control.total_removal = rem.tpa)
    return rem
end

# SPECPREF (cuts.f label_1200): set the per-species cut preference IORDER (added to
# the RDPSRT priority, so a higher value ⇒ that species is removed first). params[1]
# = species (>0 single, 0 all, <0 SPGROUP group), params[2]
# = preference value.
function _apply_specpref!(s::StandState, act::ScheduledActivity)
    isp = unsafe_trunc(Int, act.params[1]); pref = unsafe_trunc(Int32, act.params[2])   # IFIX / INT
    pref_v = s.control.cut_pref
    if isp == 0
        fill!(pref_v, pref)
    elseif isp > 0
        1 <= isp <= MAXSP && (pref_v[isp] = pref)
    elseif -isp <= length(s.control.sp_groups)        # SPGROUP group −isp (cuts.f label_1200)
        @inbounds for sp in s.control.sp_groups[-isp]
            1 <= sp <= MAXSP && (pref_v[sp] = pref)
        end
    end
    return
end

# SPLEAVE (cuts.f:1466): set the per-species LEAVESP flag — a "left" species is excluded from
# every thin. params[1] = species (<0 SPGROUP group / 0 reset ALL to false / >0 single), params[2]
# = flag (>0 ⇒ leave, else don't leave).
function _apply_spleave!(s::StandState, act::ScheduledActivity)
    lv = s.control.leave_species
    isp = round(Int, act.params[1]); flag = act.params[2] >= 0.5f0
    if isp < 0
        g = -isp
        (1 <= g <= length(s.control.sp_groups)) || return
        @inbounds for sp in s.control.sp_groups[g]; 1 <= sp <= length(lv) && (lv[sp] = flag); end
    elseif isp == 0
        fill!(lv, false)
    else
        1 <= isp <= length(lv) && (lv[isp] = flag)
    end
    return
end

# Empty species-group table — the default for cuts that don't filter by a SPGROUP group
# (a const sentinel, so the common path allocates nothing).
const _NOGROUPS = Vector{Int32}[]

# Does species `sp` match a cut's species field `ispcut`? 0 = all, >0 = that species,
# <0 = every member of SPGROUP group −ispcut (cuts.f resolves group names to −index).
@inline function _sp_in_cut(sp_groups::Vector{Vector{Int32}}, ispcut, sp)
    ispcut == 0 && return true
    ispcut > 0 && return ispcut == sp
    g = -ispcut
    return g <= length(sp_groups) && (Int32(sp) in sp_groups[g])
end

# CLSSTK (cutstk.f): TPA (jtyp=1) or basal-area (jtyp=2) stocking over the trees in
# the DBH/HT/species class, using the pre-thin TPA copy `wk4`.
@inline function _clsstk(s::StandState, wk4, n, jtyp, ispcut, dl, du, hl=0f0, hu=999f0,
                         sp_groups::Vector{Vector{Int32}}=_NOGROUPS)
    t = s.trees; cstock = 0f0
    @inbounds for i in 1:n
        _cut_eligible(s, i, ispcut, dl, du, hl, hu, sp_groups) || continue
        # cutstk.f CLSSTK: CSTOCK=CSTOCK+TPA*(D*D*0.005454154) — the per-tree BA factor first, then ×TPA (REAL*4;
        # jl's (TPA·D²)·0.005454154 rounds differently ⇒ REMOVE and the last record's partial PREM ULPs off: MEASURED
        # FVSie_g16 3027007010690 THINBBA 2006: record 19 cut 5.32047272, jl 5.32045555).
        cstock += jtyp == 2 ? wk4[i] * (t.dbh[i] * t.dbh[i] * _BA_PER_TREE) : wk4[i]
    end
    return cstock
end

# WK2 eligibility (cuts.f:611-648): DBH in [dl,du) and HT in [hl,hu) and species included
# (ispcut: 0 = all, >0 = one species, <0 = SPGROUP group, via `sp_groups`). A species flagged
# by SPLEAVE (leave_species) is never eligible — it's left out of both stocking and removal.
@inline function _cut_eligible(s::StandState, i, ispcut, dl, du, hl=0f0, hu=999f0,
                               sp_groups::Vector{Vector{Int32}}=_NOGROUPS)
    t = s.trees
    sp = t.species[i]
    @inbounds s.control.leave_species[sp] && return false   # SPLEAVE: leave this species
    d = t.dbh[i]
    (d < dl || d >= du) && return false
    h = t.height[i]
    (h < hl || h >= hu) && return false
    return _sp_in_cut(sp_groups, ispcut, sp)
end

# THINDBH/THINHT (cuts.f label_325→355→550→1100): thin the species class to a residual
# TPA (ctpa) and/or basal area (cba). The class is bounded by DBH (THINDBH, ICFLAG 8) or
# by HEIGHT (THINHT, ICFLAG 12) — VALMIN/VALMAX hold DBH or HT accordingly (cuts.f:637).
# cuteff = remove/cstock is applied to each eligible record's TPA in record order until
# the removal budget is spent (the last record is partial); the residual replaces PROB.
function _thindbh!(s::StandState, act::ScheduledActivity; wk4ext::Union{Nothing,Vector{Float32}} = nothing, jpnum::Int = 0)
    t = s.trees; n = t.n
    n == 0 && return nothing
    p1, p2, _eff, spf, ctpa_in, cba_in = act.params
    ispcut = floor(Int32, spf)
    if act.icflag == Int32(12)                         # THINHT: class on height
        dlo = 0f0; dhi = 999f0; hlo = p1; hhi = p2 < p1 ? 9999f0 : p2
    else                                               # THINDBH: class on DBH
        dlo = p1; dhi = p2 < p1 ? 9999f0 : p2; hlo = 0f0; hhi = 999f0
    end
    ctpa = max(0f0, ctpa_in); cba = max(0f0, cba_in)
    lbarea = cba > 0f0
    jtyp = lbarea ? 2 : 1

    grps = s.control.sp_groups                         # SPGROUP table (for ispcut<0)
    wk4 = wk4ext === nothing ? Float32[t.tpa[i] for i in 1:n] : wk4ext   # pre-thin PROB copy (THINQFA: the shared WK4)
    cstock = _clsstk(s, wk4, n, jtyp, ispcut, dlo, dhi, hlo, hhi, grps)
    if cstock <= 0f0                                   # REMOVE stays 99999: DO 1100 cuts nothing, but leaves IND2 in record order
        s.control.cuts.opdone = true
        return wk4ext === nothing ? _cuts_trial_end!(s, 1:n, wk4) : nothing
    end
    remove = cstock - (ctpa + cba)
    remove <= 0f0 && (wk4ext === nothing && (s.control.cuts.chpr = 0f0); return nothing)   # cuts.f:753 PRMS(3) = MAX(0,CUTEFF)
    s.control.cuts.opdone = true
    # FVS removes PROB·CUTEFF (cuts.f:1204, PRMS(3)=field 4) per record, accumulating to the
    # REMOVE budget (=cstock−residual). With a residual target the budget binds, so the uniform
    # `remove/cstock` reaches the same total (the partial last record lands on it). With NO
    # residual (CTPA=CBA=0) the budget is all of cstock, so CUTEFF (< 1) is what bounds the cut —
    # there the input efficiency caps it (blank field ⇒ the global CUTEFF, default 1.0).
    eff_cap = (ctpa + cba) > 0f0 ? 1f0 : (_eff > 0f0 ? _eff : s.control.cut_eff)
    cuteff = min(eff_cap, remove / cstock)
    (wk4ext === nothing && (ctpa + cba) > 0f0) && (s.control.cuts.chpr = cuteff)      # cuts.f:754 OPCHPR (PRMS(3))

    # removed totals (per-acre, gross): Σ prem·{1, CFV, MCFV, SCFV, BFV}
    totcut = 0f0
    @inbounds for i in 1:n
        (jpnum > 0 && t.plot_id[i] != jpnum) && continue    # LINCL's point test; the class stock is the stand's (CLSSTK with 0)
        _cut_eligible(s, i, ispcut, dlo, dhi, hlo, hhi, grps) || continue
        d = t.dbh[i]
        prem = wk4[i] * _cut_share(s, i, 0, cuteff)
        prem > wk4[i] && (prem = wk4[i])
        prem <= 0f0 && continue
        cut_v = lbarea ? prem * d * d * _BA_PER_TREE : prem
        xleft = remove - (totcut + cut_v)
        if xleft < 0f0                                  # last record: partial cut
            prem = ((xleft + cut_v) / cut_v) * prem
            cut_v = remove - totcut
        end
        totcut += cut_v
        _do1100_commit!(s, wk4, i, prem)
    end
    wk4ext === nothing || return nothing            # THINQFA: DO 1700 runs ONCE after every class (_thin_qfa!)
    return _cuts_trial_end!(s, 1:n, wk4)
end

# THINPRSC (cuts.f label 300 → 550, ICFLAG 7): removes the records PRE-MARKED with a cut code in the tree data, at cutting
# efficiency CUTEFF = PRMS(1) (initre.f:1194-1196 fills a blank with EFF; an explicit 0 removes nothing). Selection
# (cuts.f:1108-1121, WK2 at label 750): NPS = 1 (no 3rd field) ⇒ KUTKOD ≥ 2; NPS = 2 ⇒ KUTKOD = KUTNOW = IFIX(PRMS(2))
# (initre.f:1201-1207; `params[3]` carries NPS). KUTNOW = −1 (rFVS's fvsCutNow) takes from each record the share the caller put
# in WK6 (cuts.f:196-198, 1115-1116, 1201), whatever CUTEFF; from a keyword file WK6 holds the last pass's leftovers: nothing is
# selected here. All species, all DBH, LNOCUT false, no SPLEAVE (LINCL is only tested at label 800). LSPECL ⇒ record order.
# DO 1100 (cuts.f:1191-1399): PREM = WK4·CUTEFF capped at WK4, booked through _do1100_commit! (yarding loss, WK4) like every
# other method; DO 1700 (_cuts_do1700!) then removes PROB − WK4 with the .0005 / 1E-5 rules and books TCUT/WK3/ESTUMP.
function _thinprsc!(s::StandState, act::ScheduledActivity)
    t = s.trees; n = t.n
    n == 0 && return nothing
    cuteff = act.params[1]
    nps = act.params[3] >= 2f0 ? 2 : 1
    kutnow = trunc(Int32, act.params[2])
    api = s.control.ev_x.api; wk6 = (api === nothing ? Float32[] : api.wk6)::Vector{Float32}; share = nps == 2 && kutnow == Int32(-1)
    nps == 2 && (s.control.cuts.wk2_share = share)                       # KUTNOW, kept for the methods that follow (_cut_share)
    (share && isempty(wk6)) && return nothing
    s.control.cuts.opdone = true
    wk4 = Float32[t.tpa[i] for i in 1:n]
    @inbounds for it in 1:n
        w = share && it <= length(wk6) ? wk6[it] : 0f0
        (share ? w > 0f0 : nps == 1 ? t.cut_code[it] >= Int32(2) : t.cut_code[it] == kutnow) || continue
        prem = wk4[it] * (share ? w : _cut_share(s, it, 0, cuteff))
        prem > wk4[it] && (prem = wk4[it])
        prem <= 0f0 && continue
        _do1100_commit!(s, wk4, it, prem)
    end
    return _cuts_trial_end!(s, 1:n, wk4)
end

# Static (non-size) part of the RDPSRT cut-priority weight (cuts.f:1074):
#   IORDER[sp] (SPECPREF) + TCWT·IMC (TCONDMLT condition weight) + SPCLWT·ISPECL (special status).
# IMC is the tree's mortality/condition code clamped to 1..3 for live trees (intree.f:621). A higher
# weight ⇒ removed earlier. Defaults (TCWT=SPCLWT=0) leave just the species preference, so the
# common path is unchanged.
# MISCPF (mistoe/miscpf.f), called at every CUTS entry (cuts.f:423): each MISTPREF card due by now (OPFIND/OPDONE —
# a card is folded in once, in its own cycle; PRFMST persists in MISCOM) sets PRFMST(ISPC,IDMR) = pref(IDMR)·MISFIT(ISPC)
# for its species, or for every species when ISPC = 0 (miscpf.f:80-99). Only the variants that link the mistoe/ model
# have MISFIT; elsewhere exmist.f's MISCPF leaves PRFCUT at 0. jl's cuts! is reached only in cycles with something due,
# so a card dated in an earlier cut-free cycle is folded in at the next call — PRFMST is only read by CUTS.
function _miscpf!(s::StandState, yr::Int32, ce::Int32)
    c = s.control
    isempty(c.mistpref) && return
    due(d) = d <= 0 || expn_date(c, d) < ce
    any(x -> due(Int(x[1])), c.mistpref) || return
    misfit = _dm_report_variant(s.variant) ?
             first(_mis_tables(s.variant)) : Int32[]
    mf(sp) = (1 <= sp <= length(misfit)) ? Float32(misfit[sp]) : 0f0
    # OPSORT: by date; the copy of an undated card for this cycle after the cards of the same year, and again in every later cycle
    todo = sort!([x for x in c.mistpref if due(Int(x[1]))]; by = x -> (act_year(s, x[1]), x[1] <= 0), alg = MergeSort)
    for (_, isp, pr) in todo
        for sp in (isp == 0 ? (1:nspecies(s.variant)) : (Int(isp):Int(isp))), k in 1:6
            c.prfmst[sp, k] = pr[k] * mf(sp)
        end
    end
    filter!(x -> x[1] <= 0 || !due(Int(x[1])), c.mistpref)
    return
end

"""
    _cut_key(s, i, lbelow) -> Float32

The thinning priority WK2 of record `i` (cuts.f:1068-1080): XSZ (DBH, or HT when LPDBH is off; negative from below) + IORDER +
TCWT·IMC + SPCLWT·ISPECL + PBAWT·PTBAA(IP) + PCCFWT·PCCF(IP) + PTPAWT·PTPA(IP), summed left to right in REAL*4, then the mistletoe preference PRFMIS.
"""
@inline function _cut_key(s::StandState, i::Integer, lbelow::Bool)
    c = s.control; t = s.trees
    xsz = c.cuts.lpdbh ? t.dbh[i] : t.height[i]
    lbelow && (xsz = -xsz)
    imc = Int(t.mort_code[i]); imc = imc <= 0 ? 1 : imc > 3 ? 3 : imc
    w = xsz + Float32(c.cut_pref[t.species[i]]) + c.total_wt * Float32(imc) + c.special_wt * Float32(t.special[i])
    if _cut_point_wts(c)
        k = c.cuts; ip = Int(t.plot_id[i])
        w = w + c.thin_ba_wt * k.ptbaa[ip] + c.thin_ccf_wt * k.pccf[ip] + c.thin_tpa_wt * k.ptpa[ip]
    end
    # cuts.f:1080 `IF(IDMR.GT.0) WK2(I)=WK2(I)+PRFMIS(IS,IDMR)` (MISGET's IDMR: 0 outside the mistoe/ variants)
    idmr = t.dmr[i]
    (idmr > 0 && _dm_report_variant(s.variant)) && (w += c.prfmst[t.species[i], idmr])
    return w
end

@inline _cut_point_wts(c::Control) = c.thin_ba_wt != 0f0 || c.thin_ccf_wt != 0f0 || c.thin_tpa_wt != 0f0

# PTBAA / PCCF / PTPA for TCONDMLT's point weights, as the last DENSE (gradd.f:192/244, or CRATET's closing one at the first
# cycle) left them in COMMON: over the list before the CUTS-entry TREDEL. The run's own density arrays are left untouched.
function _cut_point_density!(s::StandState, acts)
    (_cut_point_wts(s.control) || acts === nothing || any(a -> a.icflag == Int32(202), acts)) || return
    k = s.control.cuts; d = s.density
    b0 = copy(d.point_ba); l0 = copy(d.point_bal); c0 = copy(d.point_ccf); p0 = copy(d.point_tpa)
    cratet = _fvs_ind_lifecycle(s.variant) && s.control.cycle == Int32(0) && !d.ind_resorted
    point_basal_area!(s; cratet_ind = cratet); point_density!(s)
    k.ptbaa = copy(d.point_ba); k.pccf = copy(d.point_ccf); k.ptpa = copy(d.point_tpa)
    copyto!(d.point_ba, b0); copyto!(d.point_bal, l0); copyto!(d.point_ccf, c0); copyto!(d.point_tpa, p0)
    return
end

# THINBTA/ATA/BBA/ABA (cuts.f label_200/225/250/275): thin the DBH/HT class from
# below (BTA/BBA) or above (ATA/ABA) to a residual TPA (BTA/ATA) or BA (BBA/ABA).
# Trees are ranked by size (RDPSRT, descending priority: −DBH from below ⇒ smallest
# first; +DBH from above ⇒ largest first) and whole records are removed (×cuteff)
# until the removal budget is spent (last record partial).
function _thin_sorted!(s::StandState, act::ScheduledActivity; remove_given::Union{Nothing,Float32} = nothing)
    t = s.trees; n = t.n
    n == 0 && return nothing
    ic = act.icflag
    lbelow = ic == Int32(3) || ic == Int32(5)        # BTA, BBA from below
    lbarea = ic == Int32(5) || ic == Int32(6)        # BBA, ABA to basal area
    jtyp = lbarea ? 2 : 1
    target, cuteff_p, dbhlo, dbhhi_p, htlo, hthi_p = act.params
    # cuts.f:610: THINBTA/ATA rank by height when the height range is the narrower one. THINBBA/ABA (:618-631) do not set
    # LPDBH: they keep what an earlier THINBTA/ATA of the same CUTS left.
    (ic == Int32(3) || ic == Int32(4)) && (s.control.cuts.lpdbh = dbhhi_p - dbhlo <= hthi_p - htlo)
    # cuts.f:567 IF(NPS.GT.1) CUTEFF=PRMS(2): a blank field was filled with EFF when the keyword was read (initre.f:1426),
    # so PRMS(2) is used as given — an explicit 0 removes nothing (MEASURED FVSoc_up: THINBTA with a '0' in field 3 is
    # "DELETED OR CANCELED"; jl had substituted EFF and cut 368 TPA).
    cuteff = cuteff_p
    target = max(0f0, target)
    # cuts.f:606-628 take the class bounds as given (a blank upper one was read as 999), and CLSSTK/LNOCUT select
    # D ≥ DBHLO .AND. D < DBHHI (same for HT): an upper bound ≤ the lower one is an EMPTY class ⇒ CSTOCK = 0 ⇒ REMOVE =
    # −RSTOCK ≤ 0 ⇒ OPDEL1, no cut (MEASURED FVSne_up `THINBTA 2000 100 1.0 10.0 5.0` and `THINBBA 2000 60 _ 0.0 0.0`).
    valmax = dbhhi_p; hthi = hthi_p

    wk4 = Float32[t.tpa[i] for i in 1:n]
    if remove_given === nothing                      # THINAUTO passes its REMOVE (cuts.f:590); else CLSSTK (:613-631)
        cstock = _clsstk(s, wk4, n, jtyp, 0, dbhlo, valmax, htlo, hthi)
        cstock <= 0f0 && return nothing
        remove = cstock - target
    else
        remove = remove_given::Float32
    end
    remove <= 0f0 && return nothing
    s.control.cuts.opdone = true

    # priority key = ±DBH (size) + IORDER[sp] species preference (SPECPREF). cuts.f:635
    # computes WK2 = xsz + IORDER + weights for ALL records (the condition/density
    # weights default 0 until TCONDMLT/point keywords land) and ranks them with RDPSRT;
    # eligibility is applied in the removal loop, NOT by excluding from the sort — this
    # preserves the exact RDPSRT tie-break among equal keys (critical: see _rdpsrt!).
    elig = falses(n); key = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        elig[i] = _cut_eligible(s, i, 0, dbhlo, valmax, htlo, hthi)
        key[i] = _cut_key(s, i, lbelow)
    end
    order = Vector{Int32}(undef, n)
    _rdpsrt!(key, order)                             # descending, FVS tie-break

    totcut = 0f0
    @inbounds for it in order                        # cuts.f DO 1100: the trial thinning on WK4
        elig[it] || continue
        d = t.dbh[it]
        prem = wk4[it] * _cut_share(s, it, lbelow ? 1 : 2, cuteff)
        prem > wk4[it] && (prem = wk4[it])
        prem <= 0f0 && continue
        cut_v = lbarea ? prem * d * d * _BA_PER_TREE : prem
        xleft = remove - (totcut + cut_v)
        if xleft < 0f0
            prem = ((xleft + cut_v) / cut_v) * prem
            cut_v = remove - totcut
        end
        totcut += cut_v
        _do1100_commit!(s, wk4, it, prem)
        totcut >= remove && break
    end
    return _cuts_trial_end!(s, order, wk4)
end

# cuts.f DO 1700 (the one final pass that effects the removals, in IND2 order): PREM = PROB−WK4; a record whose
# residual would be ≤ 0.0005 (and PREM≠0) is cut ENTIRELY (PREM=PROB, PROB=0 ⇒ TREDEL); a trivial PREM < 1E-5 is
# NOT cut at all (PROB kept, no ESTUMP); otherwise PROB=PROB−PREM. Removal totals and ESTUMP (the stump list the
# sprouting reads) follow that final PREM in that order. (_thin_sorted! used to cut/log inside the trial loop.)
# cuts.f:1772-1786: the removal totals as PCTILE sums — WK3 (removed TPA), WK2/WK5/WK7/WK6 (PREM·CFV, PREM2·MCFV/SCFV/BFV,
# PREM2 = PREM − DSNG − SSNG, i.e. each method's own PRLOST share removed) walked over IND = RDPSRT(DBH) of CUTS entry,
# backwards (smallest DBH first). MEASURED FVSkt_up 196396140020004 THINATA 1000 (no loss) then YARDLOSS .4 + THINBBA 40:
# RMCUFT 6657.121 (the last method's (1−PRLOST) on every record gave 4726.494). Stored raw in ev_sumf for the
# event monitor's R*/A* variables (TSTV2(9..12,20,21)) and returned as this CUTS's removal (the .sum columns, XTPA/XCUF).
function _cuts_pctile_removals!(s::StandState)
    t = s.trees; n = t.n; wk3 = s.control.ev_wk3
    length(wk3) == n || return _NO_REMOVAL
    ind = Vector{Int32}(undef, n)
    # PCTILE walks the CURRENT IND: at the inventory cycle CRATET's (IND1-seeded RDPSRT(.FALSE.), cratet.f:219-221, or the
    # .TRUE. re-sort with standing-dead records) unless the CUTS-entry TREDEL re-sorted it (cuts.f:301-302); a fresh
    # RDPSRT(DBH,.TRUE.) otherwise (gradd.f:186). MEASURED FVSut_up 2402179010690 FIAVBC THINBTA 2003 (woodland ties at
    # DBH 1.0-2.4"): the fresh sort put 12 before 40 and 44 before 38 ⇒ RTCuFt / RAbvGrdCarb 1 ULP off.
    if s.control.cycle == Int32(0) && !s.density.ind_resorted && _fvs_ind_lifecycle(s.variant)
        bm_cratet_ind!(s, ind)
    else
        _rdpsrt!(view(t.dbh, 1:n), ind)
    end
    a = 0f0; b = 0f0; m = 0f0; sc = 0f0; bf = 0f0
    prem2 = Vector{Float32}(undef, n)
    @inbounds for k in n:-1:1
        i = Int(ind[k]); pr = wk3[i]
        p2 = _cut_prem2(s, i, pr)                          # WK5/WK7/WK6 = PREM2·MCFV/SCFV/BFV (cuts.f:1689-1692)
        prem2[i] = p2
        a += pr; b += pr * t.cuft_vol[i]; m += p2 * t.merch_cuft_vol[i]
        sc += p2 * t.saw_cuft_vol[i]; bf += p2 * t.bdft_vol[i]
    end
    # cuts.f:1777-1783: OSCREM is computed behind OMCREM's CMCUT > 0 test ⇒ a cut without merchantable cubic books no
    # sawlog cubic, although SCFV can be > 0 (what an earlier FIAVBC stand left; ec01 FFE stand, THINDBH to 3").
    s.control.cuts.cmcut > 0f0 || _metric_variant(s.variant) || (sc = 0f0)
    sf = s.control.ev_sumf
    sf[:rem_tpa] = a; sf[:rem_cuft] = b; sf[:rem_mcuft] = m; sf[:rem_scuft] = sc; sf[:rem_bdft] = bf
    s.control.fia_nvb && fiavbc_removals!(s, ind, wk3, prem2)   # cuts.f:1694-1701 WK8-WK15 + :1792-1808 PCTILE
    mr_cut_comp!(s, wk3, prem2)
    _ev_removal_dists!(s, ind, wk3, prem2)          # DBHDIST attributes 7-10, 13 (cuts.f:1772-1820) from the same WK5/WK7/WK6
    dbg_wk4!(s, i -> i <= length(wk3) ? wk3[i] : 0f0, 3000)                     # grincr.f:306-308
    ev_cut_records!(s, wk3)                         # SPMCDBH cut option: WK4 = WK3 on the post-TREDEL slots (grincr.f:306)
    return (tpa = a, cuft = b, mcuft = m, scuft = sc, bdft = bf)
end

"TREMOV exchanges the two records, PCT among them (tremov.f): the emptied slot holds the PCT of the record deleted."
_pct_move_hook(pct::Vector{Float32}, mv) = (iv, ir) -> ((pct[iv], pct[ir]) = (pct[ir], pct[iv]); mv === nothing || mv(iv, ir); nothing)

"PCT as the last PCTILE of a removal leaves it (cuts.f:1772-1807), which TREDEL does not clear in the slots it empties."
function _cuts_pct_left(s::StandState)::Vector{Float32}
    t = s.trees; n = t.n; w = s.control.ev_wk3; k = s.control.cuts; pct = Vector{Float32}(undef, n); n == 1 && (pct[1] = 100f0); n <= 1 && return pct
    x(i) = s.control.fia_nvb ? w[i] * t.foliage_carb[i] : k.bfcut > 0f0 ? _cut_prem2(s, i, w[i]) * t.bdft_vol[i] :
           k.cmcut > 0f0 ? _cut_prem2(s, i, w[i]) * t.saw_cuft_vol[i] : w[i] * t.cuft_vol[i]
    ind = _mr_ind(s); a = 0f0
    for j in n:-1:1; a += x(Int(ind[j])); pct[ind[j]] = a; end
    a <= 0f0 || (q = a / 100f0; for i in 1:n; pct[i] /= q; end; pct[ind[1]] = 100f0)
    return pct
end

"WK6 as FVS leaves it, kept only for a caller of the library interface (src/api/attributes.jl), else `nothing`."
api_wk6(s::StandState) = (a = s.control.ev_x.api; (a === nothing ? nothing : a.wk6)::Union{Nothing,Vector{Float32}})
api_wk6!(s::StandState, x::Vector{Float32}) = (w = api_wk6(s); w === nothing || copyto!(w, 1, x, 1, min(length(x), length(w))); nothing)

# It runs ONCE per CUTS, after every scheduled method's DO 1100 trial cut, over the IND2 the last of them left: RDSTR,
# ESTUMP, ECHARV and the .0005 / 1E-5 rules see a record's TOTAL removal. jl used to run it per method (MEASURED FVSie_up with
# WRD and two methods in 2003: RDSTR twice per record re-weights RROOTT/WK22 ⇒ FVS_RD_Sum, and two stumps per sprouter).
# `pretend` (ECON PRETEND, cuts.f:1623/:1675): value every record's PREM, remove nothing.
function _cuts_do1700!(s::StandState, wk4::Vector{Float32}; pretend::Bool = false)
    t = s.trees; k = s.control.cuts; order = k.ind2
    econ = _ec_cut_on(s)
    wk3 = s.control.ev_wk3
    wk6 = api_wk6(s)
    wk6 === nothing || pretend || fill!(view(wk6, 1:Int(t.n)), 0f0)      # cuts.f:1606
    wk2 = ev_wk2cut_start!(s)                              # DO 1700 zeroes WK2(IT) for every record (cuts.f:1604)
    @inbounds for i in eachindex(order)
        it = Int(order[i])
        prob = t.tpa[it]
        prem = prob - wk4[it]
        p = prob - prem
        if !pretend
            if !(p > 0.0005f0 || prem == 0f0)
                prem = prob; t.tpa[it] = 0f0               # residual ≤ .0005: cut the whole record
                t.yard_loss[it] += p * s.control.yardloss_prlost   # cuts.f:1638 (PRLOST = 0 without a YARDLOSS)
            else
                prem < 0.00001f0 && continue              # trivial removal: not cut (label 1650)
                t.tpa[it] = p
            end
        end
        econ && econ_cut_harv!(s, i, it, prem)            # ECHARV (cuts.f:1651-1672)
        pretend && continue                               # cuts.f:1675
        t.yard_loss[it] = prem <= 0f0 ? 0f0 : t.yard_loss[it] / prem   # cuts.f:1680-1684
        it <= length(wk3) && (wk3[it] = prem)             # WK3 (cuts.f:1688)
        wk2 === nothing || (wk2[it] = prem * t.cuft_vol[it])   # WK2(IT)=PREM*CFV(IT) (cuts.f:1686), SPMCDBH dead in phase 2
        wk6 === nothing || (wk6[it] = _cut_prem2(s, it, prem) * t.bdft_vol[it])   # cuts.f:1685, :1691
        _log_cut!(s, t, it, prem)                         # ESTUMP (cuts.f:1713), in removal order
        dbg_cuts_tree!(s, it)
        rd_str!(s, it, prem, p + prem)                    # RDSTR(IT,PREM,P+PREM) (cuts.f:1718; P is the pre-.0005 residual)
    end
    return nothing
end

# cuts.f:451-459: a CUTS starts its trial cuts from WK4 = PROB with every CUTS-wide sum 0.
function _cuts_trial_begin!(k::CutsTrial, t::TreeList)
    n = t.n
    resize!(k.prob0, n); copyto!(k.prob0, 1, t.tpa, 1, n)
    resize!(k.ind2, n); @inbounds for i in 1:n; k.ind2[i] = Int32(i); end
    k.tcut = k.cfcut = k.cmcut = k.sccut = k.bfcut = k.bacut = 0f0
    k.lpdbh = true                                      # cuts.f:317
    k.wk2_share = false                                 # cuts.f:314 KUTNOW=0
    return nothing
end

# End of one method's DO 1100: its WK4 is what the next method cuts from (`trees.tpa` carries WK4 between the methods; PROB waits
# in CutsTrial.prob0 for DO 1700), `order` the IND2 it leaves (identity for LSPECL, cuts.f:1160-1162, else its RDPSRT, :1135).
function _cuts_trial_end!(s::StandState, order::AbstractVector{<:Integer}, wk4::AbstractVector{Float32})
    t = s.trees; k = s.control.cuts
    @inbounds for i in 1:t.n; t.tpa[i] = wk4[i]; end
    copyto!(k.ind2, order)
    return nothing
end

# cuts.f:1532-1553 (label 1400): when the trial cuts leave a TRIVIAL stand, 0 < TREES−TCUT < 0.01 TPA, every record's remaining
# WK4 joins the cut, so DO 1700 removes the whole stand. The yarding pools (CTCRWN/DSNG/SSNG/YRDLOS) are not touched
# ("ADDITIONAL YARDING LOSSES ARE IGNORED", :1537). MEASURED FVSie_up DEBUG CUTS clim_iet THN1 cyc 12: "TOTALLY CUT TREES= 133";
# and rdin_kw ie_o_vanish THINBTA 2003 0: the last record's WK4 = 7.6E-6 → 0 ⇒ RDSTR gets PREPRB = PREM (rdstr.f:84 TP = 0).
function _cuts_trivial_remainder!(k::CutsTrial, t::TreeList, wk4::Vector{Float32}, trees0::Float32)
    remtpa = trees0 - k.tcut
    (remtpa > 0f0 && remtpa < 0.01f0) || return nothing
    @inbounds for i in eachindex(wk4)
        w = wk4[i]; w > 0f0 || continue
        d = t.dbh[i]
        k.cfcut += w * t.cuft_vol[i]; k.cmcut += w * t.merch_cuft_vol[i]; k.sccut += w * t.saw_cuft_vol[i]
        k.bfcut += w * t.bdft_vol[i]; k.bacut += w * d * d * 0.005454154f0
        k.tcut += w; wk4[i] = 0f0
    end
    return nothing
end

"""
    _cut_share(s, it, icut, cuteff) -> Float32

The part of WK4 that a method takes from record `it` (cuts.f:1201-1205): CUTEFF, but WK2(IT) once a THINPRSC of this CUTS call had the cut code -1
(fvsCutNow; KUTNOW is not reset). WK2 is 1 for the methods in record order (`icut` 0) and the sorting priority for the others (1 from below, 2 from above).
"""
@inline _cut_share(s::StandState, it::Integer, icut::Integer, cuteff::Float32)::Float32 =
    !s.control.cuts.wk2_share ? cuteff : icut == 0 ? 1f0 : _cut_key(s, it, icut == 1)

# THINMIST (cuts.f label 450, ICFLAG 13; parsed by initre.f option 122 → `_thin_params`). IDMCUT = IFIX(PRMS(1)),
# DBHLO/DBHHI = PRMS(2)/PRMS(3) (DBHHI < DBHLO ⇒ 9999, cuts.f:935-938), CUTEFF = PRMS(4), REMOVE = 99999, LSPECL.
# DO 850 (cuts.f:1048-1057): IDMR = MISGET(I) and LNOCUT = D < DBHLO .OR. D ≥ DBHHI .OR. (IDMR ≠ IDMCUT .AND.
# IDMCUT ≠ 0) .OR. IDMR = 0; WK2 = 0 for a no-cut record — the branch jumps to 850 BEFORE the species/SPLEAVE
# LNOCUT tests, so neither applies. DO 1100 (LSPECL, identity IND2, REMOVE − TOTCUT never exhausted): every eligible
# record gives up PREM = WK4·CUTEFF (≤ WK4). DO 1700 makes the removals. MISGET is the real mistoe/misget.f
# (IMIST, damage-code loaded by MISDAM while MISFLG) only in the 19 variants that link the mistoe/ model; every
# other variant links base/exmist.f, whose MISGET returns IDMR = 0 ⇒ every record LNOCUT ⇒ nothing is cut.
function _thin_mist!(s::StandState, act::ScheduledActivity)
    t = s.trees; n = t.n
    n == 0 && return nothing
    s.control.cuts.opdone = true
    _dm_report_variant(s.variant) || return _cuts_trial_end!(s, 1:n, Float32[t.tpa[i] for i in 1:n])     # base/exmist.f MISGET: IDMR = 0 for every record
    idmcut = unsafe_trunc(Int32, act.params[1])
    dbhlo = act.params[2]; dbhhi = act.params[3]
    dbhhi < dbhlo && (dbhhi = 9999f0)
    cuteff = act.params[4]
    wk4 = Float32[t.tpa[i] for i in 1:n]
    @inbounds for i in 1:n
        idmr = t.dmr[i]
        d = t.dbh[i]
        (d < dbhlo || d >= dbhhi || (idmr != idmcut && idmcut != 0) || idmr == 0) && continue
        prem = wk4[i] * _cut_share(s, i, 0, cuteff)
        prem > wk4[i] && (prem = wk4[i])
        prem <= 0f0 && continue
        _do1100_commit!(s, wk4, i, prem)
    end
    return _cuts_trial_end!(s, 1:n, wk4)
end

# SDICLS (vbase/sdical.f ENTRY SDICLS, IWHO = 2 ⇒ WK4) for one class: pass 1 forms the STAGE A/B from EVERY record with
# DBH ≥ DBHSTAGE (no species/class/point filter, IND1 order); pass 2 (IND1 order) sums, over the records on point JPNUM
# (all when 0) whose species is included — JSPEC = 0 includes every record (LEAVESP is NOT consulted then), a species or
# group member only when not LEAVESP — and DLO ≤ DBH < DHI, SDIC = Σ(A + B·DBH**2.0)·TPACRE (DBH ≥ DBHSTAGE) and
# SDIC2 = Σ TPACRE·(DBH/10)**1.605 (DBH ≥ DBHZEIDE), TPACRE = WK4·(PI − NONSTK) for a point. Returns (SDIC, SDIC2, A, B).
function _sdicls(s::StandState, wk4::AbstractVector{Float32}, ispcut::Integer, dlo::Float32, dhi::Float32;
                 jpnum::Integer = 0, pins::Float32 = 1f0, grps::Vector{Vector{Int32}} = s.control.sp_groups,
                 ord::AbstractVector{<:Integer} = _ind1_order(s))
    t = s.trees
    dstage = s.control.dbh_stage; dzeide = s.control.dbh_zeide
    sdsq = 0f0; sprob = 0f0
    @inbounds for i in ord
        d = t.dbh[i]; d < dstage && continue
        sdsq += fpow(d, 2f0) * wk4[i]; sprob += wk4[i]
    end
    a = 0f0; b = 0f0
    if sprob != 0f0
        k10 = fpow(10f0, -1.605f0)
        a = k10 * (1f0 - 1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0)
        b = k10 * (1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0 - 1f0)
    end
    sdic = 0f0; sdic2 = 0f0
    @inbounds for i in ord
        (jpnum > 0 && t.plot_id[i] != jpnum) && continue
        sp = t.species[i]
        (ispcut == 0 || (!s.control.leave_species[sp] && _sp_in_cut(grps, ispcut, sp))) || continue
        d = t.dbh[i]
        (d >= dlo && d < dhi) || continue
        tpacre = wk4[i]
        jpnum > 0 && (tpacre = tpacre * pins)
        d >= dzeide && (sdic2 += tpacre * fpow(d / 10f0, 1.605f0))
        d >= dstage && (sdic += (a + b * fpow(d, 2f0)) * tpacre)
    end
    return sdic, sdic2, a, b
end

# SETPTHIN/THINPT point state of one CUTS call: JPNUM (FVS sequential point; 0 = none/whole stand), LPTALL, LPTGROUP with
# its group JPTGRP and position JPT (cuts.f:461-462, :315-321).
mutable struct _PtState
    jpnum::Int
    lptall::Bool
    lptgroup::Bool
    grp::Int
    jpt::Int
end

# The THINPT point sequence: FVS sequential point numbers thinned in turn (0 = the whole stand: JPNUM 0, no SETPTHIN point
# this cycle), and how a point with nothing to remove ends the loop (cuts.f:1002-1007): LPTALL goes on while JPNUM < IPTINV,
# LPTGROUP while JPT < IPTGRP(g,1) — JPT being the point's position + 1, so the group's last TWO points stop it.
mutable struct PtSeq
    points::Vector{Int}
    mode::Symbol          # :one | :all | :group
    gcount::Int           # IPTGRP(g,1)
    jpts::Vector{Int}     # :group — JPT while each point is thinned (its group position + 1)
    n_done::Int           # points entered so far (the THINPT routine sets it; a break leaves JPT there)
    thinpt::Bool          # false: another method repeated for the points (`_points_after!`): the class density is × (PI − NONSTK), the cut is not
    gone::Bool            # the last point had nothing to remove: OPDEL1 and GO TO 1400 (cuts.f:1006), past the end of the loop
end
PtSeq(points, mode, gcount = 0, jpts = Int[], n_done = 0, thinpt = true) = PtSeq(points, mode, gcount, jpts, n_done, thinpt, false)
_pt_more(ps::PtSeq, k::Int, jp::Int, pinv::Int) =
    ps.mode === :all ? jp < pinv : ps.mode === :group ? ps.jpts[k] < ps.gcount : false

# THINSDI (cuts.f label 400 → 425, ICFLAG 10) and THINPT attribute 3 (ICFLAG 15, ITHNPA 3; `pts` a PtSeq — the point sequence, 0 = every
# point, cuts.f label 475). CSDI = PRMS(1); SDIC = SDICLS of the class (SDIC2 when LZEIDE). Label 425: CSDI > 0 ⇒ when
# SDIC + CRADIF > CSDI, REMOVE = SDIC − CSDI, CUTEFF = REMOVE/SDIC (≤ 1), and CUTEF1 = PRMS(2) < CUTEFF ⇒ PRMS(2) :=
# CUTEFF (OPCHPR, seen by the next point pass), else ICUT > 0 ⇒ CUTEFF = CUTEF1; CSDI ≤ 0 ⇒ REMOVE = SDIC, CUTEFF = 1.
# REMOVE ≤ 0 ⇒ OPDEL1 (label 600). DO 1100 (LSDI) walks IND2 (identity for ICUT = 0, else the ∓DBH RDPSRT) while XLEFT >
# .0005: an eligible record gives PREM = WK4·CUTEFF; SDICLS is re-run on the current WK4 (cuts.f:1210-1219) and CUT =
# PREM·(STAGEA + STAGEB·D·D) — PREM·(D/10)**1.605 when LZEIDE — ×(PI − NONSTK) for a point, XLEFT = SDIC − (CSDI + CUT),
# XMORE = SDIC − CSDI. XMORE > CUT ⇒ the record is cut by PREM (label 1050). Otherwise (label 955, cuts.f:1276-1310)
# PREM = XMORE/(STAGEA + STAGEB·D·D) (XMORE/(D/10)**1.605), capped at WK4, and the iterative SDICLS search steps PREM by
# ∓0.05 until |SDIC − CSDI| ≤ 0.5 or both directions were tried; CUT = REMOVE − TOTCUT and the loop ends (XLEFT ≤ 0).
# For the linear Zeide sum this lands where the old closed form did; for the STAGE SDI of IE/EM/BM/KT/… (LZEIDE false),
# whose A/B move with every removal, the old Zeide-only loop over- or under-cut (IE FIA stand 3356357010690 THINSDI
# from below: live removes 467 TPA, the old jl 462).
function _thin_sdi!(s::StandState, act::ScheduledActivity; pts::Union{Nothing,PtSeq} = nothing,
                    wk4ext::Union{Nothing,Vector{Float32}} = nothing, icut0::Integer = 0)
    t = s.trees; n = t.n
    n == 0 && return nothing
    target, prm2, ispcut_f, dbhlo, dbhhi_p, icut_f = act.params
    ispcut = Int(round(ispcut_f))
    icut   = Int(round(icut_f))
    dbhhi  = dbhhi_p
    lspecl = icut == 0
    zeide  = s.control.zeide_sdi
    grps   = s.control.sp_groups
    thinpt = pts !== nothing
    pins   = thinpt ? Float32(s.plot.points_inv) - Float32(s.plot.nonstockable) : 1f0
    points = thinpt ? pts.points : [0]
    pinv   = Int(s.plot.points_inv)
    wk4 = wk4ext === nothing ? Float32[t.tpa[i] for i in 1:n] : wk4ext   # THINQFA: the shared pre-thin WK4
    ord = _cut_ind2(s, icut)
    cutef1 = prm2; cuteff = prm2
    ind1 = _ind1_order(s)                                             # IND1 is fixed while CUTS runs
    sdiv(sd, sd2) = zeide ? sd2 : sd
    ran = false                                         # a DO 1100 was reached (cuts.f:1002-1007 leaves IND2 alone)
    for (k, jp) in enumerate(points)
        s.control.cuts.this = 0f0; thinpt && (pts.n_done = k)
        csdi = max(0f0, target)                                       # cuts.f:783-784
        sd, sd2, _, _ = _sdicls(s, wk4, ispcut, dbhlo, dbhhi; jpnum = jp, pins = pins, grps = grps, ord = ind1)
        sdic = sdiv(sd, sd2)
        if csdi > 0f0
            if (sdic + _cut_cradif(s, csdi)) > csdi
                remove = sdic - csdi
                cuteff = remove / sdic
                cuteff > 1f0 && (cuteff = 1f0)
                if cutef1 < cuteff                                    # cuts.f:890-895
                    cutef1 = s.control.cuts.chpr = max(0f0, cuteff)
                elseif !lspecl || icut0 > 0
                    cuteff = cutef1
                end
            else
                remove = 0f0
            end
        else
            remove = sdic; cuteff = 1f0                               # cuts.f:926-928
        end
        (remove > 0f0 || (thinpt && _pt_more(pts, k, jp, pinv))) || (thinpt && (pts.gone = true); break)   # cuts.f:1002-1007
        ran = true; s.control.cuts.opdone = true
        totcut = 0f0
        xleft = 999999f0                                              # cuts.f:1141
        @inbounds for it in ord
            xleft > 0.0005f0 || break                                 # cuts.f:1181-1183
            (jp > 0 && t.plot_id[it] != jp) && continue
            _cut_eligible(s, it, ispcut, dbhlo, dbhhi, 0f0, 999f0, grps) || continue
            prem = wk4[it] * _cut_share(s, it, icut, cuteff)
            prem > wk4[it] && (prem = wk4[it])
            prem <= 0f0 && continue
            d = t.dbh[it]
            sd, sd2, sa, sb = _sdicls(s, wk4, ispcut, dbhlo, dbhhi; jpnum = jp, pins = pins, grps = grps, ord = ind1)
            sdic = sdiv(sd, sd2)
            w = zeide ? fpow(d / 10f0, 1.605f0) : (sa + sb * d * d)
            cut = prem * w
            (thinpt && pts.thinpt) && (cut = cut * pins)
            xleft = sdic - (csdi + cut)
            xmore = sdic - csdi
            if !(xmore > cut)                                         # label 955
                prem = xmore / w
                prem > wk4[it] && (prem = wk4[it])
                ipos = false; ineg = false; orgwk4 = wk4[it]
                guard = 0
                while !(ipos && ineg)
                    wk4[it] = orgwk4 - prem
                    sd, sd2, _, _ = _sdicls(s, wk4, ispcut, dbhlo, dbhhi; jpnum = jp, pins = pins, grps = grps, ord = ind1)
                    diff = sdiv(sd, sd2) - csdi
                    abs(diff) > 0.5f0 || break
                    if diff < 0f0
                        prem -= 0.05f0; ineg = true
                    else
                        prem += 0.05f0; ipos = true
                    end
                    (guard += 1) > 1_000_000 && break                 # FVS has no bound; a NaN PREM would spin
                end
                wk4[it] = orgwk4                                      # label 1046
                cut = remove - totcut
            end
            totcut += cut                                             # label 1050
            _do1100_commit!(s, wk4, it, prem)
        end
    end
    wk4ext === nothing || return nothing                          # THINQFA: DO 1700 runs once after every class
    ran || return nothing
    return _cuts_trial_end!(s, ord, wk4)
end

# THINRDEN (cuts.f label_400, ICFLAG 14): thin to a residual Curtis relative density.
# Ported from Oracle A cuts.jl label_400 + sdical.jl RDCLS. Curtis RD linearises about
# the stand QMD (q = Σ D²·tpa / Σ tpa over DBH≥DBHSTAGE=0):
#   tpafac = (0.25π/24²)·q^0.75 ;  diamfac = (0.75π/24²)·q^(−0.25)
#   RD(class) = Σ_class tpa·(tpafac + diamfac·D²)
# REMOVE = RD − target; CUTEFF = REMOVE/RD; sparse (icut=0) = proportional throughout;
# icut=1/2 = from below/above (sorted), per-tree weight = tpafac + diamfac·D².
@inline function _rd_curtis(s::StandState, wk4, n, ispcut, dlo, dhi,
                            sp_groups::Vector{Vector{Int32}}=_NOGROUPS)
    crd, tpafac, diamfac, _, _ = _rdcls(s, wk4, ispcut, dlo, dhi, sp_groups)
    return (crd, tpafac, diamfac)
end
# RDCLS with its CLSD2/CLSTPA outputs and the point arguments: TPAFAC/DIAMFAC and CLSD2/CLSTPA always come from the
# WHOLE stand (loop 320 has no point test); only the class CRD (loop 350) is restricted to point JPNUM > 0 and its TPA
# scaled by PI − NONSTK (sdical.f:514-518).
@inline function _rdcls(s::StandState, wk4, ispcut, dlo, dhi, sp_groups::Vector{Vector{Int32}}=_NOGROUPS;
                        jpnum::Integer = 0, pins::Float32 = 1f0)
    # RDCLS (sdical.f:419-556), IWHO=2. Both loops walk IND1 (`DO 320/350 II=1,ITRN; I=IND1(II)`) — Float32
    # summation order matters (record-order sums left CUTEFF ulps off live ⇒ s25_thinrden SCuFt/BdFt ±1) — and skip
    # DBH < DBHSTAGE (sdical.f:478, :542). The powers are REAL**REAL ⇒ glibc powf (doctrine §4: fpow, not Julia `^`).
    t = s.trees; clsd2 = 0f0; clstpa = 0f0
    dstage = s.control.dbh_stage
    ind1 = _ind1_order(s)
    @inbounds for i in ind1
        d = t.dbh[i]; d < dstage && continue
        clsd2 += fpow(d, 2f0) * wk4[i]; clstpa += wk4[i]           # sdical.f:483 (DBH(I)**2.0)*TPACRE = powf
    end
    clstpa <= 0f0 && return (0f0, 0f0, 0f0, clsd2, clstpa)
    q = clsd2 / clstpa                                            # CMPNT3
    c2 = 24f0 * 24f0                                              # CMPNT2 = 24.0**2.0 (exact)
    tpafac  = (0.25f0 * 3.14159f0 / c2) * fpow(q, 0.75f0)         # CMPNT5 * CMPNT3**CMPNT4   (sdical.f:495)
    diamfac = (0.75f0 * 3.14159f0 / c2) * fpow(q, 0.75f0 - 1f0)   # (CMPNT6/CMPNT2) * CMPNT3**(CMPNT4-1.0) (:502)
    crd = 0f0
    @inbounds for i in ind1
        d = t.dbh[i]
        (jpnum > 0 && t.plot_id[i] != jpnum) && continue          # sdical.f:514
        # sdical.f:526-540: JSPEC = 0 takes every tree, a species left by SPLEAVE too (LEAVESP is tested only for a named species
        # or group, as in SDICLS :308-321; CCCLS :374 and RDCLS2 :597 test it always).
        sp = t.species[i]
        ispcut == 0 || (!s.control.leave_species[sp] && _sp_in_cut(sp_groups, ispcut, sp)) || continue
        (d < dlo || d >= dhi) && continue
        tpacre = jpnum > 0 ? wk4[i] * pins : wk4[i]               # sdical.f:520
        d >= dstage && (crd += (tpafac + diamfac * fpow(d, 2f0)) * tpacre)   # sdical.f:545 DBH(I)**2.0 = powf
    end
    return (crd, tpafac, diamfac, clsd2, clstpa)
end

# cuts.f:846-860: CRADIF — with CCC=1 (no CCADJ) the Float32 round-off residual of the cover round trip, added to SDIC
# in the "current exceeds target" test (cuts.f:866) for every ICFLAG that reaches label 425.
@inline function _cut_cradif(s::StandState, csdi::Float32)::Float32
    ccc = 1f0
    s.control.cc_coef != 1f0 && (ccc = s.control.cc_coef)
    s.control.cc_coef2 != 1f0 && (ccc = s.control.cc_coef2)
    cct = 100f0 * (1f0 - fexp(-0.01f0 * (100f0 * csdi * 0.785398f0 / 43560f0)))
    cccsdi = (flog(1f0 + (-cct / 100f0)) / (ccc / 100f0)) * (-1f0)
    return abs((((cccsdi / 100f0) / 0.785398f0) * 43560f0) - csdi)
end

# IND2 of the cuts.f DO 1100 / DO 1700 passes for an SDI/RD-class thin: identity when LSPECL (ICUT=0, cuts.f:798-799,
# :1145-1147), else ONE RDPSRT of the WK2 priority ∓DBH + IORDER + TCWT·IMC + SPCLWT·ISPECL (cuts.f:1066-1076, :1134).
function _cut_ind2(s::StandState, icut::Integer)
    t = s.trees; n = t.n
    icut == 0 && return Int32.(1:n)
    lbelow = icut == 1
    key = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        key[i] = _cut_key(s, i, lbelow)
    end
    ord = Vector{Int32}(undef, n); _rdpsrt!(key, ord)
    return ord
end

function _thin_rden!(s::StandState, act::ScheduledActivity)
    t = s.trees; n = t.n
    n == 0 && return nothing
    target, cutef1, ispcut_f, dbhlo, dbhhi_p, icut_f = act.params
    csdi   = max(0f0, target)                          # cuts.f:783-784 CSDI = PRMS(1), floored at 0
    ispcut = Int(round(ispcut_f))
    icut   = Int(round(icut_f))
    valmin = dbhlo
    valmax = dbhhi_p <= dbhlo ? 999f0 : dbhhi_p
    lspecl = icut == 0                                  # cuts.f:798-799

    grps = s.control.sp_groups                       # SPGROUP table (for ispcut<0)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    sdic, tpafac, diamfac = _rd_curtis(s, wk4, n, ispcut, valmin, valmax, grps)   # RDCLS (cuts.f:827-829 / :920-922)
    if csdi > 0f0
        (sdic + _cut_cradif(s, csdi)) > csdi || return nothing
        remove = sdic - csdi                            # cuts.f:880-883 (ICFLAG 14: RSTOCK = CSDI)
        cuteff = remove / sdic
        cuteff > 1f0 && (cuteff = 1f0)
        # cuts.f:890-895: CUTEF1 < CUTEFF ⇒ PRMS(2)=CUTEFF (CUTEFF kept); else ICUT>0 ⇒ CUTEFF = CUTEF1
        cutef1 < cuteff ? (s.control.cuts.chpr = max(0f0, cuteff)) : (lspecl || (cuteff = cutef1))
    else                                                # cuts.f:911-930: CSDI ≤ 0 ⇒ REMOVE = SDIC, CUTEFF = 1
        remove = sdic; cuteff = 1f0
    end
    remove > 0f0 || return nothing                  # cuts.f:1000-1005 REMOVE ≤ 0 ⇒ OPDEL1
    s.control.cuts.opdone = true

    ord = _cut_ind2(s, icut)

    # cuts.f DO 1100 (:1143-1395) for ICFLAG 14 (LSDI). Each record's CUT = (TPAFAC + DIAMFAC·D²)·PREM is taken whole
    # while XMORE = REMOVE − TOTCUT exceeds it (:1287-1297 → 1050). The record where it does not (label 955) gets
    # PREM = (XMORE/CUT)·PREM and then the iterative RDCLS search (:1320-1361): WK4 is trial-cut, RDCLS re-run (which
    # also OVERWRITES TPAFAC/DIAMFAC for every later record), DIFF = REMOVE − SDIC, PREM stepped by ∓0.2 until
    # |DIFF| ≤ 0.01, both directions tried, PREM ≤ 0 or PREM > WK4. DIFF compares the amount to REMOVE with the
    # RESIDUAL class RD, so in a normal thin it is large and negative ⇒ PREM steps below 0 and the boundary record is
    # not cut at all (DO 1700 skips PREM < 0.00001, :1634) — measured on FVSsn_up DEBUG, s25_thinrden 2005: record
    # 243 PREM 0.01751 → −0.1825, TOTCUT := REMOVE, nothing after it cut. Then CUT = REMOVE − TOTCUT (:1365).
    # The loop head (:1153-1160) stops cutting once REMOVE − TOTCUT ≤ 0.
    totcut = 0f0
    @inbounds for it in ord
        remove - totcut > 0f0 || break
        _cut_eligible(s, it, ispcut, valmin, valmax, 0f0, 999f0, grps) || continue
        prem = wk4[it] * _cut_share(s, it, icut, cuteff)
        prem > wk4[it] && (prem = wk4[it])
        prem <= 0f0 && continue
        d = t.dbh[it]
        cut = (tpafac + diamfac * fpow(d, 2f0)) * prem  # cuts.f:1236 DBH(IT)**2.0 = powf
        xmore = remove - totcut                         # cuts.f:1291
        if !(xmore > cut)
            prem = (xmore / cut) * prem                 # cuts.f:1317
            prem > wk4[it] && (prem = wk4[it])
            ipos = false; ineg = false; orgwk4 = wk4[it]
            while !(ipos && ineg)
                wk4[it] = orgwk4 - prem
                sdic2, tpafac, diamfac = _rd_curtis(s, wk4, n, ispcut, valmin, valmax, grps)
                diff = remove - sdic2                   # cuts.f:1334
                abs(diff) > 0.01f0 || break
                if diff < 0f0
                    prem -= 0.2f0; ineg = true
                    prem <= 0f0 && break
                else
                    prem += 0.2f0; ipos = true
                    prem > orgwk4 && break
                end
            end
            wk4[it] = orgwk4                            # label 1048
            cut = remove - totcut                       # cuts.f:1365
        end
        totcut += cut                                   # label 1050
        _do1100_commit!(s, wk4, it, prem)
    end

    return _cuts_trial_end!(s, ord, wk4)
end

# =============================================================================
# SILVAH relative density (Marquis & Ernst 1992, GTR NE-96) — sdical.f ENTRYs RDCLS2 (:562), RDSLTR (:648), SILFTY
# (:690). All three are gated `VARACD.EQ.'NE'` (sdical.f:586, :668, :733): every other variant gets CRD = TREERD = 0
# and ISILFT = 0 (so THINRDSL / THINPT-attribute-6 are cancelled there by the ISILFT test, cuts.f:777-781).
# =============================================================================
# MAPNE (sdical.f:73-79): the SILVAH RD equation group (1-3) of each NE species index.
const _SILVAH_MAPNE = Int8[
    2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,
    2, 2, 2, 2, 2, 2, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3,
    2, 1, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 2, 1, 3, 3, 3, 3, 3, 3,
    3, 3, 3, 3, 3, 3, 2, 2, 3, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,
    2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3,
    2, 2, 2, 2, 2, 2, 2, 2]
# ISLFTM (sdical.f:81-87): SILVAH forest-type membership — 1 = northern-hardwood species, 2 = oak / hickory, 0 = other.
const _SILVAH_ISLFTM = Int8[
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 0, 2, 2, 2, 2, 2, 1,
    0, 1, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 2, 2, 2, 2, 2, 2,
    2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0]

# The per-tree SILVAH RD polynomial of equation group `ieqn` (sdical.f:619-628 / :673-679), unclamped. Evaluated in
# the Fortran order a + b·D + c·D² (left to right, D2 = D·D).
@inline function _silvah_poly(ieqn::Integer, d::Float32)::Float32
    d2 = d * d
    ieqn == 1 && return 0.0033033f0 + 0.020426f0 * d + 0.0006776f0 * d2
    ieqn == 2 && return -0.027142f0 + 0.024257f0 * d + 0.0015225f0 * d2
    ieqn == 3 && return -0.0027935f0 + 0.0058959f0 * d + 0.0047289f0 * d2
    return 0f0
end

# RDSLTR (sdical.f:648-686): one tree's SILVAH RD contribution per stem — 0 off NE and for DBH < 1".
@inline function silvah_treerd(s::StandState, sp::Integer, d::Float32)::Float32
    (s.variant isa Northeast && d >= 1f0) || return 0f0
    return max(0f0, _silvah_poly(_SILVAH_MAPNE[sp], d))
end

"""
    silvah_rdcls2(s, wk, ispcut, dlo, dhi; jpnum=0, pins=1f0, grps=sp_groups) -> Float32

RDCLS2 (sdical.f:562-640): the SILVAH relative density of the class species `ispcut` (0 all, >0 one, <0 SPGROUP)
× DBH in [dlo, dhi) × DBH ≥ 1", summed in IND1 order over the live records with TPA `wk` (PROB for IWHO=1, the
trial WK4 for IWHO=2), excluding SPLEAVE species; on point `jpnum` (>0) only, the TPA scaled by `pins` = PI−NONSTK.
CRD += MAX(0, TPACRE·poly) per record. 0 off NE (sdical.f:586).
"""
function silvah_rdcls2(s::StandState, wk::AbstractVector{Float32}, ispcut, dlo::Float32, dhi::Float32;
                       jpnum::Integer = 0, pins::Float32 = 1f0, grps::Vector{Vector{Int32}} = s.control.sp_groups)::Float32
    s.variant isa Northeast || return 0f0
    t = s.trees; crd = 0f0
    @inbounds for i in _ind1_order(s)
        (jpnum > 0 && t.plot_id[i] != jpnum) && continue
        sp = t.species[i]
        s.control.leave_species[sp] && continue                       # LINCL needs .NOT.LEAVESP (sdical.f:597-606)
        _sp_in_cut(grps, ispcut, sp) || continue
        d = t.dbh[i]
        (d >= dlo && d < dhi && d >= 1f0) || continue                  # sdical.f:611
        tpacre = wk[i]
        jpnum > 0 && (tpacre = tpacre * pins)                          # sdical.f:617
        crd += max(0f0, tpacre * _silvah_poly(_SILVAH_MAPNE[sp], d))
    end
    return crd
end

"""
    silvah_forest_type(s) -> Int

SILFTY (sdical.f:690-768): the SILVAH forest type ISILFT of the current live tree list (BA = D·D·0.0054542·PROB,
IND1 order) — 1 northern hardwood (≥65% BA in ISLFTM-1 species), 2 NH-hemlock (and ≥50% eastern hemlock, sp 16),
3 Allegheny hardwood (NH, ≥25% in sp 54/42/46 and <50% hemlock), 4 oak-hickory (any ISLFTM-2 BA), 5 transition
(NH+OH ≥ 65%), else 0. GRINCR recomputes it every cycle just before CUTS (grincr.f:232-235). 0 off NE.
"""
function silvah_forest_type(s::StandState, tpa::AbstractVector{Float32} = s.trees.tpa)::Int
    s.variant isa Northeast || return 0
    t = s.trees
    ba1 = 0f0; ba2 = 0f0; ba3 = 0f0; ba4 = 0f0; batot = 0f0
    @inbounds for i in _ind1_order(s)
        sp = Int(t.species[i]); d = t.dbh[i]
        b = d * d * 0.0054542f0 * tpa[i]
        batot += b
        m = _SILVAH_ISLFTM[sp]
        if m == 1
            ba1 += b
            sp == 16 && (ba2 += b)
            (sp == 54 || sp == 42 || sp == 46) && (ba3 += b)
        elseif m == 2
            ba4 += b
        end
    end
    ba5 = ba1 + ba4
    r1 = 0f0; r2 = 0f0; r3 = 0f0; r5 = 0f0
    if batot > 0f0
        r1 = ba1 / batot; r2 = ba2 / batot; r3 = ba3 / batot; r5 = ba5 / batot
    end
    ft = 0
    r1 >= 0.65f0 && (ft = 1)
    (r1 >= 0.65f0 && r2 >= 0.50f0) && (ft = 2)
    (r1 >= 0.65f0 && r3 >= 0.25f0 && r2 < 0.50f0) && (ft = 3)
    ba4 > 0f0 && (ft = 4)
    (ft == 0 && r5 >= 0.65f0) && (ft = 5)
    return ft
end

"""
    _thin_rdsl!(s, act; pts=nothing) -> removed

THINRDSL (cuts.f ICFLAG 16) — thin to a residual SILVAH relative density — and THINPT with SETPTHIN attribute 6
(ICFLAG 15, ITHNPA 6) when `pts` (a PtSeq) is given. Faithful port of cuts.f:
  • label 400 (:777-781): ISILFT = 0 (SILFTY) ⇒ OPDEL1, nothing cut; CSDI/CUTEF1/class/ICUT re-read from PRMS on
    every point pass (CUTEF1 sees the OPCHPR ratchet of the previous pass);
  • label 425 (:832-833 / :917-918): SDIC = RDCLS2 (IWHO 2, trial WK4); CSDI>0 and SDIC+CRADIF > CSDI ⇒
    REMOVE = SDIC−CSDI, CUTEFF = min(REMOVE/SDIC,1), CUTEF1<CUTEFF ⇒ PRMS(2)=CUTEFF else ICUT>0 ⇒ CUTEFF=CUTEF1;
    CSDI>0 not exceeded ⇒ REMOVE = 0 (CUTEFF left from the previous pass / label 125 `CUTEFF=PRMS(2)`);
    CSDI ≤ 0 ⇒ REMOVE = SDIC, CUTEFF = 1;
  • label 600 (:1002-1007): REMOVE ≤ 0 ⇒ OPDEL1, unless LPTALL with points still to go (that pass runs DO 1100);
  • DO 1100 (:1143-1395) in IND2 order: the loop head cuts only while XLEFT > .0005 (:1181-1185); PREM = WK4·CUTEFF
    (cap WK4, skip ≤ 0); CUT = PREM·TREERD (RDSLTR, ×(PI−NONSTK) for THINPT); XLEFT = REMOVE−(TOTCUT+CUT);
    XMORE = REMOVE−TOTCUT (:1261-1266); XMORE > CUT ⇒ whole PREM; else label 955 (:1314-1362): PREM = (XMORE/CUT)·PREM
    (cap WK4) then the iterative search — trial WK4 = ORGWK4−PREM, SDIC = RDCLS2, DIFF = SDIC−CSDI, PREM ∓ 0.2 until
    |DIFF| ≤ 0.01, both directions tried, PREM ≤ 0 or PREM > ORGWK4 — and CUT = REMOVE−TOTCUT; label 1050
    TOTCUT += CUT, WK4 −= PREM;
  • DO 1700 (`_cuts_do1700!`) over the same IND2 when it is the last method.
"""
function _thin_rdsl!(s::StandState, act::ScheduledActivity; pts::Union{Nothing,PtSeq} = nothing)
    t = s.trees; n = t.n
    n == 0 && return nothing                        # cuts.f:560-562 ITRN = 0 ⇒ OPDEL1
    silvah_forest_type(s, s.control.cuts.prob0) == 0 && return nothing    # cuts.f:777-781 (ISILFT from SILFTY before the cuts, grincr.f:235)
    target, prm2, ispcut_f, dbhlo, dbhhi, icut_f = act.params
    ispcut = Int(round(ispcut_f))
    icut   = Int(round(icut_f))
    lspecl = icut == 0                                  # cuts.f:798-799
    grps = s.control.sp_groups
    thinpt = pts !== nothing
    pins = thinpt ? Float32(s.plot.points_inv) - Float32(s.plot.nonstockable) : 1f0   # PI − NONSTK
    points = thinpt ? pts.points : [0]
    pinv = Int(s.plot.points_inv)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    ord = _cut_ind2(s, icut)
    cutef1 = prm2                                       # PRMS(2) (OPCHPR-ratcheted across point passes)
    cuteff = prm2                                       # cuts.f:567 label 125 CUTEFF = PRMS(2)
    ran = false                                         # a DO 1100 was reached (cuts.f:1002-1007 leaves IND2 alone)
    for (k, jp) in enumerate(points)
        s.control.cuts.this = 0f0; thinpt && (pts.n_done = k)
        csdi = max(0f0, target)                         # cuts.f:783-784
        sdic = silvah_rdcls2(s, wk4, ispcut, dbhlo, dbhhi; jpnum = jp, pins = pins, grps = grps)
        if csdi > 0f0
            if (sdic + _cut_cradif(s, csdi)) > csdi
                remove = sdic - csdi                    # cuts.f:880-883
                cuteff = remove / sdic
                cuteff > 1f0 && (cuteff = 1f0)
                if cutef1 < cuteff                      # cuts.f:890-895
                    cutef1 = s.control.cuts.chpr = max(0f0, cuteff)           # OPCHPR: PRMS(2) for the next point pass
                elseif !lspecl
                    cuteff = cutef1
                end
            else
                remove = 0f0
            end
        else
            remove = sdic; cuteff = 1f0                 # cuts.f:926-928
        end
        # cuts.f:1002-1007: REMOVE ≤ 0 ⇒ OPDEL1 → 1400 (no later point pass), unless LPTALL has points left.
        (remove > 0f0 || (thinpt && _pt_more(pts, k, jp, pinv))) || (thinpt && (pts.gone = true); break)
        ran = true; s.control.cuts.opdone = true
        totcut = 0f0
        xleft = 999999f0                                # cuts.f:1141
        @inbounds for it in ord
            xleft > 0.0005f0 || break                   # cuts.f:1181-1189 (XLEFT only changes on a cut record)
            (jp > 0 && t.plot_id[it] != jp) && continue  # LINCL point test (cuts.f:1028)
            _cut_eligible(s, it, ispcut, dbhlo, dbhhi, 0f0, 999f0, grps) || continue   # LNOCUT (cuts.f:1083-1096)
            prem = wk4[it] * _cut_share(s, it, icut, cuteff)                     # cuts.f:1197-1201
            prem > wk4[it] && (prem = wk4[it])
            prem <= 0f0 && continue
            cut = prem * silvah_treerd(s, t.species[it], t.dbh[it])   # cuts.f:1245-1247
            (thinpt && pts.thinpt) && (cut = cut * pins)   # cuts.f:1248
            xleft = remove - (totcut + cut)             # cuts.f:1251
            xmore = remove - totcut                     # cuts.f:1259-1266 (ICFLAG 16 / ITHNPA 6)
            if !(xmore > cut)                           # label 955 → the RDCLS2 search (cuts.f:1314-1362)
                prem = (xmore / cut) * prem
                prem > wk4[it] && (prem = wk4[it])
                ipos = false; ineg = false; orgwk4 = wk4[it]
                guard = 0
                while !(ipos && ineg)
                    wk4[it] = orgwk4 - prem
                    sdic = silvah_rdcls2(s, wk4, ispcut, dbhlo, dbhhi; jpnum = jp, pins = pins, grps = grps)
                    diff = sdic - csdi                  # cuts.f:1339
                    abs(diff) > 0.01f0 || break
                    if diff < 0f0
                        prem -= 0.2f0; ineg = true
                        prem <= 0f0 && break
                    else
                        prem += 0.2f0; ipos = true
                        prem > orgwk4 && break
                    end
                    # FVS has no bound here; a NaN PREM (0/0 at a DBH<1 boundary record of a REMOVE=0 LPTALL pass)
                    # would spin forever. Stop after far more steps than any finite search can take.
                    (guard += 1) > 1_000_000 && break
                end
                wk4[it] = orgwk4                        # label 1048
                cut = remove - totcut                   # cuts.f:1365
                # DO 1100 books the FFE pools with this PREM as it stands — negative, or past ORGWK4 — at label 1050
                # (_do1100_commit!, cuts.f:1381-1391), though DO 1700 later removes nothing / exactly PROB for it.
            end
            totcut += cut                               # label 1050
            _do1100_commit!(s, wk4, it, prem)
        end
    end
    ran || return nothing
    return _cuts_trial_end!(s, ord, wk4)
end

# THINAUTO (cuts.f label_150, ICFLAG 1): automatic thinning to a normal-stocking target.
# Ported from Oracle A cutstk.jl AUTSTK + cuts.f:582-597. AUTSTK gives FULSTK = normal
# full stocking (stems/acre) from the BA-weighted mean species SDImax (SDIDEF) and the
# stand QMD (RMSQD): FULSTK = 1 / (0.02483133/tmpmax · QMD^1.605). The thin fires only
# when STOCK ≥ AUTMAX%·FULSTK (SN default 60), and removes FROM BELOW down to a residual
# of AUTMIN%·FULSTK (SN default 45) TPA — i.e. exactly a THINBTA-below to that residual,
# so it delegates to the validated _thin_sorted! (icflag 3).
# ie/cutstk.f ENTRY AUTSTK (the build of every western variant and SN): TBA = 0.0054542·D²·PROB (its own constant, not
# CLSSTK's 0.005454154), RMSQD = the COMMON stand QMD of the last DENSE (stand_qmd), RMSQD**1.605 a libm powf.
# MEASURED FVSkt_up 196396140020004 THINAUTO 2012 (FMIn): with the record-order QMD/STOCK, 0.005454154 and Julia pow, the
# 2022 auto-thin's partial last record removed 1.14910 TPA vs FVS 1.14934 (FMSCUT CTCRWN of record 144) ⇒ FVS_Fuels 1-ULP
# off in 2022/2032; with this AUTSTK + _ontcur_tpa every FVS_Fuels cell is identical.
@inline function _autstk(s::StandState, t::TreeList, wk4, n, sp_sdi_def)
    totba = 0f0; temba = 0f0
    @inbounds for i in 1:n
        d = t.dbh[i]
        tba = 0.0054542f0 * d * d * wk4[i]
        temba += tba * sp_sdi_def[t.species[i]]
        totba += tba
    end
    (totba <= 1f0 || temba <= 1f0) && return 0f0
    tmpmax = temba / totba
    rmsqd = s.plot.qmd                                         # RMSQD of the last DENSE: the CUTS-entry TREDEL runs none
    return rmsqd > 2f0 ? 1f0 / ((0.02483133f0 / tmpmax) * fpow(rmsqd, 1.605f0)) :
                         1f0 / ((0.02483133f0 / tmpmax) * fpow(2f0, 1.605f0))
end

# ONTCUR(7) (cuts.f:460 TREES): the stand TPA as PCTILE (pctile.f) sums it — over IND (DBH descending, RDPSRT), from the
# smallest tree up — at the last DENSE/GRADD (gradd.f:289; cratet at the inventory).
function _ontcur_tpa(s::StandState)::Float32
    t = s.trees; n = t.n
    n == 0 && return 0f0
    ind = Vector{Int32}(undef, n); _rdpsrt!(view(t.dbh, 1:n), ind)
    a = 0f0
    @inbounds for k in n:-1:1; a += t.tpa[Int(ind[k])]; end
    return a
end

# CS AUTSTK (cs/cutstk.f:59-93) — a DIFFERENT normal-stocking model than the SN/NE Reineke `_autstk`: each
# species maps to 1 of 5 STOCKING GROUPS (JJSP), each group has a quadratic normal-yield TPA at the stand QMD
# `TPRED = (A1·RMSQD² + A2·RMSQD + A3)/(0.0054542·RMSQD²)`, and FSTOCK = the BA-weighted mean TPRED over the
# groups present. Empty groups get TPRED=1 but contribute 0 BA (so they drop out). Coefficients + JJSP verbatim
# from cs/cutstk.f:31-43.
const _CS_AUTSTK_A1 = Float32[-0.5779, -0.5373, -0.3430, -0.1433, -0.1879]
const _CS_AUTSTK_A2 = Float32[16.9246, 23.1713, 10.7172,  7.1389,  9.0272]
const _CS_AUTSTK_A3 = Float32[45.7353, 60.8299, 43.0417, 34.3018, 46.7800]
# JJSP (cs/cutstk.f:43): 5*1,2*2,2*3,18*4,3,3*4,3,8*4,3,5,4*4,21*3,10*4,19*3  (MAXSP=96 for CS)
const _CS_AUTSTK_JJSP = Int32[fill(1,5); fill(2,2); fill(3,2); fill(4,18); 3; fill(4,3); 3; fill(4,8); 3; 5;
                              fill(4,4); fill(3,21); fill(4,10); fill(3,19)]
# The normal-yield AUTSTK of cs/ls/canada-on cutstk.f (one form, per-variant data): BASP(g) = Σ 0.0054542·D²·PROB per
# stocking group JJSP(ISP); TPRED(g) = (A1·RMSQD·RMSQD + A2·RMSQD + A3)/(0.0054542·RMSQD·RMSQD) at the DENSE RMSQD (an empty
# group: TPRED=1, BASP=0); FSTOCK = (Σ_g BASP·TPRED)/TOTBA, TOTBA = Σ non-empty BASP — in Fortran's evaluation order.
function _autstk_quad(s::StandState, t::TreeList, wk4, n, jjsp, a1, a2, a3)
    ng = length(a1)
    basp = zeros(Float32, ng)
    @inbounds for i in 1:n
        d = t.dbh[i]; sp = Int(t.species[i])
        g = Int(jjsp[sp])
        basp[g] = basp[g] + 0.0054542f0 * d * d * wk4[i]
    end
    r = s.plot.qmd                                             # RMSQD (COMMON)
    totba = 0f0; sttpa = 0f0
    @inbounds for g in 1:ng
        if basp[g] == 0f0
            tpred = 1f0
        else
            totba = basp[g] + totba
            tpred = ((a1[g] * r * r + a2[g] * r) + a3[g]) / (0.0054542f0 * r * r)
        end
        sttpa = g == 1 ? basp[g] * tpred : sttpa + basp[g] * tpred
    end
    return sttpa / totba                                       # 0/0 without basal area (FVS traps); see _thin_auto!
end
# ls/cutstk.f:31-35 (MAXSP 68) and canada/on/cutstk.f (the same groups + ON's 4 extra species, MAXSP 72)
const _LS_AUTSTK_A1 = Float32[-.1433, -.3430, -.5453, -.0935, -.2996, -.1869]
const _LS_AUTSTK_A2 = Float32[7.1389, 10.7172, 16.222, 5.6206, 14.5479, 10.5087]
const _LS_AUTSTK_A3 = Float32[34.3018, 43.0417, 46.0012, 80.2369, 75.4377, 103.2119]
const _LS_AUTSTK_JJSP = Int32[fill(4,2); fill(6,3); fill(5,6); 1; fill(6,2); fill(1,2); 3; fill(1,12); fill(2,7); fill(1,3);
                              fill(3,4); fill(2,5); fill(3,20)]
const _ON_AUTSTK_JJSP = Int32[_LS_AUTSTK_JJSP; 4; 6; 5; 5]

# cr/cutstk.f ENTRY AUTSTK: GENGYM's Reineke line per model type IMODTY (SLP 1.70008 / 1.65992 types 2-3 / 1.66143 type
# 4 / 1.68265 type 5), TMPMAX = the first nonzero SDIDEF (else 473/408/625/573 by type), TEMP = 10**(−SLP);
# FSTOCK = 1/((TEMP/TMPMAX)·RMSQD**SLP), RMSQD ≤ 2 ⇒ 2.0**SLP.
function _autstk_cr(s::StandState)
    m = Int(s.plot.model_type)
    slp = (m == 2 || m == 3) ? 1.65992f0 : m == 4 ? 1.66143f0 : m == 5 ? 1.68265f0 : 1.70008f0
    tmpmax = 0f0
    for v in s.plot.sp_sdi_def
        v == 0f0 || (tmpmax = v; break)
    end
    tmpmax == 0f0 && (tmpmax = (m == 2 || m == 3) ? 408f0 : m == 4 ? 625f0 : m == 5 ? 573f0 : 473f0)
    temp = fpow(10f0, -slp)
    r = s.plot.qmd                                             # RMSQD (COMMON)
    return r > 2f0 ? 1f0 / ((temp / tmpmax) * fpow(r, slp)) : 1f0 / ((temp / tmpmax) * fpow(2f0, slp))
end

# ne/cutstk.f ENTRY AUTSTK (acd/cutstk.f is the same file): Solomon's NE stocking. Species → 8 groups (JJSP, :44-45; group 8
# = the "other" species); SPTPA(g) = Σ PROB in record order; the group-8 TPA is spread over groups 1-7 in proportion to
# their TPA (:81-84, only when Σ1..7 > 0) AND then again equally (·.14286, :89-93 — FVS falls through label 50 either
# way); TPRED(g) = 10**(B0(g) − 1.605·LOG10(ORMSQD)) (1.0 for an empty group); RSD = Σ SPTPA/TPRED with group 4 divided by
# TPRED(3) (:111, as written); FSTOCK = (100/RSD)·OLDTPA. ORMSQD/OLDTPA = grincr.f:291/295 (RMSQD/TPROB of the last DENSE);
# THINAUTO runs only when no other thinning is due (cuts.f:397-398 LNOAUT), so PROB, TPROB and RMSQD are still the pre-CUTS
# values here. FVS BUG: SPTPA(1:8)/SPATOT are automatic locals never zeroed — the strict (stock-flag) FVSne_up dies with
# SIGFPE at :71 on the stack garbage; the corrected semantics (zeroed per call, private oracle
# /workspace/.fvsup/tmp/ne_autstk/FVSne_autstk, docs/patches/livecrash_ne_autstk_uninit.patch) is what is ported here.
const _NE_AUTSTK_JJSP = Int32[fill(6,7); fill(7,4); fill(6,6); fill(7,8); fill(2,7); fill(4,2); fill(3,5); 2; fill(1,8);
                              fill(2,5); 1; fill(3,12); fill(5,2); fill(3,2); fill(8,38)]
const _NE_AUTSTK_B0 = Float32[4.129, 3.990, 3.938, 4.029, 3.969, 4.135, 4.101]
function _autstk_ne(s::StandState, t::TreeList, n)
    sptpa = zeros(Float32, 8)
    @inbounds for i in 1:n                                     # :69-72
        g = Int(_NE_AUTSTK_JJSP[Int(t.species[i])])
        sptpa[g] = sptpa[g] + t.tpa[i]
    end
    spatot = 0f0
    @inbounds for g in 1:7; spatot = spatot + sptpa[g]; end   # :73-75
    if spatot != 0f0                                           # :76, :81-84
        @inbounds for g in 1:7
            sppro = sptpa[g] / spatot
            sptpa[g] = sptpa[g] + sppro * sptpa[8]
        end
    end
    spatot = sptpa[8]                                          # :89-93 (label 50)
    @inbounds for g in 1:7; sptpa[g] = sptpa[g] + 0.14286f0 * spatot; end
    ormsqd = s.plot.old_qmd                                    # ORMSQD (COMMON, grincr.f:295)
    tpred = ntuple(g -> sptpa[g] == 0f0 ? 1f0 : powf(10f0, _NE_AUTSTK_B0[g] - 1.605f0 * log10f(ormsqd)), 7)   # :97-106
    rsd = ((((((sptpa[1] / tpred[1] + sptpa[2] / tpred[2]) + sptpa[3] / tpred[3]) + sptpa[4] / tpred[3]) +
              sptpa[5] / tpred[5]) + sptpa[6] / tpred[6]) + sptpa[7] / tpred[7])                         # :110-113
    return (100f0 / rsd) * s.plot.old_tpa                              # :114-115
end

function _fulstk(s::StandState, t::TreeList, wk4, n)::Float32
    v = s.variant
    return v isa Northeast ? _autstk_ne(s, t, n) :
             v isa CentralStates ? _autstk_quad(s, t, wk4, n, _CS_AUTSTK_JJSP, _CS_AUTSTK_A1, _CS_AUTSTK_A2, _CS_AUTSTK_A3) :
             v isa LakeStates    ? _autstk_quad(s, t, wk4, n, _LS_AUTSTK_JJSP, _LS_AUTSTK_A1, _LS_AUTSTK_A2, _LS_AUTSTK_A3) :
             v isa Ontario       ? _autstk_quad(s, t, wk4, n, _ON_AUTSTK_JJSP, _LS_AUTSTK_A1, _LS_AUTSTK_A2, _LS_AUTSTK_A3) :
             v isa CentralRockies ? _autstk_cr(s) : _autstk(s, t, wk4, n, s.plot.sp_sdi_def)
end
function _thin_auto!(s::StandState, act::ScheduledActivity)
    t = s.trees; n = t.n
    n == 0 && return nothing
    autmin, autmax, eff = act.params           # as given: an explicit 0 is no default (AUTMIN 0 thins to nothing)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    # CS uses a per-species-group quadratic normal-yield stocking (cs/cutstk.f); SN/NE use the Reineke SDIMAX form.
    # AUTSTK (cutstk.f of the variant's build): cs/ls/canada-on normal-yield groups, cr GENGYM, else ie/cutstk.f (every
    # western variant + SN), ne/cutstk.f Solomon groups (_autstk_ne).
    fulstk = _fulstk(s, t, wk4, n)
    isnan(fulstk) && return nothing            # 0/0 in the normal-yield forms (no basal area), where FVS traps
    # A stand of at most 1 sq ft basal area has FULSTK 0 in ie/cutstk.f: any stock is too much, and all of it goes.
    # cuts.f:578 STOCK = TREES − TCUT: TREES = ONTCUR(7) (:460), TCUT = 0 (the auto thin runs alone, :1950 → label 100)
    stock = _ontcur_tpa(s)
    stock < (autmax / 100f0) * fulstk && return nothing    # cuts.f:588 gate
    rstock = (autmin / 100f0) * fulstk
    remove = stock - rstock                                    # cuts.f:590 REMOVE = STOCK − RSTOCK (no CLSSTK)
    remove <= 0f0 && return nothing
    s.control.cuts.opdone = true
    # from-below thin of REMOVE TPA — the THINBTA-below path (icflag 3, LBELOW) with REMOVE given.
    return _thin_sorted!(s, ScheduledActivity(act.year, Int32(3),
                                              (rstock, eff, 0f0, 999f0, 0f0, 999f0)); remove_given = remove)
end

# THINCC (cuts.f label_400, ICFLAG 11): thin to a residual canopy cover %.
# Ported from Oracle A cuts.jl label_400 + sdical.jl CCCLS + cwidth.jl CWIDTH. The class
# metric is crown cover AREA: CCCLS = Σ_class tpa·CW², where CW is each tree's FOREST-grown
# crown width (CWIDTH/CWCALC with the tree's actual crown ratio — not the open-grown
# iwho=1 form CCF uses). The keyword target is a cover PERCENT → equivalent crown area
# (cuts.f:816, CCC=1): CSDI = −(43560·ln(1−CC/100)/0.785398). REMOVE = area − CSDI;
# CUTEFF = REMOVE/area; sparse (icut=0) = proportional throughout; icut=1/2 sorted.
# IND1 (SPESRT: species groups, lineage-key order within a species — `species_sort!`) as a LOCAL vector, for cut-time
# class sums that FVS accumulates in IND1 order (CCCLS). Built fresh so the shared `scratch.idx1` is not disturbed.
function _ind1_order(s::StandState)
    t = s.trees; buf = s.scratch.ind1_buf; k = 0
    sk = t.sort_key
    @inbounds for sp in 1:MAXSP
        start = k + 1
        for i in 1:t.n
            t.species[i] == sp && (k += 1; buf[k] = Int32(i))
        end
        k > start && sort!(view(buf, start:k); by = j -> sk[j], alg = InsertionSort)   # stable ⇒ same ties
    end
    return view(buf, 1:k)
end

function _thin_cc!(s::StandState, act::ScheduledActivity)
    t = s.trees; n = t.n
    n == 0 && return nothing
    cc_target, cuteff_p, ispcut_f, dbhlo, dbhhi_p, icut_f = act.params
    cc_target >= 100f0 && return nothing           # cuts.f:823 cancel if ≥100%
    ispcut = Int(round(ispcut_f))
    icut   = Int(round(icut_f))
    valmin = dbhlo
    valmax = dbhhi_p <= dbhlo ? 999f0 : dbhhi_p
    csdi = cc_target <= 0f0 ? 0f0 :
           -(43560f0 * flog(1f0 - cc_target / 100f0) / 0.785398f0)

    # per-tree forest-grown crown width (CRWDTH array, cwidth.f → cwcalc.f IWHO=0) — the variant CRWDTH, so western
    # variants use their cwcalc (was the eastern crown_width for every variant ⇒ 0.5 ft ⇒ wrong THINCC cover target)
    cw = Vector{Float32}(undef, n)
    @inbounds for i in 1:n
        cw[i] = stored_crwdth(s, i)
    end

    grps = s.control.sp_groups                         # SPGROUP table (for ispcut<0)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    # CCCLS (sdical.f:342-409): CRA = Σ CRWDTH(I)²·WK4(I) accumulated in IND1 (SPESRT species-order) sequence —
    # Float32 summation order matters (record-order summing put CUTEFF 1 ULP off live ⇒ ±1 residual TopHt/ACC).
    area = 0f0
    @inbounds for i in _ind1_order(s)
        d = t.dbh[i]; d <= 0f0 && continue
        _cut_eligible(s, i, ispcut, valmin, valmax, 0f0, 999f0, grps) || continue
        area += cw[i] * cw[i] * wk4[i]
    end
    # cuts.f:846-884: CCC = CCCOEF (CCCOEF2 when set) — 1 by default (grinit.f), but canada/on/grinit.f never sets it, so ON runs with CCC=0:
    # CCCSDI = ALOG(1-CCT/100)/(CCC/100)*(-1) = +Inf, CRADIF = Inf, `SDIC+CRADIF > CSDI` holds, ICFLAG=11 with CCC<1 ⇒ RSTOCK = CSDI+CRADIF = Inf,
    # REMOVE = SDIC-Inf = -Inf ⇒ no tree is ever cut (MEASURED FVSon_tiered DEBUG CUTS kwcov_on thincc: CCCOEF 0, CRADIF Infinity, RTPA 0).
    if csdi > 0f0
        ccc = 1f0
        s.control.cc_coef != 1f0 && (ccc = s.control.cc_coef)
        s.control.cc_coef2 != 1f0 && (ccc = s.control.cc_coef2)
        cct = 100f0 * (1f0 - fexp(-0.01f0 * (100f0 * csdi * 0.785398f0 / 43560f0)))   # EXP/ALOG = glibc expf/logf
        cccsdi = (flog(1f0 + (-cct / 100f0)) / (ccc / 100f0)) * (-1f0)
        cradif = abs((((cccsdi / 100f0) / 0.785398f0) * 43560f0) - csdi)
        (area + cradif) > csdi || return nothing
        rstock = ccc < 1f0 ? csdi + cradif : ccc > 1f0 ? csdi - cradif : csdi
        remove = area - rstock
        remove > 0f0 || return nothing
        s.control.cuts.opdone = true
        cuteff = remove / area
        cuteff > 1f0 && (cuteff = 1f0)
        cuteff_p < cuteff && (s.control.cuts.chpr = max(0f0, cuteff))
        ce = cuteff_p < cuteff ? cuteff : cuteff_p     # cuts.f:890-895 CUTEF1 vs CUTEFF (ICUT > 0 only uses `ce`)
    else                                                # cuts.f:911-933 CSDI ≤ 0: REMOVE = SDIC, CUTEFF = 1
        area > 0f0 || return nothing
        remove = area; cuteff = 1f0; ce = 1f0
    end

    ord = icut == 0 ? Int32.(1:n) : Int32[]            # IND2 of the cuts.f DO 1700 pass: identity (LSPECL) / the sorted order below
    @inline function _rmc!(i, prem)
        prem <= 0f0 && return
        _do1100_commit!(s, wk4, i, prem)
        return
    end

    if icut != 0
        lbelow = icut == 1
        key = Vector{Float32}(undef, n)
        @inbounds for i in 1:n
            key[i] = _cut_key(s, i, lbelow)
        end
        order = Vector{Int32}(undef, n); _rdpsrt!(key, order)
        ord = order
    end
    # cuts.f DO 1100 (ICFLAG 11), in IND2 order (identity when LSPECL): stop once REMOVE−TOTCUT ≤ 0 (:1185); PREM =
    # WK4·CUTEFF (CUTEF1 when ICUT > 0, :893), CUT = PREM·CRWDTH² (:1228), XLEFT = REMOVE−(TOTCUT+CUT); the record that
    # overshoots (XLEFT < 0, :1271) is the last: PREM = ((XLEFT+CUT)/CUT)·PREM (:1366), CUT = REMOVE−TOTCUT (:1368).
    cef = icut == 0 ? cuteff : ce
    totcut = 0f0
    @inbounds for it in ord
        remove - totcut > 0f0 || break
        d = t.dbh[it]; d <= 0f0 && continue
        _cut_eligible(s, it, ispcut, valmin, valmax, 0f0, 999f0, grps) || continue
        prem = wk4[it] * _cut_share(s, it, icut, cef)
        prem > wk4[it] && (prem = wk4[it])
        prem <= 0f0 && continue
        cut_v = prem * cw[it] * cw[it]
        xleft = remove - (totcut + cut_v)
        if xleft < 0f0
            prem = ((xleft + cut_v) / cut_v) * prem
            cut_v = remove - totcut
        end
        totcut += cut_v
        _rmc!(it, prem)
    end

    return _cuts_trial_end!(s, ord, wk4)
end

# THINQFA (cuts.f label_350, ICFLAG 17): Q-factor diameter-distribution thin. Ported from
# Oracle A cutqfa.jl (CUTQFA + CYCQFA) + cuts.f:671-759. Divides [valmin,valmax] into
# diameter classes of width DIACW; builds a target negative-exponential (Q-factor)
# distribution that meets the stand-level target (TARQFA in TPA/BA/SDI per QFATAR),
# yielding a residual target per class (clstar2); then thins each class that has excess
# down to its residual via the validated per-class residual path (_thindbh! for TPA/BA,
# _thin_sdi! for SDI). aux carries QFATAR (0=BA, 1=TPA, 2=SDI).
# `icut`: cuts.f never sets ICUT for a THINQFA (label 350 on), and the SDI target reads it (:894): the direction of the last THINSDI,
# THINCC, THINRDEN, THINRDSL or THINPT of this call stays in force. Without one ICUT is unset (docs/FVS_SOURCE_BUGS.md) and taken as 0.
function _thin_qfa!(s::StandState, act::ScheduledActivity; icut::Integer = 0, pst::Union{Nothing,_PtState} = nothing)
    t = s.trees; n = t.n
    n == 0 && return nothing
    valmin, valmax_p, spec_f, qfac, diacw, tarqfa_p = act.params
    valmax = valmax_p < valmin ? 9999f0 : valmax_p
    ispcut = Int(round(spec_f))
    qfatar = Int(round(act.aux))                      # 0=BA, 1=TPA, 2=SDI
    ctar0  = max(0f0, tarqfa_p)
    (qfac <= 0f0 || diacw <= 0f0) && return nothing
    ndcls = Int(floor((valmax - valmin) / diacw))
    (ndcls < 1 || ndcls > 30) && return nothing
    _dbg_cuts_on(s) || rpt_qfa_classes(s, valmin, valmax, diacw, ndcls)

    # diameter-class midpoints (top class centred at valmax−DIACW/2, descending)
    dcls = Vector{Float32}(undef, ndcls)
    dcls[ndcls] = valmax - diacw / 2f0
    for i in ndcls-1:-1:1; dcls[i] = dcls[i+1] - diacw; end

    # per-class current TPA (tpacls1) and per-tree metric (clstar1: BA/TPA/SDI per tree)
    grps = s.control.sp_groups                          # SPGROUP table (for ispcut<0)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    tpacls1 = zeros(Float32, ndcls); clstar1 = zeros(Float32, ndcls)
    for i in 1:ndcls
        dlo = dcls[i] - diacw / 2f0; dhi = dcls[i] + diacw / 2f0
        ctpa = _clsstk(s, wk4, n, 1, ispcut, dlo, dhi, 0f0, 999f0, grps)
        tpacls1[i] = ctpa
        clstar1[i] = if ctpa <= 0f0
            0f0
        elseif qfatar <= 0      # BA per tree
            _clsstk(s, wk4, n, 2, ispcut, dlo, dhi, 0f0, 999f0, grps) / ctpa
        elseif qfatar <= 1      # TPA per tree = 1
            1f0
        else                    # SDI per tree: cutqfa.f:133-146 SDICLS(IWHO=1 ⇒ PROB = the untouched WK4), SDIC2 if LZEIDE else SDIC
            sd, sd2, _, _ = _sdicls(s, wk4, ispcut, dlo, dhi; grps = grps)
            (s.control.zeide_sdi ? sd2 : sd) / ctpa
        end
    end
    suminv = 0f0
    for i in 1:ndcls; suminv += clstar1[i] * tpacls1[i]; end
    suminv < ctar0 && return nothing              # not enough inventory to meet target

    # Q-factor convergence (cutqfa.jl:111-164) → clstar2 = residual target per class
    tpacls4 = copy(tpacls1)
    tpacls2 = zeros(Float32, ndcls); tpacls3 = zeros(Float32, ndcls)
    clstar2 = zeros(Float32, ndcls)
    dinom = 0f0
    for i in 1:ndcls; dinom += clstar1[i] / fpowi(qfac, i-1); end
    dinom <= 0f0 && return nothing
    s.control.cuts.opdone = true
    tpa1 = ctar0 / dinom
    ctar = ctar0
    for _iter in 1:200
        for i in 1:ndcls
            tpacls2[i] = tpa1 / fpowi(qfac, i-1)
            tpacls3[i] = tpacls4[i] - tpacls2[i]
        end
        sumtar = 0f0
        for i in 1:ndcls
            sumtar += (tpacls3[i] <= 0f0 ? tpacls4[i] : tpacls2[i]) * clstar1[i]
        end
        dinom2 = 0f0
        for i in 1:ndcls
            if tpacls3[i] > 0f0
                dinom2 += clstar1[i] / fpowi(qfac, i-1); tpacls4[i] = tpacls3[i]
            else
                tpacls4[i] = 0f0
            end
        end
        sumv = 0f0
        for i in 1:ndcls
            clstar2[i] = tpacls3[i] > 0f0 ? clstar2[i] + tpacls2[i] * clstar1[i] :
                                            tpacls1[i] * clstar1[i]
            sumv += clstar2[i]
        end
        abs(ctar0 - sumv) < 0.1f0 && break
        dinom2 > 0f0 && (tpa1 = (ctar - sumtar) / dinom2)
        ctar -= sumtar
        abs(tpa1) <= 0.1f0 && break
    end

    # thin each excess class down to its residual target (per-class residual path). cuts.f only lowers WK4 per class
    # (CYCQFA re-enters label 352 → 355/550 → DO 1100); the removals are applied and ESTUMP-logged by ONE DO 1700 pass
    # over IT=IND2(I) = record order (LSPECL) after the last class — NOT class by class — so the stump list (and with it
    # the sprout-record order/TPA) is in record order.
    jp = 0
    for i in 1:ndcls
        (tpacls1[i] * clstar1[i] - clstar2[i]) > 1f-5 || continue
        s.control.cuts.this = 0f0
        dlo = dcls[i] - diacw / 2f0; dhi = dcls[i] + diacw / 2f0
        if qfatar <= 1
            ctpa_t = qfatar <= 0 ? 0f0 : clstar2[i]
            cba_t  = qfatar <= 0 ? clstar2[i] : 0f0
            _thindbh!(s, ScheduledActivity(act.year, Int32(8),
                                           (dlo, dhi, 0f0, Float32(ispcut), ctpa_t, cba_t)); wk4ext = wk4, jpnum = jp)
        else
            _thin_sdi!(s, ScheduledActivity(act.year, Int32(10),          # CUTEF1 = CUTEFF = 1, LSPECL (cuts.f label 350)
                                            (clstar2[i], 1f0, Float32(ispcut), dlo, dhi, 0f0)); wk4ext = wk4, icut0 = icut,
                       pts = jp == 0 ? nothing : PtSeq([jp], :one, 0, Int[], 0, false))
        end
        if pst !== nothing && any(k -> (tpacls1[k] * clstar1[k] - clstar2[k]) > 1f-5, i+1:ndcls)
            _qfa_next_class!(s, pst, qfatar) || break
            jp = pst.jpnum
        end
    end
    return _cuts_trial_end!(s, 1:n, wk4)
end

# THINPT (cuts.f label 475→400, ICFLAG 15): point-level thin. SETPTHIN sets the point sequence (one point, every point =
# LPTALL, or a PTGROUP) and the residual attribute ITHNPA (1 TPA, 2 BA, 3 SDI, 4 crown cover, 5 Lu Curtis RD, 6 SILVAH
# RD). THINPT gives the residual + DBH class + direction (0 throughout / 1 below / 2 above).
# THINPT for the LINEAR point attributes (ITHNPA 1 TPA / 2 BA / 4 crown cover) — a faithful port of cuts.f
# label 475 → 400/425 → DO 1100 (ICFLAG 15):
#   per point JPNUM: SDIC = the point's stock over [DBHLO,DBHHI)·[0,999) × (PI−NONSTK) (CLSSTK/CCCLS, cutstk.f);
#   CSDI>0: if SDIC+CRADIF > CSDI then REMOVE=SDIC−CSDI, CUTEFF=min(REMOVE/SDIC,1); CUTEF1=PRMS(2):
#     CUTEF1<CUTEFF ⇒ PRMS(2)=CUTEFF (OPCHPR — the RATCHET: the next point pass re-reads PRMS(2) at label 400),
#     else ICUT>0 ⇒ CUTEFF=CUTEF1 (cuts.f:879-887); else REMOVE=0.  CSDI=0 ⇒ REMOVE=SDIC, CUTEFF=1 (:926-928).
#   DO 1100 over IND2 (identity when ICUT=0 ⇒ LSPECL; else ONE full-list RDPSRT of the WK2 priority, :1133),
#   stop once REMOVE−TOTCUT ≤ 0; PREM = WK4·CUTEFF (cap WK4); CUT = PREM·w·(PI−NONSTK) (w = 1 / D²·k / CRWDTH²);
#   XLEFT = REMOVE−(TOTCUT+CUT) < 0 ⇒ last record PREM·=(XLEFT+CUT)/CUT, CUT=REMOVE−TOTCUT (:1374-1376).
function _thin_pt_linear!(s::StandState, act::ScheduledActivity, ps::PtSeq, ithnpa::Int32)
    t = s.trees; n = t.n
    csdi0, cutef1, spec_f, dbhlo, dbhhi_p, dir_f = act.params
    ispcut = Int(round(spec_f)); icut = Int(round(dir_f))
    valmin = dbhlo; valmax = dbhhi_p <= dbhlo ? 999f0 : dbhhi_p
    grps = s.control.sp_groups
    pins = Float32(s.plot.points_inv) - Float32(s.plot.nonstockable)   # PI − NONSTK
    pinv = Int(s.plot.points_inv)
    points = ps.points
    # CC: per-record crown width CWDI = CRWDTH(I)
    cwv = zeros(Float32, n)
    if ithnpa == 4
        @inbounds for i in 1:n
            cwv[i] = stored_crwdth(s, i)   # CRWDTH(I)
        end
    end
    # stock summation order: CLSSTK walks IC=1..ITRN (cutstk.f); CCCLS walks IND1 = species-major then record
    # (sdical.f DO 240 II=1,ITRN; I=IND1(II))
    sorder = ithnpa == 4 ? sort(collect(1:n); by = i -> (Int(t.species[i]), i)) : collect(1:n)
    # CC target: percent cover → crown area (cuts.f:815-817); ≥100% cancels the request (:822-825)
    csdi = max(0f0, csdi0)
    if ithnpa == 4 && csdi > 0f0
        csdi >= 100f0 && return nothing
        csdi = (43560f0 * flog(1f0 - (csdi / 100f0)) / 0.785398f0) * (-1f0)
    end
    # CCADJ-free CRADIF (CCCOEF=CCCOEF2=1 ⇒ CCC=1): the Float32 round-off residual FVS adds to SDIC in the test
    cccl1 = 100f0 * csdi * 0.785398f0 / 43560f0
    cct = 100f0 * (1f0 - fexp(-0.01f0 * (100f0 * csdi * 0.785398f0 / 43560f0)))
    cccsdi = (flog(1f0 + (-cct / 100f0))) / (1f0 / 100f0) * (-1f0)
    cradif = abs((((cccsdi / 100f0) / 0.785398f0) * 43560f0) - csdi)
    lspecl = icut == 0
    order = Int32.(1:n)
    if !lspecl
        key = Vector{Float32}(undef, n)
        @inbounds for i in 1:n
            key[i] = _cut_key(s, i, icut == 1)
        end
        _rdpsrt!(key, order)
    end
    # JPNUM 0 (a THINPT carried over without a SETPTHIN point this cycle) = the whole stand: CLSSTK/CCCLS take every record
    # and scale no stocking (`IF(JPNUM.GT.0) TPA=TPA*(PI-FLOAT(NONSTK))`, cutstk.f:76/98) — the CUT is still ×(PI−NONSTK).
    elig(i, jp) = (jp == 0 || t.plot_id[i] == jp) && _cut_eligible(s, i, ispcut, valmin, valmax, 0f0, 999f0, grps)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    gate = !ps.thinpt && s.control.ithnpa in (Int32(5), Int32(6))      # cuts.f:1184: ITHNPA counts for THINCC, too
    ran = false                                         # a DO 1100 was reached (cuts.f:1002-1007 leaves IND2 alone)
    for (k, jp) in enumerate(points)
        ps.n_done = k; s.control.cuts.this = 0f0
        sdic = 0f0
        @inbounds for i in sorder
            elig(i, jp) || continue
            tpa_i = jp > 0 ? wk4[i] * pins : wk4[i]
            d = t.dbh[i]
            sdic += ithnpa == 1 ? tpa_i :
                    ithnpa == 2 ? tpa_i * (d * d * 0.005454154f0) :
                    cwv[i] * cwv[i] * tpa_i
        end
        if csdi > 0f0
            if sdic + cradif > csdi
                remove = sdic - csdi
                cuteff = remove / sdic
                cuteff > 1f0 && (cuteff = 1f0)
                if cutef1 < cuteff
                    cutef1 = s.control.cuts.chpr = max(0f0, cuteff)            # OPCHPR: PRMS(2) ratchets for the next point pass
                elseif !lspecl
                    cuteff = cutef1
                end
            else
                remove = 0f0; cuteff = 0f0
            end
        else
            remove = sdic; cuteff = 1f0
        end
        remove > 0f0 || (_pt_more(ps, k, jp, pinv) ? continue : (ps.gone = true; break))   # cuts.f:1002-1007
        ran = true; s.control.cuts.opdone = true
        totcut = 0f0; xleft = 999999f0
        @inbounds for it in order
            (gate ? xleft > 0.0005f0 : remove - totcut > 0f0) || break
            elig(it, jp) || continue
            prem = wk4[it] * _cut_share(s, it, icut, cuteff)
            prem > wk4[it] && (prem = wk4[it])
            prem <= 0f0 && continue
            # CUT in FVS's evaluation order (cuts.f:1204-1208 / :1225-1228): CUT=PREM; BA ⇒ PREM*D*D*0.005454154;
            # CC ⇒ PREM*CWDI*CWDI; then ×(PI−NONSTK).
            d = t.dbh[it]
            cut = ithnpa == 2 ? prem * d * d * 0.005454154f0 :
                  ithnpa == 4 ? prem * cwv[it] * cwv[it] : prem
            ps.thinpt && (cut = cut * pins)
            xleft = remove - (totcut + cut)
            if xleft < 0f0
                prem = ((xleft + cut) / cut) * prem
                cut = remove - totcut
            end
            totcut += cut
            _do1100_commit!(s, wk4, it, prem)
        end
    end
    ran || return nothing
    return _cuts_trial_end!(s, order, wk4)
end

# An inventory point number → FVS sequential point (cuts.f:510-520): ITHNPI = 1 (POINTREF default) matches IPVEC, else the
# number is taken as sequential when ≤ IPTINV. 0 = not found.
function _pt_seq_index(s::StandState, jp::Integer)::Int
    np = Int(s.plot.points_inv); pid = s.control.ipvec   # IPVEC incl. the carried tail beyond IPTKNT
    s.control.ithnpi != Int32(1) && return (1 <= jp <= np) ? Int(jp) : 0
    @inbounds for ipchk in 1:min(np, length(pid))
        pid[ipchk] == jp && return ipchk
    end
    return 0
end

# SETPTHIN activity (cuts.f:490-528): JPNUM = NINT(PRMS(1)); 0 ⇒ LPTALL; negative ⇒ point group −JPNUM (LPTGROUP, JPT=1,
# JPNUM = its first point). The point is mapped to its sequential index; unmatched ⇒ OPDEL1 (nothing changes). Otherwise
# ITHNPN = IFIX(PRMS(1)) when PRMS(1) ≥ 0 and ITHNPA = IFIX(PRMS(2)) when > 0 — both persist across cycles.
function _setpthin!(s::StandState, act::ScheduledActivity, pst::_PtState)
    c = s.control
    p1 = act.params[1]; p2 = act.params[2]
    jp = p1 >= 0f0 ? unsafe_trunc(Int, p1 + 0.5f0) : unsafe_trunc(Int, p1 - 0.5f0)   # IFIX(PRMS(1)±.5)
    if jp == 0
        pst.lptall = true
    else
        if jp < 0
            g = -jp
            (1 <= g <= Int(c.n_ptgroups)) || return
            pst.lptgroup = true; pst.jpt = 1; pst.grp = g
            jp = Int(c.ptgroup_assign[g, 2])
        end
        k = _pt_seq_index(s, jp)
        k == 0 && return                                    # OPDEL1(KUT)
        pst.jpnum = k
    end
    p1 >= 0f0 && (c.ithnpn = unsafe_trunc(Int32, p1))
    p2 > 0f0 && (c.ithnpa = unsafe_trunc(Int32, p2))
    return
end

# THINPT (cuts.f:947-981, label 475): cancelled when no point (ITHNPN 0 without LPTALL) or no attribute (ITHNPA 0) is in force —
# both carried over from an earlier SETPTHIN, of this or an earlier cycle. LPTALL thins JPNUM+1..IPTINV; LPTGROUP the group's
# points from position JPT+1 on; otherwise the one point JPNUM (0 = the whole stand, the cross-cycle carry-over).
function _thinpt_dispatch!(s::StandState, act::ScheduledActivity, pst::_PtState)
    c = s.control
    ((c.ithnpn == Int32(0) && !pst.lptall) || c.ithnpa == Int32(0)) && return nothing
    ithnpa = c.ithnpa
    ithnpa > Int32(7) && return nothing
    (all_, group) = _points_set(s, pst)
    if (ithnpa == 6 && silvah_forest_type(s, s.control.cuts.prob0) == 0) || (ithnpa == 4 && act.params[1] >= 100f0)      # cancelled at its first point: LPTALL stays set
        all_ && (pst.jpnum += 1)
        group && (pst.jpt += 1; pst.jpnum = _pt_seq_index(s, Int(c.ptgroup_assign[pst.grp, pst.jpt])))
        return nothing
    end
    (all_ || group) || return _thin_pt!(s, act, PtSeq([pst.jpnum], :one), ithnpa)
    return _each_point!(ps -> _thin_pt!(s, act, ps, ithnpa), s, pst)
end

"LPTALL, and LPTGROUP with points left to do."
_points_set(s::StandState, pst::_PtState) =
    (pst.lptall, !pst.lptall && pst.lptgroup && pst.jpt <= Int(s.control.ptgroup_assign[pst.grp, 1]))

"Runs `f` on the points still to be thinned, all of them (SETPTHIN 0) or those of the group, and leaves JPT and JPNUM where the loop ends."
function _each_point!(f, s::StandState, pst::_PtState)
    pinv = Int(s.plot.points_inv)
    if pst.lptall
        ps = PtSeq(collect(pst.jpnum+1:max(pst.jpnum + 1, pinv)), :all)
        r = f(ps); pst.lptall = ps.gone; pst.jpnum = pinv   # cuts.f:1503-1507: the loop ends with JPNUM = IPTINV; LPTALL goes off only here
        return r
    end
    c = s.control; cnt = Int(c.ptgroup_assign[pst.grp, 1])
    pts = Int[]; jpts = Int[]; jpt = pst.jpt
    while jpt <= cnt                                        # cuts.f:963-975 / :1509-1522
        jpt += 1
        k = _pt_seq_index(s, Int(c.ptgroup_assign[pst.grp, jpt]))
        k == 0 && break                                     # an unmatched point ends this THINPT's group loop
        push!(pts, k); push!(jpts, jpt)
    end
    if isempty(pts)
        pst.jpt = jpt
        return nothing
    end
    ps = PtSeq(pts, :group, cnt, jpts, 0, true)
    r = f(ps)
    nd = max(ps.n_done, 1)
    # JPT/JPNUM where the loop left off: a cuts.f:1002-1007 stop keeps the group position (a later THINPT of the
    # cycle resumes after it); running past the list leaves JPT on the unmatched point (or IPTGRP(g,1)+1).
    pst.jpt = nd == length(pts) ? jpt : jpts[nd]
    pst.jpnum = pts[nd]
    return r
end

"Label 1350 between two diameter classes of THINQFA (cuts.f:1500-1528): is the next class cut, too? It is not when label 400 takes over for a point."
function _qfa_next_class!(s::StandState, pst::_PtState, qfatar::Int)::Bool
    pst.lptall && return false
    c = s.control
    while _points_set(s, pst)[2]
        raw = Int(c.ptgroup_assign[pst.grp, pst.jpt+1]); k = _pt_seq_index(s, raw)
        (k > 0 && qfatar >= 2) && return false              # label 425 thins the point to an SDI: `_points_after!`
        pst.jpt += 1; pst.jpnum = k > 0 ? k : raw
        k == 0 && return true                               # no such point: on to the next class, for the trees of "point" `raw`
        if pst.jpt >= Int(c.ptgroup_assign[pst.grp, 1])     # label 400 finds nothing to remove (cuts.f:1002-1007)
            c.cuts.this = 0f0; return false
        end
    end
    return true
end

"""
    _points_after!(s, act, pst)

Label 1350 (cuts.f:1500-1524) comes after every cut method, not only THINPT: with all points (SETPTHIN 0) or a point group still set, the method
goes back to label 400 for each point, as if it were a density thinning. For THINSDI, THINCC, THINRDEN and THINRDSL that cuts every point to the
same target once more. For the others SDIC is not computed: nothing is removed, and with THIS = 0 the activity is deleted although its first pass
has cut. MEASURED FVSnc pilot NC-1-81: SETPTHIN 0, then THINBTA 300 cuts and is "DELETED OR CANCELED".
"""
function _points_after!(s::StandState, act::ScheduledActivity, pst::_PtState)
    any(_points_set(s, pst)) || return nothing
    (act.icflag == Int32(17) && act.aux < 2f0 && s.control.cuts.this == 0f0) && return nothing      # `_qfa_next_class!` ended it
    k = s.control.cuts; ic = act.icflag; p = act.params
    isnan(k.chpr) || (act = ScheduledActivity(act.year, ic, (p[1], k.chpr, p[3], p[4], p[5], p[6]), act.aux))    # OPCHPR: PRMS(2)
    _each_point!(s, pst) do ps
        k.this = 0f0; ps.n_done = length(ps.points); ps.thinpt = false
        ic == Int32(10) || (ic == Int32(17) && act.aux == 2f0) ? _thin_sdi!(s, act; pts = ps) :
            ic == Int32(11) ? _thin_pt_linear!(s, act, ps, Int32(4)) :
            ic == Int32(14) ? _thin_pt_rd!(s, act, ps) :
            ic == Int32(16) ? _thin_rdsl!(s, act; pts = ps) : (ps.gone = true; nothing)
    end
    return nothing
end

function _thin_pt!(s::StandState, act::ScheduledActivity, ps::PtSeq, ithnpa::Int32)
    s.trees.n == 0 && return nothing
    (ithnpa == 1 || ithnpa == 2 || ithnpa == 4) && return _thin_pt_linear!(s, act, ps, ithnpa)
    ithnpa == 3 && return _thin_sdi!(s, act; pts = ps)    # SDI (cuts.f ITHNPA 3, label 425/955)
    ithnpa == 5 && return _thin_pt_rd!(s, act, ps)        # Lu Curtis RD (cuts.f ITHNPA 5)
    ithnpa == 6 && return _thin_rdsl!(s, act; pts = ps)   # SILVAH RD (cuts.f ITHNPA 6)
    return nothing                                    # ITHNPA 7: label 400 with no attribute branch ⇒ nothing
end

# THINPT attribute 5 (ICFLAG 15, ITHNPA 5): Lu et al. Curtis relative density, cuts.f label 425 (:827-831 / :912-916) +
# DO 1100 (:1238-1243, :1255-1270, :1310-1361, :1365-1374), per point of the sequence:
#   SDIC = RDCLS class CRD of the point ×(PI−NONSTK); TSUMD2/TCLKNT = the WHOLE-stand ΣD²·TPA / ΣTPA (RDCLS loop 320).
#   CSDI>0: SDIC+CRADIF > CSDI ⇒ REMOVE = SDIC−CSDI, CUTEFF ratchet as the linear attributes; CSDI ≤ 0 ⇒ REMOVE = SDIC.
#   DO 1100 runs while XLEFT > .0005 (XLEFT from the previous record; 999999 at the start): PREM = WK4·CUTEFF;
#   TEMP = TSUMD2 − PREM·D²; CUT = (SDIC − TEMP·0.0054542 / (TEMP/(TCLKNT−PREM))**0.25)·(PI−NONSTK);
#   XLEFT = SDIC − (CSDI+CUT); XMORE = SDIC − CSDI > CUT ⇒ the record is cut whole, else (label 955) PREM = XMORE/CUT·PREM
#   and the ±0.2 RDCLS search on DIFF = REMOVE − SDIC (SDIC overwritten), CUT = REMOVE − TOTCUT; then
#   TSUMD2 −= PREM·D², TCLKNT −= PREM (label 1050). The old jl path linearised RD about the point QMD instead.
function _thin_pt_rd!(s::StandState, act::ScheduledActivity, ps::PtSeq)
    t = s.trees; n = t.n
    target, cutef1, ispcut_f, dbhlo, dbhhi_p, icut_f = act.params
    ispcut = Int(round(ispcut_f)); icut = Int(round(icut_f))
    valmin = dbhlo; valmax = dbhhi_p <= dbhlo ? 999f0 : dbhhi_p
    lspecl = icut == 0
    grps = s.control.sp_groups
    pins = Float32(s.plot.points_inv) - Float32(s.plot.nonstockable)
    pinv = Int(s.plot.points_inv)
    wk4 = Float32[t.tpa[i] for i in 1:n]
    ord = _cut_ind2(s, icut)
    gate = ps.thinpt || s.control.ithnpa in (Int32(5), Int32(6))
    ran = false                                         # a DO 1100 was reached (cuts.f:1002-1007 leaves IND2 alone)
    for (k, jp) in enumerate(ps.points)
        ps.n_done = k; s.control.cuts.this = 0f0
        csdi = max(0f0, target)
        sdic, tpafac, diamfac, tsumd2, tclknt = _rdcls(s, wk4, ispcut, valmin, valmax, grps; jpnum = jp, pins = pins)
        if csdi > 0f0
            if (sdic + _cut_cradif(s, csdi)) > csdi
                remove = sdic - csdi
                cuteff = remove / sdic
                cuteff > 1f0 && (cuteff = 1f0)
                if cutef1 < cuteff
                    cutef1 = s.control.cuts.chpr = max(0f0, cuteff)            # OPCHPR: PRMS(2) ratchets for the next point pass
                elseif !lspecl
                    cuteff = cutef1
                end
            else
                remove = 0f0; cuteff = 0f0
            end
        else
            remove = sdic; cuteff = 1f0
        end
        remove > 0f0 || (_pt_more(ps, k, jp, pinv) ? continue : (ps.gone = true; break))   # cuts.f:1002-1007
        ran = true; s.control.cuts.opdone = true
        totcut = 0f0; xleft = 999999f0
        @inbounds for it in ord
            (gate ? xleft > 0.0005f0 : remove - totcut > 0f0) || break      # cuts.f:1176-1180 (ITHNPA 5 gate)
            (jp == 0 || t.plot_id[it] == jp) || continue
            _cut_eligible(s, it, ispcut, valmin, valmax, 0f0, 999f0, grps) || continue
            prem = wk4[it] * _cut_share(s, it, icut, cuteff)
            prem > wk4[it] && (prem = wk4[it])
            prem <= 0f0 && continue
            d = t.dbh[it]
            temp = tsumd2 - prem * d * d
            cut = sdic - (temp * 0.0054542f0) / fpow(temp / (tclknt - prem), 0.25f0)
            cut = cut * pins
            xleft = sdic - (csdi + cut)
            xmore = sdic - csdi
            if !ps.thinpt                                # THINRDEN (cuts.f:1232-1237, :1262-1264)
                cut = (tpafac + diamfac * fpow(d, 2f0)) * prem
                xleft = remove - (totcut + cut); xmore = remove - totcut
            end
            if !(xmore > cut)                            # label 955
                prem = (xmore / cut) * prem
                prem > wk4[it] && (prem = wk4[it])
                ipos = false; ineg = false; orgwk4 = wk4[it]
                while !(ipos && ineg)
                    wk4[it] = orgwk4 - prem
                    sdic, tpafac, diamfac, _, _ = _rdcls(s, wk4, ispcut, valmin, valmax, grps; jpnum = jp, pins = pins)
                    diff = remove - sdic
                    abs(diff) > 0.01f0 || break
                    if diff < 0f0
                        prem -= 0.2f0; ineg = true
                        prem <= 0f0 && break
                    else
                        prem += 0.2f0; ipos = true
                        prem > orgwk4 && break
                    end
                end
                wk4[it] = orgwk4                         # label 1048
                cut = remove - totcut
            end
            totcut += cut                                # label 1050
            tsumd2 = tsumd2 - prem * d * d
            tclknt = tclknt - prem
            _do1100_commit!(s, wk4, it, prem)
        end
    end
    ran || return nothing
    return _cuts_trial_end!(s, ord, wk4)
end


"""
    _cutlist_capture!(s, prob0)

cuts.f:1740 `CALL PRTRLS (2)` → dbscuts.f, for an applied (not PRETEND, not MINHARV-canceled) cut: the CUTLIST
activities (code 199) dated in THIS cycle (prtrls.f OPFIND(1,199); an activity in a cut-free cycle is simply never
done) each write the removed-record rows — skipping a field-4 code-2 request (prtrls.f `TEM(3).EQ.2`) and a
duplicate of an earlier request's parameters (DUPCHK), and stopping after the first when ICUTLIST=2 (database-only
⇒ DBSKODE=0 ⇒ RETURN). Requires DATABASE CUTLIDB (ICUTLIST>0, dbscuts.f:61).
"""
function _cutlist_capture!(s::StandState)
    c = s.control
    c.dbs_cutlist || return
    reqs = prtrls_requests!(s, 2, Int(c.cycle) + 1)    # OPFIND(199) in this cycle, DUPCHK, TEM(3)=2 skip, OPDONE, KODE=0 stop
    isempty(reqs) && return
    t = s.trees
    rows = cutlist_rows(s, view(c.ev_wk3, 1:t.n))
    for _ in reqs                                        # one DBSCUTS call per accomplished request
        append!(c.cutlist_capture, rows)
    end
    return
end

"""
    _atrtlist_capture!(s)

cuts.f:1740 `CALL PRTRLS (3)` → dbsatrtls.f, for an applied (not PRETEND, not MINHARV-canceled) cut, right after the
CUTLIST's PRTRLS(2): each ATRTLIST activity (code 198) due in THIS cycle (prtrls.f OPFIND(1,198), DUPCHK, TEM(3)=2
skip, OPDONE; IATRTLIST=2 ⇒ stop after the first) writes the AFTER-TREATMENT list — every record with PROB>0 after the
thin (dbsatrtls.f `IF (P.LE.0.0) CYCLE`), in the pre-TREDEL layout, TPA=PROB/GROSPC, MortPA=DP=0. Requires ATRTLIDB.
"""
function _atrtlist_capture!(s::StandState)
    c = s.control
    c.dbs_atrtlist || return
    reqs = prtrls_requests!(s, 3, Int(c.cycle) + 1)
    isempty(reqs) && return
    rows = atrtlist_rows(s)
    for _ in reqs
        append!(c.atrtlist_capture, rows)
    end
    isempty(rows) && push!(c.atrtlist_capture, nothing)     # every tree was removed: dbsatrtls.f:58 still creates the table
    return
end
