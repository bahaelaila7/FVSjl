# =============================================================================
# diameter_growth.jl (southeastalaska) — AK large-tree DDS (ak/dgf.f). Chunk 3 (beachhead).
#
# Hooks:
#   ak_dgcons!(s)          — per-species per-stand constants (ak/dgf.f ENTRY DGCONS):
#                            ATTEN=OBSERV; DGCON=0 (+ ln(COR2) if READCORD/LDCOR2); AK bark.
#   dgf!(s, ::SoutheastAlaska) — per-tree WK2 = DDS (ak/dgf.f main body).
#
# The AK model is a SINGLE Wykoff equation for ALL species (no per-species DDS branches):
#   BASEDG = exp(b1 + b2·D² + b3·ln(D) + b4·PBAL + b5·PRD + b6·ln(CR)
#                 + b7·ELEV + b8·SLOPE + b9·SLOPE·cos(ASPECT) + b10·ln(SI))   [annual, DOB]
#   with ELEV=elevation·100, SLOPE=slope·100, PRD = point ZeideSDI/point maxSDI, CR = crown %.
# then a multiplicative PERMAFROST modifier (species 4:7,13,16:23):
#   PFMOD = exp(PFCON+[PFPRES if LPERM]+PFDSQ·D²+PFLD·ln(D)+PFDBAL·PBAL+PFRD·PRD+PFLNCR·ln(CR)
#               +PFEL·ELEV+PFSLOP·SLOPE+PFSASP·SLOPE·cos(ASPECT)) / BASEDG
#   LPERM ⇒ cap PFMOD≤1 (permafrost slows growth); !LPERM ⇒ floor PFMOD≥1. Else species PFMOD=1.
# then period + species-multiplier + inside-bark conversion:
#   DGPRED = YR·BASEDG·PFMOD·ak_dgmult(sp);  BRAT=ak_bratio(sp,D)
#   DDS = ln((D+DGPRED)²·BRAT² − D²·BRAT²) + COR(sp) + DGCON(sp);  floor −9.21;  WK2 = DDS.
#
# VALIDATED BIT-EXACT vs the live FVSak `DEBUG DGF` dump on akt01 (54 records, 0 mismatch,
# WK2 rel-err 0.0). akt01 is all non-permafrost species (SS/WH/YC/RC/LP/MH) with DGRD=0 ⇒
# PRD & PFMOD do not enter; the PERMAFROST + PRD point-Zeide path is a LATER run (the engine
# lacks the per-point Zeide-SDI density SDICAL/SDICLS machinery ak/dgf.f needs for PRD).
# =============================================================================

# ak/bratio.f — 3 bark-equation types (a=AK_BARK_A, b=AK_BARK_B, type=AK_BARK_TYPE).
function ak_bratio(sp::Int, d::Float32)
    d <= 0f0 && return 0.99f0
    typ = AK_BARK_TYPE[sp]; a = AK_BARK_A[sp]; b = AK_BARK_B[sp]
    br = if typ == 1
        dbt = a * fpow(d, b); (d - dbt) / d    # DBT=a·DOB^b (REAL**REAL = powf), BRATIO=(D−DBT)/D
    elseif typ == 2
        (a + b * d) / d                        # BRATIO=(a+b·DOB)/DOB
    elseif typ == 3
        (a * fpow(d, b)) / d                   # DIB=a·DOB^b (powf), BRATIO=DIB/D
    else
        0.9f0
    end
    br > 0.99f0 && (br = 0.99f0)
    br < 0.80f0 && (br = 0.80f0)
    return br
end

# ak/dgf.f ENTRY DGCONS — ATTEN=OBSERV; DGCON=0 unless READCORD (LDCOR2) adds ln(COR2).
function ak_dgcons!(s::StandState)
    c = s.calib; ctl = s.control
    D = dbg(s, "DGCONS"); q = D ? dbg_rcon_open(s) : 0
    D && rptl(s, "ENTER DGCONS")
    @inbounds for sp in 1:23
        c.atten[sp] = AK_OBSERV[sp]
        dgcon = 0f0
        (ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0) && (dgcon += flog(ctl.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        D && rpt(s, "(' IN DGF-DGCONS: ISPC, SITEAR(ISPC), DGCON(ISPC),','COR2(ISPC): ', I5,F7.1,2F10.3)", sp, s.plot.sp_site_index[sp], dgcon, ctl.dg_cor2[sp])
        # AK bark is applied inside dgf! via ak_bratio; expose (a,b) for the engine's DBH-update
        # step as the type-appropriate linear surrogate is NOT valid for AK — bark_a/b unused here.
    end
    D && dbg_rcon_close(s, q)
    return s
end

# ak/dgf.f main body — per-tree WK2 = DDS.
function dgf!(s::StandState, ::SoutheastAlaska)
    p, t, c, dens = s.plot, s.trees, s.calib, s.density
    wk2 = view(s.scratch.wk, 2, :)
    yr = htg_period(s.variant)                # /CONTRL/ YR = 10 (ak/blkdat.f DATA YR /10.0/), not the TIMEINT cycle length
    temel  = p.elevation * 100f0              # TEMEL = ELEV·100
    temslp = p.slope * 100f0                  # TEMSLP = SLOPE·100
    temsasp = temslp * fcos(p.aspect)         # TEMSASP = TEMSLP·COS(ASPECT) (glibc cosf)
    # LPERM — AK PERMAFROST keyword (grincr.f:203). grincr sets LPERM then calls DGDRIV for the GROWTH
    # prediction (LPERM live), but the LSTART DG/crown calibration runs earlier in CRATET with LPERM still
    # at its grinit .FALSE. default (verified: the CRATET DGF passes show PFMOD>1 = the floor≥1 branch even
    # with PRMFROST ON). jl mirrors this: apply LPERM only on the GROWTH pass, NOT during calibration —
    # signalled by calib_dbh (non-empty only inside the calibration dgf! call, AK-scoped). Off ⇒ PFMOD
    # floor≥1; On ⇒ +PFPRES presence term, cap PFMOD≤1 (permafrost slows growth).
    lperm = s.control.permafrost && isempty(s.calib.calib_dbh)
    # PRD = point ZeideSDI/point maxSDI (ak/dgf.f SDICAL→XMAXPT + SDICLS→ZRD, computed ONCE per DGF call).
    # dgf.f: SDICAL(IWHO=2) fills XMAXPT (IWHO-independent); the SDICLS loop over points (IWHO=1, JSPEC=0,
    # DLO=0/DHI=500) fills ZRD(pt). Inert for the DGRD=0 coastal species (AK_DGRD[sp]=0); load-bearing for
    # the interior/permafrost/hardwood species (4-7,13-23). Computed on the CURRENT t.dbh at call time
    # (backdated during LSTART calibration, current during growth), matching FVS's per-pass SDICAL/SDICLS.
    xmaxpt, zrd, _ = point_zeide!(s)
    npt_prd = length(xmaxpt)
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    if D                                                       # ak/dgf.f:259-292
        rpt(s, "(' ENTERING DGF  CYCLE =',I5)", dbg_icyc(s))
        rptl(s, "IN DGF,HTCON=", dbg_htcon(s)); rptl(s, "RMAI=", dbg_rmai(s), "ELEV=", p.elevation, "RELDEN=", p.relative_density)
        rpt(s, "(/11(1X,F10.5))", view(c.dg_const, 1:23)..., zeros(Float32, 23)..., AK_DGLD..., AK_DGLNCR..., AK_DGDBAL...)
        rptl(s, "IN DGF, CALL SDICLS - POINT COUNT ", trunc(Int, p.pi))
        for j in 1:trunc(Int, p.pi); rptl(s, " POINT ", j, " SDICZ= ", j <= length(zrd) ? zrd[j] : 0f0); end
    end
    sp0 = 0; dpf2 = D ? dbg_ak_pf2(s) : 0f0
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]
        if D
            sp = Int(t.species[i])
            while sp0 < sp
                sp0 += 1; rptl(s, " TOP OF SPECIES LOOP, ISPC= ", sp0, " ISCT= ", sp0 == sp ? k : 0)
                sp0 == sp && rptl(s, "  SPECIES VARIABLES, TEMEL=", temel, " TEMSLP=", temslp, " ASPECT=", p.aspect, " TEMSASP=", temsasp,
                                  " SSITE=", p.sp_site_index[sp], " LOG(SSITE)=", flog(p.sp_site_index[sp]))
            end
            rptl(s, " TOP OF TREE LOOP, I= ", i, " D= ", d)
        end
        d <= 0f0 && continue
        sp = Int(t.species[i])
        d2 = d * d
        cr = Float32(t.crown_pct[i])          # CR = REAL(ICR(I)) — crown ratio in PERCENT
        pbal = dens.point_bal[i]              # PBAL = PTBALT(I)
        ip = Int(t.plot_id[i])                # PRD = ZRD(pt)/XMAXPT(pt); 0 if the point has no BA (XMAXPT≤0)
        prd = (1 <= ip <= npt_prd && xmaxpt[ip] > 0f0) ? zrd[ip] / xmaxpt[ip] : 0f0
        ssite = p.sp_site_index[sp]           # SSITE = SITEAR(ISPC)
        dgcomp1 = AK_DGEL[sp]*temel + AK_DGSLOP[sp]*temslp + AK_DGSASP[sp]*temsasp + AK_DGLNSI[sp]*flog(ssite)
        dgcomp2 = AK_DGDISQ[sp]*d2 + AK_DGLD[sp]*flog(d) + AK_DGDBAL[sp]*pbal + AK_DGRD[sp]*prd + AK_DGLNCR[sp]*flog(cr)
        basedg = fexp(AK_DGCONB1[sp] + dgcomp2 + dgcomp1)
        if D
            rptl(s, "  TREE VARIABLES, D^2=", d2, " LOG(D)=", flog(d), " PBAL=", pbal, " PRD=", prd, " CR=", cr, " LOG(CR)=", flog(cr))
            rptl(s, "  BASEDG EQN, DGCONB1=", AK_DGCONB1[sp], " DGCOMP1=", dgcomp1, " DGCOMP2=", dgcomp2, " BASEDG=", basedg)
        end
        # permafrost modifier
        pfmod = 1.0f0
        if sp in AK_PERM_SP
            pfcomp1 = AK_PFEL*temel + AK_PFSLOP*temslp + AK_PFSASP*temsasp
            pfcomp2 = AK_PFDSQ*d2 + AK_PFLD[sp]*flog(d) + AK_PFDBAL[sp]*pbal + AK_PFRD[sp]*prd + AK_PFLNCR*flog(cr)
            if lperm
                pfmod = fexp(AK_PFCON[sp] + AK_PFPRES + pfcomp2 + pfcomp1) / basedg
                pfmod > 1f0 && (pfmod = 1f0)
            else
                pfmod = fexp(AK_PFCON[sp] + pfcomp2 + pfcomp1) / basedg
                pfmod < 1f0 && (pfmod = 1f0)
            end
            D && (dpf2 = pfcomp2)
        end
        D && rptl(s, "  PF MODIFIER, PFCON=", AK_PFCON[sp], " PFPRES=", AK_PFPRES, " PFCOMP1", sp in AK_PERM_SP ? AK_PFEL*temel + AK_PFSLOP*temslp + AK_PFSASP*temsasp : 0f0,
                  " PFCOMP2", dpf2, " PFMOD= ", pfmod)          # PFCOMP2 of the last tree that had one
        dgpred = yr * basedg * pfmod * ak_dgmult(sp)
        brat = ak_bratio(sp, d)
        tempd1 = d * brat                     # current DIB
        tempd2 = (d + dgpred) * brat          # grown DIB
        dds = flog(tempd2*tempd2 - tempd1*tempd1) + c.dg_cor[sp] + c.dg_const[sp]
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        if D
            rptl(s, "  YR=", yr, " DGPRED=", dgpred)
            rptl(s, " END OF TREE LOOP, BRAT=", brat, " TEMPD1=", tempd1, " DUP=", d + dgpred, " TEMPD2=", tempd2, " COR=", c.dg_cor[sp],
                 " DGCON(ISPC)", c.dg_const[sp])
            rptl(s, " DDS=", dds, "WK2(I)=", dds)
        end
    end
    if D
        for j in sp0+1:23; rptl(s, " TOP OF SPECIES LOOP, ISPC= ", j, " ISCT= ", 0); end
        _dbg_dgf_leave!(s)
    end
    return s
end

# PRD point-Zeide relative density is now wired directly in dgf! via point_zeide! (crown.jl),
# which ports ak/sdical.f SDICAL(XMAXPT) + SDICLS(ZRD). PRD = ZRD(pt)/XMAXPT(pt) per tree's point.
