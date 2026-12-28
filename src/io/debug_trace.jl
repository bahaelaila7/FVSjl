# =============================================================================
# debug_trace.jl — the DEBUG keywords: which routines write their trace, and the writers.
#
# FVS asks `CALL DBCHK (DEBUG,'HTGF',4,ICYC)` at the head of a routine and then writes with IF(DEBUG) WRITE(JOSTND,...). Here:
#     dbg(s, "HTGF") && rpt(s, "(' ENTERING HTGF',I3)", icyc)          # WRITE(JOSTND,format)
#     dbg(s, "HTGF") && rptl(s, "IN HTGF, H=", h)                      # WRITE(JOSTND,*)
# Without a main report, or without a DEBUG card, `dbg` is one test for `nothing`; ask it once, ahead of a loop over trees.
# The trace goes to the main report. It never changes a result: no random draw and no assignment may depend on it.
# =============================================================================

# COMMON /DBSTK/, /DBCHR/ (DBSTK.F77): names and cycles as text in SUBNAM(1:ITOP). Every {v}/grinit.f calls DBINIT, so it is per stand.
mutable struct DbStack
    subnam::Vector{UInt8}                 # SUBNAM*255; DBINIT leaves the text behind ITOP in place
    itop::Int                             # ITOP
end
DbStack() = DbStack(zeros(UInt8, 255), 0)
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
    -1 <= e < 17 && return lpad(Printf.format(Printf.Format("%." * string(16 - e) * "f"), x), 20) * "     "
    m, p = split(@sprintf("%.16E", x), 'E'); q = parse(Int, p)
    return lpad(string(m, 'E', q < 0 ? '-' : '+', lpad(abs(q), 3, '0')), 25)
end

# initre.f option 20 (:1065-1088): DEBUG. dbprse.f reads the names, dball.f takes all routines. Field 1 = cycle, field 2 = names follow.
function _kw_debug!(s, rec, kr)
    k = Int(_ifx(rec.values[1])); (k < 0 || k > MAXCYC) && (k = 0)
    k == 0 ? ke(s, 3010, _a8(rec.name)) : ke(s, 3020, _a8(rec.name), k)
    m = _mrep(s); d = m === nothing ? DbStack() : something(m.dbstk, DbStack())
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
