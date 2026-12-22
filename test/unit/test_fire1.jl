# test_fire1.jl — a SIMFIRE in the first cycle, end to end against the live oracle, one FIA stand per variant
# (test/fixtures/fire1/<v>/, generator test/harness/fire1/make_cases.jl; every .sum field and every DBS cell, no tolerance).
#
# The cycle-1 burn's FMMAIN is also the stand's first: its FMCBA (fmmain.f:80) makes the one-time dead-fuel load
# (fmcba.f, IYR = IY(1)) on the list FMMAIN sees — post-TRIPLE, REGENT's small-tree DBH — splitting STFUEL by that list's
# species BA, and FMTRET's SMALL/LARGE (fmtret.f:372-389) that FMCFMD's fuel-model weights read are taken after it.
# `fmburn!`'s FMCBA makes the load there (the report driver no longer pre-loads on the cycle-start list). MEASURED
# FVSie_up 4769882010690 SIMFIRE 2004 (test/fixtures/fmcmpr/ie/ie_fire1_only): CWD(1,1,2,2) 3F656669 live vs 3F656546
# from the cycle-start load ⇒ SMALL/LARGE 1 ULP ⇒ FMDYN FWT(2) ⇒ FMCFIR CRBURN 3E6714E3 vs 3E6714E1 ⇒ 167 cells; across
# 38 stands × 19 variants 21 stands in 14 variants missed by 1-101 cells, these 14 included — all 0 with the fix.
module Fire1Test
using Test, FVSjl
include(joinpath(@__DIR__, "..", "harness", "kwcov_ffe", "runner.jl"))

const _F1_ROOT = normpath(joinpath(@__DIR__, "..", "fixtures", "fire1"))

@testset "cycle-1 SIMFIRE vs live oracle ($v)" for v in sort(filter(d -> isdir(joinpath(_F1_ROOT, d)), readdir(_F1_ROOT)))
    for stem in kcase_stems(_F1_ROOT, v)
        ms, crashed, err = run_kcase(_F1_ROOT, v, stem)
        @test !crashed
        isempty(ms) || foreach(m -> println("  ", stem, " ", key_str(m), " gold=", m.gold, " jl=", m.got), first(ms, 8))
        @test isempty(ms)
    end
end
end # module
