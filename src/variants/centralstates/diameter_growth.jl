# =============================================================================
# diameter_growth.jl (centralstates) — CS large-tree diameter growth (cs/dgf.f)
#
# The one genuinely-new CS model: an SN-family ln(DDS) regression (NOT NE's BAL-
# potential iteration). DDS (Δ squared inside-bark DBH) is predicted from DBH, its
# inverse and square, the crown ratio and its square, stand BA in trees ≥5", the
# BAL (BA in larger trees, from the BA percentile), site index, and two QMD-relative
# diameter terms (D/QMD≥5 and D²/QMD≥5). Coefficients: data/centralstates/dg_coeffs.csv
# (cs/dgf.f DATA). The bark inside-out conversion is done INSIDE the routine (the CS
# regression predicts OUTSIDE-bark Δd²), then WK2 holds ln(inside-bark DDS) — the same
# convention SN/NE downstream (calibrate / DGDRIV growth) consume.
#
#   DDS_ob = DGCON+COR + INTERC + VDBHC/D + DBHC·D + DBH2C·D² + RDBHC·(D/QMD5)
#            + RDBHSQC·(D²/QMD5) + CRWNC·CR + CRSQC·CR² + SBAC·BAGE5 + BALC·BAL
#            + SITEC·SITEAR                                              (cs/dgf.f:510)
#   DIAGRO = √(D² + e^DDS_ob) − D ;  DIAGRI = DIAGRO·BRATIO              (:547)
#   WK2    = ln((D·BR+DIAGRI)² − (D·BR)²)                               (:550)
# =============================================================================

# Per-species QMD≥5 caps (cs/dgf.f:460-478) and crown-ratio caps (:482-494), by species index.
# The QMD cap MUTATES the stand-wide QMDGE5 IN PLACE as the Fortran walks species in index order, so
# a cap-species lowers it for every LATER species — dgf! replicates that cumulative walk (see below),
# `_cs_qmd_cap` is the single-species cap kernel it folds. (Crown caps stay per-tree-local, as in the
# Fortran.) The old per-tree-local QMD cap was bit-identical only with ≤1 capping species (cst01); the
# LS site sweep proved it wrong for multi-cap-species stands, so both CS and LS now do the cumulative walk.
@inline function _cs_qmd_cap(spc::Int, q::Float32)::Float32
    spc == 50 && return min(q, 12f0)
    (spc == 3 || (10 <= spc <= 13)) && return min(q, 13f0)
    ((14 <= spc <= 17) || spc == 28 || (53 <= spc <= 56)) && return min(q, 25f0)
    spc == 24 && return min(q, 40f0)
    spc == 51 && return min(q, 11f0)
    ((44 <= spc <= 46) || spc == 59) && return min(q, 20f0)
    (48 <= spc <= 49) && return min(q, 30f0)
    spc == 91 && return min(q, 17f0)
    return q
end

@inline function _cs_cr_cap(spc::Int, cr::Float32)::Float32
    spc == 7 && return min(cr, 50f0)
    (8 <= spc <= 10) && return min(cr, 75f0)
    (spc == 28 || spc == 41) && return min(cr, 60f0)
    (44 <= spc <= 46) && return min(cr, 80f0)
    (spc == 32 || (78 <= spc <= 84)) && return min(cr, 85f0)
    return cr
end

"""
    dgf!(s, ::CentralStates)

CS variant `dgf!` hook — fill `scratch.wk[2, i]` with ln(inside-bark DDS) for every live
tree (the cs/dgf.f regression + its OB→IB bark conversion). COR enters through `conspp`
(DGCON+COR), exactly like SN's `dgf!`. Consumed by the shared DGDRIV calibrate / growth pass.
"""
function dgf!(s::StandState, ::CentralStates)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    wk2 = view(s.scratch.wk, 2, :)
    interc = sd[:dg_interc]; vdbh = sd[:dg_vdbh]; dbhc = sd[:dg_dbh]; dbh2 = sd[:dg_dbh2]
    rdbh = sd[:dg_rdbh]; rdbhsq = sd[:dg_rdbhsq]; crwn = sd[:dg_crwn]; crsq = sd[:dg_crsq]
    sbac = sd[:dg_sba]; balc = sd[:dg_bal]; sitec = sd[:dg_site]
    ba_a = c.bark_a; ba_b = c.bark_b

    # BAGE5 (stand BA in trees ≥5") and QMDGE5 (their QMD) — cs/dgf.f:415-436.
    # cs/dgf.f:422-435 DO 20 ISPC / DO 10 I3=ISCT(ISPC,1..2), I=IND1(I3): the sums accumulate in SPECIES-SORTED order
    # (Float32 addition is order-dependent — raw record order left BAGE5 1 ULP off, MEASURED live FVScs
    # 66519757010661 cycle 1: 122.954628 live vs 122.954636 ⇒ the DGF ln(DDS) ⇒ large-tree DG 16 ULP).
    sdqge5 = 0f0; tt = 0f0; bage5 = 0f0
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    @inbounds for spx in 1:MAXSP
        i1 = isct[spx, 1]; i1 <= 0 && continue
        for k in i1:isct[spx, 2]
            i = Int(ind1[k])
            d = t.dbh[i]
            d < 5f0 && continue
            pr = t.tpa[i]
            sdqge5 += pr * fpow(d, 2f0)                # P*(D)**2. (cs/dgf.f:431): the stock -O0 build calls powf
            tt += pr
            bage5 += d * d * pr * 0.005454154f0
        end
    end
    qmdge5 = sdqge5 > 0f0 ? sqrt(sdqge5 / tt) : 0f0
    bage5 <= 0f0 && (bage5 = 10f0)
    ba_v = p.basal_area

    # Per-species effective QMDGE5 — FVS mutates the stand-wide QMDGE5 IN PLACE as it walks species in
    # INDEX order (cs/dgf.f:460-478, DO 200 ISPC=1,MAXSP), so a species sees the value capped by ALL
    # LOWER-INDEXED present cap-species. Formerly a per-tree LOCAL cap (bit-identical only with ≤1 cap
    # species, true for cst01) — the LS sweep proved it wrong for multi-cap-species stands (an uncapped
    # species missed a lower-indexed cap-species' mutation). Replicate the cumulative walk. No-op for a
    # single capping species; a no-op entirely for cst01.
    nsp = nspecies(s.variant)
    present = falses(nsp)
    @inbounds for i in 1:t.n
        (t.dbh[i] > 0f0 && t.tpa[i] > 0f0) && (present[Int(t.species[i])] = true)
    end
    qmd_eff = fill(qmdge5, nsp)
    qcur = qmdge5
    @inbounds for spc in 1:nsp
        present[spc] && (qcur = _cs_qmd_cap(spc, qcur))
        qmd_eff[spc] = qcur
    end

    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && _dbg_dgf_enter!(s)
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]
        d <= 0f0 && continue
        sp = Int(t.species[i])
        conspp = c.dg_const[sp] + c.dg_cor[sp]                 # DGCON + COR
        cr = Float32(t.crown_pct[i]);  cr <= 0f0 && (cr = 10f0)
        cr = _cs_cr_cap(sp, cr)
        q  = qmd_eff[sp]                                       # cumulative species-order cap (see above)
        reldbh = q > 0f0 ? d / q : 0f0
        reldbhsq = q > 0f0 ? d * d / q : 0f0
        bal = (1f0 - t.crown_ratio[i] / 100f0) * ba_v          # PCT = BA percentile

        dds = conspp + interc[sp] +
              vdbh[sp] * 1f0 / d +                 # dgf.f `VDBHC(ISPC) * 1./D` = (VDBHC·1)/D, NOT VDBHC·(1/D) (1-ULP)
              dbhc[sp]   * d +
              dbh2[sp]   * d * d +
              rdbh[sp]   * reldbh +
              rdbhsq[sp] * reldbhsq +
              crwn[sp]   * cr +
              crsq[sp]   * cr * cr +
              sbac[sp]   * bage5 +
              balc[sp]   * bal +
              sitec[sp]  * p.sp_site_index[sp]

        D && _dbg_csls_terms!(s, i, sp, d, reldbh, bage5, cr, q, bal, conspp, reldbhsq, dds)
        dds < -9.21f0 && (dds = -9.21f0)
        # OB→IB bark conversion (cs/dgf.f:547-550). PROVEN INERT (2026-07-06, live FVS_TreeList NOTRIPLE, matched
        # by TreeId): routing EXP/ALOG → fexp/flog left the divergent record (id 11 hickory, 2010) DBH UNCHANGED at
        # 11.382505 ⇒ this conversion is NOT the seed. The seed is the DGSCOR `frm` draw (dgscor.f): ssig is a
        # bit-exact UNCALIBRATED constant (=sigmar) here, so it's the RNG draw VALUE or ORDER, not ssig/bound.
        # Left native (hottest DGF inner loop; DGF-hot-loop-perf precedent, and confirmed-inert).
        # cs/dgf.f:547-550: the OB→IB conversion reads DBH(I) — the CURRENT dbh — not DIAM(I): during the LSTART calibration
        # DGDRIV calls DGF(WK3) with the BACKDATED diameters (D above), but DIAGRO/BARK/DDS still use DBH(I). Mathematically
        # WK2 = DDS+2·ln(BARK) either way, but the Float32 rounding of sqrt/square/subtract differs ⇒ calibration RESLOG/
        # COR/OLDRN off by ULPs (MEASURED live FVScs 1229648290290487: cycle-1 OLDRN 1-30 ULP off for every calibrated RC/
        # WO record). calib_dbh holds the current dbh only inside the calibration dgf! call.
        dc = isempty(c.calib_dbh) ? d : c.calib_dbh[i]
        diagro = sqrt(dc * dc + fexp(dds)) - dc
        bark = bark_ratio(ba_a, ba_b, sp, dc)
        diagri = diagro * bark
        db = dc * bark
        # DDS=((DBH*BARK+DIAGRI)**2.0)-(DBH*BARK)**2.0, then ALOG unless <=0 (-9.21): the stock -O0 FVS build calls
        # powf for both **2.0 (only the 2026-07-18 -O2 recompile of dgf.o folded them to X*X — ORACLE_SOURCE_AUDIT §9).
        dds = fpow(db + diagri, 2f0) - fpow(db, 2f0)
        dds = dds <= 0f0 ? -9.21f0 : flog(dds)
        D && rptl(s, "IN DGF-I= ", i, " D=", d, " DIAGRO= ", diagro, " DIAGRI= ", diagri, " BARK= ", bark, " DDS= ", dds)
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        if D
            rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  DDS=',F7.4)", i, sp, dds)
            rptl(s, " IN DGF, DG= ", dbg_dg50(s))
        end
    end
    D && _dbg_dgf_leave!(s)
    return s
end

"""
    cs_dgcons!(s)

CS per-stand DG setup (cs/dgf.f ENTRY DGCONS): DGCON=0 (the intercept lives in the INTERC
coefficient; site dependence is the SITEC·SITEAR term, not a precomputed constant), ATTEN ←
OBSERV (per-species observation count, the DGDRIV calibration prior weight), SMCON=0, plus the
per-stand bark copy (`calib.bark_a/b` ← intercept 0 / slope BKRAT) the CFTOPK + DGDRIV read.
"""
function cs_dgcons!(s::StandState)
    c = s.calib; sd = s.coef.species; ctl = s.control
    ba = sd[:bark_intercept]; bb = sd[:bark_slope]; obs = sd[:dg_observ]
    @inbounds for sp in 1:MAXSP
        c.bark_a[sp] = ba[sp]; c.bark_b[sp] = bb[sp]
        c.dg_const[sp] = 0f0
        c.atten[sp] = obs[sp]              # ATTEN = OBSERV(ISPC) — cs/dgf.f:590
        # READCORD/REUSCORD (LDCOR2): add ln(COR2) to DGCON (cs/dgf.f:597-598), same as the SN dgcons! path.
        ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0 && (c.dg_const[sp] += flog(ctl.dg_cor2[sp]))   # dgf.f +ALOG(COR2) → glibc logf
    end
    return s
end

"""
    _cs_init_crowns!(s)

CS CRATET: dub the INITIAL crown ratio for inventory trees with no input crown (`crown_pct==0`),
using the eastern (TWIGS) crown model, so the calibration `dgf!` sees a real crown (its `CRWNC·CR +
CRSQC·CR²` terms) rather than the 0→10 fallback. FVS runs this dub AFTER DGDRIV's DENSE backdate, so
the stand BA the crown model reads is the BACKDATED-dbh total per-acre BA (crown.f COMMON `BA`) —
computed here on the backdated diameters, then the current dbh is restored (the crown formula's own D
stays the current dbh, matching crown.f). No-op if every tree already has a crown. (SN's analogue is
`init_crown_ratios!`; NE's DGF uses BAL not crown, so NE needs no crown at calibration.)
"""
function _cs_init_crowns!(s::StandState)
    t = s.trees; n = t.n
    if n == 0
        # cs|ls/crown.f IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74: an all-dead inventory still dubs the dead records'
        # crowns (DO 79) with the BA = 0 DENSE leaves when ITRN = 0 (see init_crown_ratios!).
        dbg_crown_lstart!(s, 0f0)
        t.ndead > 0 && _cratet_dead_crown_dub!(s, 0f0)
        dbg_crown_lend!(s)
        return s
    end
    # cratet.f:498-520 MISSCR: a missing crown on a live record OR on a cycle-0 dead record (IREC2..MAXTRE) calls CROWN.
    (any(@views t.crown_pct[1:n] .== 0) || any(@views t.crown_pct[(n + 1):(n + Int(t.ndead))] .<= 0)) || return s
    bd_ba = eastern_cratet_ba(s)       # COMMON BA of CRATET's backdated, dead-inclusive DENSE (cratet.f:168-170)
    dbg_crown_lstart!(s, 0f0; ba = bd_ba, keep = dbg_any(s) ? t.crown_pct[1:n] : nothing)
    crown_ratio_update!(s, s.variant; ba_override = bd_ba, lstart = true)
    # crown.f DO 79 (cs/ls crown.f:259-279): the cycle-0 DEAD records with a missing crown get the same TWIGS form against
    # the same COMMON BA, CR = 10·(BCR1/(1+BCR2·BA) + BCR3·(1−EXP(BCR4·D))), ICRI = INT(CR+.5) (+ top-kill, [10,95]).
    _cratet_dead_crown_dub!(s, bd_ba)
    dbg_crown_lend!(s)
    return s
end
