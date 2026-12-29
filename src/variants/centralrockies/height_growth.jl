# =============================================================================
# height_growth.jl (centralrockies) — CR height growth = GENGYM (cr/htgf.f + gemht.f)
#
# gemht.f computes an EVEN-AGED estimate HHE (site-index curves, by IMODTY 1-5)
# and an UNEVEN-AGED estimate HHU (GENGYM diameter-based, SELECT CASE(species));
# surrogate species (GF/MH/RC/WL/LM) instead return a DIRECT increment HTGI with
# IHTG=1. htgf.f meshes HHE/HHU (twin calls at current + future age) into HTG.
#
# Math: ALOG->flog, EXP->fexp, **realexp->fpow, **2 (int)->x*x, AMAX1->max.
# =============================================================================

"""
    cr_gemht(imodty, si, dp, h, is, bat, ap, bautba, ccf, dgi, bark) -> (hhe, hhu, ihtg, htgi)

GENGYM height (cr/gemht.f). `HHE`=even-aged height estimate, `HHU`=uneven-aged; `IHTG=1` + `HTGI`
for surrogate species that return a direct increment. `BATEM` is set in the IMODTY block and reused
(then possibly reset) per species case — faithfully carried.
"""
function cr_gemht(imodty::Int, si::Float32, dp::Float32, h::Float32, is::Int, bat::Float32,
                  ap::Float32, bautba::Float32, ccf::Float32, dgi::Float32, bark::Float32)
    ihtg = 0; htgi = 0.0f0; hhe = 0.0f0; hhu = 0.0f0
    batem = 0.0f0

    # ---- EVEN-AGED HHE by model type ----
    if imodty == 1                                            # SW mixed conifer
        batem = bat * 0.01f0; batem < 0.8f0 && (batem = 0.8f0)
        agetem = ap; agetem > 210.0f0 && (agetem = 210.0f0)
        si < 80.0f0 && (agetem = max(agetem, 110.0f0 - si))
        hg = 109.559129f0 * fpow(1.0f0 - 0.975884f0 * fexp(-0.014377f0 * agetem), 1.289266f0) + 4.5f0
        hl =  72.512644f0 * fpow(1.0f0 - 0.876961f0 * fexp(-0.020066f0 * agetem), 2.016632f0)
        hhe = -((hg - hl) * ((82.488f0 - si) / 26.279f0)) + hg
        if si < 80.0f0
            ap < agetem && (hhe = ((hhe - 4.5f0) / agetem) * ap + 4.5f0)
        else
            ap < 20.0f0 && (hhe = (0.02348f0 * si - 0.93429f0) * ap + 4.5f0)
        end
        ratio = 1.0f0 - bautba; ratio < 0.768f0 && (ratio = 0.768f0)
        hhe = hhe * ratio
    elseif imodty == 2                                        # SW ponderosa pine
        batem = bat * 0.01f0; batem < 0.8f0 && (batem = 0.8f0)
        agetem = ap; agetem > 210.0f0 && (agetem = 210.0f0)
        si < 80.0f0 && (agetem = max(agetem, 120.0f0 - si))
        hg = 106.493954f0 * fpow(1.0f0 - 0.938775f0 * fexp(-0.016066f0 * agetem), 1.550720f0) + 4.5f0
        hl =  78.078735f0 * fpow(1.0f0 - 0.843715f0 * fexp(-0.020412f0 * agetem), 2.280435f0)
        hhe = -((hg - hl) * ((81.5585f0 - si) / 21.7149f0)) + hg
        if si < 80.0f0
            ap < agetem && (hhe = ((hhe - 4.5f0) / agetem) * ap + 4.5f0)
        else
            ap < 20.0f0 && (hhe = (0.02463f0 * si - 1.1025f0) * ap + 4.5f0)
        end
        ratio = 1.0f0 - bautba; ratio < 0.768f0 && (ratio = 0.768f0)
        hhe = hhe * ratio
    elseif imodty == 3                                        # Black Hills ponderosa pine
        batem = bat; batem < 20.0f0 && (batem = 20.0f0)
        agetem = ap
        htmax = (si + 0.3846f0) * 1.2999886f0
        if h >= htmax
            hhe = h + 0.1f0
        elseif agetem > 165.0f0
            hhe = h + 0.1f0
        else
            temht = (si + 0.3846f0) * (-0.5234f0 + 1.8234f0 * fexp(-fpow(1.0989f0 - 0.006105f0 * agetem, 2.35f0)))
            age10 = agetem + 10.0f0
            hhe = (si + 0.3846f0) * (-0.5234f0 + 1.8234f0 * fexp(-fpow(1.0989f0 - 0.006105f0 * age10, 2.35f0)))
            ratio = 1.0f0 - bautba; ratio < 0.793f0 && (ratio = 0.793f0)
            phg = hhe - temht; phg < 0.0f0 && (phg = 0.0f0)
            hhe = h + phg * ratio
        end
    elseif imodty == 4                                        # spruce-fir
        batem = bat; batem < 20.0f0 && (batem = 20.0f0)
        agetem = ap; agetem < 30.0f0 && (agetem = 30.0f0)
        hhe = (2.75780f0 * fpow(si, 0.83312f0)) *
              fpow(1.0f0 - fexp(-0.015701f0 * agetem), 22.71944f0 * fpow(si, -0.63557f0)) + 4.5f0
        ap < agetem && (hhe = ((hhe - 4.5f0) / agetem) * ap + 4.5f0)
        ratio = 1.0f0 - bautba; ratio < 0.728f0 && (ratio = 0.728f0)
        hhe = hhe * ratio
    elseif imodty == 5                                        # lodgepole pine
        batem = bat; batem < 20.0f0 && (batem = 20.0f0)
        agetem = ap; aptem = agetem
        agetem < 30.0f0 && (agetem = 30.0f0)
        agetem > 200.0f0 && (agetem = 200.0f0)
        ccftem = ccf - 125.0f0; ccftem < 0.0f0 && (ccftem = 0.0f0)
        hhe = 9.89331f0 - 0.19177f0 * agetem + 0.00124f0 * agetem * agetem -
              0.00082f0 * ccftem * si + 0.01387f0 * agetem * si -
              0.0000455f0 * agetem * agetem * si
        aptem <= 30.0f0 && (hhe = (hhe / agetem) * aptem)
        ratio = 1.0f0 - bautba; ratio <= 0.742f0 && (ratio = 0.742f0)
        hhe = hhe * ratio
    else
        hhe = 0.0f0
    end

    # ---- UNEVEN-AGED HHU / direct HTGI by species ----
    if is == 1 || is == 2                                     # sub-alpine / corkbark fir
        if imodty <= 2
            hhu = 4.514294f0 * fpow(si, 0.755380f0) *
                  fpow(1.0f0 - fexp(-0.080869f0 * dp), 1.409884f0 * fpow(batem, 0.003919f0)) + 4.5f0
        else
            hhu = (15.5f0 + 1.1f0 * si) *
                  fpow(1.0f0 - fexp(-0.097152f0 * dp), 4.698567f0 * fpow(batem, -0.252630f0)) + 4.5f0
        end
    elseif is == 3                                            # Douglas-fir
        batem = bat; batem < 0.8f0 && (batem = 0.8f0)
        hhu = 13.096420f0 * fpow(si, 0.480509f0) *
              fpow(1.0f0 - fexp(-0.077408f0 * dp), 1.237589f0 * fpow(batem, -0.063297f0)) + 4.5f0
    elseif is == 4                                            # grand fir (direct)
        con = 2.03035f0 - 0.6458f0 - 0.00013358f0 * h * h - 0.09775f0 * flog(dp) + 0.23315f0 * flog(h)
        htgi = fexp(con + 0.62144f0 * flog(dgi)) + 0.4809f0
        temsi = si; temsi < 40.0f0 && (temsi = 40.0f0); temsi > 120.0f0 && (temsi = 120.0f0)
        adjfac = temsi <= 80.0f0 ? 0.1f0 + 0.0125f0 * temsi : -0.7f0 + 0.0225f0 * temsi
        htgi *= adjfac; ihtg = 1
    elseif is == 5                                            # white fir
        batem = bat; batem < 0.8f0 && (batem = 0.8f0)
        hhu = 13.822088f0 * fpow(si, 0.462393f0) *
              fpow(1.0f0 - fexp(-0.075766f0 * dp), 1.312638f0 * fpow(batem, -0.040708f0)) + 4.5f0
    elseif is == 6                                            # mountain hemlock (direct)
        con = 1.74090f0 - 0.6458f0 - 0.0000446f0 * h * h - 0.09775f0 * flog(dp) + 0.23315f0 * flog(h)
        htgi = fexp(con + 0.34003f0 * flog(dgi)) + 0.4809f0
        temsi = si; temsi < 40.0f0 && (temsi = 40.0f0); temsi > 70.0f0 && (temsi = 70.0f0)
        adjfac = 0.36f0 + 0.012f0 * temsi
        htgi *= adjfac; ihtg = 1
    elseif is == 7                                            # western red cedar (direct)
        con = 2.21104f0 - 0.9941f0 - 0.00003631f0 * h * h - 0.1219f0 * flog(dp) + 0.23315f0 * flog(h)
        htgi = fexp(con + 0.37042f0 * flog(dgi)) + 0.4809f0
        temsi = si; temsi < 40.0f0 && (temsi = 40.0f0); temsi > 110.0f0 && (temsi = 110.0f0)
        adjfac = 0.0875f0 + 0.01375f0 * temsi; adjfac < 1.0f0 && (adjfac = 1.0f0)
        htgi *= adjfac; ihtg = 1
    elseif is == 8                                            # western larch (direct)
        con = 1.81759f0 + 0.1433f0 - 0.00002607f0 * h * h - 0.3899f0 * flog(dp) + 0.23315f0 * flog(h)
        htgi = fexp(con + 0.75756f0 * flog(dgi)) + 0.4809f0
        temsi = si; temsi < 40.0f0 && (temsi = 40.0f0); temsi > 120.0f0 && (temsi = 120.0f0)
        adjfac = 0.23337f0 + 0.008333f0 * temsi
        htgi *= adjfac; ihtg = 1
    elseif is == 10                                           # limber pine (direct, logistic)
        ihtg = 1
        d10 = dp + dgi / bark
        if dp > 45.1f0 || h > 94.5f0 || d10 > 45.1f0
            htgi = 0.1f0
        else
            y1 = (dp - 0.1f0) / 45.0f0
            y2 = (h - 4.5f0) / 90.0f0
            fby1 = flog(y1 / (1.0f0 - y1))
            fby2 = flog(y2 / (1.0f0 - y2))
            z = (0.30546f0 + 0.94823f0 * fby2 - 0.70453f0 * (1.64770f0 + 1.35015f0 * fby1)) *
                fpow(1.0f0 - 0.70453f0 * 0.70453f0, -0.5f0)
            psi = 2.46480f0 * fpow((d10 - 0.1f0) / (45.1f0 - d10), 1.00316f0) *
                  fexp(z * fpow(1.0f0 - 0.70453f0 * 0.70453f0, 0.5f0) / 0.94823f0)
            h2 = ((psi / (1.0f0 + psi)) * 90.0f0) + 4.5f0
            h2 < h && (h2 = h + 0.1f0)
            htgi = h2 - h
            temsi = si; temsi < 20.0f0 && (temsi = 20.0f0); temsi > 60.0f0 && (temsi = 60.0f0)
            adjfac = temsi < 40.0f0 ? 0.2f0 + 0.015f0 * temsi : -0.1f0 + 0.0225f0 * temsi
            htgi = htgi * adjfac
        end
    elseif is == 11 || is == 14                               # lodgepole / whitebark pine
        batem = bat; batem < 20.0f0 && (batem = 20.0f0)
        hhu = (8.5f0 + 1.1f0 * si) *
              fpow(1.0f0 - fexp(-0.085004f0 * dp), 1.709643f0 * fpow(batem, -0.163186f0)) + 4.5f0
    elseif is == 9 || is == 12 || is == 16 || (23 <= is <= 27) || (29 <= is <= 35) || is == 37
        hhu = 42.269377f0 * fpow(1.0f0 - fexp(-0.165687f0 * dp), 1.184734f0) + 4.5f0
    elseif is == 13 || is == 36                               # ponderosa / Chihuahua pine
        if imodty == 1
            hhu = 24.244690f0 * fpow(si, 0.343864f0) *
                  fpow(1.0f0 - fexp(-0.069180f0 * dp), 1.251384f0 * fpow(batem, -0.272018f0)) + 4.5f0
        elseif imodty == 2
            hhu = 40.78321f0 * fpow(si, 0.332614f0) *
                  fpow(1.0f0 - fexp(-0.021471f0 * dp), 0.922811f0 * fpow(batem, -0.133923f0)) + 4.5f0
        else
            batem = bat * 0.01f0; batem < 1.0f0 && (batem = 1.0f0)
            hhu = 32.108633f0 * fpow(si, 0.276926f0) *
                  fpow(1.0f0 - fexp(-0.057766f0 * dp), 0.984340f0 * fpow(batem, -0.169876f0)) + 4.5f0
        end
    elseif is == 15                                           # western white pine
        batem = bat; batem < 0.8f0 && (batem = 0.8f0)
        hhu = 18.967185f0 * fpow(si, 0.379790f0) *
              fpow(1.0f0 - fexp(-0.071482f0 * dp), 1.159608f0 * fpow(batem, -0.099449f0)) + 4.5f0
    elseif is == 17 || is == 19                               # blue / white spruce
        batem = bat; batem < 0.8f0 && (batem = 0.8f0)
        hhu = 54.180173f0 * fpow(si, 0.177962f0) *
              fpow(1.0f0 - fexp(-0.089253f0 * dp), 1.533535f0 * fpow(batem, -0.028852f0)) + 4.5f0
    elseif is == 18                                           # Engelmann spruce
        if imodty <= 2
            hhu = 10.616238f0 * fpow(si, 0.549461f0) *
                  fpow(1.0f0 - fexp(-0.087283f0 * dp), 1.488355f0 * fpow(batem, -0.027226f0)) + 4.5f0
        else
            hhu = (15.5f0 + 1.1f0 * si) *
                  fpow(1.0f0 - fexp(-0.110383f0 * dp), 6.262899f0 * fpow(batem, -0.286055f0)) + 4.5f0
        end
    elseif is == 20 || is == 21 || is == 22 || is == 28 || is == 38   # aspen/birch/cottonwood/OH
        if imodty <= 2
            hhu = 14.187987f0 * fpow(si, 0.416525f0) *
                  fpow(1.0f0 - fexp(-0.126806f0 * dp), 1.310744f0 * fpow(batem, -0.245126f0)) + 4.5f0
        else
            batem = bat; batem < 10.0f0 && (batem = 10.0f0)
            hhu = (-2.04f0 + 1.4534f0 * si) *
                  fpow(1.0f0 - fexp(-0.058112f0 * dp), 1.894400f0 * fpow(batem, -0.192979f0)) + 4.5f0
        end
    else
        hhu = 0.0f0
    end

    return hhe, hhu, ihtg, htgi
end

# HTOSI(6, MAXSP) — height-to-site adjust factor by (IMODTY 1-6, species) (cr/htgf.f DATA).
const _CR_HTOSI = Float32[
  1.25 1.25 1.18 1.00 1.20 1.00 1.00 1.00 1.00 1.00 1.20 1.00 1.20 1.20 1.20 1.00 1.20 1.20 1.20 1.00 1.15 1.15 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.20 1.15 1.15
  1.25 1.25 1.18 1.00 1.20 1.00 1.00 1.00 1.00 1.00 1.15 1.00 1.20 1.15 1.20 1.00 1.20 1.20 1.20 1.00 1.15 1.15 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.20 1.15 1.15
  1.13 1.13 1.10 1.10 1.13 1.10 1.10 1.10 1.00 1.07 1.13 1.00 1.10 1.10 1.10 1.00 1.15 1.15 1.15 1.00 1.05 1.05 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.10 1.05 1.15
  1.15 1.15 1.18 1.00 1.15 1.00 1.00 1.00 1.00 1.00 1.10 1.00 1.15 1.05 1.15 1.00 1.10 1.10 1.10 1.00 1.05 1.05 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.15 1.05 1.05
  1.25 1.25 1.25 1.10 1.25 1.10 1.10 1.10 1.00 1.07 1.30 1.00 1.25 1.20 1.20 1.00 1.20 1.20 1.20 1.00 1.18 1.18 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.25 1.15 1.20
  1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 1.00 ]

# Breast-high-age adjustment for AP (cr/htgf.f:172-190), IMODTY 1/2/4 only.
@inline function _cr_bhage_adjust(ap::Float32, imodty::Int, is::Int, ssite::Float32)
    (imodty == 1 || imodty == 2 || imodty == 4) || return ap
    if is == 20 || is == 28 || is == 38 || is == 14
        ap -= 4.5f0 / (0.1f0 + ssite / 50.0f0)
    elseif imodty == 1
        tsite = ssite < 30.0f0 ? 30.0f0 : ssite
        ap -= 4.5f0 / (-0.642f0 + 0.02285f0 * tsite)
    elseif imodty == 2
        ap -= 4.5f0 / (0.25f0 + 0.00467f0 * ssite)
    elseif imodty == 4
        tsite = ssite < 20.0f0 ? 20.0f0 : ssite
        ap -= 4.5f0 / (-0.22f0 + 0.0155f0 * tsite)
    end
    ap < 1.0f0 && (ap = 1.0f0)
    return ap
end

"""
    height_growth!(s, ::CentralRockies; scale=1)

CR periodic height growth (cr/htgf.f). Per tree ≥0.5" DBH and >4.5 ft: twin GEMHT calls (current + future
age) meshed into HTG (even-aged, or even/uneven blend when AGERNG>40 & BA≥70), aspen/birch ASPFAC, HTCON
calibration × SCALE × XHMULT, mistletoe (=1), SIZCAP(·,4) cap. Small trees defer to regent (HTG=0 for now).
The stochastic ZZRAN term fires only when DGSD>0 (crt01 default 0 ⇒ deterministic). Writes `t.ht_growth`.
"""
function height_growth!(s::StandState, ::CentralRockies; scale::Float32 = 1.0f0)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    imodty = Int(p.model_type)
    ba = p.basal_area
    dens = s.density
    agerng = _cr_agerng(t)
    cur_year = current_cycle_year(s)
    dgsd = s.control.dg_sd

    # BADIST BAU (BA-above-class) — same pre-pass as dgf! (cr/htgf.f reads BAU from DGF's BADIST).
    bau = _cr_badist_bau(t)

    # cr/htgf.f DO 400 ISPC / DO 300 I3 / I=IND1(I3): the ZZRAN draws below follow IND1 (species-major, lineage order).
    # PROB≤0 and small (→ REGENT) records reach label 161 with HTG=0 (cr/htgf.f:145-154), so TEMHTG and the size cap
    # (:327-357) apply to every record (one above the cap leaves HTGF with HTG=0.1).
    last = 0
    D = dbg(s, "HTGF")
    D && rpt(s, "( ' HTGF MULT=',F10.3,'SCALE=',F10.3)", _dbg_xhmult(s)..., scale)
    @inbounds for i in species_major_order(s)
        d = t.dbh[i]; hnow = t.height[i]; sp = Int(t.species[i])
        if t.tpa[i] <= 0.0f0 || d < 0.5f0 || hnow <= 4.5f0
            t.temhtg[i] = 0f0; t.ht_growth[i] = htgf_cap(0f0, hnow, s.control.sp_size_cap[sp, 4])
            dbg_any(s) && _tr_mishgf0(s, i)
            D && dbg_mark(s, i)
            continue
        end
        last = i
        ssite = p.sp_site_index[sp]
        icls = trunc(Int, d + 1.0f0); icls > 41 && (icls = 41)
        bark = cr_bratio(sd, sp, d, imodty)
        xhmult = active_multiplier(s.control, :htg, sp, cur_year)
        # ZZRAN stochastic increment (htgf.f:288-294): rejection-sampled BACHLO(0,1,RANN) with |z|≤DGSD.
        zzran = 0.0f0
        if dgsd > 0.0f0
            while true
                zzran = bachlo(s.rng, 0.0f0, 1.0f0)
                (zzran <= dgsd && zzran >= -dgsd) && break
            end
        end
        mis = _mis_hg_mult(s, i)
        htg = _cr_htg_tree(imodty, sp, ssite, _CR_HTOSI[imodty, sp], d, hnow, bark,
            bau[icls] / ba, dens.point_ccf[Int(t.plot_id[i])], t.diam_growth[i], t.birth_age[i],
            agerng, ba, t.crown_ratio[i], c.htg_cor[sp], scale, xhmult, zzran;
            mis, dstag = c.istagf[sp] != 0 ? c.dstag : nothing, T = D ? s : nothing, i)
        dbg_any(s) && _tr_mishgf(s, Int(i), mis)          # cr/htgf.f:326, behind the lines of GEMHT
        D && dbg_mark(s, i)
        t.temhtg[i] = htg                                 # cr/htgf.f:327 TEMHTG (copies: htgf_triple_cap!)
        t.ht_growth[i] = htgf_cap(htg, hnow, s.control.sp_size_cap[sp, 4])   # :331-334 SIZCAP(ISPC,4)
    end
    if last > 0
        # cr/htgf.f:194-203 has GEMHT's direct-estimate flag in IHTG of COMMON /CONTRL/, where the GROWTH card's height type was:
        # the last record's value stays, and FVSSTAND reads it (fvsstd.f:263)
        sp = Int(t.species[last]); d = t.dbh[last]
        s.control.growth_ihtg = Int32(cr_gemht(imodty, p.sp_site_index[sp], d, t.height[last], sp, ba, 50f0, 0.5f0, 100f0, 1f0, cr_bratio(sd, sp, d, imodty))[3])
    end
    return s
end

"""
    _cr_htg_tree(...) -> HTG

The per-tree cr/htgf.f height-increment computation (single source of truth for `height_growth!`
and the validation replay). `birth_age` = raw ABIRTH (the BH-age adjust + LPP-H30 use it directly).
Deterministic: the ZZRAN stochastic term (DGSD>0) is omitted — the caller adds it when enabled.
"""
function _cr_htg_tree(imodty::Int, sp::Int, ssite::Float32, adjust::Float32, d::Float32, hnow::Float32,
                      bark::Float32, bautba::Float32, pccfi::Float32, dgi::Float32, birth_age::Float32,
                      agerng::Float32, ba::Float32, pct::Float32, htcon::Float32, scale::Float32,
                      xhmult::Float32, zzran::Float32 = 0.0f0; tt_ncoh::Bool = false, mis::Float32 = 1f0,
                      dstag::Union{Nothing,Float32} = nothing, T = nothing, i::Int = 0)::Float32     # T: the stand when HTGF's DEBUG is on
    ap = _cr_bhage_adjust(birth_age, imodty, sp, ssite)
    hhe1, hhu1, ihtg, htgi = cr_gemht(imodty, ssite, d, hnow, sp, ba, ap, bautba, pccfi, dgi, bark)
    # TT NC/OH (tt/htgf.f:332-399) inlines GEMHT: the even-aged HHE is the IMODTY=4 curve (as above), but the uneven-aged
    # HHU is the cottonwood form (-2.04+1.4534·SITE)·(1-EXP(-0.058112·D))**(1.8944·BATEM**-0.192979)+4.5 with BATEM=MAX(BA,10).
    # `sp` here is the TT index (15/18), which in CR numbering is western white pine — so the CR species dispatch gave the
    # wrong HHU. HHU only enters through the AGERNG>40 & BA≥70 blend (FIA TT 2806841010690 cycle 3: live XWT 0.132,
    # HHU1 46.94 for D4.14 vs jl's WWP form).
    tt_batem = ba < 10.0f0 ? 10.0f0 : ba
    tt_hhu(dp) = (-2.04f0 + 1.4534f0 * ssite) * fpow(1.0f0 - fexp(-0.058112f0 * dp), 1.8944f0 * fpow(tt_batem, -0.192979f0)) + 4.5f0
    tt_ncoh && (hhu1 = tt_hhu(d); ihtg = 0)
    local htg::Float32
    e2 = u2 = xw = 0f0; e1 = hhe1
    if T !== nothing && !tt_ncoh
        rptl(T, " IN HTGF 1ST CALL TO GEMHT ARGS= ", imodty, 0f0, 0f0, ssite, d, hnow, sp, ba, ap, bautba, pccfi, dgi, bark, 0, 0f0)
        rptl(T, " RETURN FROM 1ST GEMHT HHE1,HHU1,IHTG,", "HTGI= ", hhe1, hhu1, Int(ihtg), htgi)
    end
    if ihtg == 1
        htg = htgi * adjust
    else
        agefut = ap + 10.0f0
        dfut = d + dgi / bark
        hhe2, hhu2, _, _ = cr_gemht(imodty, ssite, dfut, hnow, sp, ba, agefut, bautba, pccfi, dgi, bark)
        tt_ncoh && (hhu2 = tt_hhu(dfut))
        if T !== nothing && tt_ncoh
            r = max(1f0 - bautba, 0.728f0)
            rptl(T, " IN HTGF 1ST CALL TO GEMHT= ", hhe1, hhu1, ssite, d, ap, max(ap, 30f0), bautba, r)
            rptl(T, " IN HTGF 2ND CALL TO GEMHT= ", hhe2, hhu2, ssite, dfut, agefut, max(agefut, 30f0), bautba, r)
        elseif T !== nothing
            rptl(T, " IN HTGF 2ND CALL TO GEMHT ARGS= ", imodty, 0f0, 0f0, ssite, dfut, hnow, sp, ba, agefut, bautba, pccfi, dgi, bark, Int(ihtg), htgi)
            rptl(T, " RETURN FROM 2ND GEMHT HHE2,HHU2= ", hhe2, hhu2)
        end
        if imodty == 3
            hhe2 = hhe1; hhe1 = hnow
        end
        htg = (hhe2 - hhe1) * adjust
        if imodty == 5 && birth_age <= 31.0f0
            tccf = pccfi; tccf <= 125.0f0 && (tccf = 0.0f0)
            h30 = 5.25621f0 + 0.37515f0 * ssite - 0.00082f0 * tccf * ssite
            h30 = h30 * birth_age / 31.0f0
            thtg = h30 - hnow
            # htgf.f:251-255: the H30 replacement also resets HHE2=H30, HHE1=HT — which the AGERNG>40 blend
            # below reads as HGE=(HHE2-HHE1)*ADJUST (regcal fixture sapling AF D=1.2: large HTG 4.1776 = live, was 3.915).
            if thtg > htg
                htg = thtg; hhe2 = h30; hhe1 = hnow
            end
        end
        if agerng > 40.0f0 && ba >= 70.0f0
            if pct <= 10.0f0
                htg = hhu2 - hhu1
            elseif pct > 10.0f0 && pct < 40.0f0
                hge = (hhe2 - hhe1) * adjust
                hgu = hhu2 - hhu1
                xwt = ((pct - 10.0f0) * (10.0f0 / 3.0f0)) / 100.0f0
                htg = xwt * hge + (1.0f0 - xwt) * hgu; xw = xwt
            end
        end
        e1 = hhe1; e2 = hhe2; u2 = hhu2
        if sp == 20 || sp == 28
            temsi = ssite; temsi < 30.0f0 && (temsi = 30.0f0); temsi > 90.0f0 && (temsi = 90.0f0)
            htg = htg * (0.6253f0 + 0.00583f0 * temsi)
        end
    end
    T !== nothing && T.control.dg_sd > 0f0 && rpt(T, _F_HTGF_9984, i, htg, zzran, scale)
    htg = htg + zzran * 0.1f0                          # ZZRAN stochastic increment (htgf.f:295)
    # htgf.f:300 (tt/htgf.f:434): ISTAGF ≠ 0 ⇒ HTG·(DSTAG+1)·0.5 — `dstag` passed only for a flagged species
    dstag === nothing || (htg = htg * (dstag + 1f0) * 0.5f0)
    htg < 0.1f0 && (htg = 0.1f0)                        # floor AFTER the random add (htgf.f:301)
    T === nothing || rptl(T, " HTGF I,ISPC,XWT,HHE1,HHE2,HHU1,HHU2,HT,HTG = ", i, sp, xw, e1, e2, hhu1, u2, hnow, htg)
    htg = htg * fexp(htcon) * scale * xhmult            # HTCON calib × SCALE × XHMULT
    htg *= mis                                          # cr/htgf.f:326 HTG·MISHGF (MISTHMOD; 1 by default) = TEMHTG
    return htg
end

# BADIST BA-above-dbh-class (cr/badist.f) — same as dgf!'s inline pre-pass; summed in tree-index
# order (i=1:n) for Float32 bit-exactness. htgf reads BAU from DGF's earlier BADIST.
function _cr_badist_bau(t, dbh::AbstractVector{Float32} = t.dbh)
    bau = zeros(Float32, 41); totba = 0.0f0
    @inbounds for i in 1:t.n
        t.height[i] < 4.5f0 && continue
        tdbh = dbh[i]; icls = trunc(Int, tdbh + 1.0f0); icls > 41 && (icls = 41)
        tdbh < 1.0f0 && (tdbh = 1.0f0)
        treeba = 0.0054542f0 * tdbh * tdbh * t.tpa[i]
        totba += treeba; bau[icls] += treeba
    end
    bau[1] = totba - bau[1]; bau[1] < 0.0f0 && (bau[1] = 0.0f0)
    @inbounds for j in 2:41
        bau[j] = bau[j-1] - bau[j]; bau[j] < 0.0f0 && (bau[j] = 0.0f0)
    end
    return bau
end

# AGERNG (cr/dgf.f + htgf.f): birth-age range over established trees (ABIRTH>1, HT>4.5); else 1000.
function _cr_agerng(t)
    young = 1000.0f0; old = 0.0f0; anyage = false
    @inbounds for i in 1:t.n
        ab = t.birth_age[i]
        (ab <= 1.0f0 || t.height[i] <= 4.5f0) && continue
        anyage = true; ab < young && (young = ab); ab > old && (old = ab)
    end
    return anyage ? abs(old - young) : 1000.0f0
end

# cr_fndag (cr/fndag.f) — invert the even-aged site height curve to find the total age (SITAGE) at which a
# tree of species `sp`/site `site` reaches height `rht`. Linear search AP=10 step 5 up to AGEMAX (fndag.f:100),
# stop when HH≥RHT or |HH−RHT|<2, + breast-high adjust (fndag.f:9990). Aspen/birch/pinyon use a closed form.
# Used by _cr_dub_ages! to dub ABIRTH for un-aged inventory trees (cratet.f:552) — else htgf's AP floors to 1
# and tall trees over-grow height 2-3× (the TopHt divergence).
function cr_fndag(imodty::Int, site::Float32, rht::Float32, bautba::Float32, relden::Float32, sp::Int; T = nothing, i::Int = 0)::Float32
    if sp == 20 || sp == 28 || sp == 38 || sp == 14 ||
       (imodty == 3 && (sp == 21 || sp == 22 || sp == 16 || (29 <= sp <= 32) || sp == 37))
        agetem = fpow(rht * 12.0f0 * 2.54f0 / 26.9825f0, 0.8509f0)
        return agetem + 4.5f0 / (0.1f0 + site / 50.0f0)
    end
    agemax = imodty == 3 ? 165.0f0 : imodty == 5 ? 200.0f0 : 210.0f0
    m = 1 <= imodty <= 5 ? imodty : 1                          # IMODTY 6 → 1 (fndag.f:6000 GO TO 1000)
    ap = 10.0f0; agetem = ap
    while true
        agetem = ap; agetem > agemax && (agetem = agemax)
        local hh::Float32
        if m == 3
            htmax = (site + 0.3846f0) * 1.2999886f0
            rht >= htmax && return 165.0f0
            hh = (site + 0.3846f0) * (-0.5234f0 + 1.8234f0 * fexp(-fpow(1.0989f0 - 0.006105f0 * agetem, 2.35f0)))
            hh *= max(1.0f0 - bautba, 0.793f0)
        elseif m == 4
            agetem < 30.0f0 && (agetem = 30.0f0)
            hh = (2.75780f0 * fpow(site, 0.83312f0)) *
                 fpow(1.0f0 - fexp(-0.015701f0 * agetem), 22.71944f0 * fpow(site, -0.63557f0)) + 4.5f0
            hh *= max(1.0f0 - bautba, 0.728f0)
        elseif m == 5
            agetem < 30.0f0 && (agetem = 30.0f0)
            ccftem = relden - 125.0f0; ccftem < 0.0f0 && (ccftem = 0.0f0)
            hh = 9.89331f0 - 0.19177f0 * agetem + 0.00124f0 * agetem * agetem -
                 0.00082f0 * ccftem * site + 0.01387f0 * agetem * site - 0.0000455f0 * agetem * agetem * site
            hh *= max(1.0f0 - bautba, 0.742f0)
        elseif m == 1
            T === nothing || rptl(T, " IN FNDAG1 I,SITE,RHT,BAUTBA,ISPC,", "AGETEM= ", i, site, rht, bautba, sp, agetem)
            hg = 109.559129f0 * fpow(1.0f0 - 0.975884f0 * fexp(-0.014377f0 * agetem), 1.289266f0) + 4.5f0
            hl = 72.512644f0 * fpow(1.0f0 - 0.876961f0 * fexp(-0.020066f0 * agetem), 2.016632f0)
            hh = -((hg - hl) * ((82.488f0 - site) / 26.279f0)) + hg
            hh *= max(1.0f0 - bautba, 0.768f0)
        else                                                   # m == 2
            T === nothing || rptl(T, " IN FNDAG2 I,SITE,RHT,BAUTBA,ISPC,", "AGETEM= ", i, site, rht, bautba, sp, agetem)
            hg = 106.493954f0 * fpow(1.0f0 - 0.938775f0 * fexp(-0.016066f0 * agetem), 1.550720f0) + 4.5f0
            hl = 78.078735f0 * fpow(1.0f0 - 0.843715f0 * fexp(-0.020412f0 * agetem), 2.280435f0)
            hh = -((hg - hl) * ((81.5585f0 - site) / 21.7149f0)) + hg
            hh *= max(1.0f0 - bautba, 0.768f0)
        end
        (abs(hh - rht) < 2.0f0 || hh > rht) && break
        ap += 5.0f0
        ap > agemax && return agemax
    end
    tage = agetem
    if imodty == 1
        tsite = site < 30.0f0 ? 30.0f0 : site; tage += 4.5f0 / (-0.642f0 + 0.02285f0 * tsite)
    elseif imodty == 2
        tage += 4.5f0 / (0.25f0 + 0.00467f0 * site)
    elseif imodty == 4
        tsite = site < 20.0f0 ? 20.0f0 : site; tage += 4.5f0 / (-0.22f0 + 0.0155f0 * tsite)
    end
    return tage
end

# _cr_dub_ages! (cr/cratet.f:540-552 + FINDAG) — dub ABIRTH from the current height for inventory trees with no
# measured age (birth_age ≤ 0 or > 999). Runs once at setup (before the first height growth); gradd.f:205 then
# increments birth_age by FINT each cycle. Site = per-species SITEAR; BAUTBA = BAU(dbh-class)/BA.
# cratet.f:503-522 MISSCR: any live or cycle-0 dead record with ICR≤0 (evaluated BEFORE the LSTART crown dub fills them).
function cr_any_missing_crown(s::StandState)
    t = s.trees
    @inbounds for i in 1:(t.n + t.ndead)
        t.crown_pct[i] <= 0 && return true
    end
    return false
end

function _cr_dub_ages!(s::StandState; misscr::Union{Nothing,Bool} = nothing, compress::Bool = false)
    p, t = s.plot, s.trees
    imodty = Int(p.model_type)
    misscr === nothing && !compress && (misscr = cr_any_missing_crown(s))
    # cratet.f:501-522: BADIST (which populates BAU, read as BAUTBA by FINDAG) runs BEFORE the age dub ONLY when
    # MISSCR — any LIVE (1:n) or cycle-0 DEAD (recent-mortality, n+1:n+ndead) tree with a missing crown ratio
    # (ICR≤0) — triggers `CALL CROWN`. Else BAU is still 0 at the dub ⇒ BAUTBA=RELDEN=0. Reproducing this gate is
    # what makes the dubbed ages (hence TopHt) match: a stand with a history-8 dead tree (no crown) uses the
    # populated BADIST; an all-live stand uses 0. (A blanket 0 or a blanket fresh-compute is wrong either way.)
    # cratet.f:93/175 CALL DENSE runs BEFORE the findag dub (cratet.f:540) with LSTART=.TRUE. — so DENSE loads WK3
    # with BACKDATED diameters (dense.f:55/128 WK3=sqrt(d²·r), r from the measured DG; unmeasured trees use the
    # stand-avg BAGR). BADIST (badist.f:45-46) then builds the BAU "BA-above-class" array from those WK3 (backdated)
    # dbh, and findag divides BAU(ICLS)/BA where ICLS = IFIX(current-DBH+1) (cratet.f:548 D1=DBH(I), CURRENT) but the
    # BA denominator is the BACKDATED calibration-density BA. Using the CURRENT-dbh density here over-estimates BAUTBA
    # (RATIO=1−BAUTBA too low ⇒ over-aged ⇒ TopHt/volume under-grow). Measured on crt01: 4/27 ages off +5..+30 yr.
    # BA and RELDEN are COMMON as the cratet.f:175 backdating DENSE left them — over live AND the cycle-0 dead records
    # (dead PROB ×FINT/FINTM, IMC-9 WK3=0) — i.e. the crown_init_lstart_dead_inclusive! snapshot, so this runs after
    # it. RELDEN is set whether or not CROWN ran (fndag.f IMODTY 5 CCFTEM=RELDEN−125). A live-only recompute put
    # RELDEN at 150.98 for the CR regcal fixture: DF D=10.4 H=55 aged 55 vs live 60 ⇒ HTGF AP 55 ⇒ HTG 7.764 vs 7.463.
    c = s.calib
    bau = nothing
    ba = c.cratet_ba; relden = c.cratet_relden
    if compress
        # ESCPRS/COMCUP (findag_dub_missing!): COMMON BA/RELDEN/BAU of the moment — a fresh BADIST of the current list;
        # unreachable in practice (cr/findag.f floors SITAGE at 1, so CRATET aged every record; regen TRAGE≥2, sprouts IFINT).
        bau = _cr_badist_bau(t); ba = p.basal_area; relden = p.relative_density
    elseif misscr
        saved_dbh = Float32[t.dbh[i] for i in 1:t.n]
        _backdate_dbh!(s)                              # DENSE: t.dbh := WK3 (backdated, calibration-period dbh)
        bau = _cr_badist_bau(t)                        # CROWN's BADIST (LSTART ⇒ TDBH=WK3) over the live records
        @inbounds for i in 1:t.n; t.dbh[i] = saved_dbh[i]; end   # restore CURRENT dbh (ICLS + downstream use it)
    end
    dbg_any(s) && (_mrep(s).e[:dbg_bau] = (bau, ba, relden))     # for FINDAG's trace
    @inbounds for i in 1:t.n
        ab = t.birth_age[i]
        (ab > 0.0f0 && (compress || ab <= 999.0f0)) && continue   # already aged (cratet.f:541; escprs.f:75 ≤0 only)
        sp = Int(t.species[i]); h = t.height[i]
        h <= 0.0f0 && continue
        bautba = 0.0f0
        if bau !== nothing
            icls = trunc(Int, t.dbh[i] + 1.0f0); icls > 41 && (icls = 41)   # CURRENT dbh (cratet.f:548 D1=DBH)
            bautba = bau[icls] / ba; bautba < 0.0f0 && (bautba = 0.0f0)          # findag.f BAUTBA=BAU(ICLS)/BA
        end
        sitage = cr_fndag(imodty, p.sp_site_index[sp], h, bautba, relden, sp)
        sitage > 0.0f0 && (t.birth_age[i] = sitage)   # cratet.f FINDAG: IF(SITAGE>0)ABIRTH=SITAGE — LBIRTH (age_known) stays as input (intree.f)
    end
    return s
end
