# =============================================================================
# opcom.jl — FVS's option processor store (COMMON /OPCOM/; base/op*.f), kept beside the engine for the main report.
#
# The engine schedules and fires activities from its own containers. The report's ACTIVITY SCHEDULE and ACTIVITY SUMMARY (oplist.f)
# list every activity in FVS's own order with its parameters and disposition, so the store is ported as FVS has it: the keyword
# handlers record each CALL OPNEW / OPNEWC / OPCACT, the event monitor its OPSCHD, and each consumer its OPFIND / OPDONE / OPDEL1.
# Everything here is a no-op unless a report was asked for, and never feeds back into the engine.
# =============================================================================

const _OP_MAXACT = 4000
const _OP_MAXPRM = 7999
const _OP_MXPTDO = 500

mutable struct OpCom
    iact::Matrix{Int32}            # IACT(MAXACT,5): code, first PARMS (0 none, <0 an expression), last PARMS, status, character data
    idate::Vector{Int32}
    iseq::Vector{Int32}
    iopsrt::Vector{Int32}
    iopcyc::Vector{Int32}
    imgpts::Matrix{Int32}          # IMGPTS(MAXCYC,2)
    parms::Vector{Float32}
    exprs::Vector{Any}             # the compiled PARMS expressions: IACT(I,2) = -k ⇒ exprs[k] (argument list)
    iptodo::Vector{Int32}
    ktodo::Int
    imgl::Int; impl::Int; itoprm::Int; iept::Int; iseqdn::Int; img1::Int; img2::Int
    lopevn::Bool
    ieva::Int; ievt::Int; ilgnum::Int
    ievact::Vector{NTuple{4,Int32}}    # per group: event, group number, IEVACT(·,4), IEVACT(·,5)
    nevents::Int
end
OpCom() = OpCom(zeros(Int32, _OP_MAXACT, 5), zeros(Int32, _OP_MAXACT), zeros(Int32, _OP_MAXACT), zeros(Int32, _OP_MAXACT),
                zeros(Int32, _OP_MAXACT), zeros(Int32, MAXCYC, 2), zeros(Float32, _OP_MAXPRM), Any[], Int32[], 0,
                1, 1, _OP_MAXPRM, _OP_MAXACT, 0, 0, 0, false, 1, 1, 0, NTuple{4,Int32}[], 0)

@inline _opcom(s) = (m = s.control.ev_x.mrep; m === nothing ? nothing : m.op::OpCom)

# ── keyword time ─────────────────────────────────────────────────────────────

"""
    op_new!(s, idt, iactk, prms = ())

`CALL OPNEW (KODE,IDT,IACTK,NPRMS,PRMS)` (opnew.f). Between a THEN and its ENDIF the activity goes to the event's own list.
"""
function op_new!(s, idt::Integer, iactk::Integer, prms = ())
    o = _opcom(s); o === nothing && return 0
    n = length(prms); ipend = o.impl + n - 1
    (o.imgl <= o.iept + 1 && ipend <= o.itoprm) || return 0            # the FVS10 message is the engine's (errgro!)
    i = o.lopevn ? o.iept : o.imgl
    o.iact[i, 1] = iactk; o.iact[i, 4] = 0; o.iact[i, 5] = 0
    o.iact[i, 2] = n > 0 ? o.impl : 0; o.iact[i, 3] = n > 0 ? ipend : 0
    o.idate[i] = idt
    for p in prms; o.parms[o.impl] = Float32(p); o.impl += 1; end
    _op_filed!(o, i)
    return i
end
function _op_filed!(o::OpCom, i::Int)
    o.lopevn ? (o.iept -= 1) : (o.iopsrt[o.imgl] = o.imgl; o.imgl += 1)
    return
end

"`CALL OPNEWC` (opnewc.f:100-126) after the expression compiled: `args` = the PARMS arguments (event-monitor expression nodes)."
function op_newc!(s, idt::Integer, iactk::Integer, args)
    o = _opcom(s); o === nothing && return
    push!(o.exprs, args)
    i = o.lopevn ? o.iept : o.imgl
    o.iact[i, 1] = iactk; o.iact[i, 2] = -length(o.exprs); o.iact[i, 3] = 0; o.iact[i, 4] = 0; o.iact[i, 5] = 0
    o.idate[i] = idt
    _op_filed!(o, i)
    return
end

"EVIF (evif.f) once the logical expression has compiled: LOPEVN."
op_if!(s) = (o = _opcom(s); o === nothing || (o.lopevn = true); nothing)
"EVTHEN / EVALSO (evtact.f): the next activity group of the open event."
function op_then!(s)
    o = _opcom(s); o === nothing && return
    o.ilgnum > 0 && _op_close_group!(o)                                 # EVALSO: IEVACT(IEVA,5)=IEPT+1, IEVA=IEVA+1
    o.ilgnum += 1
    push!(o.ievact, (Int32(o.ievt), Int32(o.ilgnum), Int32(o.iept), Int32(0)))
    return
end
function _op_close_group!(o::OpCom)
    (ev, g, i4, _) = o.ievact[end]
    o.ievact[end] = i4 <= o.iept ? (ev, g, Int32(0), Int32(0)) : (ev, g, i4, Int32(o.iept + 1))
    o.ieva += 1
    return
end
"EVEND (evtact.f): the event is closed."
function op_endif!(s)
    o = _opcom(s); o === nothing && return
    (o.lopevn && o.ilgnum > 0) || return
    o.lopevn = false; o.ilgnum = 0; o.ievt += 1
    _op_close_group!(o)
    return
end

# ── sorting, dates and cycles ────────────────────────────────────────────────

# OPSORT (opsort.f): order IOPSRT(1:n) by date, then sequence.
_op_sort!(o::OpCom, idx, n::Integer) = sort!(view(idx, 1:Int(n)); by = i -> (o.idate[i], o.iseq[i]), alg = MergeSort)

"OPEXPN (opexpn.f): cycle numbers become years; activities without a date are copied into every cycle. Then OPCYCL."
function op_expand!(s, ncyc::Integer, iy::AbstractVector)
    o = _opcom(s); o === nothing && return
    n = o.imgl - 1
    if n > 0
        for i in 1:n
            d = Int(o.idate[i])
            (0 < d <= MAXCYC && d <= length(iy) && iy[d] > 0) && (d = Int(iy[d]))
            o.idate[i] = d; o.iseq[i] = i; o.iopsrt[i] = i
        end
        o.iseqdn = o.imgl
        _op_sort!(o, o.iopsrt, n)
        nz = count(i -> o.idate[i] <= 0, 1:n)
        if nz == n                                                      # opexpn.f:40-67
            for i in 1:n; o.idate[i] = iy[1]; end
            for ic in 2:ncyc, ip in 1:n
                k = (ic - 1) * n + ip; k > _OP_MAXACT && break
                _op_copy!(o, k, ip, Int(iy[ic]))
            end
            o.imgl = min(ncyc * n, _OP_MAXACT) + 1
        elseif nz > 0                                                   # :70-330
            k = n
            for ic in 1:ncyc, i in 1:nz
                k += 1; k > _OP_MAXACT && break
                _op_copy!(o, k, Int(o.iopsrt[i]), Int(iy[ic]))
            end
            o.iseqdn = k + 1
            for j in 1:nz                                               # the undated originals are overwritten from the end
                i = Int(o.iopsrt[j])
                for c in 1:5; o.iact[i, c] = o.iact[k, c]; end
                o.idate[i] = o.idate[k]; o.iseq[i] = o.iseq[k]
                k -= 1
            end
            _op_sort_as_left!(o, k)
            o.imgl = k + 1
        end
    end
    _op_cycl!(o, ncyc, iy)
    return
end
# opexpn.f's last OPSORT runs with LSEQ=.FALSE. on IOPSRT(1:IMG2) as the copying left it.
function _op_sort_as_left!(o::OpCom, n::Int)
    _op_sort!(o, o.iopsrt, n)
    return
end
function _op_copy!(o::OpCom, k::Int, from::Int, date::Int)
    o.idate[k] = date; o.iseq[k] = k; o.iopsrt[k] = k
    for c in 1:5; o.iact[k, c] = o.iact[from, c]; end
    if o.iact[k, 2] > 0 && o.iact[k, 1] == 33                           # COMPUTE keeps its own copy of the parameters
        i1 = Int(o.iact[k, 2]); i2 = Int(o.iact[k, 3])
        o.iact[k, 2] = o.impl
        for p in i1:i2; o.parms[o.impl] = o.parms[p]; o.impl += 1; end
        o.iact[k, 3] = o.impl - 1
    end
    return
end

function _op_cycl!(o::OpCom, ncyc::Integer, iy)                         # opcycl.f
    n = o.imgl - 1; fill!(o.imgpts, 0); n <= 0 && return
    j = 1
    for i in 1:Int(ncyc)
        (j > n || o.idate[o.iopsrt[j]] >= iy[i+1]) && continue
        o.imgpts[i, 1] = j
        while j <= n && o.idate[o.iopsrt[j]] < iy[i+1]; j += 1; end
        o.imgpts[i, 2] = j - 1
    end
    return
end

"OPCSET (opcset.f): the activities of cycle `icyc`, by code."
function op_cset!(s, icyc::Integer)
    o = _opcom(s); o === nothing && return
    o.img1 = Int(o.imgpts[icyc, 1]); o.img1 == 0 && return
    o.img2 = Int(o.imgpts[icyc, 2])
    for i in o.img1:o.img2; o.iopcyc[i] = o.iopsrt[i]; end
    sort!(view(o.iopcyc, o.img1:o.img2); by = i -> o.iact[i, 1], alg = MergeSort)
    return
end

function op_incr!(s, iy, icyc::Integer, ncyc::Integer)                  # OPINCR
    o = _opcom(s); o === nothing && return
    _op_sort!(o, o.iopsrt, o.imgl - 1); _op_cycl!(o, ncyc, iy); op_cset!(s, icyc)
    return
end

"`CALL OPADD (IDT,IACTK,ISTUS,NPRMS,PRMS,KODE)` during the run (opadd.f); OPINCR must follow as in the caller."
function op_add!(s, idt::Integer, iactk::Integer, istus::Integer, prms = ())
    o = _opcom(s); (o === nothing || idt <= 0) && return
    o.iseqdn += 1; o.iseq[o.imgl] = o.iseqdn
    i = op_new!(s, idt, iactk, prms)
    (i > 0 && !o.lopevn) && (o.iact[o.imgl-1, 4] = istus)
    return
end

"OPSCHD (opadd.f): event group `g` (its number in the keyword file) has happened in year `idt`. Returns the number scheduled."
function op_schd!(s, idt::Integer, g::Integer)
    o = _opcom(s); (o === nothing || !(1 <= g <= length(o.ievact))) && return 0
    (_, _, ip1, ip2) = o.ievact[g]; n = 0
    (ip1 * ip2 != 0) || return 0
    for ii in Int(ip1):-1:Int(ip2)
        o.iact[ii, 4] < 0 && continue
        k = o.imgl; o.iopsrt[k] = k; o.idate[k] = idt + o.idate[ii]
        o.iseqdn += 1; o.iseq[k] = o.iseqdn
        for c in 1:5; o.iact[k, c] = o.iact[ii, c]; end
        o.iact[k, 4] = 0
        if o.iact[k, 1] in (33, 427, 428, 429)                          # PRMS(1) = the date the event happened
            i1 = Int(o.iact[k, 2]); i2 = Int(o.iact[k, 3]); o.iact[k, 2] = o.impl
            i1 > 0 ? (for p in i1:i2; o.parms[o.impl] = o.parms[p]; o.impl += 1; end) : (o.impl += 1)
            o.iact[k, 3] = o.impl - 1
            o.parms[o.iact[k, 2]] = Float32(idt)
        end
        o.imgl += 1; n += 1
    end
    return n
end

# ── the consumers' side ──────────────────────────────────────────────────────

"""
    op_find!(s, iactk...) -> NTODO

`CALL OPFIND (NMYA,MYACTS,NTODO)`: this cycle's activities of these codes that are not yet done, in date order. `op_done!(s, i, year)` and
`op_del!(s, i)` then act on the i-th, as OPDONE / OPDEL1 do; `op_get(s, i)` gives its (code, date, parameters).
"""
function op_find!(s, codes::Integer...)::Int
    o = _opcom(s); o === nothing && return 0
    empty!(o.iptodo); o.ktodo = 0
    o.img1 == 0 && return 0
    for i in o.img1:o.img2
        k = Int(o.iopcyc[i])
        (o.iact[k, 4] == 0 && Int(o.iact[k, 1]) in codes) || continue
        length(o.iptodo) >= _OP_MXPTDO && break
        push!(o.iptodo, k)
    end
    sort!(o.iptodo; by = i -> (o.idate[i], o.iseq[i]), alg = MergeSort)
    o.ktodo = length(o.iptodo)
    return o.ktodo
end
op_get(s, i::Integer) = (o = _opcom(s); k = Int(o.iptodo[i]);
                         (Int(o.iact[k, 1]), Int(o.idate[k]), o.iact[k, 2] > 0 ? o.parms[o.iact[k, 2]:o.iact[k, 3]] : Float32[]))
function op_done!(s, i::Integer, idt::Integer)
    o = _opcom(s); (o === nothing || i > o.ktodo) && return
    k = Int(o.iptodo[i]); o.iseqdn += 1; o.iseq[k] = o.iseqdn
    o.iact[k, 4] = idt == 0 ? 1 : idt
    return
end
op_del!(s, i::Integer) = (o = _opcom(s); (o === nothing || i > o.ktodo) || (o.iact[Int(o.iptodo[i]), 4] = -1); nothing)
"OPCHPR (opfind.f): the i-th found activity's parameters are replaced."
function op_chpr!(s, i::Integer, prms)
    o = _opcom(s); (o === nothing || i > o.ktodo) && return
    k = Int(o.iptodo[i]); o.iact[k, 2] < 0 && return
    o.iact[k, 2] = o.impl
    for p in prms; o.parms[o.impl] = Float32(p); o.impl += 1; end
    o.iact[k, 3] = o.impl - 1
    return
end
"OPEVAL (opeval.f): the i-th found activity's PARMS expression has these values (`nothing` ⇒ it failed: deleted)."
function op_eval!(s, i::Integer, vals)
    o = _opcom(s); (o === nothing || i > o.ktodo) && return
    k = Int(o.iptodo[i]); o.iact[k, 2] < 0 || return
    if vals === nothing; o.iact[k, 2] = 0; o.iact[k, 3] = 0; o.iact[k, 4] = -1; return; end
    o.iact[k, 2] = o.impl
    for p in vals; o.parms[o.impl] = Float32(p); o.impl += 1; end
    o.iact[k, 3] = o.impl - 1
    return
end
"Every activity of these codes due this cycle is done in `year` (a consumer that fires them all)."
op_done_all!(s, year::Integer, codes::Integer...) = (_opcom(s) === nothing || (for i in 1:op_find!(s, codes...); op_done!(s, i, year); end); nothing)
