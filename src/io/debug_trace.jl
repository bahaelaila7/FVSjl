# =============================================================================
# debug_trace.jl — the DEBUG keywords: which routines write their trace, and the writers.
#
# FVS asks `CALL DBCHK (DEBUG,'HTGF',4,ICYC)` at the head of a routine and then writes with IF(DEBUG) WRITE(JOSTND,...). Here:
#     dbg(s, "HTGF") && rpt(s, "(' ENTERING HTGF',I3)", icyc)          # WRITE(JOSTND,format)
#     dbg(s, "HTGF") && rptl(s, "IN HTGF, H=", h)                      # WRITE(JOSTND,*)
# Without a main report, or without a DEBUG card, `dbg` is one test for `nothing`; ask it once, ahead of a loop over trees.
# The trace goes to the main report. It never changes a result: no random draw and no assignment may depend on it.
# =============================================================================

# COMMON /DBSTK/, /DBCHR/ (DBSTK.F77): names and cycles as text in SUBNAM(1:ITOP). Every {v}/grinit.f calls DBINIT, which sets ITOP = 0 and
# leaves the text: DBSCAN's INDEX looks at all of SUBNAM, so once a stand has a DEBUG card of its own, the names of earlier cards that its
# own do not overwrite count again (also after NODEBUG). The stack belongs to the run (`KeywordReader.dbstk`).
mutable struct DbStack
    subnam::Vector{UInt8}                 # SUBNAM*255; DBINIT leaves the text behind ITOP in place
    itop::Int                             # ITOP
    wk4::Vector{Float32}                  # values the trace prints that FVSjl does not keep (debug_trace_base.jl)
    sdi::Vector{Float32}                  # BTSDIX, SDIBC, SDIBC2
    ieqn::Base.RefValue{Int}              # IEQN of sdical.f
    itodo::Base.RefValue{Int}             # ITODO of morts.f
    saved::Dict{Symbol,Any}               # other SAVEd locals
end
DbStack(v::AbstractVariant) = DbStack(zeros(UInt8, 255), 0, zeros(Float32, variant_maxtre(v) + 1), zeros(Float32, 3), Ref(0), Ref(0), Dict{Symbol,Any}())
const _DB_ALLSUB = "\$**SUB"              # ALLSUB (dbinit.f)

_db_ch2(icyc::Int) = 0 <= icyc <= 99 || -9 <= icyc < 0 ? lpad(string(icyc), 2) : "**"      # ch2num.f: I2

# dbadd.f: false = the 255 characters are full (IRC=2)
function _dbadd!(d::DbStack, sub::AbstractString, icyc::Int)::Bool
    n = ncodeunits(sub)
    d.itop + n + 4 < 255 || return false
    copyto!(d.subnam, d.itop + 1, codeunits(string(sub, ' ', _db_ch2(icyc), ' ')), 1, n + 4)
    d.itop += n + 4
    return true
end

# dbscan.f: INDEX of 'name cc ' in SUBNAM, for this cycle or for cycle 0 (all). A name also answers for a longer one that ends with it.
function _dbscan(d::DbStack, sub::AbstractString, icyc::Int)::Bool
    0 < ncodeunits(sub) <= 20 && d.itop > 0 || return false
    has(c) = findfirst(codeunits(string(sub, ' ', _db_ch2(c), ' ')), d.subnam) !== nothing
    return has(icyc) || (icyc != 0 && has(0))
end

# dbchk.f
_dbchk(d::DbStack, sub::AbstractString, icyc::Int)::Bool =
    d.itop > 0 && (_dbscan(d, _DB_ALLSUB, 0) || _dbscan(d, _DB_ALLSUB, icyc) || _dbscan(d, sub, icyc))

@inline """
    dbg(s, "ROUTINE", icyc = dbg_icyc(s)) -> Bool

`CALL DBCHK (DEBUG,'ROUTINE',n,ICYC)`: does this stand's DEBUG card ask for the trace of the routine in this cycle?
"""
function dbg(s, sub::String, icyc::Integer = dbg_icyc(s))::Bool
    s === nothing && return false
    m = _mrep(s); m === nothing && return false
    d = m.dbstk::Union{Nothing,DbStack}; d === nothing && return false
    return _dbchk(d, sub, Int(icyc))
end
# Is there any DEBUG card at all? For code that has to keep values for a later trace.
@inline dbg_any(s)::Bool = s !== nothing && (m = _mrep(s); m !== nothing && (d = m.dbstk::Union{Nothing,DbStack}; d !== nothing && d.itop > 0))
# ICYC of /CONTRL/: 0 while the keywords are read and the stand is set up, then 1 to NCYC.
dbg_icyc(s)::Int = s === nothing || _mrep(s) === nothing ? 0 : _mrep(s).icyc
dbg_icyc!(s, icyc::Integer) = (m = _mrep(s); m === nothing || (m.icyc = Int(icyc)); nothing)

# ── the unit of the report ───────────────────────────────────────────────────────────────────────────────────────────
# Field 3 of a DEBUG card: JOSTND = that unit (initre.f:1068), for the rest of the run. What was written before stays in the main report.
function mr_unit!(s, unit::Int)
    m = _mrep(s); (m === nothing || m.kr === nothing || m.kr.jostnd == unit) && return
    push!(m.parts, (m.kr.jostnd, take!(m.out))); m.kr.jostnd = unit
    return
end
"The stand's report so far, as far as it belongs to the main report (unit 16); the rest goes to the files of its units.
`stopped`: of the steps of a cycle that is still running only what `dbg_stop!` has written."
function mr_take!(s; stopped::Bool = false)::Vector{UInt8}
    m = _mrep(s); stopped || dbg_flush!(s); o = m.sec isa DbgSections ? m.sec.base : m.out
    (m.kr === nothing || (isempty(m.parts) && m.kr.jostnd == 16)) && return take!(o)
    push!(m.parts, (m.kr.jostnd, take!(o))); b = UInt8[]
    for (u, x) in m.parts
        u == 16 ? append!(b, x) : unit_text!(m.kr, u, x)
    end
    empty!(m.parts)
    return b
end
function unit_text!(kr, unit::Int, x::Vector{UInt8})
    isempty(x) && return
    unit == 6 && (print(stdout, String(x)); return)
    unit == 0 && (print(stderr, String(x)); return)
    unit < 0 && return                                                    # gfortran stops: no such unit
    unit_write!(kr, _input_unit(kr, unit) ? "fort.$unit" : get!(kr.units, unit, "fort.$unit"), String(x))
    return
end

# fvs.f:60-86, before INITRE: the names of the stand before are still there, and a run ends in a call of FVS that finds STOP.
function dbg_new_stand!(s, kr)
    m = _mrep(s); m.kr = kr; d = kr.dbstk::Union{Nothing,DbStack}; d === nothing && return
    _dbchk(d, "MAIN", 0) && print(m.out, list_directed("In FVS, IRSTRTCD=", 0, " IRTNCD=", 0))
    d.itop = 0                                                            # GRINIT: DBINIT
    return
end

"WRITE(JOSTND,*) list on the stand's main report."
function rptl(s, list...)
    s === nothing && return
    m = _mrep(s); m === nothing && return
    print(m.out, list_directed(list...))
    return
end

"""
    list_directed(items...) -> String

One record as gfortran 16 writes it with FORMAT *: a leading blank, INTEGER*4 in 11 columns after a blank, REAL*4 with 9 and REAL*8 with 17
digits, LOGICAL as T or F, a text directly after another text and after a blank otherwise. Lines are not broken. Arrays and tuples are written
element by element. Pass CHARACTER variables with their Fortran length.
"""
function list_directed(items...)::String
    io = IOBuffer(); a = Any[]; for x in items; _fmt_flat!(a, x); end
    text = false; first = true
    for x in a
        if x isa AbstractString || x isa AbstractChar
            (first || !text) && print(io, ' '); print(io, x); text = true
        else
            print(io, ' '); text = false
            x isa Bool ? print(io, x ? 'T' : 'F') :
            x isa Int16 ? print(io, lpad(string(x), 6)) :
            x isa Integer ? print(io, lpad(string(x), 11)) :
            x isa Float64 ? print(io, _ld_real8(x)) : print(io, _ld_real(Float32(x)))
        end
        first = false
    end
    println(io)
    return String(take!(io))
end
# REAL*8: 17 digits in 25 columns, F with five blanks from 0.1 up to 1E17, else three digits of exponent
function _ld_real8(x::Float64)::String
    isfinite(x) || return lpad(isnan(x) ? "NaN" : x > 0 ? "Infinity" : "-Infinity", 25)
    x == 0 && return lpad(signbit(x) ? "-0.0000000000000000" : "0.0000000000000000", 20) * "     "
    e = parse(Int, split(@sprintf("%.16e", abs(x)), 'e')[2])
    -1 <= e < 17 && return lpad(Printf.format(Printf.Format("%#." * string(16 - e) * "f"), x), 20) * "     "
    m, p = split(@sprintf("%.16E", x), 'E'); q = parse(Int, p)
    return lpad(string(m, 'E', q < 0 ? '-' : '+', lpad(abs(q), 3, '0')), 25)
end

# initre.f option 20 (:1065-1088): DEBUG. dbprse.f reads the names, dball.f takes all routines. Field 1 = cycle, field 2 = names follow.
function _kw_debug!(s, rec, kr)
    rec.present[3] && mr_unit!(s, Int(_ifx(rec.values[3])))
    k = Int(_ifx(rec.values[1])); (k < 0 || k > MAXCYC) && (k = 0)
    k == 0 ? ke(s, 3010, _a8(rec.name)) : ke(s, 3020, _a8(rec.name), k)
    m = _mrep(s); kr.dbstk === nothing && (kr.dbstk = DbStack(s.variant)); d = kr.dbstk::DbStack
    if !rec.present[2]                                      # DBALL
        k == 0 && (d.itop = 0)
        _dbadd!(d, _DB_ALLSUB, k)
    else
        _dbprse!(s, d, kr, k) || (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
    end
    m === nothing && return
    m.dbstk = d
    _dbchk(d, "INITRE", 0) ? (m.e[:debug] = true) : delete!(m.e, :debug)       # DBCHK (DEBUG,'INITRE',6,0)
    return
end

# dbprse.f: names on one record, more records while a name starts with '&'. A name of more than 20 characters goes on as the next name
# from its 20th character. false = end of file.
function _dbprse!(s, d::DbStack, kr, icyc::Int)::Bool
    while true
        eof(kr.io) && return false
        r = rpad(first(readline(kr.io), 250), 250)           # not counted in IRECNT
        rpt(s, "(T13,A)", isempty(rstrip(r)) ? " " : rstrip(r))
        r = codeunits(r); ie = something(findlast(!=(0x20), r), 1); is = 0; again = false
        while true
            is += 1
            while r[is] == 0x20 && is < ie; is += 1; end
            r[is] == UInt8('&') && (again = true; break)
            ie < is && return true
            ip = findnext(==(0x20), r, is); lp = ip === nothing || ip > ie ? ie : ip - 1
            iq = lp + 1
            lp - is + 1 > 20 && (lp = is + 19; iq = lp)
            _dbadd!(d, uppercase(String(r[is:lp])), icyc) || return true
            is = iq
            is < ie || return true
        end
        again || return true
    end
end
kw_nodebug!(s) = (m = _mrep(s); m === nothing || (m.dbstk === nothing || (m.dbstk.itop = 0); delete!(m.e, :debug)); nothing)      # option 51: DBINIT

# ── the order of a cycle ─────────────────────────────────────────────────────────────────────────────────────────────
# FVSjl does some steps of a cycle in another order than GRINCR and GRADD, or in one function what Fortran does in two. While a DEBUG card is
# in force, the text of a cycle is therefore collected per step, `dbg_sec!(s, :morts)`, and put together in Fortran's order at the end of the
# cycle. Without a DEBUG card `m.sec` is `nothing` and none of this happens. The headings are GRINCR's and GRADD's own trace lines.
const _DBG_GRADD = "(/' IN GRADD, NPLT=',A26,'; ICYC=',I2,'; ISTOPRES=',I2)"
const _DBG_STEPS = (
    (:grincr, ""), (:rdmn2, ""), (:fmsdit, ""), (:sdical, ""), (:sstage1, ""), (:evmon1, ""), (:svout1, ""),
    (:cuts, "(' CALLING CUTS, CYCLE=',I2)"), (:dense_cut, ""), (:cvcut, ""), (:sstage2, ""), (:evmon2, ""),
    (:comcup, "(' CALLING COMCUP, CYCLE=',I3)"), (:dftmgo, "(' CALLING DFTMGO, CYCLE=',I2)"), (:mpbgo, "(' CALLING MPBGO, CYCLE=',I2)"),
    (:dfbgo, "(' CALLING DFBGO, CYCLE=',I2)"), (:bwego, "(' CALLING BWEGO, CYCLE=',I2)"), (:tmbmas, ""),
    (:dgdriv, "(' CALLING DGDRIV, CYCLE=',I2)"), (:htgf, "(' CALLING HTGF, CYCLE=',I2)"), (:regent, "(' CALLING REGENT, CYCLE=',I2)"),
    (:fixdg, ""), (:morts, "(' CALLING MORTS, CYCLE=',I2)"), (:triple, ""), (:ffert, "(' CALLING FFERT, CYCLE=',I2)"),
    (:gradd, _DBG_GRADD), (:mistoe, ""), (:tmcoup, ""),
    (:fmmain, "(' CALLING FMMAIN, CYCLE=',I2)"), (:fmkill1, ""), (:brtreg, ""), (:rdtreg, ""), (:fmkill2, ""), (:htgstp, ""),
    (:svmort, "(' CALLING SVMORT, CYCLE=',I2)"), (:update, "(' CALLING UPDATE, CYCLE=',I2)"), (:rdpsrt, "(' CALLING RDPSRT, CYCLE=',I2)"),
    (:dense, "(' CALLING DENSE, CYCLE=',I2)"), (:cvbrow, ""), (:clauestb, "(' CALLING CLAUESTB, CYCLE=',I2)"),
    (:esnutr, "(' CALLING ESNUTR, CYCLE=',I2)"), (:svestb, "(' CALLING SVESTB, CYCLE=',I2)"), (:eccalc, ""),
    (:dense2, "(' CALLING DENSE, CYCLE=',I2)"), (:crown, "(' CALLING CROWN, CYCLE=',I2,'  NPLT= ',A)"), (:cwidth, ""), (:cvcnop, ""), (:tregro, ""))

# The same for fvs.f:167-215, CRATET above all. No headings: CRATET's DEBUG lines are written where they belong.
const _DBG_SETUP = ((:setup, ""), (:sdicls, ""), (:sitear, ""), (:bare, ""), (:cratet, ""), (:mbacal, ""), (:maical, ""), (:rcon, ""), (:dense_bk, ""), (:dead, ""), (:dub, ""), (:heights, ""), (:crown, ""),
    (:missing_cr, ""), (:ages, ""), (:dgdriv, ""), (:ages2, ""), (:regent, ""), (:dense, ""), (:miscnt, ""), (:esfltr, ""), (:cwidth, ""), (:vols, ""))

mutable struct DbgSections
    base::IOBuffer                        # the report itself
    steps::Tuple                          # _DBG_STEPS or _DBG_SETUP
    text::Vector{IOBuffer}                # one per step
    head::Bool                            # TREGRO's DEBUG, which GRINCR and GRADD get as an argument
    skip::Any                             # steps GRINCR passed by, or written before a stop, whose first lines do not come
    stopres::Int                          # ISTOPRES
end
DbgSections(base, steps, text, head) = DbgSections(base, steps, text, head, 1:0, 0)
_dbg_step(d::DbgSections, k::Symbol) = findfirst(x -> x[1] === k, d.steps)

"The start of TREGRO in cycle `icyc`: from here on the text is kept per step."
function dbg_cycle!(s, icyc::Int)
    dbg_icyc!(s, icyc)
    # without DEBUG only for the warnings of the fertilizer model (FFERT), which come ahead of the messages of FMMAIN
    m = _mrep(s); (m === nothing || !(dbg_any(s) || s.control.ifert_date >= 0 || !isempty(s.control.fertilize_events))) && return
    m.sec === nothing || dbg_flush!(s)
    dbg(s, "MAIN", 0) && rpt(s, "(/,' CALLING TREGRO, CYCLE = ',I4)", icyc)                  # fvs.f:384; DEBUG of fvs.f:105: cycle 0
    p = pop!(dbg_saved(s), :stop7, false) ? 7 : 0                         # ISTOPRES in the first cycle after stop point 7
    h = dbg(s, "TREGRO"); h && _dbg_tregro_head(s, icyc, p)
    d = DbgSections(m.out, _DBG_STEPS, [IOBuffer() for _ in _DBG_STEPS], h); d.stopres = p; m.sec = d
    dbg_sec!(s, :grincr)
    h && _dbg_grincr_head(s, icyc, p)
    return
end
_dbg_tregro_head(s, icyc, istopres) = rpt(s, "(' IN TREGRO, ICYC=',I3,' ISTOPRES=',I3)", icyc, istopres)       # tregro.f:37
# the last step ahead of each stop point (grincr.f, gradd.f: fvsStopPoint)
const _DBG_STOPS = (:sstage1, :evmon1, :sstage2, :evmon2, :svmort, :cvbrow)
"FVS returns at stop point `p`: the steps ahead of it are written now, the others when the run goes on."
function dbg_stop!(s, p::Int)
    m = _mrep(s); (m === nothing || !(m.sec isa DbgSections)) && return
    d = m.sec::DbgSections; z = _dbg_step(d, _DBG_STOPS[p]); q = m.out
    p in (3, 4) && (dbg_grincr_sdi!(s, true); dbg_saved(s)[:sdi_after] = true)       # `grow_cycle!` writes it after stop point 4
    m.out = d.base
    _dbg_steps!(s, d, 1:z); d.skip = 1:z
    p >= 5 && _dbg_end_tregro(s)                                          # GRADD returns; TREGRO does not look why
    m.out = q
    return
end
"A stand read from a restart file: WK4 and IIFORTP are not in it (IIFORTP is in AK's, ak/varput.f:45), and it is a new object."
function dbg_restored!(s)
    dbg_any(s) || return
    dbg_wk4!(s, _ -> 0f0); s.variant isa SoutheastAlaska || (dbg_saved(s)[:iifortp] = 0); dbg_cuts_rekey!(s)
    fill!(s.trees.stale_dg, 0f0); m = dbg_statics(s); for i in s.trees.n+1:10; delete!(m, _VOL10[i]); delete!(m, _VOL10[i+10]); end
    return
end
"FVS goes on from stop point `p` (fvs.f:60-90, :384; the heads of TREGRO, GRINCR and GRADD). Stop point 7 is ahead of fvs.f:206: `dbg_resume7!` writes its line there."
function dbg_resume!(s, p::Int)
    m = _mrep(s); (m === nothing || !dbg_any(s)) && return
    p == 7 && (dbg_saved(s)[:stop7] = true; return)
    d = m.sec; q = m.out; d isa DbgSections && (m.out = d.base); n = dbg_icyc(s)
    dbg(s, "MAIN", 0) && rptl(s, "In FVS, IRSTRTCD=", p, " IRTNCD=", 0)
    if d isa DbgSections && p <= 6
        d.stopres = p
        dbg(s, "MAIN", 0) && rpt(s, "(/,' CALLING TREGRO, CYCLE = ',I4)", n)
        if d.head
            _dbg_tregro_head(s, n, p)
            p <= 4 ? _dbg_grincr_head(s, n, p) : rpt(s, _DBG_GRADD, rpad(s.plot.stand_id, 26), n, p)
        end
    end
    m.out = q
    return
end
dbg_resume7!(s) = dbg_any(s) && haskey(dbg_saved(s), :stop7) && dbg(s, "MAIN", 0) && rptl(s, "In FVS, IRSTRTCD=", 7, " IRTNCD=", 0)
"`f()` for a caller at a stop point: its text goes behind what is written, not into the steps to come."
function dbg_at_stop(f, s)
    m = _mrep(s); (m === nothing || !(m.sec isa DbgSections)) && return f()
    q = m.out; m.out = (m.sec::DbgSections).base
    try return f() finally m.out = q end
end
"`f()` without its DEBUG text."
function dbg_mute(f, s)
    m = _mrep(s); m === nothing && return f()
    d = m.dbstk; m.dbstk = nothing
    try return f() finally m.dbstk = d end
end
_dbg_end_tregro(s) = dbg(s, "TREGRO") && rpt(s, "(' END OF TREGRO, CYCLE=',I2)", dbg_icyc(s))            # tregro.f:58
_dbg_grincr_head(s, icyc, istopres) = rpt(s, "(/' IN GRINCR, ICYC=',I3,'; ISTOPRES=',I3,'; NPLT=',A)", icyc, istopres, rpad(s.plot.stand_id, 26))      # grincr.f:82
"""
A new branch of a stand (engine/ppe_events.jl) has caught up with the phase `ph` it was split off in; from here on its text goes to `out`. TREGRO and
GRINCR start anew for it. In phase 1 it does all but EVMON(1,1) once more, in phase 2 it goes from FMSDIT to DGDRIV, but for EVMON(2,1).
"""
function dbg_unmute!(s, out::IO, ph::Int)
    m = _mrep(s); d = m.sec
    d isa DbgSections || (m.out = out; return)
    a = _dbg_step(d, ph == 2 ? :sdical : :evmon1); z = _dbg_step(d, ph == 2 ? :evmon2 : :evmon1)
    for i in a:z; truncate(d.text[i], 0); end
    ph == 2 && (d.skip = a:_dbg_step(d, :tmbmas))
    d.base = out; d.head || return
    q = m.out; m.out = out; _dbg_tregro_head(s, dbg_icyc(s), 0); m.out = q
    if ph == 2; k0 = dbg_sec!(s, :sdical); rpt(s, "(' IN GRINCR, IPH=',I3)", ph); dbg_sec!(s, k0); end
    return
end
"The start of fvs.f:167-215."
function dbg_setup!(s)
    dbg_any(s) || return
    m = _mrep(s); m.sec = DbgSections(m.out, _DBG_SETUP, [IOBuffer() for _ in _DBG_SETUP], false)
    dbg_sec!(s, :setup)
    return
end
"The text that follows belongs to step `k`; the step it left is returned. A step that the running part does not have changes nothing."
function dbg_sec!(s, k::Symbol)::Symbol
    s === nothing && return k
    m = _mrep(s); (m === nothing || m.sec === nothing) && return k
    d = m.sec::DbgSections; j = findfirst(x -> x === m.out, d.text); i = _dbg_step(d, k)
    i === nothing || (m.out = d.text[i])
    d.steps === _DBG_SETUP && i !== nothing && (m.icyc = k in (:setup, :cwidth, :vols) ? 0 : 1)      # fvs.f:179, :213
    return j === nothing ? k : d.steps[j][1]
end
"fvs.f:296-316, ahead of STATS; the end of what `dbg_setup!` started."
function dbg_inventory!(s)
    dbg_any(s) && (dbg_cratet_bare!(s); dbg_flush!(s); dbg_icyc!(s, 0))
    d = dbg_any(s) && dbg(s, "MAIN", 0)
    d && rpt(s, "(' CALLING CVBROW, CYCLE=',I2)", 0)
    cover_habitat!(s)
    d || return
    s.cover !== nothing && s.cover.active && return                  # with COVER, the lines of CVBROW and CVCNOP come in between (sum_begin)
    dbg_cvcnop_head!(s); dbg_stats_head!(s)
    return
end
dbg_cvcnop_head!(s) = (dbg_any(s) && dbg(s, "MAIN", 0) && rpt(s, "(' CALLING CVCNOP, CYCLE =',I2)", 0); nothing)      # fvs.f:309
"With COVER traced, the text of STATS (`f`) waits for the lines of CVCNOP, which come before it (fvs.f:305-317): `put_stats!`."
function hold_stats(f, s)
    (dbg_any(s) && s.cover !== nothing && s.cover.active) || return f()
    return hold_text(f, s, :stats_text)
end
"Runs `f` and keeps what it writes for `put_text!(s, k)`."
function hold_text(f, s, k::Symbol)
    m = _mrep(s); p = m.out.size; r = f(); b = take!(m.out); write(m.out, view(b, 1:p)); m.e[k] = b[p+1:end]
    return r
end
put_text!(s, k::Symbol) = (m = _mrep(s); m === nothing || write(m.out, pop!(m.e, k, UInt8[])); nothing)
put_stats!(s) = put_text!(s, :stats_text)
dbg_stats_head!(s) = (dbg_any(s) && dbg(s, "MAIN", 0) && rpt(s, "(' CALLING STATS, CYCLE = ',I2)", 0); nothing)      # fvs.f:315
# DEBUG in GRINCR and GRADD
dbg_head(s)::Bool = s !== nothing && (m = _mrep(s); m !== nothing && m.sec !== nothing && (m.sec::DbgSections).head)
"A line of GRINCR or GRADD that not every cycle writes, in step `k`."
function dbg_line!(s, k::Symbol, f::String, x...)
    dbg_head(s) || return
    k0 = dbg_sec!(s, k); rpt(s, f, x...); dbg_sec!(s, k0)
    return
end
# FVS evaluates the PARMS( ) list of an activity where a routine fetches it (opfind.f:84); FVSjl does it ahead of the routines. The text of OPEVAL is
# kept, and goes into the step of the routine behind the line found with the third value, or ahead of it (`false`); without such a line, behind the
# text before it. In FVS's order of the calls of OPFIND, each with its cards.
const _DBG_REGENT = r"(ENTERING (SUBROUTINE )?REGENT|TEMBA,TEMCCF|REGENT: LSTART)[^\n]*(\n[^\n]*(TEMBA,TEMCCF|REGENT: LSTART)[^\n]*)*"
const _DBG_PARMS = (
    (("PRMFROST",), :grincr, r"IN GRINCR PROCESSED PERMFRST", false),
    (("SALVAGE", "SALVSP"), :cuts, r"ENTERING FMSALV", true), (("MINHARV",), :cuts, r"FOLLOWING FMSALV CALL", true),
    ((), :cuts, r"FOLLOWING FMSALV CALL", true),                                   # (): the other cards CUTS itself fetches
    (("PRUNE",), :cuts, r"CUTS: PRUNE, NTODO=", true),
    (("BAIMULT",), :dgdriv, r"\z", true), (("HTGMULT",), :htgf, r"(ENTERING (SUBROUTINE )?HTGF|HTGF AT BEGINNING)[^\n]*(\n[^\n]*HTGF AT BEGINNING[^\n]*)?", true),
    (("REGHMULT",), :regent, _DBG_REGENT, true), (("REGDMULT",), :regent, _DBG_REGENT, true),
    (("FIXDG",), :fixdg, r"^", false), (("FIXHTG",), :fixdg, r"^", false), (("MORTMULT",), :morts, r"ENTERING SUBROUTINE MORTS", true),
    (("FIXMORT",), :morts, r"FIXMORT PROCESSING", true), (("FERTILIZ",), :ffert, r"^", false),
    (("FMORTMLT",), :fmmain, r"IN FMMAIN IFMYR1", true), (("PILEBURN",), :fmmain, r"ENTERING FMTRET", true), (("FUELMOVE",), :fmmain, r"ENTERING FMFMOV", true),
    (("FUELMODL",), :fmmain, r"FMBURN CYCLE=", false), (("FUELTRET",), :fmmain, r"FMBURN CYCLE=", false), (("SIMFIRE",), :fmmain, r"FMBURN CYCLE=", true),
    (("DROUGHT",), :fmmain, r"FMBURN CYCLE=", true), (("DEFULMOD",), :fmmain, r"FMBURN CYCLE=", true), (("FLAMEADJ",), :fmmain, r"FMBURN, ICOND=", true),
    (("MOISTURE",), :fmmain, r"FMBURN, ICOND=", true),
    (("HTGSTOP", "TOPKILL"), :htgstp, r"^", false), (("MCDEFECT",), :update, r"CALLING VOLS, CYCLE=", true), (("BFDEFECT",), :update, r"CALLING VOLS, CYCLE=", true),
    (("SPECMULT", "STOCKADJ", "HTADJ"), :esnutr, r"IN ESNUTR: OPTS NTODO=", true), (("SPROUT",), :esnutr, r"IN ESUCKR: OPTS NTODO", true),
    (("PLANT", "NATURAL"), :esnutr, r"# OF PLANT & NATURAL=", true), (("CRNMULT",), :crown, r"[^\n]*\n[^\n]*IN CROWN 9024", false),
    (("FIXCW",), :cwidth, r"PROCESSING FIXCW", true))
const _DBG_PARMS_CUT = findfirst(x -> isempty(x[1]), _DBG_PARMS)::Int
"The place of a `kw` card in `_DBG_PARMS`; 0: its list is evaluated where FVS does it."
_parms_rank(kw::String)::Int = something(findfirst(x -> kw in x[1], _DBG_PARMS), _parms_spec(kw)[1] === :cut ? _DBG_PARMS_CUT : 0)
"`f()`, the evaluation of the list of a `kw` card; its text is kept for the place where FVS writes it."
function dbg_parms_keep(f, s, kw::String)
    dbg_any(s) || return f()
    m = _mrep(s); d = m.sec; k = _parms_rank(kw)
    (k > 0 && d isa DbgSections && d.steps === _DBG_STEPS) || return f()
    q = m.out; b = m.out = IOBuffer(); n = 0
    try r = f(); n = length(r[1]); return r
    finally
        m.out = q; push!(get!(() -> Any[], dbg_saved(s), :parms), (step = _DBG_PARMS[k][2], rank = k, code = Int(_parms_code(kw)), text = take!(b), n = n))
    end
end
"How many values of PARMS( ) lists are stored already that FVS stores only when it comes to the card `kw`."
dbg_parms_ahead(s, kw::String)::Int = sum(x.n for x in get(dbg_saved(s), :parms, ()) if x.rank >= _parms_rank(kw); init = 0)
"The kept text of the next activity of step `k` (with the code `iactk`), which FVS fetches now."
function dbg_parms_at!(s, k::Symbol, iactk::Int = 0)
    v = get(dbg_saved(s), :parms, nothing); v === nothing && return
    i = findfirst(x -> x.step === k && iactk in (0, x.code), v); i === nothing && return
    write(_mrep(s).out, v[i].text); deleteat!(v, i); iactk == 0 && dbg_parms_at!(s, k)
    return
end
"The text `b` of step `k` with what was kept for it."
function _dbg_parms_text(s, k::Symbol, b::Vector{UInt8})
    v = get(dbg_saved(s), :parms, nothing); v === nothing && return b
    q = sort!(filter(x -> x.step === k, v); by = x -> x.rank, alg = MergeSort); isempty(q) && return b
    filter!(x -> x.step !== k, v); t = String(b); o = IOBuffer(); lo = 0                 # written up to byte `lo`
    for x in q
        r = match(_DBG_PARMS[x.rank][3], t, lo + 1)
        p = r === nothing ? lo : _DBG_PARMS[x.rank][4] ? something(findnext('\n', t, r.offset + ncodeunits(r.match)), ncodeunits(t)) :
            r.offset == 1 ? 0 : something(findprev('\n', t, r.offset - 1), 0)
        write(o, SubString(t, lo + 1, prevind(t, p + 1)), x.text); lo = p
    end
    write(o, SubString(t, lo + 1))
    return take!(o)
end
"The end of the cycle, or of the stand after a fatal error in step `upto`: the steps in Fortran's order."
function dbg_flush!(s; upto::Union{Nothing,Symbol} = nothing)
    m = _mrep(s); (m === nothing || m.sec === nothing) && return
    d = m.sec::DbgSections; m.sec = nothing; m.out = d.base
    _dbg_steps!(s, d, 1:(upto === nothing ? length(d.steps) : _dbg_step(d, upto)))
    return
end
function _dbg_steps!(s, d::DbgSections, steps)
    m = _mrep(s); n = dbg_icyc(s)
    for i in steps
        k, f = d.steps[i]
        if d.head && f != "" && !(i in d.skip)
            k === :gradd ? rpt(s, f, rpad(s.plot.stand_id, 26), n, d.stopres) : k === :crown ? rpt(s, f, n, rpad(s.plot.stand_id, 26)) : rpt(s, f, n)
        end
        write(m.out, _dbg_parms_text(s, k, take!(d.text[i])))
    end
    return
end

# Lines a Fortran loop writes per tree in IND1 order, where FVSjl's loop runs in record order: each record's text is put aside and
# written in Fortran's order at the end, `tail(species)` after the trees of a species. `nothing` (no DEBUG) makes every call a no-op.
struct DbgRows
    base::IOBuffer
    rows::Vector{IOBuffer}
end
dbg_rows(s, name::String, n::Int) = dbg(s, name) ? DbgRows(_mrep(s).out, [IOBuffer() for _ in 1:n]) : nothing
dbg_row!(s, ::Nothing, i) = nothing
dbg_row!(s, r::DbgRows, i) = (_mrep(s).out = r.rows[i]; nothing)
dbg_rows!(s, ::Nothing, ord, tail = nothing) = nothing
function dbg_rows!(s, r::DbgRows, ord, tail = nothing)
    _mrep(s).out = r.base; k = 0
    for i in ord
        sp = Int(s.trees.species[i]); tail !== nothing && k != 0 && sp != k && tail(k)
        k = sp; write(r.base, take!(r.rows[i]))
    end
    tail !== nothing && k != 0 && tail(k)
    return
end
"The values that only the trace keeps; a run without DEBUG has them too where it collects its text per step (`dbg_cycle!`)."
dbg_saved(s)::Dict{Symbol,Any} = (m = _mrep(s); m.dbstk isa DbStack ? m.dbstk.saved : get!(() -> Dict{Symbol,Any}(), m.e, :dbg_saved))
