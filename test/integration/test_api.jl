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
