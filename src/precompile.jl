# precompile.jl — native code of whole variants, stored with the package.
#
# Julia compiles a function when it is first called, and nearly the whole time of a first run is that (docs/design/ARCHITECTURE.md). The preference "precompile"
# names the variants whose code is compiled once, when the package is built, and loaded after that. None by default: every change of a source
# file builds the package again, with all the variants named. In LocalPreferences.toml beside the Project.toml of the environment:
#     [FVSjl]
#     precompile = ["IE", "SN"]
using PrecompileTools: @setup_workload, @compile_workload
using Preferences: @load_preference

"A made-up stand of variant `v` with a thinning, a fire, planting and most reports: writes `v`.tre into `dir` and returns the keyword records."
function example_stand(v, dir)
    c = coefficients(variant_from_code(uppercase(v))); sp = [rpad(rstrip(a), 3)[1:3] for a in c.code_alpha]; n = length(sp)
    open(joinpath(dir, "$v.tre"), "w") do io                                # intree.f: plot, tree, count, history, species, DBH, increment, height, crown
        for i in 1:36
            println(io, Printf.@sprintf("%4d%3d%6.1f1%s%4.1f%3.1f%3d   %4s%1d", 1 + i % 6, i, 6 + i % 5, sp[1+(5i)%n], 0.6 + 1.3 * (i % 13), 0.5 + 0.1 * (i % 7),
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

"One run of the made-up stand, as the command line does it."
function example_run(v)
    mktempdir() do dir
        write(joinpath(dir, "$v.key"), join(example_stand(v, dir), "\n") * "\n")
        cd(() -> run_keyfile("$v.key"; variant = variant_from_code(uppercase(v)), output = :mainout), dir)
    end
end

const PRECOMPILED = String.(@load_preference("precompile", String[]))
@setup_workload begin
    @compile_workload begin
        for v in PRECOMPILED
            try example_run(lowercase(v)) catch e; @warn "FVSjl: the stand that compiles $v stopped" exception = e end
        end
    end
end
