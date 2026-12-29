# =============================================================================
# fortran_format.jl — Fortran formatted output: WRITE(unit, FORMAT) list, as gfortran 16 prints it.
#
# FVS's main report is written by some 4,000 WRITE statements. `ffmt` takes the FORMAT text as it stands in the Fortran source, so
# a layout is copied, not re-created. Edit descriptors: nX, Tn, TLn, TRn, '/', ':', 'text', "text", A, Aw, Iw, Iw.m, Fw.d, Ew.d,
# 1PEw.d, Gw.d, Lw, repeat counts, groups and format reversion.
# =============================================================================

struct FmtItem
    kind::Char                    # X T L R / : S A I F E G B(L edit) P ( ; '(' = a group in `sub`
    rep::Int
    w::Int                        # width (−1: none given), or the count / column of X T L R P
    d::Int                        # decimals / minimum digits (−1: none given)
    txt::String
    sub::Vector{FmtItem}
end
FmtItem(k::Char, rep::Int, w::Int, d::Int) = FmtItem(k, rep, w, d, "", FmtItem[])

const _FMT_CACHE = Dict{String,Vector{FmtItem}}()
const _FMT_LOCK = ReentrantLock()

function _fmt_parse(f::String)::Vector{FmtItem}
    c = collect(f); i = Ref(1)
    while i[] <= length(c) && isspace(c[i[]]); i[] += 1; end
    c[i[]] == '(' || error("ffmt: a FORMAT starts with '(': $f")
    i[] += 1
    items = _fmt_group(c, i, f)
    return items
end

function _fmt_int(c::Vector{Char}, i::Ref{Int})::Int
    n = -1
    while i[] <= length(c)
        ch = c[i[]]
        if isdigit(ch); n = max(n, 0) * 10 + (ch - '0'); i[] += 1
        elseif ch == ' '; i[] += 1
        else; break; end
    end
    return n
end

function _fmt_group(c::Vector{Char}, i::Ref{Int}, f::String)::Vector{FmtItem}
    out = FmtItem[]
    while true
        i[] > length(c) && error("ffmt: unbalanced FORMAT $f")
        ch = c[i[]]
        if ch == ',' || isspace(ch); i[] += 1; continue; end
        if ch == ')'; i[] += 1; return out; end
        if ch == '/'; i[] += 1; push!(out, FmtItem('/', 1, 0, 0)); continue; end
        if ch == ':'; i[] += 1; push!(out, FmtItem(':', 1, 0, 0)); continue; end
        if ch == '\'' || ch == '"'
            q = ch; b = IOBuffer(); i[] += 1
            while true
                i[] > length(c) && error("ffmt: open text in FORMAT $f")
                if c[i[]] == q
                    if i[] < length(c) && c[i[]+1] == q; print(b, q); i[] += 2; continue; end
                    i[] += 1; break
                end
                print(b, c[i[]]); i[] += 1
            end
            push!(out, FmtItem('S', 1, 0, 0, String(take!(b)), FmtItem[])); continue
        end
        n = _fmt_int(c, i); ch = uppercase(c[i[]]); rep = n < 0 ? 1 : n
        if ch == '('
            i[] += 1; push!(out, FmtItem('(', rep, 0, 0, "", _fmt_group(c, i, f)))
        elseif ch == '/'
            i[] += 1; push!(out, FmtItem('/', rep, 0, 0))
        elseif ch == 'X'
            i[] += 1; push!(out, FmtItem('X', 1, rep, 0))
        elseif ch == 'P'
            i[] += 1; push!(out, FmtItem('P', 1, rep, 0))
        elseif ch == 'T'
            i[] += 1; k = uppercase(c[i[]])
            if k == 'L' || k == 'R'; i[] += 1; else; k = 'T'; end
            push!(out, FmtItem(k, 1, _fmt_int(c, i), 0))
        elseif ch in ('A', 'I', 'F', 'E', 'D', 'G', 'L')
            i[] += 1; w = _fmt_int(c, i); d = -1
            if i[] <= length(c) && c[i[]] == '.'; i[] += 1; d = _fmt_int(c, i); end
            push!(out, FmtItem(ch == 'L' ? 'B' : ch, rep, w, d))
        else
            error("ffmt: descriptor '$ch' in FORMAT $f")
        end
    end
end

# One output record. X and T only move the position; blanks appear when something is written further right.
mutable struct FmtLine
    b::Vector{UInt8}
    pos::Int
end
function _fmt_put!(l::FmtLine, s::AbstractString)
    for ch in codeunits(s)                       # a column is a byte, as in Fortran
        while length(l.b) < l.pos; push!(l.b, UInt8(' ')); end
        l.pos += 1
        l.pos <= length(l.b) ? (l.b[l.pos] = ch) : push!(l.b, ch)
    end
    return
end

mutable struct FmtState
    io::IO
    line::FmtLine
    args::Vector{Any}
    k::Int                        # next list item
    scale::Int                    # kP
end

_fmt_newline!(s::FmtState) = (write(s.io, s.line.b, UInt8('\n')); s.line = FmtLine(UInt8[], 0); nothing)

function _fmt_i(x, w::Int, m::Int)::String
    x isa Integer || throw(ArgumentError("ffmt: I edit of $(typeof(x))"))
    a = string(abs(big(x)))
    m >= 0 && (a = (m == 0 && x == 0) ? "" : lpad(a, m, '0'))
    s = x < 0 ? "-" * a : a
    w <= 0 && return s
    return length(s) <= w ? lpad(s, w) : "*"^w
end

function _fmt_nonfinite(x, w::Int)::String
    isnan(x) && return w < 3 ? "*"^w : lpad("NaN", w)
    s = x < 0 ? (w >= 9 ? "-Infinity" : "-Inf") : (w >= 8 ? "Infinity" : "Inf")
    return length(s) <= w ? lpad(s, w) : "*"^w
end

# Fw.d: the exact binary value rounded to d decimals, ties to even; the leading 0 only when it fits.
function _fmt_f(x, w::Int, d::Int, scale::Int = 0)::String
    x isa AbstractFloat || throw(ArgumentError("ffmt: F edit of $(typeof(x))"))
    isfinite(x) || return _fmt_nonfinite(x, w)
    v = round(BigInt, abs(Rational{BigInt}(x)) * big(10)^(d + scale), RoundNearest)
    digs = lpad(string(v), d + 1, '0')
    s = digs[1:end-d] * "." * digs[end-d+1:end]
    neg = signbit(x)
    neg && (s = "-" * s)
    if w > 0 && length(s) > w
        s = replace(s, r"^(-?)0\.(?=\d)" => s"\1.")
    end
    w <= 0 && return replace(s, r"^(-?)0\.(?=\d)" => s"\1.")
    return length(s) <= w ? lpad(s, w) : "*"^w
end

# Ew.d (with kP): 0.ddddE+xx, or k digits before the point.
function _fmt_e(x, w::Int, d::Int, k::Int)::String
    x isa AbstractFloat || throw(ArgumentError("ffmt: E edit of $(typeof(x))"))
    isfinite(x) || return _fmt_nonfinite(x, w)
    nd = k > 0 ? d + 1 : d + k                     # significant digits
    if x == 0
        digs = "0"^nd; ex = 0
    else
        r = abs(Rational{BigInt}(x)); ex = floor(Int, log10(BigFloat(abs(x)))) + 1    # r = 0.ddd × 10^ex
        while r >= big(10)^max(ex, 0) // big(10)^max(-ex, 0); ex += 1; end
        while r < big(10)^max(ex - 1, 0) // big(10)^max(1 - ex, 0); ex -= 1; end
        e10 = nd - ex
        v = round(BigInt, e10 >= 0 ? r * big(10)^e10 : r // big(10)^(-e10), RoundNearest)
        v >= big(10)^nd && (v = v ÷ 10; ex += 1)
        digs = lpad(string(v), nd, '0'); ex -= k
    end
    s = k > 0 ? digs[1:k] * "." * digs[k+1:end] : "0." * "0"^(-k) * digs
    es = abs(ex) < 100 ? "E" * (ex < 0 ? "-" : "+") * lpad(string(abs(ex)), 2, '0') : (ex < 0 ? "-" : "+") * string(abs(ex))
    s = s * es
    signbit(x) && (s = "-" * s)
    length(s) > w && (s = replace(s, r"^(-?)0\." => s"\1."))
    return length(s) <= w ? lpad(s, w) : "*"^w
end

# Gw.d: F form with 4 trailing blanks while 0.1 ≤ |x| < 10^d (after rounding), else E.
function _fmt_g(x, w::Int, d::Int, k::Int)::String
    x isa Integer && return _fmt_i(x, w, -1)
    x isa AbstractString && return length(x) >= w ? first(x, w) : lpad(x, w)
    isfinite(x) || return _fmt_nonfinite(x, w)
    x == 0 && return _fmt_f(x, w - 4, d - 1) * "    "
    a = abs(Rational{BigInt}(x))
    for i in 0:d
        lo = i == 0 ? 1 // big(10) - 1 // (2 * big(10)^(d + 1)) : big(10)^(i - 1) - 1 // (2 * big(10)^(d - i + 1))
        hi = big(10)^i - 1 // (2 * big(10)^(d - i))
        lo <= a < hi && return _fmt_f(x, w - 4, d - i) * "    "
    end
    return _fmt_e(x, w, d, k)
end

function _fmt_edit!(s::FmtState, it::FmtItem)
    x = s.args[s.k]; s.k += 1
    t = if it.kind == 'A'
        # a number under A gives its four bytes (some FVS error messages do that)
        v = x isa Char ? string(x) : x isa Integer ? String(reinterpret(UInt8, [Int32(x)])) :
            x isa Float32 ? String(reinterpret(UInt8, [x])) : String(x)
        it.w < 0 ? v : ncodeunits(v) >= it.w ? String(codeunits(v)[1:it.w]) : " "^(it.w - ncodeunits(v)) * v
    elseif it.kind == 'I'; _fmt_i(x, it.w, it.d)
    elseif it.kind == 'F'; _fmt_f(x, it.w, it.d, s.scale)
    elseif it.kind == 'E'; _fmt_e(x, it.w, it.d, s.scale)
    elseif it.kind == 'D'; replace(_fmt_e(x, it.w, it.d, s.scale), 'E' => 'D')
    elseif it.kind == 'G'; _fmt_g(x, it.w, it.d, s.scale)
    else; lpad((x::Bool) ? "T" : "F", max(it.w, 1)); end
    while length(s.line.b) < s.line.pos; push!(s.line.b, UInt8(' ')); end      # a transfer, also of length 0, writes the skipped blanks
    _fmt_put!(s.line, t)
    while length(s.line.b) < s.line.pos; push!(s.line.b, UInt8(' ')); end      # an empty text too writes out the skipped columns
    return
end

# Runs the items; false when the list is used up at a data descriptor (or a colon): the WRITE ends there.
function _fmt_run!(s::FmtState, items::Vector{FmtItem})::Bool
    for it in items
        k = it.kind
        if k == 'S'; _fmt_put!(s.line, it.txt)
        elseif k == 'X' || k == 'R'; s.line.pos += it.w
        elseif k == 'T'; s.line.pos = it.w - 1
        elseif k == 'L'; s.line.pos = max(0, s.line.pos - it.w)
        elseif k == 'P'; s.scale = it.w
        elseif k == '/'; for _ in 1:it.rep; _fmt_newline!(s); end
        elseif k == ':'; s.k > length(s.args) && return false
        elseif k == '('; for _ in 1:it.rep; _fmt_run!(s, it.sub) || return false; end
        else
            for _ in 1:it.rep
                s.k > length(s.args) && return false
                _fmt_edit!(s, it)
            end
        end
    end
    return true
end

_fmt_flat!(a::Vector{Any}, x) = (push!(a, x); nothing)
_fmt_flat!(a::Vector{Any}, x::Union{Tuple,AbstractArray}) = (for y in x; _fmt_flat!(a, y); end)

"""
    ffmt(io, format, list...)

`WRITE(unit,format) list` — the records with their line ends. Tuples and arrays in the list are written element by element, in
order (an implied DO over several arrays is passed as a comprehension of tuples). CHARACTER variables must be passed with
their Fortran length when it matters (`rpad`).
"""
function ffmt(io::IO, f::String, list...)
    items = lock(_FMT_LOCK) do; get!(() -> _fmt_parse(f), _FMT_CACHE, f); end
    args = Any[]; for x in list; _fmt_flat!(args, x); end
    s = FmtState(io, FmtLine(UInt8[], 0), args, 1, 0)
    done = !_fmt_run!(s, items)
    if !done && s.k <= length(args)                 # format reversion: from the last top-level group, or the whole FORMAT
        g = findlast(it -> it.kind == '(', items)
        rest = g === nothing ? items : items[g:end]
        while !done && s.k <= length(args)
            k0 = s.k; _fmt_newline!(s)
            done = !_fmt_run!(s, rest)
            s.k == k0 && error("ffmt: no data descriptor to revert to in $f")
        end
    end
    _fmt_newline!(s)
    return
end
ffmt(f::String, list...) = sprint(io -> ffmt(io, f, list...))
