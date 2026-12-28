# =============================================================================
# restart_own.jl — FVSjl's own state of the stands of a restart file, in a file beside it (`<restart file>.fvsjl`).
#
# The restart file itself is the one Fortran FVS writes and reads (restart_layout.jl, restart_state.jl). It has no room for part of what a stand is made of
# (FVS itself loses that at a stop: docs/FVS_SOURCE_BUGS.md "pg/putstd.f, getstd.f"), and a second section in it would be read as a further stand. So the
# complete state goes beside it, with the checksum of each stand's record in the restart file: a stand whose record is still the one FVSjl wrote goes on as
# if it had not stopped, any other one (written by FVS, or by another build of FVSjl) is made from its record.
#
# The format is a plain tree of values. Only data can be in it: the reader makes numbers, strings, arrays, tuples, dictionaries and structures of FVSjl, and
# looks types and functions up by name in FVSjl and in the short list `_OWN_BASE`. It does not evaluate or call anything the file names.
# =============================================================================
const _OWN_MAGIC = "FVSjl state 1\n"
const _OWN_BASE = Dict{String,Any}(string(nameof(T)) => T for T in (Any, Nothing, Missing, Bool, Int8, Int16, Int32, Int64, Int128, UInt8, UInt16, UInt32, UInt64, UInt128, Float16,
    Float32, Float64, Char, String, Symbol, Array, Dict, Set, IdDict, BitArray, Tuple, NamedTuple, Pair, UnitRange, StepRange, StepRangeLen, SubArray, SubString, Base.RefValue,
    Base.GenericIOBuffer, Base.OneTo, Base.IteratorSize, Base.IndexLinear, Base.Slice, Real, Integer, Signed, AbstractFloat, Number, AbstractString, AbstractArray, AbstractDict, IO, Function,
    Base.TwicePrecision, Memory, MemoryRef, GenericMemory, GenericMemoryRef, Complex, Rational, Type, DataType, Base.CodeUnits, Base.ReinterpretArray, Regex))
const _OWN_BITS = Union{Bool,Int8,Int16,Int32,Int64,Int128,UInt8,UInt16,UInt32,UInt64,UInt128,Float16,Float32,Float64,Char}

struct _OwnOut{I<:IO}; io::I; seen::IdDict{Any,Int}; types::IdDict{Any,Int}; end
struct _OwnIn{I<:IO}; io::I; seen::Vector{Any}; types::Vector{Any}; end

_own_n(o, n::Integer) = write(o.io, htol(Int32(n)))
_own_n(i::_OwnIn) = Int(ltoh(read(i.io, Int32)))
_own_s(o, x::AbstractString) = (_own_n(o, ncodeunits(x)); write(o.io, codeunits(x)))
function _own_s(i::_OwnIn)
    n = _own_n(i); (0 <= n <= bytesavailable(i.io)) || throw(EOFError()); return String(read(i.io, n))
end

# A type: its name and parameters. The first use has them, later ones the number.
function _own_type(o::_OwnOut, T)
    k = get(o.types, T, 0); k > 0 && return _own_n(o, k)
    _own_n(o, 0)
    if T isa Union
        write(o.io, 'u'); _own_type(o, T.a); _own_type(o, T.b)
    elseif T isa UnionAll
        write(o.io, 'w'); D = Base.unwrap_unionall(T); D === Base.unwrap_unionall(D.name.wrapper) || error("restart file: type $T"); _own_name(o, D.name)
    elseif T isa Core.TypeofVararg
        error("restart file: type $T")
    elseif T === Union{}
        write(o.io, 'b')
    else
        write(o.io, 'd'); _own_name(o, T.name); _own_n(o, length(T.parameters))
        for p in T.parameters; p isa Type ? (write(o.io, 't'); _own_type(o, p)) : (write(o.io, 'v'); _own_put(o, p)); end
    end
    o.types[T] = length(o.types) + 1
    return
end
function _own_name(o::_OwnOut, n::Core.TypeName)
    b = n.module === FVSjl
    b || haskey(_OWN_BASE, String(n.name)) || error("restart file: type $(n.module).$(n.name)")
    write(o.io, b ? 'F' : 'B'); _own_s(o, String(n.name))
end
function _own_name(i::_OwnIn)
    b = read(i.io, Char); n = _own_s(i)
    T = b == 'F' ? (isdefined(FVSjl, Symbol(n)) ? getfield(FVSjl, Symbol(n)) : nothing) : get(_OWN_BASE, n, nothing)
    T isa Type || error("restart file: no type $n"); return T
end
function _own_type(i::_OwnIn)
    k = _own_n(i); k > 0 && return i.types[k]
    c = read(i.io, Char)
    T = if c == 'u'; a = _own_type(i); Union{a,_own_type(i)}
    elseif c == 'w'; _own_name(i)
    elseif c == 'b'; Union{}
    else
        W = _own_name(i); p = Any[read(i.io, Char) == 't' ? _own_type(i) : _own_get(i) for _ in 1:_own_n(i)]
        W === Tuple ? Tuple{p...} : isempty(p) ? W : W{p...}
    end
    push!(i.types, T); return T
end

# A value: the number of an object that is there already, or 0, its type and its contents.
function _own_put(o::_OwnOut, x)
    T = typeof(x)
    if ismutable(x) && !(x isa Union{String,Symbol,Type})
        k = get(o.seen, x, 0); k > 0 && return _own_n(o, k)
        o.seen[x] = length(o.seen) + 1
    end
    _own_n(o, 0)
    if x isa Type; _own_n(o, -1); _own_type(o, x); return; end
    _own_type(o, T)
    if x isa _OWN_BITS; write(o.io, x isa Char ? UInt32(x) : x)
    elseif x isa Union{String,Symbol}; _own_s(o, String(x))
    elseif x isa Array
        for d in size(x); _own_n(o, d); end
        E = eltype(x)
        if E <: _OWN_BITS && isconcretetype(E) && E !== Char; write(o.io, x)
        else; for k in eachindex(x); isassigned(x, k) ? (write(o.io, 0x01); _own_put(o, x[k])) : write(o.io, 0x00); end; end
    elseif x isa Union{Dict,IdDict}
        _own_n(o, length(x)); for (k, v) in x; _own_put(o, k); _own_put(o, v); end
    elseif x isa Set
        _own_n(o, length(x)); for k in x; _own_put(o, k); end
    elseif x isa BitArray
        for d in size(x); _own_n(o, d); end; write(o.io, Array{Bool}(x))
    elseif x isa Base.GenericIOBuffer
        _own_n(o, position(x)); _own_n(o, x.size); write(o.io, view(x.data, 1:x.size))
    elseif x isa Regex; error("restart file: a value of type $T")
    else
        for k in 1:nfields(x); isdefined(x, k) ? (write(o.io, 0x01); _own_put(o, getfield(x, k))) : write(o.io, 0x00); end
    end
    return
end
function _own_get(i::_OwnIn)
    k = _own_n(i); k > 0 && return i.seen[k]
    if peek(i.io, Int32) == htol(Int32(-1)); read(i.io, Int32); return _own_type(i); end
    T = _own_type(i)
    T === Char && return Char(read(i.io, UInt32))
    T <: _OWN_BITS && return read(i.io, T)
    T === String && return _own_s(i)
    T === Symbol && return Symbol(_own_s(i))
    keep(x) = (push!(i.seen, x); x)
    if T <: Array
        d = ntuple(_ -> _own_n(i), ndims(T)); E = eltype(T); all(>=(0), d) || error("restart file: an array of size $d")
        prod(Int128.(d)) <= bytesavailable(i.io) || throw(EOFError())
        x = keep(T(undef, d))
        if E <: _OWN_BITS && isconcretetype(E) && E !== Char; read!(i.io, x)
        else; for k in eachindex(x); read(i.io, UInt8) == 1 && (x[k] = _own_get(i)); end; end
        return x
    elseif T <: Union{Dict,IdDict}
        x = keep(T()); for _ in 1:_own_n(i); a = _own_get(i); x[a] = _own_get(i); end; return x
    elseif T <: Set
        x = keep(T()); for _ in 1:_own_n(i); push!(x, _own_get(i)); end; return x
    elseif T <: BitArray
        d = ntuple(_ -> _own_n(i), ndims(T)); prod(Int128.(d)) <= bytesavailable(i.io) || throw(EOFError())
        x = keep(BitArray(undef, d)); x .= read!(i.io, Array{Bool}(undef, d)); return x
    elseif T <: Base.GenericIOBuffer
        x = keep(IOBuffer()); p = _own_n(i); write(x, read(i.io, _own_n(i))); seek(x, p); return x
    end
    isconcretetype(T) || error("restart file: a value of type $T")
    n = fieldcount(T)
    if ismutabletype(T)
        x = keep(ccall(:jl_new_struct_uninit, Any, (Any,), T))
        for k in 1:n
            read(i.io, UInt8) == 1 || continue
            y = _own_get(i); y isa fieldtype(T, k) || error("restart file: field $(fieldname(T, k)) of $T")
            ccall(:jl_set_nth_field, Cvoid, (Any, Csize_t, Any), x, k - 1, y)
        end
        return x
    end
    f = Any[]
    for k in 1:n
        read(i.io, UInt8) == 1 || break
        y = _own_get(i); y isa fieldtype(T, k) || error("restart file: field $k of $T"); push!(f, y)
    end
    return ccall(:jl_new_structv, Any, (Any, Ptr{Any}, UInt32), T, f, length(f))
end

"`x` as bytes, and back."
own_bytes(x) = (b = IOBuffer(); _own_put(_OwnOut(b, IdDict{Any,Int}(), IdDict{Any,Int}()), x); take!(b))
own_value(b::Vector{UInt8}) = _own_get(_OwnIn(IOBuffer(b), Any[], Any[]))
