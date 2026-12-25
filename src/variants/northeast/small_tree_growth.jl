# =============================================================================
# small_tree_growth.jl (northeast) — NE small-tree (regen) growth (ne/regent.f)
#
# Trees below XMAX = 5" DBH grow by a HEIGHT-driven model that OVERRIDES the
# large-tree DGF/HTGF, blended with the large-tree prediction over [XMIN=1.5, 5].
# Runs after height_growth!+diameter_growth!, before mortality (grincr.f order).
#
# Height: NC-128 increment (ne_htcalc_incr, 10-yr) × CON × SCALE × HGADJ × XRHGRO,
#   then the SAME BAL+relative-height modifier as the large-tree HTGF but WITHOUT
#   the ·0.8 (GMOD = 1−(1−bal)(1−relht)), then blended with the large-tree HTG by
#   xwt, ±10% random (BACHLO when DGSD≥1), size-capped (regent.f:184-281).
# Diameter: Wykoff HT→DBH inverse at the new vs old height (DKK−DK), DDS-scaled,
#   blended with the large-tree DG, DIAM-floored, DGBND-capped (regent.f:284-390).
#
# NE constants (regent.f:96-99): REGYR=10, XMIN=1.5, XMAX=5, DGMAX=5, HGADJ=1.
# CON = RHCON·exp(HCOR); RHCON=1 (no RCOR2 keyword) and the small-tree height
# calibration HCOR is 0 for net01 (the .tre carries measured DG, not measured HTG,
# so the regent.f:431-558 ratio estimator never accumulates) ⇒ CON=1.
# =============================================================================

const NE_REGENT_XMIN = 1.5f0
const NE_REGENT_XMAX = 5f0
const NE_REGENT_REGYR = 10f0
const NE_REGENT_YR = 10f0
const NE_REGENT_DGMAX = 5f0

function small_tree_growth!(s::StandState, stash, ::Northeast; fint::Float32 = 10f0)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    regent_diam = sd[:regent_min_diam]
    b3_dg = sd[:dg_b3]                 # BALMOD uses the DG b3 (same as height_growth!)
    sizcap = s.control.sp_size_cap
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    avh = p.avg_height
    ebau = zeros(Float32, 50); ne_badist!(ebau, s)   # cycle-start BAL basis
    species_sort!(s)
    trip = stash !== nothing
    nrec = trip ? 3 : 1
    scale  = fint / NE_REGENT_REGYR    # FNT/REGYR (=1 at FINT=10)
    scale2 = NE_REGENT_YR / fint       # YR/FNT — convert the FNT-yr small-tree DG to the 10-yr basis
    random_on = s.control.dg_stddev_bound >= 1f0   # DGSD (default 2) ⇒ ±10% random
    cur_year = current_cycle_year(s)
    wyk = regent_wykoff_ctx(s)         # NOHTDREG Wykoff small-tree branch inputs (nothing by default)
    @inbounds for sp in 1:nspecies(s.variant)
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]
        htmax = ne_htcalc_htmax(sp, si)
        dgmx = NE_REGENT_DGMAX * scale
        # CON = RHCON·exp(HCOR) (regent.f:147); RHCON=1 default, =RCOR2 when LRCOR2 on (regent.f:624-626).
        rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
        con = rhcon * fexp(c.htg_cor_small[sp])          # regent.f:147 CON=RHCON*EXP(HCOR) → glibc expf (Julia exp is 1 ULP off: HCOR 3D3E0D0C ⇒ 3F86143B vs live 3F86143C)
        xrhgro = active_multiplier(s.control, :regh, sp, cur_year)
        xrdgro = active_multiplier(s.control, :regd, sp, cur_year)
        for k3 in i1:i2
            i = ind1[k3]
            d = t.dbh[i]
            (d >= NE_REGENT_XMAX || t.tpa[i] <= 0f0) && continue
            h = t.height[i]
            # small-tree height increment (HGADJ=1)
            if htmax - h <= 1f0
                htgr_s = 0.1f0
            else
                aget = ne_htcalc_age(sp, si, h)
                htg1 = ne_htcalc_incr(sp, si, aget)
                htgr_s = htg1 * con * scale * xrhgro
            end
            # BAL + relative-height modifier (regent.f:232-238; NO ·0.8, unlike large-tree HTGF)
            gmod = ne_balmod(b3_dg[sp], ebau, d)
            relht = avh > 0f0 ? min(h / avh, 1f0) : 0f0
            gmod = 1f0 - (1f0 - gmod) * (1f0 - relht)
            htgr_s = max(htgr_s * gmod, 0.1f0)
            xwt = d <= NE_REGENT_XMIN ? 0f0 : (d - NE_REGENT_XMIN) / (NE_REGENT_XMAX - NE_REGENT_XMIN)
            # HTG(K) of the record being grown (regent.f label 2 re-runs the blend per triple): a copy's is HTGF's TEMHTG
            # capped against its future slot (htgf_triple_cap!), not the central's capped HTG(I)
            lh0 = t.ht_growth[i]
            lhU = (trip && stash.htg_copy[i]) ? stash.htgU[i] : lh0; lhL = (trip && stash.htg_copy[i]) ? stash.htgL[i] : lh0
            dgk = t.diam_growth[i]   # large-tree DG (inside-bark) to blend toward
            # regent.f:373 blends the small-tree DG with the PER-TRIPLE large-tree DG: central uses DG(I),
            # upper uses DG(ITRIPU)=stash.dgU, lower uses DG(ITRIPL)=stash.dgL (the FRU/FRL serial-corr
            # records DGDRIV set). Capture them before the l-loop overwrites the stash slots.
            dgkU = trip ? stash.dgU[i] : dgk
            dgkL = trip ? stash.dgL[i] : dgk
            # jl's diameter_growth! already FINT-scaled the large-tree DG (_bound_scale ×sfint/YR), but
            # regent.f:352-354 blends the 10-YR large-tree DG and converts the RESULT to FINT in GRADD.
            # Un-scale these back to the 10-yr basis (inverse of the sfint/YR DDS transform, = the same
            # scale2 transform used for dgsm at line ~104) so the blend is on a consistent 10-yr basis and
            # the FINT re-conversion below applies ONCE. No-op at the native cycle (FINT=YR ⇒ scale2=1),
            # so native NE (regen + all fixtures) stays BIT-EXACT; fixes the ~5" cohort double-scaling that
            # under-grew NE at non-native FINT (dense_d5: small-tree DIB-incr 0.5 vs live 0.81).
            if fint != NE_REGENT_YR
                bk0 = bark_ratio(c.bark_a, c.bark_b, sp, d); dib0 = d * bk0
                un10(g) = g > 0f0 ? sqrt(dib0 * dib0 + g * (2f0 * dib0 + g) * scale2) - dib0 : g
                dgk = un10(dgk); dgkU = un10(dgkU); dgkL = un10(dgkL)
            end
            for l in 0:(nrec - 1)
                htgr = max(htgr_s * (1f0 - xwt) + xwt * (l == 0 ? lh0 : (l == 1 ? lhU : lhL)), 0.1f0)   # ne/regent.f XWT blend
                dgk_l = l == 0 ? dgk : (l == 1 ? dgkU : dgkL)
                ran = 0f0
                if random_on
                    while true
                        ran = bachlo(s.rng, 0f0, 1f0)
                        (-1f0 <= ran <= 1f0) && break
                    end
                end
                htg = max(htgr + ran * 0.1f0 * htgr, 0.1f0)
                (h + htg) > sizcap[sp, 4] && (htg = max(sizcap[sp, 4] - h, 0.1f0))
                # diameter increment: Wykoff HT→DBH inverse (DKK−DK), DDS-scaled, blended
                hk = h + htg
                direct = -1f0                            # DBH(K) assigned directly (HK≤4.5), else −1
                if hk <= 4.5f0
                    # ne/regent.f:290-293: DG(K)=0.0; DBH(K)=D+0.001*HK — REGENT sets the DBH itself, BEFORE MORTS/TRIPLE (grincr.f
                    # REGENT :449 → MORTS :535), so MORTS' SDQ0/SD2SQ see D+0.001·HK with G=0 (measured CS 66519757010661).
                    dg = 0f0; direct = d + 0.001f0 * hk
                else
                    bark = bark_ratio(c.bark_a, c.bark_b, sp, d)
                    w = regent_wykoff_dk(wyk, sp, d, h, hk)   # NOHTDREG-calibrated: Wykoff (ne/regent.f Wykoff block + LHTDRG/IABFLG gate)
                    dkk = w === nothing ? _htdbh_dbh(sd, sp, hk, Int(p.forest_idx); db_floor = true, isne = true) : w[2]
                    dk  = w === nothing ? (h <= 4.5f0 ? d : _htdbh_dbh(sd, sp, h, Int(p.forest_idx); db_floor = true, isne = true)) : w[1]
                    if dk < 0f0 || dkk < 0f0
                        dg = htg * 0.2f0 * bark * xrdgro      # regent.f:359 degenerate fallback
                        dgsm = dg
                    else
                        dgsm = (dkk - dk) * bark * xrdgro
                        dgsm < 0f0 && (dgsm = 0f0)
                        dds = dgsm * (2f0 * bark * d + dgsm) * scale2
                        dgsm = sqrt(fpow(d * bark, 2f0) + dds) - bark * d   # ne/regent.f:365 (D*BARK)**2.0 — powf in the NE build (regent.o calls powf), not x*x
                        dgsm < 0f0 && (dgsm = 0f0)
                    end
                    dggr = dgsm * (1f0 - xwt) + xwt * dgk_l   # blend with PER-TRIPLE large-tree DG (regent.f:373)
                    dg = max(dggr, 0.1f0)
                    dg > dgmx && (dg = dgmx)
                    (d + dg) < regent_diam[sp] && (dg = regent_diam[sp] - d)   # DIAM budwidth floor
                end
                dg = dg_bound(nothing, nothing, sp, (direct >= 0f0 ? direct : d), dg, sizcap)   # DGBND = SIZCAP-only for NE
                # GRADD re-expand the 10-yr basis to the FINT cycle (identity at FINT=10=YR)
                if fint != NE_REGENT_YR && dg > 0f0
                    bk = bark_ratio(c.bark_a, c.bark_b, sp, d); dib = d * bk
                    dds_e = dg * (2f0 * dib + dg) * (fint / NE_REGENT_YR)
                    dg = sqrt(dib * dib + dds_e) - dib
                end
                if l == 0
                    t.diam_growth[i] = dg; t.ht_growth[i] = htg
                    if direct >= 0f0
                        t.dbh[i] = direct
                        trip && (stash.dbh0[i] = d)      # the copies' DBH(K) stays the pre-REGENT D (dgdriv.f set it)
                    end
                elseif l == 1
                    stash.dgU[i] = dg; stash.htgU[i] = htg; stash.is_small[i] = true
                    direct >= 0f0 && (stash.dbhU[i] = direct)
                else
                    stash.dgL[i] = dg; stash.htgL[i] = htg
                    direct >= 0f0 && (stash.dbhL[i] = direct)
                end
            end
        end
    end
    return s
end
