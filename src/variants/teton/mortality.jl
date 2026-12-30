# =============================================================================
# mortality.jl (teton) — TT mortality (tt/morts.f).
#
# Stand-level (= KT structure): grown-stand DQ10, CONST=SDIMAX/0.02483133, TMD10=CONST·D10^−1.605,
# T85D10=TMD10·PMSDIU, T55D10=TMD10·PMSDIL. SDI self-thinning target TN10 → RN=1−(1−(T−TN10)/T)^(1/FINT).
#   T ≤ T55D10  → TN10=T, RN=0 (below the SDI limit — the emt01 regime; PMSC background dominates).
#   T > T85D10  → TN10=T85D10 (kill to the 85% line).
#   middle (55–85%): iterative linear-fn fit (tt/morts.f label 220).
# Per-tree, ORIGINAL EM species (1-3,7-10,18): RI=0.5/(1+exp(PMSC+PMD·D+PMDSQ·D²)); RIP=RN if SDI limiting
#   (T>TEM and RN>0) else RI; WKI=P·(1−(1−RIP)^FINT). ADDED species (4-6,11-17,19): KT density Hamilton
#   . Reuses the shared self-thinning RDPSRT + snag booking.
# D10-RECALIBRATION LOOP (tt/morts.f label 10, IPASS≤10): selective percentile mortality raises the post-kill
#   self-thin diameter D10N above the uniform-growth D10 estimate; FVS re-runs the whole TN10/RN/kill/TTMRT
#   block with D10←D10N until |D10−D10N|≤0.1 (or D10N≤DIA0, or IPASS=10). Omitting it stopped jl at IPASS=1 and
#   UNDER-self-thinned dense conifer stands (CN 388908802489998 cyc1 TPA 2967→2682 vs oracle).
# =============================================================================

const TT_PMSC  = Float32[6.5112, 6.5112, 7.2985, 5.1677, 9.6943, 5.1677, 5.9617, 9.6943, 5.1677, 0.2118, 5.1677, 5.1677, 5.5877, 5.1677, 5.9617, 5.9617, 5.1677, 5.9617]
const TT_PMD   = Float32[-0.0052485, -0.0052485, -0.0129121, -0.0077681, -0.0127328, -0.0077681, -0.0340128, -0.0127328, -0.0077681, 0.0, -0.0077681, -0.0077681, -0.005348, -0.0077681, -0.0052485, -0.0340128, -0.0077681, -0.0052485]
const TT_PMDSQ = Float32[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]  # TT has no PMDSQ

@inline _tt_mort_default(sp::Int) = sp != 10   # only PP(10) has a special morts form (not in ttt01)

# tt/ttmrt.f VARADJ — species shade tolerance (1.0 = most intolerant), the EFFTR scalar.
const TT_VARADJ = Float32[0.80, 0.70, 0.55, 0.70, 0.50, 1.00, 0.90, 0.50, 0.60, 0.85,
                          0.70, 0.70, 0.70, 1.00, 0.90, 1.10, 0.75, 0.90]

# tt/ttmrt.f:97-131 — the mortality efficiency of each record; returns PASS1.
function _varmrt_efftr!(efftr, s, ::Teton, t::TreeList, n::Int)
    pass1 = 0f0
    @inbounds for i in 1:n
        pct = Float32(t.crown_ratio[i])                      # PCT (BA percentile)
        peff = 0.84525f0 - 0.01074f0 * pct + 0.0000002f0 * fpow(pct, 3f0)   # ttmrt.f PCT(I)**3.0 = powf (gfortran -O0 call)
        peff > 1f0 && (peff = 1f0); peff < 0.01f0 && (peff = 0.01f0)
        sp = Int(t.species[i]); cri = Float32(t.crown_pct[i])
        efftr[i] = (sp == 15 || sp == 18) ? peff * ((100f0 - cri) / 100f0) * TT_VARADJ[sp] * 0.01f0 :
                                            peff * TT_VARADJ[sp] * 0.01f0
        pass1 += t.tpa[i] * efftr[i]
    end
    return pass1
end

# tt/ttmrt.f — redistribute TOKILL across the treelist by PERCENTILE (PCT = t.crown_ratio) + species tolerance
# (EFFTR), via a geometric progression converging to kill exactly TOKILL. OVERWRITES `killed`. If tokill==0
# (below-SDI/background), TOKILL = Σ current killed (redistribute the background). NC/OH get the extra CRI factor.
function _tt_ttmrt!(killed::AbstractVector{Float32}, tokill::Float32, s::StandState, n::Int)
    t = s.trees
    efftr = Vector{Float32}(undef, n); temwk2 = zeros(Float32, n)
    pass1 = _varmrt_efftr!(efftr, s, Teton(), t, n)
    if tokill == 0f0
        @inbounds for i in 1:n; tokill += killed[i]; end
    end
    (pass1 <= 0f0 || tokill <= 0f0) && return                # nothing to distribute
    fill!(killed, 0f0)
    temkil = tokill; short = 0f0
    npass = trunc(Int, tokill / pass1) + 1
    jpass = 0
    while true                                               # ttmrt.f label 100
        jpass += 1
        jpass > 1 && (temkil = short)
        iswtch = 0; adjust = 1f0; kilal = false
        while true                                           # ttmrt.f label 105 (NPASS convergence)
            temsum = 0f0; tparem = 0f0
            @inbounds for i in 1:n
                tpalft = t.tpa[i] - killed[i]
                if tpalft > 0f0
                    temwk2[i] = -tpalft * (fpowi(1f0 - efftr[i], npass) - 1f0); temsum += temwk2[i]
                    _varmrt_killable(efftr[i]) && (tparem += tpalft)
                end
            end
            (isfinite(temsum) || npass == 0) || (npass = 0; continue)         # (1-EFFTR)**NPASS overflow (_varmrt_passes)
            minstp = npass > 50 ? 5 : (npass > 20 ? 2 : 1)
            if temsum == 0f0                                  # guard A (see _varmrt_killall!); TEMSUM<0 divides as FVS does
                tparem > 0f0 && (npass += minstp; iswtch = 2; continue)
                adjust = 1f0; break
            end
            adjust = temkil / temsum
            if adjust < 0.8f0
                iswtch == 2 && break
                st = _varmrt_step_down(temsum, temkil, pass1, minstp, npass)   # ttmrt.f:192, patched (0 ⇒ GO TO 110)
                st == 0 && break
                npass -= st; iswtch = 1
                npass <= 0 && break
            elseif adjust > 1.2f0
                iswtch == 1 && break
                kilal = _varmrt_killall!(temwk2, efftr, t.tpa, killed, n, temkil, tparem)   # guard B
                kilal && (adjust = 1f0; break)
                npass += _varmrt_step_up(temkil, temsum, pass1, minstp); iswtch = 2
            else
                break
            end
        end
        short = 0f0                                          # ttmrt.f label 110 (scale + cap)
        @inbounds for i in 1:n
            tpalft = t.tpa[i] - killed[i]
            tpalft < 0.00001f0 && continue
            xkill = temwk2[i] * adjust
            if (t.tpa[i] - killed[i] - xkill) <= 0.00001f0
                temwk2[i] = t.tpa[i] - killed[i]
                short += xkill - t.tpa[i] + killed[i]; pass1 -= efftr[i]
            else
                temwk2[i] = xkill
            end
            killed[i] += temwk2[i]
        end
        (short > 0f0 && !kilal) || break
        npass = _varmrt_passes(short, pass1)                 # ttmrt.f:232 (PASS1<0 ⇒ NPASS≤0 pass, as _varmrt!)
    end
    return
end

# tt/morts.f MORCON — PP CI-variant REIN (potential mort rate) + GMULT (DG size multiplier) by size class
# IP (1=D>5, 2=D≤5). IPDG=12→POT=0.80, IPDG2=41→POT=2.25 are fixed (DATA).
# REIN(1)=(1−(0.80/20+1)^−1.605)/0.06821, REIN(2)=(1−(2.25+1)^−1.605)/0.86610; GMULT(1)=0.90/0.80, GMULT(2)=2.50/2.25.
# Evaluated in REAL*4 at run time exactly as MORCON does (powf via fpow, single-precision divides), as the IE/KT/CI/EM/BC
# ports do: the former rounded-decimal constants 0.89443/0.98042/1.111111 were off by 63 ULP / 4.7E-5 / 1 ULP (MEASURED
# FVStt_up morts.f:562 POTENT 0x3F64F91E and 0x3F7B0088 on a thinned PP stand; G·GMULT(2) 1 ULP) — invisible until a
# negative RZ after a thin stopped RIPP = RIP from absorbing the difference.
@inline function _tt_pp_morcon()
    poten1 = 0.80f0; poten2 = 2.25f0                         # POT(IPDG=12), POT(IPDG2=41)
    gmult1 = 0.90f0 / poten1; rein1 = (1f0 - fpow(poten1 / 20f0 + 1f0, -1.605f0)) / 0.06821f0
    gmult2 = 2.50f0 / poten2; rein2 = (1f0 - fpow(poten2 + 1f0, -1.605f0)) / 0.86610f0
    return (gmult1, gmult2), (rein1, rein2)
end

# tt/morts.f label-220 iterative linear-fn fit between the 55%/85% SDI lines → TN10 (target tree count at
# D10). IPATH2=true (came from T≤T55D0, T>T55D10) computes the line once (TEM=T) then goes to 230; IPATH2=false
# (55%<T≤85% at DIA0) Newton-iterates TREEIT (≤100) so exp(CEPT+SLP·ln(DIA0)) ≈ T. TN10 = exp(CEPT+SLP·ln(D10)),
# capped at T85D10.
function _tt_tn10_iter(tt::Float32, dia0::Float32, d10::Float32, const_::Float32, pmsdil::Float32,
                       pmsdiu::Float32, t85d10::Float32, t55d0::Float32, ipath2::Bool;
                       dens::Union{Nothing,Density} = nothing)::Float32
    treeit = tt + 0.1f0 * tt
    slp = 0f0; cept = 0f0; knt = 1
    while true
        tem = ipath2 ? tt : treeit
        d55m = (flog(tem) - flog(pmsdil * const_)) / (-1.605f0)
        t55m = flog(tem)
        d85m = d55m * 1.25f0
        while true                                    # tt/morts.f label 221: bump D85M until SLP ≤ −0.5
            d85m > 5f0 && (d85m = 5f0); d85m < 0.125f0 && (d85m = 0.125f0)
            t85m = flog(const_ * fpow(fexp(d85m), -1.605f0) * pmsdiu)
            slp = (t85m - t55m) / (d85m - d55m)
            (slp > -0.5f0 && d85m < 5f0) ? (d85m += 0.1f0) : break
        end
        cept = t55m - slp * d55m
        (ipath2 || tt <= t55d0) && break              # GOTO 230 (no Newton for the IPATH=2 path)
        tprime = cept + slp * flog(dia0)
        diff = tt - fexp(tprime)
        (diff <= 5f0 && diff >= -5f0) && break
        treeit += 0.5f0 * diff; knt += 1
        knt > 100 && break
    end
    # tt/morts.f:230 LATCH: the first solved line is kept (SLPMRT/CEPMRT, VARCOM) and reused in later cycles.
    if dens !== nothing
        dens.mort_slope == 0f0 && (dens.mort_slope = slp)
        dens.mort_intercept == 0f0 && (dens.mort_intercept = cept)
        slp = dens.mort_slope; cept = dens.mort_intercept
    end
    tn10 = fexp(cept + slp * flog(d10))
    tn10 >= t85d10 && (tn10 = t85d10)
    return tn10
end

function mortality!(s::StandState, ::Teton; fint::Float32 = 10.0f0, book_snags::Bool = true)
    p, t = s.plot, s.trees
    dbg_any(s) && dbg_morts!(s, s.variant, fint)
    n = t.n; n == 0 && return _clim_mort_empty!(s, fint)   # ITRN=0 ⇒ morts.f still reaches CLMORTS
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    ba = p.basal_area
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    pp_gmult, pp_rein = _tt_pp_morcon()                     # tt/morts.f MORCON (:1192-1197)
    # grown-stand sums (morts.f): T (total tpa), DQ10/DQ0, AVED (BA-weighted mean DBH).
    # ★ #148 (Zeide-QMD fix): TT is a Zeide-SDI variant (tt/grinit.f LZEIDE), so the self-thin diameter is
    # Reineke's DR10=(Σ p·(D+G)^1.605 / T)^(1/1.605), NOT the quadratic mean (tt/morts.f LZEIDE path) — same as UT
    # #147 (6e57347). QMD over-states D10 on dense sub-1" cohorts ⇒ TMD10 uncapped ⇒ TN10 low ⇒ RN self-thin OVER-KILL.
    # tt/morts.f:215-238 DO 20 ISPC / DO 12 I3 / I=IND1(I3) (species-major IND1, D≥DBHZEIDE) — REAL*4 sums in that
    # order; AVED (:297-303) is a separate RECORD-order DSUM/WPROB over all ITRN.
    tt = 0f0; sumdr10 = 0f0; sumdr0 = 0f0; dsum = 0f0; wprob = 0f0
    sd2sq = 0f0; sdq0 = 0f0
    zeide = s.control.zeide_sdi; dbhz = sdi_min_dbh(s.control)      # SDICALC method
    @inbounds for i in _ind1_order(s)
        pr = t.tpa[i]; d = t.dbh[i]; sp = Int(t.species[i])
        d < dbhz && continue
        bark = tt_bratio(sp, d)
        g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
        sd2sq += pr * (d * d + (2f0 * d * g + g * g)); sdq0 += pr * fpow(d, 2f0)
        zeide && (sumdr10 += pr * fpow(d + g, 1.605f0); sumdr0 += pr * fpow(d, 1.605f0))
        tt += pr
    end
    @inbounds for i in 1:n
        wprob += t.tpa[i]; dsum += t.dbh[i] * t.tpa[i]
    end
    # morts.f RESETS of the latched line: RMSQD==0, or a changed trajectory (ICYC>1 and |T-TPAMRT|>1 — thin,
    # ingrowth, fire, user mortality). TPAMRT is set to the post-mortality TPA below.
    let dens = s.density
        stand_qmd(s) == 0f0 && (dens.mort_intercept = 0f0; dens.mort_slope = 0f0)   # RMSQD==0 (dense.f)
        # tt/morts.f:248 `ICYC.GT.1`: jl's control.cycle is 0-based (ICYC = cycle+1), so the test is cycle ≥ 1 — the
        # old `cycle > 1` skipped the cycle-2 reset (MEASURED FVSut_g16 42642675010690 MISTOE: live resets at ICYC=2,
        # T 4475.32 vs TPAMRT 4568.13 after the cycle-1 mistletoe kill; jl kept the latched line ⇒ ~20% under-kill).
        (Int(s.control.cycle) + 1 > 1 && abs(tt - dens.tpa_mort) > 1f0) &&
            (dens.mort_intercept = 0f0; dens.mort_slope = 0f0)
    end
    tt < 1f0 && @goto morts45   # morts.f IF(T.LT.1.0) GO TO 45 (AFTER the reset test) — still reaches CLMORTS
    dq10 = sdi_mean_dbh(zeide, sd2sq, sumdr10, tt)   # tt/morts.f:250-271 D10 = DR10 (Zeide) or DQ10
    dq0  = sdi_mean_dbh(zeide, sdq0, sumdr0, tt)     # DIA0 = DR0 or DQ0
    aved = dsum / wprob
    # DIA0<0.3 reset (morts.f 374-376)
    if dq0 < 0.3f0; dq10 = 0.3f0 + dq10 - dq0; dq0 = 0.3f0; end
    # SDI self-thinning boundary (morts.f 455-485)
    sdimax0 = stand_sdimax(s)                             # SDICAL XMAX before CLMAXDEN (BAMAX is set from this)
    sdimax = clim_sdical_xmax(s, sdimax0, fint)   # SDICAL (+ sdical.f:216 CLMAXDEN under CLIMATE)
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    pmsdil = p.pct_sdimax_mort_lo > 0f0 ? p.pct_sdimax_mort_lo : 0.55f0
    const_ = sdimax / 0.02483133f0
    # DIA0-side (pre-growth) SDI density lines are constant across the D10 recalibration passes.
    tmd0  = const_ * fpow(dq0, -1.605f0);  tmd0  > 35000f0 && (tmd0  = 35000f0)
    t85d0  = tmd0  * pmsdiu; t55d0  = tmd0  * pmsdil
    # BAMAX defaults from weighted SDImax (sdical.f:204 BAMAX = SDImax·0.5454154·PMSDIU); PP consumes RZ/BAMAX.
    bamax = s.control.lbamax ? s.control.ba_max : sdimax0 * 0.5454154f0 * pmsdiu       # LBAMAX keeps the user BAMAX (sdical.f:203)   # sdical.f:204 BAMAX = XMAX·0.5454154·PMSDIU is set BEFORE :216 CLMAXDEN adjusts XMAX ⇒ pre-climate XMAX
    # tt/morts.f:368 CALL SDICAL leaves the common BAMAX (sdical.f:204, unless the user set BAMAX) — the value the
    # cycle-end CROWN reads for the PP RELSDI=BA/BAMAX (tt/crown.f:179-181).
    s.control.ba_max > 0f0 || (s.control.sdical_bamax = bamax)
    dia0 = dq0
    d10 = dq10
    # tt/morts.f label-10 D10-RECALIBRATION LOOP (IPASS ≤ 10). Selective (percentile) mortality raises the
    # post-kill self-thin diameter D10N above the uniform-growth estimate D10, which tightens the SDI density
    # target (TMD10=CONST·D10^−1.605) and kills MORE. FVS re-runs the whole TN10/RN/kill/TTMRT block with
    # D10←D10N until |D10−D10N| ≤ 0.1 (or D10N ≤ DIA0, or IPASS=10). Omitting it made jl stop at IPASS=1 and
    # UNDER-self-thin dense conifer stands (e.g. CN 388908802489998 cyc1 TPA 2967 vs oracle 2682).
    # The record tt/morts.f's DO 50 ISPC / DO 40 IND1 loop processes last (P>0): its RIP decides SUMTRE (below).
    lastrec = 0
    let isct = s.control.sp_count_tab, ind1 = s.scratch.idx1
        @inbounds for sp in MAXSP:-1:1
            i1 = isct[sp, 1]; i1 <= 0 && continue
            for k in isct[sp, 2]:-1:i1
                (1 <= ind1[k] <= n && t.tpa[ind1[k]] > 0f0) && (lastrec = Int(ind1[k]); break)
            end
            lastrec > 0 && break
        end
    end
    # tt/morts.f:382 `IF(T .GT. 35000.) T=35000.` — after DR0/DR10 (true T) and BELOW label 10 (:272), so the first
    # pass's PP projection (:273-293) reads the true T while TN10/RN/SUMTRE (and every later pass) read the capped T
    # (FIA TT 750162680290487: T 36525 → 35000, TOKILL 7712.887 not 9237.887).
    tt_raw = tt
    sdimax >= 5f0 && tt > 35000f0 && (tt = 35000f0)      # a maximum below 5 goes on at label 271 with TN10 = 0 (:376)
    for ipass in 1:10
        tmd10 = const_ * fpow(d10, -1.605f0); tmd10 > 35000f0 && (tmd10 = 35000f0)
        t85d10 = tmd10 * pmsdiu; t55d10 = tmd10 * pmsdil
        # TN10 target (morts.f 200-271): the SDI mature-stand-boundary self-thinning.
        local tn10::Float32
        if sdimax < 5f0
            tn10 = 0f0
        elseif tt > t85d0
            tn10 = t85d10                                              # kill to the 85% line
        elseif tt > t55d0
            tn10 = abs(t85d0 - tt) <= 5f0 ? t85d10 :
                   _tt_tn10_iter(tt, dia0, d10, const_, pmsdil, pmsdiu, t85d10, t55d0, false; dens = s.density)
        elseif tt <= t55d10
            tn10 = tt                                                  # below 55% at both — hold (RN=0)
        else
            tn10 = _tt_tn10_iter(tt, dia0, d10, const_, pmsdil, pmsdiu, t85d10, t55d0, true; dens = s.density)   # IPATH=2
        end
        tn10 > tt && (tn10 = tt); tn10 < 0.1f0 && (tn10 = 0f0)
        rn = 1f0 - fpow(1f0 - (tt - tn10) / tt, 1f0 / fint)
        tem = t55d10     # SDI-in-effect gate (tt/morts.f:633-635): min(CONST·D10^-1.605,35000)·PMSDIL (capped) #140
        # PP CI-variant stand projection (tt/morts.f 273-293): BA forward 10y; RZ = annual TPA-mort rate.
        tpp = ipass == 1 ? tt_raw : tt                    # PP block sits above the :382 cap on the first pass
        deltba = 0.005454154f0 * d10 * d10 * tpp - ba
        ba10 = bamax > 0f0 ? ba + ((bamax - ba) / bamax) * deltba : ba
        tb = ba10 / (0.005454154f0 * d10 * d10)
        ttb = (tpp - tb) / tpp; ttb > 0.9999f0 && (ttb = 0.9999f0)
        rz = 1f0 - fpow(1f0 - ttb, 0.1f0)
        fill!(killed, 0f0)
        lastrip = NaN32                                   # RIP of the last record the DO 50/DO 40 loop processes
        @inbounds for i in 1:n
            sp = Int(t.species[i]); pr = t.tpa[i]; pr <= 0f0 && continue
            d = t.dbh[i]
            if _tt_mort_default(sp)
                ri = 0.5f0 * (1f0 / (1f0 + fexp(TT_PMSC[sp] + TT_PMD[sp] * d)))   # tt/morts.f:619 EXP(B0+B1*D)
                rip = rn
                (tt <= tem || rn <= 0f0) && (rip = ri)              # background when SDI not yet limiting
                rip > 1f0 && (rip = 1f0)
                i == lastrec && (lastrip = rip)
                # tt/morts.f:638-643: X=XMORT inside [D1,D2) (MORTMULT), applied ONLY to the background rate (RIP=RN ⇒ X=1)
                x = active_mort_mult(s.control, sp, current_cycle_year(s), d)
                rip == rn && (x = 1f0)
                wki = pr * (1f0 - fpow(1f0 - rip, fint)) * x
                wki > pr && (wki = pr)
                killed[i] = wki
            else
                # tt/morts.f CASE(10) — PP from the CI variant. RIP logistic → REIN(IP) potential rate;
                # RIPP blends BA·RZ with a BAMAX-approach term. WK1 = DG at the top of DGDRIV (tt/dgdriv.f WK1=DG):
                # the prior cycle's applied DG, at cycle 1 the DO-220 calibration DG (tt_do220_dg); OLDFNT = the
                # period it grew over (grincr.f:60-64, morts_oldfnt).
                dm = d <= 0.5f0 ? 0.5f0 : d
                bark = tt_bratio(10, d)
                reldbh = d / aved
                wk1 = t.dg_prev[i]
                oldfnt = morts_oldfnt(s)
                dgt = wk1 / oldfnt
                if dm <= 1f0 && dgt < 0.05f0
                    dgt = 0.05f0
                elseif dm > 1f0 && dm <= 5f0 && dgt < 0.05f0
                    dgt = 0.05f0 * (5f0 - dm) / 4f0
                end
                g = wk1 / (bark * oldfnt)
                (wk1 / oldfnt < dgt) && (g = dgt / bark)
                dgcur = t.diam_growth[i]                  # current applied DG (inside-bark)
                ((Int(s.control.cycle) == 0 || wk1 == 0f0) && dgcur > 0.5f0) &&
                    (g = dgcur / (bark * 10f0))           # tt/morts.f:551-552 (ICYC.EQ.1 .OR. WK1.EQ.0) .AND. DG>0.5
                ip = dm <= 5f0 ? 2 : 1
                g *= pp_gmult[ip]
                rip = 2.76253f0 + 0.222310f0 * sqrt(dm) - 0.0460508f0 * sqrt(ba) + 11.2007f0 * g -
                      0.554421f0 / dm + TT_PMSC[10] + 0.246301f0 * reldbh + 6.07129f0 * g / dm
                rip = rip > 88.5f0 ? 88.5f0 : (rip < -88.5f0 ? -88.5f0 : rip)
                rip = 1f0 / (1f0 + fexp(rip))
                rip *= pp_rein[ip]                     # POTENT = REIN(IP)
                i == lastrec && (lastrip = rip)
                ripp = ba * rz
                ba <= bamax && (ripp += (bamax - ba) * rip)
                ripp /= bamax
                ripp < rip && (ripp = rip)
                ripp > 1f0 && (ripp = 1f0)
                # tt/morts.f:577-590: X=XMORT inside [D1,D2) on the clamped D (MORTMULT); establishment "best" trees
                # X=X·(1−XCHECK), XCHECK=clamp((IESTAT−IY(ICYC))/FINT,0,1); WKI=P·(1−(1−RIPP)**FINT)·X.
                x = active_mort_mult(s.control, sp, current_cycle_year(s), dm)
                x = besttree_mort_x!(t, i, x, current_cycle_year(s), fint)
                wki = pr * (1f0 - fpow(1f0 - ripp, fint)) * x
                wki > pr && (wki = pr)
                sdimax < 5f0 && (wki = pr)
                killed[i] = wki
            end
        end
        # tt/morts.f:682 — REDISTRIBUTE the mortality by percentile+EFFTR (TTMRT). When self-thinning (default
        # trees have rip==rn, i.e. tt>tem & rn>0) TOKILL = T−TN10; else TOKILL=0 ⇒ redistribute the background.
        if tn10 >= 0.1f0
            # tt/morts.f:676-677 `IF(RIP .EQ. RN) SUMTRE = T-TN10` reads RIP as the LAST record of the species loop left
            # it (ISCT/IND1 order: the highest species index present). A default-species record leaves RN (self-thin
            # on) or RI; a ponderosa (CASE 10) record leaves its Hamilton RIP·POTENT, so a stand whose last species is
            # PP redistributes only the background (SUMTRE=0) even when the SDI line is in effect.
            tokill = lastrip == rn ? (tt - tn10) : 0f0
            tokill < 0f0 && (tokill = 0f0)
            _tt_ttmrt!(killed, tokill, s, n)
        end
        # tt/morts.f:694-714 DO 30 — recompute the self-thin diameter D10N over the SURVIVORS (same method and DBH gate). If it moved > 0.1 (and stayed above DIA0), recalibrate D10 and re-run.
        ipass == 10 && break
        tn_surv = 0f0; sumdr10n = 0f0; sd2sqn = 0f0
        @inbounds for i in 1:n
            pr = t.tpa[i] - killed[i]
            d = t.dbh[i]; sp = Int(t.species[i])
            d < dbhz && continue
            bark = tt_bratio(sp, d)
            g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
            sd2sqn += pr * (d * d + (2f0 * d * g + g * g))
            zeide && (sumdr10n += pr * fpow(d + g, 1.605f0))
            tn_surv += pr
        end
        tn_surv <= 0f0 && break
        d10n = sdi_mean_dbh(zeide, sd2sqn, sumdr10n, tn_surv)
        abs(d10 - d10n) <= 0.1f0 && break
        d10n <= dia0 && break                                          # QMD fell below DIA0 — take current kill
        d10 = d10n
    end
    msb_mortality!(killed, s, n, fint, 10f0, (sp, d, h) -> tt_bratio(sp, d), const_, d10, pmsdiu, dbhz)   # tt/morts.f:735-803
    size_cap_mortality!(killed, s, n, fint, 10f0, (sp, d, h) -> tt_bratio(sp, d))      # tt/morts.f:804-821
    # BAMAX residual-BA cap (tt/morts.f BA-check, tt/morts.f:823-852 — runs AFTER TTMRT redistribution + the
    # SIZCAP loop). When the user did not set BAMAX, residual BA is capped at BAMAX = SDIMAX·0.5454154·PMSDIU
    # (== `bamax` above; PMSDIU converted 85→0.85 before the SDICAL call) by scaling every record's kill up by
    # ADJFAC=(BANEW−BAMAX)/BADEAD, iterating ≤100× until residual BA ≤ BAMAX. This own-copy had OMITTED it (the
    # shared southern/mortality.jl + NC/UT have it). Inert (immediate break) whenever residual BA ≤ BAMAX, so it
    # cannot regress ttt01 or below-cap stands. BA uses tt_bratio (== tt/morts.f BRATIO) and g=diam_growth/bark.
    let bamax = s.control.lbamax ? s.control.ba_max : sdimax0 * 0.5454154f0 * pmsdiu
        if bamax > 0f0
            for _ in 1:100
                banew = 0f0; badead = 0f0
                @inbounds for i in 1:n
                    d = t.dbh[i]; sp = Int(t.species[i])
                    bark = tt_bratio(sp, d)
                    g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
                    ba_ = 0.0054542f0 * fpow(d + g, 2f0)               # tt/morts.f:840 (D+G)**2. (powf)
                    banew  += ba_ * (t.tpa[i] - killed[i])
                    badead += ba_ * killed[i]
                end
                ((banew - bamax) > 1f0 && badead > 0f0) || break
                adjfac = (banew - bamax) / badead
                @inbounds for i in 1:n
                    wki = killed[i] * (1f0 + adjfac)
                    wki > t.tpa[i] && (wki = t.tpa[i])
                    killed[i] = wki
                end
            end
        end
    end
    # morts.f TPAMRT=TNEW: post-mortality (after the BAMAX cap) residual TPA, the reference for the next reset test.
    s.density.tpa_mort = sum(max(0f0, t.tpa[i] - killed[i]) for i in 1:n; init = 0f0)
    # Dwarf-mistletoe mortality (mismrt.f): MAX-combine per-tree DM kill into killed[] before snags/removal,
    # same as the shared N-Rockies path (southern/mortality.jl). This variant has its own mortality! so it
    # must be wired here; inert on stands with no DM ratings (dmr==0 ⇒ per-tree no-op).
    # FIXMORT (morts.f:781): forced-mortality override applied AFTER the BA-check, before the DM combine —
    # same as southern/mortality.jl:499. This variant has its own mortality! so it must be wired here;
    # inert unless a FIXMORT keyword scheduled events (apply_fixmort! returns early on empty).
    @label morts45
    # Climate-FVS mortality (tt/morts.f CALL CLMORTS — after the base mortality and TPAMRT, immediately before
    # FIXMORT), THISYR = IY(ICYC)+FINT/2. Inert unless a CLIMATE keyword activated s.climate.
    dbg_any(s) && _tr_clmorts_off(s)
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)
    apply_fixmort!(s, killed, n, fint)
    _ie_mis_variant(s.variant) && ie_dm_mortality_combine!(killed, s, fint, n)
    book_snags && book_mortality_snags!(s, killed, n, fint)
    @inbounds for i in 1:n; t.tpa[i] = max(0f0, t.tpa[i] - killed[i]); end
    return s
end
