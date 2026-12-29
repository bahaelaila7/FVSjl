# =============================================================================
# restart_rcon.jl — the constants of the site that FVS keeps in COMMON (rcon.f: DGCONS, HTCONS, CRCONS, MORCON, REGCON).
#
# FVS computes them once per stand and reads them in every later cycle, also after a restart. FVSjl has them inside its model code, so they are
# computed here when a restart file is written: `data/restart/rcon.txt` holds the statements and tables of those ENTRYs, taken from the Fortran source
# by tools/restart/make_rcon.py, and `rcon!` evaluates them on the variables of the record.
# =============================================================================

const _RCON = Dict{String,Vector{Tuple{Dict{Symbol,Any},Expr}}}()
function _rcon_load(v::String)
    r = Tuple{Dict{Symbol,Any},Expr}[]; on = false; d = Dict{Symbol,Any}(); body = IOBuffer()
    done() = (on && push!(r, (d, Meta.parse("begin\n" * String(take!(body)) * "end"))); d = Dict{Symbol,Any}(); body = IOBuffer())
    for l in eachline(joinpath(_RST_DIR, "rcon.txt"))
        l[1] == '#' && continue
        if l[1] == '@'; done(); on = v in split(l[2:end]); continue; end
        on || continue
        if startswith(l, "data ")
            (h, t) = split(l, '|'; limit = 2); w = split(h); T = w[3] == "I" ? Int32 : Float32; a = T[]
            t = strip(t); str = occursin(r"[A-Za-z_]", replace(t, r"[\d.]e-?\d" => ""))
            if str; d[Symbol(w[2])] = String.(split(t)); continue; end
            for x in eachsplit(t); p = findfirst('*', x); append!(a, fill(parse(T, p === nothing ? x : x[p+1:end]), p === nothing ? 1 : parse(Int, x[1:p-1]))); end
            len = parse.(Int, w[4:end]); isempty(a) && (a = zeros(T, prod(len)))
            d[Symbol(w[2])] = len == [1] ? a[1] : reshape(a, len...)
        else println(body, l); end
    end
    done()
    return r
end

"The constants of the site, into the record `c` of variant `v`."
function rcon!(c::FvsCommon, v::String)
    for (d, body) in lock(() -> get!(() -> _rcon_load(v), _RCON, v), _RST_LOCK); _rc_run!(body, c, copy(d)); end
    return
end

# The statements work on the variables of the record, then on the routine's own (`d`). Integers and REALs as in Fortran.
function _rc_get(n::Symbol, c, d)
    haskey(d, n) && return d[n]
    if haskey(c, n); a = c[n]; (t, _, _) = c.layout.dims[n]
        t == 'C' && return fstr(c, n)
        return length(a) == 1 ? a[1] : a
    end
    return c.layout.par[n]
end
_rc_real(x) = x isa AbstractFloat ? x : Float32(x)
function _rc_op(o::Symbol, a, b)
    a isa AbstractString && return o === :(==) ? rstrip(a) == rstrip(b) : rstrip(a) != rstrip(b)
    if a isa AbstractFloat || b isa AbstractFloat
        (x, y) = (_rc_real(a), _rc_real(b))
        return o === :+ ? x + y : o === :- ? x - y : o === :* ? x * y : o === :/ ? x / y : o === :^ ? (b isa Integer ? x^Int(b) : fpow(x, y)) : _rc_cmp(o, x, y)
    end
    (x, y) = (Int(a), Int(b))
    return o === :+ ? x + y : o === :- ? x - y : o === :* ? x * y : o === :/ ? div(x, y) : o === :^ ? x^y : _rc_cmp(o, x, y)
end
_rc_cmp(o::Symbol, x, y)::Bool = o === :(==) ? x == y : o === :(!=) ? x != y : o === :> ? x > y : o === :>= ? x >= y : o === :< ? x < y : x <= y
_rc_ev(e, c, d) = e isa Symbol ? (e === Symbol("true") ? true : _rc_get(e, c, d)) : e
function _rc_ev(e::Expr, c, d)
    ev(x) = _rc_ev(x, c, d); a = e.args
    e.head === :&& && return _rc_true(ev(a[1])) && _rc_true(ev(a[2]))
    e.head === :|| && return _rc_true(ev(a[1])) || _rc_true(ev(a[2]))
    if e.head === :ref
        x = ev(a[1])
        x isa AbstractString && return (q = a[2]::Expr; rpad(x, 99)[Int(ev(q.args[2])):Int(ev(q.args[3]))])          # PCOM(1:3)
        ix = [Int(ev(y)) for y in a[2:end]]
        return x isa AbstractArray ? x[ix...] : x
    end
    e.head === :call || error("restart constants: $e")
    f = a[1]::Symbol; x = [ev(y) for y in a[2:end]]
    if length(x) == 1
        y = x[1]
        f === :- && return -y
        f === :+ && return y
        f === :! && return !_rc_true(y)
        f === :log && return flog(_rc_real(y)); f === :exp && return fexp(_rc_real(y)); f === :sin && return fsin(_rc_real(y)); f === :cos && return fcos(_rc_real(y))
        f === :sqrt && return sqrt(_rc_real(y)); f === :int && return unsafe_trunc(Int, y); f === :float && return _rc_real(y); f === :abs && return abs(y)
        f === :trim && return rstrip(y); f === :nint && return round(Int, y, RoundNearestTiesAway)
        error("restart constants: function $f")
    end
    f === :max && return maximum(x); f === :min && return minimum(x); f === :mod && return rem(x[1], x[2])
    r = _rc_op(f, x[1], x[2]); for y in x[3:end]; r = _rc_op(f, r, y); end           # a+b+c is one call
    return r
end
_rc_true(x)::Bool = x isa Bool ? x : x != 0
"Runs a statement; false after a RETURN."
function _rc_run!(e, c, d)
    e isa Expr || return
    if e.head === :block; foreach(x -> _rc_run!(x, c, d), e.args)
    elseif e.head === :if || e.head === :elseif
        q = e.args[1]; q isa Expr && q.head === :block && (q = q.args[end])
        _rc_true(_rc_ev(q, c, d)) ? _rc_run!(e.args[2], c, d) : length(e.args) > 2 && _rc_run!(e.args[3], c, d)
    elseif e.head === :for
        n = e.args[1].args[1]::Symbol; r = e.args[1].args[2]::Expr; b = [Int(_rc_ev(x, c, d)) for x in r.args[2:end]]
        for i in b[1]:(length(b) == 3 ? b[2] : 1):b[end]; d[n] = i; _rc_run!(e.args[2], c, d); end
    elseif e.head === :(=)
        y = _rc_ev(e.args[2], c, d); l = e.args[1]
        if l isa Symbol; haskey(c, l) ? setval!(c, l, _rc_store(c[l], y)) : (d[l] = l in (:I, :J, :K) || !haskey(d, l) ? _rc_new(l, y) : _rc_new(l, y))
        else
            n = l.args[1]::Symbol; a = haskey(d, n) ? d[n] : c[n]; a[[Int(_rc_ev(x, c, d)) for x in l.args[2:end]]...] = _rc_store(a, y)
        end
    end
    return
end
_rc_store(a::AbstractArray{T}, y) where {T} = T === Int32 && y isa AbstractFloat ? unsafe_trunc(Int32, y) : T(y)
_rc_new(n::Symbol, y) = y isa Union{Bool,AbstractString} ? y : first(String(n)) in 'I':'N' ? (y isa AbstractFloat ? unsafe_trunc(Int, y) : Int(y)) : _rc_real(y)
