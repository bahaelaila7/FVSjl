# The composite yield table (cmadds.f, cmprt.f, cmprt2.f) alone: the yield tables of the four stands of ECPP.KEY as the program of 2014 printed
# them go in, and its COMPOSITE YIELD STATISTICS must come out (sampling weights 11, 11, 11, 1). So this does not depend on tree growth;
# test_ppe_landscape_runs.jl runs the same key file through run_landscape.
#   trees, volumes: sum(v*w)/sum(w); accretion, mortality: sum(v*w*period)/sum(w*period); rounding IFIX(x+.5)
using Test
using FVSjl

include(joinpath(@__DIR__, "..", "fixtures", "ppe", "ppe_composite_oracle.jl"))

@testset "PPE composite yields (ppe_cmadds!, ppe_cmprt) from the stands' tables of 2014" begin
    k = joinpath(mktempdir(), "k.key"); write(k, "STOP\n"); V = EastCascades()
    P = FVSjl.ppe_open(k; variant = V); P.cmpid = "NONE"; c = FVSjl.PpeComposite()
    for (w, rows) in PPE_ORACLE_STANDS
        FVSjl.ppe_cmadds!(P, c, map(rows) do x
            FVSjl.SummaryRow(; year = x.year, tpa = x.tpa, cuft = x.cuft, mcuft = x.mcuft, bdft = x.bdft, period = x.prd, accretion = x.acc,
                             mortality = x.mort, age = 0, ba = 0, sdi = 0, ccf = 0, topht = 0, qmd = 0.0, scuft = 0, at_ba = 0, at_sdi = 0,
                             at_ccf = 0, at_topht = 0, at_qmd = 0.0, fortype = 0, sizecls = 0, stockcls = 0)
        end, V, Float32(w))
    end
    FVSjl.ppe_cmprt(P, c, true)
    got = [f for f in split.(split(String(take!(copy(FVSjl.ppo(P)))), '\n')) if !isempty(f) && occursin(r"^(19|20|21)\d\d$", f[1])]
    @test length(got) == length(PPE_ORACLE_COMPOSITE) == 16
    for (f, q) in zip(got, PPE_ORACLE_COMPOSITE)       # year age trees cuft mcuft bdft | 4 removals | BA CCF top height period accretion mortality weight
        @test parse.(Int, f[[1; 3:6; 14:17]]) == [q.year, q.trees, q.cuft, q.mcuft, q.bdft, q.prd, q.acc, q.mort, q.weight]
    end
end
