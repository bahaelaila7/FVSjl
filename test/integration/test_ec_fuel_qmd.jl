# test_ec_fuel_qmd.jl — the fuel model of EC stands of spruce and larch depends on the quadratic mean diameter of the stand. Stock FVS takes the diameter of
# record 14 for it (fire/ec/fmcfmd.f:172, docs/patches/ec_fmcfmd_qmd.patch). Goldens: the repaired reference, test/fixtures/ec_qmd/make_goldens.py.
using Test, FVSjl, SQLite, DBInterface
@testset "EC fuel model by quadratic mean diameter" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "ec_qmd"); gold = split.(readlines(joinpath(dir, "rows.txt")), '|'); stands = unique(first.(gold)); @test length(stands) == 3
    for cn in stands
        mktempdir() do td
            cp(joinpath(dir, "stands.db"), joinpath(td, "stands.db")); write(joinpath(td, "s.key"), replace(read(joinpath(dir, "stand.key.in"), String), "@CN@" => cn))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code("ec")), stdout = devnull), td)
            db = SQLite.DB(joinpath(td, "out.db")); rows = [collect(Any, r)[2:end] for r in DBInterface.execute(db, "select * from FVS_PotFire")]; close(db)
            same(x, y) = x isa Real ? Float64(x) == parse(Float64, y) : string(x) == y
            want = filter(g -> g[1] == cn, gold)
            @testset "$cn" begin @test length(rows) == length(want) == 8 && all(all(same.(a, b)) for (a, b) in zip(rows, want)) end
        end
    end
end
