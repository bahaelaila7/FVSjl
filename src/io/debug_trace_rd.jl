# =============================================================================
# debug_trace_rd.jl — DEBUG trace of the root disease model (rd/*.f).
#
# The routines of src/engine/root_disease.jl get the model state, not the stand: `rd.tr` holds the stand (set where the model is
# set up, `rd_tr!`) and `_rdt(rd, "NAME")` is DBCHK for them. `_rdp` writes with a format, `_rdl` list-directed.
# =============================================================================
@inline _rdt(rd, sub::String)::Bool = rd.tr !== nothing && dbg(rd.tr::StandState, sub)
_rdp(rd, f::String, list...) = rpt(rd.tr::StandState, f, list...)
_rdl(rd, list...) = rptl(rd.tr::StandState, list...)
rd_tr!(rd, s) = (rd === nothing || (rd.tr = s); nothing)

# A stand without an RDIN block in a variant that links the model: FVS calls the routines and they write their first and last lines.
_tr_rd_none(s)::Bool = dbg_any(s) && s.root_disease === nothing && rd_extension_linked(s.variant)
function _tr_rd_mn1(s, inum::Int, enter::Bool)
    inum == 2 && !enter && print(_mrep(s).out, pop!(_mrep(s).e, :tr_rdsetp, "")::String)
    dbg(s, "RDMN1") && (enter ? rptl(s, "ENTER RDMN1:  INUM=", inum) : rptl(s, "EXIT RDMN1"))
    return
end

# RDSETP at set-up: with RRTREIN it is RDMN1(1)'s, after RDTOUT, else RDMN1(2)'s (rdmn1.f:95-125) — then its text is kept until there.
function _tr_rd_setp(f, rd, s)
    dbg_any(s) || return f()
    m = _mrep(s); out = m.out; m.e[:rdtout] = position(out); rd.rrtinv && return f()
    sec = m.sec; m.out = IOBuffer(); m.sec = nothing
    try
        r = f(); m.e[:tr_rdsetp] = String(take!(m.out)); return r
    finally
        m.out = out; m.sec = sec
    end
end

# rdsetp.f:385, :443, :465
_tr_rdsetp(rd, s, i::Int, w::String) =
    _rdp(rd, "(' IN RDSETP: " * w * " SCALE: I ISP PROB PROBI PROBIU FPROB ', I4, I4, 4(2X,F10.2))", i, s.trees.species[i], s.trees.tpa[i],
         rd.probi[i], rd.probiu[i], rd.fprob[i])

# rdslp.f:73-79: the first five words of each table; a table of two is followed by the next variables of /RDCOM/
function _tr_rdslp(rd, x::Float32, xx, yy, n::Int, v::Float32)
    _rdp(rd, "(A15, I5)", " IN RDSLP:  N= ", n)
    _rdp(rd, "(A15, 5F10.3, ';  -> ', F10.3)", " IN RDSLP: XX= ", xx..., x)
    _rdp(rd, "(A15, 5F10.3, ';  -> ', F10.3)", " IN RDSLP: YY= ", yy..., v)
    return
end
function _rd_slpt(rd, x::Float32, xx, yy, n::Int)::Float32
    v = rd_slp(x, xx, yy, n)
    _rdt(rd, "RDSLP") && _tr_rdslp(rd, x, xx, yy, n, v)
    return v
end
# RDGROW's calls (rdgrow.f:77-78): XHT, YHT, XDBH, YDBH(2) are followed by XMINKL, YRRI, XHT and YHT in /RDCOM/
function _tr_rdgrow(rd, d, isp)
    _rdt(rd, "RDSLP") || return
    k = rd.xminkl; y = rd.yrri
    xh = (RD_XHT..., k[1], k[2], k[3]); yh = (RD_YHT..., y[1], y[2], y[3])
    xd = (RD_XDBH..., RD_XHT..., k[1]); yd = (RD_YDBH..., RD_YHT..., y[1])
    for i in eachindex(isp)
        idi = _tr_rdidi(rd, Int(isp[i])); (idi <= 0 || rd.parea[idi] <= 0f0) && continue
        for j in 1:Int(rd.istep), ip in 1:2
            d.probi[i, j, ip] <= 1f-3 && continue
            pr = max(d.propi[i, j, ip], 0f0)
            _rd_slpt(rd, pr, xh, yh, 2); _rd_slpt(rd, pr, xd, yd, 2)
        end
    end
    return
end
_tr_rdidi(rd, ksp::Int)::Int = Int(rd.maxrr) >= 3 ? Int(rd.maxrr) : ksp == 0 ? 0 : Int(rd.idityp[Int(rd.irtspc[ksp])])

# rdpr.f:188-202, species-major over the type's hosts
function _tr_rdpr(rd, s, idi::Int)
    d = rd.driver
    for i in _rd_host_order(rd, s, idi)
        _rdp(rd, "('IN RDPR :  I PAREA PROBIU PROBIT',I4,3F9.2)", i, rd.parea[idi], d.probiu[i], d.probit[i])
    end
    return
end

# rdtdel.f:54-58
function _tr_rdtdel(s, rd)
    rptl(s, "ENTER RDTDEL")
    lt = rd !== nothing && rd.rrtinv
    rptl(s, "IN RDTDEL: LGO, LTEE, LSTART=", lt || (rd !== nothing && rd_active(rd)), lt, dbg_icyc(s) == 0)
    return
end

# rdrdel.f:57-73, :142-155
function _tr_rdrdel1(rd, s, d)
    _rdl(rd, "ENTER RDRDEL:  ICYC=", dbg_icyc(s), " ITRN=", s.trees.n)
    for i in 1:s.trees.n; _rdp(rd, "(' IN RDRDEL :   I,PROBI,PROBIU,FPROB',I4,3F8.2)", i, d.probi[i, 1, 1], d.probiu[i], d.fprob[i]); end
    return
end
function _tr_rdrdel2(rd, s)
    d = rd.driver
    _rdp(rd, "(' IN RDRDEL AFT: I PROBI,PROBIU,FPROB',I4,3F8.2)", (x for i in 1:s.trees.n for x in (Int32(i), d.probi[i, 1, 1], d.probiu[i], d.fprob[i]))...)
    return
end
function _tr_rdrdel3(rd, s, extra...)
    t = s.trees; pr = isempty(extra) ? t.tpa : extra[1]
    for i in 1:t.n; _rdp(rd, "(' IN RDRDEL, I,PROB ,WK2 ',I4,2F8.2)", i, pr[i], t.mort_pa[i]); end
    _rdl(rd, "EXIT RDRDEL")
    return
end

# rdtim.f:36-48, only for RDSPRD's trace: RRGEN(IDI,1) is not used again. Its third element is never set to 0: with MAXRR >= 3 it grows.
_tr_rrgen(rd) = get!(() -> copy(rd.rrgen1), _mrep(rd.tr).e, :tr_rrgen)::Vector{Float32}
function _tr_rdtim(rd, s)
    g = _tr_rrgen(rd); g[1] = 0f0; g[2] = 0f0; t = s.trees; m = Int(rd.maxrr)
    for i in 1:t.n
        idi = m < 3 ? Int(rd.idityp[Int(rd.irtspc[t.species[i]])]) : m
        idi <= 0 || (g[idi] = g[idi] + t.tpa[i])
    end
    return
end

"""
    _tr_rdmort(rd, s, d, istep, fint)

rdmort.f: its text, with RDSLP's and RDSTP's inside the species-major walk. `rd_mort_kernel!` ages the records in record order and books
the stumps afterwards, so the walk is made here on a copy of the driver, before it.
"""
function _tr_rdmort(rd, s, d0, istep::Int, fint::Float32)
    any(n -> _rdt(rd, n), ("RDMORT", "RDSLP", "RDSTP")) || return
    d = deepcopy(d0); t = s.trees; n = t.n; tr = _rdt(rd, "RDMORT")
    any(>(0f0), d.areanu) && rd_sum!(d.probit, d.probi, istep)           # RDINF's last step (rdinf.f:142); FVSjl has no use for it
    if tr
        _rdl(rd, "ENTER RDMORT: ICYC=", dbg_icyc(s), " ISTEP=", istep)
        _rdl(rd, "             I,PROBI(I,1,1),PROBIU(I),PROBIT(I),FPROB(I)")
        for i in 1:n; _rdp(rd, "(' IN RDMORT: BEF',I4,4F8.2)", i, d.probi[i, 1, 1], d.probiu[i], d.probit[i], d.fprob[i]); end
    end
    minrr = Int(rd.minrr); maxrr = Int(rd.maxrr); irhab = Int(rd.irhab)
    tarea = 0f0
    for idi in minrr:maxrr; tarea += rd.parea[idi]; end
    if tarea > 0f0
        n == 0 && return
        for i in 1:n; d.rdkill[i] = 0f0; end
        ord = species_major_order(s)
        for ksp in 1:nspecies(s.variant)
            base = Int(rd.irtspc[ksp]); idi = _tr_rdidi(rd, ksp); idi <= 0 && continue
            hab = rd.habfac[base, idi, irhab]
            if tr
                _rdl(rd, "IN RDMORT: KSP, IRTSPC, IDI, IRHAB, HABFAC: ", ksp, base, idi, irhab, hab)
                _rdl(rd, "IN RDMORT: SPPROP, SPYTK: ", rd.spprop[idi], rd.spytk[idi])
            end
            hab = hab * ((rd.spprop[idi] * rd.spytk[idi]) + (1f0 - rd.spprop[idi]))
            xmk = rd.xminkl[idi]; pk = rd.pkills[base, idi]
            for i in ord
                Int(t.species[i]) == ksp || continue
                for it in 1:istep, ip in 1:2
                    d.probi[i, it, ip] <= 0f0 && continue
                    tr && _rdl(rd, "IN RDMORT: I, DBH, XXINF, YYINF, NNINF: ", i, t.dbh[i], rd.xxinf, rd.yyinf, rd.nninf)
                    ytk = _rd_slpt(rd, t.dbh[i], rd.xxinf, rd.yyinf, Int(rd.nninf))
                    tr && _rdl(rd, "IN RDMORT: IDI, YTKILL, XMINKL HABSP RRPSWT: ", idi, ytk, xmk, hab, RD_RRPSWT[base])
                    ytk > xmk && (ytk = (ytk - xmk) * hab * RD_RRPSWT[base] + xmk)
                    tr && _rdl(rd, "IN RDMORT: IDI, YTKILL, PROPI, PKILLS: ", idi, ytk, d.propi[i, it, ip], pk)
                    cur = 0f0
                    if pk > 0f0
                        cur = d.propi[i, it, ip] * ytk / pk
                        tr && _rdl(rd, "IN RDMORT: CURAGE: ", cur)
                        d.propi[i, it, ip] = (cur + fint) * pk / ytk
                        tr && _rdl(rd, "IN RDMORT: I, DBH, CURAGE, PROPI: ", i, t.dbh[i], cur, d.propi[i, it, ip])
                        d.propi[i, it, ip] < pk && continue
                    end
                    d.rdkill[i] += d.probi[i, it, ip]
                    tr && _rdp(rd, "(' IN RDMORT:  I, IT, CURAGE, DBH, PROB, PROBI ',I4,I4,4F10.3)", i, it, cur, t.dbh[i], t.tpa[i], d.probi[i, it, ip])
                    d.probi[i, it, ip] = 0f0
                end
                d.rdkill[i] > 0f0 && rd_stp!(rd, d, ksp, t.dbh[i], d.rootl[i], d.rdkill[i])
            end
        end
    end
    tr || return
    rd_sum!(d.probit, d.probi, istep)
    _rdl(rd, "             I,DBH(I),PROBIU(I),PROBIT(I),FPROB(I)")
    for i in 1:n; _rdp(rd, "(' IN RDMORT: AFT',I4,4F8.2)", i, t.dbh[i], d.probiu[i], d.probit[i], d.fprob[i]); end
    _rdl(rd, "EXIT RDMORT:")
    return
end

# Run `f` without the model's trace: its text was written by a replay.
function _rd_mute(f, rd)
    tr = rd.tr; rd.tr = nothing
    try
        return f()
    finally
        rd.tr = tr
    end
end

# The parts of RDTREG that jl runs apart (RDCNTL before the mortality is booked, RDEND with it, RDRDEL and RDGROW before UPDATE) are one
# call in FVS, after FMMAIN (gradd.f:131): they share a step of the cycle, between RDTREG's own first and last line.
_tr_rd_hold(f, s) = tr_sec(f, s, :rdtreg)
_tr_rdtreg(s, enter::Bool) = dbg(s, "RDTREG") ? tr_sec(() -> rptl(s, enter ? "ENTER RDTREG" : "EXIT RDTREG"), s, :rdtreg) : nothing

# RDSETP's RDINOC(.TRUE.) (rdsetp.f:480): on the stumps of the inventory, which jl puts into the driver after RDSETP
function _tr_rdinoc(rd, n::Int, licall::Bool)
    s = rd.tr; rd.tr = nothing
    r = try deepcopy(rd) finally rd.tr = s end
    r2 = deepcopy(r); empty!(r2.stread_pend)
    d = rd_build_driver!(r2, n)
    _rd_apply_stread!(r, d)
    r.tr = s
    rd_inoc_decay!(r, d, s.plot.cycle_length; licall = licall)
    return
end

# rdspup.f:177-191
function _tr_rdspup(rd, d, i, isl, iisp, tp, diam, rtd, idi, is, adjbor, denout, outtot, denuin, uintot)
    st = rd.spst
    _rdl(rd, "SAREA PAREA FPROB PROBIU", rd.sarea, rd.parea[idi], d.fprob[i], d.probiu[i])
    _rdl(rd, "BOTRT ADJBOR SPINF", rd.botrt, adjbor, rd.spinf[idi])
    _rdl(rd, "I ISL IISP TP DIAM RTD")
    _rdl(rd, i, isl, iisp, tp, diam, rtd)
    _rdl(rd, "IDI IS ISL", idi, is, isl)
    _rdl(rd, "DENOUT OUTTOT DENUIN UINTOT", denout, outtot, denuin, uintot)
    for (w, k) in (("DBHOUT", 2), ("DBHUIN", 5), ("RTOUT", 3), ("RTUIN", 6), ("STOUT", 1), ("STUIN", 4)); _rdl(rd, w, st[k, idi, is, isl, 1]); end
    return
end

# rddam.f for every tree record, called by DAMPRO before NOTRE (initre.f:298), so PROB is still the count read; the variant's own table of
# hosts holds even without an RDIN block
function _tr_rddam_begin(s)
    (rd_extension_linked(s.variant) && dbg(s, "RDDAM")) || return nothing
    rd = s.root_disease
    if rd === nothing
        rd = RootDiseaseState(); rd.irtspc = copy(rd_irtspc_for(s.variant))
    else
        r0 = rd.tr; rd.tr = nothing; rd = try deepcopy(rd) finally s.root_disease.tr = r0 end
    end
    rd_dam!(rd, s)
    return rd
end
function _tr_rddam(s, rd, i::Int, ii::Int)
    t = s.trees
    live = i <= t.n; ic = ntuple(j -> Int(t.damage[j, i]), 6)
    rpt(s, "(' ** IN RDDAM: II=', I4,' IMC=',I1,' IDTREE=',I4,' ICODES=',6(I3),' PROB=',F8.3,' HT=',F6.2,' DBH=',F5.2,' ISP=',I2,' PLOT=',I3,' THT=',I8)",
        ii, t.mort_code[i], t.tree_id[i], ic..., t.tpa[i], t.height[i], t.dbh[i], t.species[i], t.plot_id[i], t.trunc[i])
    irr = _tr_rdidi(rd, Int(t.species[i]))
    rptl(s, "              IRRSP=", irr, " IDAMC=", RD_IDAMC)
    irr == 0 && return
    rd.lonect[irr] == 2 && !any(k -> t.plot_id[i] == rd.irdplt[irr, k], 1:50) && return
    f = Int(rd.iprfl[i]); id = t.tree_id[i]
    if !live
        f == 4 && rpt(s, "(' RECORD NUMBER: ',I7,' IS AN INFECTED STUMP')", id)
        return
    end
    j = findfirst(j -> _tr_rddam_hit(ic, j, irr, t.dbh[i]), (1, 3, 5)); jj = j === nothing ? 7 : 2j - 1
    if f == 5 && j !== nothing
        rpt(s, "(' RECORD NUMBER: ',I7,' IS UNINFECTED A, J=',I1)", id, jj)
    elseif 1 <= f <= 3
        rpt(s, "(' RECORD #: ',I7,' IS INFECTED WITH SEVERITY ',I5)", id, ic[jj+1])
    elseif f == 5
        rpt(s, "(' RECORD NUMBER: ',I7,' IS UNINFECTED B, J=',I1)", id, jj)
    end
    return
end
function _tr_rddam_hit(ic, j::Int, irr::Int, dbh::Float32)::Bool
    c = ic[j]; v = ic[j+1]
    (c == RD_IDAMC[irr] || c == RD_IDAMC[5] || c == RD_IFIADAM[irr] || c == RD_IFIADAM[5]) || return false
    return (v == 1 && dbh <= 5f0) || (v <= 1 && dbh > 5f0) || v == 2 || v == 3
end

# rdprin.f, called by NOTRE for every record (RRTREIN only), with RDSTP's text of the infected stumps; `before(i)` runs ahead of
# record i. False: nothing to trace, and `before` has not been called.
function _tr_rdprin(before, s)
    rd = s.root_disease
    (rd !== nothing && rd.rrtinv && rd_extension_linked(s.variant)) || return false
    tr = dbg(s, "RDPRIN"); (tr || dbg(s, "RDSTP")) || return false
    r0 = rd.tr; rd.tr = nothing
    r = try deepcopy(rd) finally rd.tr = r0 end
    rd_dam!(r, s); f = copy(r.iprfl)
    t = s.trees; n = t.n; mx = variant_maxtre(s.variant)
    d = rd_build_driver!(r, n); empty!(r.stread_pend)
    rd_prin!(r, s); r.tr = s
    for i in Iterators.flatten((1:n, n+Int(t.ndead):-1:n+1))
        before(i); live = i <= n; ii = live ? i : mx + 1 - (i - n)
        (ii > RD_IRRTRE && f[i] != 4) && continue
        if f[i] == 4
            base = Int(r.irtspc[Int(t.species[i])]); db = t.dbh[i]
            rtd = db < 3.5f0 ? 0.01f0 : 1f0 * RD_RSLOP[base] * RD_PROOT * db / 12f0
            pb = ((live ? t.tpa[i] : dead_prob(s, i, n)) / s.plot.gross_space / dead_fintr(s)) * r.sarea
            rd_stp!(r, d, t.species[i], db, rtd, pb)
        end
        tr && rpt(s, "(' IN RDPRIN: ICYC,IRRTR,PROBI,PROBIU,FPROB',2(I4),3F8.2)", dbg_icyc(s), ii, live ? r.probi[i] : 0f0, live ? r.probiu[i] : 0f0,
                  live ? r.fprob[i] : 0f0)
    end
    return true
end
