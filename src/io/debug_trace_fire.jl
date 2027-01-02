# =============================================================================
# debug_trace_fire.jl — DEBUG trace of the fire model (fire/base, fire/vbase, fire/<v>, canada/fire).
#
# FMMAIN and everything it calls is traced on a replay (`tr_fmmain!`, debug_trace_ext.jl); the functions of engine/fire write inline
# under `dbgr`. Routines that run outside FMMAIN (FMSDIT, FMCROW, FMSCUT, FMSALV, FMKILL, FMEVMON) are traced in the real pass.
# =============================================================================

# ── the annual loop: FMSNAG, FMSFALL, FMR6SDCY, FMR6FALL, FMR6HTLS, FMCWD, FMCADD ───────────────────────────────────────
# fmcwd.f:154-191 ENTRY CWD1, ahead of the split; `tvoli` = FMSVL2's
function _tr_cwd1(s, i::Int, dih::Float32, dis::Float32)
    (dbg_any(s) && _tr_on(s)) || return
    sn = s.fire.snags; vol() = dih + dis > 0f0 && _tr_fmsvol(s, Int(sn.sp[i]), sn.dbh[i], sn.height[i]; own = false)
    dbgr(s, "FMCWD") || (vol(); return)
    trf(s, "(' ENTERING ',A,' CYCLE = ',I2)", "FM-CWD1", dbg_icyc(s)); trl(s, "ISNG=", i, " DIH=", dih, " DISIN=", dis)
    dih + dis <= 0f0 && return
    vol()
    sn.height[i] > 0f0 && trl(s, "I(CWD1)=", i, " HTD=", sn.height[i], " TVOLI=", _fm_tvoli_floor(s, Int(sn.sp[i]), sn.dbh[i], sn.height[i]))
    return
end
# fmcwd.f:209-215 ENTRY CWD2
function _tr_cwd2(s, i::Int)
    (dbg_any(s) && _tr_on(s)) || return
    sn = s.fire.snags
    if dbgr(s, "FMCWD")
        trf(s, "(' ENTERING ',A,' CYCLE = ',I2)", "FM-CWD2", dbg_icyc(s)); trl(s, "ISNG=", i, " DIH=", sn.den_hard[i], " DISIN=", sn.den_soft[i])
    end
    sn.den_hard[i] + sn.den_soft[i] > 0f0 && _tr_fmsvol(s, Int(sn.sp[i]), sn.dbh[i], sn.height[i]; own = false)
    return
end
# fmr6sdcy.f:94, :660
function _tr_r6sdcy(s, code::Symbol, ksp::Int, dbh::Float32)
    dbgr(s, "FMR6SDCY") || return
    it = _r6_itype(s); var = variant_code(s.variant)
    trf(s, "(' FMR6SDCY CYCLE=',I2,' KSP=',I5,' DBH=',F6.2,' VARACD=',A2,' ITYPE=',I5)", dbg_icyc(s), ksp, dbh, var, it)
    x, y, sml = r6_sdcy(code, ksp, dbh, it)
    temp, mois, spg = code === :EC ? (_R6SD_ECHMC[_r6_clamp(it, 155)], _R6SD_ECWMD[_r6_clamp(it, 155)], _R6SD_ECSPEC[ksp]) :
                      code === :BM ? (_R6SD_BMHMC[_r6_clamp(it, 92)], _R6SD_BMWMD[_r6_clamp(it, 92)], _R6SD_BMSPEC[ksp]) :
                      code === :SO ? (_R6SD_SOHMC[_r6_clamp(it, 92)], _R6SD_SOWMD[_r6_clamp(it, 92)], _R6SD_SOSPEC[ksp]) :
                      code === :PN ? (_R6SD_PNWMC[_r6_clamp(it, 75)], _R6SD_PNWMD[_r6_clamp(it, 75)], _R6SD_WSSPEC[ksp]) :
                      code === :AK ? (3, 1, _R6SD_AKSPEC[ksp]) :
                                     (_R6SD_WCWMC[_r6_clamp(it, 139)], _R6SD_WCWMD[_r6_clamp(it, 139)], _R6SD_WSSPEC[ksp])
    trf(s, "(' FMR6SDCY X=',I5,' Y=',I5,' SPG=',I3,' TEMP=',I2,' MOIS=',I2,' SML=',I2,' DBHCM=',F6.2)", x, y, spg, temp, mois, sml, dbh * 2.54f0)
    return
end
# fmr6fall.f:95, :811, :854
function _tr_r6fall(s, code::Symbol, ksp::Int, dbh::Float32)
    dbgr(s, "FMR6FALL") || return
    it = _r6_itype(s); kod = Int(s.plot.user_forest_code)
    trf(s, "(' FMR6FALL CYCLE=',I2,' KSP=',I5,' VARACD=',A2,' ITYPE=',I5)", dbg_icyc(s), ksp, variant_code(s.variant), it)
    j = _r6_washington(kod) ? 2 : 1
    trf(s, "(' FMR6FALL KODFOR=',I5,' J=',I2)", _tr_kodfor(s), j)
    _, jadj, sml = r6_sdcy(code, ksp, dbh, it)
    spg, mois, otsh, otrt =
        code === :EC ? (k = _r6_clamp(it, 155); (_R6FL_ECSPEC[ksp, j], _R6FL_ECWMD[k], _R6FL_ECOTSH[k], _R6FL_ECOTRT[k])) :
        code === :BM ? (k = _r6_clamp(it, 92); (_R6FL_BMSPEC[ksp], _R6FL_BMWMD[k], _R6FL_BMOTSH[k], _R6FL_BMOTRT[k])) :
        code === :SO ? (k = _r6_clamp(it, 92); (_R6FL_SOSPEC[ksp], _R6FL_SOWMD[k], _R6FL_SOOTSH[k], _R6FL_SOOTRT[k])) :
        code === :PN ? (k = _r6_clamp(it, 75); (_R6FL_WSSPEC[ksp, j], _R6FL_PNWMD[k], _R6FL_PNOTSH[k], _R6FL_PNOTRT[k])) :
        code === :AK ? (_R6FL_AKSPEC[ksp], 1, 1, 1) :
                       (k = _r6_clamp(it, 139); (_R6FL_WSSPEC[ksp, j], _R6FL_WCWMD[k], _R6FL_WCOTSH[k], _R6FL_WCOTRT[k]))
    trf(s, "(' FMR6FALL X=',F6.2,' SPG=',I3,' MOIS=',I2,' SML=',I2,' JADJ=',I2,' OTSH=',I2,' OTRT=',I2)",
        _R6FL_SNFL[spg, mois, otsh, otrt, jadj, sml], spg, mois, sml, jadj, otsh, otrt)
    return
end
# FMSFALL of the Region-6 variants: so/fmsfall.f:98-213, {pn,...}/fmsfall.f:147-151; the other copies have no trace.
function _tr_fmsfall(s, iyr::Int, ksp::Int, dbh::Float32, denttl::Float32, fallx::Float32)
    code = r6_ffe_code(s.variant); code === :none && return
    dbg_any(s) && _tr_on(s) || return
    kod = Int(s.plot.user_forest_code); so = code === :SO; d = dbg(s, "FMSFALL")
    so && d && trf(s, "(' ','IN FMSFALL, IYR=',I4,', BURNYR=',I4,', KODFOR=',I4)", iyr, _svs_burnyr(s), _tr_kodfor(s))
    (denttl <= 0f0 || (so && _so_california_fall(kod))) && return
    _tr_r6sdcy(s, code, ksp, dbh); _tr_r6fall(s, code, ksp, dbh)
    d || return
    it = _r6_itype(s); yrsoft, jadj, sml = r6_sdcy(code, ksp, dbh, it); base = r6_fall_base(code, ksp, dbh, it, kod)
    if so
        trf(s, "(' FMSFALL: KSP=',I2,', DBHS=',F6.2,', JSML=',I3,', JADJ=',I3,', JYRSOFT=',I4)", ksp, dbh, sml, jadj, yrsoft)
        trf(s, "(' FMSFALL: BASE=',F6.3,', FALLX=',F6.2)", base, fallx)
    else
        trf(s, "(' FMSFALL KSP=',I5,' DBHS=',F6.2,' JSML=',I3,' JADJ=',I3,' JYRSOFT=',I5)", ksp, dbh, sml, jadj, yrsoft)
        trf(s, "(' FMSNAG BASE=',F6.3,' FALLX=',F6.2)", base, fallx)
    end
    return
end
# FMSNGDK → FMR6SDCY (fmsngdk.f)
function _tr_fmsngdk(s, ksp::Int, dbh::Float32)
    code = r6_ffe_code(s.variant)
    (code === :none || (code === :SO && !_so_oregon_dk(Int(s.plot.user_forest_code)))) && return
    _tr_r6sdcy(s, code, ksp, dbh)
    return
end
# fmr6htls.f:63, :129
function _tr_r6htls(s, code::Symbol, ksp::Int, x::Float32, y::Float32)
    dbgr(s, "FMR6HTLS") || return
    trf(s, "(' FMR6HTLS CYCLE=',I2,' KSP=',I5,' VARACD=',A2)", dbg_icyc(s), ksp, variant_code(s.variant))
    spg = code === :EC ? _R6HL_ECSPEC[ksp] : code === :BM ? _R6HL_BMSPEC[ksp] : code === :SO ? _R6HL_SOSPEC[ksp] : _R6HL_WSSPEC[ksp]
    trf(s, "(' FMR6HTLS X=',F6.2,' Y=',F6.2,' SPG=',I3)", x, y, spg)
    return
end
# fmcadd.f:140-178: the crown debris pools before and after they move a year forward
function _tr_fmcadd_pools(s, before::Bool)
    dbgr(s, "FMCADD") || return
    trl(s, before ? "BEFORE POOLS ARE MOVED FORWARD" : "AFTER POOLS ARE MOVED FORWARD")
    c, c2 = s.fire.cwd2b, s.fire.cwd2b2
    for dkcl in 1:4, sz in 0:5, iyr in 1:size(c, 3) - 1
        v = before && iyr == 1 ? 0f0 : c[dkcl, sz + 1, iyr]                 # year 1 has just fallen: CWD2B − DOWN
        trf(s, "(' FMCADD: DKCL,SIZE,IYR=',3I3,' CWD2B=',F12.2,' CWD2B2=',F12.2)", dkcl, sz, iyr, v, c2[dkcl, sz + 1, iyr])
    end
    return
end

# ── snags: FMSNAG's head, FMSSEE, FMSCRO, FMSADD ────────────────────────────────────────────────────────────────────────
const _TR_ZERO6 = (0f0, 0f0, 0f0, 0f0, 0f0, 0f0)
_tr_iy(s, k::Int) = cycle_year_at(s.control, k - 1)                  # IY(k)
# Run `f` with the trace of the replay functions on, written to the report itself: for routines traced in the real pass.
function tr_real(f, s)
    dbg_any(s) || return f()
    m = _mrep(s); haskey(m.e, :trace) && return f()
    m.e[:trace] = m.out
    try
        return f()
    finally
        delete!(m.e, :trace)
    end
end
# fmssee.f:45 (it writes under the DEBUG of the caller: `dbgr(s, caller)` is the caller's test)
_tr_fmssee(s, it::Int, jsp::Int, d::Float32, h::Float32, snum::Float32, ityp::Int) =
    trf(s, "(' IN FMSSEE, IT=',I4,' JSP=',I3,' D=',F7.3,' H=',F7.3,' SNUM=',F7.3,' ITYP=',I3)", it, jsp, d, h, snum, ityp)
# fmscro.f:99-153; `cw` = CROWNW(I,0:5), `oc` = OLDCRW(I,0:5) as FMSCRO finds it
function _tr_fmscro(s, i::Int, sp::Int, dbh::Float32, cw, oc, dsnags::Float32, deadyr::Int, icall::Int; x::Float32 = 1f0)
    (dbg_any(s) && _tr_on(s)) || return
    dsnags <= 0f0 && return
    iy1 = _tr_iy(s, 1); ynexty = deadyr < iy1 ? iy1 - deadyr : 1
    ynexty > 60 && return
    yrscyc = Float32(_tr_iy(s, dbg_icyc(s) + 1) - deadyr)
    _tr_fmsngdk(s, sp, dbh)
    dbg(s, "FMSCRO") || return
    fs = s.fire
    dcx = _snag_decayx(s, sp)
    tsoft = _snag_dktime(s, sp, dbh, dcx)
    trf(s, "(' FMSCRO CYCLE=',I2,' TSOFT=',F10.1,' KODFOR=',I5,' VARACD=',A2)", dbg_icyc(s), tsoft, s.variant isa BritishColumbia ? 0 : _tr_kodfor(s), variant_code(s.variant))   # canada/bc/forkod.f: KODFOR = 0
    for sz in 0:5
        rlife = min(fm_tfall(s, sp, sz), tsoft); il = unsafe_trunc(Int, rlife)
        (Float32(il) < rlife || il <= 0) && (il += 1); rlife = Float32(il)
        o = oc[sz + 1]; annual = cw[sz + 1]
        if icall != 4
            o < 0.0000625f0 && (o = 0f0)
            sz > 0 && (annual = annual + yrscyc * o * x)
        end
        annual = annual * dsnags / rlife
        trl(s, "annual=", annual, " yrscyc=", yrscyc, " oldcrw=", o, " x=", x, " i=", i, " size=", sz, " CROWNW=", cw[sz + 1],
            " dsnags =", dsnags, " rlife=", rlife)
    end
    return
end
_tr_crownw(s, i::Int) = (t = s.trees; _ffe_crownw(s, i, Int(t.species[i]), t.dbh[i], t.height[i], Int(abs(t.crown_pct[i]))))
_tr_oldcrw(t, i::Int) = (t.ffe_oldcrw0[i], t.ffe_oldcrw[1, i], t.ffe_oldcrw[2, i], t.ffe_oldcrw[3, i], t.ffe_oldcrw[4, i], t.ffe_oldcrw[5, i])
# fmsadd.f:76
_tr_fmsadd_head(s, year::Integer, ityp::Int; itrn::Integer = s.trees.n) =
    (dbgr(s, "FMSADD") && trf(s, "(' FMSADD CYCLE=',I2,' YEAR=',I5,' LFMON=',L2,' ITYP=',I5,' ITRN=',I5)", dbg_icyc(s), Int(year), _tr_lfmon(s), ityp, Int(itrn)); nothing)
# fmcbio.f:53, ahead of the FMCBIO of a tree or snag
_tr_fmcbio(s) = (dbgr(s, "FMCBIO") && trf(s, "(' ENTERING FMCBIO CYCLE = ',I2)", dbg_icyc(s)); nothing)
_tr_lfmon(s) = s.fire !== nothing && s.fire.active
# fmsadd.f:295, :306: per tree its record and its FMSCRO. The records are handed out before the trees are read (:111-245).
function _tr_fmsadd_trees(s, items, keys3, mn, mx, idx, firkil, ityp::Int, scro)
    d = dbgr(s, "FMSADD")
    fs = s.fire; ctx = _fmsadd_ctx(fs); n = length(fs.snags.sp); recno = Dict{NTuple{3,Int},Int}()
    for k in keys3
        j = _fmsadd_slot!(fs, ctx); j == 0 && (n += 1; j = n); recno[k] = j
    end
    for (k, it) in enumerate(items)
        den = it[6]; den > 0f0 || continue
        c2 = (it[1], _snag_dbhcl(it[2])); mid = (mx[c2] - mn[c2]) > 20f0 ? (mx[c2] + mn[c2]) / 2f0 : 0f0
        htcl = (mid <= 0f0 || it[4] < mid) ? 1 : 2; i = idx === nothing ? 0 : Int(idx[k])
        fk = firkil === nothing ? 0f0 : firkil[i]
        d && trf(s, "(' IN FMSADD, I=',I4,' SNGNEW=',F7.3,' FIRKIL=',F7.3,' HTCL=',I2,' SPCL=',I2,' DBHCL=',I2,' RECORD=',I6)",
                 i, den, fk, htcl, it[1], c2[2], get(recno, (it[1], c2[2], htcl), 0))
        scro === nothing || scro(k, i, den > fk ? den - fk : 0f0)
        _tr_fmcbio(s)
    end
    return recno
end
# fmsadd.f:422
function _tr_fmsadd_recs(s, keys3, recno)
    dbgr(s, "FMSADD") || return
    sn = s.fire.snags
    for k in keys3
        x = recno[k]; sn.origden[x] > 0f0 || continue
        trf(s, "(' IN FMSADD, X=',I5,' DEND=',F10.3,' DENIH=',F10.3,' DENIS=',F10.3)", x, sn.origden[x], sn.den_hard[x], sn.den_soft[x])
    end
    return
end
# fmsnag.f:79 and the SNAGINIT activities :87-102, whose snags jl has booked by now: they are the last records of the list, one per
# DBH class of FMSADD's loop is not the case here — FMSSEE sees one D, so each card takes one record.
function _tr_fmsnag_head(s, iyr::Int, first::Bool)
    d = dbgr(s, "FMSNAG"); sn = s.fire.snags; ini = first ? pop!(_mrep_e(s), :tr_snaginit, nothing) : nothing
    d && trf(s, "(' FMSNAG CYCLE=',I2,' IYR=',I5,' YR1=',I5,' NSNAG=',I5)", dbg_icyc(s), iyr, _tr_iy(s, 1), length(sn.sp) - (ini === nothing ? 0 : ini[1]))
    ini === nothing || print(_tr_out(s), ini[2])
    return
end
_mrep_e(s) = (m = _mrep(s); m === nothing ? Dict{Symbol,Any}() : m.e)

# ── FMMOIS, FMCONS, FMGFMV, FMFINT, FMCFIR, FMPOCR ─────────────────────────────────────────────────────────────────────
_tr_fmmois(s) = (dbgr(s, "FMMOIS") && trf(s, "(' ENTERING ROUTINE FMMOIS CYCLE = ',I2)", dbg_icyc(s)); nothing)
# fmcons.f:79, :336, :364 (SO's own copy does not write PSMOKE)
# The text of the activities that a PILEBURN's FMCONS adds (fmcons.f:253-257): FVSjl adds them at CUTS, the text waits for FMTRET
function _tr_pile_ops(f, s)
    dbg_any(s) || return f()
    m = _mrep(s); q = m.out; m.out = IOBuffer()
    try f() finally m.e[:tr_pile] = (m.e[:tr_pile][1:5]..., String(take!(m.out))); m.out = q end
    return
end
# The text of the activities that FMCONS adds (OPNEW, OPINCR), for its place after FMCONS's first line; without the trace of FMMAIN's
# routines it goes to the report as it comes
function _tr_ops_text(f, s, tr::Bool)
    tr || (f(); return "")
    m = _mrep(s); q = m.out; m.out = IOBuffer()
    try f(); return String(take!(m.out)) finally m.out = q end
end
function _tr_fmcons(s, mois, btype::Int, icall::Int, psmoke::Float32; ops::String = "")
    dbgr(s, "FMCONS") || (print(_tr_out(s), ops); return)
    trf(s, "(' ENTERING ROUTINE FMCONS CYCLE = ',I2,' ICALL=',I2)", dbg_icyc(s), icall)
    print(_tr_out(s), ops)
    im = mois[1, 4] <= 0.20f0 ? 3 : mois[1, 4] <= 0.375f0 ? 2 : 1; ip = btype == 1 ? 2 : 1
    for ipm in 1:2, il in 1:11
        trf(s, "('  FMCONS IM=',I2,' IL=',I2,' IP=',I2,' IPM=',I2,' EMMFAC=',F5.1)", im, il, ip, ipm,
            ip == 2 ? _FM_EMMFAC_PILED[ipm] : _FM_EMMFAC[im, il, ipm])
    end
    s.variant isa SouthCentralOregon || trf(s, "(' FMCONS CYCLE = ',I2,' PSMOKE=',F10.4)", dbg_icyc(s), psmoke)
    return
end
# One CALL FMFINT(…,FTYP,HPA,ICALL): fmgfmv.f:64, :117, fmfint.f:72, :263-272, :285-290, :543-555. FTYP 2 with ICALL 1 burns model 10.
function _tr_fmfint(s, models, mois, fwind::Float32, dpmod::Float32, ftyp::Int, icall::Int; year::Int = Int(current_cycle_year(s)))
    (dbg_any(s) && _tr_on(s)) || return
    d = dbg(s, "FMFINT"); dg = dbg(s, "FMGFMV", 1)
    d || dg || return
    d && trf(s, "(' ENTERING FMFINT CYCLE = ',I2,' FTYP=',I2,' FWIND=',F7.3/' MOIS=',7F10.3)", dbg_icyc(s), ftyp, fwind,
             ntuple(i -> mois[1, i], 5), mois[2, 1], mois[2, 2])
    byram = 0f0; ssig = 0f0; sxir = 0f0; load = nothing; one = ftyp == 2 && icall == 1
    for (fm, w) in (one ? ((10, 1f0),) : models)
        (fm == 0 || w <= 0f0) && continue
        dg && trf(s, "(' ENTERING ROUTINE FMGFMV ')")
        load, sav, depth, mext = one ? _fm10(s) : fmgfmv(s, fm, mois; year = year)
        noclas = [count(j -> load[i, j] > 0f0, 1:4) for i in 1:2]; nd, nl = noclas
        dg && trf(s, "(' FMGFMV, ND=',I2,' NL=',I2,' SUMPS=',F10.3,'DEPTH=',F7.3)", nd, nl, Float32(sum(trunc(Int, x) for x in view(sav, 1:2, 1:4))), depth)
        s.control.fatal && return
        depth *= dpmod
        r = rothermel_surface_fire(load, sav, depth, mext, mois; wind = fwind, slope_tan = s.plot.slope, lhv = _fm_lhv(s, fm))
        byram += r.byram * w; ssig += r.sigma * w; sxir += r.xir * w
        d || continue
        mps, isize = _rg_class_order!(load, sav, noclas)
        for (a, b) in (("ND=", nd), ("NL=", nl), ("LARGE1=", nd), ("LARGE2=", nl), ("NOCLAS1=", Float32(noclas[1])), ("NOCLAS2=", Float32(noclas[2])),
                       ("IFINES1=", 1), ("IFINES2=", nl > 0 ? 1 : 0)); trl(s, a, b); end
        for i in 1:2
            ai = 0f0
            for k in 1:noclas[i]
                j = isize[i][k]; ai += load[i, j] * (mps[i, j] / _RG_RHOP)
                trl(s, "I=", i); trl(s, "J=", j); trl(s, "GS=", fexp(-138f0 / (mps[i, j] + 1f-9))); trl(s, "AI=", ai)
                trl(s, "WO=", load[i, j] * (1f0 - _RG_TMIN))
            end
        end
    end
    d || return
    load === nothing ? (load = get(_mrep(s).e, :tr_fwg, zeros(Float32, 2, 4))) : one || (_mrep(s).e[:tr_fwg] = load)   # FWG stays without a model; FMCFIR puts it back behind its FM10
    trl(s, "FWG1 = ", ntuple(j -> load[1, j], 4), 0f0, 0f0, 0f0); trl(s, "FWG2 = ", load[2, 1], load[2, 2])
    trl(s, "SXIR=", sxir); trl(s, "SSIGMA=", ssig)
    trf(s, "(' EXIT FMFINT CYCLE = ',I2,' FLAME,BYRAM,HPA=',3E14.7)", dbg_icyc(s), 0.45f0 * fpow(byram / 60f0, 0.46f0), byram, ssig != 0f0 ? sxir * 384f0 / ssig : 0f0)
    return
end
# fmpocr.f:49, :102, :224, :236-241, :339, :361. The records are FMMAIN's own list here.
function _tr_fmpocr(s, icall::Int, iyr::Int)
    dbgr(s, "FMPOCR") || return
    t = s.trees; fs = s.fire
    trf(s, "(' ENTERING FMPOCR CYCLE = ',I2,' ITRN=',I5)", dbg_icyc(s), t.n)
    fmicr = length(fs.fmicr) == t.n ? fs.fmicr : nothing; kod = Int(s.plot.user_forest_code)
    for i in 1:t.n
        h = t.height[i]; sp = Int(t.species[i]); icr = Int(fmicr === nothing ? abs(t.crown_pct[i]) : fmicr[i])
        if (fm_canopy_lsw(sp, s.variant) || fs.user.icansp == 1) && icr > 0 && h > fs.user.canmht
            _fm_pocr_lbhpp(sp, s.variant, kod) && continue
            crbot = max(0f0, h * (1f0 - Float32(icr) * 0.01f0)); cw = _tr_crownw(s, i)
            trf(s, "(' FMPOCR, I=',I4,' ADCRWN=',F9.4,' HT=',F7.2,' FMICR=',I3,' CRBOT=',F7.2,' I1,I2=',2I5,' CROWNW(0&1)=',2F7.2)",
                i, (cw[1] + cw[2] * 0.5f0) * t.tpa[i] / (h - crbot), h, icr, crbot, trunc(Int, crbot) + 1, trunc(Int, h) + 1, cw[1], cw[2])
        else
            trf(s, "(' FMPOCR, I=',I4,' HT=',F7.2,' FMICR=',I3)", i, h, icr)
        end
    end
    cr = canopy_crfill(s; fmicr = fmicr); cf = canopy_bulk_density(s; fmicr = fmicr)
    trl(s, "TCLOAD = ", cf.tcload); trl(s, "IN FMPOCR: ", " ICALL=", icall, " IYR=", iyr)
    j1 = findfirst(>(5f0), cr); j2 = findlast(>(5f0), cr)
    if j1 !== nothing && j1 != j2
        cbd = 0f0; act = -1; mxj = -1; abotmx = 0f0
        for j in j1:j2
            a = 0f0; r1 = max(j - 6, j1):min(j + 6, j2); for k in r1; a += cr[k]; end; a /= Float32(length(r1)); a > cbd && (cbd = a)
            b = 0f0; r2 = max(j - 1, j1):min(j + 1, j2); for k in r2; b += cr[k]; end; b /= Float32(length(r2))
            b > abotmx + 0.1f0 && (abotmx = b; mxj = j)
            b >= fs.user.cbhcut && act == -1 && (act = j)
            trf(s, "(' FMPOCR, J=',I3,' CRFILL=',F9.3,' A=',F9.3,' CBD=',F9.3,' ACTCBH=',I4,' ABOT=',F9.3,' MXJ=',I3)", j, cr[j], a, cbd, act, b, mxj)
        end
    end
    trf(s, "(' FMPOCR, CBD=',F8.4,' ACTCBH=',I4)", cf.cbd, cf.actcbh)
    return
end
# fmsoilheat.f:76, :236. TCLOAD is the canopy fuel of the last FMPOCR.
function _tr_fmsoilheat(s, iyr::Int, burnseas::Int, p::FofemInput)
    d = dbgr(s, "FMSOILHEAT")
    d && trf(s, "(' FMSOILHEAT CYCLE=',I2,' IYR=',I5,' IDSHEAT=',I5)", dbg_icyc(s), iyr, _tr_id(s, :soil))
    for _ in 1:4; _tr_fmmois(s); end                                     # :150-153, the four sets of fuel moistures
    d || return
    tl = 0.5f0 * canopy_bulk_density(s; fmicr = length(s.fire.fmicr) == s.trees.n ? s.fire.fmicr : nothing).tcload * _FM_P2T * 43560f0
    trf(s, "(/' FMSOILHEAT, FOFEM_INPUT:',32F7.2)", 100f0, p.dw1, p.dw10, p.dw100, p.snd..., p.rot..., p.duff, p.dufdep, p.lit, p.herb, p.shrub, tl, tl,
        p.pccrobrn, p.mdw10, p.mdw1k, p.mduff, p.msoil, Float32(p.moistcond), Float32(p.soiltype), 1f0, burnseas == 4 ? 3f0 : burnseas == 3 ? 2f0 : 1f0,
        Float32(p.region), 1f0, Float32(p.cover), 0f0)
    return
end
# GETID's number of a report in the GENRPT file, 0 without one
function _tr_id(s, key::Symbol)::Int
    m = _mrep(s); g = get(m.e, :gen, nothing); (g === nothing || !gen_has(s, key)) && return 0
    b = get(() -> gen_open!(s, key), get(m.e, :fm_old, Dict{Symbol,IOBuffer}()), key)                 # :fm_old: restart_reports.jl
    return something(findfirst(x -> x === b, g), 0)
end

# ── the fuel models: FMCFMD, FMDYN, FMCFMD2 ──────────────────────────────────────────────────────────────────────────────
# Heads of FMCFMD ({v}/fmcfmd.f) or, with FIRECALC 1, of FMCFMD2; with FUELMODL both return after the first line.
function _tr_fmcfmd_head(s, fire_basis::Bool)
    fs = s.fire; u = fs.user; v = s.variant; iyr = Int(current_cycle_year(s))
    u.iflogic == 2 && return
    if u.iflogic == 1
        dbg(s, "FMCFMD2") && trf(s, "(' FMCFMD2 CYCLE= ',I2,' IYR=',I5,' LUSRFM=',L5)", dbg_icyc(s), iyr, u.lusrfm)
        return
    end
    dbg(s, "FMCFMD") || return
    trf(s, "(' FMCFMD CYCLE= ',I2,' IYR=',I5,' LUSRFM=',L5)", dbg_icyc(s), iyr, u.lusrfm)
    u.lusrfm && return
    sm, lg = (fire_basis && fs.fire_smlg[1] >= 0f0) ? fs.fire_smlg : _small_large_fuel(fs)
    pc = v isa BlueMountains || v isa CentralIdaho ? () : (fs.percov,)
    trf(s, "(' FMCFMD CYCLE= ',I2,' IYR=',I5,' HARVYR=',I5,' LDYNFM=',L2," * (isempty(pc) ? "" : "' PERCOV=',F7.2,") * "' FMKOD=',I4,' SMALL=',F7.2,' LARGE=',F7.2)",
        dbg_icyc(s), iyr, Int(fs.harvyr), u.ldynfm, pc..., Int(s.control.ev_x.hab_kodtyp), sm, lg)
    return
end
function _tr_fmdyn(s, models)
    dbg(s, "FMDYN") || return
    trf(s, "(' FMDYN, FMD=',I4,' FMOD=',5I4,' FWT=',5F7.2)", models[1][1], ntuple(i -> i <= length(models) ? Int(models[i][1]) : 0, 5),
        ntuple(i -> i <= length(models) ? Float32(models[i][2]) : 0f0, 5))
    return
end
function _tr_fmcfmd_tail(s, models)
    dbg(s, "FMCFMD") || return
    fs = s.fire; v = s.variant; fmd = models[1][1]; ldyn = fs.user.ldynfm
    if v isa Union{InlandEmpire,Kootenai,BritishColumbia}
        trf(s, "(' FMCFMD, SLCHNG=',F5.1,' FMD=',I4,' LDYNFM=',L2)", fs.slchng, fmd, ldyn)
    elseif v isa Union{LakeStates,Ontario}
        trf(s, "(' FMCFMD, FMD=',I4,' LDYNFM=',L2,' ICT=',I4,' ITYPE=',I4,' FWIND=',F4.1)", fmd, ldyn, Int(fs.covtyp_ict), Int(s.plot.habitat_input), fs.swind * fire_wind_reduction(fs.percov))
    elseif v isa Union{SoutheastAlaska,Northeast,CentralStates,Southern}
        trf(s, "(' FMCFMD, FMD=',I4,' LDYNFM=',L2)", fmd, ldyn)
    else
        trf(s, "(' FMCFMD, FMD=',I4)", fmd)
    end
    return
end
const _TR_WS_FTLABL = ("? ", "E ", "P ", "R ", "W ", "F ", "D ", "G ", "J ", "H ", "X ", "MP", "MC")
const _TR_SSLABL = ("? ", "1 ", "2S", "2P", "2M", "2D", "3S", "3P", "3M", "3D", "4S", "4P", "4M", "4D", "5S", "5P", "5M", "5D", "6 ")
function _tr_fmcfmd_ift(s, ift::Int, jss::Int, ftlabl)                  # {ca,nc,ws}/fmcfmd.f
    dbgr(s, "FMCFMD") || return
    trf(s, "(' FMCFMD CYCLE= ',I2,' IYR=',I4,' IFT= ',A3,'(',I2,')',' JSS= ',A3,'(',I2,')')", dbg_icyc(s), Int(current_cycle_year(s)), ftlabl[ift + 1], ift, _TR_SSLABL[jss + 1], jss)
    return
end

# ── FMBURN, FMEFF, FMFOUT, FMCBA ────────────────────────────────────────────────────────────────────────────────────────
_tr_fmcba_head(s) = (d = dbgr(s, "FMCBA"); d && trf(s, "(' ENTERING FMCBA CYCLE = ',I2)", dbg_icyc(s)); d)
# fmeff.f:119-139: the crown debris pools, after the crown fire took its share (ICALL 0) or as they are (ICALL 1)
function _tr_fmeff_cwd(s)
    c, c2 = s.fire.cwd2b, s.fire.cwd2b2
    for isz in 0:5, idc in 1:4, itm in 1:60
        trf(s, "(' FMEFF: ISZ,IDC,ITM=',3I3,' CWD2B=',F12.2,' CWD2B2=',F12.2)", isz, idc, itm, c[idc, isz + 1, itm], c2[idc, isz + 1, itm])
    end
    return
end
# fmeff.f:154, :334
function _tr_fmeff_tree(s, i::Int, iyr::Int, xran::Float32, psburn::Float32)
    t = s.trees
    trf(s, "(' FMEFF YEAR = ',I5,' I=',I5,' XRAN=',F6.4,' KSP=',I4,' DBH=',F6.2)", iyr, i, xran, Int(t.species[i]), t.dbh[i])
    xran * 100f0 > psburn || trf(s, "(' ENTERING FMEFF CYCLE = ',I2,' IYR=',I5,' PSBURN=',F6.1)", dbg_icyc(s), iyr, psburn)
    return
end
# FMPOFL's FMEFF (ICALL 1) and FMCONS (ICALL 1) of one scenario
function _tr_pofl_eff(s, iyr::Int, fmd::Int, flame::Float32, sch::Float32, crburn::Float32, burnseas::Int, psburn::Float32, cyclen, mois, fwind::Float32, depth::Float32)
    fs = s.fire
    if dbg(s, "FMEFF")
        trf(s, "(' ENTERING FMEFF CYCLE = ',I2,' IYR=',I5,' FM=',I3,' FLAME=',F14.4,' CRBURN=',F10.4,' ICALL=',I2)", dbg_icyc(s), iyr, fmd, flame, crburn, 1)
        crburn > 0f0 && _tr_fmeff_cwd(s)
    end
    dbg(s, "FMEFF") || dbg(s, "FMCONS") || return
    _, _, bcrown = _pofl_fmeff(s, flame, sch, crburn, burnseas, psburn, iyr, cyclen)
    ts = _pofl_tsmoke_base(fs, mois, psburn; so = s.variant isa SouthCentralOregon, activity = iyr - Int(fs.harvyr) <= 5, fmslop = s.plot.slope,
                           fwind = fwind, cfim = s.control.cfim)
    _tr_fmcons(s, mois, 0, 1, ts + bcrown * _FM_EMFACL[1]); _mrep(s).e[:tr_pbrncr] = bcrown
    return
end
# FMCONS before CFIM's intensity (metric fmpofl.f:179, canada/fire/bc/fmburn.f:446): PBRNCR is still the one of the last FMEFF.
function _tr_cfim_cons(s, mois, activity::Bool, psburn::Float32)
    dbg(s, "FMCONS") || return
    ts = _pofl_tsmoke_base(s.fire, mois, psburn; activity, cfim = s.control.cfim)
    _tr_fmcons(s, mois, 0, 1, ts + get(_mrep(s).e, :tr_pbrncr, 0f0)::Float32 * _FM_EMFACL[1])
    return
end
# fmfout.f:74, :87, :158, :279
function _tr_fmfout(s, iyr::Int, flame::Float32, fmd::Int, ifire::Int, cftmp::AbstractString)
    dbgr(s, "FMFOUT") || return
    trf(s, "(' ENTERING FMFOUT CYCLE=',I3,' IYR=',I4,' FLAME=',F14.4,' FMD=',I2,' IFIRE=',I4,' CFTMP=',A)", dbg_icyc(s), iyr, flame, fmd, ifire, cftmp)
    trf(s, "(' IN FMFOUT, IDBRN JROUT: ',2I5)", _tr_id(s, :burn), _TR_JROUT); trf(s, "(' IDFUL JROUT: ',2I5)", _tr_id(s, :cons), _TR_JROUT)
    trf(s, "(' IDMRT JROUT: ',2I5)", _tr_id(s, :mort), _TR_JROUT)
    return
end
const _TR_JROUT = 93                                                     # GETLUN: JOSCRT, the scratch file of GENRPT

# FMSVOL(I,HTIS(I),…) and FMSVOL(I,HTIH(I),…) of a snag record, each only where the record has such snags
function _tr_snag_vol(s, i::Int; twice::Bool = false, hardfirst::Bool = false)
    sn = s.fire.snags; k = twice ? 2 : 1
    for hard in (hardfirst, !hardfirst)
        (hard ? sn.den_hard[i] : sn.den_soft[i]) > 0f0 || continue
        for _ in 1:k; _tr_fmsvol(s, Int(sn.sp[i]), sn.dbh[i], sn.height[i], hard ? sn.htcur[i] : sn.htcur_soft[i]; own = false); end
    end
    return
end
# fmsalv.f:108-124, and :199-219 for a snag that a SALVAGE card picks (FMSVOL, then FMSVL2 for the merchantable volume)
_tr_salv_vol(s, i::Int; twice::Bool = false) =
    dbg_any(s) && get(_mrep(s).e, :tr_salv, false)::Bool && _tr_vol_on(s) && tr_real(() -> _tr_snag_vol(s, i; twice), s)

# fmsalv.f:79, once a cycle (FVSjl's CUTS may run twice). Its FMSVL2 calls come after DEBUG = .FALSE. (:105).
function _tr_fmsalv(s)
    e = _mrep(s).e; ic = Int(s.control.cycle) + 1; e[:tr_salv] = get(e, :tr_salvcyc, 0)::Int != ic; e[:tr_salv] || return
    e[:tr_salvcyc] = ic; dbg(s, "FMSALV", ic) && rptl(s, " ENTERING FMSALV-ICYC= ", ic)
    return
end
# fmsalv.f:261 CALL CWD1 of the part left on the site: `f` is the split
function _tr_salv_cwd(f, s, i::Int, dih::Float32, dis::Float32)
    dbg_any(s) && get(_mrep(s).e, :tr_salv, false)::Bool || return f(0)
    return tr_real(() -> (_tr_cwd1(s, i, dih, dis); f(i)), s)
end
# canada/fire/bc/fmcanc.f:64, :139-145 (its last line has FMCFIR's name); a canopy that does not ignite returns at once
function _tr_fmcanc(s, fmois::Int, cbd::Float32, r)
    dbgr(s, "FMCANC") || return
    trf(s, "(' ENTERING FMCANC CYCLE=',I3,' FMOIS=',I2,' CBD=',F7.3)", dbg_icyc(s), fmois, cbd); r.cftype == "SURFACE" && return
    trl(s, "CAC = ", r.cac); trl(s, "CROSA = ", r.crosa); trl(s, "CRBURN = ", r.crburn)
    trf(s, "(' FMCFIR FMOIS=',I2,' CFTMP=',A,' RFINAL=',F13.3)", fmois, rpad(r.cftype, 8), r.rfinal)
    return
end
# fmphotocode.f:346, :643, :749
function _tr_fmphotocode(s, ref::Integer, code::Integer, txt::AbstractString)
    dbg(s, "FMPHOTOCODE") || return
    rpt(s, "(' ENTERING FMPHOTOCODE CYCLE = ',I2)", dbg_icyc(s))
    rpt(s, "(' IN FMPHOTOCODE, FOTOREF=',I4,' FOTOCODE=',I4,' CFOTOCODE=',A)", ref, code, rpad(txt, 13))
    return
end
# HTDEAD of the snags and PROB of the trees (after a fire FMPROB is less) when FMMAIN runs
function _tr_tbm_extra(s, live)
    fs = s.fire; pre = fs.prob_prefire; burnt = Int(fs.burnyr) >= Int(current_cycle_year(s)) && length(pre) >= length(live)
    return (Float32[h for h in fs.snags.height], burnt ? Float32[pre[i] for i in eachindex(live)] : Float32[x[4] for x in live])
end
# fmevmon.f:451-870 (FMEVTBM, the TREEBIO function), a second pass over what `_ev_treebio` reads. The volume of a removed snag comes from
# FMSVL2 with this DEBUG.
function _tr_fmevtbm(s, istand::Int, ityp::Int, ipart::Int, J::Int, xld::Float32, xhd::Float32, xlh::Float32, xhh::Float32, rval::Float32)
    on_ = dbg(s, "FMEVMON"); on_ || _tr_vol_on(s) || return
    rpt(x...) = on_ && FVSjl.rpt(x...); rptl(x...) = on_ && FVSjl.rptl(x...)
    vol(sp, d, h) = _tr_fmsvol(s, Int(sp), d, h; dead = false, own = false, out = _mrep(s).out)
    ex = s.control.ev_x; fm = ex.fm; tb = fm.tbm; v2t = coef_col(s.coef, :v2t); v2(sp) = v2t[Int(sp)] / 2000f0; ic = dbg_icyc(s)
    tr = ex.trem; icr = tr === nothing ? 0 : Int(tr.cyc) + 1; ns = length(fm.snags)
    rpt(s, "(' ENTERING FMEVMON CYC = ',I2,' LFMON= ',L2,' NSNAG=',I4,' ICYCRM= ',I2)", ic, true, ns, icr)
    args(r) = rptl(s, " RVAL,ISTAND,ITYP,IPART,JX,XLDBH,XHDBH,XLHT,XHHT,IRC= ", r, istand, ityp, ipart, J, xld, xhd, xlh, xhh, 0)
    args(0f0)
    stm = 0f0; tot = 0f0; bh = 0f0; bs = 0f0; vol1 = 0f0
    for (i, (sp, d, _, dh, hh, vh, ds, hs, vs)) in enumerate(fm.snags)
        tot = tot + 0.005454154f0 * d * d * (dh + ds)
        (_ev_in_species(s, J, Int(sp)) && ds + dh > 0f0 && d >= xld && d < xhd) || continue
        h = 0f0; f = 0f0
        hh >= xlh && hh < xhh && dh > 0f0 && (_tr_evsng(s, i, hh); bh = bh + 0.005454154f0 * d * d * dh; h = vh * dh)
        hs >= xlh && hs < xhh && ds > 0f0 && (_tr_evsng(s, i, hs); bs = bs + 0.005454154f0 * d * d * ds; f = vs * ds)
        vol1 = vol1 + f + h; stm = stm + (f + h) * v2(sp)
    end
    tsba = bs + bh; crn = tot > 0f0 ? tb.sngcrn * tsba / tot : tb.sngcrn
    rptl(s, " ICYC,TOTDEAD,SNGCRN, TOTSBA,TOTBA=  ", ic, stm + crn, crn, tsba, tot)
    sv = ex.salv; nsv = sv === nothing ? 0 : length(sv.sp); srm = 0f0; svol = 0f0
    rptl(s, " NSNAGSALV= ", nsv)
    if istand >= 0 && ityp != 0
        for i in 1:nsv
            sp = Int(sv.sp[i]); hd = sv.hd[i]; g = i <= ns ? fm.snags[i] : nothing
            rptl(s, " I,fmevmon-XD,HTD,HTDEAD,HTIHSALV,=", i, sv.dbh[i], hd, i <= ns ? tb.htdead[i] : 0f0, sv.hh[i])
            (_ev_in_species(s, J, sp) && sv.dbh[i] >= xld && sv.dbh[i] < xhd && sv.hh[i] >= xlh && sv.hh[i] < xhh && sv.spa1[i] + sv.spa2[i] > 0f0) || continue
            xh = 0f0; xs = 0f0
            sv.spa1[i] > 0f0 && (xh = sv.spa1[i] * sv.vh[i])
            sv.spa2[i] > 0f0 && (xs = sv.spa2[i] * sv.vs[i])
            _tr_evsal(s, sv, i, on_)
            srm = srm + (xs + xh) * v2(sp); svol = svol + xs + xh
            rpt(s, "(' FMEVMON-SALVAGE:I=',I5,'DENIH,HTIH,XD,XS=',4F10.3,' DENIS,HTIS,XH=',3F10.3/T18,'V2T=',F6.3,' SNGSRM=',F10.4,' SALVSPA(I,1,2)= ',2F10.3)",
                i, g === nothing ? 0f0 : g[4], g === nothing ? 0f0 : g[5], sv.dbh[i], xs, g === nothing ? 0f0 : g[7], g === nothing ? 0f0 : g[8], xh, v2(sp), srm, sv.spa1[i], sv.spa2[i])
        end
    end
    rptl(s, "SNGSTM,SNGSRM,SNGVOL1,SNGSALVOL= ", stm, srm, vol1, svol)
    lrem = 0f0; lslv = 0f0; crm = 0f0; lcrn = 0f0; fol = 0f0; on = tr !== nothing && icr == ic
    live(i) = i <= length(tb.live) ? tb.live[i] : ntuple(_ -> 0f0, 11)
    prob(i) = i <= length(tb.prob) ? tb.prob[i] : 0f0
    sel(sp, d, h) = _ev_in_species(s, J, Int(sp)) && d >= xld && d < xhd && h >= xlh && h < xhh
    lrt = tr !== nothing
    if on && istand >= 0 && ityp >= 0
        for (i, (sp, d, h, pst, vt, pcr, c...)) in enumerate(tr.all)
            sel(sp, d, h) || continue
            fmp = live(i)[4]; pr = prob(i)                                # the tree that now has the number I
            vol(sp, d, h)
            rpt(s, "(' FMEVMON(LIVE): I=',I5,' FMPROB=',F10.3,' PROB=',F10.3,' ISP=',I3,' D,H,VT=',3F10.3)", i, fmp, pr, Int(live(i)[1]), d, h, vt)
            lrem = lrem + pst * vt * v2(sp)
            rptl(s, " I,PREMST(I),FMPROB(I),PROB(I)= ", pst, fmp, pr); rptl(s, " I,ISPC,LREMT,LIVSRM,LIVSLV= ", i, Int(sp), lrt, lrem, lslv)
            for cw in c; crm = crm + cw * _FM_P2T * pcr; end
            rptl(s, " I,ISPC,LREMT,LIVCRM,LIVCRN= ", i, Int(sp), lrt, crm, lcrn)
        end
    end
    if istand != 0 && ityp >= 0
        for (i, (sp, d, h, fmp, vt, c...)) in enumerate(tb.live)
            sel(sp, d, h) || continue
            pr = prob(i); pst = on && i <= length(tr.all) ? tr.all[i][4] : 0f0
            vol(sp, d, h)
            rpt(s, "(' FMEVMON(LIVE): I=',I5,' FMPROB=',F10.3,' PROB=',F10.3,' ISP=',I3,' D,H,VT=',3F10.3)", i, fmp, pr, Int(sp), d, h, vt)
            lslv = lslv + fmp * vt * v2(sp)
            rptl(s, " I,PREMST(I),FMPROB(I),PROB(I)= ", pst, fmp, pr); rptl(s, " I,ISPC,LREMT,LIVSRM,LIVSLV= ", i, Int(sp), lrt, lrem, lslv)
            for cw in c; lcrn = lcrn + cw * _FM_P2T * fmp; end
            fol = fol + c[1] * _FM_P2T * fmp
            rptl(s, " I,ISPC,LREMT,LIVCRM,LIVCRN,TOTFOL= ", i, Int(sp), lrt, crm, lcrn, fol)
        end
    end
    rptl(s, " LIVSRM, LIVSLV, LIVCRN LVCRNRMFOL= ", lrem, lslv, lcrn, 0f0)
    args(rval)
    rptl(s, " ITRN,SNGSRM,SNGCRN,LIVSRM,LIVCRM= ", length(tb.live), srm, crn, lrem, crm)
    return
end

# ── FMSVOL ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
# FMSVOL/FMSVL2's line (fire/base/fmsvol.f:160; BC's own copy has no VOL2HT). `xht` = the height the bole ends at (LTKIL), nothing
# for a whole tree. LCONE stays .FALSE.: the volume routines set it only where the volume is a cone.
# DEBUG asks for the text of the volume routines, which FMSVOL and FMSVL2 call each time
_tr_vol_on(s) = dbg(s, "FVSVOL") || dbg(s, "CFVOL") || s.variant isa Ontario && (dbg(s, "VARVOL") || dbg(s, "VOLONT"))
dbgr_vol(s, by::String = "")::Bool = dbg_any(s) && _tr_on(s) && (_tr_vol_on(s) || (by != "" && dbg(s, by)))      # and in the replay
# fmevmon.f:213, :243 (FMEVSNG): a snag of the list; :311, :326 (FMEVSAL), :606, :616 (FMEVTBM): a salvaged one
_tr_evsng(s, i::Int, h::Float32) = (sn = s.fire.snags; i <= length(sn.sp) && _tr_fmsvol(s, Int(sn.sp[i]), sn.dbh[i], sn.height[i], h; own = false, out = _mrep(s).out); nothing)
function _tr_evsal(s, sv, i::Int, own::Bool)
    for (p, h) in ((sv.spa1[i], sv.hh[i]), (sv.spa2[i], sv.hs[i]))
        p > 0f0 && _tr_fmsvol(s, Int(sv.sp[i]), sv.dbh[i], sv.hd[i], h; own, out = _mrep(s).out)
    end
    return
end
function _tr_fmsvol(s, sp::Int, d::Float32, h::Float32, xht::Union{Nothing,Float32} = nothing; merch::Bool = false, dead::Bool = true, own::Bool = true, out::IO = _tr_out(s))
    v = s.variant
    if _tr_vol_on(s)                                                        # the volume routine it calls (`own`: FMSVOL's DEBUG)
        m = _mrep(s); q = m.out; m.out = out
        try dbg_fmsvol!(s, sp, d, h, xht; dead) finally m.out = q end
    end
    own || return
    if v isa BritishColumbia
        vn = xht === nothing ? ffe_west_nocut(s, sp, d, h)[1] : ffe_west_snag_vol_at(s, sp, d, h, xht; merch = false)   # VN, also with LMERCH
        return (ffmt(out, "(' FMSVOL ISPC=',I3,' D=',F7.3,' H=',F7.3,' LCONE=',L2,' VN=',F7.3)", sp, d, h, false, vn); nothing)
    end
    x = 0.005454154f0 * h; lc = false                                       # LCONE: BEHPRM sets it, in CFTOPK
    if v isa Union{Southern,CentralStates,LakeStates,Northeast}
        vn, mcf = _r9_east(v) ? r9_natcrs_cuft(s, sp, d, h) : r8_natcrs_cuft(s, sp, d, h)[1:2]
        if xht !== nothing
            cc = s.control
            ms = (stmp = cc.sp_stump_ht, topd = cc.sp_top_diam, scfstmp = cc.sp_scf_stump, scftop = cc.sp_scf_topd, bftopd = cc.sp_bf_topd, bfstmp = cc.sp_bf_stump)
            vn > 0f0 && (lc = behre_params(vn, d, h, variant_bratio(s, sp, d, h))[3]; (vn, mcf, _) = cftopk(ms, sp, d, h, vn, mcf, 0f0, vn, variant_bratio(s, sp, d, h), unsafe_trunc(Int, xht * 100f0)))
        end
        vol = max(x, mcf)
    elseif _ffe_west_vol(v)
        if xht === nothing
            vn, mcf = ffe_west_nocut(s, sp, d, h)
        else
            vn, mcf = _ffe_west_topkill(s, sp, d, h, xht, true)
            v0, _, bark, trim = ffe_west_nocut(s, sp, d, h); lc = v0 > 0f0 && trim && behre_params(v0, d, h, bark)[3]
        end
        vol = merch ? mcf : max(x, vn)
    else
        vol = 0f0; vn = 0f0
    end
    ffmt(out, "(' FMSVOL ISPC=',I3,' D=',F7.3,' H=',F7.3,' LCONE=',L2,' VN=',F7.3,' VOL2HT=',F10.3)", sp, d, h, lc, vn, vol)
    return
end

# ── FMMAIN ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
const _TR_FMMAIN = ("FMMAIN", "MAIN", "FMCBA", "FMPHOTOVAL", "FMTRET", "FMFMO", "FMBURN", "FMCFMD", "FMCFMD2", "FMDYN", "FMSHRUB", "FMMOIS", "FMFINT",
                    "FMGFMV", "FMCFIR", "FMPOCR", "FMSOILHEAT", "FMEFF", "FMCONS", "FMFOUT", "FMSOUT", "FMPOFL", "FMDOUT", "FMCRBOUT", "FMCHRVOUT",
                    "FMSNAG", "FMCBIO", "FMCWD", "FMCADD", "FMSADD", "FMSCRO", "FMSFALL", "FMSNGDK", "FMR6FALL", "FMR6HTLS", "FMR6SDCY", "FMSVSYNC", "FMSVOUT",
                    "FMCANC", "FMCFIM", "FMKILL", "SVRMOV", "SVSNAD", "SVSNAGE", "SVOUT", "SVCWD", "FVSVOL", "CFVOL")
"FMMAIN's trace for this cycle (gradd.f:118): the text up to EVTSTV goes to the report, the annual loop's waits for `tr_release!`."
function tr_fmmain!(s::StandState, stash, fint::Float32)
    if !any(n -> dbg(s, n) || dbg(s, n, 1), _TR_FMMAIN)
        p = dbg_any(s) ? get(_mrep(s).e, :tr_pile, nothing) : nothing
        p === nothing || p[1] != s.control.cycle || tr_sec(() -> print(_mrep(s).out, p[6]), s, :fmmain)
        return false
    end
    ini = s.fire !== nothing && get(_mrep(s).e, :tr_inipend, false)::Bool; first = ""
    rest = tr_replay(s; svs = true) do c
        c.wpbr = nothing
        stash === nothing || tr_void(() -> triple_records!(c, stash), c)
        _mrep(s).e[:tr_prob] = c.trees.tpa[1:c.trees.n]                   # PROB at FMKILL
        first = _tr_fmmain(c, fint, ini)
        dbg(c, "FMSVSYNC") && _tr_fmsvsync(c)
        get(_mrep(c).e, :fmcba_told, false)::Bool && (_mrep(s).e[:fmcba_told] = true)
    end
    tr_sec(() -> print(_mrep(s).out, first), s, :fmmain); tr_keep!(s, rest)
    return true
end
# KODFOR as FORKOD leaves it (a forest that is mapped to another one)
_tr_kodfor(s) = s.variant isa Southern ? Int(s.plot.user_forest_code) : Int(get(_mrep(s).e, :kodfor, s.plot.user_forest_code))
function _tr_fmmain(c::StandState, fint::Float32, ini::Bool)::String
    iyr = Int(current_cycle_year(c)); ic = dbg_icyc(c); io = _tr_out(c); dm = dbg(c, "FMMAIN")
    lf = _tr_lfmon(c)
    dm && trf(c, "(' ENTERING FMMAIN CYCLE = ',I2,' LFMON=',L2)", ic, lf)
    lf || return String(take!(io))
    fs = c.fire; t = c.trees; per = Int(cycle_year_at(c.control, Int(c.control.cycle) + 1)) - iyr
    dm && trf(c, "(' IN FMMAIN IFMYR1 IFMYR2 BURNYR ITRN= ',5I5)", iyr, iyr + per - 1, Int(fs.burnyr), t.n)
    if dm
        for m in sort!(filter(m -> m.kind === :fmort && act_due(c, m.year), c.control.multipliers); by = m -> act_year(c, m.year))
            trf(c, "(' FMORTMLT SET TO',F10.4,' FOR SPECIES I=',I3,' MIND=',F6.2,' MAXD=',F7.1)", m.value, m.species, m.d1, m.d2)
        end
        trf(c, "(' IN FMMAIN IYR BURNYR= ',2I5)", iyr, Int(fs.burnyr))
    end
    length(fs.firkil) == t.n || (resize!(fs.firkil, t.n); fill!(fs.firkil, 0f0)); empty!(fs.fmicr)
    seam = fs.fmtret_seam_cyc == Int32(c.control.cycle); first = !fs.fuels_init          # FMCBA loads the first down wood, which the fire of this cycle burns
    _tr_fmcba_run(c)
    seam && apply_pileburn!(c)
    lfl = _tr_fmtret(c, iyr, fint)
    seam && (apply_fuelmove!(c); fmfmov_slchng!(c))
    smlg = _small_large_fuel(fs); (seam || first) && (fs.fire_smlg = smlg)               # SMALL, LARGE as FMFMOV leaves them (fmtret.f:372-389)
    dbg(c, "FMFMO") && trf(c, "(' ENTERING ',A,' CYCLE = ',I2)", "FMFMOV", ic)
    fired = _tr_fmburn(c, iyr, fint, lfl)                                 # also a fire that scorches too little for BURNYR (fmburn.f:483)
    c.control.fatal && return String(take!(io))
    ds = dbg(c, "FMSOUT"); vo = _tr_vol_on(c)
    ds && trf(c, "(' ENTERING FMSOUT CYCLE = ',I2,' IYR=',I5)", ic, iyr)
    listed = (ds || vo) && snagout_window!(c)
    ds && trf(c, "(' FMSOUT: ISNAGB=',I5,'; ISNAGE=',I5)", Int(fs.user.snagout_yrs[1]), Int(fs.user.snagout_yrs[2]))
    if listed && vo                                                         # fmsout.f:112-133
        for i in eachindex(fs.snags.sp); fs.snags.dbh[i] >= fs.params.snprcl[1] && _tr_snag_vol(c, i); end
    end
    _tr_fmpocr(c, 2, iyr)
    burnt = Int(fs.burnyr) == iyr
    burnt && _tr_fmcfmd3(c, iyr)
    _tr_fmpofl(c, iyr, per, fired, smlg)
    c.control.fatal && return String(take!(io))
    _tr_fmdout(c, iyr)
    if dbg(c, "FMCHRVOUT")
        trf(c, "(' ENTERING FMCHRVOUT CYCLE = ',I2)", ic); trf(c, "(' FMDOUT: IDCHRV=',I5,' JROUT=',I3)", _tr_id(c, :hrv), _TR_JROUT)
    end
    before = String(take!(io))
    ini && ffe_add_snaginit!(c)
    ffe_fuel_update!(c, per)
    return before
end
_tr_fmcba_run(c) = (_tr_fmcba_head(c); fmcba!(c); nothing)
# fmtret.f:59-166. A PILEBURN after the fire model's first cycle burned at CUTS time in FVSjl: its card was kept there.
function _tr_fmtret(c, iyr::Int, fint::Float32)::Bool
    d = dbgr(c, "FMTRET"); d && trf(c, "(' ENTERING FMTRET CYCLE=',I3)", dbg_icyc(c))
    p = get(_mrep(c).e, :tr_pile, nothing); (p === nothing || p[1] != c.control.cycle) && return false
    d && trf(c, "(' IN FMTRET AFFECT=',F10.3,' ATREAT=',F10.3,' FULCON=',F10.3,' TRMORT=',F10.3,' LFLBRN=',L2)", p[2], p[3], p[4], p[5], true)
    _tr_fmmois(c)
    _tr_fmcons(c, fuel_moisture(3, c.variant), 1, 0, 0f0; ops = p[6])
    ffe_pile_kill!(c, fint; fmcba = false)
    return true
end
# fmcfmd2.f:521-664 (FMCFMD3)
function _tr_fmcfmd3(c, iyr::Int)
    u = c.fire.user; d = dbgr(c, "FMCFMD")
    d && trf(c, "(' FMCFMD3 CYCLE=',I2,' IYR=',I5,' IFLOGIC=',I2)", dbg_icyc(c), iyr, u.iflogic)
    u.iflogic == 2 && fmcfmd3_load_fm89!(c)
    if d
        load, sav = fuel_model_resolved(c, 89)
        for i in 1:2, j in 1:3
            trf(c, "(' FMCFMD3: I J =',2I3,' SURFVL=',I7,' FMLOAD=',F12.4)", i, j,
                (i == 2 && j < 3 && sav[i, j] == 0f0) ? 1500 : trunc(Int, sav[i, j]), load[i, j])      # fminit.f:176-177, which the tables leave out
        end
    end
    Int(c.fire.burnyr) == iyr || _tr_fmpocr(c, 1, iyr)
    v = c.variant
    if u.iflogic == 1 || (u.iflogic == 0 && !(_pofl_reselect(v) || v isa Ontario))
        tr_sub(x -> select_fuel_models(x, fuel_moisture(1, v); fire_basis = Int(c.fire.burnyr) == iyr, year = iyr, shrub_phase = 1), c)
    end
    return
end
function _tr_fmburn(c, iyr::Int, fint::Float32, lfl::Bool)
    d = dbgr(c, "FMBURN"); d && trf(c, "(' FMBURN CYCLE=',I2,' IYR=',I5)", dbg_icyc(c), iyr)
    due = _due_fire_index(c) != 0
    _tr_fmcfmd3(c, iyr)
    d && trf(c, "(' FMBURN, ICOND=',I3,' COVTYP=',I4,' LFLBRN=',L2)", due ? 1 : 0, Int(c.fire.covtyp), lfl)
    if !due || c.fire.covtyp <= 0
        lfl || _tr_fmfout(c, iyr, 0f0, 0, -1, "  NONE  ")
        return false
    end
    _tr_pofl_reselects(c) && (_mrep(c).e[:tr_fmd] = _tr_fmd(c, iyr; fire = true))         # FMD of the fire: FMCFMD3 leaves it (vbase/fmcfmd2.f:521-664)
    _maybe_burn!(c, fint; fmcba = false)
    return true
end
function _tr_fmpofl(c, iyr::Int, per::Int, fired::Bool, smlg::NTuple{2,Float32})
    d = dbgr(c, "FMPOFL")
    d && trf(c, "(' ENTERING FMPOFL CYCLE = ',I2,' IYR=',I5,' FMD=',I4)", dbg_icyc(c), iyr, _tr_pofl_fmd(c, iyr, fired))
    r = fmpofl_report(c, iyr; cyclen = per, fire_basis = fired)
    r === nothing && return
    dbo = mr_dbonly(c, "POTFIRDB")                                       # DBSKODE 0: the report goes to the database only
    if dbg(c, "FMMOIS") && dbg_icyc(c) == 1                              # the conditions: for the database (:282), then the report (:325)
        for _ in 1:(dbo ? 2 : 4); _tr_fmmois(c); end
    end
    if d && !dbo
        fs = c.fire; sm, lg = smlg
        trf(c, "(' FMPOFL SPEC: ',2I5,2F10.3,F6.1,F5.1,8(1X,I3))", iyr, Int(c.control.ev_x.hab_kodtyp), lg, sm, fs.percov, r.tot_sev,
            ((k <= 4 ? (r.fmod[k], Int(r.fwt[k])) : (0, 0)) for k in 1:r.nfmods)...)
    end
    return
end
# FMMAIN's FMD where FMPOFL starts: in the variants whose FMCFMD waits for the fire (FMCFMD3 does not call it) it is still 0 without one
_tr_pofl_reselects(c) = c.fire.user.iflogic == 0 && !c.fire.user.lusrfm && (_pofl_reselect(c.variant) || c.variant isa Ontario)
_tr_pofl_fmd(c, iyr::Int, fired::Bool) = _tr_pofl_reselects(c) ? (fired ? get(_mrep(c).e, :tr_fmd, 0) : 0) : _tr_fmd(c, iyr; fire = fired)
_tr_fmd(c, iyr::Int; fire::Bool = Int(c.fire.burnyr) == iyr) = (m = tr_sub(x -> tr_mute(() -> select_fuel_models(x, fuel_moisture(1, x.variant); fire_basis = fire, year = iyr, shrub_phase = 1), x), c);
                        isempty(m) ? 0 : Int(m[1][1]))
# fmdout.f:52-388 and fmcrbout.f:48-128 (its live boles with CARBCALC 0)
function _tr_fmdout(c, iyr::Int)
    ic = dbg_icyc(c); fs = c.fire; t = c.trees; sn = fs.snags; v = c.variant; v2t = coef_col(c.coef, :v2t)
    vol(i, xh) = _ffe_west_vol(v) ? ffe_west_snag_vol_at(c, Int(sn.sp[i]), sn.dbh[i], sn.height[i], xh; always = true) :
                 _snag_east_vol(v) ? ffe_east_snag_vol_at(c, Int(sn.sp[i]), sn.dbh[i], sn.height[i], xh) : 0f0
    dd = dbg(c, "FMDOUT"); dc = dbg(c, "FMCRBOUT"); vo = _tr_vol_on(c)
    if dd
        trf(c, "(' ENTERING FMDOUT CYCLE = ',I2)", ic)
        trf(c, "(' FMDOUT: IDFLAL=',I5,' JROUT=',I3,' NSNAG=',I5)", _tr_id(c, :fuels), _TR_JROUT, length(sn.sp))
        t1 = 0f0; t2 = 0f0
        for i in eachindex(sn.sp)
            sn.den_hard[i] + sn.den_soft[i] > 0f0 || continue
            sp = Int(sn.sp[i]); vh = 0f0; vs = 0f0
            sn.den_hard[i] > 0f0 && (_tr_fmsvol(c, sp, sn.dbh[i], sn.height[i], sn.htcur[i]); vh = vol(i, sn.htcur[i]) * sn.den_hard[i])
            sn.den_soft[i] > 0f0 && (_tr_fmsvol(c, sp, sn.dbh[i], sn.height[i], sn.htcur_soft[i]); vs = vol(i, sn.htcur_soft[i]) * sn.den_soft[i])
            f = v2t[sp] / 2000f0; sn.dbh[i] <= 3f0 ? (t1 += (vs + vh) * f) : (t2 += (vs + vh) * f)
            trf(c, "(' FMDOUT: I=',I5,' DENIH,HTIH,SNVIH=',3F10.3,' DENIS,HTIS,SNVIS=',3F10.3,' KSP=',I3/T18,'V2T=',F6.3,' TOTSNG(1&2)=',2F10.4)",
                i, sn.den_hard[i], sn.htcur[i], vh, sn.den_soft[i], sn.htcur_soft[i], vs, sp, f, t1, t2)
        end
        a = fs.cwd2b; b = fs.cwd2b2
        for isz in 0:3, idc in 1:4, itm in 1:60
            t1 += _FM_P2T * (a[idc, isz + 1, itm] + b[idc, isz + 1, itm])
            0 < isz < 3 && (t2 += _FM_P2T * (a[idc, isz + 4, itm] + b[idc, isz + 4, itm]))
            trf(c, "(' FMDOUT: ISZ,IDC,ITM=',3I3,' CWD2B=',F10.2,' CWD2B2=',F10.2,' TOTSNG(1&2)=',2F10.4)", isz, idc, itm, a[idc, isz + 1, itm], b[idc, isz + 1, itm], t1, t2)
        end
        for i in 1:t.n
            sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
            _tr_fmsvol(c, sp, d, h; dead = false)
            trf(c, "(' FMDOUT (LIVE): I=',I5,' FMPROB=',F10.3,' ISP=',I3,' D,H,VT=',3F10.3)", i, t.tpa[i], sp, d, h, _fmsvl2_live_total(c, i, sp, d, h))
        end
        v isa Union{BritishColumbia,Ontario} || _tr_fmdout_list(c, iyr)
    elseif vo                                                               # fmdout.f:120-134, :221-233
        for i in eachindex(sn.sp); _tr_snag_vol(c, i; hardfirst = true); end
        for i in 1:t.n; _tr_fmsvol(c, Int(t.species[i]), t.dbh[i], t.height[i]; dead = false, own = false); end
    end
    if dc
        trf(c, "(' ENTERING FMCRBOUT CYCLE = ',I2)", ic); trf(c, "(' FMDOUT: IDCRPT=',I5,' JROUT=',I3)", _tr_id(c, :carb), _TR_JROUT)
    end
    if dc || vo || dbg(c, "FMCBIO")
        for i in 1:t.n
            _tr_fmcbio(c)
            c.control.carbon_method == 1 || !(dc || vo) || _tr_fmsvol(c, Int(t.species[i]), t.dbh[i], t.height[i]; merch = _ffe_lvwest(v), dead = false, own = dc)
        end
    end
    return
end
function _tr_fmdout_list(c, iyr::Int)
    fs = c.fire; b = fmdout_bio(c); cw = fs.cwd; u = fs.user
    c35(j, k) = (x = 0f0; for l in 1:4; x += cw[j, k, l]; end; x)
    l12 = c35(6, 1) + c35(6, 2) + c35(7, 1) + c35(7, 2) + c35(8, 1) + c35(8, 2) + c35(9, 1) + c35(9, 2)
    sur = fs.flive[1] + fs.flive[2] + b.small2 + b.large2 + b.totduf + b.totlit
    std = b.totliv1 + b.totliv2 + b.totfol + b.totsng1 + b.totsng2
    con = 0f0
    for br in fs.burn_reports; br.year == iyr && (con = get(br, :totcon, 0f0)::Float32); end
    for j in 1:11; con += u.pburned[j]; end
    trf(c, "(' FMDOUT: DBSFUELS- TOTLIT,TOTDUF,SMALL2,LARGE2,','CWD(3,4,1,5),CWD(3,4,2,5),CWD(3,5,1,5),CWD(3,5,2,5),','LARGE12,FLIVE(1),FLIVE(2),TOTSUR,TOTSNG(1),TOTSNG(2),','TOTFOL,TOTLIV(1),TOTLIV(2),TOTSTD,TOTFUL,TOTCON,TONREM')")
    trl(c, b.totlit, b.totduf, b.small2, b.large2, c35(4, 1), c35(4, 2), c35(5, 1), c35(5, 2), l12, fs.flive[1], fs.flive[2], sur, b.totsng1, b.totsng2,
        b.totfol, b.totliv1, b.totliv2, std, std + sur, con, fs.tonrms + fs.tonrmh + fs.tonrmc)
    trl(c, " FMDOUT: AFTER DBSFUELS")
    return
end
_tr_east(v) = v isa Union{Southern,CentralStates,LakeStates,Northeast,Ontario}
# fmphotoval.f:2126-2357; a reference or code without a table entry leaves FOTOVAL = -1, FOTOVALS = 0
function _tr_fmphotoval(s, ref::Int, code::Int, photo)
    trf(s, "(' ENTERING FMPHOTOVAL CYCLE = ',I2)", dbg_icyc(s)); trf(s, "(' IN FMPHOTOVAL, FOTOREF=',I4,' FOTOCODE=',I4)", ref, code)
    h = photo === nothing ? ntuple(_ -> -1f0, 11) : photo[1]; o = photo === nothing ? ntuple(_ -> 0f0, 9) : photo[2]
    trf(s, "(1X,11F10.4)", (h[i] for i in 1:11)...); trf(s, "(1X,9F10.4)", (o[i] for i in 1:9)...)
    return
end

# ── FMSDIT, FMCROW, FMSCUT, FMKILL: traced in the pass itself ──────────────────────────────────────────────────────────
_tr_crowe(s)::Bool = (m = _mrep(s); m !== nothing && haskey(m.e, :tr_crowe))
_tr_crowe_own(s)::Bool = get(_mrep(s).e, :tr_crowe, false)                                  # FMCROWE's own DEBUG
_tr_fmsdit_head(s) = (dbg(s, "FMSDIT") && rpt(s, "(' ENTERING ROUTINE FMSDIT CYCLE = ',I2,' LFMON=',L2)", dbg_icyc(s), _tr_lfmon(s)); nothing)
# FMSADD(IY(1)-IFIX(FINTM),3) of the first cycle (fmsdit.f:135): FVSjl books the input snags when the run is set up; written from a copy of then
function _tr_fmsdit_snags(s)
    e = _mrep_e(s); c = pop!(e, :tr_seed, nothing); c === nothing && return
    (dbg(s, "FMSADD") || dbg(s, "FMSCRO") || dbg(s, "FMSNGDK") || dbg(s, "FMCBIO")) || return
    dbg_icyc!(c, dbg_icyc(s)); _mrep(c).out = IOBuffer(); _mrep(c).e[:trace] = _mrep(c).out
    _tr_fmsadd_head(c, Int(current_cycle_year(c)) - unsafe_trunc(Int, c.control.growth_fintm), 3)
    ffe_seed_input_snags!(c)
    print(_mrep(s).out, String(take!(_mrep(c).out)))
    return
end
# {v}/fmcrow.f, fmcrowe.f
function _tr_fmcrow_head(s)::Bool
    d = dbg(s, "FMCROW"); d && rpt(s, "(' ENTERING FMCROW CYCLE = ',I2,' ITRN=',I5)", dbg_icyc(s), s.trees.n)
    return d || dbg(s, "FMCROWE") || _tr_vol_on(s)
end
_tr_ls_spi(s, sp::Int) = Int(coef_col(s.coef, :ls_spi)[sp])
function _tr_fmcrow(s, i::Int, hp::Float32)
    t = s.trees; v = s.variant; m = _mrep(s); sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]; dc = dbg(s, "FMCROW")
    nc = v isa Union{CentralStates,Northeast}
    dc && nc && rpt(s, "(' FMCROW ISP(I) = ',I2,' SPI=',I5)", sp, _tr_ls_spi(s, sp))
    xv = tr_real(s) do
        ce = dbg(s, "FMCROWE")
        if (ce || _tr_vol_on(s)) && _ffe_uses_fmcrowe(s, sp)
            ce && trf(s, "(' ENTERING FMCROWE')"); m.e[:tr_crowe] = ce
        end
        r = crown_biomass(s, sp, d, h, Int(abs(t.crown_pct[i])); hp = hp)
        delete!(m.e, :tr_crowe)
        r
    end
    if dc
        for j in 0:5; rptl(s, "I=", i, " size=", j, " CROWNW=", xv[j + 1]); end
        if nc
            rpt(s, "(' FMCROW DBH = ',F5.1,' CROWNW=',6F10.4)", d, xv...)
            rpt(s, "(' FMCROW SUM OF CROWNW=',F10.4)", xv[1] + xv[2] + xv[3] + xv[4] + xv[5] + xv[6])
        elseif v isa SouthCentralOregon
            c = 0f0; for j in 1:6; c = xv[j] + c; end
            rptl(s, "ISP=", sp, " D=", d, " CRTOT=", c)
        end
    end
    return xv
end
# fmscut.f:53-168; TONRMH follows from the routine itself
function _tr_fmscut(s)
    d = dbg(s, "FMSCUT"); lf = _tr_lfmon(s)
    d && rpt(s, "(' ENTERING FMSCUT CYCLE = ',I2,' LFMON=',L2)", dbg_icyc(s), lf)
    lf || return
    t = s.trees; fs = s.fire; acc = fs.cut_acc; bc = s.variant isa BritishColumbia
    fmsvl(i) = _tr_fmsvol(s, Int(t.species[i]), t.dbh[i], t.height[i]; merch = false, dead = false, own = d)
    vo = _tr_vol_on(s)
    tr_real(s) do
        (d || vo || dbg(s, "FMCBIO")) && for i in 1:t.n
            d || vo || (_tr_fmcbio(s); continue)
            wk3, ssng, dsng, _, _ = get(acc, i, (0f0, 0f0, 0f0, 0f0, 0f0)); sp = Int(t.species[i])
            d && _tr_fmssee(s, i, sp, t.dbh[i], t.height[i], ssng, 0)
            dsng > 0f0 && _tr_fmsvol(s, sp, t.dbh[i], t.height[i]; own = false)                      # CWD3, fmcwd.f:285
            fmsvl(i); _tr_fmcbio(s)
            (s.control.carbon_method == 1 || !((wk3 - ssng) - dsng > 0f0)) || _tr_fmsvol(s, sp, t.dbh[i], t.height[i]; merch = _ffe_lvwest(s.variant), dead = false, own = d)
        end
        yr = Int(current_cycle_year(s)); _tr_fmsadd_head(s, yr, 2)
        recs = [i for i in 1:t.n if haskey(acc, i) && acc[i][2] > 0f0]
        if !isempty(recs) && (dbg(s, "FMSADD") || dbg(s, "FMSCRO") || dbg(s, "FMSNGDK") || dbg(s, "FMCBIO"))
            tr_sub(s) do c
                its = [(Int(t.species[i]), t.dbh[i], t.height[i], t.height[i], t.height[i], acc[i][2], -1f0) for i in recs]
                fmsadd_bin!(c, its, yr; ityp = 2, bolefn = _r6_snag_bolefn(c), idx = recs, firkil = zeros(Float32, t.n),
                            scro = (k, i, den) -> _tr_fmscro(c, i, its[k][1], its[k][2], _tr_crownw(s, i), _tr_oldcrw(t, i), den, yr, 2; x = _tr_lift(s, i)))
            end
        end
        (d || vo) && for i in 1:t.n; fmsvl(i); end
    end
    return
end
# fmscro.f:81-89: the crown lift X since FMOLDC
function _tr_lift(s, i::Int)::Float32
    t = s.trees; o = t.fm_oldcrl[i]; h = t.height[i]
    y = Float32(cycle_year_at(s.control, Int(s.control.cycle) + 1) - current_cycle_year(s))
    r = (h - h * Float32(Int(abs(t.crown_pct[i]))) / 100f0) - (t.fm_oldht[i] - o)
    return o > 0f0 && r > 0f0 ? (r / o) / y : 0f0
end
# fmkill.f:42-97. FMICR is FMMAIN's: the fire's, else the crown ratio itself.
function _tr_fmkill_head(s)
    rpt(s, "(' ENTERING FMKILL CYCLE = ',I2,' LFMON=',L2)", dbg_icyc(s), _tr_lfmon(s))
end
_tr_fmkill1(s, x...) = dbg(s, "FMKILL") ? tr_sec(() -> _tr_fmkill1!(s, x...), s, :fmkill1) : nothing
function _tr_fmkill1!(s, prob, wk2, firkil, fmicr)
    t = s.trees; _tr_fmkill_head(s); delete!(_mrep(s).e, :tr_fmicr)
    for i in 1:min(t.n, length(prob))
        icr = Int(t.crown_pct[i]); fk = i <= length(firkil) ? firkil[i] : 0f0; fm = i <= length(fmicr) ? Int(fmicr[i]) : abs(icr)
        rpt(s, "(' IN FMKILL(1), I=',I4,' PROB=',F10.4,' FIRKIL=',F10.4,' WK2=',F10.4,' FMICR=',I3,' ICR=',I3)", i, prob[i], fk, wk2[i], fm, icr)
        f = max(fm, 1); f < abs(icr) || continue
        get!(() -> Dict{Int,Int}(), _mrep(s).e, :tr_fmicr)[i] = f            # FMKILL(2) finds this crown; FVSjl shortens it later
        rpt(s, "(' IN FMKILL CROWN CHANGED, I=',I4,' FMICR=',I3,' ICR=',I3)", i, f, -f)
    end
    return
end
# RDRDEL's TREDEL (gradd.f:131) moves record `ir` to `iv` between the two calls: PROB and the crown that FMKILL(1) has set go with it.
function _tr_fmkill_move!(s, iv::Int, ir::Int)
    e = _mrep(s).e; p = get(e, :tr_prob, nothing); ch = get(e, :tr_fmicr, nothing)
    p === nothing || max(iv, ir) > length(p::Vector{Float32}) || (p[iv] = p[ir])
    ch === nothing || (haskey(ch::Dict{Int,Int}, ir) ? (ch[iv] = ch[ir]) : delete!(ch, iv))
    return
end
# The booking of the period's snags with the text of FMKILL(1) (not in a fire cycle: it has gone before) and FMKILL(2).
function _tr_fmkill_book!(s, basis, n::Int, firkil, yr, yrdead)
    m = _mrep(s); inm = pop!(m.e, :tr_morts, false)::Bool; t = s.trees
    return tr_sec(s, :fmkill2) do
        prob = firkil === nothing && !inm ? get(m.e, :tr_prob, t.tpa) : inm ? t.tpa : get(m.e, :tr_prob, t.tpa)
        w1 = pop!(m.e, :tr_wk2, basis)::AbstractVector{Float32}; length(w1) < min(t.n, length(prob)) && (w1 = basis)
        firkil === nothing && _tr_fmkill1(s, prob, w1, Float32[], Int32[])
        d = dbg(s, "FMKILL")
        if d
            _tr_fmkill_head(s); ch = get(m.e, :tr_fmicr, Dict{Int,Int}())::Dict{Int,Int}
            for i in 1:n
                fk = firkil === nothing ? 0f0 : firkil[i]; icr = Int(t.crown_pct[i]); byp = s.fire.crown_bypass
                fm = length(byp) >= i && byp[i] != 0 ? Int(byp[i]) : max(abs(icr), 1); length(byp) >= i && byp[i] != 0 && (icr = -Int(byp[i]))
                haskey(ch, i) && (fm = ch[i]; icr = -fm)
                w = max(basis[i], length(t.mort_pa) >= i && firkil !== nothing ? t.mort_pa[i] : basis[i])
                rpt(s, "(' IN FMKILL(2), I=',I4,' PROB=',F10.4,' FIRKIL=',F10.4,' WK2=',F10.4,' FMICR=',I3,' ICR=',I3)", i, prob[i], fk, w, fm, icr)
                tr_real(() -> basis[i] > 0f0 && _tr_fmssee(s, i, Int(t.species[i]), t.dbh[i], t.height[i], basis[i], 1), s)
            end
        end
        tr_real(s) do
            _tr_fmsadd_head(s, yrdead, 4)
            _book_mortality_snags!(s, basis, n, firkil, yr, yrdead)
        end
    end
end
# a stand without the fire model: FMKILL writes its two heads only; without trees also the head of FMSADD (fmkill.f:129-143)
function _tr_fmkill_idle(s, book::Bool)
    m = _mrep(s); m === nothing && return
    delete!(m.e, :tr_morts)
    on = _tr_lfmon(s); on && (s.trees.n > 0 || !book) && return               # else `_tr_fmkill_book!`
    dbg(s, "FMKILL") && for k in (:fmkill1, :fmkill2); tr_sec(() -> _tr_fmkill_head(s), s, k); end
    on && tr_sec(() -> tr_real(() -> _tr_fmsadd_head(s, Int(cycle_year_at(s.control, Int(s.control.cycle) + 1)) - 1, 4), s), s, :fmkill2)
    return
end
