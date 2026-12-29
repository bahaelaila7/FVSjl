# =============================================================================
# height_growth.jl (teton) — TT large-tree height growth (tt/htgf.f). Chunk 4.
#
# ttt01 species (WB/AS/LP/ES/AF) use the DEFAULT case = the Schreuder-Hafley SBB
# bivariate height-DBH model (tt/htgf.f:590). Height comes AFTER DG (uses DIA=DBH+DG/BARK).
#   IICR=INT(ICR/10+0.5) cap9; KEYCR = IICR≤2?1 : IICR≤7?2 : 3; JSPC = sp≤10?sp : sp14?6 : 11;
#   K=(JSPC−1)·3+KEYCR.  COF(L,K)=TT_HTCOF[K,L].  XI1=0.1, XI2=4.5.
#   OOB (HT≤4.5 | DBH≥XI1+COF1 | HT≥XI2+COF2 | DBH≤0.1) → HTG=0.1.
#   Y1=(DBH−XI1)/COF1; Y2=(HT−XI2)/COF2; FBY=logit; Z=(COF4+COF6·FBY2−COF7·(COF3+COF5·FBY1))·(1−COF7²)^−0.5;
#   ZBIAS=AZBIAS+BZBIAS·ELEV (0 if ELEV<55|>80; sp6/14 use ELEV−20 + a ZADJ quadratic); Z−=ZBIAS.
#   DIA=DBH+DG/BARK; if XI1+COF1≤DIA → HTG=0.1; else PSI=COF8·((DIA−XI1)/(XI1+COF1−DIA))^COF9·exp(Z·√(1−COF7²)/COF6);
#   H=(PSI/(1+PSI))·COF2+XI2; HTG=max(H−HT,0.1).  Finalize: HTG·scale·XHMULT·exp(HTCON) (XHMULT=1; HTCON calib).
# DBH<1.5 (DEFAULT) → 0 here (REGENT small-tree, chunk 6). Non-DEFAULT species error (not in ttt01).
# =============================================================================

const _TT_XI1 = 0.1f0
const _TT_XI2 = 4.5f0
@inline _tt_default_ht(sp::Int) = sp <= 3 || sp == 5 || sp == 6 || (7 <= sp <= 9) || sp == 14 || sp == 17

# NC/OH (sp15,18) use the CR GENGYM even-aged height (htgf CASE(15,18) = IMODTY=4 spruce-fir RM-32 curve).
# Dub ABIRTH from height for un-aged NC/OH inventory trees (cratet.f FINDAG); else AP floors to 1 and tall
# trees over-grow. Only touches sp15/18 (ttt01 species use the SBB height, no age). Reuses cr_fndag (IMODTY=4).
function _tt_dub_ages!(s::StandState; compress::Bool = false)
    p, t = s.plot, s.trees
    # tt/findag.f also ages CASE(6,14) AS/MM from height (SITAGE=(H·2.54·12/26.9825)**(1/1.1752)) and CASE(13,16) BI/MC
    # by the SO site-curve search (AGMAX/HTMAX 100/100, 50/20 — the UT 21/20 table); ABIRTH feeds the Climate-FVS DMORT
    # BIRTHYR (clmorts.f:170). MEASURED FVStt_g16 2750433010690 CLIMATE: AS BIRTHYR 1961/1969 live, jl 2003 (ABIRTH 0)
    # ⇒ AS dClimMort 0.0045 live / 0.0014 jl.
    @inbounds for i in 1:t.n
        sp = Int(t.species[i]); (sp == 6 || sp == 14 || sp == 13 || sp == 16) || continue
        ab = t.birth_age[i]; (ab > 0f0 && (compress || ab <= 999f0)) && continue   # escprs.f:75 ABIRTH≤0 only
        h = t.height[i]
        sitage = (sp == 6 || sp == 14) ? fpow(h * 2.54f0 * 12f0 / 26.9825f0, 1f0 / 1.1752f0) :
                 _ut_findag_so(sp == 16 ? 20 : 21, h, p.sp_site_index[sp])[1]
        sitage > 0f0 && (t.birth_age[i] = sitage)
    end
    any(j -> (sp = Int(t.species[j]); sp == 15 || sp == 18), 1:t.n) || return s
    # BAU is zero here: tt/grinit.f:364 zeroes it per stand and only DGF (tt/dgf.f:432) calls BADIST — tt/crown.f does
    # not (unlike cr/crown.f), and cratet's DGDRIV runs after FINDAG (tt/cratet.f:672 vs :696). So FINDAG's
    # BAUTBA = BAU(ICLS)/BA (tt/findag.f:108) is 0 (live DEBUG on FIA TT 3069783010690: BAUTBA=0, EFFAGE 190 vs jl 220).
    # compress=true (ESCPRS/COMCUP, findag_dub_missing!): BAU from a fresh BADIST of the current list — see _ut_dub_ages!.
    bau = compress ? _cr_badist_bau(t) : nothing
    ba = p.basal_area <= 0f0 ? 25f0 : p.basal_area
    @inbounds for i in 1:t.n
        sp = Int(t.species[i]); (sp == 15 || sp == 18) || continue
        ab = t.birth_age[i]
        (ab > 0f0 && (compress || ab <= 999f0)) && continue
        h = t.height[i]; h <= 0f0 && continue
        bautba = 0f0
        if bau !== nothing
            icls = trunc(Int, t.dbh[i] + 1f0); icls > 41 && (icls = 41); icls < 1 && (icls = 1)
            bautba = ba > 0f0 ? bau[icls] / ba : 0f0; bautba < 0f0 && (bautba = 0f0)
        end
        sitage = cr_fndag(4, p.sp_site_index[sp], h, bautba, 0f0, sp)
        sitage > 0f0 && (t.birth_age[i] = sitage)   # cratet.f FINDAG: IF(SITAGE>0)ABIRTH=SITAGE — LBIRTH (age_known) stays as input (intree.f)
    end
    return s
end

# tt/htgf.f label 201 (:728-741), the tail every HTGF case falls into: HTG·SCALE·XHMULT·EXP(HTCON) (HTCON = ln HCOR2
# under READCORH, htgf.f HTCONS) and MISHGF (TT's HGPDMR is all 1) — TEMHTG.
@inline function _tt_htg_tail(ctl, sp::Int, h::Float32, htg::Float32, scale::Float32, cur_year, mis::Float32 = 1f0)::Float32
    htcon = (ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0f0) ? flog(ctl.htg_cor2[sp]) : 0f0
    htg = htg * scale * active_multiplier(ctl, :htg, sp, cur_year) * fexp(htcon)
    htg *= mis                                          # tt/htgf.f:734 HTG·MISHGF (= TEMHTG; the cap follows in height_growth!)
    return htg
end

function height_growth!(s::StandState, ::Teton; scale::Float32 = 1.0f0)
    p, t, c, ctl = s.plot, s.trees, s.calib, s.control
    elev = p.elevation
    relden = p.relative_density
    iage = Int(p.stand_age)
    cur_year = current_cycle_year(s); icyc = Int(ctl.cycle)
    zon = (elev >= 55f0 && elev <= 80f0)             # ZBIAS only active for ELEV∈[55,80]
    # NC/OH (sp15,18) GENGYM height needs the BADIST BA-above-class + stand age range (even/uneven blend)
    has_ncoh = any(j -> (sp = Int(t.species[j]); sp == 15 || sp == 18), 1:t.n)
    ht_bau = has_ncoh ? _tt_badist_bau(t) : nothing
    agerng = has_ncoh ? _cr_agerng(t) : 0f0
    # tt/htgf.f:268-276 DO 40 ISPC / DO 30 I3 / I=IND1(I3): the NC/OH ZZRAN draws (:424) follow the species-major
    # IND1 (post-TRIPLE lineage) order, not storage order — else NC and OH records swap deviates and, after a tripling
    # cycle, each NC record gets its lineage neighbour's (measured bare TT PLANT: every NC HTG from 2022 permuted).
    # Every record reaches label 201 (tt/htgf.f:728-765) — PROB≤0, small and REGENT-grown species with HTG=0 — so
    # TEMHTG and the size cap apply to all of them (a record above the cap leaves HTGF with HTG=0.1).
    D = dbg(s, "HTGF")
    if D
        rptl(s, "IN HTGF AT BEGINNING, HTCON=", view(c.htg_cor, 1:nspecies(s.variant)), " RMAI=", dbg_rmai(s), " ELEV=", elev)
        rptl(s, " HTGF MULT= ", _dbg_xhmult(s), "  SCALE= ", scale)
    end
    @inbounds for i in species_major_order(s)
        sp = Int(t.species[i]); h = t.height[i]
        htg = _tt_htg_large(s, i, sp, scale, elev, relden, iage, cur_year, icyc, zon, ht_bau, agerng, D)
        dbg_any(s) && _tr_mishgf0(s, i)
        D && dbg_mark(s, i)
        t.temhtg[i] = htg                                # tt/htgf.f:735 TEMHTG (copies: htgf_triple_cap!)
        t.ht_growth[i] = htgf_cap(htg, h, ctl.sp_size_cap[sp, 4])   # :739-742 SIZCAP(ISPC,4)
    end
    return s
end

# tt/htgf.f:277-734 one record's HTG up to TEMHTG (scaled, ·MISHGF, before the size cap); 0 for the records that skip
# the model.
function _tt_htg_large(s::StandState, i::Int, sp::Int, scale::Float32, elev::Float32, relden::Float32, iage::Int,
                       cur_year, icyc::Int, zon::Bool, ht_bau, agerng::Float32, D::Bool = false)::Float32
    p, t, c, ctl = s.plot, s.trees, s.calib, s.control
    @inbounds begin
        t.tpa[i] <= 0f0 && return 0f0
        d = t.dbh[i]; h = t.height[i]
        (d <= 0f0 || h <= 0f0) && return 0f0
        if sp == 10
            # tt/htgf.f:309-315 CASE(10) — PP from the CI variant (NOT SBB): direct HTG (no ZZRAN), then the common
            # label-201 tail (:728) like every other case: ·SCALE·XHMULT·exp(HTCON), MISHGF, SIZCAP. SCALE=FINT/YR is
            # 1 at 10-year cycles, so omitting it only showed under TIMEINT 5 (PP stand: 1995 HT 46.4 vs live 38.2).
            d < 1.5f0 && return 0f0
            con = 2.03035f0 + 0.7316f0 - 0.00013358f0 * h * h - 0.5657f0 * flog(d) + 0.23315f0 * flog(h)
            htg = fexp(con + 0.62144f0 * flog(t.diam_growth[i])) + 0.4809f0
            htg < 0.1f0 && (htg = 0.1f0)
            return _tt_htg_tail(ctl, sp, h, htg, scale, cur_year, mis_hg_mult(s, i))
        elseif sp == 13 || sp == 16
            # BI/MC, tt/htgf.f:447-585: REGENT replaces it below its 99-inch limit
            d < 1.5f0 && return 0f0
            D && (rptl(s, " IN HTGF, CALLING FINDAG I= ", i);
                  _dbg_mcbi!(s, i, sp, sp == 16 ? 20 : 21, scale, scale * active_multiplier(ctl, :htg, sp, cur_year) * fexp(c.htg_cor[sp])))
            htg, top = _mcbi_htg_core(sp == 16 ? 20 : 21, p.sp_site_index[sp], h, p.avg_height, Float32(t.crown_pct[i]))
            top && (htg = _tt_htg_tail(ctl, sp, h, htg, scale, cur_year))     # :463-465 scales here and again at label 201
            return _tt_htg_tail(ctl, sp, h, htg, scale, cur_year, mis_hg_mult(s, i))
        elseif sp == 4 || sp == 11 || sp == 12
            return 0f0                                   # PM/UJ/RM: height from REGENT
        elseif sp == 15 || sp == 18
            # NC/OH: htgf CASE(15,18) = CR GENGYM IMODTY=4 (RM-32 spruce-fir) even-aged/uneven-aged height.
            # DBH<0.5 | HT≤4.5 → small (regent, HTG stays 0). ADJUST=0.78+0.0023·SITEAR; reuse _cr_htg_tree.
            (d < 0.5f0 || h <= 4.5f0) && return 0f0
            ssite = p.sp_site_index[sp]
            bark = tt_bratio(sp, d)
            icls = trunc(Int, d + 1f0); icls > 41 && (icls = 41); icls < 1 && (icls = 1)
            ba = p.basal_area
            bautba = (ht_bau !== nothing && ba > 0f0) ? ht_bau[icls] / ba : 0f0
            ipccf = Int(t.plot_id[i])
            pccfi = (1 <= ipccf <= length(s.density.point_ccf)) ? s.density.point_ccf[ipccf] : 0f0
            zzr = 0f0
            if s.control.dg_sd > 0f0
                while true
                    zzr = bachlo(s.rng, 0f0, 1f0)
                    (zzr <= s.control.dg_sd && zzr >= -s.control.dg_sd) && break
                end
            end
            mis = _mis_hg_mult(s, i)
            htg = _cr_htg_tree(4, sp, ssite, 0.78f0 + 0.0023f0 * ssite, d, h, bark,
                bautba, pccfi, t.diam_growth[i], t.birth_age[i], agerng, ba,
                Float32(t.crown_ratio[i]), c.htg_cor[sp], scale, 1f0, zzr; tt_ncoh = true,
                mis, dstag = c.istagf[sp] != 0 ? c.dstag : nothing, T = D ? s : nothing, i)
            dbg_any(s) && _tr_mishgf(s, Int(i), mis)      # tt/htgf.f:733, behind the lines of GEMHT
            return htg
        elseif !_tt_default_ht(sp)
            # unreachable: 10, 4/11/12/13/16, 15/18 above and _tt_default_ht cover all 18 TT species
            error("TT height_growth!: species index $sp outside 1:18")
        end
        d < (sp == 14 ? 1.0f0 : 1.5f0) && return 0f0   # tt/htgf.f:284-303; small tree → REGENT (chunk 6); HTG stays 0
        # SBB coefficient row
        iicr = trunc(Int, Float32(t.crown_pct[i]) / 10f0 + 0.5f0); iicr > 9 && (iicr = 9)
        keycr = iicr <= 2 ? 1 : (iicr <= 7 ? 2 : 3)
        jspc = sp <= 10 ? sp : (sp == 14 ? 6 : 11)
        k = (jspc - 1) * 3 + keycr
        cof1 = TT_HTCOF[k, 1]; cof2 = TT_HTCOF[k, 2]; cof3 = TT_HTCOF[k, 3]
        cof4 = TT_HTCOF[k, 4]; cof5 = TT_HTCOF[k, 5]; cof6 = TT_HTCOF[k, 6]
        cof7 = TT_HTCOF[k, 7]; cof8 = TT_HTCOF[k, 8]; cof9 = TT_HTCOF[k, 9]
        htg = 0.1f0
        D && rpt(s, "(' COFS= ',9F10.4)", cof1, cof2, cof3, cof4, cof5, cof6, cof7, cof8, cof9)
        # OOB check (label 180) — else the SBB
        if h > 4.5f0 && (_TT_XI1 + cof1) > d && (_TT_XI2 + cof2) > h && d > 0.1f0
            y1 = (d - _TT_XI1) / cof1
            y2 = (h - _TT_XI2) / cof2
            fby1 = flog(y1 / (1f0 - y1))
            fby2 = flog(y2 / (1f0 - y2))
            z = (cof4 + cof6 * fby2 - cof7 * (cof3 + cof5 * fby1)) * fpow(1f0 - cof7 * cof7, -0.5f0)
            zbias = zon ? (sp == 6 || sp == 14 ? TT_AZBIAS[sp] + TT_BZBIAS[sp] * (elev - 20f0) :
                                                 TT_AZBIAS[sp] + TT_BZBIAS[sp] * elev) : 0f0
            (z - zbias >= 2f0 && zbias < 0f0) && (zbias = 0f0)
            z -= zbias
            if sp == 6 || sp == 14
                zadj = 0.1f0 - 0.10273f0 * z + 0.00273f0 * z * z
                zadj < 0f0 && (zadj = 0f0)
                z += zadj
            end
            # Young-small-tree HTG accelerator (htgf.f:664-691): first cycle only (ICYC==1 ⇒ jl cycle 0), young
            # (IXAGE∈(10,40)) small (DBH<9) trees get Z += ZADJ = 0.3564·DG·(FINT/YR)·CLOSUR (·1.1 long crowns),
            # Z capped 2.0. jl omitted it ⇒ young DF under-grew height (TopHt -9% real-FIA). Mirrors CI/IE
            # (centralidaho/height_growth.jl:66-74). SCALE = FINT/YR, so ZADJ = 0.3564·DG·scale. The exposed BA
            # over-growth on such stands is the cornered DGSCOR straddle (deterministic DDS bit-exact vs FVStt_g16).
            D && iage > 0 && icyc == 0 && rptl(s, " I, ISPC, IXAGE= ", i, sp, Int(iage + cur_year - Int(ctl.cycle_year[1])))
            if iage != 0 && icyc == 0
                ixage = iage + cur_year - Int(ctl.cycle_year[1])
                if ixage < 40 && ixage > 10 && d < 9.0f0 && z <= 2.0f0
                    zadj = 0.3564f0 * t.diam_growth[i] * round(scale * 10f0) / 10f0      # .3564*DG(I)*FINT/YR, left to right
                    closur = relden < 100.0f0 ? 1.0f0 : Float32(t.crown_ratio[i]) / 100.0f0
                    D && rpt(s, _F_SBB_9650Z, zbias, elev, Float32(ixage), zadj, scale * 10f0, 10f0, t.diam_growth[i], closur)
                    zadj *= closur
                    (iicr == 9 || iicr == 8) && (zadj *= 1.1f0)
                    z += zadj; z > 2.0f0 && (z = 2.0f0)
                end
            end
            # tt/htgf.f:278 BARK=BRATIO(ISPC,DBH,HT) — tt/bratio.f IMAP 2 returns BARK1 itself; the linear (0+b·d)/d
            # form is 1 ULP off it ⇒ DIA ⇒ the SBB H 1 ULP (MEASURED FVStt_g16 2750433010690 LP D6.0 H39 cycle 1).
            bark = tt_bratio(sp, d)
            dia = d + t.diam_growth[i] / bark
            if (_TT_XI1 + cof1) > dia
                # glibc logf/expf/powf (tt/htgf.f ALOG/EXP/**, doctrine §4) — Julia's native Float32 log/exp/^ round differently
                psi = cof8 * fpow((dia - _TT_XI1) / (_TT_XI1 + cof1 - dia), cof9) *
                      fexp(z * fpow(1f0 - cof7 * cof7, 0.5f0) / cof6)
                hh = (psi / (1f0 + psi)) * cof2 + _TT_XI2
                D && rpt(s, "(1X,'IN HTGF DIA=',F7.3,'DIA+10=',F7.3,'H=',F7.1,'DIA GR=',F8.3,'Z=',E15.8,'NEW H=',F8.1)", d, dia, h, t.diam_growth[i], z, hh)
                hh < h && (hh = h)
                htg = hh - h
                htg < 0.1f0 && (htg = 0.1f0)
            end
        end
        # finalize (label 201, tt/htgf.f:728-741): HTG·SCALE·XHMULT·exp(HTCON), MISHGF (1: TT's HGPDMR), SIZCAP.
        return _tt_htg_tail(ctl, sp, h, htg, scale, cur_year, mis_hg_mult(s, i))
    end
end
