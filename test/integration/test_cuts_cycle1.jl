# test_cuts_cycle1.jl — a cycle-1 thin's crown/mortality seeds and YARDLOSS as a dated CUTS activity, vs the live oracle.
#
# Fixtures test/fixtures/cuts_cycle1/<v>/<case>.key + <case>.live.sum (test/harness/cuts/make_cycle1_yardloss.jl,
# FVS<v>_up): every .sum data row must be identical. thin1_*: OLDBA/RELDM1 (grincr.f:291-294), OLDPCT and the cycle-1
# WK1 = CRATET's DO-220 DG are latched before CUTS (jl's driver runs CUTS ahead of grow_cycle!). yl_*: YARDLOSS (activity
# 203) is reset per CUTS and applies only to the cut methods after it in date-then-input order (cuts.f:367-370, 1457);
# ev_*: the event monitor's R* removal variables use PREM2 = PREM − DSNG − SSNG per record (cuts.f:1681-1691, 1772-1786);
# lst_*: the cycle-1 cut/after-treatment/tree lists (the cut rows' DG = CRATET's DO-220 DG, dbsatrtls.f:209).
using Test
using FVSjl
include(joinpath(@__DIR__, "..", "harness", "cuts", "compute_rows.jl"))

const CUTS1_ROOT = joinpath(@__DIR__, "..", "fixtures", "cuts_cycle1")
const CUTS1_VARIANTS = Dict("kt" => FVSjl.Kootenai(), "ie" => FVSjl.InlandEmpire())
_cuts1_rows(txt) = filter(l -> occursin(r"^\d{4} ", l), split(txt, '\n'))

@testset "cycle-1 thin seeds + dated YARDLOSS == oracle .sum" begin
    for v in sort(collect(keys(CUTS1_VARIANTS)))
        dir = joinpath(CUTS1_ROOT, v)
        isdir(dir) || continue
        for f in sort(filter(x -> endswith(x, ".key"), readdir(dir)))
            c = f[1:end-4]
            @testset "$v/$c" begin
                work = mktempdir()
                cp(joinpath(dir, "stands.db"), joinpath(work, "stands.db"))
                cp(joinpath(dir, f), joinpath(work, f))
                out = cd(() -> FVSjl.run_keyfile(joinpath(work, f); variant = CUTS1_VARIANTS[v]), work)
                gold = _cuts1_rows(read(joinpath(dir, "$c.live.sum"), String))
                got = _cuts1_rows(out)
                @test !isempty(gold)
                @test got == gold
                for g in sort(filter(x -> startswith(x, "$c.live.FVS_") && endswith(x, ".tsv"), readdir(dir)))
                    tb = g[length("$c.live.")+1:end-4]     # ev_*: FVS_Compute; lst_*: FVS_CutList/ATRTList/TreeList
                    @test db_rows(joinpath(work, "FVSOut.db"), tb) == filter(!isempty, split(read(joinpath(dir, g), String), '\n'))
                end
                rm(work; recursive = true)
            end
        end
    end
end
