# Forest codes whose FORKOD / SITSET / volume path FVSjl once got wrong — every .sum year row bit-identical to the
# strict oracle (goldens: test/fixtures/forest_codes/make_goldens.py, oracle-only).
using Test, FVSjl, SQLite, DBInterface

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
        crwf = joinpath(_FC_DIR, case * ".crw.save")
        crw = String[]
        jl = mktempdir() do td
            cp(joinpath(_FC_DIR, case * ".key.in"), joinpath(td, "c.key"))
            cp(joinpath(_FC_DIR, case * ".tre"), joinpath(td, "c.tre"))
            r = cd(() -> _fc_rows(FVSjl.run_keyfile("c.key"; variant = _FC_VAR[split(case, '_')[1]])), td)
            if isfile(crwf)                       # FVS_TreeList (Year, TreeId, CrWidth), shortest round-trip text
                db = SQLite.DB(joinpath(td, "FVSOut.db"))
                for row in DBInterface.execute(db, "select Year, TreeId, CrWidth from FVS_TreeList order by Year, TreeId")
                    push!(crw, "$(row[1]) $(row[2]) $(repr(Float64(row[3])))")
                end
                SQLite.close(db)
            end
            r
        end
        @testset "$case" begin
            @test length(gold) > 0
            @test jl == gold
            isfile(crwf) && @test crw == readlines(crwf)
        end
    end
end
