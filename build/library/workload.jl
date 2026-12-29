# workload.jl — run by PackageCompiler while it builds the library: the methods that are compiled here are in the image, others are compiled when
# a caller first needs them. For each variant of ENV["FVSJL_LIB_VARIANTS"] a made-up stand, driven through `library_call` as a C caller would.
using FVSjlLib
const F = FVSjlLib.FVSjl

const IDS = Dict(name => k for (k, (name, _)) in enumerate(F.LIB_CALLS))
"One call: Int, Float64, String and vector arguments; returns them as they are afterwards."
function call(v, name::Symbol, args...)
    refs = Any[a isa Integer ? Int32[a] : a isa AbstractFloat ? Float64[a] : a isa AbstractString ? Vector{UInt8}(rpad(a, 1024)) : a for a in args]
    GC.@preserve refs F.library_call(v, IDS[name], pointer(Ptr{Cvoid}[pointer(r) for r in refs]))
    return refs
end
int(v, name, n) = [r[1] for r in call(v, name, zeros(Int, n)...)]

function drive(v)
    mktempdir() do dir
        cd(dir) do
            write("$v.key", join(F.example_stand(v, dir), "\n") * "\n")
            cmd = "--keywordfile=$v.key"
            call(v, :fvssetcmdline_, cmd, length(cmd), 0)
            call(v, :fvssetstoppointcodes_, -1, -1)
            for step in 1:60
                call(v, :fvs_, 0)[1][1] == 0 || break
                n, _, _, _, m = int(v, :fvsdimsizes_, 7); w = zeros(max(n, 1)); ws = zeros(m); so = int(v, :fvssvsdimsizes_, 6)
                for nm in F.API_TREE_NAMES, act in ("get", "set"); call(v, :fvstreeattr_, nm, length(nm), act, n, w, 0); end
                for nm in F.API_SPECIES_NAMES, act in ("get", "set")
                    nm in ("mcmeth", "bfmeth") || call(v, :fvsspeciesattr_, nm, length(nm), act, ws, 0)
                end
                for nm in F.API_FFE_NAMES, act in ("get", "set"); call(v, :fvsffeattrs_, nm, length(nm), act, m, ws, 0); end
                for nm in F.API_SVS_NAMES
                    k = so[startswith(nm, "snag") ? 2 : startswith(nm, "cwd") ? 3 : 1]; call(v, :fvssvsobjdata_, nm, length(nm), "get", k, zeros(max(k, 1)), 0)
                end
                for nm in ("bba", "aba", "atpa", "fire", "bsclass", "myba", "mine"), act in ("get", "set"); call(v, :fvsevmonattr_, nm, length(nm), act, 1.0, 0); end
                call(v, :fvssummary_, zeros(Int32, 22), 1, 0, 0, 0, 0); call(v, :fvsspeciescode_, "", "", "", 1, 0, 0, 0, 0)
                call(v, :fvsstandid_, "", "", "", 0, 0, 0); int(v, :fvsgetrestartcode_, 1); int(v, :fvsgeticcode_, 1)
                call(v, :fvsSpeciesCodeC, "", "", "", 1); call(v, :fvsStandIDC, "", "", "", ""); call(v, :fvsTreeAttrC, "dbh", 3, "get", n, w, 0)
                step == 3 && call(v, :fvsaddactivity_, 2010, 228, [0.0, 20.0, 1.0, 0.0, 0.0, 0.0], 6, 0)
                step == 3 && call(v, :fvsaddtrees_, [2.0], [1.0], [12.0], [40.0], [1.0], [5.0], 1, 0)
            end
        end
    end
end

F.fvsSetMemoryTables(true)
for v in split(ENV["FVSJL_LIB_VARIANTS"])
    try
        drive(String(v))
    catch e                                                     # the library works without; the first calls are slower then
        @warn "workload of $v stopped" exception = (e, catch_backtrace())
    end
end
for t in F.fvsTableList()[2]
    d = F.fvsTableDims(t); n = length(t)
    call("ie", :fvstabledims_, t, n, 0, 0, 0, 0); call("ie", :fvstablecolumns_, t, n, d.nnum + d.ntxt, "", 1000, "", 1000, zeros(Int32, 200), 0)
    call("ie", :fvstablenum_, t, n, 1, 1, d.nnum, zeros(max(1, d.nnum)), 0); call("ie", :fvstabletxt_, t, n, 1, 1, d.ntxt, "", 1000, 0)
end
call("ie", :fvstablelist_, "", 1000, 0, 0)
F.fvsSetMemoryTables(false)
