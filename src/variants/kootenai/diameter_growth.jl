# =============================================================================
# diameter_growth.jl (kootenai) — KT large-tree DDS (kt/dgf.f, western Wykoff).
#
# Uses coefficients in dg_coefficients.jl + habitat_tables.jl. Two hooks (LS pattern):
#   kt_dgcons!(s)         — per-species DG constant DGCON (kt/dgf.f ENTRY DGCONS)
#   dgf!(s, ::Kootenai)   — per-tree WK2 = DDS (kt/dgf.f main body). KT stores the OUTSIDE-bark DDS
#                           directly (NO OB->IB conversion, unlike LS).
#
# DDS (kt/dgf.f:341): CONSPP + DGLD*ln(D) + CR*(DGCR+CR*DGCRSQ) + DGDBAL*BAL/ln(D+1) + CCFSQ*RELDEN^2
#   + DGDS*D^2 + DGLBA*ln(BA) + (MANAGD? DGPCC1 : DGPCC2)*PCCF1;  clamp >= -9.21.
#   CONSPP = DGCON(sp) + COR(sp) + DGCCFA(sp)*RELDEN  [sp11(OT): 0.01*DGCCFA*RELDEN]
#   DGCON  = DGHAB[ISPHAB] + DGFOR[ISPFOR] + DGEL*ELEV + DGEL2*ELEV^2
#            + (DGSASP*sin(ASP)+DGCASP*cos(ASP)+DGSLOP)*SLOPE + DGSLSQ*SLOPE^2 (+ ln(COR2))
#   ISPHAB = MAPHAB[KKTYPE, sp]  (KKTYPE = plot.habitat_code, set by site_setup!);  ISPFOR = MAPLOC[KOTFOR, sp]
#   BAL = (1 - PCT/100)*BA  [sp11: /100];  RELDEN = plot.relative_density
# =============================================================================

# KT PSIGSQ (kt/dgdriv.f:95): per-species prior variance of the DGSCOR calibration correction (SN/NE/CR
# use a scalar). Read by the shared calibrate_diameter_growth! for the COR shrinkage weight wc.
const KT_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0970, 0.0858, 0.1433, 0.0636, 0.0970, 0.0970, 0.0636, 0.0858]

"""KT per-stand DG setup (kt/dgf.f ENTRY DGCONS): fill calib.dg_const (DGCON), atten (OBSERV), bark copy."""
function kt_dgcons!(s::StandState)
    c = s.calib; ctl = s.control; p = s.plot
    kktype = Int(p.habitat_code)            # KKTYPE (site_setup! stored it here)
    kotfor = Int(p.forest_idx)              # KOTFOR forest index (1..10) for MAPLOC
    elev = p.elevation; slope = p.slope; asp = p.aspect
    @inbounds for sp in 1:nspecies(Kootenai())
        isphab = (1 <= kktype <= 175) ? Int(KT_MAPHAB[kktype, sp]) : 1
        ispfor = (1 <= kotfor <= 10)  ? Int(KT_MAPLOC[kotfor, sp]) : 1
        (isphab < 1 || isphab > 9) && (isphab = 1)
        (ispfor < 1 || ispfor > 7) && (ispfor = 1)
        dgcon = KT_DGHAB[isphab, sp] + KT_DGFOR[ispfor, sp] +
                KT_DGEL[sp] * elev + KT_DGEL2[sp] * elev * elev +
                (KT_DGSASP[sp] * fsin(asp) + KT_DGCASP[sp] * fcos(asp) + KT_DGSLOP[sp]) * slope +
                KT_DGSLSQ[sp] * slope * slope
        (ctl.dg_cor2_on && ctl.dg_cor2[sp] > 0f0) && (dgcon += flog(ctl.dg_cor2[sp]))
        c.dg_const[sp] = dgcon
        c.atten[sp]    = Float32(KT_OBSERV[isphab, sp])   # ATTEN = OBSERV(ISPHAB, ISPC)
        c.bark_a[sp]   = 0f0                              # KT bark: intercept 0, slope BKRAT (bratio chunk)
        c.bark_b[sp]   = KT_BKRAT[sp]
    end
    return s
end

"""KT `dgf!` hook — fill scratch.wk[2,i] with the (outside-bark) DDS per live tree (kt/dgf.f main body)."""
function dgf!(s::StandState, ::Kootenai)
    p, t, c, dens = s.plot, s.trees, s.calib, s.density
    wk2 = view(s.scratch.wk, 2, :)
    relden = p.relative_density        # RELDEN = stand CCF, set by compute_density!/DENSE (backdated-inclusive
                                       # during calibration at t.n=nlive+ndead, live-only during growth)
    ba = p.basal_area
    lnba = ba > 0f0 ? flog(ba) : 0f0
    managed = p.managed == Int32(1)
    nb = ppe_dds(s, s.variant)                    # PPE NBDENEFF (ppe_density.jl)
    D = dbg(s, "DGF"); ord = dbg_ord(s, D)
    D && rpt(s, "(/11(1X,F10.5))", view(c.dg_const, 1:11)..., KT_DGLD..., KT_DGCR..., KT_DGCRSQ..., KT_DGCCFA...)      # kt/dgf.f:282
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]
        sp = Int(t.species[i])
        D && dbg_newsp(t, ord, k) &&
            rptl(s, " DGCON=", c.dg_const[sp], " COR=", c.dg_cor[sp], "DGCCF=", KT_DGCCFA[sp], " RELDEN=", relden)
        d <= 0f0 && continue
        rd = sp == 11 ? 0.01f0 * KT_DGCCFA[sp] * relden : KT_DGCCFA[sp] * relden
        conspp = c.dg_const[sp] + c.dg_cor[sp] + rd
        ald = flog(d)
        cr  = Float32(t.crown_pct[i]) * 0.01f0                 # CR = ICR*0.01 (fraction 0..1; kt/dgf.f:327)
        bal = (1f0 - t.crown_ratio[i] / 100f0) * ba            # PCT = BA percentile
        sp == 11 && (bal = bal / 100f0)
        pt = Int(t.plot_id[i])
        pccf1 = (1 <= pt <= length(dens.point_ccf)) ? dens.point_ccf[pt] : 0f0
        dgpc = managed ? KT_DGPCC1[sp] : KT_DGPCC2[sp]
        dds = conspp +
              KT_DGLD[sp]   * ald +
              cr * (KT_DGCR[sp] + cr * KT_DGCRSQ[sp]) +
              KT_DGDBAL[sp] * bal / flog(d + 1f0) +
              KT_CCFSQ[sp]  * (relden * relden) +              # DGCCF2*CCF2, CCF2=RELDEN*RELDEN (kt/dgf.f:324,342)
              KT_DGDS[sp]   * d * d +
              KT_DGLBA[sp]  * lnba +
              dgpc * pccf1
        if nb !== nothing
            dds += nb[i]
        end
        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        if D                                                   # kt/dgf.f:349-366
            pc1 = KT_DGPCC1[sp] * (managed ? 1f0 : 0f0); pc2 = KT_DGPCC2[sp] * (managed ? 0f0 : 1f0)   # products: a zero keeps the sign it has in the DEBUG trace
            rptl(s, " I=", i)
            rptl(s, " CONSPP=", conspp, " DGLDS=", KT_DGLD[sp], " ALD=", ald, " D=", d, " CR=", cr, " DGCRS=", KT_DGCR[sp], " DGCRS2=", KT_DGCRSQ[sp],
                 " DGDBLS=", KT_DGDBAL[sp], " BAL=", bal, " DGCCF2=", KT_CCFSQ[sp], " CCF2=", relden * relden, " DGD2=", KT_DGDS[sp],
                 " DGLBAS=", KT_DGLBA[sp], " BA=", ba, " DGPC1=", pc1, " PCCF1=", pccf1, " DGPC2=", pc2, " DDS=", dds)
            rpt(s, _F_DGF_CCF, i, sp, d, bal, cr, relden, ba, dds)
            rptl(s, " CONSPP=", conspp, " PCT=", t.crown_ratio[i], " DGDBLS=", KT_DGDBAL[sp], " DGCCF2=", KT_CCFSQ[sp], " DGPC1=", pc1, " DGPC2=", pc2,
                 "CRMAX=", ((7f0, 6f0, 8f0, 8f0, 8f0, 8f0, 7f0, 9f0, 9f0, 7f0, 9f0)[sp] * 10f0 - 5f0) / 100f0,             # ICRLIM
                 " DBHCH=", sp == 7 ? 20f0 : sp == 11 ? 99f0 : 25f0)
        end
    end
    return s
end
