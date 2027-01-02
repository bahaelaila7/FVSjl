# The main report's section OPTIONS SELECTED BY INPUT for the keyword blocks of the extensions (io/echo_extensions.jl and the block
# readers): FMIN, RDIN, ESTAB, COVER, MISTOE, CLIMATE, ECON, ORGANON, BRUST, DFB, MPB, WSBW, line for line against live FVS.
# Goldens: test/fixtures/mainout/echo_ext/<v>.golden, made by gen.py and make_golden.py there (which program printed what: make_golden.py).
# The keyword line that opens a block and the lines of the base keywords are io/echo_base.jl's.
using Test, FVSjl
isdefined(@__MODULE__, :VAR) || include(joinpath(@__DIR__, "..", "harness", "tiered", "tiered_common.jl"))

const _EX = joinpath(pkgdir(FVSjl), "test", "fixtures", "mainout", "echo_ext")

# (name, keyfile, second file or "", live's lines)
function _ex_cases(v)
    parts = Dict{Symbol,Vector{String}}(); g = ""; part = :none; cases = Tuple{String,String,String,Vector{String}}[]
    txt(p) = haskey(parts, p) ? join(parts[p], '\n') * "\n" : ""
    done() = isempty(g) || push!(cases, (g, txt(:key), txt(:aux), parts[:kw]))
    for l in String.(split(chomp(read(joinpath(_EX, v * ".golden"), String)), '\n'))
        if startswith(l, "@@KEY "); done(); g = l[7:end]; empty!(parts); part = :key; parts[part] = String[]
        elseif l == "@@AUX" || l == "@@KW"; part = l == "@@KW" ? :kw : :aux; parts[part] = String[]
        else; push!(parts[part], l); end
    end
    done()
    return cases
end

# a few lines hold bytes of storage (an A edit of a number), which is no valid text to a regular expression
_ex_mask(l) = isvalid(l) ? replace(l, r"(VERSION |VERSION ON \() *[0-9a-f]{8}" => s"\1@", r"\d\d:\d\d:\d\d" => "@", r"\d\d-\d\d-\d{4}" => "@") : l
function _ex_section(t)
    z = [String(rstrip(_ex_mask(String(l)), [' ', '\r', '\t'])) for l in split(t, '\n')]
    d = findfirst(i -> startswith(z[i], "-"^130) && occursin("OPTIONS SELECTED BY DEFAULT", z[i+1] * z[i+2]), 1:length(z)-2)
    return d === nothing ? z : z[1:d-1]
end

function _ex_run(v, key, aux = "")
    mktempdir() do d
        write(joinpath(d, "x.key"), key); isempty(aux) || write(joinpath(d, "x.aux"), aux)
        cd(d) do
            s = FVSjl.next_stand!(FVSjl.StandReader("x.key"; variant = VAR[uppercase(v)], report = ("12-27-2026", "00:00:00")))
            (s, String(take!(FVSjl._mrep(s).out)))
        end
    end
end

# the first line that differs: (number, FVSjl, live)
function _ex_diff(a, b)
    i = findfirst(i -> get(a, i, nothing) != get(b, i, nothing), 1:max(length(a), length(b)))
    return i === nothing ? nothing : (i, get(a, i, "<end>"), get(b, i, "<end>"))
end

@testset "report: options of the extension blocks" begin
    for v in first.(splitext.(filter(endswith(".golden"), readdir(_EX))))
        @testset "$v" begin
            for (g, key, aux, kw) in _ex_cases(v)
                @testset "$g" begin
                    @test _ex_diff(_ex_section(_ex_run(v, key, aux)[2]), kw) === nothing
                end
            end
        end
    end
end

# Keyword effects that reading the options against live corrected (state after the reader; live's lines are in the goldens above).
@testset "report: keyword effects behind the extension echo" begin
    kc(k, f...) = rpad(k, 10) * join(lpad.(string.(f), 10))
    st(v, L...) = _ex_run(v, join(["STDIDENT", "T", kc("NUMCYCLE", 2), "NOTREES", L..., "PROCESS", "STOP", ""], '\n'))[1]
    codes(s) = (o = FVSjl._opcom(s); [Int(o.iact[i, 1]) for i in 1:o.imgl-1])
    @test st("on", "DFB", "END").dfb === nothing && st("ie", "DFB", "END").dfb !== nothing
    @test 2523 in codes(st("ie", "FMIN", kc("PILEBURN", 2001), "END"))
    s = st("bc", "MISTOE", kc("DMBCA", 2001, 2.5, 30, 60), "END"); o = FVSjl._opcom(s); i = findfirst(==(2010), o.iact[:, 1]); k = Int(o.iact[i, 2])
    @test o.parms[k:k+2] == Float32[2, 20, 50]                                                      # agent, strength and height inside their limits
    @test 95 in codes(st("sn", "ESTAB", kc("SPECMULT", 1, "LP", 2), "END"))
    @test 440 in codes(st("ie", "ESTAB", kc("STOCKADJ", 2001, 0.5), "END")) && !(440 in codes(st("sn", "ESTAB", kc("STOCKADJ", 2001, 0.5), "END")))
end
