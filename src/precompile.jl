# precompile.jl — native code of whole variants, stored with the package.
#
# Julia compiles a function when it is first called, and nearly the whole time of a first run is that (docs/design/ARCHITECTURE.md). Two ways to keep the code:
#   1. The preference "precompile" names variants whose code is stored with FVSjl itself. In LocalPreferences.toml beside the Project.toml of the environment:
#          [FVSjl]
#          precompile = ["IE"]
#      One is enough: it holds what all variants share. Each one more needs 0.7 GB more memory at once. None by default: every change of a source file builds it again.
#   2. A unit per variant, on top of that: `prepare_variant("SN")` writes a small package into variants/ and compiles it (2.8 GB of memory, 2 minutes, 40 MB);
#      `load_variant("SN")` loads it. bin/fvsjl does both.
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

# --- units ----------------------------------------------------------------------------------------------------------------------------------
const VARIANT_CODES = split("AK BC BM CA CI CR CS EC EM IE KT LS NC NE OC ON OP PN SN SO TT UT WC WS")
const UNITS = normpath(joinpath(@__DIR__, "..", "variants"))
_unit_file(v) = joinpath(UNITS, "FVSjl$v", "src", "FVSjl$v.jl")
_unit_uuid(v) = "f5d3a1c2-9b4e-4a7d-8c61-2e0f7b9a" * bytes2hex(codeunits(v))
_unit_code(v) = (c = uppercase(String(v)); c in VARIANT_CODES ? c : error("There is no variant $v. Known: " * join(VARIANT_CODES, " ")))
_unit_code(v::AbstractVariant) = uppercase(String(variant_code(v)))

"The variants whose code is stored: with the package, or as units."
prepared_variants() = sort!(unique!([uppercase.(PRECOMPILED); filter(v -> isfile(_unit_file(v)), VARIANT_CODES)]))

"""
    load_variant(variant) -> Bool

Load the stored code of a variant (a code such as `"SN"`, or a variant), so that its first run starts at once; `false` if there is none (`prepare_variant` makes
it). Code that was already running does not see it: use it in a statement of its own before the run, or call the run with `Base.invokelatest`.
"""
function load_variant(variant)::Bool
    v = _unit_code(variant); (v in uppercase.(PRECOMPILED) || !isfile(_unit_file(v))) && return v in uppercase.(PRECOMPILED)
    UNITS in LOAD_PATH || push!(LOAD_PATH, UNITS)
    try Base.require(Base.PkgId(Base.UUID(_unit_uuid(v)), "FVSjl$v")); return true
    catch e; @warn "The stored code of variant $v could not be loaded; Julia compiles it for this run." exception = e; return false end
end

"""
    prepare_variant(variant) -> Bool

Compile a variant and store its code beside FVSjl, for `load_variant`. It takes about two minutes, once; after a change of FVSjl the next `load_variant` repeats it.
"""
function prepare_variant(variant)::Bool
    v = _unit_code(variant); v in uppercase.(PRECOMPILED) && return true
    f = _unit_file(v); d = dirname(dirname(f)); mkpath(dirname(f))
    write(joinpath(d, "Project.toml"), """
        name = "FVSjl$v"
        uuid = "$(_unit_uuid(v))"

        [deps]
        FVSjl = "f5d3a1c2-9b4e-4a7d-8c61-2e0f7b9a4d33"
        PrecompileTools = "aea7be01-6a6a-4083-8856-8a6e6704d82a"
        """)
    write(f, """
        # Made by FVSjl.prepare_variant: holds the compiled code of variant $v and nothing else.
        module FVSjl$v
        using FVSjl: example_run
        using PrecompileTools: @compile_workload
        @compile_workload example_run("$(lowercase(v))")
        end
        """)
    ok = load_variant(v); ok || rm(d; recursive = true)
    return ok
end
"Remove the units of all variants but these."
keep_variants(list) = foreach(v -> v in uppercase.(list) || rm(dirname(dirname(_unit_file(v))); recursive = true, force = true), VARIANT_CODES)
