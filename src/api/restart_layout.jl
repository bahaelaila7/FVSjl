# =============================================================================
# restart_layout.jl — the restart file of FVS (pg/putstd.f, getstd.f, putgetsubs.f, stash.f, chput.f): bytes ⇄ named arrays.
#
# The file is a stream without record marks: LOCODE, IY, the length of the keyword file's name and the name (cmdline.f, fvsStopPoint), then the stands
# one after the other. A stand is a series of buffers of 1024 words with every number and logical, then a series of buffers of 4096 characters.
# The order of the variables is data/restart/layout.txt, their shapes are in dims.txt; tools/restart/make_layout.py makes both from the Fortran
# source. One walk over the layout (`_walk`) serves the reader and the writer, so the two cannot disagree.
#
# `FvsCommon` holds the variables under their Fortran names in the shape COMMON has them (`c[:IACT][i,k]`; a scalar is an array of one element, see
# `val`). Elements the file does not have are zero or blank. The end of the last buffer of numbers holds what the buffer had before (BFWRIT never
# clears it): `tail` keeps it, so that a file read and written again has the same bytes.
# =============================================================================

struct RstItem
    kind::Char                      # I L R C: values   d: do   i: if   c: call   e: end
    name::Symbol                    # variable, loop variable or routine
    subs::Vector{Any}               # subscripts; do: from, to; if: condition
    count::Any
    stop::Int                       # do, if: the line of its `end`
end
struct RstLayout
    parts::Dict{Symbol,Vector{RstItem}}
    par::Dict{Symbol,Int}                                            # PARAMETERs
    dims::Dict{Symbol,Tuple{Char,Vector{Int},Vector{Int}}}           # type, lower bounds, extents
end
"The variables of a stand's record."
struct FvsCommon
    layout::RstLayout
    v::Dict{Symbol,Any}
    tail::Vector{UInt32}
end

const _RST_DIR = joinpath(dirname(dirname(@__DIR__)), "data", "restart")
const _RST_LAYOUTS = Dict{String,RstLayout}()
const _RST_LOCK = ReentrantLock()

_rst_op(o::Symbol, a::Int, b::Int)::Int =
    o === :+ ? a + b : o === :- ? a - b : o === :* ? a * b : o === :MAX ? max(a, b) : o === :> ? a > b : o === :>= ? a >= b : o === :< ? a < b : o === :<= ? a <= b :
    o === :(!=) ? a != b : o === :(==) ? a == b : error("restart layout: operator $o")
"The value of an expression; `num(name)` and `elem(name, i)` give the variables."
_rst_ev(e::Int, num, elem)::Int = e
_rst_ev(e::Symbol, num, elem)::Int = num(e)
function _rst_ev(e::Expr, num, elem)::Int
    o = e.args[1]::Symbol; a = _rst_ev(e.args[2], num, elem)
    length(e.args) == 2 && return o === :- ? -a : elem(o, a)          # LENAGL(I)
    for k in 3:length(e.args); a = _rst_op(o, a, _rst_ev(e.args[k], num, elem)); end
    return a
end

"The layout of variant `v` (two letters, lower case)."
rst_layout(v::AbstractString)::RstLayout = lock(() -> get!(() -> _rst_load(lowercase(v)), _RST_LAYOUTS, lowercase(v)), _RST_LOCK)
function _rst_load(v::String)::RstLayout
    mine(vs) = isempty(vs) || v in split(vs)
    raw = Dict{Symbol,String}(); par = Dict{Symbol,Int}()
    for l in eachline(joinpath(_RST_DIR, "dims.txt"))
        (vs, n, d) = split(l, '|'); mine(vs) || continue
        isdigit(d[1]) ? (par[Symbol(n)] = parse(Int, d)) : (raw[Symbol(n)] = d)
    end
    ex(s) = _rst_ev(Meta.parse(s), n -> par[n], nothing)
    dims = Dict{Symbol,Tuple{Char,Vector{Int},Vector{Int}}}()
    for (n, d) in raw
        w = split(d); lo = Int[]; len = Int[]
        for x in w[2:end]
            p = split(x, ':'); a = length(p) == 2 ? ex(p[1]) : 1; push!(lo, a); push!(len, ex(p[end]) - a + 1)
        end
        isempty(len) && (push!(lo, 1); push!(len, 1))
        dims[n] = (d[1], lo, len)
    end
    parts = Dict{Symbol,Vector{RstItem}}(); cur = nothing
    for l in eachline(joinpath(_RST_DIR, "layout.txt"))
        startswith(l, '#') && continue
        if startswith(l, '@')
            w = split(l[2:end], ' '; limit = 2); cur = nothing
            mine(length(w) == 2 ? w[2] : "") && (cur = parts[Symbol(w[1])] = RstItem[])
            continue
        end
        cur === nothing || push!(cur, _rst_item(l))
    end
    for p in values(parts)
        open = Int[]
        for (i, x) in enumerate(p)
            x.kind in "di" && push!(open, i)
            x.kind == 'e' && (j = pop!(open); y = p[j]; p[j] = RstItem(y.kind, y.name, y.subs, y.count, i))
        end
    end
    par[:LMORED] = haskey(parts, :MSPPPT)                    # MISACT: whether the program has the mistletoe model
    return RstLayout(parts, par, dims)
end
_rst_split(s) = (r = [""]; d = 0; for ch in s; d += (ch == '(') - (ch == ')'); ch == ',' && d == 0 ? push!(r, "") : (r[end] *= ch); end; r)
function _rst_item(l::String)::RstItem
    l == "end" && return RstItem('e', :end, [], 0, 0)
    (k, r) = split(l, ' '; limit = 2)
    k == "call" && return RstItem('c', Symbol(r), [], 0, 0)
    k == "if" && return RstItem('i', :if, [Meta.parse(r)], 0, 0)
    if k == "do"
        m = match(r"^(\w+)=(.*?):(.*)$", r)
        return RstItem('d', Symbol(m[1]), [Meta.parse(m[2]), Meta.parse(m[3])], 0, 0)
    end
    m = match(r"^([A-Z_0-9%]+)(?:\((.*?)\))? (\S+|\(.*\))$", r)
    subs = m[2] === nothing ? Any[] : Any[Meta.parse(x) for x in _rst_split(m[2])]
    return RstItem(k[1], Symbol(m[1]), subs, Meta.parse(m[3]), 0)
end

_rst_type(t::Char) = t == 'R' ? Float32 : t == 'C' ? UInt8 : Int32
function FvsCommon(lay::RstLayout)
    v = Dict{Symbol,Any}()
    for p in values(lay.parts), x in p
        (x.kind in "ILRC" && x.name !== Symbol("0") && !haskey(v, x.name)) || continue
        (t, _, len) = lay.dims[x.name]
        v[x.name] = t == 'C' ? fill(0x20, len...) : zeros(_rst_type(t), len...)
    end
    return FvsCommon(lay, v, UInt32[])
end
FvsCommon(v::AbstractString) = FvsCommon(rst_layout(v))
Base.getindex(c::FvsCommon, n::Symbol) = c.v[n]
Base.haskey(c::FvsCommon, n::Symbol) = haskey(c.v, n)
"The value of a scalar."
val(c::FvsCommon, n::Symbol) = c.v[n][1]
setval!(c::FvsCommon, n::Symbol, x) = (a = c.v[n]; a[1] = x; nothing)
"A string (element `i` of an array of strings) without the blanks at its end."
fstr(c::FvsCommon, n::Symbol, i::Int = 1) = String(rstrip(String(c.v[n][:, i]), ' '))
function setstr!(c::FvsCommon, n::Symbol, s::AbstractString, i::Int = 1)
    a = view(c.v[n], :, i); fill!(a, 0x20); b = codeunits(String(s)); k = min(length(a), length(b)); a[1:k] .= view(b, 1:k); return
end

"Calls `f(array, first, count)` for each piece of the numbers (`part` = :PUTSTD) or of the characters (:CHPUT) of a stand's record, in the order of the file."
function _walk(f, c::FvsCommon, part::Symbol)
    p = get(c.layout.parts, part, nothing)
    p === nothing || _walk(f, c, p, 1, length(p), Dict{Symbol,Int}())
    return
end
function _walk(f, c::FvsCommon, p::Vector{RstItem}, i::Int, j::Int, loop::Dict{Symbol,Int})
    par = c.layout.par
    num(n) = haskey(loop, n) ? loop[n] : haskey(par, n) ? par[n] : Int(c.v[n][1])
    ev(e) = _rst_ev(e, num, (n, k) -> Int(c.v[n][k]))
    while i <= j
        x = p[i]
        if x.kind == 'd'
            for k in ev(x.subs[1]):ev(x.subs[2])
                loop[x.name] = k; _walk(f, c, p, i + 1, x.stop - 1, loop)
            end
            i = x.stop
        elseif x.kind == 'i'
            ev(x.subs[1]) != 0 && _walk(f, c, p, i + 1, x.stop - 1, loop)
            i = x.stop
        elseif x.kind == 'c'
            x.name === :CHPUT || _walk(f, c, x.name)                         # the characters are a walk of their own
        elseif x.name === Symbol("0")
            f(Int32[0], 1, 1)
        elseif x.kind != 'e'
            n = ev(x.count)
            if n > 0
                (t, lo, len) = c.layout.dims[x.name]; k = 1; m = 1; o = t == 'C' && length(x.subs) < length(len)      # the string from its start
                for d in eachindex(len)
                    e = d - o; 1 <= e <= length(x.subs) && (k += (ev(x.subs[e]) - lo[d]) * m)
                    m *= len[d]
                end
                f(c.v[x.name], k, n)
            end
        end
        i += 1
    end
    return
end

const _RST_WORDS = 1024                      # ILIMIT, IRECLN; the character buffers have 4*IRECLN
_rst_put!(a::Array{T}, k::Int, w::UInt32) where {T} = (a[k] = reinterpret(T, w); nothing)
_rst_get(a::Array, k::Int)::UInt32 = reinterpret(UInt32, a[k])

"GETSTD: the record of a stand from `io`. `nothing` at the end of the file; `EOFError` when the file ends inside the record (DSTASH takes that for its end too)."
function read_common(io::IO, v::AbstractString)::Union{Nothing,FvsCommon}
    c = FvsCommon(v); raw = Vector{UInt8}(undef, 4 * _RST_WORDS); n0 = readbytes!(io, raw)
    n0 < length(raw) && return nothing
    next!() = readbytes!(io, raw) == length(raw) || throw(EOFError())
    buf = reinterpret(UInt32, raw); ip = 0
    _walk(c, :PUTSTD) do a, k, n
        for i in 0:n-1
            ip == _RST_WORDS && (next!(); ip = 0)
            ip += 1; _rst_put!(a, k + i, buf[ip])
        end
    end
    append!(c.tail, view(buf, ip+1:_RST_WORDS))
    cp = length(raw)
    _walk(c, :CHPUT) do a, k, n
        for i in 0:n-1
            cp == length(raw) && (next!(); cp = 0)
            cp += 1; a[k+i] = raw[cp]
        end
    end
    val(c, :CDMB) == UInt8('X') || throw(ArgumentError("a stand of the restart file does not have the layout of FVS\$(lowercase(v))"))
    return c
end

"PUTSTD: the record of a stand, as FVS writes it."
function write_common(io::IO, c::FvsCommon)
    buf = zeros(UInt32, _RST_WORDS); ip = 0
    _walk(c, :PUTSTD) do a, k, n
        for i in 0:n-1
            ip == _RST_WORDS && (write(io, buf); ip = 0)
            ip += 1; buf[ip] = _rst_get(a, k + i)
        end
    end
    n = min(length(c.tail), _RST_WORDS - ip); n > 0 && copyto!(buf, ip + 1, c.tail, 1, n)
    write(io, buf)
    cb = fill(0x20, 4 * _RST_WORDS); cp = 0
    _walk(c, :CHPUT) do a, k, n
        for i in 0:n-1
            cp == length(cb) && (write(io, cb); cp = 0)
            cp += 1; cb[cp] = a[k+i]
        end
    end
    fill!(view(cb, cp+1:length(cb)), 0x20); write(io, cb)              # CHWRIT
    return
end

"The first part of the file: the stop point, the year, the keyword file's name."
struct RstHeader; code::Int; year::Int; key::String; end
function read_header(io::IO)::RstHeader
    code = read(io, Int32); year = read(io, Int32); n = read(io, Int32)
    0 <= n <= 250 && 1 <= abs(code) <= 7 || throw(ArgumentError("not a restart file"))
    b = read(io, n); length(b) == n || throw(EOFError())
    return RstHeader(code, year, String(b))
end
write_header(io::IO, h::RstHeader) = (b = codeunits(h.key); write(io, Int32(h.code), Int32(h.year), Int32(length(b)), b); nothing)
