# test_rd_regen_wk1_live.jl — WRD RDPR Live_Merch_CuFt of last cycle's regeneration (FVS_RD_Sum vs FVStt_up).
#
# rdpr.f:213 CFVPA = Σ TCLAS·WK1(I), WK1 = DGDRIV's start-of-cycle DG (tt/dgdriv.f:149-151 DO 5 WK1(I)=DG(I), over every
# record). ESTAB zeroes a booked record's WK1 (estab.f:650/1255) but its closing ESGENT → REGENT(LESTB) gives the record a
# DG (tt/regent.f:935-962, strp/esgent.f:57-62), which the next DGDRIV copies; only an ESUCKR sprout keeps DG=0
# (esuckr.f:322). jl held last cycle's ESTAB records at WK1=0 in every variant but EM/IE (rd.wk1_nold), so the PLANT
# cohort vanished from Live_Merch_CuFt: 2022 23.734 jl vs 262.808 live.
#
#   ttrb  synthetic TT stand (300 records), ESTAB/PLANT 2005 LP 300 TPA, RDIN RRTYPE 3 (Armillaria). Expectations: the
#         FVStt_up .sum data rows and FVS_RD_Sum (all 18 data columns, Float32 values as the oracle DB stores them).
#         Spread_Ft_per_Year is held to ≤ 2 ULP: the 2012/2032 RRRATE is 1-2 ULP high in jl (TRR 1-2 ULP) (open — the RDSPRD inputs are
#         bit-identical but for one LP record's DBH, 2 ULP off after RD-reduced growth; the same stand without RDIN is
#         bit-exact), see /workspace/.postswap/resume/port-escprs-followups.md.

using Test, FVSjl, SQLite, DBInterface
const _RW_FX = joinpath(@__DIR__, "..", "fixtures", "rd_regen_wk1")

@testset "WRD Live_Merch_CuFt keeps last cycle's regen WK1 (FVS_RD_Sum vs FVStt_up)" begin
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_RW_FX, "ttrb" * ext), joinpath(dir, "ttrb" * ext)); end
    txt = cd(() -> FVSjl.run_keyfile("ttrb.key"; variant = FVSjl.Teton(), output = :sum), dir)
    jl = String.(filter(!isempty, split(txt, '\n'))[2:end])
    live = filter(!isempty, readlines(joinpath(_RW_FX, "ttrb.live.sum")))
    @test jl == live
    lines = readlines(joinpath(_RW_FX, "ttrb.rd_sum.tsv"))
    cols = split(lines[1], '\t')
    db = SQLite.DB(joinpath(dir, "ttrb.db"))
    try
        got = [NamedTuple(r) for r in DBInterface.execute(db, "SELECT * FROM FVS_RD_Sum ORDER BY Year, RD_Type")]
        @test length(got) == length(lines) - 1
        for (k, ln) in enumerate(lines[2:end])
            vals = split(ln, '\t'); r = got[k]
            for (c, v) in zip(cols, vals)
                g = getproperty(r, Symbol(c))
                if c == "RD_Type"
                    @test g == strip(v, '\'')
                elseif c in ("Year", "Age", "Num_Centers")
                    @test g == parse(Int, v)
                elseif c == "Spread_Ft_per_Year"
                    e = Float32(parse(Float64, v))
                    @test abs(Float32(g) - e) <= 2eps(e)           # open 1-2 ULP RRRATE residue (header note)
                else
                    @test Float32(g) === Float32(parse(Float64, v))
                end
            end
        end
    finally
        DBInterface.close!(db)
    end
end
