# test_cr_simfire1.jl — CR cycle-1 SIMFIRE (the simfire1 sweep regime) vs the live oracle, .sum rows + fire tables.
#
# Fixtures test/fixtures/cr_simfire1/<case>.key + .live.sum + .live.fire.tsv (test/harness/fire/make_cr_simfire1.jl,
# FVScr_up). bh_*: Black Hills ponderosa crown group 25 (cr/fmcrow.f:106; fire/base/fmcroww.f:1105-1109, 1194-1201);
# bh_snagbd: the TT/UT/CR fuel-model snag BD on each pool's current height (vut/fmcfmd.f:588-600); latch/nonbh, latch_pp/pp:
# a stand of another forest after a Black Hills one and alone; FVS keeps group 25 for it, corrected by docs/patches/cr_fmcrow_black_hills_crowns.patch;
# bd_magnitude: BD on the top-killed FMSVOL (not the whole bole) decides the PPCT Y≤50 model 5-vs-6 test.
using Test
using FVSjl
include(joinpath(@__DIR__, "..", "harness", "fire", "cr_fire_dump.jl"))

const CRF1_ROOT = joinpath(@__DIR__, "..", "fixtures", "cr_simfire1")
_crf1_rows(txt) = filter(l -> occursin(r"^\d{4} ", l), split(txt, '\n'))

@testset "CR simfire1 (cycle-1 fire) == oracle .sum + fire tables" begin
    for f in sort(filter(x -> endswith(x, ".key"), readdir(CRF1_ROOT)))
        c = f[1:end-4]
        @testset "$c" begin
            work = mktempdir()
            cp(joinpath(CRF1_ROOT, "stands.db"), joinpath(work, "stands.db"))
            cp(joinpath(CRF1_ROOT, f), joinpath(work, f))
            out = cd(() -> FVSjl.run_keyfile(joinpath(work, f); variant = FVSjl.CentralRockies()), work)
            gold = _crf1_rows(read(joinpath(CRF1_ROOT, "$c.live.sum"), String))
            @test !isempty(gold)
            @test _crf1_rows(out) == gold
            gfire = filter(!isempty, split(read(joinpath(CRF1_ROOT, "$c.live.fire.tsv"), String), '\n'))
            jfire = cr_fire_dump(joinpath(work, "FVSOut.db"))
            @test length(jfire) == length(gfire)
            for (g, j) in zip(gfire, jfire)
                g == j || @info "fire-table row differs" c gold = g jl = j
                @test g == j
            end
            rm(work; recursive = true)
        end
    end
end

# The crowns of the Black Hills belong to the Black Hills stand alone: the stand after it has the result that it has when it is run alone.
@testset "CR: a stand after a Black Hills stand == the stand alone" begin
    gold(c) = _crf1_rows(read(joinpath(CRF1_ROOT, "$c.live.sum"), String))
    for (run, alone) in (("latch_pp", "pp"), ("latch", "nonbh"), ("latch_empty", "nonbh"))
        n = length(gold(alone))
        @test n > 0 && gold(run)[end-n+1:end] == gold(alone)
    end
end
