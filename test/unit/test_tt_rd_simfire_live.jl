# test_tt_rd_simfire_live.jl — WRD on a SIMFIRE tripling cycle (TT, RRTYPE 3 + SIMFIRE 2002) vs FVStt_up.
#
# A fire cycle triples inside mortality_and_fire! (MORTS → TRIPLE → FMBURN → FMKILL(1)); FVS's RDTREG (gradd.f:131) runs
# after FMKILL(1) on the TRIPLED full-PROB records (RDTRIP in triple.f), RDEND reads WK2 = MAX(MORTS, FIRKIL), RDGROW
# follows, and RDPR reports the cycle. jl ran RDCNTL on the un-tripled list and then skipped RDEND, RDGROW and the
# report on that cycle, never RDTRIPping the driver: the 2012 FVS_RD_Sum row was missing and the report-time resize
# booked the tripled parts as RDESTB regen (2022 Stumps 11.94 vs live 8.40).
#
# Now exact: the 2002/2012 rows' RD_Area, Spread_Ft_per_Year, Stumps_per_Acre, Stumps_BA, New_Inf_Prp_Exp.
# OPEN (@test_broken): the cycle-1 RDCNTL inside-patch infection still differs — instrumented rdcntl.f before RDMORT,
# record 135: PROBIT live 1.8696 (0x3FEF517B) / PROBIU 0.9047, jl 0.9650 / 1.6582 (RRKILL then takes all of jl's PROBIT)
# ⇒ 2012 Mort_TPA 22.644 vs 22.547 and .sum 2012 TCuFt 1177 vs 1178.

using Test, FVSjl, SQLite, DBInterface
const _TRS_FX = joinpath(@__DIR__, "..", "fixtures", "tt_rd_simfire")

@testset "WRD on a SIMFIRE tripling cycle (FVStt_up)" begin
    k = "tt_rd_simfire"; dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_TRS_FX, k * ext), joinpath(dir, k * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = FVSjl.Teton(), output = :sum), dir)
    @test_broken String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_TRS_FX, k * ".live.sum")))
    lines = readlines(joinpath(_TRS_FX, k * ".rd_sum.tsv")); cols = split(lines[1], '\t')
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        got = [NamedTuple(r) for r in DBInterface.execute(db, "SELECT * FROM FVS_RD_Sum ORDER BY Year")]
        @test [Int(r.Year) for r in got] == [parse(Int, split(l, '\t')[1]) for l in lines[2:end]]   # the 2012 row exists
        for (r, ln) in zip(got, lines[2:end])
            v = split(ln, '\t'); yr = parse(Int, v[1])
            for (c, x) in zip(cols[2:end], v[2:end])
                ok = Float32(getproperty(r, Symbol(c))) === Float32(parse(Float64, x))
                if yr <= 2012 && c in ("RD_Area", "Spread_Ft_per_Year", "Stumps_per_Acre", "Stumps_BA", "New_Inf_Prp_Exp")
                    @test ok
                elseif yr == 2012
                    @test_broken ok                         # OPEN: cycle-1 RDINSD infection (header)
                end
            end
        end
    finally
        DBInterface.close!(db)
    end
end
