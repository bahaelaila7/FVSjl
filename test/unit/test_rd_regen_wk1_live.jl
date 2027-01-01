# test_rd_regen_wk1_live.jl — WRD RDPR Live_Merch_CuFt with last cycle's regeneration (FVS_RD_Sum vs FVStt).
#
# The column is the merchantable volume of the living trees in the disease areas (rdpr.f:213 with docs/patches/rdpr_merch_volume.patch;
# unchanged FVS sums WK1, the diameter growth of the last period), also of the trees that were planted in the period before.
#
#   ttrb  synthetic TT stand (300 records), ESTAB/PLANT 2005 LP 300 TPA, RDIN RRTYPE 3 (Armillaria). Expectations: the
#         .sum data rows of FVStt and FVS_RD_Sum (all 18 data columns, Float32 values as the oracle DB stores them).
#         Spread_Ft_per_Year (RRRATE) is exact since RDSPRD's NEWDEN is summed in record order (rdsprd.f DO 30).

using Test, FVSjl, SQLite, DBInterface
const _RW_FX = joinpath(@__DIR__, "..", "fixtures", "rd_regen_wk1")

@testset "WRD Live_Merch_CuFt with last cycle's regeneration (FVS_RD_Sum vs FVStt)" begin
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
                else
                    @test Float32(g) === Float32(parse(Float64, v))
                end
            end
        end
    finally
        DBInterface.close!(db)
    end
end
