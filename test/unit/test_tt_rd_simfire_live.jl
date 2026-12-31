# test_tt_rd_simfire_live.jl — WRD on a SIMFIRE tripling cycle (TT, RRTYPE 3 + SIMFIRE 2002) vs FVStt_up.
#
# A fire cycle triples inside mortality_and_fire! (MORTS → TRIPLE → FMBURN → FMKILL(1)); FVS's RDTREG (gradd.f:131) runs
# after FMKILL(1) on the TRIPLED full-PROB records (RDTRIP in triple.f), RDEND reads WK2 = MAX(MORTS, FIRKIL), RDGROW
# follows, and RDPR reports the cycle. jl ran RDCNTL on the un-tripled list and then skipped RDEND, RDGROW and the
# report on that cycle, never RDTRIPping the driver: the 2012 FVS_RD_Sum row was missing and the report-time resize
# booked the tripled parts as RDESTB regen (2022 Stumps 11.94 vs live 8.40).
#
# Two more seams the fire cycle reaches: RDROOT's small-tree radius reads PLOT BA as DENSE left it at the cycle start
# (68.99), not jl's post-fire re-DENSE (49.85); and the sprout-overflow ESCPRS (a) classifies/merges the SIGNED ICR that
# FMKILL's crown hand-back set (ICR = -FMICR; 711 of 1500 records negative at escprs.f:38) and (b) merges WK1 = 0 for
# the cycle's sprouts (esuckr.f:318) instead of skipping their classes. With those, .sum and FVS_RD_Sum are bit-exact;
# the last residual was the aspen DGFASP RMSQD: FVS reads the DENSE RMSQD (dense.f:250) that predates the CUTS-entry
# TREDEL (cuts.f:255-275); jl re-summed the compacted list (1 ULP, 6 aspen records from 2022). .sum, FVS_TreeList and
# FVS_RD_Sum are now bit-exact through 2032.

# The cases with stump sprouts come from FVStt with docs/patches/esuckr_root_disease.patch (sprouts enter the root disease model).
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _TRS_FX = joinpath(@__DIR__, "..", "fixtures", "tt_rd_simfire")

@testset "WRD on a SIMFIRE tripling cycle == FVStt_up" begin
    dir = live_sum_tl_check(_TRS_FX, "tt_rd_simfire", FVSjl.Teton())   # .sum rows + every FVS_TreeList TPA/DBH/Ht
    lines = readlines(joinpath(_TRS_FX, "tt_rd_simfire.rd_sum.tsv")); cols = split(lines[1], '\t')
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        got = [NamedTuple(r) for r in DBInterface.execute(db, "SELECT * FROM FVS_RD_Sum ORDER BY Year")]
        @test [Int(r.Year) for r in got] == [parse(Int, split(l, '\t')[1]) for l in lines[2:end]]   # the 2012 row exists
        bad = String[]
        for (r, ln) in zip(got, lines[2:end]), (c, x) in zip(cols[2:end], split(ln, '\t')[2:end])
            Float32(getproperty(r, Symbol(c))) === Float32(parse(Float64, x)) || push!(bad, "$(r.Year) $c")
        end
        @test isempty(bad)
    finally
        DBInterface.close!(db)
    end
end
