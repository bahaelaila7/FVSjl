# =============================================================================
# small_tree_growth.jl (oregoncoast) — OC/OP REGENT small-tree height + diameter model.
#
# Ported from oc/regent.f + oc/smhtgf.f + oc/htdbh.f. FVS routes trees with DBH < XMAX(sp) (=4.0",
# sp23/50=10.0) to REGENT, which grows HEIGHT from a species-mapped small-tree height-age model
# (SMHTGF) — modified by a crown/relative-height vigor term that the large-tree HTGF drops when
# PCCF<100 — and then DERIVES the DBH from the resulting height (H-D function). The IORG=0 seedlings
# were previously routed to the large-tree oc_htgf_native (organon_hook.jl), which over-grew their
# height ~7ft/cycle (the RELHT suppression is removed there when PCCF<100) — see docs/archive/ports/OC.md.
#
# OC/OP are DGSD=0 ⇒ regent.f:234 ZZRAN=0 ⇒ the inventory small-tree path is fully DETERMINISTIC.
# Validated vs the live FVSoc_clean scoped-DEBUG REGENT dump (oct01 stand-1, oc/ (work file, not kept)): DF small
# trees CON=1.0 ⇒ HTGRR=HTGR=1.8110 (D=0.1,H=2.0); the large-tree htgf estimate for those trees = 9.05.
# =============================================================================

# smhtgf.f DATA: SPADJF (species/site adjustment) + MAPSP (species → 1 of 5 height eqs). CA/OC 50-sp order.
const OC_SMHT_SPADJF = Float32[
    1.0,1.0,0.9,1.1,1.1,1.1,1.1,0.8,0.9,0.9, 1.0,1.0,1.0,1.0,1.0,1.1,1.1,1.0,1.1,0.9,
    1.0,0.9,1.0,0.8,1.0,1.1,0.9,1.1,1.1,1.0, 1.1,1.0,1.1,1.0,1.0,1.0,1.0,1.0,1.0,1.0,
    1.1,1.0,1.1,1.2,1.2,1.1,0.8,1.0,1.0,1.0]
const OC_SMHT_MAPSP = Int[
    2,2,2,2,2,2,2,2,2,1, 1,1,1,1,1,1,1,1,1,1,
    1,2,5,2,1,3,3,3,3,3, 3,3,3,4,3,3,4,3,4,3,
    3,4,3,3,3,3,2,4,3,5]

# regent.f DATA: XMAX (large/small routing threshold), XMIN (blend lower), DGMIN (DBH-from-H threshold).
const OC_REG_XMAX  = Float32[i == 23 || i == 50 ? 10.0f0 : 4.0f0 for i in 1:50]
const OC_REG_XMIN  = fill(2.0f0, 50)
const OC_REG_DGMIN = Float32[i == 23 || i == 50 ? 7.0f0 : 3.0f0 for i in 1:50]

"""
    oc_smhtgf(sp, d, h, cr_regent, ba, bal, si, relht) -> HTGR

smhtgf.f — small-tree 5-yr height increment (deterministic). `cr_regent` = ICR/10 (0..10 scale, as
regent.f passes it). One of 5 equations selected by MAPSP(sp): 1=pines 2=firs(incl. DF) 3=blackoak
4=tanoak 5=redwood. FACTOR = SPADJF·(0.80+0.004·(SI−50)); TEMBAL = max(BAL,5). Floored at 0.1.
"""
@inline function oc_smhtgf(sp::Int, d::Float32, h::Float32, cr_regent::Float32,
                           ba::Float32, bal::Float32, si::Float32, relht::Float32)::Float32
    factor = OC_SMHT_SPADJF[sp] * (0.80f0 + 0.004f0*(si - 50f0))
    tembal = bal < 5f0 ? 5f0 : bal
    htgr = 0f0
    branch = OC_SMHT_MAPSP[sp]
    if branch == 1              # PINES
        htgr = fexp(0.7452f0 - 0.003271f0*bal - 0.1632f0*cr_regent + 0.0217f0*cr_regent*cr_regent +
                    0.00536f0*si) * factor * 1.75f0
    elseif branch == 2          # FIRS (incl. Douglas-fir)
        domhtgr = 5f0*(2.2227f0 + 0.4314f0*si)/(29.0f0 - 0.05f0*si)
        crf = cr_regent/10f0
        crmod = 1f0 - fexp(-4.26558f0*crf)
        rhmod = fexp(2.54119f0*(fpow(relht, 0.250537f0) - 1f0))
        htgr = domhtgr*(1.016605f0*crmod*rhmod)
    elseif branch == 3          # BLACK OAK
        htgr = fexp(3.817f0 - 0.7829f0*flog(tembal)) * factor
    elseif branch == 4          # TANOAK
        htgr = fexp(3.385f0 - 0.5898f0*flog(tembal)) * factor
    else                        # REDWOOD (5)
        htmax = 2.242202f0*si
        if htmax - h <= 1f0
            htgr = 0f0
        else
            age1 = 1f0/(-0.010742f0)*flog(1f0 - fpow(h/2.242202f0/si, 1f0/0.919076f0))
            age2 = age1 + 5f0
            h1 = 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*age1), 0.919076f0)
            h2 = 2.242202f0*si*fpow(1f0 - fexp(-0.010742f0*age2), 0.919076f0)
            htgr = h2 - h1
        end
    end
    return htgr < 0.1f0 ? 0.1f0 : htgr
end

# oc/regent.f:105-108 DATA DIAM — the minimum DBH floor for small/regenerated trees, transcribed run-for-run:
# 9*0.2, 2*0.5, 0.4, 4*0.5, 0.3, 3*0.5, 5*0.3, 9*0.2, 0.3, 2*0.1, 0.2, 0.1, 0.3, 0.4, 2*0.2, 3*0.1, 3*0.2, 0.3.
# (The table used to carry only EIGHT 0.2s in the second 9*0.2 run, shifting species 34-49 by one slot — e.g. DG (39)
# floored at 0.3 instead of 0.1, which forced DG=DIAM−D on DBH-0.1 dogwood seedlings; live FVSoc_up FIA 1123869803290487.)
const OC_REG_DIAM = Float32[
    0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.5, 0.5,0.4,0.5,0.5,0.5,0.5,0.3,0.5,0.5,0.5,
    0.3,0.3,0.3,0.3,0.3,0.2,0.2,0.2,0.2,0.2, 0.2,0.2,0.2,0.2,0.3,0.1,0.1,0.2,0.1,0.3,
    0.4,0.2,0.2,0.1,0.1,0.1,0.2,0.2,0.2,0.3]

# htdbh.f CURARN (Curtis/Arney P2,P3,P4) + SPLINE(Z), the DEFAULT height-diameter model regent uses when
# LHTDRG(sp)=.FALSE. (the default — no HTGROW keyword in oct01). MEASURED: HTDBH(DF,HK=15.63)=2.341 = live
# regent dump DK 2.34; HTDBH(GF,HK=5.14) → DGSM≈0.291 = dump 0.2919. (The BX/AX+AA calibration path applies
# only under HTGROW; not exercised here.)
const OC_CURARN1 = Float32[
    8532.9026,695.4196,487.5415,467.3070,606.3002,606.3002,408.7614,263.1274,233.6987,89.5535,
    101.5170,99.1568,514.1013,514.1013,744.7718,944.9299,422.0948,1267.7589,113.7962,79986.6348,
    60.6009,91.7438,595.1068,127.1698,79986.6348,105.0771,105.0771,59.0941,59.0941,40.3812,
    120.2372,126.7237,55.0,143.9994,55.0,94.5048,117.7410,1176.9704,403.3221,97.7769,
    105.0771,679.1972,55.0,47.3648,179.0706,149.5861,55.0,114.1627,40.3812,595.1068]
const OC_CURARN2 = Float32[
    8.0343,7.5021,5.4444,6.1195,6.2936,6.2936,5.4044,6.9356,6.9059,4.2281,
    4.7066,12.1300,5.5983,5.5983,7.6793,6.2428,6.0404,7.4995,4.7726,9.9284,
    4.1543,17.1081,5.8103,4.8977,9.9284,5.6647,5.6647,6.1195,6.1195,3.7653,
    4.1713,3.1800,5.5,3.5124,5.5,4.0657,4.0764,6.3245,4.3271,8.8202,
    5.6647,5.5698,5.5,15.6276,3.6238,2.4231,5.5,6.0210,3.7653,5.8103]
const OC_CURARN3 = Float32[
    -0.1831,-0.3852,-0.3801,-0.4325,-0.3860,-0.3860,-0.4426,-0.6619,-0.6166,-0.6438,
    -0.9540,-1.3272,-0.2734,-0.2734,-0.3779,-0.3087,-0.4525,-0.3286,-0.7601,-0.1013,
    -0.6277,-1.4429,-0.3821,-0.4668,-0.1013,-0.6822,-0.6822,-1.0552,-1.0552,-1.1224,
    -0.6113,-0.6324,-0.95,-0.5511,-0.95,-0.9592,-0.6151,-0.2739,-0.2422,-1.0534,
    -0.6822,-0.3074,-0.95,-1.9266,-0.5730,-0.1800,-0.95,-0.7838,-1.1224,-0.3821]
const OC_HD_SPLINE = Float32[
    3,6,3,3,3,3,3,3,3,3, 2,5,3,3,5,5,3,2,3,2,
    3,3,3,3,3,3,3,3,3,3, 3,3,3,3,3,3,3,3,3,3, 3,3,3,3,3,3,3,3,3,3]

"htdbh.f MODE=1 (Curtis/Arney): DBH at height `h` (h>4.5). The default H-D model (LHTDRG=.FALSE.)."
@inline function oc_hd_diam(sp::Int, h::Float32)::Float32
    p2 = OC_CURARN1[sp]; p3 = OC_CURARN2[sp]; p4 = OC_CURARN3[sp]; z = OC_HD_SPLINE[sp]
    hatz = 4.5f0 + p2*fexp(-p3*fpow(z, p4))
    return h >= hatz ? curtis_arney_dbh(h - 4.5f0, p2, p3, p4) :
                       ((h - 4.51f0)*(z - 0.3f0))/(hatz - 4.51f0) + 0.3f0
end
# (oc_htdbh_height MODE=0 — height from DBH — is defined in organon_cratet.jl and reused by the FFE
#  crown-biomass small-unmerch floor; the crown_biomass.jl OC branch calls it.)

"""
    oc_regent_dg(sp, d, h, htg, bark, dg_in, scale2, iorg, sizcap) -> (dg, dbh_direct)

oc/regent.f:276-370 — the small-tree DIAMETER step for a record with DBH < DGMIN(sp) (after its REGENT height HTG):
HK=H+HTG. HK≤4.5 ⇒ DG=0 and DBH(K)=D+0.001·HK set directly (`dbh_direct`). Else DK=HTDBH(HK), DKK=HTDBH(H) (=D when
H≤4.5); a NOHTDREG-calibrated species takes the Wykoff (DK, DKK) passed in `wyk` (regent.f:285-297) — DGSM=(DK−DKK)·BARK·XRDGRO (≥0), DDS=DGSM·(2·BARK·D+DGSM)·SCALE2, DGSM=√((D·BARK)²+DDS)−BARK·D, and
the INSIDE-bark DG = DGSM·(1−XDWT) + DG·XDWT where `dg_in` is the DGDRIV DG (XDWT = (D−1.5)/1.5 clamped, GS/RW on
XMN..DGMIN, 1 for a valid ORGANON record). Floor DBH+DG ≥ DIAM(sp) (regent.f:358, DBH vs the inside DG as in the
Fortran), then DGBND (SIZCAP). UPDATE then grows DBH by DG/BRATIO (update.f:115). DGSD=0 ⇒ no RNG.
"""
@inline function oc_regent_dg(sp::Int, d::Float32, h::Float32, htg::Float32, bark::Float32, dg_in::Float32,
                              scale2::Float32, iorg::Bool, sizcap::AbstractMatrix, xrdgro::Float32 = 1f0,
                              wyk::Union{Nothing,NTuple{2,Float32}} = nothing)
    hk = h + htg
    hk <= 4.5f0 && return (0f0, d + 0.001f0*hk)
    dk, dkk = wyk !== nothing ? wyk : (oc_hd_diam(sp, hk), h <= 4.5f0 ? d : oc_hd_diam(sp, h))
    xmn = OC_REG_XMIN[sp]
    xdwt = if sp == 23 || sp == 50
        d <= xmn ? 0f0 : (d - xmn)/(OC_REG_DGMIN[sp] - xmn)
    else
        d <= 1.5f0 ? 0f0 : (d >= 3.0f0 ? 1.0f0 : (d - 1.5f0)/1.5f0)
    end
    iorg && (xdwt = 1.0f0)
    dgsm = (dk - dkk)*bark*xrdgro                 # regent.f:361 DGSM=(DK-DKK)*BARK*XRDGRO (REGDMULT)
    dgsm < 0f0 && (dgsm = 0f0)
    dds = dgsm*(2.0f0*bark*d + dgsm)*scale2
    dgsm = sqrt(fpow(d*bark, 2.0f0) + dds) - bark*d
    dgsm < 0f0 && (dgsm = 0f0)
    dg = dgsm*(1f0 - xdwt) + dg_in*xdwt
    (d + dg) < OC_REG_DIAM[sp] && (dg = OC_REG_DIAM[sp] - d)
    if (d + dg) > sizcap[sp, 1] && sizcap[sp, 3] < 1.5f0     # DGBND (oc/dgbnd.f)
        dg = sizcap[sp, 1] - d
        dg < 0.01f0 && (dg = 0.01f0)
    end
    return (dg, nothing)
end

"""
    oc_regent_htg(sp, d, h, crown_pct, pct, ba, avh, hcor, htg_large) -> HTG

regent.f small-tree HEIGHT increment for an inventory (non-LESTB) tree, DGSD=0 (ZZRAN=0, XRHGRO=SCALE=1).
`crown_pct` = crown ratio % (0..100), `pct` = BA percentile (jl stores it in t.crown_ratio), `hcor` =
small-tree height calibration ln(CORNEW) (0 unless calibrated). `htg_large` = the large-tree oc_htgf_native
estimate, blended in for 2 < D < XMAX via XWT. Returns the final HTG.
"""
@inline function oc_regent_htg(sp::Int, d::Float32, h::Float32, crown_pct::Integer, pct::Float32,
                               ba::Float32, avh::Float32, si::Float32, hcor::Float32,
                               htg_large::Float32, scale::Float32 = 1f0, xrhgro::Float32 = 1f0, zz::Float32 = 0f0; rhcon::Float32 = 1f0)::Float32
    cr_regent = Float32(crown_pct)/10f0                 # regent CR = ICR/10
    bal = ((100f0 - pct)/100f0)*ba                      # oc/regent.f BAL=((100.0-PCT(I))/100.0)*BA (jl pct = t.crown_ratio)
    relht = avh > 0f0 ? h/avh : 1f0
    relht > 1.05f0 && (relht = 1.05f0)
    htgrr = oc_smhtgf(sp, d, h, cr_regent, ba, bal, si, relht)
    con = rhcon * fexp(hcor)                            # regent.f:166 CON=RHCON(ISPC)*EXP(HCOR(ISPC)), RHCON = READCORR's
    htgr = ((htgrr*con + zz*0.1f0)*xrhgro)*scale                   # (HTGR+ZZRAN*0.1)*XRHGRO*SCALE (regent.f:238), SCALE=FNT/REGYR; ZZRAN `zz` = 0 for DGSD=0
    xmn = OC_REG_XMIN[sp]; xmx = OC_REG_XMAX[sp]
    xwt = d <= xmn ? 0f0 : (d - xmn)/(xmx - xmn)
    htg = if sp == 23 || sp == 50
        lthg = htg_large
        blended = (htgr + lthg)/2f0                     # regent.f:255 GS/RW pre-average (non-LESTB)
        blended*(1f0 - xwt) + xwt*lthg
    else
        htgr*(1f0 - xwt) + xwt*htg_large
    end
    return htg < 0.1f0 ? 0.1f0 : htg
end


"""
    oc_regent_hcor_init!(s, isct, ind1, saved_dbh, avh)

oc/regent.f:407-509 (LSTART, CALL REGENT(.FALSE.,1) at oc/cratet.f:912 after DGDRIV) — the small-tree HEIGHT
calibration: per species with ≥ NCALHT(5) records of DBH<5 (current DBH), start-of-period height H=HT−HTG (IHTG<2)
≥0.01 and measured HTG≥0.001, CORNEW = (ΣTERM·P/ΣP)/(ΣEDH·P/ΣP) with TERM=HTG·SCALE3 (SCALE3=REGYR/FINTH) and
EDH = SMHTGF(D,H,CR=ICR/10,BA,BAL=(100−PCT)/100·BA,SI,RELHT=HT/AVH — the CURRENT height, taken before the IHTG
back-dating and not capped)·RHCON(1); HCOR = ALOG(CORNEW), trapped to 0 outside [0.0821, 12.1825]. BA/PCT are the
cratet LBKDEN DENSE's (the crown-init snapshot), AVH the AVHT40 top height. Stored RAW in htg_cor_init; the shared
ORGANON dgdriv attenuation (dgdriv_attenuate_cor!) turns it into the per-cycle HCOR.
"""
function oc_regent_hcor_init!(s::StandState, isct::AbstractMatrix, ind1::AbstractVector,
                              saved_dbh::AbstractVector, avh::Float32)
    p, t, c = s.plot, s.trees, s.calib
    tr = dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    t.n == 0 && return s
    s.control.growth_ifinth == 0 && return s                     # regent.f:414 IF(IFINTH.EQ.0) GOTO 95
    finth = s.control.growth_finth > 0f0 ? s.control.growth_finth : 5f0
    scale3 = 5f0 / finth                                         # REGYR=5
    ba = c.cratet_ba
    pctv = length(c.cratet_pct) >= t.n ? c.cratet_pct : t.crown_ratio
    @inbounds for sp in 1:min(50, size(isct, 1))
        i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
        i2 = isct[sp, 2]
        si = p.sp_site_index[sp]
        n = 0; snp = 0f0; snx = 0f0; sny = 0f0
        for k in i1:i2
            i = ind1[k]
            d = saved_dbh[i]; h = t.height[i]
            bal = ((100f0 - pctv[i]) / 100f0) * ba
            cr = Float32(t.crown_pct[i]) / 10f0
            relht = h / avh
            s.control.growth_ihtg < 2 && (h = h - t.ht_growth[i])
            (d >= 5f0 || h < 0.01f0) && continue
            edh = oc_smhtgf(sp, d, h, cr, ba, bal, si, relht)
            tr && (ca_smhtgf_trace!(s, sp, d, h, cr, ba, bal, si, relht, edh, true); rpt(s, _EDHRH, i, sp, edh * _rhcon(s, sp), _rhcon(s, sp)))
            edh *= _rhcon(s, sp)
            t.ht_growth[i] < 0.001f0 && continue
            pr = t.tpa[i]
            term = t.ht_growth[i] * scale3
            tr && rw_cal!(s, i, sp, h, _rg_past(s)[1], edh, term; dbh = saved_dbh[i])
            snp += pr; snx += edh * pr; sny += term * pr; n += 1
        end
        tr && rpt(s, _EA_9992, sp, snp, snx, sny)
        sm_cal_skip!(s, sp, n) && continue   # NCALHT
        snx /= snp; sny /= snp
        cornew = sny / snx
        cornew <= 0f0 && (cornew = 1f-4)
        hcor = flog(sm_cal_trap!(s, sp, n, cornew))
        c.htg_cor_init[sp] = hcor
    end
    return s
end
