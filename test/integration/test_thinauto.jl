# test_thinauto.jl — THINAUTO vs the live oracle (fixtures: test/harness/cuts/make_thinauto.jl, FVS<v>_up).
#
# REMOVE = ONTCUR(7) − AUTMIN%·FULSTK (cuts.f:460, 578-590) with the build's AUTSTK (ie/cr/cs/ls/canada-on/ne cutstk.f; NE vs the
# private FVSne_autstk — ne/cutstk.f reads SPTPA/SPATOT uninitialised, FVS_SOURCE_BUGS.md); the
# auto thin runs after the whole activity list, so a YARDLOSS dated anywhere in its cycle is in force (cuts.f:1950-1956).
# Every .sum data row and every dumped FVSOut.db table row (FVS_Compute RTPA/RTCUFT/ATPA, FVS_Fuels) must be identical.
using Test
using FVSjl
include(joinpath(@__DIR__, "..", "harness", "cuts", "compute_rows.jl"))

const TA_ROOT = joinpath(@__DIR__, "..", "fixtures", "thinauto")
const TA_VARIANTS = Dict("kt" => FVSjl.Kootenai(), "cr" => FVSjl.CentralRockies(), "cs" => FVSjl.CentralStates(),
                         "ne" => FVSjl.Northeast(), "ls" => FVSjl.LakeStates(),
                         "sn" => FVSjl.Southern(), "ie" => FVSjl.InlandEmpire(), "on" => FVSjl.Ontario())
_ta_rows(txt) = filter(l -> occursin(r"^\d{4} ", l), split(txt, '\n'))

@testset "THINAUTO (AUTSTK, ONTCUR, YARDLOSS order) == oracle" begin
    for v in sort(collect(keys(TA_VARIANTS)))
        dir = joinpath(TA_ROOT, v)
        isdir(dir) || continue
        for f in sort(filter(x -> endswith(x, ".key"), readdir(dir)))
            c = f[1:end-4]
            @testset "$v/$c" begin
                work = mktempdir()
                cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
                cp(joinpath(dir, f), joinpath(work, f))
                got = cd(work) do
                    FVSjl.run_keyfile(f; variant = TA_VARIANTS[v])
                end
                gold = read(joinpath(dir, "$c.live.sum"), String)
                @test _ta_rows(got) == _ta_rows(gold)
                for g in sort(filter(x -> startswith(x, "$c.live.FVS_") && endswith(x, ".tsv"), readdir(dir)))
                    tb = g[length("$c.live.")+1:end-4]
                    @test db_rows(joinpath(work, "FVSOut.db"), tb) == filter(!isempty, split(read(joinpath(dir, g), String), '\n'))
                end
            end
        end
    end
end
