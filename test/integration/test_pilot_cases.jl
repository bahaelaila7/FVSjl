# test_pilot_cases.jl — the stands on which the pilot of the final sweep found a fault, each a random mix of keywords, vs FVS. README.md in
# test/fixtures/pilot names the fault of each. Compared: the main report and every output table.
# Goldens: test/fixtures/pilot/make_goldens.py. PILOT_CASES="^(ie|kt)_" runs a part.

using Test, FVSjl, SQLite

const _PIL_DIR = joinpath(@__DIR__, "..", "fixtures", "pilot")
include(joinpath(@__DIR__, "..", "helpers", "run_goldens.jl"))
const _PIL_GOLD = rg_gold(joinpath(_PIL_DIR, "tables.sha256"))
const _PIL_RE = Regex(get(ENV, "PILOT_CASES", "."))

@testset "stands of the sweep pilot vs FVS{v}" begin
    cases = sort([f[1:end-7] for f in readdir(_PIL_DIR) if endswith(f, ".key.in")])
    @test sort(collect(keys(_PIL_GOLD))) == cases
    for c in cases
        occursin(_PIL_RE, c) || continue
        v = String(split(c, '_')[1])
        mktempdir() do run
            write(joinpath(run, "s.key"), read(joinpath(_PIL_DIR, "$c.key.in")))
            write(joinpath(run, "stands.db"), read(`gzip -dc $(joinpath(_PIL_DIR, "stands.db.gz"))`))
            cd(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(uppercase(v))), run)
            @test (c, rg_first_diff(rg_mask(read(joinpath(run, "s.out"), String)), joinpath(_PIL_DIR, "$c.txt.gz"))...) == (c, nothing, "")
            db = SQLite.DB(joinpath(run, "out.db"))
            for (t, h) in _PIL_GOLD[c]
                @test (c, t, rg_table_hash(db, t)) == (c, t, h)
            end
            SQLite.close(db)
        end
    end
end
