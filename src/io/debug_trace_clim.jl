# =============================================================================
# debug_trace_clim.jl — DEBUG trace of Climate-FVS: CLGMULT, CLMAXDEN, CLMORTS, CLAUESTB (clim/base, metric/clim) and CLCWD.
# The formats have no carriage-control blank: the text starts in column 1. Each value is computed here as the routine does.
# =============================================================================
_tr_clim_on(s) = s.climate !== nothing && s.climate.active
_tr_col(c, sp::Int) = something(findfirst(==(c.plant_symbols[sp]), c.data.labels), 0)                  # INDXSPECIES
_tr_ix(c, k...) = map(x -> Int(get(c.indices, x, 0)), k)
_tr_at(c, col::Int, yr) = algslp(yr, c.data.years, view(c.data.attrs, :, col))
_tr_jsp2(s, sp::Int) = rpad(_jsp(s.coef, sp), 2)[1:2]

# clgmult.f:32-259; `wk4` is TREEMULT, nothing after the early return of :67
function _tr_clgmult(s, ty::Float32, wk4)
    (climate_extension_linked(s.variant) && dbg(s, "CLGMULT")) || return
    on = _tr_clim_on(s); rpt(s, "('IN CLGMULT, LCLIMATE=',L2)", on); on || return
    c = s.climate; t = s.trees; cd = c.data; ns = length(c.plant_symbols)
    mt, ma, d5, gs, d1, mm, d0, ps = _tr_ix(c, :mtcm, :mat, :dd5, :gsp, :d100, :mmin, :dd0, :pSite)
    rpt(s, "('IN CLGMULT, ICYC,IY(ICYC)=',2I5,' IXMTCM,','IXDD5,IXMAT=',3I4,' IXGSP,IXD100,IXMMIN,IXDD0,IXPSITE=',5I4)",
        dbg_icyc(s), _tr_iy(s, dbg_icyc(s)), mt, ma, d5, gs, d1, mm, d0, ps)
    (mt * d5 * ma * gs * d1 * mm * d0 == 0 || wk4 === nothing) && return
    y0 = Float32(_tr_iy(s, 1)); smi(y) = _tr_at(c, d5, y) / _tr_at(c, gs, y)
    p0 = ps == 0 ? 1f0 : _tr_at(c, ps, y0); p1 = ps == 0 ? 1f0 : _tr_at(c, ps, ty); xg = ps == 0 ? 1f0 : clim_xgsite(p1, p0)
    rpt(s, "('IN CLGMULT,MTCM_INVYR,D100_INVYR,MMIN_INVYR,',' SMI_INVYR=',4F10.4,'PSITE_INVYR,NOW,XGSITE=',3F10.4)",
        _tr_at(c, mt, y0), _tr_at(c, d1, y0), _tr_at(c, mm, y0), smi(y0), p0, p1, xg)
    vs = ones(Float32, ns); via = ones(Float32, ns)
    for sp in 1:ns
        _tr_col(c, sp) > 0 || continue
        via[sp], vs[sp] = species_vscore(cd, c.plant_symbols[sp], ty)
        rpt(s, "('IN CLGMULT, SP=',A2,' VSCORE= ',F13.5)", _tr_jsp2(s, sp), vs[sp])
    end
    w = zeros(Float32, ns)
    for i in 1:t.n
        sp = Int(t.species[i]); by = ty - t.birth_age[i]
        xdf = leites_xdf(_tr_at(c, mt, ty), _tr_at(c, mt, by)); xwl = leites_xwl(_tr_at(c, mm, ty), _tr_at(c, mm, by), _tr_at(c, d0, by))
        xpp = leites_xpp(smi(ty), smi(by), _tr_at(c, d1, by)); xr = clim_xrelgr(c.plant_symbols[sp], xdf, xpp, xwl)
        p, tm = clim_treemult(xg, xr, vs[sp], c.growmult[sp])
        rpt(s, "('IN CLGMULT, I=',I5,' SP=',A2,' BIRTHYR=',F7.1,' XDF=',F8.3,' XPP=',F8.3,' XWL=',F8.3,' PS=',F8.3,' XRELGR=',F8.3,' TREEMULT=',F8.3)",
            i, _tr_jsp2(s, sp), by, xdf, xpp, xwl, p, xr, tm)
        w[sp] += t.dbh[i] * t.dbh[i] * t.tpa[i]
    end
    for sp in 1:ns
        rpt(s, "('IN CLGMULT, I=',I5,' SP=',A2,' SPVIAB=',F7.3,' SPSITGM=',F9.3,' SPGMULT=',F9.3,' SPWTS=',F13.2)",
            sp, _tr_jsp2(s, sp), via[sp], fpow(xg, c.growmult[sp]), c.spgmult[sp], w[sp])
    end
    return
end

# clmaxden.f:33, :128 (`r` = MAXFIRST, MAXCURR, FIRSTYRSCORE, CURRENTSCORE, XX). FVSjl asks for the multiplier at other places and
# less often than SDICAL is called, so only the calls of its trace (`dbg_sdical!`) write these lines.
_tr_clmaxden_on(s)::Bool = dbg(s, "CLMAXDEN") && get(_mrep(s).e, :tr_sdical, false)::Bool
_tr_clmaxden_head(s, icyc::Int, xmax::Float32) = (_tr_clmaxden_on(s) && rpt(s, "('IN CLMAXDEN, ICYC=',I2,' INITIAL XMAX=',F10.4)", icyc, xmax); nothing)
_tr_clmaxden_end(s, r, xmax::Float32) =
    (_tr_clmaxden_on(s) && rpt(s, "('LEAVING CLMAXDEN, MAXFIRST, MAXCURR=',2E14.7,' FIRSTYRSCORE,CURRENTSCORE=',2E14.7,' XX=',F10.4,' ADJUSTED XMAX=',F10.4)", r..., xmax); nothing)

# clmorts.f:31; and :70-255, called with the kill of MORTS in `killed` (WK2)
function _tr_clmorts_off(s)
    (climate_extension_linked(s.variant) && dbg(s, "CLMORTS")) || return
    _tr_clim_on(s) || rpt(s, "('IN CLMORTS, LCLIMATE=',L2,' ICYC=',I3)", false)
    return
end
function _tr_clmorts(s, killed, ty::Float32, fi::Float32)
    dbg(s, "CLMORTS") || return
    c = s.climate; t = s.trees; cd = c.data; ns = length(c.plant_symbols)
    rpt(s, "('IN CLMORTS, LCLIMATE=',L2,' ICYC=',I3)", true)
    j2(sp) = _tr_jsp2(s, sp)
    if dbg_icyc(s) == 1
        for sp in 1:ns
            _tr_col(c, sp) == 0 || rpt(s, "('IN MORTS, I=',I3,' SP=',A2,' SPCALIB=',F10.4)", sp, j2(sp), c.spcalib[sp])
        end
    end
    fy = zeros(Float32, ns)
    for sp in 1:ns
        _tr_col(c, sp) == 0 && continue
        xv, _ = species_vscore(cd, c.plant_symbols[sp], ty); m = c.mortmult[sp]
        x = clim_survival_cal(xv, c.spcalib[sp]); sm, fy[sp] = clim_mort_rates(x, fi, m)
        xf = x > 1f-5 ? clamp(fpow(fexp(flog(x) / 10f0), fi), 0f0, 1f0) : 0f0
        rpt(s, "('IN CLMORTS, THISYR=',I5,' I=',I3,1X,A3,' XVia=',2F10.4,' CLMRTMLT1&2=',2F10.4,' MORT=',2F10.4)",
            trunc(Int, ty), sp, j2(sp), xv, xf, m, c.mortmult2[sp], sm, fy[sp])
    end
    de = _tr_ix(c, :DEmtwm, :DEmtcm, :DEdd5, :DEsdi, :DEdd0, :DEpdd5); cl = _tr_ix(c, :mtwm, :mtcm, :dd5, :dd0, :map, :gsp, :gsdd5)
    ld = all(>(0), de) && all(>(0), cl)
    rpt(s, "('IN CLMORTS, LDMORT=',L2,13I3)", ld, de..., cl...)
    A(k, y) = _tr_at(c, cl[k], y)
    met(y) = (d5 = A(3, y); (A(1, y), A(2, y), d5, sqrt(A(7, y)) / A(6, y), A(4, y), A(5, y) * d5 / 1000f0))
    ct = ld ? met(ty) : _TR_ZERO6
    ld && rpt(s, "('IN CLMORTS, CTHISYR=',6F13.5)", ct...)
    by = 0f0
    for i in 1:t.n
        sp = Int(t.species[i]); dm = 0f0; pr = t.tpa[i]; cb = _TR_ZERO6; dtv = _TR_ZERO6
        if ld
            by = ty - t.birth_age[i]; cb = met(by)
            dtv = ntuple(k -> (e = cd.attrs[1, de[k]]; e > 0f0 ? (ct[k] - cb[k]) / e : 1f0), 6)
            dm = clamp((dtv[1] + dtv[2] + dtv[3] + dtv[4] + dtv[5] + dtv[6]) / 6f0 - 1.1f0, 0f0, 5.9f0)
            v = 1f0 - 0.9f0 * (1f0 - fexp(-fpow(dm, 2.5f0)))
            v = v > 1f-5 ? clamp(fpow(fexp(flog(v) / 10f0), fi), 0f0, 1f0) : 0f0
            dm = (1f0 - v) * c.mortmult2[sp]
        end
        x = (pr - killed[i] <= 1f-10 || pr < 1f-10) ? 1f0 : killed[i] / pr
        rpt(s, "('IN CLMORTS, I=',I4,' SP=',A3,' BIRTHYR=',F6.0,' FVSmort=',F10.4,' FYRMORT=',F10.4,' DMORT=',F10.4,' LDMORT=',L2,' WK2=',F10.5,' PROB=',F10.5)",
            i, j2(sp), by, x, fy[sp], dm, ld, killed[i], pr)
        ld && rpt(s, "('IN CLMORTS, CBIRTH =',6F13.5/'IN CLMORTS, CTHISYR=',6F13.5/'IN CLMORTS, DTV    =',6F13.5)", cb..., ct..., dtv...)
    end
    return
end

# clauestb.f:48-238, from the density and species mix the routine itself reads
function _tr_clauestb(s, icyc::Int, fint::Real)
    (climate_extension_linked(s.variant) && dbg(s, "CLAUESTB") && _tr_clim_on(s)) || return
    c = s.climate; t = s.trees; cd = c.data; ns = length(c.plant_symbols)
    clim_acts!(s, 2802)
    rpt(s, "('IN CLAUESTB, LCLIMATE,LAESTB=',2L2,' ICYC=',I3)", true, c.laestb, icyc)
    dbg_sdical!(s, 0)                                                        # clauestb.f:53
    xmax = clim_sdical_xmax(s, stand_sdimax(s), fint; icyc = icyc)
    tmax = (xmax / 0.02483133f0) * fpow(max(5f0, stand_qmd(s)), -1.605f0); tprob = stand_tprob(s)
    pt = tmax > 1f0 ? clamp(2f0 - 4f0 * (tprob / tmax), 0f0, 1f0) : 1f0
    rpt(s, "('IN CLAUESTB, TPROB,PTREES,TMAXTRS,AESNTREES=',4F12.5,' NESPECIES=',I3)", tprob, pt, tmax, c.aesntrees, c.nespecies)
    ty = Float32(current_cycle_year(s)) + Float32(fint) / 2f0; pot = zeros(Float32, ns); order = Vector{Int32}(undef, ns); nspec = 0
    if pt * c.aesntrees > 0f0
        for sp in 1:ns
            k = _tr_col(c, sp); k > 0 && (pot[sp] = species_vscore(cd, c.plant_symbols[sp], ty)[1])
            rpt(s, "('IN CLAUESTB, SP,INDXSPECIES,POTESTAB(I)=',I4,1X,A2,I3,F10.3)", sp, _tr_jsp2(s, sp), k, pot[sp])
        end
        _rdpsrt!(pot, order)
        for sp in order; pot[sp] < 0.4f0 && break; nspec += 1; end
    end
    rpt(s, "('IN CLAUESTB, NSPEC=',I3)", nspec)
    if nspec > 0
        nspec = min(nspec, Int(c.nespecies)); top = order[1:nspec]
        for sp in top; pot[sp] = clamp(-1f0 + 2.5f0 * pot[sp], 0f0, 1f0); end
        p1 = pot[top[1]]; add = p1 > 0.8f0 ? c.aesntrees : c.aesntrees * p1
        rpt(s, "('IN CLAUESTB, MAX POTESTAB=',F7.3,' SP=',A2,' TTOADD=',F10.3,' NSPEC=',I2,' NESPECIES=',I2)", p1, _tr_jsp2(s, Int(top[1])), add, nspec, c.nespecies)
        x = 0f0; for sp in top; x += pot[sp]; end
        x > 0.001f0 || (nspec = 0)
        for sp in top; (y = pt * add * (pot[sp] / x); pot[sp] = y <= 1f0 ? 0f0 : y); end
    end
    stop = tprob > tmax * c.aestock * 0.01f0
    rpt(s, "('IN CLAUESTB: TPROB,TMAXTRS,AESTOCK=',3F12.5,' WILL RETURN=',L2,' JCLREF=',I3)", tprob, tmax, c.aestock, stop, _tr_clim_jclref(s))
    (c.laestb && !stop) || return
    for i in 1:nspec
        sp = Int(order[i])
        if pot[sp] > 0f0
            rpt(s, "('IN CLAUESTB, I=',I2,' KODE=',I2,' PRMS=',6F8.3)", i, 0, Float32(sp), pot[sp], 100f0, 0f0, 0f0, 0f0)
        else
            rpt(s, "('IN CLAUESTB, TOO FEW: I=',I2,'ISPINDX(I)=',I2)", i, sp)
        end
    end
    return
end
# JCLREF: -1 without CLIMREPT, 0 until the first report, then its number
_tr_clim_jclref(s) = mr_climrept(s) ? _tr_id(s, :clim) : -1
# Run `f` without any DEBUG text
function tr_quiet(f, s)
    m = _mrep(s); (m === nothing || !dbg_any(s)) && return f()
    d = m.dbstk; m.dbstk = nothing
    try
        return f()
    finally
        m.dbstk = d
    end
end
