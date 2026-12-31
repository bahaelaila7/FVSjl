# =============================================================================
# debug_trace_svs.jl — DEBUG trace of the Stand Visualization System (base/sv*.f, vbase/svout.f, svstart.f).
#
# FVS calls these routines in every run; without the SVS keyword (JSVOUT = 0) they write their first lines and return (`_tr_sv*_off`).
# With it the text is written where svs.jl does the work.
# =============================================================================

_tr_jsv(s)::Int = s.svs isa SVSState ? 90 : 0                        # svkey.f: JSVOUT, the unit of the index file
# ISVINV, NIMAGE and ILYEAR of /SVDATA/ and /SVDEAD/, which only the pictures set: a stand without them has those of the stand before
_tr_svold(s) = s.svs isa SVSState ? s.svs::SVSState : get(_mrep(s).e, :svs_left, nothing)
_tr_svleft(s)::NTuple{3,Int} = (x = _tr_svold(s); x === nothing ? (0, 0, 0) : (x.isvinv, x.nimage, x.ilyear))

# svrmov.f:91; ISWTCH 1 fire, 2 mortality, 3 beetles, 4 cut
_tr_svrmov_head(s, iswtch) = dbg(s, "SVRMOV") && rptl(s, "IN SVRMOV: JSVOUT=", _tr_jsv(s), " ISWTCH=", iswtch)
# svout.f:86-119
function _tr_svout_head(s, iyear, ifm, amsg; icyc = dbg_icyc(s))
    dbg(s, "SVOUT", icyc) || return
    sv = _tr_svold(s); n = sv === nothing ? 0 : sv.nsvobj                 # the objects, too, are those of the stand before
    rpt(s, "(/' IN SVOUT: IYEAR=',I5,' AMSG=',A,' JSVOUT=',I3,' NSVOBJ=',I6,' JSVPIC=',I4,' NIMAGE=',I5,' IFMCLFG=',I5)", iyear, amsg, _tr_jsv(s), n,
        _TR_JSVPIC, pop!(_mrep(s).e, :svs_closed, false) ? 0 : _tr_svleft(s)[2], ifm)
    rpt(s, "(' ','ENTERING SVOUT, ICYC=',I2,', IYEAR=',I4,', ILYEAR=',I4,':', / ,' ',T5,'NDEAD=',I4,', NSVOBJ=',I6,//," * _TR_SNAGHEAD, icyc, iyear,
        _tr_svleft(s)[3], sv === nothing ? 0 : sv.ndead, n)
    sv === nothing || _tr_snaglist(s, sv)
    rpt(s, "(' ','SNAG SVS OBJECTS CURRENTLY DEFINED:')")
    sv === nothing && return
    for k in 1:n; sv.iobjtp[k] == 2 && rpt(s, "(' ',T5,'ISVOBJ=',I6,', IOBJTP=',I1,', IS2F=',I6)", k, 2, sv.is2f[k]); end
    return
end
const _TR_JSVPIC = 91                                                    # svkey.f: the unit of the pictures
const _TR_SNAGHEAD = "' ',T5,'SNAG LIST:',//,' ',T5,'  I   IDTREE  SPP ODIA OLEN IYRCOD STATUS ','FALLDIR OPROB STDNG',/," *
                     "' ',T5,'---- -------- --- ---- ---- ------ ------ ','------- ----- -----' )"
function _tr_snaglist(s, sv)
    for i in 1:sv.ndead
        rpt(s, "(' ',T5,I4,1X,I8,1X,I3,1X,F4.1,1X,F4.0,1X,I6,1X,I6,1X,F7.0,1X,F5.0,1X,F5.0)", i, sv.oidtre[i], sv.isnsp[i], sv.odia[i], sv.olen[i],
            sv.iyrcod[i], sv.istatus[i], sv.falldir[i], sv.sprobs[i, 1], sv.sprobs[i, 2])
    end
end
# svout.f:183-193
function _tr_svout_files(s, sv)
    stem = String(sv.stem); b = basename(stem); ky = length(stem); kf = ky - length(b) + 1
    rptl(s, "KYFRST=", kf, " KYLAST=", ky, " KWDFIL=", b)
    rptl(s, "FILE OPEN=", string(stem, "/", b, "_", lpad(string(sv.nimage), sv.nimage < 1000 ? 3 : 6, '0'), ".svs"))
end
# svout.f:772-821
function _tr_svout_end(s, sv, iyear, icyc)
    rpt(s, "(' ',T5,'AFTER COMPRESS, NDEAD=',I4)", sv.ndead)
    rpt(s, "(' ','Leaving SVOUT, ICYC=',I2,', IYEAR=',I4,', ILYEAR=',I4,':', / ,' ',T5,'NDEAD=',I4,', NSVOBJ=',I6,//," * _TR_SNAGHEAD, icyc, iyear, sv.ilyear,
        sv.ndead, sv.nsvobj)
    _tr_snaglist(s, sv)
    st = 0f0; ex = 0f0; nf = 0f0
    for i in 1:sv.ndead
        (sv.istatus[i] > 0 && sv.iyrcod[i] <= iyear) || continue
        sv.falldir[i] == -1f0 && (st += 1f0); ex += sv.sprobs[i, 3]
    end
    if s.fire !== nothing
        sn = s.fire.snags
        for i in eachindex(sn.sp); nf = nf + sn.den_hard[i] + sn.den_soft[i]; end
    end
    rpt(s, "(' ','IN SVOUT, ICYC=',I2,', IYEAR=',I4,':', / ,' ',T5,'NDEAD=',I4,', NSTNDNG=',F5.0,', NFFESNGS=',F5.0,', EXPSNGS=',F5.0)", icyc, iyear, sv.ndead, st, nf, ex)
    rptl(s, "SVOUTNDEAD=", sv.ndead, "DEADOBJECTS=", count(k -> sv.iobjtp[k] == 2, 1:sv.nsvobj))
end
# svcdbh.f: called only for the trace. IST = 1: REMOV is taken off PROB.
function _tr_svcdbh(s, sv, prob, remov, ist::Int)
    t = s.trees; np = max(sv.isvinv, t.n == 0 ? 0 : maximum(Int(t.plot_id[i]) for i in 1:t.n))
    wpp = zeros(Float32, np); ppp = zeros(Float32, np); cnt = zeros(Int, np); cd = zeros(Float32, np); cob = zeros(Float32, np); ic = 0
    for ii in 1:t.n
        i = Int(t.plot_id[ii]); r = ist == 1 ? remov[ii] : 0f0
        wpp[i] = r + wpp[i]; ppp[i] = prob[ii] - r + ppp[i]; cd[i] = cd[i] + t.dbh[ii] * t.dbh[ii] * (prob[ii] - r)
    end
    for k in 1:sv.nsvobj
        ii = sv.is2f[k]; (ii > 0 && sv.iobjtp[k] == 1) || continue
        i = Int(t.plot_id[ii]); cob[i] = cob[i] + t.dbh[ii] * t.dbh[ii]; cnt[i] += 1; ic += 1
    end
    tob = tcd = tdi = tpp = 0f0
    for i in 1:sv.isvinv
        cob[i] = cnt[i] == 0 ? 0f0 : cob[i] / Float32(cnt[i]); tob = cob[i] + tob
        cd[i] = ppp[i] == 0f0 ? 0f0 : cd[i] / ppp[i]; tcd = cd[i] + tcd
        df = cd[i] - cob[i]; tdi = tdi + df
        rptl(s, "PLOT=", i, "WPP=", wpp[i], "PPP=", ppp[i], "IPLCNT=", cnt[i], "D=", ppp[i] - Float32(cnt[i]), "CDBH=", cd[i], "CDBHOB=", cob[i], "D=", df)
        tpp = ppp[i] + tpp
    end
    rptl(s, "TPPP=", tpp, "ICNT=", ic, " D=", tpp - Float32(ic), "TCDBH=", tcd, "TCDBHO=", tob, "TDIF=", tdi)
end
# svstart.f:82-92 and :140; CWD is FMCBA's in a run with the fire model
function _tr_svstart(s, cwd)
    dbg(s, "SVSTART", 0) || return
    rpt(s, "(' ','IN SVSTART, ICYC=',I2,':', / ,' ',T5,'CWD ARRAY (UNPILED ONLY):')", 0)
    for ih in 1:2, id in 1:4
        rpt(s, "(T5,11(F7.3,1X),'IH=',I1,', ID=',I1)", (cwd === nothing ? 0f0 : cwd[k, ih, id] for k in 1:11)..., ih, id)
    end
end

# svestb.f:67-69
function _tr_svestb_head(s, i1::Integer, icyc::Integer)
    dbg(s, "SVESTB", icyc) || return
    ir2 = icyc == 0 ? variant_maxtre(s.variant) + 1 - Int(s.trees.ndead) : variant_maxtre(s.variant) + 1
    rpt(s, "(/' IN SVESTB:  JSVOUT=',I3,' I1=',I6,' ICYC=',I3,' IREC2=',I5,' ISVINV=',I5)", _tr_jsv(s), i1, icyc, ir2, _tr_svleft(s)[1])
end
# svestb.f:278-286: PROB is divided by ACRtoHA in English units too
function _tr_svestb_need(s, ntoadd, nobts)
    t = s.trees; x = 0f0
    for i in 1:t.n
        x = Float32(ntoadd[i]) + x
        rptl(s, "I=", i, "PROB(I)=", t.tpa[i] / _SV_ACRtoHA, "NTOADD(I)=", ntoadd[i], "NOBTS(I)=", nobts[i], "TOTAL=", ntoadd[i] + nobts[i])
    end
    rptl(s, "NEED ADDING=", x)
end
# svestb.f:376-461
function _tr_svestb_end(s, sv, ntoadd)
    t = s.trees; n = t.n; ha = sv.imetric != 0
    rptl(s, "NSVOBJ=", sv.nsvobj); sv.nsvobj > 0 || return
    x = 0f0
    for i in 1:n; ntoadd[i] > 0 && rptl(s, "TREE =", i, ",", ntoadd[i]); x = Float32(ntoadd[i]) + x; end
    rptl(s, "LEFT NOT ADDED=", x)
    np = max(sv.isvinv, maximum(Int(t.plot_id[i]) for i in 1:n)); ppp = zeros(Float32, np); cnt = zeros(Int, np); it = zeros(Int, n); ic = 0
    for i in 1:n; k = Int(t.plot_id[i]); ppp[k] = (ha ? t.tpa[i] / _SV_ACRtoHA : t.tpa[i]) + ppp[k]; end
    for k in 1:sv.nsvobj
        ii = sv.is2f[k]; (ii > 0 && sv.iobjtp[k] == 1) || continue
        cnt[Int(t.plot_id[ii])] += 1; ic += 1; it[ii] += 1
    end
    for j in 1:n
        d = t.tpa[j] - Float32(it[j]); b = d > 1f0 || d < -1f0 ? (d > 2f0 || d < -2f0 ? " ++" : " **") : "   "
        t.tpa[j] == 0f0 && (b = "   ")
        rptl(s, "  J=", j, "PROB(", j, ")=", ha ? t.tpa[j] / _SV_ACRtoHA : t.tpa[j], " OBJECTL=", it[j], " DIFF=", d, b)
    end
    td = 0f0; tp = 0f0
    for i in 1:sv.isvinv
        d = ppp[i] - Float32(cnt[i]); td = td + d
        rptl(s, "PPP(", i, ")=", ppp[i], "IPLCNT(", i, ")=", cnt[i], "DIFF=", d)
    end
    for i in 1:sv.isvinv; tp = ppp[i] + tp; end
    rptl(s, "TPPP=", tp, "ICNT=", ic, "TDIFF=", td)
end
# svrmov.f:304-326 and :553-592
function _tr_svrmov_need(s, nobts, ntoadd, ntormv)
    t = s.trees; x = 0f0
    for i in 1:t.n; x = Float32(ntoadd[i]) + x; ntoadd[i] > 0 && rptl(s, "NTOADD(", i, ")=", ntoadd[i]); end
    rptl(s, "TOTAL NEEDED=", x)
    for i in 1:t.n
        b = ntormv[i] < -1 ? (ntormv[i] < -2 ? " ++" : " **") : "   "
        rptl(s, "I=", i, " NOBTS(I)=", nobts[i], " NTOADD(I)=", ntoadd[i], " NTORMV(I)=", ntormv[i], " DBH(I)=", t.dbh[i], b)
    end
end
function _tr_svrmov_end(s, sv, prob, remove, iswtch, ix, ntormv)
    t = s.trees; n = t.n; it = zeros(Int, n)
    rptl(s, "TOTAL REMOVED=", ix, " TOTAL LEFT=", sum(ntormv; init = 0), " NEG NUM=TOO FEW OBJECTS, POS=TOO MANY OBJS")
    for k in 1:sv.nsvobj; i = sv.is2f[k]; sv.iobjtp[k] == 1 && 0 < i <= n && (it[i] += 1); end
    for j in 1:n
        r = iswtch == 2 ? remove[j] : 0f0; d = (prob[j] - r) - Float32(it[j]); a = abs(d); b = a > 1f0 ? (a > 2f0 ? " ++" : " **") : "   "
        rpt(s, "(' J=',I5,' PROB=',F8.4,' DBH=',F7.2,' REMOVE=',F8.4,' OBJECTL=',I3,' DIFF=',F8.3,A)", j, prob[j], t.dbh[j], r, it[j], d, b)
    end
    _tr_svcdbh(s, sv, prob, remove, iswtch == 2 ? 1 : 0)
end
# svsalv.f
const _TR_SVSALV_LIST = "' ',T5,'  I  SPP SNGDIA OLEN IYRCOD STATUS FALLDIR',/,' ',T5,'---- --- ------ ---- ------ ------ -------' )"
function _tr_svsalv_list(s, sv)
    for i in 1:(sv isa SVSState ? sv.ndead : 0)
        rpt(s, "(' ',T5,I4,1X,I3,1X,F6.2,1X,F4.0,1X,I6,1X,I6,1X,F7.0)", i, sv.isnsp[i], sv.sngdia[i], sv.olen[i], sv.iyrcod[i], sv.istatus[i], sv.falldir[i])
    end
end
function _tr_svsalv_head(s, isalvs, isalvc, mind, maxd, maxa, oks, prop, proplv)
    dbg(s, "SVSALV") || return
    sv = s.svs
    rpt(s, "(' ','IN SVSALV, ICYC=',I5,':', / ,' ',T5,'ISALVS=',I2,', ISALVC=',I2,', MINDBH=',F6.2,', MAXDBH=',F6.2,', MAXAGE=',F6.2,', OKSOFT=',I1," *
           "', PROP=',F4.2,', PROPLV=',F4.2,', NDEAD=',I4,', NSVOBJ=',I5, // ,' ',T5,'SNAG LIST BEFORE SALVAGE:', // ," * _TR_SVSALV_LIST,
        dbg_icyc(s), isalvs, isalvc, mind, maxd, maxa, oks, prop, proplv, sv isa SVSState ? sv.ndead : 0, sv isa SVSState ? sv.nsvobj : 0)
    _tr_svsalv_list(s, sv)
end
function _tr_svsalv_end(s, sv, b4, b4obj, el, fell, cull)
    rpt(s, "(/,' ',T5,'LEAVING SVSALV. NDEAD=',I4,', NSVOBJ=',I5, // ,' ',T5,'SNAG LIST AFTER SALVAGE:', // ," * _TR_SVSALV_LIST, sv.ndead, sv.nsvobj)
    _tr_svsalv_list(s, sv)
    rpt(s, "(/,' ',T5,16X,' Total      Total    Eligible ', / ,' ',T5,16X,'base FVS   SVS snag  standing ', / ,' ',T5,16X,'snag recs  objects   snag recs', / ," *
           "' ',T5,16X,'---------  --------  ---------', / ,' ',T5,'Before salvage:',3X,I4,6X,I5,6X,I4, / ,' ',T5,'After salvage: ',3X,I4,6X,I5,6X,I4, / ," *
           "' ',T5,'Snag fell pct: ',23X,F5.1, / ,' ',T5,'Snag cull pct: ',23X,F5.1, / )", b4, b4obj, el, sv.ndead,
        count(k -> sv.iobjtp[k] == 2, 1:sv.nsvobj), trunc(Int, Float32(el) - fell), (fell / Float32(el)) * 100f0, (cull / fell) * 100f0)
end

# ── SVSNAD, SVSNAGE, SVCWD ─────────────────────────────────────────────────────────────────────────────────────────────
_tr_svobj2(sv) = count(k -> sv.iobjtp[k] == 2, 1:sv.nsvobj)
# svsnad.f:116-140
function _tr_svsnad_head(s, sv, iyear, iswtch, icyc, nsngs)
    rpt(s, "(/ ' ','ENTERING SVSNAD, ICYC=',I2,', IYEAR=',I4,', ISWTCH=',I1,':', / ,' ',T5,'NDEAD=',I4,', SVS TOTAL OBJECTS=',I6,', SVS SNAG OBJECTS=',I5,':',/)",
        icyc, iyear, iswtch, sv.ndead, sv.nsvobj, _tr_svobj2(sv))
    nsngs == 0 && return
    for k in 1:sv.nsvobj; sv.iobjtp[k] == 2 && rptl(s, "   IS2F(", k, ")=", sv.is2f[k]); end
    rpt(s, "(/, '    SNAG RECORDS TO ADD (NSNGS)=',I4)", nsngs)
end
# svsnad.f:708-720, and :742-753 after the compression
function _tr_svsnad_mid(s, sv, out::Bool)
    n = _tr_svobj2(sv)
    out ? rptl(s, "SVSNADOUTNDEAD=", sv.ndead, "DEADOBJECTS=", n) :
        rpt(s, "(/ ' ',T5,'AFTER SNAG ADDITIONS:', / ,' ',T5,'   NDEAD=',I4,', SVS TOTAL OBJECTS=',I6,', SVS SNAG OBJECTS=',I5,':',/)", sv.ndead, sv.nsvobj, n)
    for k in 1:sv.nsvobj; sv.iobjtp[k] == 2 && rptl(s, out ? "IS2F(" : "   IS2F(", k, ")=", sv.is2f[k]); end
end
# svsnad.f:798-817
function _tr_svsnad_end(s, sv, iyear, icyc, nsngs)
    rpt(s, "(' ','LEAVING SVSNAD, ICYC=',I2,', IYEAR=',I4,':', / ,' ',T5,'NSNGS(add)=',I4,', NDEAD=',I4,', NSVOBJ=',I5,//,' ',T5,'SNAG LIST AFTER ADDING CUT/MORTALITY:',//," *
           "' ',T5,'  I   IDTREE  SPP ODIA OLEN IYRCOD STATUS ','FALLDIR OPROB STDNG',/,' ',T5,'---- -------- --- ---- ---- ------ ------ ','------- ----- -----' )",
        icyc, iyear, nsngs, sv.ndead, sv.nsvobj)
    _tr_snaglist(s, sv)
end
# svsnage.f:415-442. The heading comes once a year (SAVE ITSTYR); FALRATE keeps its last value when no fall pass ran (-fno-automatic).
function _tr_svsnage(s, sv, iyear, i, icyc, falrate, ran)
    e = _mrep(s).e
    ran ? (e[:tr_falrate] = falrate) : (falrate = get(e, :tr_falrate, 0f0)::Float32)
    if get(e, :tr_itstyr, -999)::Int != iyear
        rpt(s, "(' ','IN SVSNAGE, ICYC=',I2,', IYEAR=',I4,':', / ,' ',T5,'NDEAD=',I4,', NSVOBJ=',I5,//,' ',T5,'SNAG LIST AND FALL PROBABILITIES:',//," *
               "' ',T5,'IDEAD SPP ODIA OLEN IYRCOD ST ODEN CDEN -EXP- ','PBFALL FRATE FALLDIR',/,' ',T5,'----- --- ---- ---- ------ -- ---- ---- ----- ','----- ------ -------')",
            icyc, iyear, sv.ndead, sv.nsvobj)
        e[:tr_itstyr] = Int(iyear)
    end
    rpt(s, "(' ',T5,I5,1X,I3,1X,F4.1,1X,F4.0,1X,I6,1X,I2,1X,F4.0,1X,F4.0,1X,F5.3,1X,F5.3,1X,F6.4,1X,F7.1)", i, sv.isnsp[i], sv.odia[i], sv.olen[i], sv.iyrcod[i],
        sv.istatus[i], sv.sprobs[i, 1], sv.sprobs[i, 2], sv.sprobs[i, 3], sv.pbfall[i], falrate, sv.falldir[i])
end
# svcwd.f:731-758
function _tr_svcwd_end(s, sv, pcsize, tc, nold, nsvchg)
    nnew = zeros(Int, 4)
    for isz in 1:4, k in 1:_SV_MXSVOB
        sv.iobjtp[k] == 4 || continue
        c = sv.is2f[k]
        sv.cwdpil[c] == 0f0 && sv.cwddia[c] <= _SVCWD_BP[isz + 1] && sv.cwddia[c] > _SVCWD_BP[isz] && (nnew[isz] += 1)
    end
    rpt(s, "(/,' ',T5,'TCWD3 ARRAY, UNPILED ONLY:',/,' ',T5,' 1-3in   3-6in   6-12in  12+in ',/,' ',T5,'------- ------- ------- -------',/," *
           "' ',T5,F7.3,1X,3(F7.2,1X),'AVERAGE PIECESIZE',/,' ',T5,4(F7.1,1X),'EXPECTED PIECECOUNT',/,' ',T5,4(I7,1X),'EXISING SVS CWD OBJECTS',/," *
           "' ',T5,4(I7,1X),'SVS OBJECT CHANGE',/,' ',T5,4(I7,1X),'NEW SVS CWD COUNT',/)",
        pcsize[1, :]..., (tc[1, i] / pcsize[1, i] for i in 1:4)..., nold..., nsvchg[1, :]..., nnew...)
end

# ── the calls of a run without SVS ─────────────────────────────────────────────────────────────────────────────────────
# grincr.f:287, once a cycle
function _tr_svout_grincr(s, cyc::Int)
    e = _mrep(s).e
    (cyc >= 1 && get(e, :tr_svgr, 0)::Int != cyc) || return
    e[:tr_svgr] = cyc
    _tr_svout_head(s, Int(current_cycle_year(s)), 1, "Beginning of cycle"; icyc = cyc + 1)
end
# svmort.f with JSVOUT = 0: SVRMOV is called when there is mortality that no fire has booked
function _tr_svmort_off(s, icaller, cummort)
    e = _mrep(s).e; n = s.trees.n; cnt = get(e, :tr_imortcnt, 0)::Int; sm = 0f0
    sav = get!(() -> Float32[], e, :tr_svmsave)::Vector{Float32}; length(sav) < n && append!(sav, zeros(Float32, n - length(sav)))
    for i in 1:n
        sm = sm + (cnt == 0 ? cummort[i] : max(cummort[i] - sav[i], 0f0)); sav[i] = cummort[i]
    end
    e[:tr_imortcnt] = icaller == 0 ? 0 : cnt + 1
    sm > 0f0 && _tr_svrmov_head(s, icaller == 0 ? 2 : icaller == 1 ? 1 : 3)
end
# fmeff.f:574-600
function _tr_fire_off(s, iyr::Int, flame, iftyp::Int)
    fs = s.fire; e = _mrep(s).e
    _tr_svmort_off(s, 1, fs.firkil)
    _tr_fmsvout_head(s, iyr, get(e, :tr_flameht, 0f0)::Float32, iftyp, _svs_tcwd!(zeros(Float32, 6), fs.cwd))
    e[:tr_flameht] = flame
end
# fmsvout.f:70-77: FLAMEHT is still that of the fire before
function _tr_fmsvout_head(s, iyear, flameht, iftyp, tcwd2)
    dbg(s, "FMSVOUT") || return
    rpt(s, "(' IN FMSVOUT,NFMSVPX=',I2,' IYEAR,FLAMEHT,IFTYP=',I5,F10.2,I5)", Int(s.control.svs_nfmsvpx), iyear, flameht, iftyp)
    _tr_fmsvout_loads(s, "Pre", tcwd2)
end
_tr_fmsvout_loads(s, a, tcwd2) =
    rpt(s, "(1X,A,'-Snag-Removal Fuel Loads:  Litter   Duff  ','  0-3    3-6    6-12     >12  '/5X,'Before Fire:',12X,6(F6.2,2X)/5X,'After Fire:',12X,6(F6.2,2X))",
        a, s.control.fm_tcwd..., tcwd2...)
# fmsvsync.f: within FMMAIN's replay
function _tr_fmsvsync(s)
    rpt(s, "(' IN FMSVSYNC, JSVOUT=',I4)", _tr_jsv(s)); sv = s.svs; sv isa SVSState || return
    ns = nspecies(s.variant); a = zeros(Float32, 19, ns); b = zeros(Int, 19, ns); ft = 0f0; nt = 0; sn = s.fire === nothing ? nothing : s.fire.snags
    for i in (sn === nothing ? (1:0) : eachindex(sn.sp))
        d = min(trunc(Int, sn.dbh[i] / 2f0 + 1f0), 19); p = Int(sn.sp[i])
        a[d, p] = a[d, p] + sn.den_soft[i] + sn.den_hard[i]; d >= 2 && (ft = ft + sn.den_soft[i] + sn.den_hard[i])
    end
    for k in 1:sv.nsvobj
        sv.iobjtp[k] == 2 || continue
        j = sv.is2f[k]; sv.falldir[j] == -1f0 || continue
        d = min(trunc(Int, sv.odia[j] / 2f0 + 1f0), 19); b[d, sv.isnsp[j]] += 1; d >= 2 && (nt += 1)
    end
    for p in 1:ns, d in 2:19
        a[d, p] + Float32(b[d, p]) > 0f0 || continue
        rpt(s, "(' Species=',A,' DBHClass=',I3,' CURFM=',F8.3,' CURSVSN=',I4)", string(Char(p), "\0\0\0"), d, a[d, p], b[d, p])   # A with an INTEGER: its four bytes
    end
    rpt(s, "(' TOTAL DIFF=',F10.3)", Float32(nt) - ft)
end
