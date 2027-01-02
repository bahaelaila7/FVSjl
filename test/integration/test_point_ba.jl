# test_point_ba.jl — a sample point without trees has no basal area, also when it is one of the last points (docs/patches/ptbal_points_without_trees.patch). The last four points
# of S248112 are cut in 2000 and seedlings planted in 2001; their first growth depends on the basal area of the point. The rows are those of the corrected FVS (make_repaired.py point_ba).
using Test, FVSjl

@testset "a sample point without trees" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "point_ba")
    for f in sort!(filter(endswith(".key"), readdir(dir)))
        v = first(splitext(f))
        sum = mktempdir() do d
            cp(joinpath(dir, f), joinpath(d, "s.key")); cp(joinpath(dir, "stand.tre"), joinpath(d, "s.tre"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(uppercase(v))), stdout = devnull), d)
            filter(!startswith("-999"), readlines(joinpath(d, "s.sum")))
        end
        @testset "$v" begin; @test sum == readlines(joinpath(dir, v * ".live.rows")); end
    end
end
