# =============================================================================
# small_tree_growth.jl (lakestates) — LS small-tree (regen) growth (ls/regent.f)
#
# Same SHAPE as NE/CS REGENT (height-driven model overriding the large-tree DGF/HTGF,
# blended over [XMIN, XMAX]). ls/regent.f == cs/regent.f EXCEPT the two variant hooks:
#   * the HTCALC curve uses MAPLS (IVAR=1) — the shared LTBHEC via `_ls_htcoef`;
#   * the competition modifier is `ls_balmod(sp, D, BA, RMSQD)` (ls/balmod.f:109), not cs_balmod.
# XMIN=3.0, XMAX=5.0, DGMAX=5.0, REGYR=10, YR=10 (all identical to CS/NE); DIAM budwidth
# floor = SNDBAL (htdbh_db). See centralstates/small_tree_growth.jl for the shared logic notes.
# =============================================================================
const LS_REGENT_XMIN = 3.0f0
const LS_REGENT_XMAX = 5f0
const LS_REGENT_REGYR = 10f0
const LS_REGENT_YR = 10f0
const LS_REGENT_DGMAX = 5f0
function small_tree_growth!(s::StandState, stash, ::LakeStates; fint::Float32 = 10f0)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    regent_diam = sd[:htdbh_db]                     # DIAM budwidth floor (= SNDBAL)
    mapls = sd[:htcalc_mapls]
    check = sd[:balmod_check]; b1 = sd[:balmod_b1]; b2 = sd[:balmod_b2]; b3 = sd[:balmod_b3]
    b4 = sd[:balmod_b4]; c1 = sd[:balmod_c1]; c2 = sd[:balmod_c2]; bamax1 = sd[:balmod_bamax1]
    sizcap = s.control.sp_size_cap
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    ba = p.basal_area
    avh = p.avg_height; rmsqd = p.qmd                # RMSQD of the last DENSE (dense.f:250) — see LS height_growth!
    tr = dbg(s, "REGENT")                             # regent.f DBCHK
    tr && rg_head(s, s.variant, 0f0, 0f0, fint)
    species_sort!(s)
    trip = stash !== nothing
    nrec = trip ? 3 : 1
    scale  = fint / LS_REGENT_REGYR                 # FNT/REGYR (=1 at FINT=10)
    scale2 = LS_REGENT_YR / fint                    # YR/FNT
    random_on = s.control.dg_stddev_bound >= 1f0
    cur_year = current_cycle_year(s)
    HD = dbg(s, "HTDBH")
    wyk = regent_wykoff_ctx(s)         # NOHTDREG Wykoff small-tree branch inputs (nothing by default)
    @inbounds for sp in 1:nspecies(s.variant)
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]
        coef = _ls_htcoef(mapls, sp)
        htmax = _ls_htmax(coef, si)
        dgmx = LS_REGENT_DGMAX * scale
        # CON = RHCON·exp(HCOR) (regent.f:147); RHCON=1 default, =RCOR2 when LRCOR2 on (regent.f:624-626).
        rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0
        con = rhcon * fexp(c.htg_cor_small[sp])          # ls/regent.f:147 CON=RHCON*EXP(HCOR) → expf
        xrhgro = active_multiplier(s.control, :regh, sp, cur_year)
        xrdgro = active_multiplier(s.control, :regd, sp, cur_year)
        for k3 in i1:i2
            i = ind1[k3]
            d = t.dbh[i]
            (d >= LS_REGENT_XMAX || t.tpa[i] <= 0f0) && continue
            h = t.height[i]
            htg1 = 0f0
            if htmax - h <= 1f0
                htgr_s = 0.1f0
            else
                aget = _ls_age(coef, si, h)
                htg1 = _ls_incr(coef, si, aget)
                htgr_s = htg1 * con * scale * xrhgro
            end
            # LS balmod + relative-height modifier (ls/regent.f: NO ·0.8, unlike the large-tree HTGF)
            gmod = ls_balmod(sp, d, ba, rmsqd, check, b1, b2, b3, b4, c1, c2, bamax1)
            gmod0 = gmod; relht = avh > 0f0 ? min(h / avh, 1f0) : 0f0
            gmod = 1f0 - (1f0 - gmod) * (1f0 - relht)
            htgr_m = htgr_s * gmod                   # HTGR before its floor, for the trace
            htgr_s = max(htgr_m, 0.1f0)
            xwt = d <= LS_REGENT_XMIN ? 0f0 : (d - LS_REGENT_XMIN) / (LS_REGENT_XMAX - LS_REGENT_XMIN)
            # HTG(K) of the record being grown (regent.f label 2 re-runs the blend per triple): a copy's is HTGF's TEMHTG
            # capped against its future slot (htgf_triple_cap!), not the central's capped HTG(I)
            lh0 = t.ht_growth[i]
            lhU = (trip && stash.htg_copy[i]) ? stash.htgU[i] : lh0; lhL = (trip && stash.htg_copy[i]) ? stash.htgL[i] : lh0
            dgk = t.diam_growth[i]
            dgkU = trip ? stash.dgU[i] : dgk
            dgkL = trip ? stash.dgL[i] : dgk
            for l in 0:(nrec - 1)
                k = l == 0 ? i : t.n + 2i - 2 + l
                if tr
                    east_rg_site!(s, i, sp, d, h, htmax - h <= 1f0, htg1, fint, scale, scale2, ba)
                    east_rg_bal!(s, i, sp, d, h, avh, gmod0, gmod, htgr_m)
                    rpt(s, _EA_9982, xwt, htgr_s, l == 0 ? lh0 : l == 1 ? lhU : lhL, i, k)
                end
                htgr = max(htgr_s * (1f0 - xwt) + xwt * (l == 0 ? lh0 : (l == 1 ? lhU : lhL)), 0.1f0)   # ls/regent.f XWT blend
                dgk_l = l == 0 ? dgk : (l == 1 ? dgkU : dgkL)
                ran = 0f0
                if random_on
                    while true
                        ran = bachlo(s.rng, 0f0, 1f0)
                        (-1f0 <= ran <= 1f0) && break
                    end
                end
                htg = max(htgr + ran * 0.1f0 * htgr, 0.1f0)
                tr && rpt(s, _EA_9985, htgr + ran * 0.1f0 * htgr, htg, i, k, false)
                (h + htg) > sizcap[sp, 4] && (htg = max(sizcap[sp, 4] - h, 0.1f0))
                hk = h + htg
                tr && hk > 4.5f0 && east_rg_dk!(s, i, k, sp, d, h, htg, d, 0f0, xrdgro, scale2; dgk = dgk_l, xwt)
                direct = -1f0                            # DBH(K) assigned directly (HK≤4.5), else −1
                if hk <= 4.5f0
                    # ls/regent.f:292-295: DG(K)=0.0; DBH(K)=D+0.001*HK — REGENT sets the DBH itself, BEFORE MORTS/TRIPLE (grincr.f
                    # REGENT :449 → MORTS :535), so MORTS' SDQ0/SD2SQ see D+0.001·HK with G=0 (measured CS 66519757010661).
                    dg = 0f0; direct = d + 0.001f0 * hk
                else
                    bark = bark_ratio(c.bark_a, c.bark_b, sp, d)
                    w = regent_wykoff_dk(wyk, sp, d, h, hk)   # NOHTDREG-calibrated: Wykoff (la/regent.f Wykoff block + LHTDRG/IABFLG gate)
                    HD && !tr && w === nothing && dbg_htdbh_dk(s, sp, h, hk)
                    dkk = w === nothing ? _htdbh_dbh(sd, sp, hk, Int(p.forest_idx); db_floor = true) : w[2]
                    dk  = w === nothing ? (h <= 4.5f0 ? d : _htdbh_dbh(sd, sp, h, Int(p.forest_idx); db_floor = true)) : w[1]
                    if dk < 0f0 || dkk < 0f0
                        dg = htg * 0.2f0 * bark * xrdgro
                    else
                        dgsm = (dkk - dk) * bark * xrdgro
                        dgsm < 0f0 && (dgsm = 0f0)
                        dds = dgsm * (2f0 * bark * d + dgsm) * scale2
                        dgsm = sqrt(fpow(d * bark, 2f0) + dds) - bark * d   # ls/regent.f:367 (D*BARK)**2.0 — powf in the LS build (regent.o calls powf)
                        dgsm < 0f0 && (dgsm = 0f0)
                        dggr = dgsm * (1f0 - xwt) + xwt * dgk_l
                        dg = max(dggr, 0.1f0)
                    end
                    dg < 0f0 && (dg = 0.1f0); dg > dgmx && (dg = dgmx)   # ls/regent.f:381-382 after BOTH branches
                    (d + dg) < regent_diam[sp] && (dg = regent_diam[sp] - d)
                end
                dg = dg_bound(nothing, nothing, sp, (direct >= 0f0 ? direct : d), dg, sizcap)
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
                tr && east_rg_end!(s, i, sp, h, dg)
            end
        end
    end
    tr && rpt(s, _RG_9995, dbg_icyc(s))
    return s
end
