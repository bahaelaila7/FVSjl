# =============================================================================
# restart_file.jl — the restart file as the session uses it (src/api/session.jl): PUTSTD, GETSTD and the file's header.
#
#   <file>          the restart file of the Fortran program of the same variant (restart_layout.jl): FVS reads what FVSjl writes and the other way round
#   <file>.fvsjl    FVSjl's own state of the same stands (restart_own.jl), with the place and the checksum of each stand's record in <file>
#
# A stand whose record is still the one FVSjl wrote, with the same build, goes on from its own state, which is complete. Any other is made from its record
# (restart_read.jl): one that FVS wrote, or one whose second file is missing or of another build. It then goes on with what the record has, as FVS does.
# =============================================================================

struct RestartOwn; at::Int; crc::UInt32; blob::Vector{UInt8}; pics::Int; names::Vector{String}; end      # a stand of the second file
mutable struct RestartIn
    file::String
    head::RstHeader
    variant::AbstractVariant
    own::Vector{RestartOwn}
    stumps::Vector{CutRecord}               # ISHOOT, DSTUMP, PRBREM, JSHAGE as the stands so far have left them
end
"ESTUMP's list before ESUCKR takes it."
restart_stumps!(r::RestartIn, l::Vector{CutRecord}) = (length(r.stumps) < length(l) && resize!(r.stumps, length(l)); copyto!(r.stumps, l); nothing)
_own_file(f::AbstractString) = f * ".fvsjl"

function _crc(b::AbstractVector{UInt8})::UInt32
    c = 0xffffffff; for x in b; c = _CRC_TABLE[((c ⊻ x) & 0xff)+1] ⊻ (c >> 8); end; return ~c
end
const _CRC_TABLE = UInt32[(c = UInt32(i); for _ in 1:8; c = isodd(c) ? 0xedb88320 ⊻ (c >> 1) : c >> 1; end; c) for i in 0:255]

"Begins the restart file on `io`."
function restart_begin(io::IO, file::AbstractString, h::RstHeader, build::String)
    write_header(io, h)
    open(f -> (write(f, _OWN_MAGIC); _own_blob(f, codeunits(build))), _own_file(file), "w")
    return
end
_own_blob(io, b) = (write(io, htol(Int64(length(b)))); write(io, b))
function _own_blob(io)
    n = ltoh(read(io, Int64)); (0 <= n <= filesize(io) - position(io)) || throw(EOFError()); return read(io, n)
end

"PUTSTD: the stand of `K`, stopped at `code`; `nrpts` reports of stands before it are in the scratch file. Returns their number now."
function restart_put(io::IO, file::AbstractString, K::KeyRun, code::Int, own::Vector{UInt8}, names, nrpts::Int)::Int
    b = IOBuffer(); write_common(b, common_of(K, code, nrpts)); r = take!(b); at = position(io); write(io, r); flush(io)
    _put_scratch(K, K.base, nrpts)
    open(_own_file(file), "a") do f
        write(f, htol(Int64(at)), htol(_crc(r))); _own_blob(f, own); write(f, htol(Int64(svs_pictures(K)))); _own_blob(f, codeunits(join(names, '\n')))
    end
    return nrpts + length(get(_mrep(K.s).e, :gen, ()))
end

"The header of the restart file and what goes with it. `ArgumentError` when it is none, `EOFError` when it ends early."
function restart_open(io::IO, file::AbstractString, variant::AbstractVariant, build::String)::RestartIn
    h = read_header(io); at = position(io); own = RestartOwn[]
    f = _own_file(file)
    isfile(f) && open(f) do g
        try
            (read(g, ncodeunits(_OWN_MAGIC)) == codeunits(_OWN_MAGIC) && String(_own_blob(g)) == build) || return
            while !eof(g)
                a = ltoh(read(g, Int64)); c = ltoh(read(g, UInt32)); b = _own_blob(g); n = ltoh(read(g, Int64))
                push!(own, RestartOwn(a, c, b, n, split(String(_own_blob(g)), '\n'; keepempty = false)))
            end
        catch e; e isa EOFError || rethrow()                                # the file of a run that was cut off: the stands that are complete
        end
    end
    v = eof(io) ? variant : _restart_variant(io, variant); seek(io, at)
    return RestartIn(String(file), h, v, own, CutRecord[])
end
"The variant that wrote the file: the one the session has, or the one whose layout and VARACD the first stand has."
function _restart_variant(io::IO, variant::AbstractVariant)::AbstractVariant
    at = position(io); w = lowercase(variant_code(variant)); all = [w; filter!(!=(w), sort!(collect(keys(_RST_VARIANTS))))]
    for v in all
        seek(io, at)
        c = try; read_common(io, v); catch e; e isa Union{ArgumentError,EOFError,BoundsError,InexactError,OverflowError} || rethrow(); nothing; end
        c !== nothing && lowercase(fstr(c, :VARACD)) == v && return v == w ? variant : variant_from_code(uppercase(v))
    end
    return variant
end
const _RST_VARIANTS = Dict(v => true for v in ("ak", "bc", "bm", "ca", "ci", "cr", "cs", "ec", "em", "ie", "kt", "ls", "nc", "ne", "oc", "on", "op", "pn", "sn", "so", "tt", "ut", "wc", "ws"))

"""
GETSTD: the next stand of the file as `(what, run)`: `(:end, nothing)`, `(:own, bytes)` with FVSjl's own state of it, or `(:fvs, record)`.
"""
function restart_next(io::IO, r::RestartIn)
    eof(io) && return :end, nothing
    at = position(io); c = try; read_common(io, lowercase(variant_code(r.variant))); catch e; e isa EOFError || rethrow(); nothing; end
    c === nothing && return :end, nothing                                   # DSTASH takes a file that ends inside a stand for the end, too
    to = position(io); k = findfirst(o -> o.at == at, r.own)
    k === nothing || (seek(io, at); _crc(read(io, to - at)) == r.own[k].crc && return :own, r.own[k].blob)
    seek(io, to)
    return :fvs, c
end
"The files the stands of the file have written to and their SVS pictures, as FVSjl's second file has them."
restart_names(r::RestartIn) = (Set{String}(n for o in r.own for n in o.names), maximum(o -> o.pics, r.own; init = 0))
