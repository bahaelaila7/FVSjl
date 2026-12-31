# =============================================================================
# debug_trace_ext.jl — DEBUG trace of the extensions: the replay.
#
# FVSjl runs some extension routines in another order than FVS, or keeps only their results: FMMAIN's reports, for one, are made
# at several seams of the cycle. Their trace is therefore written by a replay: a copy of the stand is taken where FVS calls the
# routine, the same functions run on it in FVS's order, and only the trace text is kept (`tr_replay`). The stand itself does not
# change. `dbgr`/`trf`/`trl` are `dbg`/`rpt`/`rptl` for text that is written in a replay only.
# =============================================================================

@inline _tr_on(s)::Bool = (m = _mrep(s); m !== nothing && haskey(m.e::Dict{Symbol,Any}, :trace))   # no report store: a run that writes the summary only
@inline dbgr(s, sub::String)::Bool = dbg_any(s) && _tr_on(s) && dbg(s, sub)
@inline dbgr(s, sub::String, icyc::Integer)::Bool = dbg_any(s) && _tr_on(s) && dbg(s, sub, icyc)
_tr_out(s) = _mrep(s).e[:trace]::IOBuffer
trf(s, f::String, list...) = (ffmt(_tr_out(s), f, list...); nothing)
trl(s, list...) = (print(_tr_out(s), list_directed(list...)); nothing)

# A copy of the stand with its own report store; the text of the report stays with the original.
function _tr_copy(s::StandState; svs::Bool = false)
    x = s.control.ev_x; m = _mrep(s); ppe = x.ppe; sv = s.svs; out = m.out
    sec = m.sec                                                          # a replay has Fortran's order: no steps (`dbg_sec!`)
    x.mrep = nothing; x.ppe = nothing; svs || (s.svs = nothing); m.out = IOBuffer(); m.sec = nothing
    try
        c = deepcopy(s); mc = deepcopy(m)
        c.control.ev_x.mrep = mc; mc.e[:tr_copy] = true
        return c
    finally
        x.mrep = m; x.ppe = ppe; s.svs = sv; m.out = out; m.sec = sec
    end
end

"""
    tr_replay(f, s) -> String

Run `f(copy of s)` with the replay's trace on and return the trace text. The copy has no SVS objects unless `svs`.
"""
function tr_replay(f, s::StandState; svs::Bool = false)::String
    c = _tr_copy(s; svs)
    _mrep(c).e[:trace] = _mrep(c).out                                    # the routines' own messages fall in their place
    f(c)
    return String(take!(_tr_out(c)))
end
# Within a replay: run `f` on another copy, for a call whose effect must not stay. Its trace goes to the same text.
function tr_sub(f, s::StandState)
    io = _tr_out(s); delete!(_mrep(s).e, :trace)
    c = _tr_copy(s)
    _mrep(s).e[:trace] = io; _mrep(c).e[:trace] = io; _mrep(c).out = io                      # (the routines' own messages too)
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
# Outside a replay: run `f` with the replay's trace going straight to the report.
function tr_direct(f, s)
    m = _mrep(s); m.e[:trace] = m.out
    try
        return f()
    finally
        delete!(m.e, :trace)
    end
end
# Run `f` with its text in step `k` of the cycle (`dbg_sec!`), then go back to the step before.
function tr_sec(f, s, k::Symbol)
    (dbg_any(s) && _mrep(s).sec !== nothing) || return f()
    k0 = dbg_sec!(s, k)
    try
        return f()
    finally
        dbg_sec!(s, k0)
    end
end
# Run `f` without the text it writes when the replay has written it (`drop`).
function tr_hold(f, s, drop::Bool = false)
    (drop && dbg_any(s)) || return f()
    m = _mrep(s); out = m.out; sec = m.sec; m.out = IOBuffer(); m.sec = nothing
    try
        return f()
    finally
        m.out = out; m.sec = sec
    end
end
# Text that FVS writes later than the replay makes it: kept, and written by `tr_release!`.
tr_keep!(s, txt::String) = (isempty(txt) || (_mrep(s).e[:tr_later] = get(_mrep(s).e, :tr_later, "") * txt); nothing)
function tr_release!(s)
    m = _mrep(s); (m === nothing || !haskey(m.e, :tr_later)) && return
    tr_sec(() -> print(m.out, pop!(m.e, :tr_later)::String), s, :fmmain)
    return
end
# Text of a step that FVSjl runs after the cycle's text is out: `tr_slot!` marks its place, `tr_fill!` puts it there.
const _TR_SLOT = "\x04\x04"
tr_slot!(s, k::Symbol) = tr_sec(() -> print(_mrep(s).out, _TR_SLOT), s, k)
function tr_fill!(f, s)
    dbg_any(s) || return f()
    m = _mrep(s); out = m.out; m.out = IOBuffer()
    try
        return f()
    finally
        x = String(take!(m.out)); m.out = out; b = String(take!(out)); r = findlast(_TR_SLOT, b)
        r === nothing ? print(out, b, x) : print(out, SubString(b, 1, prevind(b, first(r))), x, SubString(b, last(r) + 1))
    end
end
# Within a replay: run `f`, a step that belongs to another routine's text, without any output.
function tr_void(f, s)
    m = _mrep(s); out = m.out; m.out = IOBuffer()
    try
        return tr_mute(f, s)
    finally
        m.out = out
    end
end
