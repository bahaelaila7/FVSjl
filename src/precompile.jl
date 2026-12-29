# precompile.jl — native code of whole variants, stored beside FVSjl.
#
# Julia compiles a function when it is first called, and nearly the whole time of a first run is that (docs/design/ARCHITECTURE.md). `prepare_variant("SN")`
# keeps the code: it writes a small package ("unit") into variants/, whose precompilation runs a made-up stand, and `load_variant("SN")` loads it. bin/fvsjl does
# both. The unit of IE also holds what all variants share, and the others are built on it. Units hold native code only, about 10 MB each: no line numbers, and not
# Julia's own form of the functions, which stays in FVSjl; so whatever the made-up stand does not reach is still compiled when a run needs it.

"Made-up stands of variant `v`, with a thinning and most reports, with a fire and planting too, and with nothing: writes `v`.tre into `dir` and returns the keyword records."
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
    plain = ["STDIDENT", "THREE", kw("DESIGN", "", "", "", "6.0"), kw("INVYEAR", "2000."), kw("NUMCYCLE", "2."), "ECHOSUM"]                       # no fire model, no tables
    return vcat(head("ONE"), fmt, "REWIND           2.0", head("TWO"), fire, fmt, "REWIND           2.0", plain, fmt, "STOP")
end

"""
Run the made-up stand as the programs of FVSjl do: the command line with and without a report, the program FVS, and the session that the web app and the library
use. Julia compiles a function again for each combination of keyword arguments, so the calls here have to be the calls there.
"""
function example_run(v)
    V = variant_from_code(uppercase(v))
    mktempdir() do dir
        write(joinpath(dir, "$v.key"), join(example_stand(v, dir), "\n") * "\n")
        cd(dir) do
            txt = run_keyfile("$v.key"; variant = V, output = :mainout)              # bin/fvsjl-run.jl --output mainout
            run_keyfile("$v.key"; variant = V, output = nothing)                     # without --output
            run_keyfile("$v.key"; variant = V)
            redirect_stdio(() -> fvs_main(["--keywordfile=$v.key"]; variant = V); stdout = devnull, stderr = devnull)      # bin/FVS, app/src/worker.jl
            txt
        end
    end
end

"The made-up stand in the session of the compiled library (build/library): every routine with all its attributes, called as a C program does."
function example_calls(v)
    ids = Dict(name => k for (k, (name, _)) in enumerate(LIB_CALLS))
    call(name, args...) = begin
        refs = Any[a isa Integer ? Int32[a] : a isa AbstractFloat ? Float64[a] : a isa AbstractString ? Vector{UInt8}(rpad(a, 1024)) : a for a in args]
        GC.@preserve refs begin
            addresses = Ptr{Cvoid}[pointer(r) for r in refs]; GC.@preserve addresses library_call(v, ids[name], pointer(addresses))
        end
        refs
    end
    int(name, n) = [r[1] for r in call(name, zeros(Int, n)...)]
    text(name, nm, act, x...) = call(name, nm, length(nm), act, x..., 0)
    fvsSetMemoryTables(true)
    mktempdir() do dir
        cd(dir) do
            write("$v.key", join(example_stand(v, dir), "\n") * "\n"); cmd = "--keywordfile=$v.key"
            call(:fvssetcmdline_, cmd, length(cmd), 0); call(:fvssetstoppointcodes_, -1, -1)
            for step in 1:60
                rc = call(:fvs_, 0)[1][1]; rc == 2 && break                 # STOP
                rc == 0 || error("the example of $v ended with $rc")        # library_call reports a fault and goes on; the preparation must not
                n, _, _, _, m = int(:fvsdimsizes_, 7); w = zeros(max(n, 1)); ws = zeros(m); so = int(:fvssvsdimsizes_, 6)
                both(name, nm, x...) = foreach(act -> text(name, nm, act, x...), ("get", "set"))           # each is written back as it was read
                foreach(nm -> both(:fvstreeattr_, nm, n, w), API_TREE_NAMES)
                foreach(nm -> nm in ("mcmeth", "bfmeth") || both(:fvsspeciesattr_, nm, ws), API_SPECIES_NAMES)
                foreach(nm -> both(:fvsffeattrs_, nm, m, ws), API_FFE_NAMES)
                foreach(nm -> both(:fvsevmonattr_, nm, 1.0), ("bba", "aba", "atpa", "fire", "bsclass", "myba", "mine"))
                for nm in API_SVS_NAMES
                    k = so[startswith(nm, "snag") ? 2 : startswith(nm, "cwd") ? 3 : 1]; text(:fvssvsobjdata_, nm, "get", k, zeros(max(k, 1)))
                end
                call(:fvssummary_, zeros(Int32, 22), 1, 0, 0, 0, 0); call(:fvsspeciescode_, "", "", "", 1, 0, 0, 0, 0)
                call(:fvsstandid_, "", "", "", 0, 0, 0); int(:fvsgetrestartcode_, 1); int(:fvsgeticcode_, 1)
                call(:fvsSpeciesCodeC, "", "", "", 1); call(:fvsStandIDC, "", "", "", ""); call(:fvsTreeAttrC, "dbh", 3, "get", n, w, 0)
                step == 3 && call(:fvsaddactivity_, 2010, 228, [0.0, 20.0, 1.0, 0.0, 0.0, 0.0], 6, 0)
                step == 3 && call(:fvsaddtrees_, [2.0], [1.0], [12.0], [40.0], [1.0], [5.0], 1, 0)
            end
        end
    end
    for t in fvsTableList()[2]
        d = fvsTableDims(t); n = length(t)
        call(:fvstabledims_, t, n, 0, 0, 0, 0); call(:fvstablecolumns_, t, n, d.nnum + d.ntxt, "", 1000, "", 1000, zeros(Int32, 200), 0)
        call(:fvstablenum_, t, n, 1, 1, d.nnum, zeros(max(1, d.nnum)), 0); call(:fvstabletxt_, t, n, 1, 1, d.ntxt, "", 1000, 0)
    end
    call(:fvstablelist_, "", 1000, 0, 0); fvsSetMemoryTables(false)
    return
end

# --- units ----------------------------------------------------------------------------------------------------------------------------------
const VARIANT_CODES = split("AK BC BM CA CI CR CS EC EM IE KT LS NC NE OC ON OP PN SN SO TT UT WC WS")
const SHARED_UNIT = "IE"
_units() = joinpath(_ROOT[], "variants")
_unit_file(v) = joinpath(_units(), "FVSjl$v", "src", "FVSjl$v.jl")
_unit_id(v) = Base.PkgId(Base.UUID("f5d3a1c2-9b4e-4a7d-8c61-2e0f7b9a" * bytes2hex(codeunits(v))), "FVSjl$v")
_unit_code(v) = (c = uppercase(String(v)); c in VARIANT_CODES ? c : error("There is no variant $v. Known: " * join(VARIANT_CODES, " ")))
_unit_code(v::AbstractVariant) = uppercase(String(variant_code(v)))

"The variants whose code is stored."
prepared_variants() = filter(v -> isfile(_unit_file(v)), VARIANT_CODES)

function _compile_unit(v)
    id = _unit_id(v); Base.isprecompiled(id) && return
    f = Base.locate_package(id)
    # Not --compress-sysimage: Julia 1.13.5 then fails at random when it loads the next compiled package ("Image file failed consistency check").
    r = VERSION < v"1.12" ? Base.compilecache(id, f) : Base.compilecache(id, f; flags = `--strip-metadata --strip-ir`)
    r isa Exception && throw(r)
    return
end

"""
    load_variant(variant) -> Bool

Load the stored code of a variant (a code such as `"SN"`, or a variant), so that its first run starts at once; `false` if there is none (`prepare_variant` makes
it). Code that was already running does not see it: use it in a statement of its own before the run, or call the run with `Base.invokelatest`.
"""
function load_variant(variant)::Bool
    ccall(:jl_generating_output, Cint, ()) == 1 && return false               # a unit that is being compiled
    v = _unit_code(variant); id = _unit_id(v)
    haskey(Base.loaded_modules, id) && return true
    isfile(_unit_file(v)) || return false
    _units() in LOAD_PATH || push!(LOAD_PATH, _units())
    try
        v == SHARED_UNIT || _compile_unit(SHARED_UNIT)
        _compile_unit(v); Base.require(id); return true
    catch e
        @warn "The stored code of variant $v could not be loaded; Julia compiles it for this run." exception = e; return false
    end
end

"""
    prepare_variant(variant; library = false) -> Bool

Compile a variant and store its code beside FVSjl, for `load_variant`. It takes about two minutes, once; after a change of FVSjl the next `load_variant` repeats
it. The first variant takes longer, because the code that all variants share (the unit of IE) is made with it. Julia started with `-g0`, as `bin/fvsjl` does,
makes smaller files; code stored with `-g0` is used by processes with `-g0` only. `library`: also the code of the routines of the shared library.
"""
function prepare_variant(variant; library::Bool = false)::Bool
    v = _unit_code(variant); v == SHARED_UNIT || prepare_variant(SHARED_UNIT; library) || return false
    f = _unit_file(v); d = dirname(dirname(f)); mkpath(dirname(f)); more = v == SHARED_UNIT ? "" : "FVSjl$SHARED_UNIT = \"$(_unit_id(SHARED_UNIT).uuid)\"\n"
    _write_if_new(joinpath(d, "Project.toml"), """
        name = "FVSjl$v"
        uuid = "$(_unit_id(v).uuid)"

        [deps]
        FVSjl = "f5d3a1c2-9b4e-4a7d-8c61-2e0f7b9a4d33"
        PrecompileTools = "aea7be01-6a6a-4083-8856-8a6e6704d82a"
        $more""")
    _write_if_new(f, """
        # Made by FVSjl.prepare_variant: holds the compiled code of variant $v and nothing else.
        module FVSjl$v
        using FVSjl: example_run, example_calls
        using PrecompileTools: @compile_workload
        $(v == SHARED_UNIT ? "" : "using FVSjl$SHARED_UNIT")
        @compile_workload (example_run("$(lowercase(v))")$(library ? "; example_calls(\"$(lowercase(v))\")" : ""))
        end
        """)
    ok = load_variant(v); ok || rm(d; recursive = true)
    return ok
end
"An unchanged file keeps its time, and the compiled code stays valid."
_write_if_new(f, text) = isfile(f) && read(f, String) == text || write(f, text)
