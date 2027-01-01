# =============================================================================
# opcom.jl — FVS's option processor store (COMMON /OPCOM/; base/op*.f), kept beside the engine for the main report.
#
# The engine schedules and fires activities from its own containers. The report's ACTIVITY SCHEDULE and ACTIVITY SUMMARY (oplist.f)
# list every activity in FVS's own order with its parameters and disposition, so the store is ported as FVS has it: the keyword
# handlers record each CALL OPNEW / OPNEWC / OPCACT, the event monitor its OPSCHD, and each consumer its OPFIND / OPDONE / OPDEL1.
# Everything here is a no-op unless a report was asked for, and never feeds back into the engine, but for the room it leaves an expression (`ev_compile`).
# =============================================================================

const _OP_MAXACT = 4000
const _OP_MAXPRM = 7999
const _OP_MXPTDO = 500
const _OP_MAXCOD = 6000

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
    cyc::Int32                     # the cycle now running, and per activity when it was scheduled or done (cycle, place in FVS's cycle)
    phase::Vector{Tuple{Int32,Int32}}
    moved::Dict{Int,Int}           # landscape runs: activities that a cycle other than their own finds, with the date the engine has for them (engine/ppe_dates.jl)
    twice::Set{Int}                # and those that a cycle finds twice
    stale::Bool                    # IMGPTS is that of another part of the stand
    icod::Int                      # ICOD, the next free place in IEVCOD; the instructions of each compiled expression with its place
    codes::IdDict{Any,Tuple{Int,Vector{Int}}}
    ifloc::Vector{Int}             # IEVNTS(·,1)
    icact::Int                     # ICACT, the next free place in CACT
    cstr::Dict{Int,String}         # CACT: the string at a place (IACT(I,5))
end
OpCom() = OpCom(zeros(Int32, _OP_MAXACT, 5), zeros(Int32, _OP_MAXACT), zeros(Int32, _OP_MAXACT), zeros(Int32, _OP_MAXACT),
                zeros(Int32, _OP_MAXACT), zeros(Int32, MAXCYC, 2), zeros(Float32, _OP_MAXPRM), Any[], Int32[], 0,
                1, 1, _OP_MAXPRM, _OP_MAXACT, 0, 0, 0, false, 1, 1, 0, NTuple{4,Int32}[], 0, Int32(0), fill((Int32(0), Int32(0)), _OP_MAXACT), Dict{Int,Int}(), Set{Int}(), false, 1, IdDict{Any,Tuple{Int,Vector{Int}}}(), Int[], 1, Dict{Int,String}())

@inline _opcom(s) = (m = s.control.ev_x.mrep; m === nothing ? nothing : m.op::OpCom)

# ── keyword time ─────────────────────────────────────────────────────────────

"""
    op_new!(s, idt, iactk, prms = ())

`CALL OPNEW (KODE,IDT,IACTK,NPRMS,PRMS)` (opnew.f). Between a THEN and its ENDIF the activity goes to the event's own list.
"""
function op_new!(s, idt::Integer, iactk::Integer, prms = ())
    o = _opcom(s); o === nothing && return 0
    n = length(prms); ipend = o.impl + n - 1; D = dbg_any(s); D && dbg_opnew!(s, o, idt, iactk, n, ipend, 0, true)
    (o.imgl <= o.iept + 1 && ipend <= o.itoprm) || (D && dbg_opnew!(s, o, idt, iactk, n, ipend, 0, false); return 0)            # the FVS10 message is the engine's (errgro!)
    i = o.lopevn ? o.iept : o.imgl
    o.iact[i, 1] = iactk; o.iact[i, 4] = 0; o.iact[i, 5] = 0
    o.iact[i, 2] = n > 0 ? o.impl : 0; o.iact[i, 3] = n > 0 ? ipend : 0
    o.idate[i] = idt
    for p in prms; o.parms[o.impl] = Float32(p); o.impl += 1; end
    _op_filed!(o, i)
    D && dbg_opnew!(s, o, idt, iactk, n, ipend, i, false)
    return i
end
function _op_filed!(o::OpCom, i::Int)
    o.lopevn ? (o.iept -= 1) : (o.iopsrt[o.imgl] = o.imgl; o.imgl += 1)
    return
end

"`CALL OPCACT (KODE,CSTR)` (opcact.f): the character string of the activity filed last."
function op_cact!(s, str::AbstractString)
    o = _opcom(s); o === nothing && return
    c = rstrip(str, ' '); n = ncodeunits(c)
    dbg(s, "OPCACT") && rpt(s, "(' IN OPCACT: ICACT=',I4,' MXCACT=',I6,' LOPEVN=',L2,' IMPL=',I4,' IEPT=',I5,' CSTR=',A)",
                            o.icact, 10000, o.lopevn, o.impl, o.iept, c)
    n + o.icact > 10000 && return
    o.iact[o.lopevn ? o.iept + 1 : o.imgl - 1, 5] = o.icact; o.cstr[o.icact] = c; o.icact += n + 1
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

# OPSORT (opsort.f, LSEQ=.FALSE.): order INDEX(1:n) by date, then sequence. A quicksort, kept step by step: a finished activity
# may carry the number of one that is not (ISEQDN restarts at IMG2+1), and only these steps give live's order of such a pair.
function _op_sort!(o::OpCom, index, n::Integer)
    a = o.idate; a2 = o.iseq; stack = Tuple{Int,Int}[]; il = 1; iu = Int(n)
    n < 2 && return
    lt(x, y) = (a[x], a2[x]) < (a[y], a2[y])
    @inbounds while true
        if iu > il + 1
            ip = (il + iu) ÷ 2; p = index[ip]; index[ip] = index[il]; kl = il; ku = iu
            while true
                kl += 1
                while kl <= ku && !lt(p, index[kl]); kl += 1; end                # :60
                kl > ku && break
                while ku >= kl && !lt(index[ku], p); ku -= 1; end                # :70
                ku < kl && break
                index[kl], index[ku] = index[ku], index[kl]; ku -= 1             # :80
            end
            index[il] = index[ku]; index[ku] = p
            if ku <= ip; push!(stack, (ku + 1, iu)); iu = ku - 1                 # the shorter part first
            else push!(stack, (il, ku - 1)); il = ku + 1; end
            continue
        elseif iu > il
            lt(index[iu], index[il]) && ((index[il], index[iu]) = (index[iu], index[il]))
        end
        isempty(stack) && return
        il, iu = pop!(stack)
    end
end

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
            o.imgl = min(ncyc * n, _OP_MAXACT) + 1; o.iseqdn = o.imgl           # docs/patches/opexpn_iseqdn.patch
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
            _op_sort!(o, o.iopsrt, k)                                   # LSEQ=.FALSE.: on IOPSRT as the copying left it
            o.imgl = k + 1
        end
    end
    _op_cycl!(o, ncyc, iy)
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
    n = o.imgl - 1; fill!(o.imgpts, 0); o.stale = false; n <= 0 && return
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
    o.cyc = icyc
    ppe_opsrt!(s, o)
    o.img1 = icyc > MAXCYC ? 0 : Int(o.imgpts[icyc, 1]); o.img1 == 0 && return          # after the last cycle of a run of 40: opcset.f:35 reads beyond IMGPTS(MAXCYC,2); no activity is due there
    o.img2 = Int(o.imgpts[icyc, 2])
    for i in o.img1:o.img2; o.iopcyc[i] = o.iopsrt[i]; end
    ppe_opcset!(s, o)
    o.img1 == 0 && return
    sort!(view(o.iopcyc, o.img1:o.img2); by = i -> o.iact[i, 1], alg = MergeSort)
    return
end

function op_incr!(s, iy, icyc::Integer, ncyc::Integer)                  # OPINCR
    o = _opcom(s); o === nothing && return
    _op_sort!(o, o.iopsrt, o.imgl - 1); _op_cycl!(o, ncyc, iy); op_cset!(s, icyc)
    isempty(o.moved) || ppe_redate!(s)
    return
end

"`CALL OPADD (IDT,IACTK,ISTUS,NPRMS,PRMS,KODE)` during the run (opadd.f); OPINCR must follow as in the caller."
function op_add!(s, idt::Integer, iactk::Integer, istus::Integer, prms = (); rank::Integer = _OP_OWN)
    o = _opcom(s); (o === nothing || idt <= 0) && return
    o.iseqdn += 1; o.iseq[o.imgl] = o.iseqdn
    i = op_new!(s, idt, iactk, prms)
    (i > 0 && !o.lopevn) && (o.iact[o.imgl-1, 4] = istus; o.phase[o.imgl-1] = (o.cyc, rank != _OP_OWN ? Int32(rank) : get(_OP_RANK, Int(iactk), Int32(40))))
    return
end

"OPCOPY (opadd.f): every activity `iactk` dated `y1` that is not deleted is copied, not done, to `y2`; then OPINCR."
function op_copy!(s, iactk::Integer, y1::Integer, y2::Integer)
    o = _opcom(s); o === nothing && return
    for ii in 1:o.imgl-1
        i = Int(o.iopsrt[ii])
        (Int(o.iact[i, 1]) == iactk && Int(o.idate[i]) == y1 && o.iact[i, 4] >= 0) || continue
        k = o.imgl
        o.iopsrt[k] = k; o.idate[k] = y2; o.iseq[k] = k; o.phase[k] = (Int32(0), Int32(0))
        for c in 1:5; o.iact[k, c] = o.iact[i, c]; end
        o.iact[k, 4] = 0; o.imgl += 1
    end
    op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
    return
end
"OPREDT (opadd.f): the activities `iactk` dated `y1` and not yet done get the date `y2`; then OPINCR."
function op_redt!(s, iactk::Integer, y1::Integer, y2::Integer)
    o = _opcom(s); o === nothing && return
    for i in 1:o.imgl-1
        (Int(o.idate[i]) == y1 && Int(o.iact[i, 1]) == iactk && o.iact[i, 4] == 0) && (o.idate[i] = y2)
    end
    op_incr!(s, _op_iy(s), Int(s.control.cycle) + 1, _op_ncyc(s))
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
        o.iseqdn += 1; o.iseq[k] = o.iseqdn; o.phase[k] = (o.cyc, s.control.ev_phase == Int32(2) ? Int32(50) : Int32(10))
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
# FVS stamps an activity with a running number (ISEQDN) when it is done, and activities of one year are listed in that order. The
# engine reaches some consumers in another order than FVS within a cycle, so the place of the consumer in FVS's cycle counts first.
const _OP_OWN = -100                                     # the rank of the activity's code; the places before cycle 1 (fvs.f:207-356) are negative
const _OP_RANK = Dict{Int,Int32}(
    120 => 1, 445 => 2, 444 => 6, 33 => 10, 101 => 10, 102 => 10, 2605 => 12, 2609 => 12,   # GRINCR … EVMON, ECSTATUS
    2501 => 20, 2520 => 20, 200 => 21, 2002 => 22, 199 => 25, 198 => 25, 249 => 26, 250 => 55, 555 => 57, 2208 => 58, 2209 => 58, 2210 => 78, 82 => 60, 91 => 61, 2803 => 62, 2005 => 63,    # CUTS, COMCUP, MPBGO, DFBGO (grincr.f:405-408), DFBWIN (gradd.f:72), DGDRIV
    92 => 64, 2004 => 65, 93 => 66, 96 => 67, 98 => 68, 99 => 69, 94 => 70, 2801 => 71, 97 => 72, 260 => 73,                  # HTGF, REGENT, MORTS, FFERT
    2001 => 80, 2006 => 81, 2003 => 82, 2150 => 83, 2151 => 83, 2153 => 83, 2157 => 83, 2554 => 84, 2521 => 85, 2548 => 85, 2553 => 85, 2523 => 86, 2530 => 87,               # MISTOE, FMMAIN
    2549 => 88, 2538 => 89, 2525 => 90, 2529 => 91, 2539 => 92, 2550 => 93, 2506 => 94, 2507 => 95, 2505 => 96, 2512 => 98, 2522 => 100,
    2608 => 122, 2607 => 122, 2430 => 104, 2414 => 106, 2415 => 107, 2416 => 107, 2417 => 107, 2432 => 107, 2403 => 108, 2431 => 109, 2401 => 109, 2402 => 109,         # ECCALC (gradd.f:239); RDTREG (rdtreg.f:113-130; within CUTS rdspup.f:99)
    1001 => 103, 1002 => 103, 1003 => 103, 1004 => 103, 1005 => 103, 1006 => 103, 1007 => 103, 1008 => 103, 1009 => 103, 1010 => 103,   # BRTREG
    110 => 110, 111 => 110, 215 => 111, 216 => 111, 900 => 112, 2802 => 113, 432 => 114, 95 => 115, 440 => 115, 442 => 115, 450 => 116,
    427 => 117, 428 => 117, 429 => 117, 491 => 118, 493 => 119, 430 => 120, 431 => 120, 81 => 125, 90 => 126,                 # ESNUTR, ESTAB, CROWN, CWIDTH
    443 => 130, 2007 => 131, 80 => 132, 204 => 133)                                                                           # FVS after GRADD
function _op_mark!(o::OpCom, k::Int, idt::Integer, rank::Integer = _OP_OWN)
    o.iseqdn += 1; o.iseq[k] = o.iseqdn; c = Int(o.iact[k, 1])
    c == 2804 && (rank = o.phase[k] == (o.cyc, 10) ? 49 : o.phase[k] == (o.cyc, 50) ? 71 : 8)    # MXDENMLT: SDICAL ahead of EVMON (grincr.f:243); what an event adds in this cycle waits for the next SDICAL (:332, MORTS)
    o.phase[k] = (o.cyc, rank != _OP_OWN ? Int32(rank) : get(_OP_RANK, c, 200 <= c < 249 ? Int32(23) : Int32(40)))
    o.iact[k, 4] = idt == 0 ? 1 : idt
    return
end
function op_done!(s, i::Integer, idt::Integer; rank::Integer = _OP_OWN)
    o = _opcom(s); (o === nothing || i > o.ktodo) && return
    _op_mark!(o, Int(o.iptodo[i]), idt, rank)
    return
end
op_del!(s, i::Integer) = (o = _opcom(s); (o === nothing || i > o.ktodo) || (o.iact[Int(o.iptodo[i]), 4] = -1); nothing)
"Every activity of these codes due this cycle is done in `year` (a consumer that fires them all)."
op_done_all!(s, year::Integer, codes::Integer...; rank::Integer = _OP_OWN) = (_opcom(s) === nothing || (for i in 1:op_find!(s, codes...); op_done!(s, i, year; rank); end); nothing)

# This cycle's first activity `code` not yet done, preferably the one with these parameters (the engine names its own copy).
function _op_row(o::OpCom, code::Integer, prms)
    o.img1 == 0 && return 0
    first = 0
    for i in o.img1:o.img2
        k = Int(o.iopcyc[i])
        (Int(o.iact[k, 1]) == code && o.iact[k, 4] == 0) || continue
        first == 0 && (first = k)
        n = min(length(prms), Int(o.iact[k, 2]) > 0 ? Int(o.iact[k, 3] - o.iact[k, 2]) + 1 : 0)
        all(j -> isequal(o.parms[o.iact[k, 2]+j-1], Float32(prms[j])), 1:n) && return k
    end
    return first
end
"The engine has used (`year`), or refused (`year = -1`), its copy of one activity; `chpr` = parameters written back (OPCHPR)."
function op_act!(s, code::Integer, prms, year::Integer; chpr = nothing, rank::Integer = _OP_OWN)
    o = _opcom(s); o === nothing && return
    k = _op_row(o, code, prms); k == 0 && return
    if chpr !== nothing && o.iact[k, 2] >= 0
        o.iact[k, 2] = o.impl; for p in chpr; o.parms[o.impl] = Float32(p); o.impl += 1; end; o.iact[k, 3] = o.impl - 1
    end
    if o.iact[k, 2] < 0 && !isempty(prms)                               # evaluated at this OPGET
        o.iact[k, 2] = o.impl; for p in prms; o.parms[o.impl] = Float32(p); o.impl += 1; end; o.iact[k, 3] = o.impl - 1
    end
    year < 0 ? (o.iact[k, 4] = -1) : _op_mark!(o, k, year, rank)
    return
end
"OPDON2 / OPDEL2 (opget2.f): the same for an activity of any cycle, by code and date."
function op_dated!(s, code::Integer, date::Integer, prms, year::Integer; don2::Bool = false, rank::Integer = _OP_OWN)      # don2: OPDON2 cancels, which takes a sequence number
    o = _opcom(s); o === nothing && return
    best = 0
    for ii in 1:o.imgl-1
        k = Int(o.iopsrt[ii])
        (Int(o.iact[k, 1]) == code && o.iact[k, 4] == 0 && get(o.moved, k, Int(o.idate[k])) == date) || continue
        n = min(length(prms), Int(o.iact[k, 2]) > 0 ? Int(o.iact[k, 3] - o.iact[k, 2]) + 1 : 0)
        m = all(j -> isequal(o.parms[o.iact[k, 2]+j-1], Float32(prms[j])), 1:n)
        (best == 0 || m) && (best = k); m && break
    end
    best == 0 && return
    year < 0 && !don2 ? (o.iact[best, 4] = -1) : _op_mark!(o, best, year, rank)
    return
end
"OPEVAL: the PARMS arguments `args` of a waiting activity have these values (`nothing`: undefined, the activity is deleted)."
function op_parms!(s, args, vals)
    o = _opcom(s); (o === nothing || o.img1 == 0) && return
    for i in o.img1:o.img2
        k = Int(o.iopcyc[i])
        (o.iact[k, 2] < 0 && o.iact[k, 4] >= 0 && o.exprs[-o.iact[k, 2]] === args) || continue    # (the report may have it done already)
        o.iact[k, 2] = 0; o.iact[k, 3] = 0
        vals === nothing && (o.iact[k, 4] = -1; return)
        isempty(vals) && return
        o.iact[k, 2] = o.impl; for p in vals; o.parms[o.impl] = Float32(p); o.impl += 1; end; o.iact[k, 3] = o.impl - 1
        return
    end
    return
end

"""
OPNEW does not set ISEQ (what OPSORT sorts activities of one date on) and no routine clears it between stands, so an activity that a model
files during the run (the budworm's years, bwedr.f:255) sorts by what the stand before left in its place, 0 in a first stand.
"""
function op_carry_iseq!(s::StandState, prev::StandState)
    o = _opcom(s); q = _opcom(prev); (o === nothing || q === nothing) && return
    k = o.imgl; k <= length(o.iseq) && copyto!(o.iseq, k, q.iseq, k, length(o.iseq) - k + 1)
    return
end
