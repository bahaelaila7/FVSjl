# test_thinqfa_direction.jl — a THINQFA with an SDI target takes the same share of every tree of a diameter class, whatever the direction of an earlier thinning in the cycle.
# Stock FVS reads that direction (cuts.f:894, ICUT; docs/patches/cuts_thinqfa_icut_unset.patch). Goldens: the repaired reference, test/fixtures/thinqfa_sdi/make_goldens.py.
using Test, FVSjl
@testset "THINQFA with an SDI target after another thinning" begin
    fx = joinpath(@__DIR__, "..", "fixtures"); dir = joinpath(fx, "thinqfa_sdi"); gold = readlines(joinpath(dir, "rows.txt")); keys = sort(filter(endswith(".key"), readdir(dir))); @test length(keys) == 20
    for f in keys
        n = replace(f, ".key" => "")
        mktempdir() do td
            cp(joinpath(dir, f), joinpath(td, f))
            startswith(n, "ie") ? cp(joinpath(fx, "tiered", "ie", "stands.db"), joinpath(td, "stands.db")) : cp(joinpath(fx, "thin_species", "ne_qfa_sdi.tre"), joinpath(td, "$n.tre"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=$f"]; variant = FVSjl.variant_from_code(n[1:2])), stdout = devnull), td)
            @testset "$n" begin @test ["$n " * rstrip(l) for l in eachline(joinpath(td, "$n.sum")) if occursin(r"^\d{4} ", l)] == filter(startswith("$n "), gold) end
        end
    end
end
