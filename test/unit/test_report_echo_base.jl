# The main report's sections OPTIONS SELECTED BY INPUT and OPTIONS SELECTED BY DEFAULT (io/echo_base.jl; vbase, metric/vbase and
# canada/bc initre.f, dbsin.f) for every base and DATABASE keyword, line for line against live FVS{ie,sn,cr,bc,on}_up.
# Goldens: test/fixtures/mainout/echo_base/<v>.golden, made by gen.py and make_golden.py there.
using Test, FVSjl
isdefined(@__MODULE__, :VAR) || include(joinpath(@__DIR__, "..", "harness", "tiered", "tiered_common.jl"))

const _EB = joinpath(pkgdir(FVSjl), "test", "fixtures", "mainout", "echo_base")

function _eb_cases(v)
    cases = Tuple{String,String,Vector{String},Vector{String}}[]; g = ""; part = :none; key = String[]; kw = String[]; df = String[]
    dflt = Dict{String,Vector{String}}()
    done() = isempty(g) || (length(df) == 1 && startswith(df[1], "=") ? (df = dflt[df[1][2:end]]) : (dflt[g] = df);
                            push!(cases, (g, join(key, '\n') * "\n", kw, df)))
    for b in split(read(joinpath(_EB, v * ".golden"), String), '\n')
        l = String(b)
        if startswith(l, "@@KEY "); done(); g = l[7:end]; key, kw, df = String[], String[], String[]; part = :key
        elseif l == "@@KW"; part = :kw
        elseif l == "@@DFLT"; part = :dflt
        else; push!(part === :key ? key : part === :kw ? kw : df, l); end
    end
    isempty(df) || (isempty(df[end]) && pop!(df))
    done()
    return cases
end

function _eb_sections(t)
    z = [rstrip(replace(l, r"(VERSION |VERSION ON \() *[0-9a-f]{8}" => s"\1@", r"\d\d:\d\d:\d\d" => "@", r"\d\d-\d\d-\d{4}" => "@"), [' ', '\r', '\t']) for l in split(t, '\n')]
    rule(l) = startswith(l, "-"^130)
    d = something(findfirst(i -> rule(z[i]) && occursin("OPTIONS SELECTED BY DEFAULT", z[i+1] * z[i+2]), 1:length(z)-2), length(z) + 1)
    x = something(findnext(l -> occursin("INVENTORY POINT CROSS", l), z, min(d, length(z))), length(z) + 1)
    e = x > length(z) ? length(z) : something(findnext(rule, z, x), length(z))
    return String.(z[1:d-1]), String.(z[d:e])
end

function _eb_run(v, key)
    mktempdir() do d
        cp(joinpath(pkgdir(FVSjl), "test", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
        write(joinpath(d, "s.key"), key)
        write(joinpath(d, "add.kcp"), "THINBTA          2       100\n")
        write(joinpath(d, "add2.kcp"), "THINABA          2       100\nCOMMENT\nx\nEND\n")
        cd(d) do
            s = FVSjl.next_stand!(FVSjl.StandReader("s.key"; variant = VAR[uppercase(v)], report = ("12-27-2026", "00:00:00")))
            (s, String(take!(FVSjl._mrep(s).out)))
        end
    end
end

# the first line that differs: (number, FVSjl, live)
function _eb_diff(a, b)
    i = findfirst(i -> get(a, i, nothing) != get(b, i, nothing), 1:max(length(a), length(b)))
    return i === nothing ? nothing : (i, get(a, i, "<end>"), get(b, i, "<end>"))
end

@testset "report: options selected by input and by default" begin
    for v in ("ie", "sn", "cr", "bc", "on")
        @testset "$v" begin
            for (g, key, kw, df) in _eb_cases(v)
                k, d = _eb_sections(_eb_run(v, key)[2])
                @testset "$g" begin
                    @test _eb_diff(k, kw) === nothing
                    @test _eb_diff(d, df) === nothing
                end
            end
        end
    end
end
