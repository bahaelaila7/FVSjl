# =============================================================================
# small_tree_growth.jl (centralstates) — CS small-tree (regen) growth (cs/regent.f)
#
# Same SHAPE as NE's REGENT (height-driven model overriding the large-tree DGF/HTGF,
# blended over [XMIN, XMAX]), with the CS specifics from the cs/regent.f vs ne/regent.f
# diff:
#   * XMIN = 3.0 (NE 1.5) — the lower end of the blend range.
#   * the BAL modifier is CS's `cs_balmod` (BAL/BA form), not NE's exp(−b3·BAL).
#   * the HTCALC curve uses MAPCS (IVAR=2) via cs_htcalc_* (shared LTBHEC).
#   * the budwidth DIAM floor = SNDBAL = the htdbh_db column (cs/regent.f:340/384).
# REGYR=10, XMAX=5, DGMAX=5 (same as NE).
# =============================================================================

const CS_REGENT_XMIN = 3.0f0
const CS_REGENT_XMAX = 5f0
const CS_REGENT_REGYR = 10f0
const CS_REGENT_YR = 10f0
const CS_REGENT_DGMAX = 5f0

function small_tree_growth!(s::StandState, stash, ::CentralStates; fint::Float32 = 10f0)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    regent_diam = sd[:htdbh_db]                     # DIAM budwidth floor (= SNDBAL)
    b1 = sd[:balmod_b1]; b2 = sd[:balmod_b2]; b3 = sd[:balmod_b3]
    sizcap = s.control.sp_size_cap
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    ba = p.basal_area
    avh = p.avg_height
    species_sort!(s)
    trip = stash !== nothing
    nrec = trip ? 3 : 1
    scale  = fint / CS_REGENT_REGYR                 # FNT/REGYR (=1 at FINT=10)
    scale2 = CS_REGENT_YR / fint                    # YR/FNT
    random_on = s.control.dg_stddev_bound >= 1f0
    cur_year = current_cycle_year(s)
    wyk = regent_wykoff_ctx(s)         # NOHTDREG Wykoff small-tree branch inputs (nothing by default)
    @inbounds for sp in 1:nspecies(s.variant)
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]
        htmax = cs_htcalc_htmax(sp, si)
        dgmx = CS_REGENT_DGMAX * scale
        # CON = RHCON·exp(HCOR) (regent.f:147); RHCON=1 default, =RCOR2 when LRCOR2 on (regent.f:624-626).
        rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
        con = rhcon * fexp(c.htg_cor_small[sp])          # regent.f:147 CON=RHCON*EXP(HCOR) → glibc expf (Julia exp is 1 ULP off: HCOR 3D3E0D0C ⇒ 3F86143B vs live 3F86143C)
        xrhgro = active_multiplier(s.control, :regh, sp, cur_year)
        xrdgro = active_multiplier(s.control, :regd, sp, cur_year)
        for k3 in i1:i2
            i = ind1[k3]
            d = t.dbh[i]
            (d >= CS_REGENT_XMAX || t.tpa[i] <= 0f0) && continue
            h = t.height[i]
            if htmax - h <= 1f0
                htgr_s = 0.1f0
            else
                aget = cs_htcalc_age(sp, si, h)
                htg1 = cs_htcalc_incr(sp, si, aget)
                htgr_s = htg1 * con * scale * xrhgro
            end
            # BAL + relative-height modifier (cs/regent.f: NO ·0.8, unlike the large-tree HTGF)
            bal = (1f0 - t.crown_ratio[i] / 100f0) * ba
            gmod = cs_balmod(b1[sp], b2[sp], b3[sp], bal, ba, d)
            relht = avh > 0f0 ? min(h / avh, 1f0) : 0f0
            gmod = 1f0 - (1f0 - gmod) * (1f0 - relht)
            htgr_s = max(htgr_s * gmod, 0.1f0)
            xwt = d <= CS_REGENT_XMIN ? 0f0 : (d - CS_REGENT_XMIN) / (CS_REGENT_XMAX - CS_REGENT_XMIN)
            # HTG(K) of the record being grown (regent.f label 2 re-runs the blend per triple): a copy's is HTGF's TEMHTG
            # capped against its future slot (htgf_triple_cap!), not the central's capped HTG(I)
            lh0 = t.ht_growth[i]
            lhU = (trip && stash.htg_copy[i]) ? stash.htgU[i] : lh0; lhL = (trip && stash.htg_copy[i]) ? stash.htgL[i] : lh0
            dgk = t.diam_growth[i]
            dgkU = trip ? stash.dgU[i] : dgk
            dgkL = trip ? stash.dgL[i] : dgk
            # diameter_growth! already FINT-scaled the large-tree DG (_bound_scale ×sfint/YR), but regent.f
            # blends the 10-YR large-tree DG and converts the RESULT to FINT in GRADD. Un-scale back to 10-yr
            # before the blend (inverse of the sfint/YR DDS transform = the scale2 transform used for dgsm) so
            # the blend is 10-yr-consistent and the FINT re-conversion below applies ONCE. No-op at native
            # (FINT=YR ⇒ scale2=1) ⇒ native CS bit-exact; fixes the ~3-5" cohort double-scale that under-grew
            # CS at non-native FINT (same bug as NE, fixed identically). See NE small_tree_growth.jl.
            if fint != CS_REGENT_YR
                bk0 = bark_ratio(c.bark_a, c.bark_b, sp, d); dib0 = d * bk0
                un10(g) = g > 0f0 ? sqrt(dib0 * dib0 + g * (2f0 * dib0 + g) * scale2) - dib0 : g
                dgk = un10(dgk); dgkU = un10(dgkU); dgkL = un10(dgkL)
            end
            for l in 0:(nrec - 1)
                htgr = max(htgr_s * (1f0 - xwt) + xwt * (l == 0 ? lh0 : (l == 1 ? lhU : lhL)), 0.1f0)   # cs/regent.f XWT blend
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
                hk = h + htg
                direct = -1f0                            # DBH(K) assigned directly (HK≤4.5), else −1
                if hk <= 4.5f0
                    # cs/regent.f:291-294: DG(K)=0.0; DBH(K)=D+0.001*HK — REGENT sets the DBH itself, BEFORE MORTS/TRIPLE (grincr.f
                    # REGENT :449 → MORTS :535), so MORTS' SDQ0/SD2SQ see D+0.001·HK with G=0 (measured CS 66519757010661).
                    dg = 0f0; direct = d + 0.001f0 * hk
                else
                    bark = bark_ratio(c.bark_a, c.bark_b, sp, d)
                    w = regent_wykoff_dk(wyk, sp, d, h, hk)   # NOHTDREG-calibrated: Wykoff (ce/regent.f Wykoff block + LHTDRG/IABFLG gate)
                    dkk = w === nothing ? _htdbh_dbh(sd, sp, hk, Int(p.forest_idx); db_floor = true) : w[2]
                    dk  = w === nothing ? (h <= 4.5f0 ? d : _htdbh_dbh(sd, sp, h, Int(p.forest_idx); db_floor = true)) : w[1]
                    if dk < 0f0 || dkk < 0f0
                        dg = htg * 0.2f0 * bark * xrdgro
                    else
                        dgsm = (dkk - dk) * bark * xrdgro
                        dgsm < 0f0 && (dgsm = 0f0)
                        dds = dgsm * (2f0 * bark * d + dgsm) * scale2
                        dgsm = sqrt(fpow(d * bark, 2f0) + dds) - bark * d   # cs/regent.f:366 (D*BARK)**2.0 — powf in the CS build (regent.o calls powf), not x*x
                        dgsm < 0f0 && (dgsm = 0f0)
                        dggr = dgsm * (1f0 - xwt) + xwt * dgk_l
                        dg = max(dggr, 0.1f0)
                        dg > dgmx && (dg = dgmx)
                        (d + dg) < regent_diam[sp] && (dg = regent_diam[sp] - d)
                    end
                end
                dg = dg_bound(nothing, nothing, sp, (direct >= 0f0 ? direct : d), dg, sizcap)
                if fint != CS_REGENT_YR && dg > 0f0
                    bk = bark_ratio(c.bark_a, c.bark_b, sp, d); dib = d * bk
                    dds_e = dg * (2f0 * dib + dg) * (fint / CS_REGENT_YR)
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
