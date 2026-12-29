# =============================================================================
# insect_hosts.jl — the host tables of the insect and rust models in the variants for which FVS has none.
#
# FVS keeps what a model knows of a variant's species in BLOCK DATA files (dfblkd<v>.f, tminit<v>.f, mpblkd<v>.f, bwebk<v>.f, bwebms<v>.f,
# brblkd<v>.f, bmblkd<v>.f), and has them for some variants only. data/insect_hosts.csv gives the other variants that grow a host tree the same
# tables, one line per species:
#   dfb      IFVSSP, the beetle model's species number (1-39, the row of WINSUC); 3 is the host, Douglas-fir
#   dftm     1 IDFCOD, 2 IGFCOD, 0 neither
#   mpb      MPBSPM, the surface equation: W white pine, L larch, D Douglas-fir, P ponderosa pine, H the host, lodgepole pine
#   wsbw     IBWSPM: 1 white fir, 2 Douglas-fir, 3 grand fir, 4 subalpine fir, 5 spruce, 6 larch, 7 not a host
#   biomass  IBIOMP, the foliage equation of bwebms.f
#   brust    BRSPM, the rust model's host number 1 or 2, 0 not a host
#   wwpb     ISPFLL, the snag fall class of the Westwide pine beetle model: 1 slow, 2 medium, 3 fast
# '.' = FVS has the table itself, or the variant has no host. Of the eastern variants only the hosts are listed.
# Each value is the one that FVS's own tables give the same species (by FIA code) in other variants; where they differ, and for the species that
# are in none, docs/FVS_SOURCE_BUGS.md "Insect models" says which value was taken. test/unit/test_insect_hosts.jl checks this.
# =============================================================================

struct InsectHosts
    dfb::Vector{Int}; idfspc::Int
    idfcod::Int; igfcod::Int
    mpb::String; idxlp::Int
    ibwspm::Vector{Int}; ibiomp::Vector{Int}
    brspm::Vector{Int}; brspc::NTuple{2,String}
    ispfll::Vector{Int32}
end

const _INSECT_HOSTS_CSV = joinpath(@__DIR__, "..", "..", "data", "insect_hosts.csv")
include_dependency(_INSECT_HOSTS_CSV)

function _read_insect_hosts(path::AbstractString)
    byv = Dict{String,Vector{Vector{String}}}()
    for l in Iterators.drop(eachline(path), 1)
        c = String.(split(l, ',')); push!(get!(byv, c[1], Vector{String}[]), c)
    end
    out = Dict{String,InsectHosts}()
    for (v, rows) in byv
        n = nspecies(variant_from_code(v))
        col(k, dflt) = (x = fill(dflt, n); for r in rows; r[k] == "." || (x[parse(Int, r[2])] = parse(Int, r[k])); end; x)
        has(k) = any(r -> r[k] != ".", rows)
        ints(k, dflt) = has(k) ? col(k, dflt) : Int[]
        code(k, h, dflt = "") = (i = findfirst(r -> r[k] == h, rows); i === nothing ? (dflt, 0) : (rows[i][3], parse(Int, rows[i][2])))
        dftm = ints(6, 0); mpb = has(7) ? join(r[7] == "H" ? '.' : only(r[7]) for r in rows) : ""
        out[v] = InsectHosts(ints(5, 30), has(5) ? something(findfirst(==(202), [parse(Int, "0" * r[4]) for r in rows]), 0) : 0,
                             something(findfirst(==(1), dftm), 0), something(findfirst(==(2), dftm), 0), mpb, code(7, "H")[2],
                             ints(8, 7), ints(9, 11), ints(10, 0), (code(10, "1", "WP")[1], code(10, "2", "SP")[1]), Int32.(ints(11, 2)))
    end
    return out
end
const _INSECT_HOSTS = _read_insect_hosts(_INSECT_HOSTS_CSV)

"The variant's row of data/insect_hosts.csv, `nothing` if it has none."
insect_hosts(v)::Union{Nothing,InsectHosts} = v isa AbstractVariant ? get(_INSECT_HOSTS, variant_code(v), nothing) : nothing
