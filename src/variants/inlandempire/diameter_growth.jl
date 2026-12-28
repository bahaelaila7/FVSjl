# =============================================================================
# diameter_growth.jl (inlandempire) — IE large-tree DDS (ie/dgf.f, classic NI Wykoff).
#
# Coefficients live in dg_coefficients.jl. Two hooks (KT/LS pattern):
#   ie_dgcons!(s)            — per-species DGCON setup (ie/dgf.f ENTRY DGCONS)
#   dgf!(s, ::InlandEmpire)  — per-tree WK2 = DDS (ie/dgf.f main body).
#
# DDS forms (ie/dgf.f), dispatched by species:
#   NI (all except the special sp below):  BA100 = BA/100
#     CONSPP = DGCON + COR + 0.01*DGCCF*RELDEN
#     BAL    = (1 - PCT/100)*BA100
#     DDS = CONSPP + DGLD*ln(D) + DGBAL*BAL + CR*(DGCR + CR*DGCRSQ) + DGDSQ*D^2
#           + DGDBAL*BAL/ln(D+1)         [CR = ICR*0.01]
#   sp15,16 (PI/JU, UT logic):  DF = 0.25897+1.03129*DPP-0.0002025464*BATEM+0.00177*SI
#     DIAGR=(DF-DPP)*BARK;  DDS = ln(DIAGR*(2*DPP*BARK+DIAGR)) + CONSPP  (or -9.21)
#   sp18,20,21 (aspen, Utah DGFASP):  DDS = ASPDG + ln(COR2) + COR
#   sp19,22 (CO/OH, CR logic):  DF = 0.24506+1.01291*DPP-0.00084659*BA+0.00631*SI (cap 36)
#     DIAGR=(DF-DPP)*BARK;  DDS = ln(DIAGR*(2*DPP*BARK+DIAGR)) [clamp -9.21] + COR + DGCON
#   all: clamp DDS >= -9.21;  WK2(I) = DDS
#
# DGCON (ENTRY DGCONS), resolved once/stand:  ISPHAB=MAPHAB(ITYPE,sp), ISPFOR=MAPLOC(IFOR,sp),
#   ISPDSQ=MAPDSQ(IFOR,sp), ISPCCF=MAPCCF(ITYPE,sp).  TMPASP=ASPECT-0.7854 for sp{13,15-18,20,21}.
#   DGCON = DGHAB(ISPHAB)+DGFOR(ISPFOR)+DGEL*ELEV+DGEL2*ELEV^2
#           +(DGSASP*sin+DGCASP*cos)(TMPASP)+DGSLOP)*SLOPE+DGSLSQ*SLOPE^2
#   DGDSQ=DGDS(ISPDSQ,sp); DGCCF=DGCCFA(ISPCCF,sp).  ISIC = site class from XSITE=SITEAR (5-class).
#   ATTEN = OBSERV(ISPHAB) for sp{<=12,14,23}, else OBSERV(ISIC); sp13/17 DGCON+=.001766*XSITE,
#   sp18/20/21 DGCON+=.006460*XSITE.  If LDCOR2 & COR2>0: DGCON += ln(COR2).
# =============================================================================

const IE_NSP = 23

# ie/dgdriv.f:104 DATA PSIGSQ — per-species prior variance for the DGSCOR COR shrinkage (dgdriv.f:629
# PVAR=PSIGSQ(ISPC)). Missing branch left IE on the SN scalar default (0.0898) ⇒ wrong Bayes shrinkage of
# the fitted COR for every species whose true PSIGSQ ≠ 0.0898. Same missing-branch class as CI/KT/EM/…
# (23 species, IE order: WP WL DF GF WH RC LP ES AF PP WB WF PY AS WJ MC LM CW OS OP OH RM OT — mapped to
# the live dgdriv.f DATA order verbatim).
const IE_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0970, 0.0858, 0.1433, 0.0636, 0.0970, 0.0970, 0.0636,
                          0.0858, 0.0586, 0.0586, 0.0970, 0.07, 0.07, 0.0586, 0.1433, 0.07, 0.1433,
                          0.1433, 0.07, 0.0858]

"""IE bark ratio (ie/bratio.f): IMAP-dispatched BARK1/BARK2 form. sp15/16 use the 0.9002-0.3089/D
default (D cap 19); most species a constant BARK1; sp19/22 BARK1+BARK2/D. Clamped [0.80, 0.99]."""
@inline function ie_bratio(sp::Int, d::Float32)
    ieqn = IE_BRK_IMAP[sp]
    temd = d < 1f0 ? 1f0 : d
    br = if ieqn == 1
        if IE_BARK1[sp] == 0f0 && IE_BARK2[sp] == 0f0
            temd > 19f0 && (temd = 19f0)
            0.9002f0 - 0.3089f0 * (1f0 / temd)
        else
            IE_BARK1[sp] + IE_BARK2[sp] * (1f0 / temd)
        end
    elseif ieqn == 2
        IE_BARK1[sp]
    else
        IE_BARK1[sp] + IE_BARK2[sp] * (1f0 / temd)
    end
    br > 0.99f0 && (br = 0.99f0)
    br < 0.80f0 && (br = 0.80f0)
    return br
end

"""IE aspen large-tree diameter growth (ie/dgfasp.f, Utah). Returns ASPDG = ln(DDS-equivalent)."""
@inline function ie_dgfasp(d::Float32, cr::Float32, bark::Float32, si::Float32, rmsqd::Float32, ba::Float32)
    xsite = si
    rel = d / rmsqd
    aspcr = cr / 10f0
    # gfortran single-precision libm throughout: real-exponent ** ⇒ powf (incl. **0.5 — measured: gfortran-16 -O0
    # emits powf, not sqrtf), EXP ⇒ expf, ALOG ⇒ logf (FMath fpow/fexp/flog).
    pot = (0.4755f0 - 3.8336f-6 * fpow(d, 4.1488f0)) + (4.510f-2 * aspcr * fpow(d, 0.67266f0))
    pot <= 0f0 && (pot = 0.01f0)
    fofr = 1.07528f0 * (1f0 - fexp(-1.89022f0 * rel))
    gofad = 2.1963f-1 * fpow(rmsqd + 1f0, 0.73355f0)
    baact = ba >= 310f0 ? 305f0 : ba
    valmod = 1f0 - fexp(-fofr * gofad * fpow((310f0 - baact) / 310f0, 0.5f0))
    predgr = pot * valmod * (0.48630f0 + 0.01258f0 * xsite)
    return flog(2f0 * d * bark * predgr + predgr * predgr)
end

"""IE per-stand DG setup (ie/dgf.f ENTRY DGCONS): fill calib.dg_const (DGCON) + calib.atten (ATTEN)."""
function ie_dgcons!(s::StandState)
    c = s.calib; ctl = s.control; p = s.plot
    itype = con_itype(p); ifor = Int(p.forest_idx)
    (itype < 1 || itype > 30) && (itype = 1)
    (ifor  < 1 || ifor  > 11) && (ifor  = 1)
    elev = p.elevation; slope = p.slope; asp = p.aspect
    @inbounds for sp in 1:IE_NSP
        xsite = p.sp_site_index[sp]
        lsi = trunc(Int, xsite / 10f0)
        isic = lsi < 2 ? 1 : lsi >= 5 ? 5 : lsi == 4 ? 4 : lsi == 3 ? 3 : 2
        isphab = Int(IE_MAPHAB[itype, sp]); ispfor = Int(IE_MAPLOC[ifor, sp])
        (isphab < 1 || isphab > 6) && (isphab = 1)
        (ispfor < 1 || ispfor > 6) && (ispfor = 1)
        tmpasp = asp
        (sp == 13 || (15 <= sp <= 18) || sp == 20 || sp == 21) && (tmpasp -= 0.7854f0)
        dgcon = IE_DGHAB[isphab, sp] + IE_DGFOR[ispfor, sp] +
                IE_DGEL[sp] * elev + IE_DGEL2[sp] * elev * elev +
                (IE_DGSASP[sp] * fsin(tmpasp) + IE_DGCASP[sp] * fcos(tmpasp) + IE_DGSLOP[sp]) * slope +
                IE_DGSLSQ[sp] * slope * slope
        if sp <= 12 || sp == 14 || sp == 23
            c.atten[sp] = Float32(IE_OBSERV[isphab, sp])
        else
            c.atten[sp] = Float32(IE_OBSERV[isic, sp])
            if sp == 13 || sp == 17
                dgcon += 0.001766f0 * xsite
            elseif sp == 18 || sp == 20 || sp == 21
                dgcon += 0.006460f0 * xsite
            end
        end
        (ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0) && (dgcon += flog(ctl.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        # Set the linear bark (bark_a + bark_b*d)/d so the SHARED engine bark_ratio calls (DBH-apply in
        # grow_cycle!, _backdate_dbh!, etc.) reproduce ie_bratio (ie/bratio.f) — without this bark_a/bark_b
        # stay 0 ⇒ bark_ratio floors to 0.80 ⇒ DG over-applied ~9% ⇒ QMD/BA over-growth.
        #   IEQN=2 → a=0,b=BARK1 (constant BARK1); IEQN=1/3 → a=BARK2,b=BARK1 (BARK1+BARK2/d);
        #   sp15/16 (BARK1=BARK2=0) → a=-0.3089,b=0.9002 (the 0.9002-0.3089/d default).
        if IE_BRK_IMAP[sp] == 2
            c.bark_a[sp] = 0f0; c.bark_b[sp] = IE_BARK1[sp]
        elseif IE_BARK1[sp] == 0f0 && IE_BARK2[sp] == 0f0
            c.bark_a[sp] = -0.3089f0; c.bark_b[sp] = 0.9002f0
        else
            c.bark_a[sp] = IE_BARK2[sp]; c.bark_b[sp] = IE_BARK1[sp]
        end
    end
    return s
end

# ie/dgf.f:406
function _dbg_ie_dgf_head!(s, itype::Int, ifor::Int)
    c = s.calib
    dq = Float32[(k = Int(IE_MAPDSQ[ifor, sp]); IE_DGDS[1 <= k <= 4 ? k : 1, sp]) for sp in 1:IE_NSP]
    cc = Float32[(k = Int(IE_MAPCCF[itype, sp]); IE_DGCCFA[1 <= k <= 5 ? k : 1, sp]) for sp in 1:IE_NSP]
    rpt(s, "(" * join(("/,' $x',/12(1X,F9.5),/11(1X,F9.5)" for x in ("DGCON", "DGDSQ", "DGLD", "DGCR", "DGCRSQ", "DGCCF", "DGBAL")), ",") * ")",
        view(c.dg_const, 1:IE_NSP)..., dq..., IE_DGLD..., IE_DGCR..., IE_DGCRSQ..., cc..., IE_DGBAL...)
    return
end

"""IE `dgf!` hook — fill scratch.wk[2,i] with the DDS per live tree (ie/dgf.f main body)."""
function dgf!(s::StandState, ::InlandEmpire)
    dbg_any(s) && dbg_dgf_calls!(s)
    p, t, c, ctl = s.plot, s.trees, s.calib, s.control
    wk2 = view(s.scratch.wk, 2, :)
    relden = p.relative_density
    ba = p.basal_area
    ba100 = ba / 100f0
    rmsqd = s.calib.cur_rmsqd >= 0f0 ? s.calib.cur_rmsqd : p.qmd     # DENSE RMSQD (dense.f:250); #195: current RMSQD during DGSCOR calibration; used by aspen DGFASP (REL=D/RMSQD, GOFAD)
                             # is never populated for IE ⇒ was 0 ⇒ GOFAD ~4× low ⇒ aspen under-grew badly.
    itype = con_itype(p); ifor = Int(p.forest_idx)                  # MAPCCF(ITYPE): DGCONS (ie/dgf.f:565), RCON-time
    (itype < 1 || itype > 30) && (itype = 1)
    (ifor  < 1 || ifor  > 11) && (ifor  = 1)
    nb = ppe_dds(s, s.variant)                    # PPE NBDENEFF (ppe_density.jl)
    T = dbg_any(s); D = T && dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && _dbg_ie_dgf_head!(s, itype, ifor)
    xbal, xcr = T ? (get(dbg_statics(s), :dgf_bal, 0f0), get(dbg_statics(s), :dgf_cr, 0f0)) : (0f0, 0f0)   # BAL, CR as the last tree left them
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]
        d <= 0f0 && continue
        sp = Int(t.species[i])
        ispdsq = Int(IE_MAPDSQ[ifor, sp]); ispccf = Int(IE_MAPCCF[itype, sp])
        (ispdsq < 1 || ispdsq > 4) && (ispdsq = 1)
        (ispccf < 1 || ispccf > 5) && (ispccf = 1)
        dgdsq = IE_DGDS[ispdsq, sp]; dgccf = IE_DGCCFA[ispccf, sp]
        conspp = c.dg_const[sp] + c.dg_cor[sp] + 0.01f0 * dgccf * relden
        si = p.sp_site_index[sp]
        ald = flog(d)                      # gfortran single-precision ALOG (dgf.f:333)
        if sp == 15 || sp == 16
            # PI/JU logic from UT
            bark = ie_bratio(sp, d)
            dpp = d < 1f0 ? 1f0 : d
            batem = ba < 1f0 ? 1f0 : ba
            df = 0.25897f0 + 1.03129f0 * dpp - 0.0002025464f0 * batem + 0.00177f0 * si
            (df - dpp) > 1f0 && (df = dpp + 1f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr)) + conspp
        elseif sp == 18 || sp == 20 || sp == 21
            # aspen logic from Utah (DGFASP)
            bark = ie_bratio(sp, d)
            cr = Float32(t.crown_pct[i])                 # NOTE: ICR (percent), NOT *0.01
            aspdg = ie_dgfasp(d, cr, bark, si, rmsqd, ba)
            D && dbg_dgfasp(s, d, cr, bark, si, rmsqd, ba, aspdg)
            xcr = cr
            dds = aspdg + flog(ctl.dg_cor2[sp]) + c.dg_cor[sp]
        elseif sp == 19 || sp == 22
            # CO logic from CR
            bark = ie_bratio(sp, d)
            xcr = Float32(t.crown_pct[i]) * 0.01f0
            dpp = d < 1f0 ? 1f0 : d
            df = 0.24506f0 + 1.01291f0 * dpp - 0.00084659f0 * ba + 0.00631f0 * si
            df > 36f0 && (df = 36f0)
            df < dpp && (df = dpp)
            diagr = (df - dpp) * bark
            dds = diagr <= 0f0 ? -9.21f0 : flog(diagr * (2f0 * dpp * bark + diagr))
            dds < -9.21f0 && (dds = -9.21f0)
            dds = dds + c.dg_cor[sp] + c.dg_const[sp]
        else
            # ORIGINAL NI SECTION
            cr = Float32(t.crown_pct[i]) * 0.01f0
            bal = (1f0 - t.crown_ratio[i] / 100f0) * ba100
            xcr = cr; xbal = bal
            dds = conspp + IE_DGLD[sp] * ald + IE_DGBAL[sp] * bal +
                  cr * (IE_DGCR[sp] + cr * IE_DGCRSQ[sp]) +
                  dgdsq * d * d + IE_DGDBAL[sp] * bal / flog(d + 1f0)
        end
        if nb !== nothing
            (sp == 15 || sp == 16) && dds < -9.21f0 && (dds = -9.21f0)
            dds += nb[i]
        end
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        D && rpt(s, _F_DGF_CCF, i, sp, d, xbal, xcr, relden, ba, dds)
    end
    T && (dbg_statics(s)[:dgf_bal] = xbal; dbg_statics(s)[:dgf_cr] = xcr)
    return s
end

# ie/dgdriv.f:755-795 (LSTART, DO 220) — the calibration leaves DG(I) = the measured increment when DG>0 and HT>4.5
# (capped at the inside-bark DBH when IDG<2); 0 for HT<=4.5; otherwise the DGF dub SQRT(D²+EXP(WK2+OLDRN)·SCALE)−D
# with D=WK3·BARK, capped at D, then DGBND. WK2/WK3 are the dgdriv.f:759 DGF(WK3) re-call after the correction terms
# (captured by calibrate_diameter_growth! in c.dub_wk2/dub_wk3). That DG becomes cycle-1 WK1 (dgdriv.f:142), the
# ie/morts.f Hamilton vigor G. jl had used the cycle-1 PREDICTED DG as a stand-in for the dub, so every unmeasured
# HT>4.5 small tree carried the wrong vigor (IE REGCAL fixture: DF 1.9" live kill 4.745 vs jl 5.727).
function ie_cycle0_wk1!(s::StandState)
    t, c = s.trees, s.calib; n = t.n
    (length(c.dub_wk2) == n && length(c.dub_wk3) == n) || return s
    @inbounds for i in 1:n; t.dg_prev[i] = ie_do220_dg(s, i); end
    return s
end
@inline ie_do220_dg(s::StandState, i::Int, dcur::Float32 = s.trees.dbh[i])::Float32 =
    do220_dg(s, i, dcur, ie_bratio(Int(s.trees.species[i]), dcur))
