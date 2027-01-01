# test_rd_spore_rdrate_live.jl — the WRD SPORE / BORATE keywords and the RDRATE 100-center boundary, vs the PRIVATE
# rdrate.f-patched oracles FVStt_rdrate / FVSie_rdrate (.sum + every FVS_TreeList TPA/DBH/Ht + FVS_RD_Sum, Float32-exact).
#
#  * SPORE (rd/rdin.f option 31, activity 2431) sets SPINF/SPDBH/SPYTK/SPTRAN of a disease type — applied by RDCNTL every
#    cycle (rdcntl.f:101-115, OPDONE) and, on the run's first RDSPUP call, to SPINF/SPDBH (rdspup.f:93-101). BORATE (option
#    30, activity 2430) treats the stumps ≥ BODBH (rdspup.f:69-90,104: ADJBOR = BOTRT). jl ignored both (rdinit defaults
#    SPINF 0.1 / SPDBH 14): tt_spore's 2002 ES clearcut booked 24.5 outside spore stumps (DIAM 18.87) vs live 91.6 (DIAM
#    17.71) ⇒ 45 centers in 2022 vs live 100.
#  * rd/rdrate.f:121-125: with GCENTS > NSIM the post-increment `IF (... RRA(I) .EQ. 0.0)` reads RRA(GCENTS+1), i.e.
#    RRA(101) with 100 centers (RRA is dimensioned 100), and the accumulated NUM can overshoot GCENTS (writes up to RRA(133)
#    for NSIM 3). Stock FVStt_up/FVSie_up SIGFPE at rdrate.f:124 on the *_spore keys. The patched oracle stops at the last
#    center (docs/patches/livecrash_rd_rdrate_oob.patch); rd_rate! does the same.
#
#   tt_spore / ie_spore  RRTYPE 2, SPORE 2002 .3 10 2 .8 2, THINDBH 2002 of all ES ⇒ 100 centers in 2022 (crash on stock)
#   tt_borate            the same + BORATE 2002 .6 16 (fewer spore stumps; stock and patched agree byte for byte)
#   ie_area200, ie_area2000   RRINIT with more diseased acres than SAREA (rdarea_loops_end_at_grid.patch: FVS walks through cells far outside the 75 x 75
#                        map; with 2000 acres on 100 it does not end within 60 seconds)
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _RSR_FX = joinpath(@__DIR__, "..", "fixtures", "rd_spore_rdrate")

@testset "SPORE/BORATE + RDRATE boundary == FVS$(lowercase(v))_rdrate: $k" for (k, v) in
        (("tt_spore", "TT"), ("ie_spore", "IE"), ("tt_borate", "TT"), ("ie_area200", "IE"), ("ie_area2000", "IE"))
    dir = live_sum_tl_check(_RSR_FX, k, variant_from_code(v))
    lines = readlines(joinpath(_RSR_FX, k * ".rd_sum.tsv")); cols = split(lines[1], '\t')
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        got = [NamedTuple(r) for r in DBInterface.execute(db, "SELECT * FROM FVS_RD_Sum ORDER BY Year")]
        @test [Int(r.Year) for r in got] == [parse(Int, split(l, '\t')[1]) for l in lines[2:end]]
        bad = String[]
        for (r, ln) in zip(got, lines[2:end]), (c, x) in zip(cols[2:end], split(ln, '\t')[2:end])
            Float32(getproperty(r, Symbol(c))) === Float32(parse(Float64, x)) || push!(bad, "$(r.Year) $c")
        end
        @test isempty(bad)
    finally
        DBInterface.close!(db)
    end
end

# rd_rate! at the crash operands: GCENTS = 100 > NSIM. NSIM 3 ⇒ DIV 33.333334 and the Float32 REM gives NUM 33,33,33,34 —
# the 4th pass starts at I = 100, so the stock loop writes RRA(100..133) and reads RRA(101..134) (BoundsError in jl before
# the fix). Patched: RRA = 1 (×33), 2 (×33), 3 (×34). No zero rate and no shrinking/spore center: LZERO (set by the first
# pass's read of the unassigned RRA(2)) runs DO 450, which moves every previously-zero center to the top, IPNT = 100:-1:1,
# so RRATES(IPNT(I)) = RRA(I) reverses the order. NSIM 10 (the RDSPRD NMONT jl runs) ⇒ no overshoot, the RRA(101) read only.
@testset "rd_rate! 100-center boundary (rdrate.f:121-125)" begin
    z = zeros(Float32, 100); ic = zeros(Int32, 100)
    out, rr = FVSjl.rd_rate!(Float32[1, 2, 3], 100, 0, copy(z), z, ic)
    rra = Float32[fill(1f0, 33); fill(2f0, 33); fill(3f0, 34)]
    @test out == reverse(rra)
    @test rr === sum(rra) / (100f0 + 1f-9)
    out10, _ = FVSjl.rd_rate!(Float32.(1:10), 100, 0, copy(z), z, ic)
    @test out10 == reverse(Float32[v for v in 1:10 for _ in 1:10])
end
