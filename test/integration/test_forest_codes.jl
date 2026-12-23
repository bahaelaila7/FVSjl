# Forest codes whose FORKOD / SITSET / volume path FVSjl once got wrong — every .sum year row bit-identical to the
# strict oracle (goldens: test/fixtures/forest_codes/make_goldens.py, oracle-only).
using Test, FVSjl

const _FC_DIR = joinpath(@__DIR__, "..", "fixtures", "forest_codes")
const _FC_VAR = Dict("sn" => FVSjl.Southern(), "kt" => FVSjl.Kootenai(), "op" => FVSjl.Olympic(), "so" => FVSjl.SouthCentralOregon(),
                     "cr" => FVSjl.CentralRockies(), "cs" => FVSjl.CentralStates(), "ls" => FVSjl.LakeStates(), "ne" => FVSjl.Northeast(),
                     "ak" => FVSjl.SoutheastAlaska(), "on" => FVSjl.Ontario())
_fc_rows(t) = [l for l in split(t, '\n') if occursin(r"^\s*(19|20)\d\d ", l)]

@testset "forest codes vs live FVS" begin
    cases = sort([f[1:end-7] for f in readdir(_FC_DIR) if endswith(f, ".key.in")])
    @test length(cases) >= 15
    for case in cases
        gold = _fc_rows(read(joinpath(_FC_DIR, case * ".sum.save"), String))
        jl = mktempdir() do td
            cp(joinpath(_FC_DIR, case * ".key.in"), joinpath(td, "c.key"))
            cp(joinpath(_FC_DIR, case * ".tre"), joinpath(td, "c.tre"))
            cd(() -> _fc_rows(FVSjl.run_keyfile("c.key"; variant = _FC_VAR[split(case, '_')[1]])), td)
        end
        @testset "$case" begin
            @test length(gold) > 0
            @test jl == gold
        end
    end
end
