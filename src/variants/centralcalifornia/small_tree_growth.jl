# =============================================================================
# small_tree_growth.jl (centralcalifornia) — CA small-tree growth (ca/regent.f + smhtgf.f). Chunk 6.
#
# Height-first small-tree model: SMHTGF gives a 5-yr height increment (5 MAPSP groups — pines, firs+DF,
# black oak, tanoak, coast redwood); ×SCALE(=FINT/REGYR) → FINT-yr HTGR, + ZZRAN·0.1 stochastic (DGSD≥1),
# blended with the large-tree HTG by XWT=(D−XMN)/(XMX−XMN). DBH is derived from the HEIGHT crossing 4.5':
# DK=htdbh⁻¹(H+HTG), DKK=htdbh⁻¹(H); DG = ((DK−DKK)·bark → DDS) blended with the large-tree DG by
# XDWT=(D−1.5)/1.5. Only D<DGMIN gets small-tree DG; D≥XMAX skips regent (keeps large-tree HTG/DG).
# =============================================================================

const CA_RG_XMAX  = Float32[fill(4.0f0,22); 10.0f0; fill(4.0f0,26); 10.0f0]   # ca/regent.f DATA XMAX (22*4,10,26*4,10)
const CA_RG_XMIN  = fill(2.0f0, 50)                                            # DATA XMIN/MAXSP*2.0/
const CA_RG_DGMIN = Float32[fill(3.0f0,22); 7.0f0; fill(3.0f0,26); 7.0f0]     # DATA DGMIN (22*3,7,26*3,7)
const CA_RG_REGYR = 5.0f0
const CA_RG_DIAM = Float32[
    0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.5, 0.5,0.4,0.5,0.5,0.5,0.5,0.3,0.5,0.5,0.5,
    0.3,0.3,0.3,0.3,0.3,0.2,0.2,0.2,0.2,0.2, 0.2,0.2,0.2,0.2,0.3,0.1,0.1,0.2,0.1,0.3,
    0.4,0.2,0.2,0.1,0.1,0.1,0.2,0.2,0.2,0.3]
# ca/smhtgf.f DATA SPADJF + MAPSP (50 sp → 5 height groups: 1=pines 2=firs+DF 3=blackoak 4=tanoak 5=redwood).
const CA_SMH_SPADJF = Float32[
    1.0,1.0,0.9,1.1,1.1,1.1,1.1,0.8,0.9,0.9, 1.0,1.0,1.0,1.0,1.0,1.1,1.1,1.0,1.1,0.9,
    1.0,0.9,1.0,0.8,1.0,1.1,0.9,1.1,1.1,1.0, 1.1,1.0,1.1,1.0,1.0,1.0,1.0,1.0,1.0,1.0,
    1.1,1.0,1.1,1.2,1.2,1.1,0.8,1.0,1.0,1.0]
const CA_SMH_MAPSP = Int[
    2,2,2,2,2,2,2,2,2,1, 1,1,1,1,1,1,1,1,1,1, 1,2,5,2,1,3,3,3,3,3,
    3,3,3,4,3,3,4,3,4,3, 3,4,3,3,3,3,2,4,3,5]

# ca/smhtgf.f — 5-yr small-tree height increment. `cr` = ICR/10 (0–9.5, as regent passes it).
function ca_smhtgf(sp::Int, d::Float32, h::Float32, cr::Float32, ba::Float32, bal::Float32,
                   si::Float32, relht::Float32)::Float32
    factor = CA_SMH_SPADJF[sp] * (0.80f0 + 0.004f0*(si - 50f0))
    tembal = bal < 5f0 ? 5f0 : bal
    grp = CA_SMH_MAPSP[sp]
    local htgr::Float32
    # EXP/ALOG/** of REAL*4 are glibc expf/logf/powf in the gfortran build (fexp/flog/fpow), and SMHMOD is formed
    # first (smhtgf.f:152-155: SMHMOD=1.016605*CRMOD*RHMOD; HTGR=DOMHTGR*SMHMOD).
    if grp == 1                                     # pines
        htgr = fexp(0.7452f0 - 0.003271f0*bal - 0.1632f0*cr + 0.0217f0*cr*cr + 0.00536f0*si) * factor * 1.75f0
    elseif grp == 2                                 # firs incl. Douglas-fir
        domhtgr = 5f0*(2.2227f0 + 0.4314f0*si)/(29.0f0 - 0.05f0*si)
        crr = cr/10f0
        crmod = 1f0 - fexp(-4.26558f0*crr)
        rhmod = fexp(2.54119f0*(fpow(relht, 0.250537f0) - 1f0))
        smhmod = 1.016605f0*crmod*rhmod
        htgr = domhtgr * smhmod
    elseif grp == 3                                 # black oak
        htgr = fexp(3.817f0 - 0.7829f0*flog(tembal)) * factor
    elseif grp == 4                                 # tanoak
        htgr = fexp(3.385f0 - 0.5898f0*flog(tembal)) * factor
    else                                            # coast redwood
        htmax = 2.242202f0*si
        if htmax - h <= 1f0
            htgr = 0f0
        else
            age1 = 1f0/-0.010742f0 * flog(1f0 - fpow(h/2.242202f0/si, 1f0/0.919076f0))
            age2 = age1 + 5f0
            h1 = 2.242202f0*si*fpow(1f0-fexp(-0.010742f0*age1), 0.919076f0)
            h2 = 2.242202f0*si*fpow(1f0-fexp(-0.010742f0*age2), 0.919076f0)
            htgr = h2 - h1
        end
    end
    htgr < 0.1f0 && (htgr = 0.1f0)
    return htgr
end

# ca/dgbnd.f — size-cap DG bound only (no exp-DGMAX, unlike WC).
@inline function ca_dgbnd(sp::Int, dbh::Float32, ddg::Float32, sizcap1::Float32, sizcap3::Float32)::Float32
    if (dbh + ddg) > sizcap1 && sizcap3 < 1.5f0
        ddg = sizcap1 - dbh
        ddg < 0.01f0 && (ddg = 0.01f0)
    end
    return ddg
end

function small_tree_growth!(s::StandState, stash, ::CentralCalifornia; fint::Float32 = 10.0f0)
    p, t, c = s.plot, s.trees, s.calib
    n = t.n; tr = dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    n == 0 && (tr && rpt(s, _RG_9995, dbg_icyc(s)); return s)
    sd = s.coef.species
    tr && ca_rg_scale!(s, fint, 10f0)
    # AVH = the COMMON AVHT40 of the last DENSE (cycle start: CRATET's IND at cycle 0, gradd.f:186's after)
    avh = p.avg_height; ba = p.basal_area; dgsd = s.control.dg_sd
    scale = fint / CA_RG_REGYR                       # SCALE = FNT/REGYR (non-estab FNT=FINT)
    scale2 = htg_period(s.variant) / fint            # SCALE2 = YR/FNT
    yr_now = current_cycle_year(s)                   # ca/regent.f:113-114 MULTS(3/6, IY(ICYC))
    # Tripled copies (ca/regent.f:351-356): with LTRIP each record I is followed by its two copies K=ITRN+2I−2+L
    # (L=1,2), each rerunning labels 2-23 — a FRESH ZZRAN draw, the XWT blend with the copy's own large-tree HTG(K),
    # SIZCAP, and for D<DGMIN its own DG(K) (blended with the copy's DGDRIV DG) / DBH(K)=D+0.001·HK. H and D stay
    # record I's; DBH(K)=DBH(I) (dgdriv.f:258/266). The copies live in the tripling stash.
    trip = stash !== nothing && !isempty(stash.dgU)
    # ca/regent.f:140-154 is SPECIES-MAJOR (DO 30 ISPC … I=IND1(I3)); the per-tree ZZRAN draw must follow it.
    @inbounds for i in species_major_order(s)
        sp = Int(t.species[i]); d = t.dbh[i]
        (d >= CA_RG_XMAX[sp] || t.tpa[i] <= 0f0) && continue
        h = t.height[i]
        cr = Float32(t.crown_pct[i]) / 10f0          # ca/regent.f CR = ICR/10
        bal = ((100f0 - t.crown_ratio[i]) / 100f0) * ba   # PCT (stand BA percentile) lives in crown_ratio
        relht = avh <= 0f0 ? 1f0 : h/avh
        relht > 1.05f0 && (relht = 1.05f0)
        si = p.sp_site_index[sp]
        bark = wc_bratio(sd[:bark1][sp], sd[:bark2][sp], Int(sd[:bark_imap][sp]), d)
        con = _rhcon(s, sp) * fexp(c.htg_cor_small[sp])   # RHCON·EXP(HCOR)
        xrhgro = active_multiplier(s.control, :regh, sp, yr_now)   # XRHGRO=XRHMLT(ISPC) (REGHMULT)
        xrdgro = active_multiplier(s.control, :regd, sp, yr_now)   # XRDGRO=XRDMLT(ISPC) (REGDMULT)
        htgrr = ca_smhtgf(sp, d, h, cr, ba, bal, si, relht)
        xmn = CA_RG_XMIN[sp]; xmx = CA_RG_XMAX[sp]
        xwt = d <= xmn ? 0f0 : (d - xmn)/(xmx - xmn)
        cap = s.control.sp_size_cap[sp, 4]
        large_htg = t.ht_growth[i]; dg_main = t.diam_growth[i]
        tr && ca_smhtgf_trace!(s, sp, d, h, cr, ba, bal, si, relht, htgrr, false)
        for l in 0:(trip ? 2 : 0)
            lthg = l == 0 ? large_htg : (stash.htg_copy[i] ? (l == 1 ? stash.htgU[i] : stash.htgL[i]) : large_htg)
            dglt = l == 0 ? dg_main : (l == 1 ? stash.dgU[i] : stash.dgL[i])
            htgr = htgrr * con                       # label 2
            zzran = 0f0
            if dgsd >= 1f0                           # label 3
                while true
                    zzran = bachlo(s.rng, 0f0, 1f0)
                    (zzran <= 0.5f0 && zzran >= -2.0f0) && break
                end
            end
            htgr = (htgr + zzran*0.1f0) * xrhgro * scale
            local htg::Float32
            if sp == 23 || sp == 50                  # GS/RW blend with the large-tree HTG
                htgr = (htgr + lthg)/2f0
                htg = htgr*(1f0-xwt) + xwt*lthg
            else
                htg = htgr*(1f0-xwt) + xwt*lthg
            end
            htg < 0.1f0 && (htg = 0.1f0)
            (h + htg > cap) && (htg = max(cap - h, 0.1f0))
            tr && ca_rg_tree!(s, i, l == 0 ? i : n + 2i - 2 + l, sp, d, h, false, false, htgrr, con, zzran, xrhgro, xrdgro, scale, scale2, xwt, lthg, dglt, bark, htg)
            # --- small-tree DBH (only D<DGMIN; else GO TO 23 keeps the DGDRIV DG(K)) ---
            dbhk = -1f0; dgk = dglt
            if d < CA_RG_DGMIN[sp]
                hk = h + htg
                if hk <= 4.5f0
                    dgk = 0f0; dbhk = d + 0.001f0*hk
                else
                    dk, dkk = ht_calibrated(s, sp) ? calibrated_dk_dkk(s, sp, d, h, hk) :      # ca/regent.f:264-298
                              (ca_htdbh_dbh(sp, hk), h <= 4.5f0 ? d : ca_htdbh_dbh(sp, h))
                    if sp == 23 || sp == 50
                        xdwt = d <= xmn ? 0f0 : (d - xmn)/(CA_RG_DGMIN[sp] - xmn)
                    else
                        xdwt = d <= 1.5f0 ? 0f0 : d >= 3f0 ? 1f0 : (d - 1.5f0)/1.5f0
                    end
                    dgsm = (dk - dkk)*bark*xrdgro; dgsm < 0f0 && (dgsm = 0f0)
                    dds = dgsm*(2f0*bark*d + dgsm)*scale2
                    dgsm = sqrt(fpow(d*bark, 2.0f0) + dds) - bark*d;  # ca/regent.f:332 (D*BARK)**2.0 = powf; dgsm < 0f0 && (dgsm = 0f0)
                    dgk = dgsm*(1f0-xdwt) + dglt*xdwt
                    (d + dgk) < CA_RG_DIAM[sp] && (dgk = CA_RG_DIAM[sp] - d)   # DBH(K)=D here
                end
                dgk = ca_dgbnd(sp, dbhk >= 0f0 ? dbhk : d, dgk, s.control.sp_size_cap[sp,1], s.control.sp_size_cap[sp,3])
            end
            if l == 0
                t.ht_growth[i] = htg; t.diam_growth[i] = dgk
                dbhk >= 0f0 && (t.dbh[i] = dbhk)
            else
                l == 1 ? (stash.htgU[i] = htg) : (stash.htgL[i] = htg)
                l == 1 ? (stash.dgU[i] = dgk) : (stash.dgL[i] = dgk)
                l == 1 ? (stash.dbhU[i] = dbhk >= 0f0 ? dbhk : d) : (stash.dbhL[i] = dbhk >= 0f0 ? dbhk : d)
                stash.is_small[i] = true
            end
        end
        tr && rw_end!(s, i)
    end
    tr && rpt(s, _RG_9995, dbg_icyc(s))
    return s
end

"""ca/regent.f LSTART small-tree HEIGHT calibration (label 40, :375-472; called from cratet.f:571). Per species
(IND1 order, LHTCAL default .TRUE.): records with current DBH<5, backdated H=HT−HTG (IHTG<2) ≥0.01 and a measured
HTG≥0.001 give EDH = SMHTGF(D, H_back, ICR/10, BA, BAL, SITEAR, RELHT)·RHCON and TERM = HTG·SCALE3 (SCALE3 =
REGYR/FINTH); CORNEW = (ΣTERM·P/ΣP)/(ΣEDH·P/ΣP) when N≥NCALHT(5), ≤0 ⇒ 1E−4, trapped to [0.0821, 12.1825] else 1.
RELHT = HT(I)/AVH on the CURRENT height (computed before the IHTG backdate, :410-414) and AVH from cratet.f:529
AVHT40; BA/PCT are the cratet.f:171 backdating DENSE's (the crown-init snapshot). HCOR = ln(CORNEW) is the raw
htg_cor_init the shared dgdriv.f:175/196 attenuation turns into the applied CON."""
function ca_regent_hcor_init!(s::StandState, isct::AbstractMatrix, ind1::AbstractVector,
                              saved_dbh::AbstractVector, avh::Float32)
    p, t, c = s.plot, s.trees, s.calib
    tr = dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    t.n == 0 && return s
    s.control.growth_ifinth == 0 && return s                  # regent.f:382 IF(IFINTH.EQ.0) GOTO 95
    ba = c.cratet_ba
    finth = s.control.growth_finth > 0f0 ? s.control.growth_finth : 5f0
    scale3 = CA_RG_REGYR / finth                              # regent.f:383 SCALE3 = REGYR/FINTH
    @inbounds for sp in 1:size(isct, 1)
        i1 = Int(isct[sp, 1]); (i1 == 0 || !_lhtcal(s, sp)) && continue
        i2 = Int(isct[sp, 2])
        si = p.sp_site_index[sp]
        rhcon = (s.control.regh_cor2_on && s.control.regh_cor2[sp] > 0f0) ? s.control.regh_cor2[sp] : 1f0  # REGCON
        snp = 0f0; snx = 0f0; sny = 0f0; nh = 0
        for k in i1:i2
            i = Int(ind1[k])
            d = saved_dbh[i]; h = t.height[i]
            pct = i <= length(c.cratet_pct) ? c.cratet_pct[i] : t.crown_ratio[i]
            bal = ((100f0 - pct) / 100f0) * ba
            cr = Float32(t.crown_pct[i]) / 10f0
            relht = h / avh
            s.control.growth_ihtg < 2 && (h = h - t.ht_growth[i])
            (d >= 5f0 || h < 0.01f0) && continue
            edh0 = ca_smhtgf(sp, d, h, cr, ba, bal, si, relht); edh = edh0 * rhcon
            hg = t.ht_growth[i]
            tr && (ca_smhtgf_trace!(s, sp, d, h, cr, ba, bal, si, relht, edh0, true); rpt(s, _EDHRH, i, sp, edh, rhcon))
            hg < 0.001f0 && continue
            tr && rw_cal!(s, i, sp, h, _rg_past(s)[1], edh, hg * scale3; dbh = saved_dbh[i])
            pr = t.tpa[i]
            snp += pr; snx += edh * pr; sny += hg * scale3 * pr; nh += 1
        end
        tr && rpt(s, _EA_9992, sp, snp, snx, sny)
        sm_cal_skip!(s, sp, nh) && continue   # NCALHT
        snx /= snp; sny /= snp
        cornew = sny / snx
        cornew <= 0f0 && (cornew = 1f-4)
        cornew = sm_cal_trap!(s, sp, nh, cornew)
        c.htg_cor_init[sp] = flog(cornew)
    end
    return s
end

"""
    ca_esgent!(s, nstart; fint, relden_pre, avh_pre, ba_pre, pccf_pre)

strp/esgent.f → ca/regent.f REGENT(.TRUE.,ITRNIN) for the records ESTAB created this cycle (nstart+1:n), then
esgent.f's WK4 step (`esgent_finish!`). CA was missing from the esgent dispatch.

REGENT(LESTB): FNT=FINT−5 (LSKIPH when FINT≤5, regent.f:124-131), SCALE=FNT/REGYR (REGYR 5). Species-major over the
new records: the crown draw (:166-174, PCCF of the gradd.f:192 DENSE), CR=ICR/10, BAL=BA (new record PCT=0),
RELHT=H/AVH (≤1.05), then unless LSKIPH: HTGR=SMHTGF·CON, the ZZRAN draw, HTGR=(HTGR+0.1·ZZRAN)·XRHGRO·SCALE, XWT=0
(GS/RW keep HTGR under LESTB), HTG≥0.1, SIZCAP. DBH below DGMIN (:258-347): HK≤4.5 ⇒ DBH=D+0.001·HK, DG=0; else
DBH=DK (HTDBH) floored at DIAM, +0.001·HK, DG=DBH; then DGBND.
"""
function ca_esgent!(s::StandState, nstart::Int; fint::Float32 = 10.0f0, avh_pre::Float32 = 0f0, ba_pre::Float32 = 0f0,
                    pccf_pre::Vector{Float32} = Float32[])
    p, t, c = s.plot, s.trees, s.calib
    nstart >= t.n && return s
    lskiph = fint <= 5f0
    fnt = lskiph ? fint : fint - 5f0
    scale = fnt / CA_RG_REGYR
    dgsd = s.control.dg_sd
    yr_now = current_cycle_year(s)
    tr = dbg(s, "REGENT"); tr && (rg_head(s, s.variant, 0f0, 0f0); ca_rg_scale!(s, fnt, 10f0))
    newidx = sort(collect((nstart + 1):t.n); by = i -> (Int(t.species[i]), i))   # esgent.f:49 SPESRT → IND1
    @inbounds for i in newidx
        sp = Int(t.species[i]); d = t.dbh[i]
        d >= CA_RG_XMAX[sp] && continue
        ip = Int(t.plot_id[i])
        pccf = (1 <= ip <= length(pccf_pre)) ? pccf_pre[ip] : s.density.point_ccf[ip]
        ran = 0f0
        while true
            ran = bachlo(s.rng, 0f0, 1f0); (-1f0 <= ran <= 1f0) && break
        end
        cr0 = 0.89722f0 - 0.0000461f0 * pccf
        cr0 = cr0 + 0.07985f0 * ran
        cr0 > 0.90f0 && (cr0 = 0.90f0); cr0 < 0.20f0 && (cr0 = 0.20f0)
        icr0 = unsafe_trunc(Int32, cr0 * 100f0 + 0.5f0)
        t.crown_pct[i] = icr0; t.crown_ratio[i] = Float32(icr0)
        cr = Float32(icr0) / 10f0
        h = t.height[i]
        relht = avh_pre <= 0f0 ? 1f0 : h / avh_pre
        relht > 1.05f0 && (relht = 1.05f0)
        si = p.sp_site_index[sp]
        local htg::Float32, htgrr::Float32, con::Float32, zzran::Float32
        if lskiph
            htg = 0f0
        else
            con = _rhcon(s, sp) * fexp(c.htg_cor_small[sp])
            xrhgro = active_multiplier(s.control, :regh, sp, yr_now)
            htgrr = ca_smhtgf(sp, d, h, cr, ba_pre, ba_pre, si, relht)
            htgr = htgrr * con
            zzran = 0f0
            if dgsd >= 1f0
                while true
                    zzran = bachlo(s.rng, 0f0, 1f0)
                    (zzran <= 0.5f0 && zzran >= -2.0f0) && break
                end
            end
            htgr = (htgr + zzran*0.1f0) * xrhgro * scale
            htg = htgr; htg < 0.1f0 && (htg = 0.1f0)
            cap = s.control.sp_size_cap[sp, 4]
            (h + htg > cap) && (htg = max(cap - h, 0.1f0))
            tr && ca_smhtgf_trace!(s, sp, d, h, cr, ba_pre, ba_pre, si, relht, htgrr, false)
        end
        tr && ca_rg_tree!(s, i, i, sp, d, h, true, lskiph, lskiph ? 0f0 : htgrr, lskiph ? 0f0 : con, lskiph ? 0f0 : zzran,
                          active_multiplier(s.control, :regh, sp, yr_now), active_multiplier(s.control, :regd, sp, yr_now), scale, 0f0, 0f0, 0f0, 0f0,
                          wc_bratio(s.coef.species[:bark1][sp], s.coef.species[:bark2][sp], Int(s.coef.species[:bark_imap][sp]), d), htg)
        if d < CA_RG_DGMIN[sp]
            hk = h + htg
            local dbhk::Float32, dgk::Float32
            if hk <= 4.5f0
                dgk = 0f0; dbhk = d + 0.001f0*hk
            else
                dbhk = ht_calibrated(s, sp) ? calibrated_dk_dkk(s, sp, d, h, hk)[1] : ca_htdbh_dbh(sp, hk)
                dbhk < CA_RG_DIAM[sp] && (dbhk = CA_RG_DIAM[sp])
                dbhk = dbhk + 0.001f0*hk
                dgk = dbhk
                (dbhk + dgk) < CA_RG_DIAM[sp] && (dgk = CA_RG_DIAM[sp] - dbhk)
            end
            dgk = ca_dgbnd(sp, dbhk, dgk, s.control.sp_size_cap[sp, 1], s.control.sp_size_cap[sp, 3])
            t.dbh[i] = dbhk; t.diam_growth[i] = dgk
        end
        t.ht_growth[i] = htg; tr && rw_end!(s, i)
        esgent_finish!(t, i, htg, _CA_ES_HHTMAX[sp])
    end
    tr && rpt(s, _RG_9995, dbg_icyc(s))
    return s
end
