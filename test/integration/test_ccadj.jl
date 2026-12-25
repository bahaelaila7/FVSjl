# test_ccadj.jl — CCADJ keyword (act 444, canopy-cover overlap coefficient CCCOEF).
#
# CCADJ is an activity (initre.f opt 140 → OPNEW 444) that UPDATECCCOEF (sstage.f:904-939) applies at every SSTAGE call:
# CCCOEF feeds THINCC (cuts.f:846-884), COVOLP/SSTAGE cover and the event-monitor cover variable — never the core growth,
# mortality or density. Its effect on THINCC (plain and PARMS) is pinned against FVSsn_up in test_kwfin_parms.jl
# (sn_ccadj / sn_ccadjp / sn_ccadjq). Checks here:
#   1. RECOGNIZED — CCADJ is dispatched as an activity (not a no-op);
#   2. INERT without a cover consumer — injecting `CCADJ` leaves every projected `.sum` row unchanged.

using Test, FVSjl

const _CC_DIR = joinpath(@__DIR__, "..", "harness", "scenarios")
_cc_rows(txt) = [split(l) for l in split(txt, "\n")
                 if length(split(l)) >= 12 && (y = tryparse(Int, first(split(l)));
                                               y !== nothing && 1900 < y < 2100)]

@testset "CCADJ → activity 444, .sum-inert without a cover consumer (SN)" begin
    # 1. RECOGNIZED — CCADJ is a dispatched activity, not a no-op.
    s = FVSjl.StandState(FVSjl.Southern())
    @test !("CCADJ" in FVSjl.KNOWN_NOOP)
    @test !("CCADJ" in FVSjl.variant_noop_keywords(s.variant))

    key = joinpath(_CC_DIR, "fire_early.key")
    if !isfile(key)
        @test_skip "fire_early scenario not available"
    else
        base = _cc_rows(FVSjl.run_keyfile(key; faithful = true))

        # 2. INERT — inject a CCADJ line after NUMCYCLE; the .sum must be unchanged. The
        # variant key must share the .tre basename, so write it beside the scenario's .tre.
        cckey = joinpath(_CC_DIR, "_ccadj_on.key")
        cp(joinpath(_CC_DIR, "fire_early.tre"), joinpath(_CC_DIR, "_ccadj_on.tre"); force = true)
        open(cckey, "w") do io
            for l in eachline(key)
                println(io, l)
                startswith(strip(l), "NUMCYCLE") && println(io, "CCADJ             0.5")
            end
        end
        try
            on = _cc_rows(FVSjl.run_keyfile(cckey; faithful = true))
            @test length(on) == length(base)
            @test all(on[i] == base[i] for i in eachindex(base))   # byte-identical projection
        finally
            rm(cckey; force = true); rm(joinpath(_CC_DIR, "_ccadj_on.tre"); force = true)
        end
    end
end
