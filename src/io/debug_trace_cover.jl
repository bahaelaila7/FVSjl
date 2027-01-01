# =============================================================================
# debug_trace_cover.jl — DEBUG trace of COVER: covr/ (CVCNOP, CVCW, CVSUM, CVCLAS, CVSCON, CVBCAL) and vcovr/ (CVBROW, CVSHAP, CVCBMS).
# =============================================================================
_tr_cv_notrees(s) = rpt(s, "('ITRN =', I5,' : NOTREES : RETURN TO **CVCNOP**')", 0)

# cvcw.f:57-87; `cw(i)` = CRWDTH(I)
function _tr_cvcw(s, cw)
    dbg(s, "CVCW") || return
    t = s.trees; a = 0f0
    rpt(s, "(/'**CALLING CVCW, CYCLE = ',I2 / '        I      ISPI','         D         H        CL     BAREA     TRECW    CRAREA')", dbg_icyc(s))
    t.n > 0 || return _tr_cv_notrees(s)
    for i in 1:t.n
        w = cw(i); a += w * w * t.tpa[i]
        rpt(s, "(2I10,2F10.1,I10,2F10.1)", i, t.species[i], t.dbh[i], t.height[i], t.crown_pct[i], w, a)
    end
    return
end

# cvscon.f:483-671
function _tr_cvscon(s, sc, iov::Int, iun::Int, iphys::Int, inf::Int, idist::Int, itun::Int)
    dbg(s, "CVSCON") || return
    sl = s.plot.slope; el = s.plot.elevation; sx = sl * fcos(s.plot.aspect); sy = sl * fsin(s.plot.aspect); P = _CVS_POTHER
    pscal = P[1,1] + P[2,1] * sl + P[3,1] * el + P[4,1] * el * el + P[5,1] * sx + P[6,1] * sy
    rpt(s, "(/'**CALLING CVSCON, CYCLE =', I3)", dbg_icyc(s))
    rpt(s, "(/'SLOPE=',F10.2,'  ELEV=',F10.2,'  SXCOS=',F10.2,'  SXSIN=',F10.2 / 'IOV=',I5,'  IUN=',I5,'  IPHYS=',I5,'  INF=',I5,'  IDIST=',I5/" *
           "' POTHER(I,1)=',6F10.6 / 'PHABOV(IOV,1)=',F10.6,'  PHABUN(IUN,1)=',F10.6,'  PPHYS(IPHYS,1)=',F10.6,'  PFLOC(INF,1)=',F10.6 /" *
           "' PDIST(IDIST,1)=',F10.6,'  PSCAL(1)=',F10.6)",
        sl, el, sx, sy, iov, iun, iphys, inf, idist, P[1:6, 1]..., _CVS_PHABOV[iov, 1], _CVS_PHABUN[iun, 1], _CVS_PPHYS[iphys, 1],
        _CVS_PFLOC[inf, 1], _CVS_PDIST[idist, 1], pscal)
    rpt(s, "(/'SLOPE=',F10.5,'  SLOPEC=',F10.5,'  ELEV=',F10.5,'  ITUN=',I5,'  IDIST=',I5 /'THABU1(ITUN)=',F10.5,'  TDIST(IDIST)=',F10.5," *
           "'  THABU2(ITUN)=',F10.5 / 'TCON(1)=',F10.5,'  TCON(2)=',F10.5)",
        sl, sl - 0.266f0, el, itun, idist, _CVS_THABU1[itun], _CVS_TDIST[idist], _CVS_THABU2[itun], sc.tcon[1], sc.tcon[2])
    rpt(s, "(/'(HCON(I),I=1,31)'/ 10F10.5/10F10.5/11F10.5)", sc.hcon...)
    rpt(s, "(/ '(CCON(I),I=1,31)' /  10F10.5/10F10.5/11F10.5)", sc.ccon...)
    return
end

# cvbrow.f:539-548. PCTEST and VTEST keep the values of the last post-thin call.
function _tr_cvbrow_head(s, cv, lthin::Bool, tests)
    dbg(s, "CVBROW") || return
    ic = dbg_icyc(s); ip1 = lthin ? ic : ic + 1; pt, vt = lthin ? tests : (0f0, 0f0)     # only the post-thin call sets them
    iov, iun, itun, _ = _cvb_habitat(cv.ihtype)
    rpt(s, "(/'**CALLING CVBROW, ICYC =',I2 /'SAGE=',F5.1,'  IP1=',I2,'  ITHN=',I2,'  IY(IP1)=',I4,'  PCTEST=',F5.2,'  VTEST=',F5.2)",
        ic, cv.sage, ip1, lthin ? 2 : 1, _tr_iy(s, ip1), pt, vt)
    rpt(s, "('IHTYPE=',I5,'  IOV=',I5,'  IUN=',I5,'  ITUN=',I5,'  IPHYS=',I5,'  INF=',I5,'  IDIST=',I5)",
        cv.ihtype, iov, iun, itun, cv.iphys, _cvb_inf(variant_code(s.variant), Int(s.plot.forest_idx)), cv.idist)
    return
end
# cvbrow.f:573-577 and :815-835
function _tr_cvbrow(s, cv, cyc, sage::Float32, ba::Float32, relden::Float32, sbmass::Float32, twigs::Float32)
    dbg(s, "CVBROW") || return
    tc = cv.shrub_const.tcon
    rpt(s, "(/'TCON(1)=',F15.10,'  SAGE=',F5.1,'  BA=',F10.4,'  PGT0=',F15.10/'TCON(2)=', F15.10,'  TDTSD(IDIST)=',F15.10,'  TCOV=',F15.10)",
        tc[1], sage, ba, cyc.pgt0, tc[2], _CVB_TDTSD[cv.idist], cyc.tcov)
    if cv.ihtype in (520, 530, 570)
        rpt(s, "(/'SAGE=',F5.1,'   RELDEN=',F5.2,'  IGFHAB=',I5,'  ICEHAB=',I5/'SBMASS(IP1,ITHN)=',F10.5,'  TWIGS(IP1,ITHN)=',F10.5)",
            sage, relden, cv.ihtype == 520 ? 1 : 0, cv.ihtype == 530 ? 1 : 0, sbmass, twigs)
    end
    rpt(s, "(/'BEFORE CALIBRATION'/'       J       ISPI     SNAME   SH(I)    ','   CV(I)     PB(I)    CABHT(I)   PBCV(I)'/)")
    _tr_cvbrow_tab(s, cyc)
    return
end
function _tr_cvbrow_tab(s, cyc)
    for j in 1:31
        k = cyc.htindx[j]
        rpt(s, "(2I10,6X,A4,6F10.5)", j, k, _CV_SNAME[k], cyc.sh[k], cyc.cv[k], cyc.pb[k], cyc.cabht[k], cyc.pbcv[k])
    end
end
# cvbrow.f:869-893. CLOW, CMED and CTALL are set later, by CVSUM.
function _tr_cvbrow_end(s, cyc, lcalib::Bool)
    dbg(s, "CVBROW") || return
    if lcalib
        rpt(s, "(/'AFTER CALIBRATION'/'       J       ISPI     SNAME   SH(I)    ','   CV(I)     PB(I)    CABHT(I)   PBCV(I)'/)")
        _tr_cvbrow_tab(s, cyc)
    end
    rpt(s, "(/'LAURSEN P(COV>0) :     PGT0(IP1,ITHN) = ',F10.6/'LAURSEN TOTAL SHRUB COVER :      TCOV = ',F10.6" *
           "/'SUM OF CV(I)*PB(I) : LOW = ',F10.6,'  MED = ',F10.6,'  TALL = ',F10.6/'SUM OF CV(I)*PB(I) : TOTLCV(IP1,ITHN) = ',F10.6)",
        cyc.pgt0, cyc.tcov, 0f0, 0f0, 0f0, cyc.totlcv)
    return
end

# CVSHAP and CVCBMS (vcovr) and CVSUM's table (cvsum.f:317, :494), which FVSjl computes in one loop. `shape(i)` = ISPI, ISHAPE;
# `bms(i)` = CL, AGE, RD, DDS, TRFBMS.
function _tr_cvshap(s, spof, cw, tpa::Float32)
    dbg(s, "CVSHAP") || return
    t = s.trees
    rpt(s, "(/'**CALLING CVSHAP, CYCLE = ',I2,/,'   I  ISPI  DBH        HT        CR        CL       RAD','       TPA                          SCORE(J)              ','            ISHAPE')", dbg_icyc(s))
    t.n > 0 || return _tr_cv_notrees(s)
    for i in 1:t.n
        k = spof(i); cr = Float32(t.crown_pct[i]) / 100f0; h = t.height[i]; d = t.dbh[i]; cl = cr * h; rad = cw(i) * 0.5f0
        sc = ntuple(j -> _CV_CONST[k,j] + _CV_BCR[k,j]*cr + _CV_BHT[k,j]*h + _CV_BCL[k,j]*cl + _CV_BRAD[k,j]*rad + _CV_BDBH[k,j]*d + _CV_BTPA[k,j]*tpa, 5)
        rpt(s, "(I7,I3,F6.2,5F10.2,5F12.4,I5)", i, k, d, h, cr, cl, rad, tpa, sc..., _cover_cvshap(k, d, h, cr, rad, tpa))
    end
    return
end
function _tr_cvcbms(s, spof, covopt::Int, rmsd::Float32, tpa::Float32, fint::Float32, ageyr::Int)
    dbg(s, "CVCBMS") || return
    t = s.trees
    rpt(s, "(/'**IN CVCBMS - CYCLE = ',I2/'        I      ISPI','         D         H        CL       AGE       TPA','        RD       DDS    TRFBMS')", dbg_icyc(s))
    t.n > 0 || return _tr_cv_notrees(s)
    tpa > 0f0 || return                                  # all trees have died in this cycle
    for i in 1:t.n
        k = spof(i); d = t.dbh[i]; h = t.height[i]; cl = Float32(Int(t.crown_pct[i])) * h / 100f0; rd = d / rmsd; dg = _ev_dg(s, i)
        dds = max((2f0 * d * dg + dg * dg) / fint, 0.0001f0); age = Float32(Int(t.plot_id[i]) + ageyr)
        b = covopt == 2 ? _cover_cvcbms2(k, d, h, cl, rd, dds, tpa) : _cover_cvcbms1(k, d, h, cl, rd, age, tpa)
        rpt(s, "(2I10,8F10.2)", i, k, d, h, cl, age, tpa, rd, dds, b)
    end
    return
end
function _tr_cvsum_head(s, lcnop::Bool)
    dbg(s, "CVSUM") || return
    rpt(s, "(/'**CALLING CVSUM, CYCLE = ',I2)", dbg_icyc(s))
    s.trees.n > 0 || return _tr_cv_notrees(s)
    lcnop && rpt(s, "('     I  J     FRUST    ','TREVOL   CVOLUM    PAREA    TREAR    CAREA    BASE   UPLIM','  LOWLIM      H1      H2      Y1      Y1  TRFBMS')")
    return
end
_tr_cvsum_row(s, i::Int, trf::Float32) =
    (j1, v...) -> rpt(s, "(I6,I3,F7.2,5F10.2,8F8.2)", i, j1, v..., trf)

# cvclas.f: the lines of a stage
_tr_cvclas(s, st::Int, sage, relden, avh, tallsh, totlcv) =
    (s === nothing || rpt(s, "(/ 'ISTAGE(IP1,ITHN)= ',I2 /'SAGE= ',F10.2,'  RELDEN= ',F10.2,'  AVH= ',F10.4,'  TALLSH= ',F10.4,'  TOTLCV(IP1,ITHN)= ',F10.4)",
        st, sage, relden, avh, tallsh, totlcv); st)
_tr_cvclas7(s, st::Int, diam::Float32) = (s === nothing || rpt(s, "(/ 'ISTAGE(IP1,ITHN)= ',I2,'  DIAM= ',F10.3)", st, diam); st)
_tr_cvclas_struct(s, k::Int, diam::Float32, v...) =
    (s === nothing || rpt(s, "('STRUCT=',I5,'  DIAM=',F10.1,'  SD2XHT=',F10.1,'  TXHT=',F10.1/19X,F10.1,9X,F10.1/19X,F10.1,9X,F10.1)", k, diam, v...); diam)
