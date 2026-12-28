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

function stand(v, dir)
    c = F.coefficients(F.variant_from_code(uppercase(v))); sp = [rpad(rstrip(a), 3)[1:3] for a in c.code_alpha]; n = length(sp)
    open(joinpath(dir, "$v.tre"), "w") do io                                # intree.f: plot, tree, count, history, species, DBH, increment, height, crown
        for i in 1:36
            println(io, F.Printf.@sprintf("%4d%3d%6.1f1%s%4.1f%3.1f%3d   %4s%1d", 1 + i % 6, i, 6 + i % 5, sp[1+(5i)%n], 0.6 + 1.3 * (i % 13), 0.5 + 0.1 * (i % 7),
                                          6 + 5 * (i % 13), "", 3 + i % 5))
        end
    end
    kw(k, a...) = rpad(k, 10) * join(lpad(x, 10) for x in a)
    head(nm) = ["STDIDENT", nm, kw("DESIGN", "", "", "", "6.0"), kw("INVYEAR", "2000."), kw("NUMCYCLE", "3."), "DATABASE", "DSNOUT", "w.db", "SUMMARY           2",
                "TREELIDB          2", "COMPUTDB          2", "CARBREPT", "POTFIRDB          2", "FUELSOUT          2", "END", "COMPUTE            0", "MYBA = BBA", "END",
                "FMIN", "POTFIRE", "CARBREPT", "FUELOUT", "CARBCUT", "SNAGOUT", "END", kw("THINBBA", "2010.", "60."), "TREELIST           0", "ECHOSUM", "STRCLASS           1"]
    fmt = ["TREEFMT", "(I4,T1,I4,T8,F6.1,I1,A3,F4.1,F3.1,F3.0,T60,F3.0,T60,F3.1,T35,I1,", "T60,I2,T66,5I1,T66,7I1,T75,F3.0)", "TREEDATA", "PROCESS", ""]
    fire = ["FMIN", kw("SIMFIRE", "2010."), "END", kw("SVS", "1"), "ESTAB", kw("PLANT", "2010.", "1.", "200."), "END"]
    return vcat(head("ONE"), fmt, "REWIND           2.0", head("TWO"), fire, fmt, "STOP")
end

function drive(v)
    mktempdir() do dir
        cd(dir) do
            write("$v.key", join(stand(v, dir), "\n") * "\n")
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
