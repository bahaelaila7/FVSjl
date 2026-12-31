# test_debug_neutral.jl — DEBUG only adds text to the main report. In each of the 24 variants a stand with fire, root disease (where the variant has it),
# COVER, planting, a thinning and stump sprouts runs with DEBUG for all routines and without; a caller changes its trees at every stop point (base/grincr.f,
# base/gradd.f). What the calls return, the tables, the .sum and the tree list must be the same. No golden: FVSjl against itself. (Found with it: RDMN2,
# FMSDIT and CVBROW ran ahead of stop points 1 and 6, where FVS has them, only with DEBUG.) DEBUG_NEUTRAL=ie,so runs a part.
using Test, FVSjl
import SQLite, DBInterface
include(joinpath(@__DIR__, "..", "helpers", "api_script.jl"))

const _DN_VARIANTS = split("ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws")
_dn_kw(k, x...) = rpad(k, 10) * join(lpad(string(q), 10) for q in x)
function _dn_key(v, debug::Bool, tally = String[])
    m = v in ("bc", "on")                                                  # metric input
    k = String["STDIDENT", "NEUTRAL", debug ? "DEBUG" : "NODEBUG", "DATABASE", "DSNOUT", "out.db", "SUMMARY", "COMPUTDB", "TREELIDB", "CUTLIDB", "ATRTLIDB",
               "FUELSOUT", "FUELREDB", "BURNREDB", "MORTREDB", "SNAGSUDB", "POTFIRDB", "CARBREDB", "END", _dn_kw("INVYEAR", 2010), _dn_kw("DESIGN", m ? 2.5 : 10), _dn_kw("TIMEINT", 0, 10), _dn_kw("NUMCYCLE", 5), "ECHOSUM", "NOAUTOES", _dn_kw("TREELIST", 0),
               _dn_kw("CUTLIST", 0), _dn_kw("THINBBA", 2032, m ? 12 : 50), "FMIN", _dn_kw("SIMFIRE", 2043, 12, 2, 60), "POTFIRE", "FUELOUT", "BURNREPT", "MORTREPT", "SNAGSUM", "CARBREPT",
               "END", "ESTAB", _dn_kw("PLANT", 2032, 3, 300), tally..., "END", "COVER", "END"]
    FVSjl.rd_extension_linked(FVSjl.variant_from_code(uppercase(v))) &&
        append!(k, ["RDIN", _dn_kw("RRTYPE", 3), _dn_kw("RRINIT", 0, 10, 10, 20, 0.1, 10, 3), _dn_kw("SAREA", 100), "END"])
    return join(append!(k, ["TREEDATA", "PROCESS", "STOP"]), '\n') * '\n'
end
"Two plots with five species, inventory trees of 5 to 21 inches (metric: in cm)."
function _dn_trees(v)
    x = FVSjl.ApiView(FVSjl.variant_from_code(uppercase(v))); n = FVSjl.nspecies(x.variant); io = IOBuffer(); id = 0
    for plot in 1:2, sp in (1, 3, 4, min(7, n), min(10, n)), d in (50, 110, 210)
        id += 1; d2 = d + 7plot + 4sp; m = v in ("bc", "on") ? 2.54 : 1.0; code = rpad(strip(FVSjl.fvsSpeciesCode(x, sp)[2]), 3)
        dbh = round(Int, d2 * m); ht = m == 1 ? 25 + d2 ÷ 4 : 8 + d2 ÷ 13
        println(io, lpad(plot, 4), lpad(id, 3), lpad(1, 6), '1', code, v == "bc" ? lpad(dbh, 5) * "    " * lpad(10ht, 5) * "          " : lpad(dbh, 4) * "   " * lpad(ht, 3) * "       ", 4)
    end
    return String(take!(io))
end
const _DN_SCRIPT = split("""cmd --keywordfile=k.key
stop 1 2020
settree dbh add 0.3 2 0
trees
stop 2 2020
settree ht add 2 3 0
stop 3 2020
trees
stop 4 2020
settree cratio add 5 2 1
stop 5 2020
trees
settree dg mult 1.1 2 0
stop 6 2020
trees
settree dbh add 0.4 3 1
addtrees 4
stop 1 2030
trees
evmon
settree dbh add 0.2 2 1
stop 5 2030
trees
stop 6 2030
settree tpa mult 0.9 2 0
evmon
finish
summary""", '\n')
function _dn_run(v, debug::Bool, script = _DN_SCRIPT, tally = String[]; key = _dn_key(v, debug, tally), trees = _dn_trees(v))
    mktempdir() do d
        cd(d) do
            write("k.key", key); write("k.tre", trees)
            out = api_trace(FVSjl.variant_from_code(uppercase(v)), String.(script)); db = SQLite.DB("out.db")
            for t in [String(r.name) for r in DBInterface.execute(db, "select name from sqlite_master where type = 'table' order by name")]
                t == "FVS_Cases" && continue
                for r in DBInterface.execute(db, "select * from \"$t\" order by rowid"); push!(out, t * " " * join((x for (k, x) in pairs(r) if k !== :CaseID), ' ')); end
            end
            close(db)
            isfile("k.sum") || error("no .sum; files: $(readdir())\n" * last(read("k.out", String), 3000))
            for f in ("k.sum", "k.trl"); append!(out, f .* " " .* filter(l -> !occursin(r"\d\d:\d\d:\d\d", l), readlines(f))); end
            return out, read("k.out", String)
        end
    end
end

@testset "DEBUG changes no result" begin
    only = split(get(ENV, "DEBUG_NEUTRAL", ""), ','; keepempty = false)
    for v in _DN_VARIANTS
        isempty(only) || v in only || continue
        @testset "$v" begin
            (a, _) = _dn_run(v, false); (b, text) = _dn_run(v, true)
            @test occursin("CALLING CUTS, CYCLE", text)                                  # the trace is on
            @test count(startswith("FVS_TreeList"), a) > 100 && any(startswith("FVS_BurnReport"), a) && any(startswith("FVS_Fuels"), a)
            @test length(a) == length(b)
            bad = [(x, y) for (x, y) in zip(a, b) if x != y]
            isempty(bad) || println("$v: $(length(bad)) lines, first ", first.(bad[1], 200))
            @test isempty(bad)
        end
    end
end

# SPMCDBH (dead, cut and residual trees) after a thinning that is rejected and one that cuts; the goldens of the same keywords are in test_api_stops.jl.
@testset "DEBUG: SPMCDBH after a thinning" begin
    fx = joinpath(@__DIR__, "..", "fixtures", "api_stops")
    for v in ("sn", "ie", "bc")
        k = read(joinpath(fx, uppercase(v) * "-spm.key"), String); @test occursin("NODEBUG\n", k)
        run(debug) = _dn_run(v, debug, ["cmd --keywordfile=k.key", "run", "finish"]; key = debug ? replace(k, "NODEBUG\n" => "DEBUG\n") : k, trees = read(joinpath(fx, uppercase(v) * "-spm.tre"), String))
        @testset "$v" begin
            (a, _) = run(false); (b, text) = run(true)
            @test count(startswith("FVS_Compute"), a) == 5 && occursin("CALLING CUTS, CYCLE", text)
            @test a == b
        end
    end
end

# The time since the disturbance is then negative. FVS stops in ESTIME (SQRT). FVSjl does not need the root here and goes on, with DEBUG too.
@testset "DEBUG: a TALLYONE date before the disturbance" begin
    for v in ("cs", "ci")
        run(debug) = _dn_run(v, debug, ["cmd --keywordfile=k.key", "finish"], [_dn_kw("TALLYONE", 2035, 2052)])[1]
        @testset "$v" begin; @test run(true) == run(false); end
    end
end

# The tree list of BC may have 4,000 records and that of ON 6,000, the others' 3,000: the arrays of the trace and WK6 of the interface too. 1,200 trees on
# 80 plots, tripled (without root disease, which triples 500 records at most), and one plantation.
@testset "DEBUG: more than 3,000 tree records" begin
    for v in ("bc", "on")
        lines = split(_dn_trees(v), '\n'; keepempty = false)
        trees = join(lpad(parse(Int, l[1:4]) + 2k, 4) * l[5:end] * "\n" for k in 0:39 for l in lines)
        function run(debug)
            key = replace(_dn_key(v, debug, [_dn_kw("PLANT", 2012, 3, 300)]), r"NUMCYCLE +\d+" => _dn_kw("NUMCYCLE", 2), r"RDIN\n(.*\n)*?END\n" => "")
            return _dn_run(v, debug, ["cmd --keywordfile=k.key", "stop 1 2020", "dims", "trees wk6", "finish"]; key, trees)[1]
        end
        @testset "$v" begin
            a = run(false)
            @test parse(Int, split(a[findfirst(startswith("dims"), a)])[2]) > 3001
            @test run(true) == a
        end
    end
end
