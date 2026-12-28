# =============================================================================
# debug_trace_ext.jl — DEBUG trace of the extensions: the replay.
#
# FVSjl runs some extension routines in another order than FVS, or keeps only their results: FMMAIN's reports, for one, are made
# at several seams of the cycle. Their trace is therefore written by a replay: a copy of the stand is taken where FVS calls the
# routine, the same functions run on it in FVS's order, and only the trace text is kept (`tr_replay`). The stand itself does not
# change. `dbgr`/`trf`/`trl` are `dbg`/`rpt`/`rptl` for text that is written in a replay only.
# =============================================================================

@inline _tr_on(s)::Bool = haskey(_mrep(s).e::Dict{Symbol,Any}, :trace)
@inline dbgr(s, sub::String)::Bool = dbg_any(s) && _tr_on(s) && dbg(s, sub)
@inline dbgr(s, sub::String, icyc::Integer)::Bool = dbg_any(s) && _tr_on(s) && dbg(s, sub, icyc)
_tr_out(s) = _mrep(s).e[:trace]::IOBuffer
trf(s, f::String, list...) = (ffmt(_tr_out(s), f, list...); nothing)
trl(s, list...) = (print(_tr_out(s), list_directed(list...)); nothing)

# A copy of the stand with its own report store; the text of the report stays with the original.
function _tr_copy(s::StandState)
    x = s.control.ev_x; m = _mrep(s); ppe = x.ppe; sv = s.svs; out = m.out
    x.mrep = nothing; x.ppe = nothing; s.svs = nothing; m.out = IOBuffer()
    try
        c = deepcopy(s); mc = deepcopy(m)
        c.control.ev_x.mrep = mc
        return c
    finally
        x.mrep = m; x.ppe = ppe; s.svs = sv; m.out = out
    end
end

"""
    tr_replay(f, s) -> String

Run `f(copy of s)` with the replay's trace on and return the trace text.
"""
function tr_replay(f, s::StandState)::String
    c = _tr_copy(s)
    _mrep(c).e[:trace] = _mrep(c).out                                    # the routines' own messages fall in their place
    f(c)
    return String(take!(_tr_out(c)))
end
# Within a replay: run `f` on another copy, for a call whose effect must not stay. Its trace goes to the same text.
function tr_sub(f, s::StandState)
    io = _tr_out(s); delete!(_mrep(s).e, :trace)
    c = _tr_copy(s)
    _mrep(s).e[:trace] = io; _mrep(c).e[:trace] = io
    return f(c)
end
# Within a replay: run `f` without trace (when `q`).
function tr_mute(f, s, q::Bool = true)
    (q && s !== nothing && _mrep(s) !== nothing && _tr_on(s)) || return f()
    io = _tr_out(s); delete!(_mrep(s).e, :trace)
    try
        return f()
    finally
        _mrep(s).e[:trace] = io
    end
end
# Run `f` with the report text it writes held back until `tr_unhold!`, or dropped when the replay has written it (`drop`).
function tr_hold(f, s, drop::Bool = false)
    m = _mrep(s); (m === nothing || !dbg_any(s)) && return f()
    out = m.out; m.out = IOBuffer()
    try
        return f()
    finally
        txt = String(take!(m.out)); m.out = out
        drop || isempty(txt) || (m.e[:tr_hold] = get(m.e, :tr_hold, "") * txt)
    end
end
function tr_unhold!(s)
    m = _mrep(s); (m === nothing || !haskey(m.e, :tr_hold)) && return
    print(m.out, pop!(m.e, :tr_hold)::String)
    return
end
# Text that FVS writes later than the replay makes it: kept, and written by `tr_release!`.
tr_keep!(s, txt::String) = (isempty(txt) || (_mrep(s).e[:tr_later] = get(_mrep(s).e, :tr_later, "") * txt); nothing)
function tr_release!(s)
    m = _mrep(s); (m === nothing || !haskey(m.e, :tr_later)) && return
    print(m.out, pop!(m.e, :tr_later)::String)
    return
end
