# =============================================================================
# diameter_growth.jl (easternmontana) — EM large-tree DDS (em/dgf.f).
#
# Hooks (LS/KT pattern):
#   em_dgcons!(s)            — per-species per-stand DGCON/DGDSQ/DGCCF/ATTEN (em/dgf.f ENTRY DGCONS).
#   dgf!(s, ::EasternMontana)— per-tree WK2 = DDS (em/dgf.f main body). EM stores outside-bark DDS.
#
# EM DDS is species-dispatched (em/dgf.f DO 20 loop):
#   MAIN (conifers 1-3,7-10,18 = WB/WL/DF/LP/ES/AF/PP/OS): DDS = CONSPP + DGLD·lnD + DGBAL·BAL +
#     CR·(DGCR+CR·DGCRSQ) + DGDSQ·D² + DGDBAL·BAL/ln(D+1) + DGPCCF·RELDEN² + DGLCCF·ln(RELDEN) +
#     (managed?DGPCC1:DGPCC2)·PCCF.  CONSPP = DGCON+COR+0.01·DGCCF·RELDEN. BAL=(1−PCT/100)·BA.
#   NI (sp4 LM, sp5 LL): same minus the PCCF/RELDEN² terms; BAL uses BA100.
#   RM(6)/CO(11,13-16,19): CR-GENGYM DIAGR path.  ASPEN(12,17): DGFASP (Utah).
# DGCON (DGCONS) = DGHAB[ISPHAB]+DGFOR[ISPFOR]+DGEL·ELEV+DGEL2·ELEV²+(DGSASP·sinθ+DGCASP·cosθ+DGSLOP)·XSLOPE
#   +DGSLSQ·XSLOPE²; ISPHAB=MAPHAB[JDTYPE(Wykoff)|ITYPE, sp]; ISPFOR=MAPLOC[IFOR]; DGDSQ=DGDS[MAPDSQ[IFOR]].
# =============================================================================


# em/dgdriv.f:106 PSIGSQ — per-species prior variance for the DGSCOR COR calibration (read by the shared
# calibrate_diameter_growth!). EM DG residual SD dg_resid_sd = SIGMAR (em/dgdriv.f:414 SIGMA=SIGMAR).
const EM_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0586, 0.0970, 0.07, 0.0636, 0.0970, 0.0970, 0.0636,
                          0.07, 0.1433, 0.07, 0.07, 0.07, 0.07, 0.1433, 0.0858, 0.07]

@inline _em_is_wykoff(sp::Int) = sp <= 3 || (7 <= sp <= 10) || sp == 18   # MAPHAB uses JDTYPE + XSLOPE÷10

# em/dgf.f ENTRY DGCONS — per-species per-stand DG constants (needs IEMTYP=habitat_code, ITYPE=habitat_input,
# IFOR=forest_idx, ELEV/ASPECT/SLOPE, SITEAR). Fills calib.dg_const(DGCON)/dg_dsq(DGDSQ)/dg_ccf(DGCCF)/atten.
# em/rcon.f IHCODE: RCON's IDTYPE = the index of ICL5 (the RAW input habitat code, dbsstandin.f:590) in this list,
# 118 when absent (⇒ DGCONS JDTYPE 30). Distinct from HABTYP's IEMTYP, which FMCFMD's EMMD uses.
const EM_IHCODE = Int[
     10, 65, 70, 74, 79, 91, 92, 93, 95,100,110,120,130,140,141,161,170,171,172,180,
    181,182,200,210,220,221,230,250,260,261,262,280,281,282,283,290,291,292,293,310,
    311,312,313,315,320,321,322,323,330,331,332,340,350,360,370,371,400,410,430,440,
    450,460,461,470,480,591,610,620,624,625,630,632,640,641,642,650,651,653,654,655,
    660,661,662,663,670,674,690,691,692,700,710,720,730,731,732,733,740,750,751,770,
    780,790,791,792,810,820,830,832,850,860,870,900,910,920,930,940,950,999]

function em_dgcons!(s::StandState)
    c = s.calib; p = s.plot; ctl = s.control; sd = s.coef.species
    jdtype = Int(p.habitat_code); jdtype > 117 && (jdtype = 30); jdtype < 1 && (jdtype = 1)
    if ctl.icl5 > 0                      # rcon.f:26-31 — IDTYPE from ICL5 (set by the FIA PV-ref path)
        k = findfirst(==(Int(ctl.icl5)), EM_IHCODE)
        jdtype = k === nothing || k > 117 ? 30 : k  # IDTYPE 118 ⇒ JDTYPE 30 (dgf.f:625); 999, the last of the list, is not searched (rcon.f:82)
    end
    itype  = con_itype(p); (itype < 1 || itype > 30) && (itype = 1)
    ifor   = Int(p.forest_idx);    (ifor < 1 || ifor > 7) && (ifor = 1)
    elev = p.elevation; aspect = p.aspect; slope = p.slope
    ispccf = Int(EM_MAPCCF[itype])
    @inbounds for sp in 1:19
        xsite = p.sp_site_index[sp]
        lsi = trunc(Int, xsite / 10f0)
        isic = lsi < 2 ? 1 : (lsi >= 5 ? 5 : (lsi >= 4 ? 4 : (lsi >= 3 ? 3 : 2)))
        wy = _em_is_wykoff(sp)
        isphab = Int(EM_MAPHAB[wy ? jdtype : itype, sp]); (isphab < 1 || isphab > 8) && (isphab = 1)
        ispfor = Int(EM_MAPLOC[ifor, sp]); (ispfor < 1 || ispfor > 6) && (ispfor = 1)
        ispdsq = Int(EM_MAPDSQ[ifor, sp]); (ispdsq < 1 || ispdsq > 4) && (ispdsq = 1)
        tmpasp = aspect
        (sp == 4 || sp == 6 || sp == 12 || sp == 17) && (tmpasp -= 0.7854f0)
        xslope = wy ? slope / 10f0 : slope
        sp == 18 && (xslope = 0f0)
        dgcon = EM_DGHAB[isphab, sp] + EM_DGFOR[ispfor, sp] + EM_DGEL[sp] * elev + EM_DGEL2[sp] * elev * elev +
                (EM_DGSASP[sp] * fsin(tmpasp) + EM_DGCASP[sp] * fcos(tmpasp) + EM_DGSLOP[sp]) * xslope +
                EM_DGSLSQ[sp] * xslope * xslope
        c.dg_dsq[sp] = EM_DGDS[ispdsq, sp]
        ccf = 0f0
        if sp == 4
            # LM CCF coefficient: the base DGCCF(4)=−0.199592 (LM table); em/dgf.f:489 then ADDS a second
            # `CONSPP += .01*(-.199592)*RELDEN` (live applies −0.199592 TWICE — MEASURED FVSem_g16 LM CONSPP 0.8055).
            # The second term is added separately in dgf! (Fortran order; folding both into one DGCCF rounds differently).
            ccf = -0.199592f0; c.atten[sp] = EM_OBSERV[isic, sp]; dgcon += 0.001766f0 * xsite
        elseif sp == 5
            ccf = EM_DGCCFA[ispccf]; c.atten[sp] = EM_OBSERV[min(isphab, 6), sp]
        elseif sp == 12 || sp == 17
            c.atten[sp] = EM_OBSERV[isic, sp]; dgcon += 0.006460f0 * xsite
        else
            c.atten[sp] = EM_OBSERV[1, sp]
        end
        c.dg_ccf[sp] = ccf
        (ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0) && (dgcon += flog(ctl.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        # EM bark (em/bratio.f) as bark_ratio(bark_a,bark_b)= (bark_a + bark_b·d)/d = bark_b + bark_a/d, for the
        # DBH update (simulate.jl dbh+=DG/bark). IMAP=2→BARK1 const (bark_a=0,bark_b=BARK1); IMAP=3→BARK1+BARK2/D
        # (bark_a=BARK2,bark_b=BARK1); IMAP=1 zero-coef→0.9002−0.3089/D (bark_a=−0.3089,bark_b=0.9002). Without
        # this, c.bark_a/b=0 ⇒ bark_ratio floors to 0.80 ⇒ DG/bark over-applies (0.934/0.80≈17% too much DBH).
        b1 = sd[:bark1][sp]; b2 = sd[:bark2][sp]; imapb = round(Int, sd[:bark_imap][sp])
        if imapb == 1 && b1 == 0f0 && b2 == 0f0
            c.bark_a[sp] = -0.3089f0; c.bark_b[sp] = 0.9002f0
        else
            c.bark_a[sp] = b2; c.bark_b[sp] = b1      # IMAP 2 (b2=0) or 3
        end
    end
    return s
end

# em/bratio.f — EM's own bark ratio. TEMD=max(D,1) (and ≤19 on the IMAP-1 zero-coefficient curve), then
# IMAP 1: 0.9002−0.3089·(1/TEMD) | BARK1+BARK2·(1/TEMD);  IMAP 2: BARK1;  IMAP 3: BARK1+BARK2·(1/TEMD); bounded [0.80,0.99].
# The generic bark_ratio form (b+a/d) drops the TEMD floor, so a sub-1" GA/CW/BA/PW/NC/OH took 0.80 instead of
# 0.892−0.086 = 0.806 (measured on FVSem_g16 REGENT DEBUG: the carried BARK after a 0.3" GA is 0.806).
const EM_BARK1 = Float32[0.934,0.934,0.867,0.969,0.937,0.000,0.969,0.956,0.937,0.890,0.892,0.950,0.892,0.892,0.892,
                         0.892,0.950,0.934,0.892]
const EM_BARK2 = Float32[0,0,0,0,0,0,0,0,0,0,-0.086,0,-0.086,-0.086,-0.086,-0.086,0,0,-0.086]
const EM_BARK_IMAP = Int[2,2,2,2,2,1,2,2,2,2,3,2,3,3,3,3,2,2,3]
@inline function em_bratio(sp::Integer, d::Real)::Float32
    isp = Int(sp); temd = Float32(d); temd < 1f0 && (temd = 1f0)
    ieqn = EM_BARK_IMAP[isp]; local r::Float32
    if ieqn == 1
        if EM_BARK1[isp] == 0f0 && EM_BARK2[isp] == 0f0
            temd > 19f0 && (temd = 19f0)
            r = 0.9002f0 - 0.3089f0 * (1f0 / temd)
        else
            r = EM_BARK1[isp] + EM_BARK2[isp] * (1f0 / temd)
        end
    elseif ieqn == 2
        r = EM_BARK1[isp]
    else
        r = EM_BARK1[isp] + EM_BARK2[isp] * (1f0 / temd)
    end
    r > 0.99f0 && (r = 0.99f0); r < 0.80f0 && (r = 0.80f0)
    return r
end

# em/dgdriv.f:770-801 (LSTART, DO 220) — the calibration pass leaves DG(I) = the measured increment when DG>0 and
# HT>4.5 (capped at the inside-bark DBH when IDG<2); 0 for HT<=4.5; otherwise the DGF dub
# SQRT(D²+EXP(WK2+OLDRN)·SCALE)−D with D=WK3·BARK, capped at D, then DGBND. dgdriv.f:144 WK1(I)=DG(I) hands that to
# cycle 1, where em/morts.f's added-species (LM/LL/RM/hardwood) Hamilton vigor G reads it. jl copied the raw
# input DG, so every unmeasured tree had WK1=0 and G fell to the DGT floor (FVSem_g16 MORTS DEBUG, LM 1.5":
# G 0.1330 live vs 0.0684 jl ⇒ 5.9 vs 14.3 TPA killed).
function em_cycle0_wk1!(s::StandState)
    t, c = s.trees, s.calib; n = t.n
    (length(c.dub_wk2) == n && length(c.dub_wk3) == n) || return s
    @inbounds for i in 1:n; t.dg_prev[i] = em_do220_dg(s, i); end
    return s
end

# The DG(I) that em/dgdriv.f:778-801 DO 220 leaves on record i (needs the calibration's dub_wk2/dub_wk3 stash).
# Also read by the LSTART REGCAL DO 49 (em/regent.f:1110-1128), which runs right after DGDRIV in CRATET.
# ie/dgdriv.f:755-795 is the same DO 220 (ie_do220_dg), as are kt/tt/ci dgdriv.f (kt_/tt_/ci_do220_dg); only the
# bark ratio differs — ONE implementation, each variant passes its BRATIO. `d` is the CURRENT DBH(I)
# (BARK=BRATIO(ISPC,DBH(I),HT(I)), the IB-DBH cap and DGBND read it; WK3 is the stashed backdated dub_wk3) — callers
# inside the calibration, where jl's t.dbh is still backdated, pass the saved current dbh.
@inline em_do220_dg(s::StandState, i::Int)::Float32 =
    do220_dg(s, i, s.trees.dbh[i], em_bratio(Int(s.trees.species[i]), s.trees.dbh[i]))

# The western DO 220 forms: the shared one (em/ie/kt/cr/ut/so/ec/nc/ws dgdriv.f: cap at D, then the build's DGBND —
# SIZCAP-only dgbnd.f everywhere but WS's DGMAX envelope, `ws_dgbnd`), and WC/PN's (wc/dgdriv.f:711-735: the unscaled
# dub is capped and bounded, then OVERWRITTEN by the scaled dub — no cap, no bound). SCALE = 1/(YR/FINT) with the FINT in
# COMMON at LSTART (dgdriv.f:385/775).
@inline function do220_dg(s::StandState, i::Int, d::Float32, bark::Float32)::Float32
    t, c = s.trees, s.calib
    sp = Int(t.species[i])
    if t.diam_growth[i] > 0f0 && t.height[i] > 4.5f0
        dg = t.diam_growth[i]
        (s.control.growth_idg < 2 && dg > d * bark) && (dg = d * bark)
        return dg
    elseif t.height[i] <= 4.5f0 || length(c.dub_wk2) < i   # no calibration dub stash (e.g. no DG-measured trees)
        return 0f0
    end
    sc = 1f0 / (htg_period(s.variant) / inventory_fint(s))   # SCALE = YR/FINT, then SCALE = 1./SCALE (dgdriv.f:385/775)
    dd = c.dub_wk3[i] * bark
    ex = fexp(c.dub_wk2[i] + t.old_random[i])
    (s.variant isa WestCascades || s.variant isa PacificNorthwest) && return sqrt(dd * dd + ex * sc) - dd
    dub = sqrt(dd * dd + ex * sc) - dd
    dub > dd && (dub = dd)
    s.variant isa Olympic &&                                    # op/dgdriv.f:1065 with wc/dgbnd.f
        return wc_dgbnd(sp, d, dub, s.control.sp_size_cap[sp, 1], s.control.sp_size_cap[sp, 3])
    s.variant isa WestSierra &&
        return ws_dgbnd(sp, d, dub, s.control.sp_size_cap[sp, 1], s.control.sp_size_cap[sp, 3])
    return dg_bound(nothing, nothing, sp, d, dub, s.control.sp_size_cap)
end

# sn/cs/ls/ne dgdriv.f DO 220 (sn :721-747): the shared form with the build's DGBND — SN's DLODHI DBH-range adjustment
# + SIZCAP (sn/dgbnd.f), SIZCAP only for CS/LS/NE — and SCALE = 1/(YR/FINT) (dgdriv.f SCALE=YR/FINT … SCALE=1./SCALE).
@inline function eastern_do220_dg(s::StandState, i::Int)::Float32
    t, c = s.trees, s.calib
    sp = Int(t.species[i]); d = t.dbh[i]
    bark = variant_bratio(s, t.species[i], d, t.height[i])
    if t.diam_growth[i] > 0f0 && t.height[i] > 4.5f0
        dg = t.diam_growth[i]
        (s.control.growth_idg < 2 && dg > d * bark) && (dg = d * bark)
        return dg
    elseif t.height[i] <= 4.5f0 || length(c.dub_wk2) < i
        return 0f0
    end
    sc = 1f0 / (htg_period(s.variant) / inventory_fint(s))
    dd = c.dub_wk3[i] * bark
    dub = sqrt(dd * dd + fexp(c.dub_wk2[i] + t.old_random[i]) * sc) - dd
    dub > dd && (dub = dd)
    sd = s.coef.species
    dlo = haskey(sd, :dg_bound_dbh_lo) ? sd[:dg_bound_dbh_lo] : nothing
    dhi = haskey(sd, :dg_bound_dbh_hi) ? sd[:dg_bound_dbh_hi] : nothing
    return dg_bound(dlo, dhi, sp, d, dub, s.control.sp_size_cap)
end

# em/dgfasp.f (Utah aspen large-tree DG) — ASPDG = ln(DDS-equiv). Identical to ie_dgfasp/_tt_dgfasp
# (the shared UT form). cr = raw crown pct (÷10 → ASPCR inside). rmsqd = stand QMD.
@inline function _em_dgfasp(d::Float32, cr::Float32, bark::Float32, si::Float32, rmsqd::Float32, ba::Float32)::Float32
    rel = rmsqd > 0f0 ? d / rmsqd : 0f0
    aspcr = cr / 10f0
    pot = (0.4755f0 - 3.8336f-6 * fpow(d, 4.1488f0)) + (4.510f-2 * aspcr * fpow(d, 0.67266f0))
    pot <= 0f0 && (pot = 0.01f0)
    fofr = 1.07528f0 * (1f0 - fexp(-1.89022f0 * rel))
    gofad = 2.1963f-1 * fpow(rmsqd + 1f0, 0.73355f0)
    baact = ba >= 310f0 ? 305f0 : ba
    valmod = 1f0 - fexp(-fofr * gofad * fpow((310f0 - baact) / 310f0, 0.5f0))
    predgr = pot * valmod * (0.48630f0 + 0.01258f0 * si)
    return flog(2f0 * d * bark * predgr + predgr * predgr)
end

# em/dgf.f main body — per-tree WK2 = DDS (outside-bark). emt01 exercises only the MAIN Wykoff path;
# RM(6)/aspen(12,17)/CO-hardwood(11,13-16,19) are the non-conifer DIAGR + DGFASP forms (this chunk).
function dgf!(s::StandState, ::EasternMontana)
    p, t, c, dens = s.plot, s.trees, s.calib, s.density
    wk2 = view(s.scratch.wk, 2, :)
    relden = p.relative_density
    alccf = relden > 0f0 ? flog(relden) : 0f0
    ba = p.basal_area
    managed = p.managed == Int32(1)
    dum1 = managed ? 1f0 : 0f0; dum2 = managed ? 0f0 : 1f0
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    if D                                                       # em/dgf.f:441, :446
        rpt(s, "(' ENTERING SUBROUTINE DGF  CYCLE =',I5)", dbg_icyc(s))
        rpt(s, "(" * join(("/,' $x',/12(1X,F9.5),/7(1X,F9.5)" for x in ("DGCON", "DGDSQ", "DGLD", "DGCR", "DGCRSQ", "DGCCF", "DGBAL")), ",") * ")",
            view(c.dg_const, 1:19)..., view(c.dg_dsq, 1:19)..., EM_DGLD..., EM_DGCR..., EM_DGCRSQ..., view(c.dg_ccf, 1:19)..., EM_DGBAL...)
    end
    dbg_any(s) && dbg_dgf_calls!(s)
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]; d <= 0f0 && continue
        sp = Int(t.species[i])
        ald = flog(d)
        cr  = Float32(t.crown_pct[i]) * 0.01f0
        bal = (1f0 - t.crown_ratio[i] / 100f0) * ba                 # PCT = BA percentile
        conspp = c.dg_const[sp] + c.dg_cor[sp] + 0.01f0 * c.dg_ccf[sp] * relden
        sp == 4 && (conspp = conspp + (0.01f0 * (-0.199592f0)) * relden)   # em/dgf.f:489 (constant-folded .01*(-.199592))
        if sp == 4 || sp == 5
            # NI section (LM/LL, em/dgf.f:563-566): BAL uses BA100=BA/100; no PCCF/RELDEN²/DGLCCF terms. conspp
            # carries the sp4 CCF = base DGCCF(4)+line-489 addition (BOTH −0.199592, see em_dgcons!). VALIDATED
            # 2026-08-12 vs FVSem_g16 on a real LM FIA stand. (`t.crown_ratio` holds PCT, the basal area percentile.)
            bal100 = (1f0 - t.crown_ratio[i] / 100f0) * (ba / 100f0)
            dds = conspp + EM_DGLD[sp] * ald + EM_DGBAL[sp] * bal100 +
                  cr * (EM_DGCR[sp] + cr * EM_DGCRSQ[sp]) + c.dg_dsq[sp] * d * d +
                  EM_DGDBAL[sp] * bal100 / flog(d + 1f0)
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        elseif sp == 6
            # RM juniper DIAGR (from UT), em/dgf.f:517-531. DF linear in DPP/BATEM/SI, capped +1"/period.
            dpp = d < 1f0 ? 1f0 : d
            batem = ba < 1f0 ? 1f0 : ba
            si = p.sp_site_index[sp]
            bark = em_bratio(sp, d)
            df = 0.25897f0 + 1.03129f0 * dpp - 0.0002025464f0 * batem + 0.00177f0 * si
            (df - dpp) > 1f0 && (df = dpp + 1f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr)) + conspp
            dds < -9.21f0 && (dds = -9.21f0)                # shared floor (em/dgf.f:593)
            wk2[i] = dds
        elseif sp == 12 || sp == 17
            # Aspen (Utah DGFASP), also used for paper birch, em/dgf.f:535-538. Raw crown pct (÷10 inside).
            cr_raw = Float32(t.crown_pct[i])
            bark = em_bratio(sp, d)
            si = p.sp_site_index[sp]
            rmsqd = s.calib.cur_rmsqd >= 0f0 ? s.calib.cur_rmsqd : p.qmd   # DENSE RMSQD (dense.f:250); #195: current RMSQD during DGSCOR calibration
            aspdg = _em_dgfasp(d, cr_raw, bark, si, rmsqd, ba)
            D && dbg_dgfasp(s, d, cr_raw, bark, si, rmsqd, ba, aspdg)
            cor2 = s.control.dg_cor2[sp] > 0f0 ? s.control.dg_cor2[sp] : 1f0        # ALOG(COR2) whether READCORD is of this stand or an earlier one (LDCOR2 is not asked)
            dds = aspdg + flog(cor2) + c.dg_cor[sp]
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        elseif sp == 11 || (13 <= sp <= 16) || sp == 19
            # CO/hardwood DIAGR (from CR), em/dgf.f:542-559. DF capped at 36"; floors the log BEFORE + AFTER
            # adding COR+DGCON (NOT conspp — no CCF·RELDEN term).
            dpp = d < 1f0 ? 1f0 : d
            si = p.sp_site_index[sp]
            bark = em_bratio(sp, d)
            df = 0.24506f0 + 1.01291f0 * dpp - 0.00084659f0 * ba + 0.00631f0 * si
            df > 36f0 && (df = 36f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            if diagr <= 0f0
                dds = -9.21f0
            else
                dds = flog(diagr * (2f0 * dpp * bark + diagr))
                dds < -9.21f0 && (dds = -9.21f0)            # internal floor (em/dgf.f:557)
            end
            dds = dds + c.dg_cor[sp] + c.dg_const[sp]
            dds < -9.21f0 && (dds = -9.21f0)                # shared floor (em/dgf.f:593)
            wk2[i] = dds
        else
            pt = Int(t.plot_id[i])
            pccf = (1 <= pt <= length(dens.point_ccf)) ? dens.point_ccf[pt] : 0f0
            dds = conspp +
                  EM_DGLD[sp]   * ald +
                  EM_DGBAL[sp]  * bal +
                  cr * (EM_DGCR[sp] + cr * EM_DGCRSQ[sp]) +
                  c.dg_dsq[sp]  * d * d +
                  EM_DGDBAL[sp] * bal / flog(d + 1f0) +
                  EM_DGPCCF[sp] * (relden * relden) +             # DGPCCF*(RELDEN**2): the square first
                  EM_DGLCCF[sp] * alccf +
                  EM_DGPCC1[sp] * dum1 * pccf +                   # em/dgf.f:559-560 two separate terms
                  EM_DGPCC2[sp] * dum2 * pccf
            D && rpt(s, "(/,' IN DGF AT LINE 178',9F12.5,/,' ',8F12.5,/,' ',5F12.5,//)", c.dg_const[sp], c.dg_cor[sp], c.dg_ccf[sp], relden,
                     EM_DGLCCF[sp], s.plot.mai_adj, conspp, EM_DGLD[sp], ald, EM_DGBAL[sp], bal, cr, EM_DGCR[sp], EM_DGCRSQ[sp], c.dg_dsq[sp], d,
                     EM_DGDBAL[sp], EM_DGPCCF[sp], pccf, dds, EM_DGLCCF[sp], alccf)
            dds < -9.21f0 && (dds = -9.21f0)
            wk2[i] = dds
        end
        D && rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  BAL=',F7.2,',  CR=',F7.4/'       RELDEN=',F9.3,',  BA=',F9.3,',   LN(DDS)=',F7.4)",
                 i, sp, d, sp == 4 || sp == 5 ? (1f0 - t.crown_ratio[i] / 100f0) * (ba / 100f0) : bal,
                 sp == 12 || sp == 17 ? Float32(t.crown_pct[i]) : cr, relden, ba, wk2[i])
    end
    D && rpt(s, "(' LEAVING SUBROUTING DGF  CYCLE =',I5)", dbg_icyc(s))
    return s
end
