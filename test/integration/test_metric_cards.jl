# test_metric_cards.jl — the cards of BC and ON whose units FVS gets wrong and FVSjl corrects (docs/FVS_SOURCE_BUGS.md): the card, its values as PARMS( ) and a sibling card
# with the same effect give the same stand, and that of the repaired reference. Goldens: test/fixtures/metric_cards/make_goldens.py.
using Test, FVSjl, SQLite, DBInterface
@testset "metric cards of BC and ON" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "metric_cards"); cell(x) = x === missing || x === nothing ? "N" : x isa AbstractFloat ? Float64(x) : string(x)
    function tables(p)
        db = SQLite.DB(p); out = Vector{Any}[]
        for t in sort!([String(r[1]) for r in DBInterface.execute(db, "select name from sqlite_master where type='table'")])
            t in ("FVS_Cases", "FVS_Error", "FVS_InvReference", "sqlite_sequence") && continue
            cols = [String(r.name) for r in DBInterface.execute(db, "pragma table_info($t)") if String(r.name) != "CaseID"]
            append!(out, [Any[t; [cell(r[k]) for k in 1:length(cols)]] for r in DBInterface.execute(db, "select " * join(("\"$c\"" for c in cols), ',') * " from $t order by rowid")])
        end
        close(db); return out
    end
    same(x, y) = x isa Float64 ? (occursin("0x", y) && isapprox(x, parse(Float64, y); rtol = 4e-7, atol = 1e-12)) : x == y                    # 3 units in the last place of a REAL
    function check(name, out, gold)
        bad = [k for k in 1:min(length(out), length(gold)) if !(length(out[k]) == length(gold[k]) && all(same.(out[k], gold[k])))]
        isempty(bad) || println(name, ": ", length(bad), " of ", length(gold), " rows differ, first ", first(out[bad[1]]), " ", first([(j, x, y) for (j, (x, y)) in enumerate(zip(out[bad[1]], gold[bad[1]])) if !same(x, y)], 3))
        length(out) == length(gold) || println(name, ": ", length(out), " rows, not ", length(gold))
        @testset "$name" begin @test length(out) == length(gold) && isempty(bad) end
    end
    run(d, v, args) = cd(() -> redirect_stdio(() -> FVSjl.fvs_main(args; variant = FVSjl.variant_from_code(v)), stdout = devnull), d)
    only = Regex(get(ENV, "METRIC_CARDS_ONLY", ""))
    for v in ("bc", "on")
        cases = split(read(joinpath(dir, "cases_$v.txt"), String), r"^@@CASE "m; keepempty = false); @test length(cases) >= 40
        for c in cases
            name, rest = split(c, '\n'; limit = 2); occursin(only, "$v $name") || continue; key, rows = split(rest, "\n@@ROWS\n"); L = split(chomp(rows), '\n')
            mktempdir() do d
                write(joinpath(d, "s.key"), key * "\n"); cp(joinpath(dir, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db")); run(d, v, ["--keywordfile=s.key"])
                check("$v $name", tables(joinpath(d, "out.db")), [split(l, '|') for l in L if !startswith(l, "out|")])
                rpt = Set(rstrip.(eachline(joinpath(d, "s.out")))); miss = [l[5:end] for l in L if startswith(l, "out|") && !(l[5:end] in rpt)]      # the echo and the list of activities
                isempty(miss) || println("$v $name: not in the report: ", first(miss, 3)); @testset "$v $name, report" begin @test isempty(miss) end
            end
        end
        for g in ("ba", "trees", "sdi"); occursin(only, "$v restart $g") || continue                              # FVSjl goes on from a restart file of FVS that has a THINQFA ahead
            mktempdir() do d
                write(joinpath(d, "st.fvs"), read(`gzip -dc $(joinpath(dir, "stop_$(g)_$v.fvs.gz"))`)); cp(joinpath(dir, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
                run(d, v, ["--restart=st.fvs"]); gold = [split(l, '|') for l in eachline(joinpath(dir, "stop_$(g)_$v.txt"))]; out = tables(joinpath(d, "out.db"))
                check("$v restart before THINQFA, $g", out, gold[end-length(out)+1:end])
            end
        end
    end
end
