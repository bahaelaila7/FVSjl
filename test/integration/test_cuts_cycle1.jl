# test_cuts_cycle1.jl — a cycle-1 thin's crown/mortality seeds and YARDLOSS as a dated CUTS activity, vs the live oracle.
#
# Fixtures test/fixtures/cuts_cycle1/<v>/<case>.key + <case>.live.sum (test/harness/cuts/make_cycle1_yardloss.jl,
# FVS<v>_up): every .sum data row must be identical. thin1_*: OLDBA/RELDM1 (grincr.f:291-294), OLDPCT and the cycle-1
# WK1 = CRATET's DO-220 DG are latched before CUTS (jl's driver runs CUTS ahead of grow_cycle!). yl_*: YARDLOSS (activity
# 203) is reset per CUTS and applies only to the cut methods after it in date-then-input order (cuts.f:367-370, 1457).
using Test
using FVSjl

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
                rm(work; recursive = true)
            end
        end
    end
end
