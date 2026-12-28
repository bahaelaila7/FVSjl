# data/restart/init.txt: what the variables of the restart file are when a stand starts (BLOCK DATA, GRINIT and the like), for every variant, from
# the programs themselves: the record of a stand without trees at stop point 7.
#
#   julia --project=. tools/restart/make_init.jl <directory with FVS<v>_up> <scratch directory>
#
# A line is `variants|NAME|values`; the values are those of the array in the order of COMMON, `n*x` = n times x, strings one after the other;
# zeros and blanks at the end are left out.
using FVSjl
const KEY = "STDIDENT\nINIT\nNOTREES\nNUMCYCLE           1\nPROCESS\nSTOP\n"
# What belongs to this stand and not to the variant.
const SKIP = Set([:NPLT, :DBCN, :CASEID, :KEYFNAME, :MGMID, :ITITLE, :CDMB, :DSNIN, :DSNOUT, :IY, :IDATE, :IACT, :ISEQ, :IOPSRT, :IOPCYC, :IMGPTS, :PARMS, :IRECNT, :CACT])
runs(a) = (io = IOBuffer(); i = 1; e = findlast(!iszero, a); while e !== nothing && i <= e
    j = i; while j < length(a) && a[j+1] === a[i]; j += 1; end
    i > 1 && print(io, ' '); j > i && print(io, j - i + 1, '*'); print(io, a[i]); i = j + 1
end; String(take!(io)))
function main(bin, tmp)
    out = Dict{Tuple{Symbol,String},Vector{String}}()
    for v in split("ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws")
        d = joinpath(tmp, "init_$v"); rm(d; recursive = true, force = true); mkpath(d); write(joinpath(d, "i.key"), KEY)
        run(pipeline(Cmd(`sh -c "ulimit -c 0; timeout 60 $(abspath(bin))/FVS$(v)_up --keywordfile=i.key --stoppoint=7,-1,i.stp"`; dir = d, ignorestatus = true), stdout = devnull, stderr = devnull))
        c = open(io -> (FVSjl.read_header(io); FVSjl.read_common(io, v)), joinpath(d, "i.stp"))
        for (n, a) in c.v
            n in SKIP && continue
            t = eltype(a) == UInt8 ? rstrip(String(vec(copy(a))), ' ') : runs(vec(a))
            isempty(t) || push!(get!(out, (n, t), String[]), v)
        end
        rm(d; recursive = true)
    end
    open(joinpath(@__DIR__, "../../data/restart/init.txt"), "w") do io
        for (n, t) in sort!(collect(keys(out))); vs = out[(n, t)]; println(io, length(vs) == 24 ? "" : join(vs, ' '), '|', n, '|', t); end
    end
end
main(ARGS...)
