# =============================================================================
# ppe_dates.jl — the cycle in which a part of a split stand meets its later activities.
#
# OPFIND does not look at dates: IMGPTS(ICYC,1:2) says which places of the sorted list IOPSRT belong to cycle ICYC (opcycl.f). PPEVMI makes the parts
# of a stand one after another from a template (mstrpt.f, mstrgt.f) that brings back the list of activities but not IMGPTS. A part whose activity
# group schedules something gets new pointers from OPINCR (evagrp.f:103). The part for the labels that no group has, and a part whose group is empty,
# keep those of the part made before, whose list was longer: such a part finds its activities one or more places too far, in this cycle too (GRINCR starts
# it with OPCSET). An activity may so be done a cycle early, and the first ones of a cycle not at all. An OPINCR in a later cycle puts it right again.
# ISEQDN, the running number of what is scheduled or done, is not in the template either and runs on (the order of one year's lines in the activity summary).
#
# The report's option store (`OpCom`) has the pointers themselves. The engine keeps its activities by date in lists of their own; there an activity gets
# a date in the cycle that finds it (`ppe_redate!`), or one that never comes. `OpCom.moved` has the dates given.
# =============================================================================

# GETSTD and MSTRGT bring back as many places of IOPSRT as the stand has activities; the places behind keep what an earlier stand had there.
function ppe_opsrt!(s, o::OpCom)
    l = ppe_link(s); l === nothing || copyto!(l.P.iopsrt, 1, o.iopsrt, 1, o.imgl - 1)
    return
end
# The pointers of the part made before can go past the end of this list. What a cycle finds there are places of an earlier stand's list, as a rule of that
# part: since the lists begin with the same activities, an activity of this stand can come back this way, or come twice. A number with no activity in
# this stand is left out; FVS has the values of the earlier stand there too.
function ppe_opcset!(s, o::OpCom)
    n = o.imgl - 1; o.img2 > n || return
    l = ppe_link(s); q = o.img1 - 1
    for i in o.img1:o.img2
        k = i <= n ? o.iopsrt[i] : l === nothing ? Int32(0) : l.P.iopsrt[i]
        1 <= k <= n && (q += 1; o.iopcyc[q] = k)
    end
    q < o.img1 ? (o.img1 = 0) : (o.img2 = q)
    return
end

const _MULT_CODE = Dict(:bai => 91, :htg => 92, :regh => 93, :mort => 94, :regd => 96, :fixdg => 98, :fixhtg => 99, :crn => 81, :fmort => 2554)
const _ACT_NEVER = 9999
const _ACT_BYDATE = (428, 491, 493, 810, 811, 2607, 2608)   # esfltr.f:74, esnutr.f:193, esetpr.f:31, 65, eccalc.f:398, 429
const _ACT_TWICE = (430, 431)                   # PLANT, NATURAL (estab.f:938, 1391)

# The engine's lists of dated activities: the list, and of an entry its activity codes, its date and its parameters (to tell entries of one date and
# code apart); `put(x, d)` is the entry dated `d`, `fresh(x, k)` a copy of an undated one as the k-th entry, `flags` a list that runs parallel to it.
# Activities that FVS looks up by their dates (OPGET2, OPGET3, OPSTUS) keep them: `_ACT_BYDATE`.
function _act_stores(s::StandState)
    c = s.control; a = c.acts; S = Any[]
    add(v, code, date, prm, put; fresh = (x, k) -> x, flags = nothing) = (v === nothing || isempty(v)) || push!(S, (; v, code, date, prm, put, fresh, flags))
    sch(v) = add(v, x -> (Int(x.icflag), _op_cut_code(x.icflag)), x -> x.year, x -> x.params, (x, d) -> ScheduledActivity(Int32(d), x.icflag, x.params, x.aux))
    ffe(v) = add(v, x -> (Int(x.code),), x -> x.date, x -> x.params, (x, d) -> FFEAct(x.code, Int32(d), x.seq, x.dcyc, x.params);
                 fresh = (x, k) -> FFEAct(x.code, x.date, Int32(k), Int32(-1), copy(x.params)))
    for v in (c.schedule, c.htgstp_events, c.fixmort_events, c.fertilize_events, c.volume_events, c.mistpinf, a.fixcw, a.permafrost, a.resage, a.ccadj, a.mismod)
        sch(v)
    end
    for dm in (nothing, :dm_inc, :dm_dec)                                 # a MISTMULT card is two entries
        add(c.multipliers, x -> (dm === nothing ? get(_MULT_CODE, x.kind, 0) : x.kind === dm ? 2001 : 0,), x -> x.year,
            x -> x.kind === :fmort ? (x.value, x.species) : (x.species, x.value), (x, d) -> GrowthMultiplier(x.kind, Int32(d), x.species, x.value, x.d1, x.d2, x.oneshot))
    end
    add(c.list_acts, x -> (Int(x.code),), x -> x.idt, x -> x.params, (x, d) -> ListActivity(x.code, Int32(d), x.params, x.seq);
        fresh = (x, k) -> ListActivity(x.code, x.idt, x.params, Int32(k)))
    add(c.compute_defs, x -> (x[3] isa EvSql ? Int(x[3].act) : 33,), x -> x[1],
        x -> x[3] isa EvSql ? () : (0f0, Float32(500 + something(findfirst(==(x[2]), c.compute_names), 0))), (x, d) -> (Int32(d), x[2], x[3]))
    add(c.mistpref, x -> (2002,), x -> x[1], x -> (x[2], x[3]...), (x, d) -> (Int32(d), x[2], x[3]))
    add(s.estab.addtrees, x -> (432,), x -> x.idt, x -> (x.iyr1,), (x, d) -> AddTreesActivity(Int32(d), x.iyr1, x.cmdln, x.fired);
        fresh = (x, k) -> AddTreesActivity(x.idt, x.iyr1, x.cmdln, false))
    s.climate === nothing || ffe(s.climate.acts)
    f = s.fire
    f === nothing || (ffe(f.user.acts); add(f.fire_schedule, x -> (2506,), x -> x[1] <= 0f0 ? 0 : run_dated(trunc(Int, x[1])), x -> x[2:7],      # years already
                                        (x, d) -> (Float32(expn_date(c, d)), x[2:7]...)))
    (s.econ === nothing || s.econ.calc === nothing) ||
        add(s.econ.calc.events, x -> (x.code in (2607, 2608) ? 0 : Int(x.code),), x -> x.date, x -> x.params, (x, d) -> EconEvent(x.code, Int32(d), x.seq, x.params, x.done);
            fresh = (x, k) -> EconEvent(x.code, x.date, Int32(k), copy(x.params), Int32(0)))
    tup(v, flags) = add(v, x -> (x[2],), x -> x[1], x -> x[3], (x, d) -> (d, x[2], x[3]); flags)
    s.root_disease isa RootDiseaseState && tup(s.root_disease.acts, s.root_disease.act_done)
    s.wpbr isa WpbrState && tup(s.wpbr.activities, s.wpbr.act_done)
    one(v, code) = add(v, x -> (code,), x -> x[1], x -> Base.tail(x), (x, d) -> (oftype(x[1], d), Base.tail(x)...))
    num(v, code) = add(v, x -> (code,), x -> x, x -> (), (x, d) -> oftype(x, d))
    s.dfb isa DfbState && (one(s.dfb.windthr, 2210); num(s.dfb.mansched_years, 2209))
    s.wsbwe isa WsbweState && (one(s.wsbwe.setprb, 2153); one(s.wsbwe.defol_sched, 2151); one(s.wsbwe.com.sprayw, 2157))
    s.cover isa CoverState && num(s.cover.idts, 900)
    s.mistletoe isa MistletoeState && add(s.mistletoe.acts, x -> (Int(x.code),), x -> x.date, x -> (x.p1, x.p2, x.p3), (x, d) -> DMActivity(Int32(d), x.code, x.p1, x.p2, x.seq, x.p3))
    return S
end

# OPEXPN's copies of undated entries as entries of their own: the entry itself becomes the one of the cycle now running.
function _act_expand!(S, c::Control)
    any(x -> S.date(x) <= 0, S.v) || return
    n = isempty(c.iy_expn) ? Int(c.ncycle_eff) : Int(c.iy_expn[end]); now = cycle_year_at(c, Int(c.cycle)); here = false
    und = findall(x -> S.date(x) <= 0, S.v)
    for q in 1:n
        y = expn_year(c, q); y == now && (here = true; continue)
        for i in und; push!(S.v, S.put(S.fresh(S.v[i], length(S.v) + 1), run_dated(y))); S.flags === nothing || push!(S.flags, false); end
    end
    for i in und; S.v[i] = S.put(S.v[i], here ? run_dated(now) : _ACT_NEVER); end
    return
end

# The entry of activity `code` dated `from` that has these parameters (the most of the first ones) gets the date `to`.
function _act_move!(s::StandState, stores, code::Int, prm, from::Int, to::Int; twice::Bool = false)
    c = s.control; new = run_dated(to)
    for S in stores
        any(x -> code in S.code(x), S.v) || continue
        _act_expand!(S, c)
        best = 0; top = -1
        for (i, x) in enumerate(S.v)
            (code in S.code(x) && expn_date(c, trunc(Int, S.date(x))) == from && !(S.flags !== nothing && S.flags[i])) || continue
            p = S.prm(x); n = 0
            while n < min(length(p), length(prm)) && isequal(Float32(p[n+1]), prm[n+1]); n += 1; end
            n > top && (best = i; top = n)
        end
        best == 0 && continue
        if twice
            push!(S.v, S.fresh(S.v[best], length(S.v) + 1)); S.flags === nothing || push!(S.flags, false)
        elseif S.v === c.compute_defs                                         # taken in the order of the list: the one from a later cycle comes last
            x = S.v[best]; S.v[best] = S.put(x, _ACT_NEVER); push!(S.v, S.put(x, new))
        else
            S.v[best] = S.put(S.v[best], new)
        end
    end
    return
end
# The same for one whose PARMS are not evaluated yet
function _act_move_parms!(s::StandState, args, from::Int, to::Int)
    c = s.control; pa = c.ev_x.parms_acts
    if any(x -> x.args === args && x.idt <= 0, pa)
        S = (; v = pa, date = x -> x.idt, put = (x, d) -> merge(x, (idt = Int32(d),)), fresh = (x, k) -> x, flags = nothing)
        _act_expand!(S, c)
    end
    i = findfirst(x -> x.args === args && expn_date(c, x.idt) == from, pa); i === nothing && return
    pa[i] = merge(pa[i], (idt = run_dated(Int32(to)),))
    if pa[i].kw == "SIMFIRE" && (k = _simfire_slot(s.fire, pa[i].seq)) !== nothing
        x = s.fire.fire_schedule[k]; s.fire.fire_schedule[k] = (Float32(to), x[2:7]...)
    end
    return
end

"""
    ppe_redate!(s)

Brings the dates of the engine's activities in line with IMGPTS: an activity that a cycle other than its own finds gets the date nearest to its own in that
cycle, one that no cycle finds a date that never comes, and one that its own cycle finds again (after an OPINCR) its own date.
"""
function ppe_redate!(s::StandState)
    o = _opcom(s); iy = _op_iy(s); n = _op_ncyc(s); ic = Int(s.control.cycle) + 1
    want = Dict{Int,Int}()
    for p in 1:o.imgl-1
        k = Int(o.iopsrt[p]); (o.iact[k, 4] == 0 && !(Int(o.iact[k, 1]) in _ACT_BYDATE)) || continue
        d = Int(o.idate[k]); own = something(findfirst(j -> d < iy[j+1], 1:n), 0)
        found = o.img1 > 0 && k in view(o.iopcyc, o.img1:o.img2) ? ic : something(findfirst(j -> 0 < o.imgpts[j, 1] <= p <= o.imgpts[j, 2], ic+1:n), -ic) + ic
        (found == own || (found == 0 && own < ic)) && continue
        want[k] = found == 0 ? _ACT_NEVER : clamp(d, Int(iy[found]), Int(iy[found+1]) - 1)
    end
    stores = nothing
    for k in sort!(collect(union(keys(o.moved), keys(want))))
        o.iact[k, 4] == 0 || continue
        from = get(o.moved, k, Int(o.idate[k])); to = get(want, k, Int(o.idate[k])); from == to && continue
        i1 = Int(o.iact[k, 2])
        if i1 < 0
            _act_move_parms!(s, o.exprs[-i1], from, to)
        else
            stores === nothing && (stores = _act_stores(s))
            _act_move!(s, stores, Int(o.iact[k, 1]), i1 == 0 ? Float32[] : view(o.parms, i1:Int(o.iact[k, 3])), from, to)
        end
    end
    if o.img1 > 0                                                         # found twice: done twice by those that call OPDONE late
        now = view(o.iopcyc, o.img1:o.img2)
        for k in unique(now)
            (count(==(k), now) > 1 && Int(o.iact[k, 1]) in _ACT_TWICE && o.iact[k, 4] == 0 && o.iact[k, 2] > 0 && !(k in o.twice)) || continue
            push!(o.twice, k); stores === nothing && (stores = _act_stores(s))
            _act_move!(s, stores, Int(o.iact[k, 1]), view(o.parms, Int(o.iact[k, 2]):Int(o.iact[k, 3])), get(want, k, Int(o.idate[k])), 0; twice = true)
        end
    end
    s.fire === nothing || _fire_sync!(s.fire)
    filter!(((k, _),) -> o.iact[k, 4] > 0, o.moved); merge!(o.moved, want)      # a card that the report has done already keeps its place for act_card_date
    return
end

"OPGET's IDT of an activity that the engine has under `date`: the date on its card, also where `ppe_redate!` gave it another."
function act_card_date(s::StandState, code::Integer, date::Int, prm)
    o = _opcom(s); (o === nothing || isempty(o.moved)) && return date
    for (k, d) in o.moved
        (d == date && Int(o.iact[k, 1]) == code && o.iact[k, 4] >= 0) || continue
        i1 = Int(o.iact[k, 2])
        (i1 <= 0 || all(j -> isequal(o.parms[i1+j-1], Float32(prm[j])), 1:min(length(prm), Int(o.iact[k, 3]) - i1 + 1))) && return Int(o.idate[k])
    end
    return date
end
