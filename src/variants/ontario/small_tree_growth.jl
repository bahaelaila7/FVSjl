# =============================================================================
# ontario/small_tree_growth.jl — ON small-tree REGENT (canada/on/regent.f, D < XMAX = 12 cm).
#
# ON's REGENT is base/regent.f (same structure the SN/CS/LS variants use), differing only in the
# HEIGHT increment: ON replaces the LS Chapman-Richards HTCALC-diff with the Penner-2010 ONSTHG
# annual small-tree height model (htcalc.f:387-393 MODE0=9 → ONSTHG·YRS). For a record with
# DBH ≥ XMAX (4.72" = 12 cm) REGENT is a no-op (the large-tree htont/dgf increment stands).
#
# The sub-12cm chain (LSTART=false, LESTB=false, non-calibrated — all multipliers = 1 for ON:
# con=RHCON·exp(HCOR)=1, HGADJ=1, XRHGRO=XRDGRO=1, SCALE=FNT/REGYR=1, SCALE2=YR/FNT=1, GMOD=1
# (balmod.f), DGMX=DGMAX·SCALE=5.0):
#   1. HTMAX gate (htcalc.f MODE0=0 = `_on_htcalc_htmax`): if HTMAX-H ≤ 1 → HTGR=0.1.
#   2. else HTGR = ONSTHG(sp,D,H,SI,BAL)·10 (BAL = BA·(100-PCT)·0.01); floor 0.1.
#   3. XWT = (D-XMIN)/(XMAX-XMIN) (0 if D≤XMIN); HTGR = HTGR·(1-XWT) + XWT·HTG_large; floor 0.1.
#   4. random ±0.1·HTGR (BACHLO in [-1,1], active DGSD≥1 — ON DGSD=2.0). SIZCAP(sp,4) height cap.
#   5. DBH incr: HK=H+HTG. HK≤4.5 → DG=0, DBH=D+0.001·HK. Else Wykoff/Curtis-Arney HTDBH inverse
#      (DKK from HK, DK from H) → DGSM=(DKK-DK)·BARK → DDS blend → DGSM=√((D·BARK)²+DDS)-BARK·D →
#      DGGR = DGSM·(1-XWT) + XWT·DG_large; floor 0.1, cap DGMX, DIAM budwidth floor, DGBND.
#
# Coefficients auto-extracted from the Fortran DATA into `_regent_data.jl` (onsthg.f OSPMAP+B00..B95,
# blkdat.f HT1/HT2, htdbh.f IWYKCA/SNDBAL/SNALL, regent.f DIAM DATA). Transcendentals via glibc
# logf/expf/powf (on_logf/on_expf/on_powf) for Float32 bit-exactness.
#
# VALIDATION (vs instrumented FVSon_g16 on the ont_sm small-tree stand, test/oracle/drivers/on/): **ONSTHG is
# bit-exact** — per-tree HTG(annual) hex matches for both the exp(-5)-clamped dense case and the
# computed case; and the deterministic HTGR matches bit-exact on records where the [XMIN,XMAX] blend
# does not consume the large-tree HTG (D≤XMIN ⇒ xwt=0). On records with xwt>0 the blended HTGR
# inherits a ~1.6% residual from the large-tree HTG/DG for the SAME sub-12cm records — and that is the
# accepted **#206 OLDRN straddle, NOT a bug**: the large-tree Penner DDS/DIAGR are BIT-EXACT for these
# small trees (on_penner_dds fed the oracle's inputs → DDS+DIAGR hex match), so the large-tree DG
# (jl ~0.0249 vs oracle ~0.0233, consistent-sign) differs only by the DGSD=2.0 OLDRN serial-corr draw
# `DG=√(D²+exp(WK2+OLDRN)·SCALE)−D` — the same cornered class as every western variant's cyc1. ont_sm
# is a degenerate super-dense synthetic stand (BA >1000 m²/ha) built to exercise the branch; ont01
# (all-large) → REGENT no-op, so multicycle 339/11 + ontario suite are byte-identical. Recipe:
# test/oracle/drivers/on/REGENT_HANDOFF.md.
# =============================================================================

include("_regent_data.jl")

const ON_REG_XMAX  = 4.72f0   # regent.f:78 XMAX = 12 cm (uniform across all 72 species)
const ON_REG_XMIN  = 3.15f0   # regent.f:78 XMIN = 8 cm  (uniform)
const ON_REG_REGYR = 10.0f0   # regent.f:79
const ON_REG_DGMAX = 5.0f0    # regent.f:76 DGMAX = MAXSP*5.0

"ONSTHG (canada/on/onsthg.f): Penner-2010 annual small-tree height increment (ft)."
@inline function _on_onsthg(sp::Int, d::Float32, h::Float32, si::Float32, bal::Float32)::Float32
    ksp  = ON_ST_OSPMAP[sp]
    hm   = max(0.05f0, h * ON_FTtoM)
    lhm  = on_logf(hm)
    sim  = si * ON_FTtoM
    balm = bal * ON_FT2pACRtoM2pHA
    htg = ON_ST_B00[ksp] + ON_ST_B01[ksp]*lhm + ON_ST_B02[ksp]*hm +
          ON_ST_BSI[ksp]*sim + ON_ST_BBAL[ksp]*balm
    htg = min(max(htg, -5f0), 5f0)
    htg = on_expf(htg)
    htg = min(max(htg, 0.0001f0), ON_ST_B95[ksp])
    return htg * ON_MtoFT
end

"HTDBH inverse (canada/on/htdbh.f MODE=1, H→D): Wykoff or Curtis-Arney, floored at the SNDBAL budwidth."
@inline function _on_htdbh_dbh(sp::Int, h::Float32)::Float32
    local d::Float32
    if ON_REG_IWYKCA[sp] == 0                                  # Wykoff (htdbh.f:344)
        d = (ON_REG_HT2[sp] / (on_logf(h - 4.5f0) - ON_REG_HT1[sp])) - 1f0
    else                                                       # Curtis-Arney (htdbh.f:345-352)
        p2 = ON_REG_SNALL_P2[sp]; p3 = ON_REG_SNALL_P3[sp]; p4 = ON_REG_SNALL_P4[sp]
        hat3 = 4.5f0 + p2 * on_expf(-p3 * on_powf(3f0, p4))
        if h >= hat3
            d = curtis_arney_dbh(h - 4.5f0, p2, p3, p4)   # htdbh.f:349
        else
            db = ON_REG_SNDBAL[sp]
            d = (((h - 4.51f0) * (3f0 - db)) / (4.5f0 + p2*on_expf(-p3*on_powf(3f0, p4)) - 4.51f0)) + db
        end
    end
    d < ON_REG_SNDBAL[sp] && (d = ON_REG_SNDBAL[sp])           # htdbh.f:356 IF(D<DB)D=DB
    return d
end

"HTDBH forward (canada/on/htdbh.f MODE=0, D→H): Wykoff or Curtis-Arney. Used to dub missing/broken-top
heights (cratet.f, LHTDRG=.FALSE. all ON species ⇒ always the default-coefficient curve). No DB floor
(htdbh.f:356 applies it only for MODE≠0)."
@inline function _on_htdbh_height(sp::Int, d::Float32)::Float32
    if ON_REG_IWYKCA[sp] == 0                                  # Wykoff (htdbh.f:334)
        return on_expf(ON_REG_HT1[sp] + ON_REG_HT2[sp] / (d + 1f0)) + 4.5f0
    else                                                       # Curtis-Arney (htdbh.f:336-341)
        p2 = ON_REG_SNALL_P2[sp]; p3 = ON_REG_SNALL_P3[sp]
        p4 = ON_REG_SNALL_P4[sp]; db = ON_REG_SNDBAL[sp]
        if d >= 3f0
            return 4.5f0 + p2 * on_expf(-p3 * on_powf(d, p4))
        else
            return ((4.5f0 + p2 * on_expf(-p3 * on_powf(3f0, p4)) - 4.51f0) * (d - db) / (3f0 - db)) + 4.51f0
        end
    end
end

"DGBND (canada/on/dgbnd.f): cap DG at 6·exp(-0.03·DBH) (DBH≤150), floor 0."
@inline function _on_dgbnd(dbh::Float32, dg::Float32)::Float32
    d = dbh > 150f0 ? 150f0 : dbh
    m = 6f0 * on_expf(-0.03f0 * d)
    dg > m && (dg = m)
    dg < 0f0 && (dg = 0f0)
    return dg
end

"""
    on_regent_hcor_init!(s, isct, ind1, saved_dbh)

canada/on/regent.f:419-563 (LSTART, cratet REGENT(.FALSE.,1) after DGDRIV): the small-tree HEIGHT calibration. Per
species, over records with DBH<5 (current) and H=HT−HTG (IHTG<2) ≥0.01: EDH = max(0.1, HTCALC MODE 9 at the CURRENT
height/DBH = ONSTHG·YRS(10), BAL=BA·(100−PCT)·0.01, BALMOD GMOD≡1)·RHCON(1); records with measured HTG≥0.001 add
P·EDH and P·HTG·SCALE3 (REGYR/FINTH); ≥NCALHT(5) records ⇒ HCOR=ALOG(SNY/SNX) (0 outside [0.0821,12.1825]). BA/PCT are
the cratet LBKDEN DENSE's (crown-init snapshot). RAW into htg_cor_init; the shared dgdriv attenuation turns it into the
per-cycle HCOR (htg_cor_small) REGENT's CON reads.
"""
function on_regent_hcor_init!(s::StandState, isct::AbstractMatrix, ind1::AbstractVector, saved_dbh::AbstractVector, avh::Float32)
    p, t, c = s.plot, s.trees, s.calib
    tr = dbg(s, "REGENT"); tr && on_rg_head!(s, s.control.growth_fint)
    t.n == 0 && return s
    s.control.growth_ifinth == 0 && return s
    finth = s.control.growth_finth > 0f0 ? s.control.growth_finth : 5f0
    scale3 = ON_REG_REGYR / finth
    ba = c.cratet_ba
    pctv = length(c.cratet_pct) >= t.n ? c.cratet_pct : t.crown_ratio
    htgr = 0f0                                           # regent.f:80. HTCALC leaves it alone within a foot of HTMAX: the last record's value stays
    @inbounds for sp in 1:min(MAXSP, size(isct, 1))
        i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]; htmax = _on_htcalc_htmax(sp, si)
        n = 0; snp = 0f0; snx = 0f0; sny = 0f0; rhcon = _rhcon(s, sp)
        for k in i1:i2
            i = ind1[k]
            hb = s.control.growth_ihtg < 2 ? t.height[i] - t.ht_growth[i] : t.height[i]
            (saved_dbh[i] >= 5f0 || hb < 0.01f0) && continue
            h = t.height[i]
            bal = ba * (100f0 - pctv[i]) * 0.01f0
            htmax - h <= 1f0 || (htgr = _on_onsthg(sp, saved_dbh[i], h, si, bal) * 10f0)
            tr && on_rg_cal!(s, i, sp, hb, h, avh, htgr, htmax)
            htgr < 0.1f0 && (htgr = 0.1f0)
            edh = htgr * rhcon
            edh < 0.1f0 && (edh = 0.1f0)
            t.ht_growth[i] < 0.001f0 && continue
            pr = t.tpa[i]
            term = t.ht_growth[i] * scale3
            snp += pr; snx += edh * pr; sny += term * pr; n += 1
            tr && rpt(s, _ON_9991, first(_nplt(s), 8), i, sp, h, saved_dbh[i], Int(t.crown_pct[i]), pctv[i], _rg_past(s)[1], rhcon, edh, term, htgr, scale3, 1f0,
                      Int(t.crown_pct[i]))
        end
        tr && rpt(s, _ON_9992, sp, snp, snx, sny)
        sm_cal_skip!(s, sp, n) && continue
        snx /= snp; sny /= snp
        cornew = sny / snx
        cornew <= 0f0 && (cornew = 1f-4)
        hcor = flog(sm_cal_trap!(s, sp, n, cornew))
        c.htg_cor_init[sp] = hcor
    end
    return s
end

"""
    small_tree_growth!(s, stash, ::Ontario; fint) — ON REGENT (canada/on/regent.f).

Overrides DGF/HTGF for records with DBH < XMAX (4.72" = 12 cm) with the Penner small-tree height
increment (ONSTHG) blended with the large-tree HTG over [XMIN,XMAX], then dubbed to a diameter
increment. Records ≥ XMAX are untouched (validated no-op). Runs after `height_growth!`.
"""
function small_tree_growth!(s::StandState, stash, ::Ontario; fint::Float32 = 10.0f0)
    p, t = s.plot, s.trees
    tr = dbg(s, "REGENT"); tr && on_rg_head!(s, fint)
    n = t.n; n == 0 && return (tr && rpt(s, _ON_9995, dbg_icyc(s)); s)
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    sizcap = s.control.sp_size_cap
    ba = p.basal_area
    species_sort!(s)
    trip = stash !== nothing
    nrec = trip ? 3 : 1
    scale  = fint / ON_REG_REGYR                 # FNT/REGYR = 1 at fint=10
    scale2 = ON_REG_REGYR / fint                 # YR/FNT   = 1 at fint=10
    dgmx = ON_REG_DGMAX * scale                  # 5.0
    random_on = s.control.dg_sd >= 1f0           # DGSD (ON=2.0) ⇒ ±10% random effect
    HD = dbg(s, "HTDBH")
    cur_year = current_cycle_year(s)
    @inbounds for sp in 1:MAXSP
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]
        htmax = _on_htcalc_htmax(sp, si); rhcon = _rhcon(s, sp)
        xrhgro = active_multiplier(s.control, :regh, sp, cur_year); xrdgro = active_multiplier(s.control, :regd, sp, cur_year)   # on/regent.f:111-112
        for k3 in i1:i2
            i = ind1[k3]
            d = t.dbh[i]
            (d >= ON_REG_XMAX || t.tpa[i] <= 0f0) && continue
            h = t.height[i]
            pct = t.crown_ratio[i]                       # FVS PCT (BA percentile in larger trees)
            bal = ba * (100f0 - pct) * 0.01f0
            if htmax - h <= 1f0
                htgr_s = 0.1f0
            else
                # regent.f:226 HTGR=HTGR*CON*SCALE*HGADJ*XRHGRO, CON=RHCON*EXP(HCOR) (:128; HCOR = the dgdriv-attenuated
                # small-tree calibration, htg_cor_small); HGADJ=1, BALMOD GMOD≡1 (canada/on/balmod.f)
                htgr_s = ((_on_onsthg(sp, d, h, si, bal) * 10f0) * (rhcon * fexp(s.calib.htg_cor_small[sp]))) * scale * xrhgro
            end
            htgr_m = htgr_s                              # before its floor, for the trace
            htgr_s < 0.1f0 && (htgr_s = 0.1f0)
            xwt = d <= ON_REG_XMIN ? 0f0 : (d - ON_REG_XMIN) / (ON_REG_XMAX - ON_REG_XMIN)
            # HTG(K) of the record being grown (regent.f label 2 re-runs the blend per triple): a copy's is HTGF's TEMHTG
            # capped against its future slot (htgf_triple_cap!), not the central's capped HTG(I)
            lh0 = t.ht_growth[i]
            lhU = (trip && stash.htg_copy[i]) ? stash.htgU[i] : lh0; lhL = (trip && stash.htg_copy[i]) ? stash.htgL[i] : lh0
            for l in 0:(nrec - 1)
                k = l == 0 ? i : n + 2i - 2 + l
                tr && on_rg_site!(s, i, k, sp, d, h, htmax, si, ba, pct, fint, scale, scale2, p.avg_height, bal, htgr_m, xwt, l == 0 ? lh0 : l == 1 ? lhU : lhL)
                htgr = htgr_s * (1f0 - xwt) + xwt * (l == 0 ? lh0 : (l == 1 ? lhU : lhL))   # canada/on/regent.f:258
                htgr < 0.1f0 && (htgr = 0.1f0)
                # regent.f:9983 DGGR = DGSM·(1−XWT) + XWT·DG(K): DG(K) is the LARGE-tree DG of the record being
                # processed — for a tripled copy K=ITRN+2I−2+L its own dgdriv.f DG(ITRIPU)/DG(ITRIPL) (FRU/FRL
                # spread), not the central's.
                dg_large = l == 0 ? t.diam_growth[i] : l == 1 ? stash.dgU[i] : stash.dgL[i]
                ran = 0f0
                if random_on
                    while true
                        ran = bachlo(s.rng, 0f0, 1f0)
                        (-1f0 <= ran <= 1f0) && break
                    end
                end
                htg = htgr + ran * 0.1f0 * htgr
                tr && rpt(s, _ON_9985, htg, max(htg, 0.1f0), i, k, false)
                htg < 0.1f0 && (htg = 0.1f0)
                (h + htg) > sizcap[sp, 4] && (htg = max(sizcap[sp, 4] - h, 0.1f0))
                hk = h + htg
                direct = -1f0                            # DBH(K) assigned directly (HK≤4.5), else −1
                if hk <= 4.5f0
                    dg = 0f0; direct = d + 0.001f0 * hk  # regent.f: DG(K)=0.0; DBH(K)=D+0.001*HK (DGBND(0)=0)
                else
                    HD && !tr && !ht_calibrated(s, sp) && dbg_htdbh_dk(s, sp, h, hk)
                    dkk, dk = ht_calibrated(s, sp) ? calibrated_dk_dkk(s, sp, d, h, hk) :      # on/regent.f:303-337
                              (_on_htdbh_dbh(sp, hk), h <= 4.5f0 ? d : _on_htdbh_dbh(sp, h))
                    bark = on_bratio(sp, d, h)
                    tr && (on_rg_dk!(s, i, sp, d, h, hk, d, dk, dkk); rptl(s, " BARK,XRDGRO= ", bark, xrdgro))
                    if dk < 0f0 || dkk < 0f0
                        dg = htg * 0.2f0 * bark * xrdgro  # regent.f:362
                        dkk = d + dg
                    else
                        dgsm = (dkk - dk) * bark * xrdgro
                        dgsm < 0f0 && (dgsm = 0f0)
                        dds = dgsm * (2f0 * bark * d + dgsm) * scale2
                        dgsm = sqrt(fpow(d * bark, 2f0) + dds) - bark * d   # canada/on/regent.f:368 (D*BARK)**2.0 = powf (regent.o)
                        dgsm < 0f0 && (dgsm = 0f0)
                        tr && rpt(s, _ON_9983, xwt, dgsm, dg_large, i, k)
                        dg = dgsm * (1f0 - xwt) + xwt * dg_large   # DGGR blend
                        dg < 0.1f0 && (dg = 0.1f0)
                    end
                    tr && rptl(s, " K,DK,DKK,DG= ", k, dk, dkk, dg)
                    dg < 0f0 && (dg = 0.1f0)             # regent.f:382
                    dg > dgmx && (dg = dgmx)             # regent.f:383
                    # regent.f:386-388, inside the HK>4.5 ELSE: IF((DBH(K)+DG(K)).LT.DIAM(ISPC)) DG(K)=DIAM(ISPC)-DBH(K) (DBH(K)=D here).
                    # DIAM = regent.f's own DATA DIAM (:613-620; == htdbh.f SNDBAL), NOT rgntsw.f's seedling-model DIAM.
                    (d + dg) < ON_REG_SNDBAL[sp] && (dg = ON_REG_SNDBAL[sp] - d)
                    dg = _on_dgbnd(d, dg)               # regent.f:395 DGBND(ISPC,DBH(K),DG(K))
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
                tr && rpt(s, _ON_9987, i, sp, h, t.ht_growth[i], h + t.ht_growth[i], t.dbh[i], t.diam_growth[i], dg)
            end
        end
    end
    tr && rpt(s, _ON_9995, dbg_icyc(s))
    return s
end


"""
    on_esgent!(s, nstart; fint, ba_pre, pccf_pre)

strp/esgent.f (the ON build) — SPESRT, REGENT(.TRUE.,ITRNIN) over this cycle's new records, then the WK4=HTIMLT tail.
canada/on/regent.f LESTB (FNT=FINT−5, LSKIPH when FINT≤5; SCALE=FNT/REGYR): species-major new records, each first draws
its crown CR=0.89722−0.0000461·PCCF(ITRE)+0.07985·RAN (RAN=BACHLO(0,1) in [−1,1], main stream, clamp .20-.90,
ICR=INT(CR·100+.5)); then HTGR=0.1 when HTMAX−H≤1 else HTCALC MODE 9 = ONSTHG·YRS(10) at BAL=BA·(100−PCT)·0.01 (PCT=0 for a
new record, BA the gradd.f:192 pre-regen DENSE's), ·CON·SCALE·HGADJ·XRHGRO, GMOD≡1, XWT=0, the ±10% RAN (DGSD≥1), HTG≥0.1,
SIZCAP(4). HK≤4.5 ⇒ DG=0, DBH=D+0.001·HK; else DBH=HTDBH MODE 1 (LHTDRG .FALSE.), ≥DIAM (also when HK<4.5), +0.001·HK,
DG=DBH, DGBND. esgent.f then scales HTG by WK4, caps HT at HHTMAX; estab.f:707 adds GENTIM to ABIRTH.
"""
function on_esgent!(s::StandState, nstart::Int; fint::Float32 = 10.0f0, ba_pre::Float32 = 0f0, avh_pre::Float32 = 0f0,
                    pccf_pre::Vector{Float32} = Float32[])
    p, t, c = s.plot, s.trees, s.calib
    n = t.n
    nstart >= n && return s
    tr = dbg(s, "REGENT"); tr && on_rg_head!(s, fint)
    pccfv = isempty(pccf_pre) ? s.density.point_ccf : pccf_pre
    cur_year = current_cycle_year(s)
    @inbounds for i in (nstart + 1):n; t.diam_growth[i] = 0f0; t.ht_growth[i] = 0f0; end   # estab.f:638-639
    lskiph = fint <= 5f0
    fnt = lskiph ? fint : fint - 5f0
    scale = fnt / ON_REG_REGYR
    random_on = s.control.dg_sd >= 1f0
    sizcap = s.control.sp_size_cap
    order = sort(collect((nstart + 1):n); by = i -> (Int(t.species[i]), i))   # SPESRT order of the new records
    @inbounds for i in order
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        d >= ON_REG_XMAX && continue
        pt = Int(t.plot_id[i]); pccf = (1 <= pt <= length(pccfv)) ? pccfv[pt] : 0f0
        cr = 0.89722f0 - 0.0000461f0 * pccf
        ran = 0f0
        while true; ran = bachlo(s.rng, 0f0, 1f0); (-1f0 <= ran <= 1f0) && break; end
        cr = cr + 0.07985f0 * ran
        cr > 0.90f0 && (cr = 0.90f0); cr < 0.20f0 && (cr = 0.20f0)
        icr = trunc(Int32, (cr * 100f0) + 0.5f0)
        t.crown_pct[i] = icr; t.crown_ratio[i] = 0f0          # PCT(ITRN)=0 (estab.f:640)
        local htg::Float32
        if lskiph
            htg = 0f0
        else
            si = p.sp_site_index[sp]
            local htgr::Float32
            bal = ba_pre * (100f0 - 0f0) * 0.01f0
            if _on_htcalc_htmax(sp, si) - h <= 1f0
                htgr = 0.10f0
            else
                xrhgro = active_multiplier(s.control, :regh, sp, cur_year)
                htgr = (((_on_onsthg(sp, d, h, si, bal) * 10f0) * (_rhcon(s, sp) * fexp(c.htg_cor_small[sp]))) * scale) * xrhgro
            end
            tr && on_rg_site!(s, i, i, sp, d, h, _on_htcalc_htmax(sp, si), si, ba_pre, 0f0, fnt, scale, ON_REG_REGYR / fnt, avh_pre, bal, htgr, 0f0, 0f0)
            htgr < 0.1f0 && (htgr = 0.1f0)
            if random_on
                rh = 0f0
                while true; rh = bachlo(s.rng, 0f0, 1f0); (-1f0 <= rh <= 1f0) && break; end
                htgr = htgr + rh * 0.1f0 * htgr
            end
            tr && rpt(s, _ON_9985, htgr, max(htgr, 0.1f0), i, i, true)
            htg = htgr
            htg < 0.1f0 && (htg = 0.1f0)
            if (h + htg) > sizcap[sp, 4]
                htg = sizcap[sp, 4] - h; htg < 0.1f0 && (htg = 0.1f0)
            end
        end
        t.ht_growth[i] = htg
        hk = h + htg
        local dbh::Float32, dg::Float32
        if hk <= 4.5f0
            dg = 0f0; dbh = d + 0.001f0 * hk
        else
            tr || ht_calibrated(s, sp) || dbg_htdbh_dk(s, sp, h, hk)
            dbh = ht_calibrated(s, sp) ? calibrated_dk_dkk(s, sp, d, h, hk)[1] : _on_htdbh_dbh(sp, hk)
            tr && on_rg_dk!(s, i, sp, d, h, hk, d, h <= 4.5f0 ? d : _on_htdbh_dbh(sp, h), dbh)
            (dbh < ON_REG_SNDBAL[sp] || hk < 4.5f0) && (dbh = ON_REG_SNDBAL[sp])   # regent.f:342 (regent.f's own DIAM DATA)
            dbh = dbh + 0.001f0 * hk
            dg = dbh
        end
        dg = _on_dgbnd(dbh, dg)                                # DGBND(ISPC,DBH(K),DG(K))
        t.dbh[i] = dbh; t.diam_growth[i] = dg
        tr && rpt(s, _ON_9987, i, sp, h, htg, h + htg, dbh, dg, dg)
    end
    tr && rpt(s, _ON_9995, dbg_icyc(s))
    @inbounds for i in (nstart + 1):n                         # esgent.f:51-65
        sp = Int(t.species[i])
        htemp = t.height[i] + t.ht_growth[i]
        t.ht_growth[i] = t.ht_growth[i] * t.htimlt[i]
        t.height[i] = t.height[i] + t.ht_growth[i]
        if t.htimlt[i] < 1f0
            if t.height[i] < 4.5f0
                t.dbh[i] = 0.1f0 + 0.001f0 * t.height[i]; t.diam_growth[i] = 0f0
            else
                t.dbh[i] = t.dbh[i] * (t.height[i] / htemp)
                t.diam_growth[i] = t.dbh[i] * (t.height[i] / htemp)
            end
        end
        t.height[i] > _ON_ES_HHTMAX[sp] && (t.height[i] = _ON_ES_HHTMAX[sp])
    end
    esgent_add_gentim!(s, nstart, fint)                       # estab.f:707 ABIRTH += GENTIM
    return s
end
