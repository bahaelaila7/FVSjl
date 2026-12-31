# test_stand_second_read.jl — stand data read twice, the second time without the habitat (dbsstandin.f:577, initre.f:384-388): the habitat stays.
# Goldens: live FVS, test/fixtures/stand_second_read/make_goldens.py.
using Test, FVSjl
@testset "a second read of the stand data keeps the habitat" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "stand_second_read"); gold = readlines(joinpath(dir, "sums.txt"))
    for v in ("ie", "bm", "pn", "wc")
        mktempdir() do td
            foreach(f -> cp(joinpath(dir, f), joinpath(td, f)), ("stands.db", "$v.key"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=$v.key"]; variant = FVSjl.variant_from_code(v)), stdout = devnull), td)
            sdi = rstrip(first(filter(startswith("SDI MAX"), readlines(joinpath(td, "$v.out")))))
            sum = [rstrip(l) for l in eachline(joinpath(td, "$v.sum")) if occursin(r"^\d{4} ", l)]
            @testset "$v" begin @test ["$v $l" for l in [sdi; sum]] == filter(startswith("$v "), gold); end
        end
    end
end
