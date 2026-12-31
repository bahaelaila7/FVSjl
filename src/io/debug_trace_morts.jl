# =============================================================================
# debug_trace_morts.jl — the DEBUG text of MORTS (with VARMRT and its copies, MSBMRT) in the variants whose mortality is the SDI one:
# {sn,vls,cr,bm,ut,tt,so,nc,ca,oc,ec,ws,em}/morts.f. FVSjl's mortality! sums the background rate once and takes the passes without the
# per-tree rates, so the trace walks the Fortran statements itself, ahead of the calculation, and changes nothing.
# =============================================================================
_f32s(v, n) = Any[v[i] for i in 1:n]
# IF(LZEIDE.AND.(D.LT.DBHZEIDE)) .. : the trees the sums leave out (the variant's own lines)
_morts_pm(s, v) = s.coef.species[:mort_bkgd_intercept], s.coef.species[:mort_bkgd_dbh]
_morts_rn(v) = v isa Union{CentralCalifornia,OregonCoast,WestSierra} ? "RW/GS" : "RW"
_morts_grip(x::Float32, cap::Float32) = 1f0 / (1f0 + fexp(clamp(x, -cap, cap)))

"VARMRT, BMTMRT, TTMRT, UTMRT, NWCMRT, SCOMRT (one text): the DEBUG argument is that of MORTS. `wk2` is changed as Fortran's."
function dbg_varmrt!(s, v, wk2::Vector{Float32}, tokill::Float32, efftr_args...)
    t = s.trees; n = t.n; tpa = t.tpa
    rpt(s, "('0ENTERING VARMRT CYCLE =',I3,' DENSITY RELATED TOKILL = ',F6.1)", dbg_icyc(s), tokill)
    if tokill == 0f0
        for i in 1:n; tokill += wk2[i]; end
        rptl(s, " BACKGROUND TOKILL = ", tokill)
    end
    temkil = tokill; jpass = 0; fill!(wk2, 0f0); tw = zeros(Float32, n); e = zeros(Float32, n); short = 0f0
    pass1 = v isa Ontario ? _varmrt_efftr!(e, s, v, t, n, efftr_args...; trace = true) : _varmrt_efftr!(e, s, v, t, n, efftr_args...)
    rpt(s, "(' MORTALITY EFFICIENCY VALUES, ITRN = ',I7,(/10F10.5))", n, _f32s(e, n)...)
    rptl(s, " TREES KILLED IN ONE PASS = ", pass1)
    npass = _varmrt_passes(tokill, pass1)
    rptl(s, " APPROXIMATE NUMBER OF PASSES NEEDED = ", npass)
    while true
        jpass += 1; jpass > 1 && (temkil = short)
        isw = 0; kilal = false; adj = 1f0; temsum = 0f0
        while true
            temsum = 0f0; rem = 0f0
            for i in 1:n
                left = tpa[i] - wk2[i]; left > 0f0 || continue
                o = tw[i]
                tw[i] = npass > 0 && Float32(npass) * flog(max(1f0 - e[i], 1f-30)) < -23f0 ? left : -left * (fpowi(1f0 - e[i], npass) - 1f0)
                rptl(s, " I,PROB,WK2,TPALFT,EFFTR,TEMWK2,", "OTEM2= ", i, tpa[i], wk2[i], left, e[i], tw[i], o)
                temsum += tw[i]; _varmrt_killable(e[i]) && (rem += left)
            end
            rptl(s, " AFTER GUESS ", jpass, " TEMSUM= ", temsum, "  TOKILL= ", tokill)
            mn = npass > 50 ? 5 : npass > 20 ? 2 : 1
            if temsum == 0f0
                rem > 0f0 && (npass += mn; isw = 2; continue)
                break
            end
            adj = temkil / temsum
            if adj < 0.8f0
                isw == 2 && break
                rptl(s, " TEMKIL,TEMSUM,PASS1,NPASS= ", temkil, temsum, pass1, npass)
                st = _varmrt_step_down(temsum, temkil, pass1, mn, npass); st == 0 && break
                npass -= st; isw = 1
                rptl(s, " ADJUST= ", adj, "  IS TO SMALL,", " MIN STEP= ", mn, " NEW NPASS= ", npass)
                npass <= 0 && break
            elseif adj > 1.2f0
                isw == 1 && break
                _varmrt_killall!(tw, e, tpa, wk2, n, temkil, rem) && (kilal = true; adj = 1f0; break)
                npass += _varmrt_step_up(temkil, temsum, pass1, mn); isw = 2
                rptl(s, " ADJUST= ", adj, "  IS TO BIG,", " MIN STEP= ", mn, " NEW NPASS= ", npass)
            else
                break
            end
        end
        short = 0f0
        rptl(s, " TEMKIL= ", temkil, "  TEMSUM= ", temsum, "  ADJUSTMENT= ", adj)
        for i in 1:n
            tpa[i] - wk2[i] < 0.00001f0 && continue
            x = tw[i] * adj
            if tpa[i] - wk2[i] - x <= 0.00001f0
                tw[i] = v isa Ontario ? tpa[i] : tpa[i] - wk2[i]
                rptl(s, " SHORT,I,XKILL,PROB,WK2= ", short, i, x, tpa[i], wk2[i])
                short += x - tpa[i] + wk2[i]
                rptl(s, " SHORT= ", short); pass1 -= e[i]
            else
                tw[i] = x
            end
            wk2[i] += tw[i]
        end
        rpt(s, "(' ADJUSTED MORTALITY VALUES, ITRN = ',I7,(/10F10.5))", n, _f32s(wk2, n)...)
        rptl(s, " SHORT = ", short)
        (short > 0f0 && !kilal) || break
        npass = _varmrt_passes(short, pass1)
        rptl(s, " SHORT,PASS1, ADJUSTED PASSES NEEDED", "= ", short, pass1, npass)
    end
    return
end

"MSBMRT (base/msbmrt.f)."
function dbg_msbmrt!(s, wk2::Vector{Float32}, eff::Float32, t2::Float32, dlo::Float32, dhi::Float32, mflag::Int, fint::Float32)
    t = s.trees; n = t.n; ic = dbg_icyc(s); ind = s.density.morts_ind; kil = 0f0
    length(ind) == n || (ind = Vector{Int32}(undef, n); _rdpsrt!(view(t.dbh, 1:n), ind))
    rpt(s, "(' ENTERING SUBROUTINE MSBMRT  CYCLE =',I5,'  TREES TO KILL = ',F9.4,'  MORTALITY EFFICIENCY =',F9.4)", ic, t2, eff)
    rpt(s, "(' ENTERING SUBROUTINE MSBMRT  LOWER DBH =',F7.3,'  UPPER DBH =',F7.3,'  MORTALITY FLAG = ',I4)", dlo, dhi, mflag)
    rpt(s, "(' ENTERING MSBMRT ITRN,WK2= ',I10,/,97(' ',14F9.4,/))", n, _f32s(wk2, n)...)
    rpt(s, "(' IN MSBMRT ITRN,IND =',I6,/,86(' ',32I4,/))", n, _f32s(ind, n)...)
    up = mflag == 1 || mflag == 3
    for k in (up ? (1:1:n) : (n:-1:1))
        i = Int(ind[k]); de = t.dbh[i] + (t.diam_growth[i] / variant_bratio(s, t.species[i], t.dbh[i], t.height[i])) * (fint / 10f0)
        de >= dlo && de < dhi || continue
        x = (t.tpa[i] - wk2[i]) * eff
        t.tpa[i] - wk2[i] - x < 0.00001f0 && (x = t.tpa[i] - wk2[i])
        x < 0f0 && (x = 0f0); kil + x > t2 && (x = t2 - kil)
        kil += x; wk2[i] += x
        rpt(s, up ? "(' IN MSBMRT13 IJ,DBH,PROB,WK2,XKILL,SUMKIL,T2KILL,EFFMRT= ',/,' ',I5,7F12.5)" :
                    "(' IN MSBMRT2 IJ,DBH,PROB,WK2,XKILL,SUMKIL,T2KILL,EFFMRT= ',/,' ',I5,7F12.5)", i, de, t.tpa[i], wk2[i], x, kil, t2, eff)
        kil >= t2 && break
    end
    rpt(s, "(' LEAVING MSBMRT 9010 FORMAT ITRN,WK2= ',I10,/,97(' ',14F9.4,/))", n, _f32s(wk2, n)...)
    rpt(s, "(' LEAVING SUBROUTINE MSBMRT  CYCLE =',I5)", ic)
    return
end

"MORTS up to label 45. With SDICAL named and MORTS not, its own lines go to a buffer that is thrown away: every pass calls SDICAL."
function dbg_morts!(s, v, fint::Float32)
    D = dbg(s, "MORTS"); (D || dbg(s, "SDICAL") || dbg(s, "CLMAXDEN")) || return
    m = _mrep(s); io = m.out
    D || (m.out = IOBuffer())
    try
        _dbg_morts!(s, v, fint, D, io)
    finally
        m.out = io
    end
    return
end
function _dbg_morts!(s, v, fint::Float32, D::Bool, io::IOBuffer)
    t = s.trees; n = t.n; p = s.plot; c = s.control; den = s.density; ic = dbg_icyc(s); yr = htg_period(v); z = c.zeide_sdi
    n == 0 && !D && return
    sn = v isa Southern; em = v isa EasternMontana; tt_ = v isa Teton; oc = v isa OregonCoast; vls = v isa Union{CentralStates,LakeStates,Northeast}
    lo(d) = v isa Union{CentralStates,LakeStates,Northeast,CentralCalifornia,OregonCoast} ? d < c.dbh_sdi : d < (z ? c.dbh_zeide : c.dbh_stage)
    rq = p.qmd; ba = p.basal_area; ord = _dbg_ind1(s, false); wk2 = zeros(Float32, n)
    D && rpt(s, "('ENTERING SUBROUTINE MORTS  CYCLE =',I4)", ic)
    if sn
        D && rpt(s, "('IN MORTS 9010 ICYC,RMSQD= ',I5,2F10.2)", ic, rq)
    else
        D && rpt(s, vls ? "('IN MORTS 9010 ICYC,RMSQD= ',I5,5X,F10.5)" : "('IN MORTS 9010 ICYC,RMSQD= ',I5,5X,F6.2)", ic, rq)
    end
    cep = den.mort_intercept; slpm = den.mort_slope; tpam = den.tpa_mort
    rq == 0f0 && (cep = slpm = 0f0)
    pl = p.pct_sdimax_mort_lo > 0f0 ? p.pct_sdimax_mort_lo : 0.55f0; pu = _dbg_pmsdiu(s)
    bk(i) = variant_bratio(s, t.species[i], t.dbh[i], t.height[i])
    gr(i) = (t.diam_growth[i] / bk(i)) * (fint / yr)
    T = 0f0; sq0 = 0f0; sq1 = 0f0; r0 = 0f0; r1 = 0f0; g1 = 0f0
    for i in ord
        d = t.dbh[i]; lo(d) && continue
        g = gr(i); pr = t.tpa[i]; g1 = g
        sq1 += pr * (d * d + (2f0 * d * g + g * g)); sq0 += pr * fpow(d, 2f0)
        z && (r1 += pr * fpow(d + g, 1.605f0); r0 += pr * fpow(d, 1.605f0))
        T += pr
    end
    if D
        sn ? rptl(s, "SDQ0,SD2SQ,SUMDR0,SUMDR10,T= ", sq0, sq1, r0, r1, T) : rptl(s, "SDQ0,SD2SQ,SUMDR0,SUMDR10= ", sq0, sq1, r0, r1)
    end
    if ic > 1 && abs(T - tpam) > 1f0
        cep = slpm = 0f0
        D && rptl(s, "RESETTING SLOPE,INTERCEPT T,TPAMRT= ", T, tpam)
    end
    T < 1f0 && return
    q0 = sqrt(sq0 / T); q1 = sqrt(sq1 / T); dr0 = 0f0; dr1 = 0f0; isisp = Int(p.site_species)
    D && tt_ && rptl(s, "TESTMORTS,249,T,ISISP", T, isisp)
    z && (dr0 = fpow(r0 / T, 1f0 / 1.605f0); dr1 = fpow(r1 / T, 1f0 / 1.605f0))
    D && rptl(s, "IN MORTS, T,ISISP,LZEIDE= ", T, isisp, z)
    dia0 = z ? dr0 : q0; d10 = z ? dr1 : q1
    aved = 0f0
    if em || tt_
        w = 0f0; for i in 1:n; w += t.tpa[i]; aved += t.dbh[i] * t.tpa[i]; end; aved /= w
    end
    ham = em || tt_ ? dbg_ham(s, v) : nothing
    treeit = 0f0; knt = 0; ipass = 0; tn = 0f0; cepmsb = 0f0; cst = 0f0; q1n = 0f0; dr1n = 0f0
    qmsb = c.msb_slope != 0f0 ? c.msb_qmd : 999f0; slm = c.msb_slope; b0v, b1v = _morts_pm(s, v)
    smo = oc && s.calib.op_org_ran && length(s.calib.op_mortexp) == n ? _sum_in_order(view(s.calib.op_mortexp, 1:n)) : 0f0
    bamax = 0f0; rip = 0f0; rn = 0f0; tn10 = 0f0; dlast = 0f0; sx = 0f0
    while true
        delt = 0.005454154f0 * d10 * d10 * T - ba
        D && rpt(s, tt_ ? "('IN MORTS  DQ0 = ',F8.2,' DQ10 = ',F10.2,' T = ',F8.2,' SD2SQ = ',F10.2)" :
                    vls ? "('IN MORTS  DQ0 = ',F10.5,' DQ10 = ',F10.2,' T = ',F8.2,' SD2SQ = ',F10.2,' DR0= ',F10.2,' DR10= ',F10.2)" :
                          "('IN MORTS  DQ0 = ',F8.2,' DQ10 = ',F10.2,' T = ',F8.2,' SD2SQ = ',F10.2,' DR0= ',F10.2,' DR10= ',F10.2)",
                 q0, q1, T, sq1, dr0, dr1)
        if dia0 < 0.3f0
            d10 = 0.3f0 + d10 - dia0; dia0 = 0.3f0
            D && rptl(s, "RESETTING DIA0,D10= ", dia0, d10)
        end
        sx0 = stand_sdimax(s); bm0 = c.lbamax ? c.ba_max : sx0 * 0.5454154f0 * pu; rz = 0f0
        if em || tt_                       # BA10 .. RZ with the BAMAX of the SDICAL before this one
            bmx = ipass == 0 ? dbg_bamax(s, bm0) : bm0; b10 = ba + ((bmx - ba) / bmx) * delt
            rz = 1f0 - fpow(1f0 - min((T - b10 / (0.005454154f0 * d10 * d10)) / T, 0.9999f0), 0.1f0)
        end
        nul = _mrep(s).out; _mrep(s).out = io; dbg_sdical!(s, 0); _mrep(s).out = nul
        bamax = bm0; sx = clim_sdical_xmax(s, sx0, fint); cst = sx / 0.02483133f0
        v isa EastCascades && rptl(s, "SDIMAX,BAMAX= ", sx, bamax)              # ec/morts.f:387
        rptl(s, "SDIMAX,CONST,BAMAX= ", sx, cst, bamax)
        if sx < 5f0
            tn10 = 0f0
        else
            ipath = 0; T > 35000f0 && (T = 35000f0)
            m0 = min(cst * fpow(dia0, -1.605f0), 35000f0); t85 = m0 * pu; t55 = pl * m0
            rptl(s, "TMD0,PMSDIU,PMSDIL,T85D0,T55D0= ", m0, pu, pl, t85, t55)
            m1 = min(cst * fpow(d10, -1.605f0), 35000f0); u85 = m1 * pu; u55 = pl * m1
            rptl(s, "TMD10,PMSDIU,PMSDIL,T85D10,T55D10= ", m1, pu, pl, u85, u55)
            v isa BlueMountains ? rpt(s, "('IN MORTS ICYC,MAX SDI, BAMAX  =',I5,2F10.1)", ic, sx, bamax) : rpt(s, "('IN MORTS ICYC,MAX SDI =',I5,F10.1)", ic, sx)
            slm != 0f0 && (cepmsb = flog(cst * fpow(qmsb, -1.605f0)) - slm * flog(qmsb))
            rptl(s, "MATURE STAND BOUNDARY SETTINGS, QMDMSB,", "CEPMSB,SLPMSB,D10= ", qmsb, cepmsb, slm, d10)
            if T > t85
                tn10 = u85
            elseif T > t55 && abs(t85 - T) <= 5f0
                tn10 = u85
            elseif T <= t55 && T <= u55
                tn10 = T
            else
                ipath = T > t55 ? 1 : 2; ipath == 1 && (knt = 1; treeit = T + 0.1f0 * T); slp = 0f0; ce = 0f0
                while true
                    tem = ipath == 2 ? T : treeit
                    rptl(s, "MORTS 220,TEM,CONST", tem, cst)
                    d55 = (flog(tem) - flog(pl * cst)) / -1.605f0; l55 = flog(tem); d85 = d55 * 1.25f0
                    rptl(s, "D55M,T55M,D85M= ", d55, l55, d85); l85 = 0f0
                    while true
                        d85 > 5f0 && (d85 = 5f0); d85 < 0.125f0 && (d85 = 0.125f0)
                        l85 = flog(cst * fpow(fexp(d85), -1.605f0) * pu); slp = (l85 - l55) / (d85 - d55)
                        rptl(s, "D55M,D85M,T55M,T85M,SLP= ", d55, d85, l55, l85, slp)
                        (slp > -0.5f0 && d85 < 5f0) || break
                        d85 += 0.1f0
                    end
                    ce = l55 - slp * d55
                    T <= t55 && break
                    rptl(s, "MORTS,359,DIA0", dia0)
                    tp = ce + slp * flog(dia0); df = T - fexp(tp)
                    rpt(s, "('MORTS 9050',13F9.3,I4)", dia0, d10, T, treeit, tem, d55, l55, d85, l85, slp, ce, tp, df, knt)
                    -5f0 <= df <= 5f0 && break
                    treeit += 0.5f0 * df; knt += 1; knt <= 100 || break
                end
                slpm == 0f0 && (slpm = slp); cep == 0f0 && (cep = ce)
                rptl(s, "D10,CEPMRT,SLPMRT= ", d10, cep, slpm)
                tn10 = fexp(cep + slpm * flog(d10)); tn10 >= u85 && (tn10 = u85)
            end
            rpt(s, "('MORTS 9060',6(F10.3,3X),I4)", dia0, d10, T, tn10, treeit, cst, knt)
        end
        tn10 > T && (tn10 = T); tn10 < 0.1f0 && (tn10 = 0f0)
        rn = 1f0 - fpow(1f0 - ((T - tn10) / T), 1f0 / fint)
        rptl(s, "TESTMORTS, RN=", rn, "T=", T, "TN10=", tn10)
        oc && rptl(s, " IN MORTS SMORMT= ", smo)
        k = 1; g = g1; reld = 0f0                                  # G of the last tree above (em/morts.f:322) until a tree sets it
        while k <= n
            sp = Int(t.species[ord[k]]); b0 = b0v[sp]; b1 = b1v[sp]
            while k <= n && Int(t.species[ord[k]]) == sp
                i = ord[k]; k += 1; pr = t.tpa[i]; wk2[i] = 0f0; pr <= 0f0 && continue
                d = t.dbh[i]; wki = 0f0
                if oc && smo > 0f0
                    wki = min(s.calib.op_mortexp[i], pr); wk2[i] = wki
                    rptl(s, " IN MORTS I,ISPC,D,WK2,IORG= ", i, sp, d, wk2[i], s.calib.op_iorg[i])
                elseif (em && !_em_orig_species(sp)) || (tt_ && sp == 10)
                    d, g, reld, wki, rip = dbg_ham_rate(s, v, ham, i, sp, b0, aved, rz, bamax, ic, fint)
                    wki > pr && (wki = pr); wk2[i] = wki
                    if tt_
                        rpt(s, "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  RELDBH=',F7.4,',  BA=',F7.2,',  INIT PROB=',F7.3/', TREES DYING=',F7.3,'RES PROB=',F7.3,',  VOL LOST=',F9.3)",
                            i, sp, d, g, reld, ba, pr, wki, pr - wki, wki * t.cuft_vol[i] / fint)
                        continue
                    end
                else
                    ri = 1f0 / (1f0 + fexp(em ? b0 + b1 * d + EM_PMDSQ[sp] * d * d : b0 + b1 * d))
                    if mort_ri_floor_sp(v, sp) || (v isa Klamath && sp == 12)
                        ri < 0.0001f0 && (ri = 0.0001f0)
                        rptl(s, " IN MORTS - " * _morts_rn(v) * " DEBUG", " ISPC=", sp, " D=", d, " RI=", ri)
                    end
                    sn || (ri = 0.5f0 * ri)
                    rip = rn; tem = min(cst * fpow(d10, -1.605f0), 35000f0) * pl
                    (T <= tem || rn <= 0f0) && (rip = ri); rip > 1f0 && (rip = 1f0)
                    x = rip == rn ? 1f0 : active_mort_mult(c, sp, current_cycle_year(s), d)
                    wki = pr * (1f0 - fpow(1f0 - rip, fint)) * x; wki > pr && (wki = pr)
                    rpt(s, "('MORTALITY RATE ESTIMATES FOR TREE ',I4,', DBH = ',F6.2/' RI = ',F7.5,' RN = ',F7.5,' RIP = ',F7.5)", i, d, ri, rn, rip)
                    wk2[i] = wki
                end
                vl = wki * t.cuft_vol[i] / fint
                if em
                    rpt(s, "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  RELDBH=',F7.4,',  BA=',F7.2,',  INIT PROB=',F9.3/', TREES DYING=',F9.3,'  RES PROB=',F9.3,',  VOL LOST=',F9.3)",
                        i, sp, d, g, reld, ba, pr, wki, pr - wki, vl)
                else
                    rpt(s, _MORTS_9080, i, sp, d, pr, wki, pr - wki, vl)
                end
            end
            vls || rpt(s, "('IN MORTS,  ISPC=',I3,11X,'B0=',F8.6,',  B1=',F8.6)", sp, b0, b1)
        end
        oc && smo > 0f0 && break
        if !em
            st = rip == rn ? max(T - tn10, 0f0) : 0f0
            tn10 >= 0.1f0 && dbg_varmrt!(s, v, wk2, st)
        end
        tn = 0f0; s1 = 0f0; sr = 0f0; ipass += 1
        for i in 1:n
            d = t.dbh[i]; lo(d) && continue
            g_ = gr(i); x = t.tpa[i] - wk2[i]; g1 = g_
            s1 += x * (d * d + (2f0 * d * g_ + g_ * g_)); z && (sr += x * fpow(d + g_, 1.605f0)); tn += x
        end
        tn == 0f0 && break
        q1n = sqrt(s1 / tn); dr1n = z ? fpow(sr / tn, 1f0 / 1.605f0) : 0f0
        rptl(s, "MORTS CHECK DIA. IPASS,DQ10,DR10", "DQ10N,DR10N= ", ipass, q1, dr1, q1n, dr1n)
        dn = z ? dr1n : q1n
        ipass == 10 && break
        (abs(d10 - dn) > 0.1f0 && dn > dia0) || break
        d10 = dn
    end
    if d10 > qmsb && tn > 0f0 && !(oc && smo > 0f0)
        mm = fexp(cepmsb + slm * flog(d10)); t85 = mm * pu; more = max(tn - t85, 0f0); cls = 0f0
        rptl(s, "ALTERNATE MORTALITY LOGIC, D10,TN,", "QMDMSB,CEPMSB,SLPMSB,TMMSB,T85MSB,PMSDIU,TMORE= ")
        rptl(s, d10, tn, qmsb, cepmsb, slm, mm, t85, pu, more)
        for i in 1:n
            de = t.dbh[i] + gr(i); de >= c.msb_dlo && de < c.msb_dhi && (cls = cls + t.tpa[i] - wk2[i])
        end
        rptl(s, "ALT MORT LOGIC DLOMSB,DHIMSB,TPACLS", " = ", c.msb_dlo, c.msb_dhi, cls)
        if more > cls
            _msb_cancelled!(s, cls, more)
        else
            f = Int(c.msb_flag); e = c.msb_eff
            f == 3 ? (e = more / cls) : cls * e < more && (e = more / cls; mr_msb_eff!(s, c.msb_eff, e, ""))
            dbg_msbmrt!(s, wk2, e, more, c.msb_dlo, c.msb_dhi, f, fint)
        end
    end
    sc = c.sp_size_cap
    for i in 1:n
        sp = Int(t.species[i]); d = t.dbh[i]; pr = t.tpa[i]
        (d + gr(i) >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1) || continue
        wk2[i] = min(max(wk2[i], pr * sc[sp, 2] * fint / yr), pr)
        rptl(s, "SIZE CAP RESTRICTION IMPOSED, ", "I,IS,D,P,SIZCAP 1-3,WK2 = ", i, sp, d, pr, sc[sp, 1], sc[sp, 2], sc[sp, 3], wk2[i])
    end
    knt2 = 0
    while true
        tnew = 0f0; bnew = 0f0; qn = 0f0; dead = 0f0
        for i in 1:n
            x = t.tpa[i] - wk2[i]; d = t.dbh[i]; b = bk(i); g = (t.diam_growth[i] / b) * (fint / yr); dlast = d
            sn && rptl(s, "I,DG,BARK,FINT,G= ", i, t.diam_growth[i], b, fint, g)
            tt_ && rptl(s, "I,D,DG,BARK,PROB,WK2,P= ", i, d, t.diam_growth[i], b, t.tpa[i], wk2[i], x)
            tnew += x; e2 = fpow(d + g, 2f0); bnew += (0.0054542f0 * e2) * x; dead += (0.0054542f0 * e2) * wk2[i]; qn += e2 * x
            rptl(s, "I,P,D,G,TNEW,BANEW,QMDNEW,BADEAD= ", i, x, d, g, tnew, bnew, qn, dead)
        end
        qn = tnew > 0f0 ? sqrt(qn / tnew) : 0f0
        rptl(s, "ICYC,BANEW,BAMAX,TNEW,QMDNEW,KNT2= ", ic, bnew, bamax, tnew, qn, knt2)
        oc && smo > 0f0 && return
        bnew - bamax > 1f0 || break
        a = (bnew - bamax) / dead; tnew = 0f0
        rptl(s, "BANEW,BAMAX,ADJFAC= ", bnew, bamax, a)
        for i in 1:n
            pr = t.tpa[i]; w = min(wk2[i] * (1f0 + a), pr); wk2[i] = w
            rptl(s, "ADJUSTING FOR BAMAX I,P,WKI= ", i, pr, w); tnew = tnew + pr - w
            rpt(s, _MORTS_9080, i, nspecies(v) + 1, dlast, pr, w, pr - w, w * t.cuft_vol[i] / fint)
        end
        knt2 += 1; knt2 < 100 && continue
        rptl(s, "AFTER BA ADJUSTMENT RESIDUAL TPA = ", tnew)
        break
    end
    return
end
const _MORTS_9080 = "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  INIT PROB=',F9.3,',  TREES DYING=',F9.3,'  RES PROB=',F9.3,',  VOL LOST=',F9.3)"
_msb_cancelled!(s, a, b) = rpt(s, "(/,2('***************'/),'WARNING: FOR ALTERNATE MORTALITY, TPA IN DBH CLASS OF ',F8.1,' TREES/ACRE IS LESS THAN THE ADDITIONAL MORTALITY TPA'," *
    "/,9X,' OF ',F8.1,' TREES/ACRE.  ALTERNATE MORTALITY CANCELLED.',/2('***************'/),/)", a, b)

# Hamilton's rate for the species EM and TT took from NI: GMULT, REIN (MORCON) and the statements of the added species
dbg_ham(s, ::Teton) = _tt_pp_morcon()
function dbg_ham(s, ::EasternMontana)
    it = con_itype(s.plot); 1 <= it <= 30 || (it = 1); f = Int(s.plot.forest_idx); 1 <= f <= 6 || (f = 1)
    a = _em_pot_lit((f <= 4 ? EM_IPDG_BITT : EM_IPDG_LOLO)[it]); b = _em_pot_lit((f <= 4 ? EM_IPDG2_BITT : EM_IPDG2_LOLO)[it])
    return (0.90f0 / a, 2.50f0 / b), ((1f0 - fpow(a / 20f0 + 1f0, -1.605f0)) / 0.06821f0, (1f0 - fpow(b + 1f0, -1.605f0)) / 0.86610f0)
end
_morts_pm(s, ::EasternMontana) = (EM_PMSC, EM_PMD)
_morts_pm(s, ::Teton) = (TT_PMSC, TT_PMD)
_morts_pm(s, ::Utah) = (UT_PMSC, UT_PMD)
_morts_pm(s, ::Klamath) = (NC_PMSC, NC_PMD)
function dbg_ham_rate(s, v, ham, i::Int, sp::Int, b0::Float32, aved::Float32, rz::Float32, bamax::Float32, ic::Int, fint::Float32)
    t = s.trees; ba = s.plot.basal_area; d = t.dbh[i]; b = variant_bratio(s, sp, d, t.height[i]); reld = d / aved
    d <= 0.5f0 && (d = 0.5f0); w = t.dg_prev[i]; o = morts_oldfnt(s); dgt = w / o
    d <= 1f0 && dgt < 0.05f0 && (dgt = 0.05f0); 1f0 < d <= 5f0 && dgt < 0.05f0 && (dgt = 0.05f0 * (5f0 - d) / 4f0)
    g = w / (b * o); w / o < dgt && (g = dgt / b); (ic == 1 || w == 0f0) && t.diam_growth[i] > 0.5f0 && (g = t.diam_growth[i] / (b * 10f0))
    ip = d <= 5f0 ? 2 : 1; g *= ham[1][ip]
    rip = _morts_grip(2.76253f0 + 0.222310f0 * sqrt(d) - 0.0460508f0 * sqrt(ba) + 11.2007f0 * g - 0.554421f0 / d + b0 + 0.246301f0 * reld + 6.07129f0 * g / d,
                      v isa Teton ? 88.5f0 : 70f0) * ham[2][ip]
    rp = ba * rz; ba > bamax || (rp += (bamax - ba) * rip); rp /= bamax; rp < rip && (rp = rip); rp > 1f0 && (rp = 1f0)
    y = current_cycle_year(s); x = active_mort_mult(s.control, sp, y, d); e = t.iestat[i]
    e > 0 && (y >= e && (e = zero(e)); x *= 1f0 - clamp(Float32(e - y) / fint, 0f0, 1f0))
    wki = t.tpa[i] * (1f0 - fpow(1f0 - rp, fint)) * x
    v isa EasternMontana && sp != 5 && (wki *= sp == 6 ? 0.2f0 : 0.6f0)
    return d, g, reld, wki, rip
end
dbg_bamax(s, x::Float32) = x

# ---- {ie,kt,ci}/morts.f (Hamilton) and {vwc,op,ak}/morts.f ----
_morts_cap(s, i, sp, d, pr, sc, wki) =
    rptl(s, "SIZE CAP RESTRICTION IMPOSED, ", "I,ISPC,D,P,SIZCAP 1-3,WKI = ", i, sp, d, pr, sc[sp, 1], sc[sp, 2], sc[sp, 3], wki)
_morts_head!(s, bamax, sdimax) = dbg(s, "MORTS") && rptl(s, "IN MORTS CYCLE= ", dbg_icyc(s), "  BAMAX= ", bamax, "  SDIMAX= ", sdimax)
const _MORTS_9000 = "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  RELDBH=',F7.4,',  BA=',F7.2,',  INIT PROB=',F9.3/', TREES DYING=',F9.3,'  RES PROB=',F9.3,',  VOL LOST=',F9.3)"
const _MORTS_9000CI = "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  RELDBH=',F7.4,',  BA=',F7.2,',  INIT PROB=',F7.3/',  TREES DYING=',F7.3,'RES PROB=',F7.3,',  VOL LOST=',F9.3)"
_morts_b5!(s, pmsc) = sp -> rpt(s, "('IN MORTS,  ISPC=',I3,11X,'B5=',F8.6)", sp, pmsc[sp])

# vwc/morts.f:260-272, ahead of the rates; the averages are not used in the result
function dbg_morts_vwc_head!(s, fint::Float32, bamax::Float32, sdimax::Float32, g1)
    D = dbg(s, "MORTS"); D || return
    t = s.trees; c = s.control; T = 0f0; a = 0f0; b = 0f0; lo = sdi_min_dbh(c)
    _morts_head!(s, bamax, sdimax)
    if s.variant isa SoutheastAlaska
        pu = _dbg_pmsdiu(s); rptl(s, "IN MORTS CYCLE= ", dbg_icyc(s), " SDIMAX= ", sdimax, " PMSDIU=", pu, " SDIUPR=", sdimax * pu)
    end
    for i in 1:t.n
        d = t.dbh[i]; d < lo && continue
        g = g1[i]; a += t.tpa[i] * (d * d + (2f0 * d * g + g * g)); c.zeide_sdi && (b += t.tpa[i] * fpow(d + g, 1.605f0)); T += t.tpa[i]
    end
    T == 0f0 && (T = 0.0001f0)
    rptl(s, "SD2SQ,SUMDR10,DQ10= ", a, b, c.zeide_sdi ? fpow(b / T, 1f0 / 1.605f0) : sqrt(a / T))
    s.variant isa SoutheastAlaska && return
    w = 0f0; e = 0f0
    for i in 1:t.n; w += t.tpa[i]; e += t.dbh[i] * t.tpa[i]; end
    rptl(s, "IN MORTS DSUM,WPROB,AVED= ", e, w, e / w); dbg_saved(s)[:aved] = e / w
    return
end
dbg_reldbh(s)::Vector{Float32} = get!(() -> zeros(Float32, variant_maxtre(s.variant)), dbg_saved(s), :reldbh)
dbg_xcheck(s, e::Integer, y::Integer, fint::Float32)::Float32 =            # XCHECK stays from the tree that last set it
    e > 0 ? (dbg_saved(s)[:xcheck] = clamp(Float32((y >= e ? 0 : e) - y) / fint, 0f0, 1f0)) : get(dbg_saved(s), :xcheck, 0f0)
# the equation lines of vwc/morts.f:376-405 and op/morts.f; `rip`: the rate of the equations
function dbg_morts_eqn!(s, name::String, im, i, sp, rip, d, cr, x1, x2, bal, ptbal, beta, cls, vals, al)
    t = s.trees
    dbg_reldbh(s)[i] = t.dbh[i] / dbg_saved(s)[:aved]
    im == 6 && rptl(s, "IN MORTS RW DEBUG", " DBH=", d, " PTBAL=", ptbal, " RIP=", 1f0 / (1f0 + fexp(2.901447f0 + 0.578694f0 * d + (-0.001793f0 * ptbal))))
    if d < 3f0 && sp != 17
        h = min(t.height[i], 4.5f0)
        rptl(s, "IN MORTS SMALL EQNS: I,RIP,HBH,          DBHA,PTBAL,ACLASS,AVALUE,ALPHA1,ALPHA2,ALPHA3 =   ", i, rip, h, d + beta[sp] * h, ptbal, Int(cls[sp]), vals[cls[sp]], al...)
    end
    rptl(s, "IN MORTS EQNS " * name * ",I,ISPC,RIP,D,CR,   XSITE1,XSITE2,BAL,CRDJ=", Int(im), i, sp, rip, d, cr, x1, x2, bal, cr <= 0.17f0 ? 1f0 - fexp(-fpow(25f0 * cr, 2f0)) : 1f0)
    return
end
_morts_first!(s, i, wki) = rptl(s, "IN MORTS INITIAL PASS: IXX WKI WK2=", i, wki, wki)
# the lines of the 55-60 loop
dbg_wkit2(s)::Union{Nothing,Base.RefValue{Float32}} = dbg_any(s) ? get!(() -> Ref(0f0), dbg_saved(s), :wkit2) : nothing    # only ak, op and vwc set it to 0
function dbg_morts_last!(s, wk2, g1)
    dbg(s, "MORTS") || return
    t = s.trees; ak = s.variant isa SoutheastAlaska; ba = s.plot.basal_area; mx = nspecies(s.variant) + 1; r = ak ? Float32[] : dbg_reldbh(s); f = Float32(cycle_period_at(s.control, dbg_icyc(s) - 1))
    for i in 1:t.n
        pr = t.tpa[i]; v = wk2[i] * t.cuft_vol[i] / f
        ak ? rpt(s, "('IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  BA=',F7.2,',  INIT PROB=',F9.3/' TREES DYING=',F9.3,'  RES PROB=',F9.3,',  VOL LOST=',F9.3)",
                 i, t.species[i], t.dbh[i], g1[i], ba, pr, wk2[i], pr - wk2[i], v) :
             rpt(s, _MORTS_9000, i, mx, t.dbh[i], g1[i], r[i], ba, pr, wk2[i], pr - wk2[i], v)
    end
    ak ? rptl(s, "IN MORTS,  ISPC=", mx) : rpt(s, "('IN MORTS,  ISPC=',I3,11X)", mx)
    return
end

# ---- canada/on/morts.f ----
const _ON_9080 = "(' IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  INIT PROB=',F7.3,',  TREES DYING=',F7.3,'RES PROB=',F7.3,',  VOL LOST=',F9.3)"
function dbg_on_sums!(s, q0, q1, r0, r1, basp::Vector{Float32}, f::Float32)
    rptl(s, "SDQ0,SD2SQ,SUMDR0,SUMDR10= ", q0, q1, r0, r1)
    b = 0f0; t = s.trees; lo = s.control.dbh_sdi
    for i in _ind1_order(s)
        d = t.dbh[i]; d < lo && continue
        g = (t.diam_growth[i] / on_bratio(Int(t.species[i]), d, t.height[i])) * (f / 10f0)
        b += t.tpa[i] * (d * d + (2f0 * d * g + g * g)) * 0.0054542f0
    end
    rpt(s, "(' SUMBA,BASP= ',F10.5,(/10(F10.5)))", b, basp[1:nspecies(s.variant)]...)
    return
end
function dbg_on_rate!(s, i, sp, d, ri, rn, rip, pr, wki, fint)
    rpt(s, "(' MORTALITY RATE ESTIMATES FOR TREE ',I4,', DBH = ',F6.2/'  RI = ',F7.5,' RN = ',F7.5,' RIP = ',F7.5)", i, d, ri, rn, rip)
    rpt(s, _ON_9080, i, sp, d, pr, wki, pr - wki, wki * s.trees.cuft_vol[i] / fint)
    return
end
function dbg_on_msb!(s, ti, ts, tp, tm, pu, t85, tn, more, d10, tq)
    rptl(s, " TEMINT,TEMSLP,TEMP,TMMSB= ", ti, ts, tp, tm); rptl(s, " TMMSB,PMSDIU,T85MSB= ", tm, pu, t85)
    rptl(s, " TN,T85MSB,ACRtoHA,TMORE= ", tn, t85, ON_ACRtoHA, more)
    rptl(s, " ALTERNATE MORTALITY LOGIC, D10,TN,", "TEMQMD,TEMINT,TEMSLP,TMMSB,T85MSB,PMSDIU,TMORE= ")
    rptl(s, d10, tn, tq, ti, ts, tm, t85, pu, max(more, 0f0))
    return
end
function dbg_on_cap!(s, wk2, n::Int, fint::Float32)
    t = s.trees; sc = s.control.sp_size_cap
    for i in 1:n
        sp = Int(t.species[i]); d = t.dbh[i]; g = (t.diam_growth[i] / on_bratio(sp, d, t.height[i])) * (fint / 10f0)
        d + g >= sc[sp, 1] && trunc(Int, sc[sp, 3]) != 1 &&
            rptl(s, " SIZE CAP RESTRICTION IMPOSED, ", "I,IS,D,P,SIZCAP 1-3,WK2 = ", i, sp, d, t.tpa[i], sc[sp, 1], sc[sp, 2], sc[sp, 3], wk2[i])
    end
    return
end
function dbg_on_ba!(s, wk2, n::Int, fint::Float32)
    t = s.trees; tn = 0f0; b = 0f0; bd = 0f0; q = 0f0
    for i in 1:n
        x = t.tpa[i] - wk2[i]; d = t.dbh[i]; g = (t.diam_growth[i] / on_bratio(Int(t.species[i]), d, t.height[i])) * (fint / 10f0)
        e = fpow(d + g, 2f0); tn += x; b += (0.0054542f0 * e) * x; bd += (0.0054542f0 * e) * wk2[i]; q += e * x
        rptl(s, " I,P,D,G,TNEW,BANEW,QMDNEW,BADEAD= ", i, x, d, g, tn, b, q, bd)
    end
    return
end
"TBAM1 is never set in canada/on/morts.f; live prints 0."
function dbg_on_adj!(s, wk2, n::Int, fint::Float32, banew::Float32, a::Float32, last::Bool)
    t = s.trees; tn = 0f0; rptl(s, " BANEW,TBAM1,ADJFAC= ", banew, 0f0, a)
    for i in 1:n
        p = t.tpa[i]; w = wk2[i]; tn += p - w
        rptl(s, " ADJUSTING FOR BAMAX I,P,WKI= ", i, p, w)
        rpt(s, _ON_9080, i, nspecies(s.variant) + 1, t.dbh[n], p, w, p - w, w * t.cuft_vol[i] / fint)
    end
    last && rptl(s, " AFTER BA ADJUSTMENT RESIDUAL TPA = ", tn)
    return
end

# ---- canada/bc/morts.f ----
const _BC_MORTS_9000 = "(' IN MORTS, I=',I4,',  ISPC=',I3,',  DBH=',F7.2,',  DBH INCREMENT=',F7.4,',  RELDBH=',F7.4,',  BA=',F7.2,',  INIT PROB=',F9.3/', TREES DYING=',F9.3,'  RES PROB=',F9.3,',  VOL LOST=',F9.3)"
function dbg_bc_head!(s, bamax::Float32, sdimax::Float32)
    dbg_sdical!(s, 0)
    dbg(s, "MORTS") && rptl(s, " IN MORTS CYCLE= ", dbg_icyc(s), "  BAMAX= ", bamax, "  SDIMAX= ", sdimax)
    return dbg_rows(s, "MORTS", s.trees.n)
end
function dbg_bc_tree!(s, rows, i, sp, d, g, reld, ba, pr, wki, cap, fint)
    sc = s.control.sp_size_cap; dbg_row!(s, rows, i)
    cap && rptl(s, " SIZE CAP RESTRICTION IMPOSED, ", "I,ISPC,D,P,SIZCAP 1-3,WKI = ", i, sp, d, pr, sc[sp, 1], sc[sp, 2], sc[sp, 3], max(wki, pr * sc[sp, 2] * fint / 10f0))
    rpt(s, _BC_MORTS_9000, i, sp, d, g, reld, ba, pr, wki, pr - wki, wki * s.trees.cuft_vol[i] / fint)
    return
end
function dbg_bc_rows!(s, rows, b5)
    out = _mrep(s).out = rows.base; ct = s.control.sp_count_tab; t = s.trees
    k = 0
    for (j, i) in enumerate(_ind1_order(s))
        sp = Int(t.species[i]); a = Int(ct[sp, 1]); b = Int(ct[sp, 2])
        sp == k || (k != 0 && _bc_b5!(s, k, b5[k]); k = sp)
        rptl(s, "MORTS: 40 loop"); rptl(s, "MORTS: I3,I1,I2", j, a, b)
        t.tpa[i] > 0f0 && rptl(s, "MORTS: I,P,D,BARK", j, a, b, bc_bratio(sp))
        write(out, take!(rows.rows[i]))
    end
    k != 0 && _bc_b5!(s, k, b5[k])
    return
end
_bc_b5!(s, sp, b) = (rptl(s, "MORTS: ISPC", sp); rptl(s, "MORTS: B5", b); rpt(s, "('IN MORTS,  ISPC=',I3,11X,'B5=',F8.6)", sp, b))
