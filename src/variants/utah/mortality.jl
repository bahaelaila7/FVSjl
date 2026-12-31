# =============================================================================
# mortality.jl (utah) — UT periodic mortality (ut/morts.f + ut/utmrt.f). Chunk 7.
#
# Background RI = 0.5·(1/(1+exp(PMSC[sp]+PMD[sp]·D))), overridden by the Zeide-SDI self-thinning rate above
# the mature-stand boundary. UT is a Zeide-SDI variant (LZEIDE=T, ut/grinit.f:133) ⇒ stand_sdimax takes the
# Zeide path. WKI = P·(1−(1−RIP)^FINT); SDIMAX<5 ⇒ WKI=P (climate-shift override, ut/morts.f:331).
#
# ★ Like NC/CR/BM (and UNLIKE EM/CI/IE which have NO distributor), UT DISTRIBUTES the density (or background)
# mortality TOTAL across records by **UTMRT** (ut/utmrt.f, CALL at ut/morts.f:553) — a BA-percentile (PCT,
# from DENSE) + shade-tolerance (VARADJ) geometric progression that CONCENTRATES kills on suppressed (small)
# trees — then runs the morts.f QMD-convergence loop (ut/morts.f:257-603, `GO TO 10`) and the BAMAX residual-BA
# cap. The old port applied a UNIFORM per-tree rate (matches the TOTAL first-pass kill but NOT the distribution);
# combined with the BAMAX cap that UNDER-killed cycle-1 TPA on mature over-max-SDI stands (live drives QMD up by
# killing small trees; uniform kept them). UTMRT is structurally identical to NC's NWCMRT / CR's VARMRT, so it
# reuses the shared `_varmrt!` driver via a UT-specific `_varmrt_efftr!` (EFFTR = PEFF·VARADJ·0.01 — ★ ·0.01,
# cf. NC's ·0.1; species 17-19,22 use the CR crown-ratio form PEFF·((100−CRI)/100)·VARADJ·0.01, ut/utmrt.f).
# =============================================================================

const UT_PMSC = Float32[6.5112, 6.5112, 7.2985, 5.1677, 9.6943, 5.1677, 5.9617, 9.6943, 5.1677, 5.5877,
                        5.1677, 5.1677, 5.1677, 5.1677, 5.1677, 5.1677, 5.1677, 5.9617, 5.9617, 5.9617,
                        5.5877, 5.9617, 5.1677, 5.1677]
const UT_PMD  = Float32[-0.0052485, -0.0052485, -0.0129121, -0.0077681, -0.0127328, -0.0077681, -0.0340128,
                        -0.0127328, -0.0077681, -0.005348, -0.0077681, -0.0077681, -0.0077681, -0.0077681,
                        -0.0077681, -0.0077681, -0.0077681, -0.0052485, -0.0052485, -0.0340128, -0.005348,
                        -0.0052485, -0.0077681, -0.0077681]

# ut/utmrt.f VARADJ — species shade tolerance (1.0 = most intolerant), the EFFTR scalar.
const UT_VARADJ = Float32[0.80, 0.70, 0.55, 0.50, 0.50, 1.00, 0.90, 0.50, 0.60, 0.85,
                          0.70, 0.70, 0.70, 0.70, 0.70, 0.70, 0.90, 0.90, 0.90, 1.10,
                          0.70, 0.90, 0.75, 0.70]

# ut/utmrt.f:97-131 — per-record mortality efficiency EFFTR = PEFF·VARADJ·0.01, PEFF a cubic of the BA
# percentile PCT (t.crown_ratio, filled by stand_pct!). Species 17-19,22 (GB/NC/FC/BE, CR-variant equations)
# use the CR crown-ratio form PEFF·((100−CRI)/100)·VARADJ·0.01. PCT**3.0 is a gfortran powf ⇒ fpow (doctrine #8).
function _varmrt_efftr!(efftr, s, ::Utah, t::TreeList, n::Int)
    pct = t.crown_ratio; tpa = t.tpa; sp = t.species
    pass1 = 0f0
    @inbounds for i in 1:n
        pe = clamp(0.84525f0 - 0.01074f0 * pct[i] + 0.0000002f0 * fpow(pct[i], 3f0), 0.01f0, 1f0)
        spi = Int(sp[i])
        if (17 <= spi <= 19) || spi == 22
            cri = Float32(t.crown_pct[i])
            efftr[i] = pe * ((100f0 - cri) / 100f0) * UT_VARADJ[spi] * 0.01f0
        else
            efftr[i] = pe * UT_VARADJ[spi] * 0.01f0
        end
        pass1 += tpa[i] * efftr[i]
    end
    return pass1
end

# Trees per acre that the background rate takes from record `i`; a function of its own, see `_mort_bg_kill`.
@inline function _ut_bg_kill(s::StandState, t, i::Int, fint::Float32, cur_year::Int)::Float32
    @inbounds pr = t.tpa[i]; pr <= 0f0 && return 0f0
    @inbounds sp = Int(t.species[i]); d = t.dbh[i]
    ri = 0.5f0 * (1f0 / (1f0 + fexp(UT_PMSC[sp] + UT_PMD[sp] * d)))
    x = active_mort_mult(s.control, sp, cur_year, d)         # MORTMULT (background only)
    return min(pr * (1f0 - fpow(1f0 - min(ri, 1f0), fint)) * x, pr)
end

function mortality!(s::StandState, ::Utah; fint::Float32 = 10.0f0, book_snags::Bool = true)
    p, t = s.plot, s.trees
    dbg_any(s) && dbg_morts!(s, s.variant, fint)
    n = t.n; n == 0 && return _clim_mort_empty!(s, fint)   # grincr.f:535 always CALLs MORTS ⇒ CLMORTS on a bare stand
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    # grown-stand sums (ut/morts.f): T (total tpa), Reineke DR10/DR0 (LZEIDE path, ut/morts.f:218-219,260-263).
    # Using QMD over-stated D10 on dense sub-1" cohorts ⇒ TMD10 uncapped ⇒ TN10 low ⇒ RN self-thin OVER-KILL
    # (real-FIA sp814 oak seedlings: jl killed 45% vs live 11%, #147). g = DG/BARK (UT FINT==YR==10).
    # ut/morts.f:201-223 DO 20 ISPC / DO 12 I3 / I=IND1(I3) (species-major IND1, D≥DBHZEIDE): REAL*4 sums in that order;
    # (D+G)**1.605 / D**1.605 are powf.
    tt = 0f0; sumdr10 = 0f0; sumdr0 = 0f0; sd2sq = 0f0; sdq0 = 0f0
    zeide = s.control.zeide_sdi; dbhz = sdi_min_dbh(s.control)      # SDICALC method
    @inbounds for i in _ind1_order(s)
        pr = t.tpa[i]; d = t.dbh[i]; sp = Int(t.species[i])
        d < dbhz && continue
        bark = ut_bratio(s.coef.species, sp, d)
        g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
        sd2sq += pr * (d * d + (2f0 * d * g + g * g)); sdq0 += pr * fpow(d, 2f0)
        zeide && (sumdr10 += pr * fpow(d + g, 1.605f0); sumdr0 += pr * fpow(d, 1.605f0))
        tt += pr
    end
    killed = @view s.scratch.mort_killed[1:n]; fill!(killed, 0f0)
    # morts.f RESETS of the latched line: RMSQD==0, or a changed trajectory (ICYC>1 and |T-TPAMRT|>1 — thin,
    # ingrowth, fire, user mortality). TPAMRT is set to the post-mortality TPA below.
    let dens = s.density
        stand_qmd(s) == 0f0 && (dens.mort_intercept = 0f0; dens.mort_slope = 0f0)   # RMSQD==0 (dense.f)
        # ut/morts.f:234 `ICYC.GT.1`: jl's control.cycle is 0-based (ICYC = cycle+1), so the test is cycle ≥ 1 — the
        # old `cycle > 1` skipped the cycle-2 reset (MEASURED FVSut_g16 42642675010690 MISTOE: live resets at ICYC=2,
        # T 4475.32 vs TPAMRT 4568.13 after the cycle-1 mistletoe kill; jl kept the latched line ⇒ ~20% under-kill).
        (Int(s.control.cycle) + 1 > 1 && abs(tt - dens.tpa_mort) > 1f0) &&
            (dens.mort_intercept = 0f0; dens.mort_slope = 0f0)
    end
    # ut/morts.f:241 IF(T.LT.1.0) GO TO 45 — a (near-)empty stand skips the base mortality and the TPAMRT update
    # but still reaches CLMORTS / FIXMORT (label 45 on). jl returned outright, leaving the climate report's SPMORT
    # stale from the previous cycle.
    tt < 1f0 && @goto morts45
    dr10 = sdi_mean_dbh(zeide, sd2sq, sumdr10, tt); dia0 = sdi_mean_dbh(zeide, sdq0, sumdr0, tt)   # ut/morts.f:242-256
    if dia0 < 0.3f0; dr10 = 0.3f0 + dr10 - dia0; dia0 = 0.3f0; end
    sdimax0 = stand_sdimax(s)                             # SDICAL XMAX before CLMAXDEN (BAMAX is set from this)
    sdimax = clim_sdical_xmax(s, sdimax0, fint)   # morts.f:323 SDICAL (+ sdical.f:216 CLMAXDEN under CLIMATE)
    sdimax >= 5f0 && tt > 35000f0 && (tt = 35000f0)   # ut/morts.f `IF(T .GT. 35000.) T=35000.` (after the DIA0<0.3 reset; DR0/DR10 use the true T; a maximum below 5 goes on at 271)
    pmsdiu = p.pct_sdimax_mort_hi > 0f0 ? p.pct_sdimax_mort_hi : 0.85f0
    pmsdil = p.pct_sdimax_mort_lo > 0f0 ? p.pct_sdimax_mort_lo : 0.55f0
    const_ = sdimax / 0.02483133f0
    efftr  = @view s.scratch.mort_efftr[1:n]
    temwk2 = @view s.scratch.mort_temwk2[1:n]

    # Background (Hamilton) mortality TOTAL — the target UTMRT distributes when the SDI self-thin is not yet
    # limiting (ut/morts.f DO 50 loop with RIP=RI, then utmrt.f:73-78 TOKILL=ΣWK2). Depends only on start-of-
    # cycle TPA, so compute once. MORTMULT (X) hits only the background rate (ut/morts.f:510-514: X=XMORT in
    # [D1,D2], X=1 when the density rate is in effect).
    cur_year = current_cycle_year(s)
    bg_tokill = 0f0
    @inbounds for i in 1:n; bg_tokill += _ut_bg_kill(s, t, i, fint, cur_year); end

    let                                                          # a maximum below 5 makes TN10 = 0 (morts.f:316/331, GO TO 271)
        # MORTS QMD-convergence iteration (ut/morts.f:257-603, label 10 … GO TO 10): for the assumed end-of-cycle
        # Reineke diameter d10, solve TN10 (self-thin target), distribute the excess T−TN10 (or the background
        # total) by UTMRT, recompute the post-mortality d10n, and re-iterate with d10=d10n until it converges
        # (|d10−d10n|≤0.1) or the QMD would fall below dia0. Up to 10 passes (ut/morts.f:591 IPASS.EQ.10).
        d10 = dr10
        @inbounds for ipass in 1:10
            tmd10 = const_ * fpow(d10, -1.605f0); tmd10 > 35000f0 && (tmd10 = 35000f0)
            tmd0  = const_ * fpow(dia0, -1.605f0); tmd0 > 35000f0 && (tmd0 = 35000f0)
            t85d10 = tmd10 * pmsdiu; t55d10 = tmd10 * pmsdil
            t85d0  = tmd0  * pmsdiu; t55d0  = tmd0  * pmsdil
            local tn10::Float32
            if sdimax < 5f0
                tn10 = 0f0
            elseif tt > t85d0
                tn10 = t85d10
            elseif tt > t55d0
                tn10 = abs(t85d0 - tt) <= 5f0 ? t85d10 :
                       _em_tn10_iter(tt, dia0, d10, const_, pmsdil, pmsdiu, t85d10, t55d0, false; dens = s.density)
            elseif tt <= t55d10
                tn10 = tt
            else
                tn10 = _em_tn10_iter(tt, dia0, d10, const_, pmsdil, pmsdiu, t85d10, t55d0, true; dens = s.density)
            end
            tn10 > tt && (tn10 = tt); tn10 < 0.1f0 && (tn10 = 0f0)
            rn = 1f0 - fpow(1f0 - (tt - tn10) / tt, 1f0 / fint)
            tem = t55d10          # SDI-in-effect gate (ut/morts.f:506-508), the missing CAP fix (#147/#156)
            density_on = !(tt <= tem || rn <= 0f0)               # RIP==RN gate (ut/morts.f:504-508)
            if tn10 >= 0.1f0
                # UTMRT distributes the density excess (or, when the self-thin is off, the background total).
                tokill = density_on ? max(tt - tn10, 0f0) : bg_tokill
                _varmrt!(killed, efftr, temwk2, s, s.variant, t, n, tokill)
            else
                # TN10<0.1: morts.f skips UTMRT and keeps WK2 of the trees (RN = 1, or the background rate).
                fill!(killed, 0f0)
                @inbounds for i in 1:n
                    pr = t.tpa[i]; pr <= 0f0 && continue
                    killed[i] = density_on ? min(pr * (1f0 - fpow(1f0 - min(rn, 1f0), fint)), pr) : _ut_bg_kill(s, t, i, fint, cur_year)
                end
            end
            # NO early exit on a background pass: morts.f runs the IPASS QMD-convergence test after every pass, and a
            # re-entry with D10=D10N can switch the density rate on (same mechanism as southern/mortality.jl, LS 18406903010661).
            # Post-mortality Reineke diameter d10n from the survivors (ut/morts.f:565-582, LZEIDE path).
            ttn = 0f0; sdr = 0f0; sd2sqn = 0f0
            for i in 1:n
                d = t.dbh[i]; pr = t.tpa[i] - killed[i]; pr <= 0f0 && continue
                d < dbhz && continue                            # ut/morts.f DO 30 gate
                bark = ut_bratio(s.coef.species, Int(t.species[i]), d)
                g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
                sd2sqn += pr * (d * d + (2f0 * d * g + g * g))
                zeide && (sdr += pr * fpow(d + g, 1.605f0)); ttn += pr
            end
            ttn <= 0f0 && break
            d10n = sdi_mean_dbh(zeide, sd2sqn, sdr, ttn)
            (ipass == 10 || abs(d10 - d10n) <= 0.1f0 || d10n <= dia0) && break   # the 10th pass keeps its input D10 (GO TO 35)
            d10 = d10n
        end
        msb_mortality!(killed, s, n, fint, 10f0, (sp, d, h) -> variant_bratio(s, sp, d, h), const_, d10, pmsdiu, dbhz)   # ut/morts.f:605-673
    end
    size_cap_mortality!(killed, s, n, fint, 10f0, (sp, d, h) -> variant_bratio(s, sp, d, h))      # ut/morts.f:674-691
    # BAMAX residual-BA cap (ut/morts.f BA-check + vbase/sdical.f:203-208). When the user did NOT set BAMAX,
    # live caps residual BA at BAMAX = SDIMAX·0.5454154·PMSDIU and scales all mortality up proportionally
    # (ADJFAC, iterated ≤100×) until residual BA ≤ BAMAX — the QMD≥10"/high-BA regime beyond the Zeide self-thin.
    # With UTMRT's small-tree-concentrated kill it removes little BA per tree ⇒ drives residual TPA far below the
    # uniform result (the mature over-max-SDI TPA fix). Inert (immediate break) when residual BA ≤ BAMAX.
    let
        bamax = s.control.ba_max > 0f0 ? s.control.ba_max : sdimax0 * 0.5454154f0 * pmsdiu   # sdical.f:204 BAMAX = XMAX·0.5454154·PMSDIU is set BEFORE :216 CLMAXDEN adjusts XMAX ⇒ pre-climate XMAX
        for _ in 1:100
            banew = 0f0; badead = 0f0
            @inbounds for i in 1:n
                d = t.dbh[i]; sp = Int(t.species[i])
                bark = ut_bratio(s.coef.species, sp, d)
                g = (t.diam_growth[i] / bark) * (fint / 10f0)          # G=(DG/BARK)*(FINT/10.0): DG is on the YR=10 basis in MORTS
                ba = 0.0054542f0 * fpow(d + g, 2f0)          # ut/morts.f:708 (D+G)**2. = powf
                banew  += ba * (t.tpa[i] - killed[i])
                badead += ba * killed[i]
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
    # FIXMORT (morts.f:781): forced-mortality override applied AFTER the BA-check, before the DM combine.
    # Dwarf-mistletoe mortality (mismrt.f): MAX-combine per-tree DM kill into killed[] (inert without DM ratings).
    # morts.f TPAMRT=TNEW: post-mortality (after the BAMAX cap) residual TPA, the reference for the next reset test.
    s.density.tpa_mort = sum(max(0f0, t.tpa[i] - killed[i]) for i in 1:n; init = 0f0)
    @label morts45
    # Climate-FVS mortality (ut/morts.f:769 CALL CLMORTS — after TPAMRT, before FIXMORT), THISYR = IY(ICYC)+FINT/2.
    dbg_any(s) && _tr_clmorts_off(s)
    (s.climate !== nothing && s.climate.active) &&
        apply_climate_mort!(s, killed, Float32(current_cycle_year(s)) + fint / 2f0, fint)
    apply_fixmort!(s, killed, n, fint)
    _ie_mis_variant(s.variant) && ie_dm_mortality_combine!(killed, s, fint, n)
    book_snags && book_mortality_snags!(s, killed, n, fint)
    @inbounds for i in 1:n; t.tpa[i] = max(0f0, t.tpa[i] - killed[i]); end
    return s
end
