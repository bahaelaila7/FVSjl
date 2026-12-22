# test_rd_sprout_no_rdestb.jl — ESUCKR sprouts are NOT entered into the root-disease area (no RDESTB).
#
# Only ESTAB's record blocks call RDESTB (estb estab.f:1247/1336/1426, strp estab.f:640: FPROB=PROB, PROBIU=PROB·PAREA,
# PROBI=0); ESUCKR (estb/strp esuckr.f:193-330) books stump/root sprouts without it, so a sprout carries no
# uninfected-in-patch / outside-patch density. jl had sized the RD driver over the sprouts WITH RDESTB at the cycle end.
# MEASURED FVStt_up rootdis TTSP (THINDBH 2002 every AS, RRTYPE 3): RD_Sum 2012 UnInf_TPA live 30.222, jl 325.24 before,
# 30.842 after (the rest is the unported WRD stand-entry RDSTR/RDSADD/RDSPUP stump inoculum, see the follow-ups notes).
#
#   ttsp  synthetic TT stand; every AS record is cut in 2002 ⇒ every AS record alive after cycle 1 is a sprout.

using Test, FVSjl
const _RS_FX = joinpath(@__DIR__, "..", "fixtures", "rd_sprout")

@testset "ESUCKR sprouts get no RDESTB entry (esuckr.f vs estab.f RDESTB)" begin
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_RS_FX, "ttsp" * ext), joinpath(dir, "ttsp" * ext)); end
    checked = Ref(0); ok = Ref(true)
    cd(dir) do
        for s in FVSjl.each_stand("ttsp.key"; variant = FVSjl.Teton())
            FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
            as = Int(first(FVSjl.resolve_species("AS", s.variant, s.species, s.coef)))
            hook = (st, yr, pl, cy) -> begin
                cy == 1 || return
                d = st.root_disease.driver; t = st.trees
                @test d.n == t.n
                for i in 1:t.n
                    Int(t.species[i]) == as || continue
                    checked[] += 1
                    (d.probiu[i] == 0f0 && d.fprob[i] == 0f0) || (ok[] = false)
                end
            end
            FVSjl.write_sum_file(IOBuffer(), s; cycle_hook = hook)
        end
    end
    @test checked[] > 0                                   # the 2002 cut sprouted
    @test ok[]                                            # …and no sprout received RDESTB's PROBIU/FPROB
end
