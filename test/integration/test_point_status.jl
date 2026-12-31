# test_point_status.jl — SETPTHIN and THINPT in the activity summary: their status, and their place among the activities of the year. A cancelled THINPT
# stands before the later activities, unless FVS had marked it as done because a point was still to come (cuts.f:1008, label 475; opfind.f:166, :182).
# A rejected SETPTHIN leaves its number in force for the THINPT of the cycle, which then finds no tree (cuts.f:490-528).
# Goldens: the reference with docs/patches/cuts_point_thinning_status.patch, which changes 2 of the 248 lines, test/fixtures/point_status/make_goldens.py.
using Test, FVSjl
@testset "status and place of point thinnings" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "point_status"); gold = readlines(joinpath(dir, "activities.txt"))
    for f in sort(filter(endswith(".key"), readdir(dir)))
        n = replace(f, ".key" => "")
        mktempdir() do td
            cp(joinpath(dir, f), joinpath(td, f)); cp(joinpath(dir, "..", "stand_second_read", "stands.db"), joinpath(td, "stands.db"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=$f"]; variant = FVSjl.variant_from_code(n[1:2])), stdout = devnull), td)
            t = read(joinpath(td, "$n.out"), String); t = t[first(findfirst("ACTIVITY SUMMARY", t)):end]
            @testset "$n" begin
                @test [["$n " * strip(l) for l in split(t, '\n') if startswith(l, " "^15 * "BASE")]; ["$n " * rstrip(l) for l in eachline(joinpath(td, "$n.sum")) if occursin(r"^\d{4} ", l)]] ==
                      filter(startswith("$n "), gold)
            end
        end
    end
end
