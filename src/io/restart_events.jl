# =============================================================================
# restart_events.jl — the event monitor in the restart file: FVSjl's expression trees ⇄ the operation codes of IEVCOD (base/algcmp.f, algevl.f).
#
# An expression is a list of codes in reverse Polish order that ends with 0: 1-16 the operators, 22-34 the functions of one argument, 101NN and up the
# functions with NN arguments, 101-799 and 500+i a variable (data/restart/evnames.txt; CTSTV5(i)), 900 a random number, 1000+k the constant PARMS(k).
# The constants lie at the end of PARMS and grow downwards (ITOPRM), the parameters of the activities at its start (IMPL).
# =============================================================================

const _EVNAMES = Ref{Union{Nothing,Dict{String,Int}}}(nothing)
_ev_names() = lock(_RST_LOCK) do
    _EVNAMES[] === nothing && (_EVNAMES[] = Dict{String,Int}(split(l)[1] => parse(Int, split(l)[2]) for l in eachline(joinpath(_RST_DIR, "evnames.txt")) if l[1] != '#'))
    _EVNAMES[]::Dict{String,Int}
end

"IEVCOD and the constants at the end of PARMS, as ALGCMP has left them (`EvCode`)."
function _w_codes!(c::FvsCommon, s::StandState)
    e = _ev_code!(s); p = c[:PARMS]; cod = c[:IEVCOD]
    for i in eachindex(cod); cod[i] = i <= length(e.cod) && e.cod[i] != _EVC_NONE ? e.cod[i] : 0; end
    for i in e.itoprm+1:length(p); p[i] = isnan(e.con[i]) ? 0f0 : e.con[i]; end
    setval!(c, :ICOD, e.icod); setval!(c, :ITOPRM, e.itoprm)
    return
end

"""
The other way, with the codes of the stand before behind them. Each expression gets the place it has in the file: the cards were compiled in an order of their own.
"""
function _r_codes!(c::FvsCommon, s::StandState, prev)
    e = _ev_code!(s); n = Int(val(c, :ICOD)) - 1; p = c[:PARMS]; top = Int(val(c, :ITOPRM))
    fill!(e.cod, _EVC_NONE); copyto!(e.cod, 1, c[:IEVCOD], 1, n); fill!(e.con, NaN32); copyto!(e.con, top + 1, p, top + 1, length(p) - top); e.icod = n + 1; e.itoprm = top
    prev === nothing || ev_carry!(s, prev)
    return
end
"The codes at `k`, with the 0 at their end."
_codes_at(c::FvsCommon, k::Int) = (j = k; while c[:IEVCOD][j] != 0; j += 1; end; Int.(view(c[:IEVCOD], k:j)))

"""
For each event of /OPCOM/ its place in `conditionals`, 0 for one whose expression EVCOMP has rejected: FVSjl does not keep that. It is found by the number of
activities in the groups; of several alike the last is taken for the rejected one.
"""
function _events_of(o::OpCom, q)::Vector{Int}
    n = Int(o.ievt) - 1; n == length(q) && return collect(1:n)
    shape(e) = [r[3] == 0 ? 0 : Int(r[3] - r[4]) + 1 for r in o.ievact if r[1] == e]
    r = zeros(Int, n); k = 1
    for e in 1:n
        k > length(q) && break
        (length(q) - k == n - e || shape(e) == [length(l.items) for l in q[k].legs]) && (r[e] = k; k += 1)
    end
    return r
end

"/OPCOM/ beyond what the activity store has (opcom.jl): the events, the expressions, the test variables."
function _w_events!(c::FvsCommon, s::StandState)
    x = s.control; o = _opcom(s); ex = x.ev_x; nm = _ev_names(); _w_codes!(c, s); at(n) = n isa EvLeft ? n.loc : haskey(o.codes, n) ? o.codes[n][1] : Int(val(c, :ICOD))
    # the events (IEVNTS) and their groups of activities (IEVACT)
    evc = _events_of(o, x.conditionals)
    for i in eachindex(evc)
        evc[i] == 0 && (c[:IEVNTS][i, 1] = val(c, :ICOD); c[:IEVNTS][i, 2] = _EV_NEVER; c[:IEVNTS][i, 3] = 0; continue)          # no codes: those of the next expression begin there
        e = x.conditionals[evc[i]]
        c[:IEVNTS][i, 1] = at(e.cond); c[:IEVNTS][i, 2] = e.posted; c[:IEVNTS][i, 3] = e.iwait
    end
    # SPLABEL's set, or the union of the groups' (lbdset.f)
    sl = x.stand_labels
    sl === nothing && x.lbsets && (sl = foldl(_lb_union, (l for l in x.ag_groups if l !== nothing); init = String[]))
    setval!(c, :LBSETS, x.lbsets); sl === nothing || (t = join(sl, ", "); setstr!(c, :SLSET, t); setval!(c, :LENSLS, length(t)))
    leg = 0; ev0 = Int32(0); g = Int(o.ieva) - 1
    for i in 1:min(g, length(o.ievact))
        (ev, _, a, b) = o.ievact[i]; leg = ev == ev0 ? leg + 1 : 1; ev0 = ev
        c[:IEVACT][i, 1] = ev; c[:IEVACT][i, 3] = leg; c[:IEVACT][i, 4] = a; c[:IEVACT][i, 5] = b
        ev <= length(evc) && evc[ev] > 0 && 0 <= x.conditionals[evc[ev]].posted < _EV_NEVER && (c[:IEVACT][i, 2] = leg == 1 ? 2 : 1)
        lab = i <= length(x.ag_groups) ? x.ag_groups[i] : nothing; lab === nothing && x.lbsets && (lab = sl)       # LBDSET: a group without labels has the stand's
        lab === nothing ? (c[:LENAGL][i] = -1) : (t = join(lab, ", "); setstr!(c, :AGLSET, t, i); c[:LENAGL][i] = length(t))
    end
    # ISEQ: the running numbers in the order in which FVS reaches the consumers, as mr_oplist! gives them out for the summary
    num = [i for i in 1:Int(o.imgl)-1 if o.phase[i] != (0, 0)]; ord = get(_mrep(s).e, :evt_ord, nothing); q = sort(o.iseq[num])
    sort!(num; by = i -> (o.phase[i], ord === nothing ? 0 : get(ord, i, 9998), o.iseq[i]), alg = MergeSort)
    for (i, k) in zip(num, q); c[:ISEQ][i] = k; end
    # the variables of the user
    setval!(c, :ITST5, length(x.compute_names))
    for (i, v) in enumerate(x.compute_names)
        setstr!(c, :CTSTV5, v, i); y = get(x.compute_vars, v, nothing)
        y === nothing || isnan(y) || (c[:TSTV5][i] = y; c[:LTSTV5][i] = 1)          # NaN: not defined
    end
    iact = c[:IACT]; acts = Iterators.flatten((1:Int(o.imgl)-1, Int(o.iept)+1:size(iact, 1))); at5 = iact[:, 5]; iact[:, 5] .= 0
    # SQLIN, SQLOUT (101, 102): the command in CACT from IACT(I,5) to a zero byte (opcact.f)
    # A command that failed is not done; the report's store marks the first of its kind instead (`mr_op_compute!`).
    function sql!(r, defs)
        n = Dict{Tuple{Int,Int},Int}(); seq = Int32[]; now = Int[]
        for i in r
            iact[i, 1] in (101, 102) || continue
            date = Int(c[:IDATE][i]); q = [j for (j, d) in enumerate(defs) if d[3] isa EvSql && d[3].act == iact[i, 1] && (d[1] == 0 || act_year(s, d[1]) == date)]
            m = n[(iact[i, 1], date)] = get(n, (iact[i, 1], date), 0) + 1; m <= length(q) || continue
            j = q[m]; t = codeunits(defs[j][3].sql); q = Int(val(c, :ICACT)); q + length(t) < length(c[:CACT]) || return
            iact[i, 5] = q; copyto!(c[:CACT], q, t, 1, length(t)); c[:CACT][q+length(t)] = 0x00; setval!(c, :ICACT, q + length(t) + 1)
            defs === x.compute_defs || continue
            y = Int(get(x.compute_done, j, (Int32(0), 0f0))[1])                                # the cycle it was done in
            z = y == 0 || date > c[:IY][y+1] ? 0 : Int(defs[j][1]) == 0 ? date : Int(c[:IY][y])
            iact[i, 4] == 0 || push!(seq, c[:ISEQ][i]); z == 0 ? (iact[i, 4] == 0 || (c[:ISEQ][i] = i)) : push!(now, i); iact[i, 4] = z
        end
        length(now) == length(seq) && (c[:ISEQ][now] = sort!(seq))                             # OPDONE's numbers, in the order of the commands
    end
    sql!(1:Int(o.imgl)-1, x.compute_defs)
    for i in 1:min(g, length(o.ievact))
        (ev, _, a, b) = o.ievact[i]; (a == 0 || ev > length(evc) || evc[ev] == 0) && continue
        defs = [y for leg in x.conditionals[evc[ev]].legs for (k, y) in leg.items if k === :compute]
        sql!(Int(a):-1:Int(b), defs)
    end
    # ADDTREES (432): its command line
    for i in acts
        iact[i, 1] == 432 && at5[i] > 0 || continue
        q = Int(val(c, :ICACT)); t = codeunits(o.cstr[at5[i]]); q + length(t) < length(c[:CACT]) || break
        iact[i, 5] = q; copyto!(c[:CACT], q, t, 1, length(t)); c[:CACT][q+length(t)] = 0x00; setval!(c, :ICACT, q + length(t) + 1)
    end
    # PARMS( ) as the parameters of an activity: IACT(I,2) = - the place of the codes
    for i in acts
        iact[i, 2] < 0 && (iact[i, 2] = -at(o.exprs[-iact[i, 2]]))
    end
    setval!(c, :LEVUSE, true)                                          # also without events: EVTSTV makes the mean annual increment
    # the test variables EVTSTV loaded last
    for (n, y) in x.ev_tstv
        k = get(nm, n, 0); (101 <= k < 400) || continue
        f = k < 200 ? :TSTV1 : k < 300 ? :TSTV2 : :TSTV3; haskey(c, f) && (c[f][k%100] = y)
    end
    for (k, y) in ex.tstv4; (c[:TSTV4][k] = y; c[:LTSTV4][k] = 1); end
    isempty(ex.bccfsp) || _rst_copy!(c[:BCCFSP], ex.bccfsp); isempty(ex.accfsp) || _rst_copy!(c[:ACCFSP], ex.accfsp)
    return
end

const _RST_SST = ((16, 17), (18, 19), (24, 25), (40, 41), (42, 43), (44, 45))      # sstage.f:627-649: class, DBHDOM, ICOVR, XHTLS, XHTSS, XNSTR before and after CUTS

"The event monitor's variables of the fire model and of SSTAGE (EVSET4), and the trees FMTREM keeps of the last removal for TREEBIO."
function _w_tstv4!(c::FvsCommon, s::StandState, code::Int)
    x = s.control; e = x.ev_x; code == 7 && return
    set!(k, y) = isnan(y) || (c[:TSTV4][k] = y; c[:LTSTV4][k] = 1)
    if haskey(c, :BURNYR) && _ev_fmatv(s)
        y = e.ifmyr1; code <= 4 && (e.ifmyr1 = Int32(-1))              # FMSDIT comes before stop point 1 (grincr.f:230)
        for (k, n) in ((20, "FIRE"), (21, "MINSOIL"), (23, "FIREYEAR")); set!(k, _ev_fire_var(n, s)); end
        e.ifmyr1 = y
    end
    if x.strclass_on
        v = copy(e.sstv); code == 1 && (_ev_sstv!(s, 1); e.sstv[:, 2] .= NaN32); code == 3 && _ev_sstv!(s, 2)      # SSTAGE before stop points 1 and 3 (grincr.f:251, 355)
        for (i, ks) in enumerate(_RST_SST), j in 1:2; set!(ks[j], e.sstv[i, j]); end
        copyto!(e.sstv, v)
        o = copy(e.ostrst); code in (1, 3) && _ev_ostrst!(s, code == 1 ? 1 : 2); _rst_copy!(c[:OSTRST], e.ostrst); copyto!(e.ostrst, o)
    end
    if e.trem !== nothing && haskey(c, :PREMST)                         # fmevmon.f:376-424
        setval!(c, :LREMT, true); setval!(c, :ICYCRM, Int(e.trem.cyc) + 1); setval!(c, :ITRNL, length(e.trem.recs))
        for (i, r) in enumerate(e.trem.recs)
            c[:ISPCC][i] = Int32(r[1]); c[:DBHC][i] = r[2]; c[:HTC][i] = r[3]; c[:PREMST][i] = r[4]; c[:PREMCR][i] = r[6]
            for j in 1:6; c[:CROWNWC][i, j] = r[6+j]; end
        end
    end
    if e.salv !== nothing && code in (3, 4) && haskey(c, :SALVSPA)       # fmsalv.f:85-95, 245-246
        q = e.salv; n = s.fire.snags; setval!(c, :NSNAGSALV, length(q.sp))
        for i in eachindex(q.sp)
            c[:SPSSALV][i] = q.sp[i]; c[:DBHSSALV][i] = q.dbh[i]; c[:HARDSALV][i] = q.hard[i]; c[:HTIHSALV][i] = q.hh[i]; c[:HTISSALV][i] = n.htcur_soft[i]
            c[:HTDEADSALV][i] = n.height[i]; c[:SALVSPA][i, 1] = q.spa1[i]; c[:SALVSPA][i, 2] = q.spa2[i]
        end
    end
    return
end

function _r_tstv4!(c::FvsCommon, s::StandState, code::Int)
    x = s.control; e = x.ev_x; code == 7 && return
    x.strclass_on && copyto!(e.ostrst, c[:OSTRST])
    x.strclass_on && for (i, ks) in enumerate(_RST_SST), j in 1:2; e.sstv[i, j] = c[:LTSTV4][ks[j]] != 0 ? c[:TSTV4][ks[j]] : NaN32; end
    if code in (3, 4) && haskey(c, :SALVSPA) && (n = Int(val(c, :NSNAGSALV))) > 0 && e.salv === nothing
        _ev_scan_uses!(s)
        :SALVVOL in e.uses && (e.salv = (sp = Int32.(c[:SPSSALV][1:n]), dbh = c[:DBHSSALV][1:n], hard = c[:HARDSALV][1:n] .!= 0, hh = c[:HTIHSALV][1:n],
            spa1 = c[:SALVSPA][1:n, 1], spa2 = c[:SALVSPA][1:n, 2], vh = Float32[_ev_fmsvol(s, i, c[:HTIHSALV][i]) for i in 1:n], vs = Float32[_ev_fmsvol(s, i, c[:HTISSALV][i]) for i in 1:n]))
    end
    (haskey(c, :PREMST) && val(c, :LREMT) != 0 && Int(val(c, :ICYCRM)) == Int(val(c, :ICYC)) && e.trem === nothing) || return
    l = [i for i in 1:Int(val(c, :ITRNL)) if c[:PREMST][i] > 0f0 || c[:PREMCR][i] > 0f0]; isempty(l) && return
    _ev_scan_uses!(s); :TREEBIO in e.uses || return
    sp = Int.(c[:ISPCC][l]); d = c[:DBHC][l]; h = c[:HTC][l]; q = s
    if !(_ffe_west_vol(s.variant) || variant_code(s.variant) in ("CS", "LS", "NE", "SN"))      # their stem volume comes from the tree list
        q = deepcopy(s); q.control.ev_x.mrep = nothing; t = q.trees; t.n = length(l)
        for i in eachindex(l); t.species[i] = sp[i]; t.dbh[i] = d[i]; t.height[i] = h[i]; t.tpa[i] = 1f0; end
        compute_volumes!(q)
    end
    e.trem = (; cyc = Int32(Int(val(c, :ICYCRM)) - 1), recs = NTuple{12,Float32}[(Float32(sp[k]), d[k], h[k], c[:PREMST][i], _fmsvl2_live_total(q, k, sp[k], d[k], h[k]),
              c[:PREMCR][i], ntuple(j -> c[:CROWNWC][i, j], 6)...) for (k, i) in enumerate(l)])
    return
end
