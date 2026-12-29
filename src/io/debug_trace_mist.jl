# =============================================================================
# debug_trace_mist.jl — DEBUG trace of the dwarf mistletoe model (mistoe/, canada/newmist, metric/newmist).
#
# MISTOE and what it calls are run by FVSjl at the seams of simulate.jl, all of them on the cycle's step :mistoe. MISINT's lines cannot
# appear: INITRE calls it right after GRINIT, whose DBINIT has just emptied the list of names (vbase/initre.f:179, :190).
# =============================================================================

_tr_mis(s)::Bool = dbg_any(s) && _dm_report_variant(s.variant)       # the variants that link mistoe/ (the others have exmist.f)

# misin.f:120 and :578
function _tr_misin(s, enter::Bool)
    (_tr_mis(s) && dbg(s, "MISIN", 0)) || return
    p = s.plot
    enter && !s.control.habtyp_done && (_mrep(s).e[:misin_itype] = p.rd_itype3 ? 3 : p.spctrn_itype > 0 ? Int(p.spctrn_itype) : _grinit_itype(s.variant))
    enter ? rpt(s, "(' Begin MISIN: Cycle, ITYPE = ',I5,A)", 0, "\x03"^5) :
        rpt(s, s.variant isa BritishColumbia ? "(' End MISIN: Cycle = ',I5)" : "('End MISIN: Cycle = ',I5)", 0)
end
"ITYPE before the first HABTYP ({v}/grinit.f; e.g. em/grinit.f:214)."
_grinit_itype(v)::Int = v isa EasternMontana ? 29 : v isa Kootenai ? 17 : v isa Union{InlandEmpire,CentralIdaho,BritishColumbia} ? 4 : 0
# ITYPE of that line: HABTYP has set it from the stand record that came before the card; here it is known after SITSET (BC: 4 of grinit.f, BECSET comes later)
function _tr_misin_itype(s)
    m = _mrep(s); (_tr_mis(s) && dbg(s, "MISIN", 0)) || return
    v = s.variant; p = s.plot
    k0 = pop!(m.e, :misin_itype, nothing)
    k = k0 !== nothing ? k0 : v isa BritishColumbia ? 4 : v isa CentralIdaho ? ci_itype(p, false) : v isa BlueMountains ? bm_cur_itype(p) : cur_itype(p)
    o = m.sec === nothing ? m.out : m.sec.base
    x = replace(String(take!(o)), "\x03"^5 => lpad(k, 5)); write(o, x)
    return
end

# DAMPRO (base/dampro.f) at PROCESS, before NOTRE: MISDAM, then RDDAM, for the live and then the dead records
function _tr_dampro(s)
    v = s.variant
    mi = _tr_mis(s) && s.control.misflg && dbg(s, "MISDAM"); rd = _tr_rddam_begin(s)
    bm = s.control.ev_x.ppe !== nothing && v isa BlueMountains && dbg(s, "BMDAM")      # the beetle is linked in the landscape program only
    (mi || rd !== nothing || bm) || return
    t = s.trees; mx = variant_maxtre(v)
    for i in Iterators.flatten((1:t.n, t.n+Int(t.ndead):-1:t.n+1))
        ii = i <= t.n ? i : mx + 1 - (i - t.n)
        mi && rpt(s, "(' MISDAM: Cycle = ',I5,'  IMIST(',I4,')= ',I2)", dbg_icyc(s), ii, _tr_misdam(ntuple(j -> Int(t.damage[j, i]), 6), v isa BritishColumbia))
        rd === nothing || _tr_rddam(s, rd, i, ii)
        bm && rptl(s, " ** IN BMDAM")                                                          # bmdam.f:64
    end
    return
end
# misdam.f:58-98; canada/newmist/misdam.f knows the codes 30-34 only
function _tr_misdam(ic, bc::Bool)::Int
    r = 0
    for j in 1:2:5
        if 30 <= ic[j] <= 34
            r = clamp(ic[j+1], 0, 6)
        elseif !bc && ic[j] in _DM_FIA_CODES
            r = 1 <= ic[j+1] <= 6 ? ic[j+1] : 3
        end
    end
    return r
end

# miscnt.f, from CRATET when the stand has trees
function _tr_miscnt(s)
    (_tr_mis(s) && s.trees.n > 0 && dbg(s, "MISCNT")) || return
    rpt(s, "(' Begin MISCNT: Cycle = ',I5)", dbg_icyc(s)); rpt(s, "(' End MISCNT: Cycle = ',I5)", dbg_icyc(s))
end

# miscpf.f, from CUTS (cuts.f:423)
function _tr_miscpf(s)
    (_tr_mis(s) && dbg(s, "MISCPF")) || return
    e = _mrep(s).e; get(e, :tr_miscpf, -1) == dbg_icyc(s) && return
    e[:tr_miscpf] = dbg_icyc(s)
    rpt(s, "(' Begin MISCPF: Cycle = ',I5)", dbg_icyc(s))
    rpt(s, "(' Species/DMR ', 6I10)", 1:6)
    p = s.control.prfmst
    for sp in 1:nspecies(s.variant); rpt(s, "(I5, 9X, 6F10.2)", sp, sp <= size(p, 1) ? Float32[p[sp, k] for k in 1:6] : zeros(Float32, 6)); end
    rpt(s, "(' End MISCPF: Cycle = ',I5)", dbg_icyc(s))
end

# misdgf.f, for each record in DGDRIV (BC: also per source tree in DMTREG); the value goes through
@inline _tr_mdg(s, i::Integer, m::Float32)::Float32 = (dbg_any(s) && _tr_misdgf(s, Int(i), m); m)
function _tr_misdgf(s, i::Int, m::Float32)
    (_tr_mis(s) && dbg(s, "MISDGF")) || return
    ic = dbg_icyc(s); t = s.trees; q = get(_mrep(s).e, :mdg_hold, nothing)
    q === nothing || return push!(get!(() -> Float32[], q::Dict{Int,Vector{Float32}}, i), m)
    rpt(s, "(' Begin MISDGF: Cycle = ',I5)", ic)
    rpt(s, "(' End MISDGF: Cycle, Tree record, IMIST, SPC, MISDGF = ',I5,I7,I3,I5,F6.2)", ic, i, t.dmr[i], t.species[i], m)
end
# mishgf.f, for each record in HTGF. MISCYC(2,ICYC) is false at the first call of a cycle only. With HTGF traced too its
# loop follows IND1 and the lines go out at once; else they are kept and written in that order (`_tr_mishgf_end`).
function _tr_mishgf(s, i::Int, m::Float32)
    (_tr_mis(s) && dbg(s, "MISHGF")) || return
    _mrep(s).e[:tr_mishgf_i] = i
    dbg(s, "HTGF") && !(s.variant isa OregonCoast) ? _tr_mishgf1(s, i, m) : push!(get!(() -> Tuple{Int,Float32}[], _mrep(s).e, :tr_mishgf_l)::Vector{Tuple{Int,Float32}}, (i, m))
    return
end
function _tr_mishgf1(s, i::Int, m::Float32)
    ic = dbg_icyc(s); t = s.trees; e = _mrep(s).e
    rpt(s, "(' Begin MISHGF: Cycle = ',I5,' MISCYC = ',L)", ic, get(e, :tr_mishgf, -1) == ic); e[:tr_mishgf] = ic
    rpt(s, "(' End MISHGF: Cycle, Tree record, IMIST, SPC, MISHGF = ',I5,I7,I3,I5,F6.2)", ic, i, t.dmr[i], t.species[i], m)
end
"OC grows its records in one loop of DGDRIV: the lines of record `i`, kept there, behind its lines of HTGF (oc/htgf.f:266)."
function _tr_mishgf_of!(s, i::Int)
    l = get(_mrep(s).e, :tr_mishgf_l, nothing); l === nothing && return
    k = findfirst(x -> x[1] == i, l::Vector{Tuple{Int,Float32}}); k === nothing && return
    _tr_mishgf1(s, l[k]...); deleteat!(l, k)
    return
end
"A record whose increment is 0 reaches MISHGF as well (ut/htgf.f and tt/htgf.f label 201, cr/htgf.f label 161)."
function _tr_mishgf0(s, i::Int)
    (_tr_mis(s) && pop!(_mrep(s).e, :tr_mishgf_i, 0) != i) && _tr_mishgf(s, i, _mis_hg_mult(s, i))
    return
end
function _tr_mishgf_end(s)
    l = pop!(_mrep(s).e, :tr_mishgf_l, nothing); l === nothing && return
    r = invperm_(_ind1_order(s), Int(s.trees.n))
    for (i, m) in sort!(l::Vector{Tuple{Int,Float32}}; by = x -> r[x[1]]); _tr_mishgf1(s, i, m); end
end
invperm_(o, n::Int) = (r = zeros(Int, n); for (k, i) in enumerate(o); r[i] = k; end; r)

# mistoe.f: first line, and all that follows the spread (MISINF is `f`; MISMRT if some species has mistletoe; last line)
_tr_mistoe(s) = _tr_mis(s) && dbg(s, "MISTOE") ? tr_sec(() -> rpt(s, "(' Begin MISTOE: Cycle = ',I5)", dbg_icyc(s)), s, :mistoe) : nothing
function _tr_misinf(f, s)
    ic = dbg_icyc(s); on = s.trees.n > 0
    return tr_sec(s, :mistoe) do
        d = dbg(s, "MISINF")
        d && on && rpt(s, "(' Begin MISINF: Cycle = ',I5)", ic)
        r = f()
        d && on && rpt(s, "(' End MISINF: Cycle = ',I5)", ic)
        on && s.control.dm_flag && _tr_mismrt(s, Float32(cycle_period_at(s.control, Int(s.control.cycle))), true)
        dbg(s, "MISTOE") && rpt(s, "(' End MISTOE: Cycle = ',I5)", ic)
        r
    end
end
# mismrt.f: PROB as it is before UPDATE
function _tr_mismrt(s, fint::Float32, mflag::Bool)
    dbg(s, "MISMRT") || return
    rpt(s, "(' Begin MISMRT: Cycle, length = ',I5,F5.1,L8)", dbg_icyc(s), fint, mflag)
    t = s.trees; n = 0; m1 = m2 = m3 = 0f0
    for i in _ind1_order(s)
        p = t.tpa[i]; dmr = Int(t.dmr[i]); (p <= 0f0 || dmr == 0) && continue
        w = p * _dm_mortality_rate(s, Int(t.species[i]), dmr, t.dbh[i], fint; report = !mflag)
        n += 1; m1 += w; m2 += t.cuft_vol[i]; m3 += w * t.cuft_vol[i]
    end
    rpt(s, "(' End MISMRT: Cycle, Count, dmmtpa, cfv, mrt =',I5,I5,3F10.2)", dbg_icyc(s), n, m1, m2, m3)
end

# misprt.f, called by FVS at the inventory (fvs.f:337) and after each cycle (:410)
function _tr_misprt(s, lstart::Bool)
    _tr_mis(s) || return
    ic = dbg_icyc(s); d = dbg(s, "MISPRT")
    d && rpt(s, "(' Begin MISPRT: Cycle, LSTART = ',I5,L8)", ic, lstart)
    d && rpt(s, "(' in MISPRT: Begin summary processing')")
    dbg(s, "MISMRT") && _dm_report_active(s) &&
        _tr_mismrt(s, lstart ? Float32(inventory_fint(s)) : Float32(cycle_period_at(s.control, Int(s.control.cycle) - 1)), false)
    d && rpt(s, "(' End MISPRT: Cycle = ',I5)", ic)
    return
end

# ── canada/newmist (BC) ──────────────────────────────────────────────────────────────────────────────────────────────
# misputz.f: MISPUTZ (a new record) goes on into its ENTRY MISPUT (TRIPLE, TREMOV, COMPRS)
function _tr_misput(s, z::Bool = false)
    (dbg_any(s) && s.variant isa BritishColumbia) || return
    ic = dbg_icyc(s)
    z && dbg(s, "MISPUTZ") && rpt(s, "(' Begin MISPUTZ: Cycle = ',I5)", ic)
    dbg(s, "MISPUT") || return
    rpt(s, "(' Begin MISPUT: Cycle = ',I5)", ic); rpt(s, "(' End MISPUT(Z): Cycle = ',I5)", ic)
end
# dmcw.f (ISPI, D, H, CL and BAREA are never set), dmshap.f, dmsum.f, in DMMTRX's order
function _tr_dmmtrx(s)
    dbg_any(s) || return
    ms = s.mistletoe; t = s.trees; n = t.n; ic = dbg_icyc(s)
    if dbg(s, "DMCW")
        rpt(s, "(/' **CALLING DMCW, CYCLE = ',I2 / '         I      ISPI','         D         H        CL     BAREA   DMTRCW')", ic)
        for i in 1:n; rpt(s, "(2I10,5F10.1)", i, 0, 0f0, 0f0, 0f0, 0f0, t.crown_width[i]); end
    end
    if dbg(s, "DMSHAP")
        rpt(s, "(/' **CALLING DMSHAP, CYCLE = ',I2/'    I  ISPI  DBH        HT        CR        CL       RAD','       TPA                          SCORE(J)              ','           IDMSHP')", ic)
        tpa = max(s.plot.total_tpa, s.plot.old_tpa)
        for i in 1:n
            g = Int(DM_MAPBC[Int(t.species[i])]); rad = t.crown_width[i] * 0.5f0; cr = Float32(t.crown_pct[i]) / 100f0; cl = cr * t.height[i]
            sc = ntuple(j -> DM_SHP_CONST[j, g] + DM_SHP_BCR[j, g]*cr + DM_SHP_BHT[j, g]*t.height[i] + DM_SHP_BCL[j, g]*cl +
                             DM_SHP_BRAD[j, g]*rad + DM_SHP_BDBH[j, g]*t.dbh[i] + DM_SHP_BTPA[j, g]*tpa, 5)
            rpt(s, "(I7,I3,F6.2,5F10.2,5F12.4,I5)", i, g, t.dbh[i], t.height[i], cr, cl, rad, tpa, sc..., ms.idmshp[i])
        end
    end
    dbg(s, "DMSU") || return                                                            # dmsum.f:101 hands DBCHK four characters
    rpt(s, "('      I  J     FRUST    ','TREVOL   CVOLUM    PAREA    TREAR    CAREA    BASE   UPLIM','  LOWLIM      H1      H2      Y1      Y1')")
    mscl = DM_FPM * DM_MESH
    for i in 1:n
        ht = t.height[i]; icr = Int(t.crown_pct[i]); itop = min(trunc(Int, ht / (mscl + 0.0001f0)) + 1, DM_MXHT)
        bot = ht - ht * Float32(icr) / 100f0; ibot = trunc(Int, bot / mscl) + 1; shp = Int(ms.idmshp[i]); hc = Float32(icr) * ht / 100f0
        base = shp == 1 || shp == 5 ? bot + hc / 2f0 : bot; c1 = mscl * ibot - 2f0 * mscl; c2 = c1 + mscl; j1 = itop + 1
        for j in ibot:itop
            j1 = shp == 3 ? j1 - 1 : j; c1 += mscl; c2 += mscl
            up = j == itop ? ht : min(ht, c2); lo = max(bot, c1); h1 = lo - base; h2 = up - lo
            (shp == 1 || shp == 5) && base >= lo && (h1 = base - up)
            rpt(s, "(I6, I3, F7.2, 5F10.2, 7F8.2)", i, j1, up, lo, h1, h2, base)
        end
    end
    return
end
# dmcycl.f:370-389, before the pools of crown third j of tree i move; :512-536, after
function _tr_dmcycl1(s, i, j, m, ns, ni, tv)
    rpt(s, "('DMCYCL-1: i= ',I4, ' j= ', I4, ' m= ', I4)", i, j, m)
    rpt(s, "('DMCYCL-2: NewSpr=',F10.6, ' NewInt= ', F10.6, ',            TVol= ', F10.6)", ns, ni, tv)
    rpt(s, "('DMCYCL-3: NewSpr=',F10.6, ' NewInt= ', F10.6, ',            TVol= ', F10.6)", ns, ni, tv)
    rpt(s, "('DMCYCL-4')")
end
function _tr_dmcycl2(s, new, xnow, x)
    rpt(s, "('DMCYCL-5; New= ', F10.6, ', xNow= ', F10.6)", new, xnow)
    rpt(s, "('DMCYCL-6; tf1= ', L6, ' tf2= ', L6)", false, false)
    rpt(s, "('DMCYCL-9; x= ', F10.6)", x)
end
