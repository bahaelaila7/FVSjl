# test_whole_runs.jl — whole runs vs FVS{v}_up, the main report line by line and every output table. Most cases show when FVS updates a value
# it keeps between routines: cycles of unequal length, fires, thinnings that remove nothing, records that reuse the slot of a deleted one, a
# single tree record, a stand after one with FIAVBC. The root disease runs cover RDTOUT's input summary.
# Cases and goldens: test/fixtures/whole_runs/make_goldens.py. WHOLE_RUNS=<regex> runs a part.

using Test, FVSjl, SQLite
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))

const _WR_DIR = joinpath(@__DIR__, "..", "fixtures", "whole_runs")
const _WR_GOLD = rg_gold(joinpath(_WR_DIR, "tables.sha256"))
const _WR_RE = Regex(get(ENV, "WHOLE_RUNS", "."))

@testset "whole runs vs FVS{v}_up" begin
    cases = sort([f[1:end-7] for f in readdir(_WR_DIR) if endswith(f, ".key.in")])
    @test length(cases) == 41
    for c in cases
        occursin(_WR_RE, c) || continue
        v = c[1:2]; run = mktempdir()
        cp(joinpath(_WR_DIR, "$c.key.in"), joinpath(run, "s.key"))
        write(joinpath(run, "s.db"), read(joinpath(_WR_DIR, "..", "tiered", v, "stands.db")))
        tre = joinpath(_WR_DIR, "$c.tre"); isfile(tre) && cp(tre, joinpath(run, "s.tre"))
        sql = joinpath(_WR_DIR, "$c.sql")
        if isfile(sql)
            db = SQLite.DB(joinpath(run, "s.db")); foreach(l -> SQLite.execute(db, l), eachline(sql)); SQLite.close(db)
        end
        out = cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), output = :mainout), run)
        @test (c, rg_first_diff(rg_mask(out), joinpath(_WR_DIR, "$c.txt.gz"))...) == (c, nothing, "")
        haskey(_WR_GOLD, c) || continue
        db = SQLite.DB(joinpath(run, "out.db"))
        for (t, h) in _WR_GOLD[c]
            @test (c, t, rg_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
end
