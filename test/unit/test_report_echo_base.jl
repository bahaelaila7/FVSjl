# The main report's sections OPTIONS SELECTED BY INPUT and OPTIONS SELECTED BY DEFAULT (io/echo_base.jl; vbase, metric/vbase and
# canada/bc initre.f, dbsin.f) for every base and DATABASE keyword, line for line against live FVS{ie,sn,cr,bc,on}_up.
# The other 19 variants: the default section after BAMAX, SDIMAX, SITECODE, STDINFO and BFVOLUME cards.
# Goldens: test/fixtures/mainout/echo_base/<v>.golden, made by gen.py, gen24.py and make_golden.py there.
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
    for v in first.(splitext.(filter(endswith(".golden"), readdir(_EB))))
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

# Keyword effects that reading the options against live corrected (state after the reader; live's lines are in the goldens above).
@testset "report: keyword effects behind the echo" begin
    kc(k, f...) = rpad(k, 10) * join(lpad.(string.(f), 10))
    st(v, L...) = _eb_run(v, join(["STDIDENT", "T", kc("NUMCYCLE", 2), L..., "NOTREES", "PROCESS", "STOP", ""], '\n'))[1]
    for v in ("bc", "on")
        c = st(v, kc("STRCLASS", 1, 30, 10, 50, 20, 500), kc("SDIMAX", 0)).control
        @test c.strclass_thresh[2] == 10f0 * 0.3937f0          # metric/base/ksstag.f: SSDBH = ARRAY(3)*CMtoIN
    end
    s = st("ie", rpad("STDINFO", 10) * lpad("118", 10), kc("STDINFO", 999)); @test s.plot.user_forest_code == 118     # FORKOD keeps KODFOR's last known forest
    c = st("ie", kc("TIMEINT", 2, 7), kc("TIMEINT", 0, 8)).control; @test c.year == 8 && all(iszero, c.cycle_lengths)   # "all cycles" overwrites cycle 2
    s = st("ie", rpad("SPCODES", 10) * rpad("DF", 10), "ZA")
    @test strip(s.coef.code_alpha[3]) == "ZA" && strip(s.species.alpha[3]) == "DF"                                    # JSP, not NSP
    @test FVSjl.resolve_species("ZA", s.variant, s.species, s.coef)[1] == 3
    mktempdir() do d                                           # fsql3_colint truncates a REAL cell: live prints AGE: 45, NUM_PLOTS: 2
        src = joinpath(pkgdir(FVSjl), "test", "fixtures", "tiered", "ie"); cp(joinpath(src, "stands.db"), joinpath(d, "stands.db"))
        write(joinpath(d, "s.key"), read(joinpath(src, first(filter(endswith("_none.key"), readdir(src)))), String))
        db = FVSjl.SQLite.DB(joinpath(d, "stands.db")); FVSjl.DBInterface.execute(db, "UPDATE FVS_STANDINIT_COND SET AGE = 45.7, NUM_PLOTS = 2.6"); close(db)
        s = cd(() -> FVSjl.next_stand!(FVSjl.StandReader("s.key"; variant = VAR["IE"])), d)
        @test s.plot.stand_age == 45 && s.plot.points_inv == 2
    end
    mktempdir() do d                                           # BC READCORD (canada/bc/dgf.f:2228): .sum of FVSbc_up
        fx = joinpath(pkgdir(FVSjl), "test", "fixtures", "mainout", "readcord_bc")
        cp(joinpath(pkgdir(FVSjl), "test", "fixtures", "tiered", "bc", "stands.db"), joinpath(d, "stands.db")); cp(joinpath(fx, "s.key"), joinpath(d, "s.key"))
        r = cd(() -> FVSjl.run_keyfile("s.key"; variant = VAR["BC"], output = :sum), d)
        row(t) = [split(l) for l in split(t, '\n') if !isempty(strip(l)) && !startswith(l, "-999")]
        @test row(r) == row(read(joinpath(fx, "s.live.sum"), String))
    end
end
