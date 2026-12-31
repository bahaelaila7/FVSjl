# =============================================================================
# diameter_growth.jl (utah) — UT large-tree DDS (ut/dgf.f). Chunk 3.
#
# Hooks (EM/KT pattern):
#   ut_dgcons!(s)        — per-species per-stand DGCON/DGDSQ/DGCCF/ATTEN (ut/dgf.f ENTRY DGCONS).
#   dgf!(s, ::Utah)      — per-tree WK2 = DDS (ut/dgf.f main body, 5-branch SELECT CASE(ISPC)).
#
# DGCON = DGSIC[IDGSIM[ISMAP[ISISP],sp],sp]·XSITE + DGFOR[ISPFOR,sp]
#       + (DGSASP·sinθ + DGCASP·cosθ + DGSLOP)·SLOPE + DGSLSQ·SLOPE² + DGEL·EL + DGEL2·EL²
#   ISPFOR=MAPLOC[IFOR,sp]; DGDSQ=DGDS[MAPDSQ[IFOR,sp],sp]; θ=ASPECT−0.7854 (raw for MC/BI); XSITE=SITEAR[ISISP]
#   (ln for MC/BI); ATTEN=IBSERV[ISIC,sp] (OBSERV for MC/BI). CONSPP=DGCON+COR+0.01·DGCCF·RELDEN.
#
# DDS branches (ut/dgf.f DO 20):
#   CASE(1:5,7:10,23) conifers — CONSPP + DGLD·lnD + DGBAL·BAL + CR·DGCR + CR²·DGCRSQ + DGDSQ·D² + DGPCCF·PCCF;
#     CR=crown·0.01, BAL=(1−PCT/100)·BA100 (BA100=BA/100); BS(5) result ×0.95.
#   CASE(6) aspen — DGFASP (Utah): DDS = ASPDG + ln(COR2) + COR.  [reuses the EM/IE/TT dgfasp form]
#   CASE(11:16,24) PJ/woodland — DF-projection: DF=0.25897+1.03129·DPP−0.0002025464·BATEM+0.00177·SI (BATEM≥1,
#     cap DF−DPP≤1), DIAGR=(DF−DPP)·BARK, DDS=ln(DIAGR·(2·DPP·BARK+DIAGR))+CONSPP.
#   CASE(20:21) MC/BI — CONSPP + DGLD·lnD + DGBAL·BAL + CR·(DGCR+CR·DGCRSQ) + DGDSQ·D² + DGDBAL·BAL/ln(D+1)
#     + DGPCCF·PCCF + DGBA·BA; BAL=(1−PCT/100)·BA (NOT BA100).
#   CASE(17:19,22) GB/NC/FC/BE (CR-surrogate) — BAU-based DF-proj (·DSTAG under ISTAGF, stag_dstag!).
# =============================================================================

# ut/dgf.f ENTRY DGCONS — per-species per-stand DG constants. Needs ISISP (site_species), IFOR (forest_idx),
# ITYPE (habitat_input), ELEV/ASPECT/SLOPE, SITEAR. Fills calib dg_const/dg_dsq/dg_ccf/atten + bark.
# ut/dgdriv.f:117 DATA PSIGSQ — per-species prior variance for the DGSCOR calibration + tripling spread
# (read by the shared calibrate_diameter_growth!). UT is per-species (like EM/KT/TT), NOT the SN constant.
const UT_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0970, 0.0970, 0.1433, 0.0636, 0.0970, 0.0970, 0.0636,
                          0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.07, 0.0898,
                          0.0898, 0.07, 0.0858, 0.07]

"""
ln(DDS) of a large aspen (ut/dgfasp.f; BM, CI, EM, IE, SO, TT and UT). `cr`: crown ratio in percent; `rmsqd`: RMSQD of the last DENSE, 0 in a stand that
had no trees then: the tree counts as very large beside the others (FOFR = 1.07528).
"""
@inline function dgfasp(d::Float32, cr::Float32, bark::Float32, si::Float32, rmsqd::Float32, ba::Float32)::Float32
    pot = (0.4755f0 - 3.8336f-6 * fpow(d, 4.1488f0)) + (4.510f-2 * (cr / 10f0) * fpow(d, 0.67266f0))
    pot <= 0f0 && (pot = 0.01f0)
    fofr = 1.07528f0 * (1f0 - fexp(-1.89022f0 * (d / rmsqd)))
    gofad = 2.1963f-1 * fpow(rmsqd + 1f0, 0.73355f0)
    baact = ba >= 310f0 ? 305f0 : ba
    valmod = 1f0 - fexp(-fofr * gofad * fpow((310f0 - baact) / 310f0, 0.5f0))      # gfortran calls powf for **0.5
    predgr = pot * valmod * (0.48630f0 + 0.01258f0 * si)
    return flog(2f0 * d * bark * predgr + predgr * predgr)
end

# ut/cratet.f:96-152 — convert SITEAR from the reported (base-age) site index to an age-50 site-curve
# HEIGHT for the site-model species, used by the DG/height models. TEMCCF = stand CCF (floored at 125).
# CASE(1,2,7,23) Alexander-Tackle-Dahms RM-29; CASE(4,5,8,9) Alexander RM-32; CASE(10) Meyer TB-630.
# Runs ONCE at setup (cycle 0), BEFORE ut_dgcons!. Other species keep the sitset SITEAR.
function ut_cratet_siteconv!(s::StandState)
    p = s.plot
    temccf = stand_ccf(s); temccf < 125f0 && (temccf = 125f0)
    @inbounds for sp in 1:24
        si = p.sp_site_index[sp]
        si <= 0f0 && continue
        if sp == 1 || sp == 2 || sp == 7 || sp == 23
            p.sp_site_index[sp] = 9.89311f0 - 0.19177f0 * 50f0 + 0.00124f0 * (50f0^2) -
                0.00082f0 * (temccf - 125f0) * si + 0.01387f0 * 50f0 * si - 0.0000455f0 * (50f0^2) * si
        elseif sp == 4 || sp == 5 || sp == 8 || sp == 9
            p.sp_site_index[sp] = 4.5f0 + (2.75780f0 * fpow(si, 0.83312f0)) *
                fpow(1f0 - fexp(-0.015701f0 * 50f0), 22.71944f0 * fpow(si, -0.63557f0))
        elseif sp == 10
            p.sp_site_index[sp] = (3.635794f0 * fpow(si, 0.916307f0)) /
                (1f0 + fexp(6.09478f0 - 0.96483f0 * flog(50f0) - 0.277025f0 * flog(si)))
        end
    end
    return s
end

function ut_dgcons!(s::StandState)
    c = s.calib; p = s.plot; ctl = s.control; sd = s.coef.species
    isisp = Int(p.site_species); (isisp < 1 || isisp > 24) && (isisp = 7)
    ifor  = Int(p.forest_idx);   (ifor < 1 || ifor > 6) && (ifor = 1)
    elev = p.elevation; aspect = p.aspect; slope = p.slope
    site_sp = p.sp_site_index[isisp]                    # SITEAR(ISISP)
    lsi = trunc(Int, site_sp / 10f0)
    isic = lsi < 2 ? 1 : (lsi >= 5 ? 5 : (lsi >= 4 ? 4 : (lsi >= 3 ? 3 : 2)))
    isi = UT_ISMAP[isisp]; (isi < 1 || isi > 7) && (isi = 1)   # ISMAP(ISISP) — site-base-species row of IDGSIM
    @inbounds for sp in 1:24
        temel = elev
        xsite = site_sp
        asptem = aspect - 0.7854f0
        if sp == 20
            temel > 30f0 && (temel = 30f0); xsite = flog(xsite); asptem = aspect
        elseif sp == 21
            xsite = flog(xsite); asptem = aspect
        end
        ispfor = UT_MAPLOC[ifor, sp]; (ispfor < 1 || ispfor > 5) && (ispfor = 1)
        ispdsq = UT_MAPDSQ[ifor, sp]; (ispdsq < 1 || ispdsq > 4) && (ispdsq = 1)
        ksic = UT_IDGSIM[isi, sp]; (ksic < 1 || ksic > 5) && (ksic = 1)
        dgcon = UT_DGSIC[ksic, sp] * xsite + UT_DGFOR[ispfor, sp] +
                (UT_DGSASP[sp] * fsin(asptem) + UT_DGCASP[sp] * fcos(asptem) + UT_DGSLOP[sp]) * slope +
                UT_DGSLSQ[sp] * slope * slope + UT_DGEL[sp] * temel + UT_DGEL2[sp] * temel * temel
        c.dg_dsq[sp] = UT_DGDS[ispdsq, sp]
        c.dg_ccf[sp] = UT_DGCCFA[sp]
        c.atten[sp] = (sp == 20 || sp == 21) ? UT_OBSERV[sp] : Float32(UT_IBSERV[isic, sp])
        (ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0) && (dgcon += flog(ctl.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        # UT bark (ut/bratio.f) for the DBH update: IMAP=2→BARK1 const (a=0,b=BARK1); IMAP=3→BARK1+BARK2/D
        # (a=BARK2,b=BARK1); IMAP=1 zero-coef→0.9002−0.3089/D. bark_ratio(a,b)=b+a/d.
        b1 = sd[:bark1][sp]; b2 = sd[:bark2][sp]; imapb = round(Int, sd[:bark_imap][sp])
        if imapb == 1 && b1 == 0f0 && b2 == 0f0
            c.bark_a[sp] = -0.3089f0; c.bark_b[sp] = 0.9002f0
        else
            c.bark_a[sp] = b2; c.bark_b[sp] = b1
        end
    end
    return s
end

# ut/bratio.f — the UT bark ratio. IMAP 1 (zero-coefficient hardwoods): 0.9002−0.3089/TEMD with TEMD in [1,19];
# IMAP 2: BARK1; IMAP 3: BARK1+BARK2/TEMD; TEMD=max(D,1). Bounded [0.80,0.99]. The shared linear bark_ratio has no
# TEMD floor, so a UT seedling under 1" got b+a/D (WB D=0.6: 0.772→0.80) instead of b+a/1 = 0.848 — the stored DG
# (and everything that divides by bark) was off by that ratio (UT regcal fixture WB/LP/GB DG 0.1622 vs live 0.1720).
function ut_bratio(sd, sp::Integer, d::Real)::Float32
    b1 = Float32(sd[:bark1][sp]); b2 = Float32(sd[:bark2][sp]); imap = round(Int, sd[:bark_imap][sp])
    temd = Float32(d); temd < 1f0 && (temd = 1f0)
    local br::Float32
    if imap == 1
        if b1 == 0f0 && b2 == 0f0
            temd > 19f0 && (temd = 19f0)
            br = 0.9002f0 - 0.3089f0 * (1f0 / temd)
        else
            br = 1f0 / (b1 + b2 * Float32(d))
        end
    elseif imap == 2
        br = b1
    else
        br = b1 + b2 * (1f0 / temd)
    end
    br > 0.99f0 && (br = 0.99f0); br < 0.80f0 && (br = 0.80f0)
    return br
end

# ut/dgf.f main body — per-tree WK2 = DDS (outside-bark). utt01 exercises CASE 1 (conifer) + CASE 6 (aspen).
function dgf!(s::StandState, ::Utah)
    p, t, c, dens = s.plot, s.trees, s.calib, s.density
    wk2 = view(s.scratch.wk, 2, :)
    relden = p.relative_density
    ba = p.basal_area
    ba100 = ba / 100f0
    isisp = Int(p.site_species); (isisp < 1 || isisp > 24) && (isisp = 7)
    # ISC (site class 1-5) for the ES DGCCF override (ut/dgf.f:539).
    isi_c = round(Int, p.sp_site_index[isisp]); isi_c = clamp(isi_c, 20, 60)
    isc = trunc(Int, isi_c / 10f0) - 1
    bau = nothing                                    # BADIST BAU, built on first CR-surrogate NC/FC/BE record
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && (_dbg_dgf_enter!(s); rptl(s, " DGCON= ", view(c.dg_const, 1:24)))
    dbg_any(s) && dbg_dgf_calls!(s)
    dstag = stag_dstag!(s)                           # ut/dgf.f:452-507 (every call; HTGF reads it too)
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        if D && dbg_newsp(t, ord, k)                       # ut/dgf.f:541, :555
            j = Int(t.species[i]); cf = isc >= 4 && j == 8 ? -0.154870f0 : c.dg_ccf[j]; con = c.dg_const[j] + c.dg_cor[j] + 0.01f0 * cf * relden
            rpt(s, "(' IN DGF 9001 ISPC,DGCON,COR,DGCCF,RELDEN,CONSPP=',I5,5F10.5)", j, c.dg_const[j], c.dg_cor[j], cf, relden, con)
            rpt(s, "(' DGF ISPC',I2,1X,6(E12.4,1X),I5,3E10.4)", j, con, UT_DGLD[j], UT_DGBAL[j], UT_DGCR[j], UT_DGCRSQ[j], c.dg_dsq[j], isc, UT_DGPCCF[j],
                cf, UT_DGPCCF[j])
        end
        d = t.dbh[i]; d <= 0f0 && continue
        sp = Int(t.species[i])
        ald = flog(d)
        cr  = Float32(t.crown_pct[i]) * 0.01f0
        pct = t.crown_ratio[i]                       # PCT = BA percentile (FVSjl convention)
        dgccf = c.dg_ccf[sp]
        (isc >= 4 && sp == 8) && (dgccf = -0.154870f0)     # ut/dgf.f:539 ES site-class override
        conspp = c.dg_const[sp] + c.dg_cor[sp] + 0.01f0 * dgccf * relden
        if sp in (1,2,3,4,5,7,8,9,10,23)
            # Conifer Wykoff (ut/dgf.f:587-591). BAL uses BA100; DGPTCC·PCCF (point CCF).
            bal = (1f0 - pct / 100f0) * ba100
            pt = Int(t.plot_id[i])
            pccf = (1 <= pt <= length(dens.point_ccf)) ? dens.point_ccf[pt] : 0f0
            dds = conspp + UT_DGLD[sp] * ald + UT_DGBAL[sp] * bal +
                  cr * UT_DGCR[sp] + cr * cr * UT_DGCRSQ[sp] +
                  c.dg_dsq[sp] * d * d + UT_DGPCCF[sp] * pccf
            sp == 5 && (dds *= 0.95f0)                # BS spruce (ut/dgf.f:587)
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        elseif sp == 6
            # Aspen (Utah DGFASP), ut/dgf.f:582-584. Raw crown pct (÷10 inside dgfasp).
            cr_raw = Float32(t.crown_pct[i])
            bark = ut_bratio(s.coef.species, sp, d)
            si = p.sp_site_index[sp]
            rmsqd = s.calib.cur_rmsqd >= 0f0 ? s.calib.cur_rmsqd : p.qmd   # DENSE RMSQD (dense.f:250); #195: current RMSQD during DGSCOR calibration
            aspdg = dgfasp(d, cr_raw, bark, si, rmsqd, ba)
            D && dbg_dgfasp(s, d, cr_raw, bark, si, rmsqd, ba, aspdg)
            cor2 = s.control.dg_cor2[sp] > 0f0 ? s.control.dg_cor2[sp] : 1f0        # ALOG(COR2) whether READCORD is of this stand or an earlier one (LDCOR2 is not asked)
            dds = aspdg + flog(cor2) + c.dg_cor[sp]
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        elseif sp in (11,12,13,14,15,16,24)
            # PJ/woodland DF-projection (ut/dgf.f:561-578).
            dpp = d < 1f0 ? 1f0 : d
            batem = ba < 1f0 ? 1f0 : ba
            si = p.sp_site_index[sp]
            bark = ut_bratio(s.coef.species, sp, d)
            df = 0.25897f0 + 1.03129f0 * dpp - 0.0002025464f0 * batem + 0.00177f0 * si
            (df - dpp) > 1f0 && (df = dpp + 1f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr)) + conspp
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        elseif sp == 20 || sp == 21
            # MC/BI Wykoff-plus (ut/dgf.f:589-599). BAL uses BA (not BA100); adds DGDBAL·BAL/ln(D+1) + DGBA·BA.
            bal = (1f0 - pct / 100f0) * ba
            D && rptl(s, " BAL,BA,PCT(I)= ", bal, ba, pct)
            pt = Int(t.plot_id[i])
            pccf = (1 <= pt <= length(dens.point_ccf)) ? dens.point_ccf[pt] : 0f0
            dds = conspp + UT_DGLD[sp] * ald + UT_DGBAL[sp] * bal +
                  cr * (UT_DGCR[sp] + cr * UT_DGCRSQ[sp]) + c.dg_dsq[sp] * d * d +
                  UT_DGDBAL[sp] * bal / flog(d + 1f0) + UT_DGPCCF[sp] * pccf + UT_DGBA[sp] * ba
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        else
            # CR-surrogate GB/NC/FC/BE (ut/dgf.f:605-632): GB the case-3 DF form; NC/FC/BE the BAU form with
            # BAUTBA = BAU(ICLS)/BA, BAU = BADIST's BA in larger classes (ut/badist.f; dgf.f:437 CALL BADIST).
            # DIAGR·DSTAG under ISTAGF (ut/dgf.f:625; SDIMAX field 7, 0 by default grinit.f:339).
            dpp = d < 1f0 ? 1f0 : d
            batem = ba < 5f0 ? 5f0 : ba
            si = p.sp_site_index[sp]
            bark = ut_bratio(s.coef.species, sp, d)
            df = if sp == 17
                0.25897f0 + 1.03129f0 * dpp - 0.0002025464f0 * batem + 0.00177f0 * si
            else
                bau === nothing && (bau = _cr_badist_bau(t))
                icls = trunc(Int, d + 1f0); icls > 41 && (icls = 41)
                bautba = bau[icls] / ba
                (1.55986f0 + 1.01825f0 * dpp - 0.29342f0 * flog(batem) + 0.00672f0 * si - 0.00073f0 * bautba) * 1.05f0
            end
            sp == 17 && (df - dpp) > 1f0 && (df = dpp + 1f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            c.istagf[sp] != 0 && (diagr *= dstag)
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr)) + c.dg_cor[sp] + c.dg_const[sp]
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        end
        if D                                               # ut/dgf.f:636
            x = sp in (1, 2, 3, 4, 5, 7, 8, 9, 10, 23) ? ba100 : sp == 20 || sp == 21 ? ba : 0f0
            rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  BAL=',F7.2,',  CR=',F7.4,',  BA=',F9.3,',   LN(DDS),=',F7.4)", i, sp, d,
                (1f0 - pct / 100f0) * x, sp == 6 ? Float32(t.crown_pct[i]) : x > 0f0 ? cr : 0f0, ba, wk2[i])
        end
    end
    return s
end

