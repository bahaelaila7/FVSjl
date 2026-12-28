# test_api.jl — the functions of base/apisubs.f (src/api) against the shared libraries of Fortran FVS: IE, SN, CS and BC. Each script of
# test/fixtures/api/scripts is a sequence of API calls (test/helpers/api_script.jl); the golden <v>_<script>.txt.gz has what the calls returned
# and what the run wrote (make_goldens.py). Not compared: "wk6", a work array that FVSjl does not have (docs/LIBRARY.md).
using Test, FVSjl
using SHA: sha1
include(joinpath(@__DIR__, "..", "helpers", "api_script.jl"))

const _API_FX = joinpath(@__DIR__, "..", "fixtures", "api")
_api_sha(t) = first(bytes2hex(sha1(codeunits(t))), 10)
_api_short(l) = (w = split(l, ' '); length(w) <= 8 ? String(l) : join((w[1:3]..., length(w) - 3, _api_sha(join(w[4:end], ' '))), ' '))
function _api_files(d)
    out = String[]
    for f in sort(readdir(d))
        splitext(f)[2] in (".sum", ".out", ".trl") || continue
        t = String(Char.(read(joinpath(d, f))))
        t = replace(t, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}" => "#")
        ls = String.(rstrip.(isspace, split(t, '\n')))
        push!(out, "file $f $(length(ls)) $(_api_sha(String(UInt8.(collect(join(ls, '\n'))))))"); endswith(f, ".sum") && append!(out, ls)
    end
    return out
end
function _api_case(v, script)
    mktempdir() do d
        for f in readdir(_API_FX)
            startswith(f, v * "_") && endswith(f, ".key") && (cp(joinpath(_API_FX, f), joinpath(d, f)); cp(joinpath(_API_FX, "$v.tre"), joinpath(d, f[1:end-4] * ".tre")))
        end
        cd(d) do
            t = api_trace(FVSjl.variant_from_code(uppercase(v)), [replace(l, "{v}" => v) for l in readlines(joinpath(_API_FX, "scripts", "$script.txt"))])
            return vcat(_api_short.(t), _api_files(d))
        end
    end
end
_api_keep(l) = !startswith(l, "tree wk6 ") && l != " Not yet implemented" && !isempty(l)

@testset "API: attributes, activities and added trees against FVS<v>.so" begin
    FVSjl._CASE_UUID[] = true                                             # CaseID in the form FVS gives it, as in the shared library
    try
        for v in ("ie", "sn", "cs", "bc"), f in sort(readdir(joinpath(_API_FX, "scripts")))
            sc = splitext(f)[1]
            want = filter(_api_keep, split(read(`gzip -dc $(joinpath(_API_FX, "$(v)_$sc.txt.gz"))`, String), '\n'))
            got = filter(_api_keep, _api_case(v, sc))
            @testset "$v $sc" begin
                @test length(got) == length(want)
                bad = [(w, g) for (w, g) in zip(want, got) if w != g]
                @test bad == Tuple{String,String}[]
            end
        end
    finally
        FVSjl._CASE_UUID[] = false
    end
end

# The entries of the compiled library for C strings and for char** (R's .C), called with addresses as build/library's C code does it. Behind the last
# argument is the address of a guard, which must stay as it is.
@testset "API: the C calling forms" begin
    ids = Dict(n => k for (k, (n, _)) in enumerate(FVSjl.LIB_CALLS)); ses = FVSjl._lib_session("ie")
    function ccall_(name::Symbol, args...)                                # strings and vectors; returns them as they are afterwards
        cc = startswith(String(name), "Cfvs"); guard = fill(0x7f, 64)
        b = Any[a isa String ? vcat(Vector{UInt8}(a), zeros(UInt8, 60)) : a isa Integer ? Int32[a] : copy(a) for a in args]
        length(b) == FVSjl.LIB_CALLS[ids[name]][2] || error("$name takes $(FVSjl.LIB_CALLS[ids[name]][2]) arguments")
        GC.@preserve b guard begin
            pp = Ptr{Cvoid}[pointer(x) for x in b]
            GC.@preserve pp begin
                v = Ptr{Cvoid}[cc && args[i] isa String ? pointer(pp, i) : pp[i] for i in eachindex(b)]; append!(v, fill(Ptr{Cvoid}(pointer(guard)), 8))
                GC.@preserve v FVSjl.library_call("ie", ids[name], pointer(v))
            end
        end
        @test all(==(0x7f), guard)
        return Any[args[i] isa String ? unsafe_string(pointer(x)) : x isa Vector{Int32} ? Int(x[1]) : x for (i, x) in enumerate(b)]
    end
    mktempdir() do d
        cp(joinpath(_API_FX, "ie_f.key"), joinpath(d, "ie_f.key")); cp(joinpath(_API_FX, "ie.tre"), joinpath(d, "ie_f.tre"))
        cd(d) do
            @test ccall_(:fvsSetCmdLineC, "--keywordfile=ie_f.key", 22, -9)[3] == 0
            fvsSetStoppointCodes(ses, 2, 2000); @test fvs_step!(ses) == 0
            n = fvsDimSizes(ses).ntrees; m = FVSjl.nspecies(ses.variant); id = fvsStandID(ses)
            for form in ("fvs%C", "Cfvs%")
                f(x) = Symbol(replace(form, "%" => x))
                w = zeros(n); fvsTreeAttr(ses, "dbh", "get", w); @test ccall_(f("TreeAttr"), "dbh", 3, "get", n, zeros(n), -9)[5:6] == [w, 0]
                w = zeros(m); fvsSpeciesAttr(ses, "spsdi", "get", w); @test ccall_(f("SpeciesAttr"), "spsdi", 5, "get", zeros(m), -9)[4:5] == [w, 0]
                w = zeros(m); fvsFFEAttrs(ses, "fallyrs0", "get", w); @test ccall_(f("FFEAttrs"), "fallyrs0", 8, "get", m, zeros(m), -9)[5:6] == [w, 0]
                @test ccall_(f("EvmonAttr"), "year", 4, "get", [0.0], -9)[4:5] == [[2000.0], 0]
                k = fvsSVSDimSizes(ses)[1]; w = zeros(k); r = fvsSVSObjData(ses, "xloc", "get", w); @test ccall_(f("SVSObjData"), "xloc", 4, "get", k, zeros(k), -9)[5:6] == [w, r]
                @test ccall_(f("SpeciesCode"), "????", "????", "??????", 1)[1:3] == collect(String.(rstrip.(fvsSpeciesCode(ses, 1)[2:4])))
                @test ccall_(f("SpeciesCode"), "????", "????", "??????", m + 1)[1:3] == ["", "", ""]
                @test ccall_(f("StandID"), "?", "?", "?", "?")[1:3] == [id.stand_id, id.stand_cn, id.mgmt_id]
                @test ccall_(f("UnitConversion"), "CMtoIN", 6, [0.0], -9)[3:4] == [[fvsUnitConversion("CMtoIN")[2]], 0]
                ccall_(f("CloseFile"), "ie_f.out", 8)
            end
        end
    end
    delete!(FVSjl._LIB_SESSIONS, "ie"); FVSjl._CASE_UUID[] = false
end
