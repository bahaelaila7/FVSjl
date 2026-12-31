# =============================================================================
# standstats.jl — per-acre expansion (NOTRE) and stand summary statistics
#
# Ported from: base/notre.f (expansion) + base/stats.f / sumout (summary columns).
#
# NOTRE turns each record's tally (PROB) into trees-per-acre using the sampling
# design (variable-radius BAF plots vs fixed plots). The stand statistics
# (TPA, basal area, QMD, ...) are then simple weighted reductions over the trees —
# pure loops, autovectorizable, no allocation.
# =============================================================================

const BA_PER_TREE = 0.005454154f0     # ft² of basal area per inch² of DBH

"""
    finalize_plot_counts!(state)

initre.f:323-357: the final IPTINV / NONSTK and GROSPC with their FVS38 / FVS09 / FVS35. PROCESS runs it after FVS08 and before the default HABTYP
(FVS14, initre.f:384-387); `finalize_design!` again for a deck that ended without PROCESS (nothing changes the second time).
"""
function finalize_plot_counts!(s::StandState)
    p = s.plot; c = s.control
    # initre.f:329-333: IPTINV/NONSTK not given (grinit −9999) ⇒ the counted plots IPTKNT / non-stockable NSTKNT.
    iptknt = c.lstknt
    c.iptinv_set || (p.points_inv = iptknt)
    c.nonstk_set || (p.nonstockable = c.nstknt)
    p.points_inv <= 0 && (p.points_inv = Int32(1))
    p.points_inv > MAXPLT && (p.points_inv = iptknt)
    # initre.f:330-331: more than one plot specified but MORE plots in the tree data ⇒ ERRGRO(.FALSE.,38) — the run stops
    # (MEASURED FVSsn_up: DESIGN IPTINV 2, 11 plots read ⇒ FVS_Error = [FVS38]; the FVS09 that follows is lost).
    # BC and ON have no such check (canada/bc/initre.f:335, metric/vbase/initre.f:318: FVS09 only; MEASURED FVSbc_up).
    (!c.fatal && !_metric_variant(s.variant) && p.points_inv > 1 && p.points_inv < iptknt) && errgro_fatal!(s, 38)
    # initre.f:333-334: counts that disagree with the design (and projectable trees present, .NOT.LNOTRE) ⇒ FVS09
    # warning, once per stand.
    if s.trees.n >= 1 && !c.lorgprep && !c.ev_x.notrees && (p.points_inv != iptknt || p.nonstockable != c.nstknt) &&
       !any(m -> startswith(m, "FVS09"), c.error_msgs)
        errgro!(s, 9; irec1 = iptknt, irecrd = c.nstknt)
    end
    # initre.f:350-357 (canada/bc :349-356): GROSPC unless given, ahead of the default HABTYP's FVS14
    if p.gross_space < 0f0                             # default (set to -1 at stand start)
        pinv = Float32(p.points_inv); g = (pinv - Float32(p.nonstockable)) / pinv
        g > 1f0 && (g = 1f0)
        (pinv - Float32(p.nonstockable)) <= 0f0 && (g = 1f0; errgro!(s, 35))   # :353-356
        p.gross_space = g
    end
    return nothing
end

"""
    finalize_design!(state)

INITRE end-of-keywords finalization (initre.f:360-414). The crucial, easy-to-miss
step: FVS overwrites the variable named `PI` with the plot count `IPTINV` — that is
the divisor NOTRE actually uses (NOT π). Also finalizes the stockable proportion
GROSPC into the reciprocal multiplier NOTRE applies.
"""
function finalize_design!(s::StandState)
    p = s.plot; c = s.control
    finalize_plot_counts!(s)
    p.pi = Float32(p.points_inv)                      # PI := IPTINV (NOTRE divisor!)
    p.sample_weight < 0f0 && (p.sample_weight = Float32(p.points_inv))
    # vbase/initre.f:342 DBSCASE(2): a case row already INSERTed gets the final StandID/SamplingWt/Groups — US builds only
    # (the BC/ON INITRE has no such call), and not after a fatal ERRGRO above (FVS38: the run has stopped).
    (!_metric_variant(s.variant) && !c.fatal && c.case_snap !== nothing) && (c.case_snap = merge(c.case_snap, (updated = true,)))
    p.gross_space = 1f0 / p.gross_space               # → reciprocal multiplier
    return s
end

"FINT/FINTM, the factor notre.f:122-124 puts on the inventory-dead records (1 when FINTM is not set)."
dead_fintr(s::StandState)::Float32 = s.control.growth_fintm > 0f0 ? s.control.growth_fint / s.control.growth_fintm : 1f0

"""
    dead_prob(s, j, nlive)

PROB of inventory-dead record `j` (stored after the `nlive` live ones) as notre.f:119-124 leaves it: the plot factors
themselves are scaled by FINT/FINTM. `t.tpa` holds PROB/(FINT/FINTM), the density cratet.f gives the snags; multiplying
that back does not always return the same REAL*4 (MEASURED BM 1127619588290487, GROWTH FINT 6: MortPA 13.409732 vs 13.409731).
"""
@inline function dead_prob(s::StandState, j::Integer, nlive::Integer)::Float32
    v = s.calib.notre_dead_prob
    return length(v) == Int(s.trees.ndead) ? v[j - nlive] : s.trees.tpa[j] * dead_fintr(s)
end

"""
    notre!(state)

Compute trees-per-acre (`trees.tpa`) for every live record from the sampling
design. Mirrors notre.f: variable-plot trees (DBH ≥ BRK) scale by BAF/DBH²,
fixed-plot trees (DBH < BRK) by FPA, all times the stockable proportion GROSPC.
"""
function notre!(s::StandState)
    p, t = s.plot, s.trees
    fintr = dead_fintr(s); s.calib.notre_dead_prob = zeros(Float32, Int(t.ndead))
    fp  = p.fixed_plot_inv / p.pi
    p.total_fixed_plot > 0f0 && (fp = 1f0 / p.total_fixed_plot)
    vp  = p.baf * 183.3465f0 / p.pi
    fp2 = 0f0
    if p.baf <= 0f0
        vp = 0f0; fp2 = -p.baf / p.pi
    end
    brk = p.min_dbh_var_plot; mark = rpt_on(s) ? position(_mrep(s).out) : 0
    big = Int[]
    # expand live records and the dead partition (n+1:n+ndead) alike — dead trees
    # carry their expanded TPA into the backdated calibration BA.
    @inbounds for i in Iterators.flatten((1:t.n, t.n+Int(t.ndead):-1:t.n+1))      # DO 40 I=IREC2,MAXTRE: the last dead record read first
        i == t.n + t.ndead && t.ndead > 0 && (vp *= fintr; fp *= fintr; fp2 *= fintr)   # notre.f:122-124: the dead pass
        pr = t.tpa[i]; d = t.dbh[i]
        pr <= 0f0 && (pr = 1f0)
        pr = d < brk ? pr * fp : pr * vp / (d * d) + pr * fp2
        pr <= 0f0 && (pr = 9.0f-25)
        t.tpa[i] = pr * p.gross_space
        i > t.n && (s.calib.notre_dead_prob[i - t.n] = t.tpa[i]; fintr != 1f0 && (t.tpa[i] /= fintr))   # tpa = PROB/(FINT/FINTM)
        pr > 1000f0 && push!(big, i)                      # notre.f:75-80 (P before GROSPC)
    end
    # The warning of a record stands before the record's RDPRIN trace (notre.f:75-87).
    warn(i) = if i in big
        errgro!(s, 40)
        rpt(s, "(/,'********   FVS40 WARNING:  TREE_ID=',I6,' TREE INDEX=',I4,' SPECIES=',I3,' DIAMETER=',F5.1,' TPA=',F8.2)",
            t.tree_id[i], i <= t.n ? i : variant_maxtre(s.variant) + 1 - (i - t.n), t.species[i], t.dbh[i],
            i <= t.n ? t.tpa[i] : s.calib.notre_dead_prob[i - t.n])
    end
    (dbg_any(s) && _tr_rdprin(warn, s)) || foreach(warn, big)
    if rpt_on(s)                                          # NOTRE's warnings follow OPLIST in FVS (fvs.f:166-170): mr_schedule! prints them
        o = _mrep(s).out; seekstart(o); b = read(o); truncate(o, mark); seekend(o); _mrep(s).e[:notre] = b[mark+1:end]
    end
    # base species-sort key = original record index (FVS chain order pre-tripling);
    # tripling derives child keys so the per-tree RNG draw order matches the oracle.
    @inbounds for i in 1:(t.n + t.ndead)
        t.sort_key[i] = Float64(i)
    end
    return s
end

"""
    stand_tpa(state)   -> total trees per acre        (TPROB)
    stand_ba(state)    -> basal area ft²/acre         (BA)
    stand_qmd(state)   -> quadratic mean diameter, in (RMSQD)

Weighted reductions over the live trees. Pure (no mutation).
"""
function stand_tpa(s::StandState)
    t = s.trees; tot = 0f0
    @inbounds for i in 1:t.n; tot += t.tpa[i]; end
    return tot
end

# dense.f (identical in every variant build): inside DO 50 ISPC / DO 10 I3 / I=IND1(I3):
#   DP=D*P; WK5(I)=D*DP; TSUMD2=TSUMD2+WK5(I); BATREE=0.005454154*WK5(I); BAT=BAT+BATREE; TPROB=TPROB+P
# BA=BAT, RMSQD=SQRT(TSUMD2/TPROB). Both the D*(D*P) association and the IND1 accumulation order are part of
# the REAL*4 result (BM 30193202010497 cyc1 BA 4261C4DB live vs 4261C4DC for record-order p·K·d²).
# DENSE walk order for BA/RMSQD: FVS IND1. jl's IND1 reconstruction (`_ind1_order`, sort-key lineage) is
# live-measured faithful for BM; on CS kwcov cs_serlcorr it is NOT (IND1 order flips a 2030 BdFt cell vs live while
# the D*(D*P) association alone is inert) ⇒ the CS lineage keys diverge from FVS's LNKCHN chain there (open lead).
# Until that lineage is fixed per variant, only BM walks IND1 here; others keep record order. The D*(D*P)
# association is likewise BM-only: applied to SN it moved test_growth COR 1 ULP off Oracle A and one SN
# test_allspecies cell off live (19765 vs 19766) — SN dense.f is a different source revision (open lead).
# EM compiles the identical dense.f (FVSem_buildDir/dense.f == ie/bm modulo CRLF) and its IND1 lineage is live-exact (the
# birth-cycle REGENT ZRAND draw order walks the same IND1 and matches FVSem_g16 record for record), so EM walks IND1 too.
# dense.f:179-188 walks DO 10 I3=ISCT(ISPC,1..2) / I=IND1(I3) — species-major IND1 — with WK5=D*(D*P) (DP=D*P first);
# TSUMD2/TPROB are REAL*4 sums in that order. Live-measured BM/EM, IE (FVSie_g16 3285544010690 2012 QMD live
# 7.00555182, record order 7.00555038 — dense.f is byte-identical in the IE build), AK (ak/dense.f identical; akt01 +
# the FIA 12-stand sample), SN (FVSsn_g16 157577477010854 1977 QMD live 6.26626635, record order 6.26626682) and ON
# (canada/on links base/dense.f: FVSon_g16 DENSE dump RMSQD ont_all cyc1 411F20D4 / ont_lite 41266DCA, BA ont_sm cyc0
# 441BF990 only with both; record order or p·d² is 1-4 ULP off ⇒ ont01 SB HtG). dense.f is the same source in every build,
# so every variant walks IND1 with WK5=D*(D*P). ONE predicate for the mechanism (stand_ba / stand_qmd / _dense_order).
_dense_ind1(::AbstractVariant) = true
_dense_order(s::StandState) = _dense_ind1(s.variant) ? _ind1_order(s) : (1:s.trees.n)

"`stand_ba(state)`: basal area, square feet per acre."
function stand_ba(s::StandState)
    t = s.trees; ba = 0f0
    if _dense_ind1(s.variant)
        # dense.f:179-190 — species-major IND1 order, DP=D·P; WK5=D·DP; BATREE=0.005454154·WK5; BAT=BAT+BATREE
        # (live-measured on BM, IE and EM — FVSem_g16 196378260020004 cyc1 BAL/DDS; see the _dense_order note). AK: the
        # BA feeds the cwcalc (BAREA+1)^cba crown width — record-order BA put FVS_TreeList CrWidth 1 ULP off on 147/286
        # records (FIA 720755825290487 2039).
        @inbounds for i in _ind1_order(s)
            d = t.dbh[i]; ba += BA_PER_TREE * (d * (d * t.tpa[i]))
        end
        return ba
    end
    @inbounds for i in 1:t.n; ba += t.tpa[i] * BA_PER_TREE * t.dbh[i]^2; end
    return ba
end

"TPROB (dense.f:182): PROB summed species by species over IND1."
function stand_tprob(s::StandState)
    tprob = 0f0
    @inbounds for i in _dense_order(s); tprob += s.trees.tpa[i]; end
    return tprob
end

"`stand_qmd(state)`: quadratic mean diameter, inches."
function stand_qmd(s::StandState)
    t = s.trees; sd2 = 0f0; tpa = 0f0
    @inbounds for i in _dense_order(s)
        d = t.dbh[i]; p = t.tpa[i]
        sd2 += _dense_ind1(s.variant) ? d * (d * p) : p * d^2
        tpa += p
    end
    return tpa > 0f0 ? sqrt(sd2 / tpa) : 0f0
end

"""
    stand_sdimax(s) -> Float32

BA-weighted stand maximum SDI (`SDICAL`, base/sdical.f, pre-CLMAXDEN). General across variants —
the per-species SDImax (`plot.sp_sdi_def`) is variant coefficient data; the averaging is the same
base algorithm. Used by the mortality SDImax cap and the structure-stage PCTSMX demotion (BTSDIX).
"""
# SDICAL(0,XMAX) (sdical.f, byte-identical in every variant build): TREEBA=0.0054542*DBH*DBH*PROB (left-assoc,
# REAL*4) accumulated in IND1 order (SPESRT species groups) into per-species BAXSP and TOTBA; then
# XMAX = Σ_sp SDIDEF(sp)·BAXSP(sp) over species 1..MAXSP, / TOTBA. The per-species-then-species-sum structure
# rounds differently from a per-tree Σ SDIDEF·TREEBA — measured on BM 448369010497 cycle 2: CONST=SDIMAX/K
# live 464FA6A5 vs the per-tree form 464FA6A8.
function stand_sdimax(s::StandState)
    t = s.trees; p = s.plot
    # sdical.f:203-209: with a USER BAMAX in force (LBAMAX) SDICAL keeps BAMAX and returns XMAX = BAMAX/(0.5454154·TEM),
    # TEM = PMSDIU (/100 when > 1) — the species-weighted average below (sdical.f:166-172) is overridden, whatever the
    # per-species SDIDEF (an SDIMAX keyword then only reaches the point XMAXPT and CROWN's species RELSDI). MEASURED
    # FVSsn_up s3_density (BAMAX 250 + SDIMAX HI 500): live ignores the HI SDIMAX in MORTS; jl's weighted XMAX did not ⇒
    # 2005 TPA 484 vs 486.
    if s.control.lbamax
        pm = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
        tem = pm > 1f0 ? pm / 100f0 : pm
        return s.control.ba_max / (0.5454154f0 * tem)
    end
    t.n == 0 && return 1f0
    baxsp = s.scratch.sdi_baxsp; fill!(baxsp, 0f0); totba = 0f0
    @inbounds for i in _ind1_order(s)
        tb = 0.0054542f0 * t.dbh[i] * t.dbh[i] * t.tpa[i]
        baxsp[t.species[i]] += tb
        totba += tb
    end
    totba <= 0f0 && return 1f0
    xmax = 0f0
    @inbounds for sp in eachindex(baxsp)
        xmax += p.sp_sdi_def[sp] * baxsp[sp]
    end
    return xmax / totba
end

"""
    stand_top_height(state)

Average height of the largest-diameter 40 trees/acre (AVHT40, the summary "top
height"). Trees are taken in descending-DBH order; the last one is prorated to
hit exactly 40 TPA. (Uses a sort — fine for once-per-cycle stats, not the hotpath.)
"""
# Variants whose AVHT40/DENSE walk FVS's own IND lifecycle: CRATET's IND at cycle 0 ({v}/cratet.f RDPSRT(.FALSE.) on
# IND1 / RDPSRT(.TRUE.) with dead records), then gradd.f:186's fresh RDPSRT(DBH,.TRUE.). The cratet.f sort blocks are
# byte-identical in bm/ci/ut/tt (bm 159-166/270, ci 226-233/337, ut 214-221/325, tt 207-214/318) and ca/so
# (139-142/246), ws (215-218/322); their gradd.f:186 is the same fresh RDPSRT(DBH,IND,.TRUE.). The block is in
# EVERY variant's cratet.f (cr 139-146/250, kt 144-151/259, ie 182-189/293, em 146-153/257, ec 195-202/306,
# nc/wc 136-143/247, ak 150-157/267, bc 124-131, oc 463-470, op 452-459, sn 150-157, ls 135-142), so it is the
# base-code lifecycle, not a per-variant choice.
_fvs_ind_lifecycle(v) = true

"`stand_top_height(state)`: average height of the 40 thickest trees per acre, feet."
function stand_top_height(s::StandState; cratet_ind::Bool = false, legacy_double::Bool = false)
    t = s.trees
    t.n == 0 && return 0f0
    # BM follows FVS's IND lifecycle exactly (dense.f:285-297 / avht40.f walk the CURRENT IND, no own sort):
    # CRATET's IND at cycle 0 (bm_cratet_ind!), a fresh RDPSRT(DBH,.TRUE.) everywhere else (gradd.f:186,
    # cuts.f:302/1840, esnutr.f:129/325). The empirical double sort below stays for the other variants.
    # CI too: ci/cratet.f:230-233/:337 and ci/gradd.f:186 are the same pair of sorts (FIA 753188889290487 cycle-1
    # ATAVH live 71.15 = the IND1-seeded walk; the double sort gave 70.95 ⇒ every CIVAR RELHT/PCTRED off).
    if _fvs_ind_lifecycle(s.variant) && !legacy_double
        idx = view(s.scratch.stat_idx, 1:t.n)
        cratet_ind ? bm_cratet_ind!(s, idx) : _rdpsrt!(view(t.dbh, 1:t.n), idx)
        # metric/so/avht40.f (ON) and metric/base/dense.f (BC, ON): TARG = 100.0/HAtoACR ("METRIC VERSION =
        # 40.47/AC" — the 100 largest trees per ha), not the imperial 40/ac.
        targ = (s.variant isa Ontario || s.variant isa BritishColumbia) ? 100f0 / 2.471f0 : 40f0
        avh = 0f0; ssumn = 0f0
        for k in 1:t.n
            ii = Int(idx[k]); p = t.tpa[ii]
            ssumn + p > targ && (p = targ - ssumn)
            ssumn += p; avh += t.height[ii] * p
            ssumn >= targ && break
        end
        return ssumn > 0f0 ? avh / ssumn : 0f0
    end
    # avht40.f sorts IND with FVS's RDPSRT (Scowen quickersort, descending DBH) — NOT a stable sort. The
    # tie-break among equal-DBH trees decides WHICH tree lands at the 40-TPA boundary (and so its height
    # enters AVH), so a stable `sortperm!` (ascending-index ties) diverges from live on tie-heavy stands.
    # (The DG `point_basal_area!` also sorts by DBH but its BAL is an order-independent sum ⇒ tie order is
    # inert there; only AVH exposes it.) Use the ported `_rdpsrt!` to match FVS's IND tie-break exactly.
    idx = view(s.scratch.stat_idx, 1:t.n)
    dbhv = view(t.dbh, 1:t.n)
    # FVS cratet.f computes the AVHT40 top-height IND by a DOUBLE sort: IND1 = a fresh RDPSRT(.TRUE.), then
    # RDPSRT(.FALSE.) re-sorts that pre-ordered IND. RDPSRT is unstable, so the `.FALSE.` pass SWAPS equal-DBH
    # ties (the later-read record lands at the 40-tpa boundary), which a single sort does NOT — this is the
    # cycle-0 top-height divergence on tie-heavy stands (equal-DBH, different-height trees at the boundary).
    # NOTE (dig-session #2): the per-cycle FVS path is gradd.f:186 CALL RDPSRT(...,.TRUE.) → dense.f (single
    # sort), while cratet.f cycle-0 empirically double-sorts (dig-session #1). An empirical single-vs-double
    # sweep over 4 tie-heavy stands REFUTED a global per-cycle-single fix: single fixes stand 232271267010854
    # (2003) but REGRESSES the two dig-session #1 stands (1737985937290487 2024/2034, 163925866010854 1976);
    # a 3rd (202594547010854) is sort-INDEPENDENT (genuine small-tree height ULP). The correct tie-break is
    # stand-dependent because RDPSRT is an unstable quicksort on tied DBHs — no global sort choice is bit-exact.
    # Double matches the most stands (2/4 fully), so it stays. Residual TopHt swings on tie-heavy dense stands
    # are the cornered AVHT40 top-height tie-break ULP primitive (density BA/SDI/CCF preserved; converges).
    _rdpsrt!(dbhv, idx)                 # LSEQ=.TRUE. → IND1
    _rdpsrt!(dbhv, idx; lseq = false)   # LSEQ=.FALSE. → re-sort preserving IND1 (swaps ties, matches FVS)
    avh = 0f0; ssumn = 0f0
    for k in 1:t.n
        ii = Int(idx[k])
        p = t.tpa[ii]
        ssumn + p > 40f0 && (p = 40f0 - ssumn)
        ssumn += p
        avh += t.height[ii] * p
        ssumn >= 40f0 && break
    end
    return ssumn > 0f0 ? avh / ssumn : 0f0
end

"""
    point_basal_area!(state)

Fill `density.point_ba[ip]` (PTBAA, per-point basal area) AND `density.point_bal[i]`
(PTBALT, the BA in trees LARGER than tree i on the same point). For each subplot,
trees are taken in descending-DBH order and BA accumulates; PTBALT[i] is the sum
before tree i. The diameter-growth competition term uses PTBALT (= pbal). Per-tree
BA = tpa·0.005454154·DBH²·PI/GROSPC. (Sorts per point — once-per-cycle, not hotpath.)
"""
function point_basal_area!(s::StandState; cratet_ind::Bool = false, ind::Union{Nothing,AbstractVector{Int32}} = nothing)
    p, t = s.plot, s.trees
    pb = s.density.point_ba; pbal = s.density.point_bal
    scale = p.pi / p.gross_space
    npts = 0
    @inbounds for i in 1:t.n
        npts = max(npts, Int(t.plot_id[i]))
        pbal[i] = 0f0
    end
    # vbase/ptbal.f: ITRN≤0 ⇒ PTBAA=0 (whole array); else only PTBAA(1..NP) is rewritten, NP = the largest ITRE among
    # the current records — a point above NP KEEPS the PTBAA of the last DENSE that reached it. REGENT(LESTB) reads it
    # for a seedling booked onto such a point (ci/regent.f:619-641). MEASURED FVSci_up forest 117 THINBTA 2000:
    # the 2010 ESTAB regen on point 10 (emptied by the thin, NP<10) reads PTBAA(10)=140.78, not 0.
    t.n <= 0 ? fill!(pb, 0f0) : fill!(view(pb, 1:min(npts, length(pb))), 0f0)
    # ptbal.f SELECT CASE (VARACD): the eastern TWIGS variants CS/LS/NE/ON leave PTBALT = PTBAA = 0 and return
    # (live FVSon_g16 FVS_TreeList_East_Metric PtBAL is 0 on every record).
    (s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Northeast ||
     s.variant isa Ontario) && return s
    # FVS ptbal.f accumulates PTBALT per point in IND order = RDPSRT(ITRN,DBH,IND,.TRUE.) — Scowen's UNSTABLE
    # Quickersort DBH-descending, NOT a stable sort. Use the ported `_rdpsrt!` so equal-DBH tie-break matches
    # FVS's IND (a stable sortperm! diverges on tie-heavy points; inert for IE which uses PCT not PTBALT, but
    # PTBALT-consuming variants — SN calibration, PN/WC/AK/OP — need the RDPSRT order).
    order = view(s.scratch.stat_idx, 1:t.n)
    # ptbal.f walks the CURRENT IND: at the inventory that is CRATET's (cratet.f:151-153 IND1-seeded RDPSRT(.FALSE.),
    # or :257's identity re-sort with dead records — bm_cratet_ind!), the IND the first cycle's DGDRIV PTBALT and the
    # cycle-0 TreeList PtBAL come from; afterwards gradd.f:186's fresh RDPSRT(.TRUE.).
    ind !== nothing ? (order .= ind) :
    cratet_ind ? bm_cratet_ind!(s, order) : _rdpsrt!(view(t.dbh, 1:t.n), order)      # IND: DBH descending, FVS tie-break
    # ptbal.f:148 (one file in every build): XBALT = XBALT + WK5·.005454154·PI/GROSPC with dense.f's WK5 = D·(D·P), in that
    # REAL*4 order — the PBAL feeding the DGF/MORTS terms. (MEASURED AK, and FVSsn_g16 157577477010854 1982: PBAL 1 ULP
    # off on 263 of 315 records with the P·(0.005454154·D²)·PI/GROSPC form.)
    pi_f = p.pi; gross = p.gross_space
    @inbounds for i in order
        ip = Int(t.plot_id[i])
        pbal[i] = pb[ip]                                # BA already accumulated = larger trees
        d = t.dbh[i]
        pb[ip] += d * (d * t.tpa[i]) * 0.005454154f0 * pi_f / gross
    end
    return s
end

"""
    point_density!(state)

Fill `density.point_ccf[ip]` (PCCF) and `density.point_tpa[ip]` (PTPA) — the per-point crown
competition factor and trees-per-acre (dense.f:210-211). Each tree contributes its open-grown crown
area (the same CCFT as `stand_ccf`) and TPA to its OWN subplot, scaled by PI/GROSPC (`p.pi/p.gross_space`,
the same scale `point_basal_area!` uses) so the point value is the gross per-acre density on that point.
Consumed by the multi-point regen crown ratio (regent.f:178 `CR=0.89722−0.0000461·PCCF`) and the
TCONDMLT point weights (cuts.f:1074 `+PBAWT·PTBAA+PCCFWT·PCCF+PTPAWT·PTPA`). (Once per cycle, not hotpath.)
"""
function point_density!(s::StandState)
    p, t = s.plot, s.trees
    pccf = s.density.point_ccf; ptpa = s.density.point_tpa
    fill!(pccf, 0f0); fill!(ptpa, 0f0)
    pi_f = p.pi; gross = p.gross_space
    kt = s.variant isa Kootenai
    ie = s.variant isa InlandEmpire
    # dense.f accumulates PCCF/PTPA inside DO 50 ISPC / DO 10 I3 / I=IND1(I3) — IND1 (SPESRT) order, not record
    # order; the Float32 sums round differently (BM 30193202010497 cyc1 PCCF 427D72D4 live vs 427D72D3 record-order).
    @inbounds for i in _ind1_order(s)
        ip = Int(t.plot_id[i])
        (1 <= ip <= length(pccf)) || continue
        local ccft
        if kt
            # KT PCCF uses the same per-tree ccfcal polynomial as RELDEN (kt/ccfcal.f), not crown-width area.
            ccft = kt_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]
        elseif ie
            ccft = ie_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # ie/ccfcal.f MODE=1
        elseif s.variant isa EasternMontana
            ccft = em_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # em/ccfcal.f MODE=1 (for PCCF in dgf! DGPCC term)
        elseif s.variant isa Teton
            ccft = tt_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # tt/ccfcal.f MODE=1
        elseif s.variant isa Utah
            ccft = ut_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # ut/ccfcal.f MODE=1 (PCCF for dgf! DGPTCC)
        elseif s.variant isa BlueMountains
            ccft = bm_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # bm/ccfcal.f MODE=1 (PCCF for dgf! DGPCCF)
        elseif s.variant isa CentralIdaho
            ccft = ci_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # ci/ccfcal.f MODE=1 (PCCF for dgf! DGPCCF)
        elseif s.variant isa Klamath
            ccft = nc_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # nc/ccfcal.f MODE=1 (PCCF for dgf! DGPCCF)
        elseif s.variant isa WestCascades
            ccft = wc_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # wc/ccfcal.f MODE=1 (PCCF, RELDEN)
        elseif s.variant isa PacificNorthwest
            ccft = pn_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # pn/ccfcal.f MODE=1
        elseif s.variant isa Olympic
            ccft = pn_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # op/ccfcal.f MODE=1 (byte-identical to pn) — PCCF for dgf! DGPCCF term (SP/PP)
        elseif s.variant isa EastCascades
            ccft = ec_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # ec/ccfcal.f MODE=1 (per-species)
        elseif s.variant isa SoutheastAlaska
            ccft = ak_tree_ccf(Int(t.species[i]), t.dbh[i]) * t.tpa[i]   # ak/ccfcal.f MODE=1
        elseif s.variant isa OregonCoast
            ccft = oc_tree_ccf(Int(t.species[i]), t.dbh[i], t.height[i]) * t.tpa[i]  # oc/ccfcal.f MODE=1 (R5CRWD)
        elseif s.variant isa CentralCalifornia
            ccft = ca_tree_ccf(Int(t.species[i]), t.dbh[i], t.height[i]) * t.tpa[i]  # ca/ccfcal.f MODE=1 (R5CRWD = OC's)
        elseif s.variant isa SouthCentralOregon
            ccft = so_tree_ccf(Int(t.species[i]), t.dbh[i], t.height[i]; ifor = Int(s.plot.forest_idx)) * t.tpa[i]  # so/ccfcal.f MODE=1 — was the generic
                                                                                       # national crown-width path ⇒ PCCF ~100× low (DUBSCR TPCCF 1.4 vs live 153)
        elseif s.variant isa WestSierra
            ccft = ws_ccft(Int(t.species[i]), t.dbh[i], t.height[i], t.tpa[i])  # ws/ccfcal.f MODE=1 (same gap as SO)
        elseif s.variant isa CentralRockies
            ccft = cr_tree_ccf(Int(t.species[i]), t.dbh[i], Int(p.model_type)) * t.tpa[i]   # cr/ccfcal.f CCFT·P
        elseif s.variant isa Ontario
            # canada/on/ccfcal.f (the LS-form CCFCAL over ON's open-grown cwcalc IWHO=1 crown width), as stand_ccf does. The generic
            # national crown-width path below fed ON's raw code2 ("PW") to the US-coded library ⇒ PCCF ~900x low: MEASURED
            # FVSon_tiered DEBUG kwcov_on estab cycle 2 DENSE RELDEN 240.9 / jl point CCF 0.27 ⇒ every planted crown ICR 1-2 high.
            ccft = on_tree_ccf(Int(t.species[i]), t.dbh[i], p.latitude, p.longitude, p.elevation) * t.tpa[i]
        elseif s.variant isa BritishColumbia
            # canada/bc/ccfcal.f (CCFT already ×P). Was the generic national crown-width path ⇒ PCCF ~400× low
            # (MEASURED FVSbc_instr YSM029-250 plant_cyc REGENT(LESTB) PCCF 45.56 live / 0.12 jl).
            ccft = bc_tree_ccf(Int(t.species[i]), t.dbh[i], t.tpa[i])
        else
            cw  = crown_width(s.coef, s.species.code2[_cwcalc_species(s, t.species[i])], t.dbh[i], t.height[i], 90, 1,
                              p.latitude, p.longitude, p.elevation)
            ccft = t.dbh[i] > 0.1f0 ? 0.001803f0 * fpow(cw, 2f0) * t.tpa[i] : 0.001f0 * t.tpa[i]   # ls/ccfcal.f:59 0.001803*TEMCW**2. — TEMCW**2. = powf
        end
        # dense.f:210-211 accumulates each term as `CCFT*PI/GROSPC` — i.e. (ccft·pi)/gross evaluated
        # left-to-right, NOT ccft·(pi/gross) with a precomputed reciprocal-scale. The two differ by ~1
        # Float32 ULP per term; on the dense estab_pccf points that sub-ULP tips a regen-crown INT(CR·100+0.5)
        # boundary. Match FVS's exact op order to deconfound (doctrine #8).
        pccf[ip] += ccft * pi_f / gross
        ptpa[ip] += t.tpa[i] * pi_f / gross
    end
    return s
end

"""
    stand_pct!(state)

Fill `trees.crown_ratio[i]` with PCT, the stand basal-area percentile (PCTILE,
pctile.f via dense.f): trees in descending-DBH order, `PCT[i] = (BA of tree i and
all smaller) / total · 100`. So `1 − PCT/100` is the fraction of stand BA in larger
trees, which the diameter-growth competition term uses. (Despite the field name,
this is FVS's PCT array, not the crown ratio — the crown ratio is `crown_pct`/ICR.)
"""
function stand_pct!(s::StandState; cratet_ind::Bool = false)
    t = s.trees; n = t.n
    n == 0 && return s
    if cratet_ind                                        # BM first grow cycle: CRATET's IND (see bm_cratet_ind!)
        idx = view(s.scratch.stat_idx, 1:n)
        bm_cratet_ind!(s, idx)
        _pctile!(t.crown_ratio, t, idx, n)
        return s
    end
    # PCT is built over FVS's IND = the per-cycle DBH-descending order from gradd.f:186
    # `CALL RDPSRT(ITRN,DBH,IND,.TRUE.)` feeding dense.f/PCTILE. RDPSRT is Scowen's UNSTABLE
    # Quickersort, so equal-DBH ties resolve by the partition order, NOT ascending index. A stable
    # `sortperm!` diverges from FVS on tie-heavy stands: e.g. a dense all-0.1"-seedling regen plot
    # (5 records, one dominant-TPA loblolly) gets its dominant assigned a LOW percentile (own BA
    # fraction) instead of ~100, which inverts VARMRT's self-thinning kill (kills the dominant),
    # collapses the survivor QMD, and makes the morts QMD-convergence loop LIMIT-CYCLE instead of
    # converging — a 2–3× first-cycle mortality error. Use `_rdpsrt!` (single .TRUE. sort) to match.
    idx = view(s.scratch.stat_idx, 1:n)
    _rdpsrt!(view(t.dbh, 1:n), idx)                     # IND: DBH descending, FVS tie-break
    _pctile!(t.crown_ratio, t, idx, n)
    return s
end

# PCTILE (pctile.f) over DENSE's WK5 (dense.f:186-187: DP=D*P; WK5=D*DP), in FVS's exact single-precision
# order — identical in all 24 variant builds. Cumulative from the smallest (IND bottom) up; TOT = the top
# record's cumulative; every other record is divided by PCTIN1 = TOT/100. (NOT ×100/TOT); the top record is set
# to exactly 100. jl's former (D*D)*P and cum/TOT*100 each differed by 1 ULP on a share of records (measured vs
# FVSsn treeszcp_cap cycle 1: 8/27 PCT, 2 EFFTR), which VARMRT's geometric kill amplifies.
function _pctile!(pct::AbstractVector{Float32}, t, idx, n::Int)
    n == 1 && (pct[Int(idx[1])] = 100f0; return pct)   # pctile.f: PERCNT(1)=100, IF(N.LE.1) RETURN
    cum = 0f0
    @inbounds for k in n:-1:1
        ii = Int(idx[k])
        cum += t.dbh[ii] * (t.dbh[ii] * t.tpa[ii])      # WK5 = D*(D*P)
        pct[ii] = cum
    end
    i1 = Int(idx[1])
    tot = pct[i1]
    pct[i1] = tot / 100f0
    tot <= 0f0 && return pct                             # pctile.f: IF(TOT.LE.0.0) RETURN
    pctin1 = pct[i1]
    @inbounds for k in 2:n
        ii = Int(idx[k]); pct[ii] = pct[ii] / pctin1
    end
    pct[i1] = 100f0
    return pct
end

# dense.f:166-223 (the SAME source in every variant build — md5-identical in TT/UT/CI/CR/NC/SO/PN/WC/EC/CA/WS/AK/KT/BC/
# SN/NE/CS/OC/OP/IE/EM; BM/LS/ON differ elsewhere but keep this loop): DO 50 ISPC=1,MAXSP / DO 10 I3=ISCT(ISPC,1..2) /
# I=IND1(I3): RELDSP(ISPC)=RELDSP(ISPC)+CCFT, then RELDT=RELDT+RELDSP(ISPC) once per species. The per-species subtotal
# and IND1 order are part of the REAL*4 RELDEN. This was ported for IE/EM/BM/CI only; every other variant summed the
# records flat in storage order (MEASURED FVStt_g16 2750433010690 1998 RELDEN 433DB31A live vs 433DB312 flat ⇒ CONSPP
# 1 ULP ⇒ the cycle-1 LP DG/HTG ULPs that cascade through the TT tree list). ONE accumulation for all variants;
# `_tree_ccfp` is each variant's ccfcal.f MODE=1 CCFT (already ×P).
@inline function _tree_ccfp(s::StandState, i::Int)
    t = s.trees; p = s.plot; v = s.variant
    sp = Int(t.species[i]); d = t.dbh[i]; tpa = t.tpa[i]
    v isa Kootenai          && return kt_tree_ccf(sp, d) * tpa
    v isa InlandEmpire      && return ie_tree_ccf(sp, d) * tpa
    v isa Ontario           && return on_tree_ccf(sp, d, p.latitude, p.longitude, p.elevation) * tpa
    v isa BritishColumbia   && return bc_tree_ccf(sp, d, tpa)
    v isa EasternMontana    && return em_tree_ccf(sp, d) * tpa
    v isa Utah              && return ut_tree_ccf(sp, d) * tpa
    v isa BlueMountains     && return bm_tree_ccf(sp, d) * tpa
    v isa Klamath           && return nc_tree_ccf(sp, d) * tpa
    v isa WestCascades      && return wc_tree_ccf(sp, d) * tpa
    v isa PacificNorthwest  && return pn_tree_ccf(sp, d) * tpa
    v isa Olympic           && return pn_tree_ccf(sp, d) * tpa     # op/ccfcal.f DATA == pn/ccfcal.f ("PN $Id$")
    v isa EastCascades      && return ec_tree_ccf(sp, d) * tpa
    v isa CentralIdaho      && return ci_tree_ccf(sp, d) * tpa
    v isa Teton             && return tt_tree_ccf(sp, d) * tpa
    v isa OregonCoast       && return oc_tree_ccf(sp, d, t.height[i]) * tpa      # R5CRWD crown-width area
    v isa CentralCalifornia && return ca_tree_ccf(sp, d, t.height[i]) * tpa      # ca/ccfcal.f == oc's R5CRWD
    v isa SoutheastAlaska   && return ak_tree_ccf(sp, d) * tpa
    v isa SouthCentralOregon && return so_tree_ccf(sp, d, t.height[i]; ifor = Int(p.forest_idx)) * tpa
    v isa WestSierra        && return ws_ccft(sp, d, t.height[i], tpa)
    v isa CentralRockies    && return cr_tree_ccf(sp, d, Int(p.model_type)) * tpa   # cr/ccfcal.f CCFT·P (not via CRWDTH)
    cw = crown_width(s.coef, s.species.code2[_cwcalc_species(s, sp)], d, t.height[i], 90, 1, p.latitude, p.longitude, p.elevation)
    # ccfcal.f:59-63 (SN/NE/CS/LS, byte-identical): CCFT = 0.001803 * TEMCW**2. ; CCFT = CCFT*P. The square is formed
    # FIRST; `0.001803f0*cw*cw` (left-assoc) rounds 0.001803*cw first ⇒ 1-ULP per-tree CCFT ⇒ stand CCF 129.49998 vs
    # live 129.5 (SN 158072208010854 1993: .sum CCF 129 vs 130). ls/ccfcal.f:59 TEMCW**2. = powf (ccfcal.o calls powf),
    # NOT cw*cw: glibc powf(x,2) is not correctly rounded and differs from x*x on ~0.07% of inputs.
    return d > 0.1f0 ? 0.001803f0 * fpow(cw, 2f0) * tpa : 0.001f0 * tpa
end

"""
    stand_ccf(state)

Crown competition factor (RELDEN): Σ over trees of the open-grown crown area
(CCFCAL/ccfcal.f): `0.001803·crownwidth²·tpa` (or `0.001·tpa` for DBH ≤ 0.1).
"""
function stand_ccf(s::StandState)
    t = s.trees; ccf = 0f0; sp_cur = 0; relsp = 0f0
    # KT: the dead partition enters only when the caller bumped t.n to include it (the backdated calibration pass).
    @inbounds for i in _ind1_order(s)
        sp = Int(t.species[i])
        if sp != sp_cur
            sp_cur == 0 || (ccf += relsp)
            sp_cur = sp; relsp = 0f0
        end
        relsp += _tree_ccfp(s, Int(i))
    end
    sp_cur == 0 || (ccf += relsp)
    return ccf
end

"""
    stand_sdi(s)

Reported `.sum` stand density index (SDICLS, sdical.f), following the SDICALC method flag
`zeide_sdi` (LZEIDE, SN default Zeide) — the SAME flag the SDImax mortality uses, so the two
stay consistent. **Zeide:** Σ TPA·(D/10)^1.605 over `D ≥ DBHZEIDE` (sdical.f:326). **Reineke:**
the `SDI = SPROB·A + B·SDSQ` Taylor form over `D ≥ DBHSTAGE` (sdical.f:281-327). Defaults
(Zeide, threshold 0) reproduce the prior behavior.
"""
# The reported stand SDI (.sum SDI = SDIBC before a thin, SDIAC after): SDICLS(0,0.,999.,1,...) (sdical.f ENTRY
# SDICLS; fvs.f:440, grincr.f:241) — identical in every variant build. Both loops walk IND1 (SPESRT) order.
#   pass 1 (DBH>=DBHSTAGE): SDSQ=SDSQ+(DBH**2.0)*PROB; SPROB=SPROB+PROB  → A,B
#   pass 2: SDIC  = SDIC  + (A+B*(DBH**2.0))*PROB          (DBH>=DBHSTAGE)   — PER TREE, not SPROB*A+B*SDSQ
#           SDIC2 = SDIC2 + PROB*(DBH/10.)**1.605           (DBH>=DBHZEIDE)
# disply.f:332-338 reports SDIC2 when LZEIDE else SDIC. DBH**2.0 / **1.605 are gfortran powf. CROWN's SDIAC is the
# same SDIC pass (`stand_sdi_reineke`), whatever LZEIDE.
"`stand_sdi(state)`: stand density index, by the method of the variant."
function stand_sdi(s::StandState)
    t = s.trees
    t.n == 0 && return 0f0
    ord = _ind1_order(s)
    if s.control.zeide_sdi
        thr = s.control.dbh_zeide; sdi2 = 0f0
        @inbounds for i in ord
            d = t.dbh[i]
            d >= thr && (sdi2 += t.tpa[i] * fpow(d / 10f0, 1.605f0))
        end
        return sdi2
    end
    thr = s.control.dbh_stage; sdsq = 0f0; sprob = 0f0
    @inbounds for i in ord
        d = t.dbh[i]; d < thr && continue
        sdsq += fpow(d, 2f0) * t.tpa[i]; sprob += t.tpa[i]
    end
    sprob == 0f0 && return 0f0
    k10 = fpow(10f0, -1.605f0)                     # == gfortran's folded 10.0**(-1.605) (3CCB6B13, verified)
    a = k10 * (1f0 - 1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0)
    b = k10 * (1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0 - 1f0)
    sdic = 0f0
    @inbounds for i in ord
        d = t.dbh[i]
        d >= thr && (sdic += (a + b * fpow(d, 2f0)) * t.tpa[i])
    end
    return sdic
end

"""
    stand_sdi_reineke(s)

SDICLS(0,0.,999.,1,SDIC,…) — the STAGE (Reineke-summation) stand SDI that CROWN reads (SDIAC/SDIBC, grincr.f:241,323;
fvs.f:196). sdical.f:260-283 first sums SDSQ=Σ(DBH**2.0)·PROB and SPROB=ΣPROB over the DBH≥DBHSTAGE records in IND1
order to form the STAGE A/B, then DISCARDS the closed form SPROB·A+B·SDSQ and re-sums SDIC=Σ(A+B·DBH**2.0)·PROB in the
same IND1 order (:293-332). Float32 addition is order-dependent, so both passes walk `_ind1_order` (as `stand_sdi`,
dense.f's BA/PCCF and SDICAL already do) — the index-order closed form sat ~1e-6 relative off live's SDIAC
(TT S248112 2030 SDIAC 318.5158 vs live 318.5154), enough to flip an INT(CRNEW+0.5) crown.
"""
function stand_sdi_reineke(s::StandState)
    t = s.trees
    ord = _ind1_order(s)
    thr = s.control.dbh_stage; sprob = 0f0; sdsq = 0f0
    @inbounds for i in ord
        d = t.dbh[i]; d < thr && continue
        sdsq += fpow(d, 2f0) * t.tpa[i]; sprob += t.tpa[i]   # sdical.f:275 DBH**2.0 — a REAL exponent ⇒ powf, not D·D
    end
    sprob == 0f0 && return 0f0
    # sdical.f:281-282 `(10.0**(-1.605))*…*((SDSQ/SPROB)**(1.605/2.))` — all FVS `**` = gfortran powf, route via
    # the companion (doctrine #8) not Julia's openlibm `^`.
    a = fpow(10f0, -1.605f0) * (1f0 - 1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0)
    b = fpow(10f0, -1.605f0) * (1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0 - 1f0)
    sdic = 0f0
    @inbounds for i in ord
        d = t.dbh[i]
        d >= thr && (sdic += (a + b * fpow(d, 2f0)) * t.tpa[i])   # sdical.f:327 A+B*(DBH(I)**2.0)
    end
    return sdic
end

# =============================================================================
# STATS (base/stats.f, called from fvs.f:317 after the inventory VOLS) — the cruise statistics behind the STATS
# keyword (initre.f opt 36: LSTATS, ALPHA). Per-species totals (GENERAL SPECIES SUMMARY) and, for IPTINV > 1, the
# between-point distribution (mean, std dev, CV, Student-t confidence limits, sampling error) of TPA / BA / total
# cubic / board feet / FIA above-ground biomass / carbon. DBSSTATS (dbsstats.f) serializes them to FVS_Stats_Species
# (TBL 1) and FVS_Stats_Stand (TBL 2) when DATABASE INVSTATS is on. All REAL*4 as written.
# =============================================================================

# TVALUE (base/tvalue.f): Student-t critical value for N degrees of freedom at two-sided probability P (Hill's
# approximation). REAL*4 throughout; ALOG/EXP/COS/SIN/** are the libm single-precision calls.
function stats_tvalue(n::Integer, p::Float32)::Float32
    halfpi = 1.5707963268f0
    (n >= 1 && p > 0f0 && p < 1f0) || return 0f0                           # IERR=1, T=0
    n == 1 && return fcos(p * halfpi) / fsin(p * halfpi)
    n == 2 && return sqrt(2.0f0 / (p * (2.0f0 - p)) - 2.0f0)
    xn = Float32(n)
    a = 1.0f0 / (xn - 0.5f0)
    b = 48.0f0 / (a * a)
    c = ((20700.0f0 * a / b - 98.0f0) * a - 16.0f0) * a + 96.36f0
    d = ((94.5f0 / (b + c) - 3.0f0) / b + 1.0f0) * sqrt(a * halfpi) * xn
    x = d * p
    y = fpow(x, 2.0f0 / xn)
    if y > a + 0.05f0
        q = p * 0.5f0
        qt = sqrt(flog(1.0f0 / (q * q)))
        x = -qt + (((0.802853f0 + qt * 0.010328f0) * qt + 2.515517f0) /
                   (((0.189269f0 + qt * 0.001308f0) * qt + 1.432788f0) * qt + 1f0))
        y = x * x
        n < 5 && (c = c + 0.3f0 * (xn - 4.5f0) * (x + 0.6f0))
        c = (((0.05f0 * d * x - 5.0f0) * x - 7.0f0) * x - 2.0f0) * x + b + c
        y = (((((0.4f0 * y + 6.3f0) * y + 36.0f0) * y + 94.5f0) / c - y - 3.0f0) / b + 1.0f0) * x
        y = a * y * y
        y = y > 0.002f0 ? fexp(y) - 1.0f0 : 0.5f0 * y * y + y
    else
        y = ((1.0f0 / (((xn + 6.0f0) / (xn * y) - 0.089f0 * d - 0.822f0) * (xn + 2.0f0) * 3.0f0) +
              0.5f0 / (xn + 4.0f0)) * y - 1.0f0) * (xn + 1.0f0) / (xn + 2.0f0) + 1.0f0 / y
    end
    return sqrt(xn * y)
end

const STATS_LABELS = ("TREES/ACRE", "BASAL AREA/ACRE", "CUBIC FEET/ACRE", "BOARD FEET/ACRE",
                      "ABVGRD BIOMASS/ACRE", "ABVGRD CARB/ACRE")   # stats.f DATA LABELS (CHARACTER*19, LEN_TRIM'd)

const STATS_LABELS_METRIC = ("TREES/HA", "CUBIC METERS/HA", "BOARD FEET/HA", "BASAL AREA/HA")   # metric/base/stats.f, DBSSTATS order

# metric/base/stats.f scales an IDIST column: x/ACRtoHA (TPA), ·FT3pACRtoM3pHA (CF), ·0. (BF), ·FT2pACRtoM2pHA (BA)
_stats_metric(k::Int, x::Float32) = k == 1 ? x / ACRE_TO_HA : k == 2 ? x * FT3PACRE_TO_M3PHA : k == 3 ? x * 0f0 : x * FT2PACRE_TO_M2PHA

"""
    inventory_stats(s) -> nothing | (year, species, stand)

base/stats.f at the inventory (fvs.f:317). `species` = one `(sp, tpa, ba, cf, bf, bio, carb)` per species present
(species-index order, stats.f DO 40); `stand` = the six `(label, xbar, sd, cv, n, siglevel, ul, uu, sep, seu)`
distribution rows (stats.f:150-157 TBL 2) — empty when IPTINV ≤ 1 (stats.f:136 GO TO 150/160). `nothing` when
stats.f writes nothing: LSTATS off or ITRN = 0 (stats.f:57), or IPTINV > 1 with a zero point-BA total (stats.f:243
RETURN precedes every DBSSTATS call).

BC/ON (metric/base/stats.f): species values per hectare (board feet ·0.), no biomass/carbon, and four distribution rows
TREES / CUBIC METERS / BOARD FEET / BASAL AREA whose mean, deviation, limits AND percent error are scaled while CV and the
error in units are not (:192-199, :240-247, :336-343), as live writes them.
"""
function inventory_stats(s::StandState)
    c = s.control; p = s.plot; t = s.trees; met = _metric_variant(s.variant)
    (c.lstats && t.n > 0) || return nothing
    nsp = length(s.coef.code_alpha)
    iptinv = Int(p.points_inv)
    pif = p.pi; grospc = p.gross_space
    tottr = zeros(Float32, nsp); totba = zeros(Float32, nsp); totcf = zeros(Float32, nsp)
    totbf = zeros(Float32, nsp); totbio = zeros(Float32, nsp); totcarb = zeros(Float32, nsp)
    iflg = falses(nsp)
    np = max(iptinv, maximum(Int(t.plot_id[i]) for i in 1:t.n))
    sums = [zeros(Float32, np) for _ in 1:6]                     # SUMT SUMBA SUMCF SUMBF SUMBIO SUMCARB
    fipt = Float32(iptinv)
    @inbounds for i in 1:t.n                                     # stats.f DO 30 I=1,ITRN
        isp = Int(t.species[i]); j = Int(t.plot_id[i]); pr = t.tpa[i]
        tba = t.dbh[i] * t.dbh[i] * pr * 0.005454154f0
        tbf = t.bdft_vol[i] * pr
        tcf = t.cuft_vol[i] * pr
        tbio = (t.abvgrd_bio[i] * pr) / 2000f0
        tcarb = (t.abvgrd_carb[i] * pr) / 2000f0
        tottr[isp] += pr; totba[isp] += tba; totcf[isp] += tcf; totbf[isp] += tbf
        totbio[isp] += tbio; totcarb[isp] += tcarb
        iflg[isp] = true
        iptinv <= 1 && continue
        sums[1][j] += fipt * pr;  sums[2][j] += fipt * tba; sums[4][j] += fipt * tbf
        sums[3][j] += fipt * tcf; sums[5][j] += fipt * tbio; sums[6][j] += fipt * tcarb
    end
    species = Tuple{Int,Float32,Float32,Float32,Float32,Float32,Float32}[]
    for sp in 1:nsp                                              # stats.f DO 35 (÷GROSPC) + DO 40 (IFLG rows)
        iflg[sp] || continue
        push!(species, (sp, tottr[sp] / grospc, totba[sp] / grospc, totcf[sp] / grospc, totbf[sp] / grospc,
                        totbio[sp] / grospc, totcarb[sp] / grospc))
    end
    mr_stats_species!(s, species, iptinv)
    met && (species = [(r[1], _stats_metric(1, r[2]), _stats_metric(4, r[3]), _stats_metric(2, r[4]), _stats_metric(3, r[5]),
                        0f0, 0f0) for r in species])
    yr = Int(s.control.cycle_year[1])                            # IYEAR = IY(1)
    stand = Tuple{String,Float32,Float32,Float32,Int,Float32,Float32,Float32,Float32,Float32}[]
    iptinv <= 1 && return (yr, species, stand)                   # stats.f:136 → 150 → 160 (species rows only)
    tv = stats_tvalue(iptinv - 1, c.stats_alpha)
    idist = zeros(Float32, 8, 6)
    siglevel = 0f0
    # stats.f characteristic order: TPA (60-70), BA (120-137), [SIGLEVEL], CF (80-90), BF (100-110), BIO (170-175),
    # CARB (140-145) — each column k of IDIST only filled when its point sum is > 0.
    for (k, col) in (met ? ((1, 1), (2, 3), (3, 4), (4, 2)) : ((1, 1), (2, 2), (3, 3), (4, 4), (5, 5), (6, 6)))
        sm = 0f0; smsq = 0f0
        @inbounds for i in 1:iptinv
            st = sums[col][i] / grospc
            sm += st; smsq += st * st
        end
        if !(sm > 0f0)
            mr_stats_row!(s, k, sm, sm)
            col == 2 && return nothing                             # stats.f:241-243 BA sum ≤ 0 ⇒ RETURN (no DB rows)
        else
            xbar = sm / pif
            sd = 0f0
            ss = smsq - sm * sm / pif
            ss > 0f0 && (sd = sqrt(ss / (pif - 1.0f0)))
            se = sd / sqrt(pif)
            ul = xbar - tv * se; ul < 0f0 && (ul = 0f0)
            uu = xbar + tv * se
            cv = sd / xbar
            seu = tv * se
            sep = seu * 100f0 / xbar
            if met
                xbar, sd, ul, uu, sep = _stats_metric.(k, (xbar, sd, ul, uu, sep))
                k == 3 && (cv *= 0f0; seu *= 0f0)
            end
            idist[1, k] = xbar; idist[2, k] = sd; idist[3, k] = cv; idist[4, k] = fipt
            idist[5, k] = ul; idist[6, k] = uu; idist[7, k] = sep; idist[8, k] = seu
            mr_stats_row!(s, k, xbar, sd, cv, iptinv, ul, uu, sep, seu)
        end
        col == 2 && (siglevel = (1f0 - c.stats_alpha) * 100f0)     # stats.f:263 SIGLEVEL after the BA block
    end
    for k in 1:(met ? 4 : 6)                                     # stats.f:150-157 DO I=1,6 DBSSTATS(...,2,IYEAR)
        push!(stand, ((met ? STATS_LABELS_METRIC : STATS_LABELS)[k], idist[1, k], idist[2, k], idist[3, k], round(Int, idist[4, k]), siglevel,
                      idist[5, k], idist[6, k], idist[7, k], idist[8, k]))
    end
    return (yr, species, stand)
end

"""
    covolp(cccoef, crsum) -> Float32

COVOLP (base/covolp.f) — canopy cover % from the REAL running sum `crsum` of per-tree crown areas (sq ft/ac,
summed in the caller's tree order): PCCU = CCCOEF·(SUM/43560.), COVER = 100 when PCCU > 5 else (1−EXP(−PCCU))·100.
All REAL; EXP = expf. The one implementation every COVOLP caller (SSTAGE, FMCFMD CVR10, the BM fuel model,
the SO FMCBA cover, Event Monitor) uses.
"""
@inline function covolp(cccoef::Float32, crsum::Float32)::Float32
    pccu = cccoef * (crsum / 43560f0)
    return pccu > 5f0 ? 100f0 : (1f0 - fexp(-pccu)) * 100f0
end
