# =============================================================================
# ppe_events.jl — the event monitor under PPE: events with several activity groups (ALSOTRY). A single run of FVS schedules the first
# group; PPE splits the stand and projects one copy with each group (evmon.f, ppbase/src ppevmi.f evagrp.f, base lbtrim.f opsame.f).
#
# FVS makes the copies in the middle of a stand cycle, by writing the COMMON blocks to the stand file; each copy later enters GRINCR
# behind the event monitor. A cycle is one call of `sum_step!` here, so a copy starts from the state the stand had at the start of the
# cycle and repeats it, with its output switched off, up to the place it was made at; there it takes its own group.
# =============================================================================

# Lists of labels as PPE uses them: LBINTR (at most 250 characters) and LBRNLS (its dummy arguments hold 100: what does not fit is lost).
_ppe_lblen(v) = isempty(v) ? 0 : sum(length, v) + 2 * (length(v) - 1)
function _ppe_lbintr(a, b)
    o = String[]; kode = 0
    for x in a
        x in b || continue
        isempty(o) || _ppe_lblen(o) + length(x) + 2 <= 250 ? push!(o, x) : (kode = 1)
    end
    return o, kode
end
function _ppe_lbrnls(a, b)
    isempty(b) && return copy(a)
    o = String[]
    for x in a
        (x in b) || (isempty(o) || _ppe_lblen(o) + length(x) + 2 <= 100) && push!(o, x)
    end
    return o
end

_ppe_leg(s, g::Tuple{Int,Int}) = s.control.conditionals[g[1]].legs[g[2]]

# LBTRIM: alternatives whose labels the stand has not are dropped. (LENAGL = -1, no label, is kept.)
function _ppe_lbtrim!(s, mae)
    sl = something(s.control.stand_labels, String[])
    filter!(g -> (l = _ppe_leg(s, g).label; l === nothing || any(in(l), sl)), mae)
    return
end

# OPSAME: an alternative with the same activities (code and parameters; the dates are not looked at) as one before it is dropped, and
# its labels are added to that one. A group with a weight, or with a PARMS expression, is never the same as another.
function _ppe_opsame!(s, mae, D::Bool = false)                                    # D: the text of EVMON's DEBUG
    length(mae) <= 1 && return
    o = _mrep(s).op::OpCom; c = s.control; gone = falses(length(mae)); row = D ? _dbg_groups(s, mae) : Int[]
    acts(g) = (r = o.ievact[_op_event_group(o, g[1])+g[2]-1]; r[3] == 0 ? (1:0) : (Int(r[3]):-1:Int(r[4])))
    function same(a, b)
        length(a) == length(b) || return false
        for (i, j) in zip(a, b)
            o.iact[i, 1] == o.iact[j, 1] || return false
            (o.iact[i, 2] < 0 || o.iact[j, 2] < 0) && return false
            pa = o.parms[o.iact[i, 2]:o.iact[i, 3]]; pb = o.parms[o.iact[j, 2]:o.iact[j, 3]]
            (o.iact[i, 2] == 0 ? 1 : length(pa)) == (o.iact[j, 2] == 0 ? 1 : length(pb)) || return false
            o.iact[i, 2] == 0 && o.iact[j, 2] == 0 && continue
            pa == pb || return false
        end
        return true
    end
    for i in 1:length(mae)-1
        D && rpt(s, "(' IN OPSAME: I1,J1=',2I4)", i, gone[i] ? 0 : row[i])
        (gone[i] || _ppe_leg(s, mae[i]).weight !== nothing) && continue
        for j in i+1:length(mae)
            D && rpt(s, "(' IN OPSAME: I2,J2=',2I4)", j, gone[j] ? 0 : row[j])
            (gone[j] || _ppe_leg(s, mae[j]).weight !== nothing) && continue
            same(acts(mae[i]), acts(mae[j])) || continue
            D && rpt(s, "(' IN OPSAME: LBSETS=',L2)", c.lbsets)
            if c.lbsets
                D && for k in (i, j); rpt(s, "(' IN OPSAME: AGLSET($(k == i ? "J1" : "J2"))=',A)", _dbg_agl(s, mae[k])); end
                a = _ppe_leg(s, mae[i]); b = _ppe_leg(s, mae[j])
                la = something(a.label, String[]); lb = something(b.label, String[])
                u = _lb_union(copy(la), lb)
                all(in(u), lb) || continue
                a.label = u
            end
            gone[j] = true
            D && (rpt(s, "(' IN OPSAME: AGLSET(J1)=',A)", _dbg_agl(s, mae[i])); rpt(s, "(' IN OPSAME: KODE,IDEL=',2I4)", 0, count(gone)))
        end
    end
    deleteat!(mae, gone)
    return
end

"EVMON's pass loop (evmon.f) for a stand of a landscape run."
function _ppe_ev_run!(s::StandState, fvscyc::Int, yr::Int)
    l = ppe_link(s)::PpeLink; c = s.control; conds = c.conditionals; ctx = EventCtx(fvscyc, yr, s)
    _ev_computes!(s, ctx, fvscyc, yr)
    ppe_ldev!(s, l)
    A = dbg_any(s); D = A && dbg(s, "EVMON"); fired = NTuple{4,Int}[]
    D && rpt(s, "(' IN EVMON: PPEATV=',L2,' IPPCL=',I3)", true, l.ippcl)
    mae = Tuple{Int,Int}[]; link2 = zeros(Int, 64)                       # MAELNK(1,·) and MAELNK(2,·), which keeps old values past MAE
    note() = (for (i, g) in enumerate(mae); link2[i] = g[1]; end)
    npass = 0
    while true
        occ = Vector{Int}[]                                              # IEVLST: event, group (-1 = decided), number of groups
        for (ien, cd) in enumerate(conds)
            cd.posted == Int32(-1) || continue
            v, irc = _ev_test(s, cd, ctx, A)
            D && dbg_evmon_event!(s, cd, irc, fired, 0)
            irc > 1 && errgro!(s, 21)
            (irc == 0 && v != 0f0) || continue
            cd.posted = Int32(yr)
            push!(occ, [ien, 1, length(cd.legs)])
        end
        D && (empty!(fired); rpt(s, "(/' IN EVMON: NOCCRD=',I5)", length(occ)))
        isempty(occ) && break
        for o in occ; o[3] > 1 && append!(mae, [(o[1], j) for j in 1:o[3]]); end
        note()
        D && dbg_evmon_mae!(s, length(occ), copy(mae))
        if !isempty(mae)
            c.lbsets && (_ppe_lbtrim!(s, mae); note())
            isempty(mae) || (_ppe_opsame!(s, mae, D); note())
        end
        fixed = Dict{Int,Tuple{Int,Int}}()
        l.ippcl == 2 && _ppe_first_groups!(occ, fixed, mae, link2)
        nsched = 0
        for (k, o) in enumerate(occ)
            g = get(fixed, k, nothing); m = 0; skip = g === nothing && ((l.ippcl != 2 && o[3] > 1) || o[1] == 0)
            x = g === nothing ? (o[1], o[2]) : g
            if !skip
                lab = _ppe_leg(s, x).label
                if g !== nothing || !(c.lbsets && lab !== nothing && !any(in(something(c.stand_labels, String[])), lab))
                    m = _ppe_ev_schedule!(s, x, yr); nsched += m
                end
            end
            D && dbg_evmon_sched!(s, k, o[1], _dbg_groups(s, (x,))[1] * (g === nothing ? 1 : -1), o[3], m, _ppe_leg(s, x).label; skip)
        end
        D && rpt(s, "(/' IN EVMON: NSCHDS=',I5)", nsched)
        nsched == 0 && break
        _ev_computes!(s, ctx, fvscyc, yr)
        npass += 1; D && rpt(s, "(' IN EVMON: IPASS=',I5)", npass)
        npass <= 50 || break
    end
    (isempty(mae) || l.ippcl == 2) || ppevmi!(s, l, mae, ctx, fvscyc, yr)
    return
end
# evmon.f:262-318, a trial run of the harvest policies: each event with several groups takes one. FVS looks the event up in
# MAELNK(2,INOCC) where it means MAELNK(2,II), so an event is kept when its place in the list of events happens to hold it, and then
# takes the first alternative of all. Kept as it is, with the way the dropped events are taken out of the list.
function _ppe_first_groups!(occ, fixed, mae, link2)
    n = length(occ); ndel = 0
    for k in 1:n
        occ[k][3] == 1 && continue
        if !isempty(mae) && link2[k] == occ[k][1]
            fixed[k] = mae[1]; occ[k][3] = 1
        else
            ndel += 1; occ[k][1] = 0
        end
    end
    ndel == 0 && return
    ndel == n && (empty!(occ); return)
    d = n + 1
    for k in 1:n
        occ[k][1] == 0 || continue
        d -= 1; occ[k] = copy(occ[d])
        haskey(fixed, d) ? (fixed[k] = fixed[d]) : delete!(fixed, k)
    end
    resize!(occ, d)
    return
end

# OPSCHD of one group.
function _ppe_ev_schedule!(s, g::Tuple{Int,Int}, yr::Int)
    leg = _ppe_leg(s, g)
    n = _ev_schedule!(s, leg.acts, leg.items, yr)
    if n > 0
        op_schd!(s, yr, _op_event_group(_mrep(s).op, g[1]) + g[2] - 1)
        op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
    end
    return n
end

"PPLDEV (ppldev.f): BRCHWT, STNDAREA, RDACCESS, STARTYR, STANDWT and NODES, after the COMPUTEs of EVTSTV(0)."
function ppe_ldev!(s, l::PpeLink)
    P = l.P; t = P.st[l.istnd]; d = s.control.ev_x.tstv4; tr = P.pdebug && _mrep(s).out === ppo(P)
    tr && pw(P, "(' IN PPLDEV, ISTND=',I5)", l.istnd)
    d[10] = t.brchwt
    P.lareas ? (d[11] = t.area) : delete!(d, 11)
    r = sprdis(P.sp, t.stdid); r === nothing ? delete!(d, 12) : (d[12] = r)
    d[13] = Float32(P.miy[1]); d[14] = ppweig(P, l.istnd; tr); d[15] = Float32(ppe_ritcol(t.cisn[5:11]))
    return
end
const _EV_PPE4 = Dict("SELECTED" => 9, "BRCHWT" => 10, "STNDAREA" => 11, "RDACCESS" => 12, "STARTYR" => 13, "STANDWT" => 14, "NODES" => 15)
"PPLDX (ppldx.f) and the PPE slots of TSTV4: the value of a PPE variable, NaN when it is undefined, `nothing` for another name."
function ppe_ldx(name::AbstractString, s)::Union{Nothing,Float32}
    l = ppe_link(s); l === nothing && return nothing
    i = get(_EV_PPE4, name, 0)
    i > 0 && return get(s.control.ev_x.tstv4, i, NaN32)
    k = findfirst(==(name), _EV_PPE7)
    k === nothing && return nothing
    return l.P.lptst1 ? l.P.ptstv1[k] : NaN32
end

# EVAGRP (evagrp.f): schedule the chosen group and give the branch its share. Returns the factor of BRCHWT.
function _ppe_evagrp!(s, ch::PpeChoice, ctx, fvscyc::Int, yr::Int; tr = nothing)::Float32       # tr: the run, IMAE and LRNLS, for PDEBUG
    c = s.control; set() = pw(tr[1], "(' IN EVAGRP: SLSET=',A)", _ppe_lab(c.stand_labels))
    g = ch.group == (0, 0) || tr === nothing ? 0 : _op_event_group(_mrep(s).op, ch.group[1]) + ch.group[2] - 1
    tr === nothing || pw(tr[1], "(' IN EVAGRP: IMAE=',I4,'; IALNK=',I4,'; LNRLS=',I4)", tr[2], g, tr[3])
    if ch.group == (0, 0)
        if !isempty(ch.rest)
            c.stand_labels = copy(ch.rest)
            tr === nothing || set()
            for e in ch.events; c.conditionals[e].iwait = Int32(-1); end
        end
        return 1f0
    end
    leg = _ppe_leg(s, ch.group)
    if c.lbsets
        v, kode = _ppe_lbintr(something(c.stand_labels, String[]), something(leg.label, String[]))
        c.stand_labels = kode == 0 ? v : String[]
        tr === nothing || set()
    end
    ip = tr === nothing ? (0, 0) : _mrep(s).op.ievact[g][3:4]; n = _ppe_ev_schedule!(s, ch.group, yr)
    tr === nothing || pw(tr[1], "(' IN EVAGRP: IEVACT(',I4,',4&5)=',2I4,'; ISCHDS=',I4,'; KODE=',I2)", g, ip..., n, 0)
    n > 0 && _ev_computes!(s, ctx, fvscyc, yr)
    w = leg.weight
    w === nothing && return 1f0
    w isa Float32 && return w
    _, irc = eval_event_rc(w, ctx)
    x = c.ev_x.xreg                                                      # evagrp.f takes XREG(2), not the value of the expression, XREG(1)
    v = irc > 0 ? 1f0 : length(x) >= 2 ? x[2] : 0f0
    if tr !== nothing                                                    # sic: IRC and ISTND in each other's places (evagrp.f:126)
        i = ppe_link(s).istnd
        pw(tr[1], "(' IN EVAGRP: ISTND=',I5,'; IRC=',I3,'; BRCHWT=',E14.7)", irc, i, tr[1].st[i].brchwt * v)
    end
    irc > 0 && (leg.weight = nothing)
    return v
end

"PPEVMI: the alternatives `mae` of this phase; the stand goes on with the first one."
function ppevmi!(s, l::PpeLink, mae, ctx, fvscyc::Int, yr::Int)
    P = l.P; ist = l.istnd; t = P.st[ist]; c = s.control; ph = Int(c.ev_phase); tr = P.pdebug && isempty(t.todo)
    function apply!(st, ch, i = 1)
        st.rng = deepcopy(ch.rng); st.control.compute_vars = copy(ch.vars); st.control.ev_x.xreg = copy(ch.xreg)
        o = _mrep(st).op; own = o.imgpts == ch.imgpts; own || (copyto!(o.imgpts, ch.imgpts); o.stale = true); ppe_opsrt!(st, o)
        o.iseqdn = ch.iseqdn
        w = _ppe_evagrp!(st, ch, EventCtx(ctx.cycle, ctx.year, st), fvscyc, yr; tr = tr ? (P, i, i == 1 ? 0 : length(_ppe_lab(rest))) : nothing)
        ch.again && op_cset!(st, Int(st.control.cycle) + 1)               # grincr.f:67
        own || ppe_redate!(st)
        return w
    end
    if !isempty(t.todo)                                                  # a copy that is still repeating the cycle
        ch = popfirst!(t.todo)::PpeChoice
        isempty(t.todo) && _ppe_unmute!(P, t, ch.genid, ph)
        apply!(s, ch); push!(t.done_ev, ch)
        if isempty(t.todo)
            if haskey(t.hv, :selected); v = pop!(t.hv, :selected); v === nothing ? delete!(c.ev_x.tstv4, 9) : (c.ev_x.tstv4[9] = v); end
            l.after = ph; _ppe_flush_reports!(P, s; print = false)
        end
        return
    end
    rest = String[]
    tr && pw(P, "(/' IN PPEVMI: NOCCRD,MAE= ',2I5)", length(unique(first.(mae))), length(mae))
    if c.lbsets
        rest = copy(something(c.stand_labels, String[]))
        for g in mae
            rest = _ppe_lbrnls(rest, something(_ppe_leg(s, g).label, String[]))
            isempty(rest) && break
        end
        isempty(rest) || push!(mae, (0, 0))
        tr && (pw(P, "(' IN PPEVMI: MAE= ',I5,'; LRNLS=',I3)", length(mae), length(_ppe_lab(rest))); isempty(rest) || pw(P, "(' RNLS= ',A)", _ppe_lab(rest)))
    end
    events = [g[1] for g in mae if g[1] > 0]
    choice(g, st, again = false) = PpeChoice(ph, g, events, rest, deepcopy(st.rng), copy(st.control.compute_vars), copy(st.control.ev_x.xreg),
                              copy(_genids(s)), copy(_mrep(st).op.imgpts), _mrep(st).op.iseqdn, again)
    function only_first(st = s)
        ch = choice(mae[1], s)
        t.brchwt *= apply!(s, ch); t.labels = c.lbsets ? copy(something(c.stand_labels, String[])) : nothing
        push!(t.done_ev, ch)
        return
    end
    n = length(mae); my(i) = i <= MAXCY1 ? P.miy[i] : 0
    node = ppe_ritcol(t.cisn[5:11])
    function list_groups(tail, nn)
        if c.lbsets
            pw(P, "(/' ACTIVITY GROUP LABEL SETS FOR ALL REQUESTED ALTERNATIVES ARE:'/' ALTERNATIVE  LABEL')")
            for (i, g) in enumerate(mae); g[1] > 0 && pw(P, "(1X,I7,T15,A)", i, _ppe_lab(_ppe_leg(s, g).label)); end
            isempty(rest) || pw(P, "(' NODE=',I3,'; RNLS= ',A)", nn, _ppe_lab(rest))
        else
            pw(P, "(/' LABEL PROCESSING NOT BEING USED.')")
        end
    end
    f60 = "(/' ISTND=',I4,'; CISNUM= ',A11,'; MASTER CYCLE=',I3,'; YEARS=',I5,' TO',I5,'; ALTERNATIVE COUNT=',I2:/' ONLY',I2,' ALTERNATIVES WILL BE SCHEDULED. ')"
    if n > 9
        pperrp!(P, true, 4)
        pw(P, f60, ist, t.cisn, P.micyc, my(P.micyc), my(P.micyc + 1), n, 9)
        list_groups("", 0)                                               # NODE is not yet set in FVS
        resize!(mae, 9); n = 9
    end
    n == 1 && (only_first(); tr && pw(P, "(' IN PPEVMI: ONE GROUP')"); return)
    P.lastin || (only_first_err(P); return only_first())
    if node >= 7 || nostnd(P) + n - 1 > PPE_MXSTND
        pw(P, f60, ist, t.cisn, P.micyc, my(P.micyc), my(P.micyc + 1), n, 1)
        pw(P, "(' NODE COUNT= ',I4,'; NOSTND=',I4,'; BRCHWT=',E14.7)", node, nostnd(P), t.brchwt)
        list_groups("", n)
        pperrp!(P, true, 14)
        return only_first()
    end
    node += 1
    cisn = t.cisn = ppe_add1(t.cisn, node); t.phase = ph
    tr && pw(P, "(' IN PPEVMI: NODE=',I4,'; ISTND=',I4,'; CISN= ',A11,'; MAE=',I4)", node, ist, cisn, n)
    ppe_template_store!(P, s); P.ltmpac = true                           # LTMPAC=.TRUE.; CALL MSTRPT
    news = PpeStand[]
    for i in 2:n
        cisn = ppe_add1(cisn, node)
        s2, r2 = ppe_clone(P, t.snap...)
        u = PpeStand(s2, r2, t.stdid, t.mgmid, cisn, t.brchwt, t.area, t.samwt, ph, 1, nothing, t.icyc, t.incyc, false,
                     PpeChoice[], PpeChoice[], nothing, zeros(Int, PPE_MXHRVP), t.irecnt, _ppe_hvcopy(t.hv; pri = false))
        push!(P.st, u); push!(P.isnsrt, nostnd(P)); push!(news, u)
        ppe_link(s2).istnd = nostnd(P)
        tr && pw(P, "(' IN PPEVMI: NODE=',I4,'; I=',I4,'; NOSTND=',I4,'; CISN= ',A11)", node, i, nostnd(P), cisn)
    end
    carry = s                                                            # what the alternatives leave to one another
    snap = t.snap; t.snap = nothing
    for (i, u) in zip(2:n, news)
        ch = choice(mae[i], carry, true)
        w, _ = ppe_clone(P, s, nothing); carry = w
        k = ppe_link(u.s).istnd
        ppe_link(w).istnd = k; _mrep(w).out = IOBuffer()
        u.brchwt *= apply!(w, ch, i)
        u.labels = c.lbsets ? copy(something(w.control.stand_labels, String[])) : nothing
        P.hv.lhvall && hvupst!(P, ist, k)
        _tr_putstd(P, k, w, t.icyc)
        u.replay = PpeChoice[t.done_ev; ch]
    end
    t.snap = snap
    ch = choice(mae[1], carry)
    t.brchwt *= apply!(s, ch)
    t.labels = c.lbsets ? copy(something(c.stand_labels, String[])) : nothing
    P.hv.lhvall && hvupst!(P, ist, ist)
    push!(t.done_ev, ch)
    ppe_sort!(P)
    return
end
only_first_err(P) = pperrp!(P, true, 15)

# GRINCR of a stand that was split off (grincr.f:206-215, 400): it was stored in the middle of its cycle, so the subroutine starts anew for it and RDMN2,
# RDTRP and FMSDIT come a second time. A stand made in phase 1 passes the event monitor by; one made in phase 2 also CUTS and what follows
# it: ECSTATUS, COMCUP and the insect models.
_ppe_from2(s::StandState) = (l = ppe_link(s); l !== nothing && l.after == 2)
function ppe_again!(s::StandState, ph::Int, fint::Float32, ffe::Bool)
    ppe_link(s).after == ph || return
    m = _mrep(s); k0 = dbg_sec!(s, :rdmn2)
    m.sec === nothing || truncate(m.out, 0)                               # the text of the first time belongs to the stand it was split from
    rd = s.root_disease
    if rd isa RootDiseaseState
        ob, od = rd.oldtpa, rd.ormsqd
        rd.mn2_cyc = Int32(-1); root_disease_mn2!(s, fint)
        ph == 2 && (rd.oldtpa = ob; rd.ormsqd = od)                        # grincr.f:281-285 comes before CUTS
    end
    ffe && (ffe_snapshot_hpct!(s); ffe_fmsdit_fmprob!(s); ffe_fmcrow!(s))
    dbg_sec!(s, k0)
    return
end

# A stand cycle; a stand that can be split keeps the state it starts from.
function ppe_step!(P::PpeRun, t::PpeStand, c::Int; seam = nothing)
    s = t.s; l = ppe_link(s)
    empty!(t.done_ev)
    t.snap = P.lastin && any(cd -> length(cd.legs) > 1, s.control.conditionals) ? ppe_clone(P, s, t.run) : nothing
    if t.replay !== nothing
        t.todo = copy(t.replay); t.replay = nothing
        _ppe_mute!(P, t)
    end
    try
        return sum_step!(t.run, c; wwpb_barrier = seam)
    finally
        t.snap = nothing; l.after = 0
    end
end
function _ppe_mute!(P::PpeRun, t::PpeStand)
    m = _mrep(t.s)
    m.out = IOBuffer(); m.e[:gen] = IOBuffer[]; m.e[:regt] = IOBuffer()
    t.hv[:dbs] = ppe_dbs_path!(t.s, t.run, _PPE_NODB)
    m.e[:genid] = Dict{Symbol,IOBuffer}(k => IOBuffer() for k in keys(_genids(t.s)))
    return
end
function _ppe_unmute!(P::PpeRun, t::PpeStand, genid, ph::Int)
    m = _mrep(t.s)
    haskey(t.hv, :dbs) && ppe_dbs_path!(t.s, t.run, pop!(t.hv, :dbs))
    ppe_link(t.s).quiet = false
    dbg_unmute!(t.s, ppo(P), ph); m.e[:gen] = P.gen; m.e[:regt] = P.regt; m.e[:genid] = copy(genid)
    return
end
