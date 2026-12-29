# test_rd_sprout_no_rdestb.jl — ESUCKR sprouts are NOT entered into the root-disease area (no RDESTB).
#
# Only ESTAB's record blocks call RDESTB (estb estab.f:1247/1336/1426, strp estab.f:640: FPROB=PROB, PROBIU=PROB·PAREA,
# PROBI=0); ESUCKR (estb/strp esuckr.f:193-330) books stump/root sprouts without it, so a sprout carries no
# uninfected-in-patch / outside-patch density. jl had sized the RD driver over the sprouts WITH RDESTB at the cycle end.
# MEASURED FVStt_up rootdis TTSP (THINDBH 2002 every AS, RRTYPE 3): RD_Sum 2012 UnInf_TPA live 30.222, jl 325.24 before.
# With the stump inoculum of a stand entry (RDSTR/RDSADD/RDSPUP) every cell of FVS_RD_Sum, FVS_Summary and FVS_TreeList equals live (2026-12-29).
#
#   ttsp  synthetic TT stand; every AS record is cut in 2002 ⇒ every AS record alive after cycle 1 is a sprout.

using Test, FVSjl, SQLite, DBInterface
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

@testset "FVS_RD_Sum after a cut with sprouts and infected stumps == live (FVStt_up)" begin
    dir = mktempdir(); cp(joinpath(_RS_FX, "ttsp.tre"), joinpath(dir, "ttsp.tre"))
    key = replace(read(joinpath(_RS_FX, "ttsp.key"), String), "PROCESS" => "DATABASE\nDSNOUT\nout.db\nSUMMARY\nRDSUM\nEND\nPROCESS"; count = 1)
    write(joinpath(dir, "ttsp.key"), key)
    cd(() -> FVSjl.run_keyfile("ttsp.key"; variant = FVSjl.Teton()), dir)
    db = SQLite.DB(joinpath(dir, "out.db"))
    @test [Float32(r.UnInf_TPA) for r in DBInterface.execute(db, "SELECT UnInf_TPA FROM FVS_RD_Sum ORDER BY Year")] ==
          Float32[62.900421142578125, 30.22180938720703, 60.837032318115234, 83.19391632080078]
end
