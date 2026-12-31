# test_rd_snag_live.jl — the WRD RDEND kill in the FFE snag pools vs FVStt_up: .sum, FVS_TreeList TPA/DBH/Ht/MortPA,
# every FVS_RD_Sum column, every FVS_SnagSum column and the FVS_SnagDet rows in the oracle's row order (dbsfmdsnag.f DO JYR
# newest deaths first / DO IDC / DO JCL), Float32-exact. Goldens: test/fixtures/rd_snag/make_goldens.py.
#
# FVS books a cycle's ordinary-mortality snags at FMKILL(2) (gradd.f:135, fmkill.f:129-143: FMSSEE(WK2−FIRKIL) per record,
# then FMSADD(IY(ICYC+1)−1, 4)), AFTER RDTREG (gradd.f:131), whose RDEND (rd/rdend.f) raises WK2 by the root-disease kill.
# jl booked a non-tripling cycle's snags inside MORTS, before RDEND, so every RD-killed tree was missing from the snag
# pools (MEASURED tt_rdsnag_arm 2022, the 2021 deaths: 9.9497 snags/ac live vs 9.1908 jl, RD_Sum Mort_TPA 0.996). A fire
# cycle booked WK2−FIRKIL from the pre-RDEND WK2 as well, and RDEND read PROB−survivor instead of FMKILL(1)'s
# WK2 = MAX(MORTS, FIRKIL) (tt_rdsnag_fire 2032 MortPA 1-ULP off on 298 TreeList rows).
#
#   tt_rdsnag_arm       tt_rdstr_arm (RRTYPE 3, THINDBH 2002 AS) + FMIN SNAGSUM/SNAGOUT, 5 cycles: RD kill on the
#                       non-tripling cycles 2012-2042
#   tt_rdsnag_trip      tt_rdstr_annosus (RRTYPE 1) on its first 100 records: cycles 2002 AND 2012 triple, RD kill in 2012
#   tt_rdsnag_fire      tt_rdsnag_arm + SIMFIRE 2022 (a non-tripling fire cycle with RD kill)
#   tt_rdsnag_firetrip  tt_rdsnag_trip + SIMFIRE 2012 (a tripling fire cycle with RD kill)
#   tt_fire_nord        tt_rdsnag_fire without RDIN: the no-RD non-tripling fire cycle (MortPA = FMKILL(1)'s
#                       WK2 = MAX(MORTS, FIRKIL), fmkill.f:86; SnagDet in FVS row order)
# The cases with stump sprouts come from FVStt with docs/patches/esuckr_root_disease.patch (sprouts enter the root disease model).
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _RSN_FX = joinpath(@__DIR__, "..", "fixtures", "rd_snag")

# Each column compared as the oracle DB stores it: Float32 for REAL/INTEGER, the text itself for TEXT (SpeciesFIA "019").
_rsn_val(v) = v isa AbstractString ? String(v) : Float32(v)
function _rsn_table_check(fx::String, db, k::String, ext::String, table::String)
    lines = readlines(joinpath(fx, k * ext)); cols = split(lines[1], '\t')
    q = "SELECT " * join(cols, ",") * " FROM " * table * " ORDER BY rowid"
    got = [Tuple(_rsn_val(v) for v in values(NamedTuple(r))) for r in DBInterface.execute(db, q)]
    @test length(got) == length(lines) - 1
    isempty(got) && return
    want = [Tuple(g isa String ? String(x) : Float32(parse(Float64, x)) for (g, x) in zip(got[1], split(l, '\t')))
            for l in lines[2:end]]
    @test got == want
end

@testset "WRD RDEND kill → FFE snags (FMKILL(2) after RDTREG) == FVStt_up: $k" for k in
        ("tt_rdsnag_arm", "tt_rdsnag_trip", "tt_rdsnag_fire", "tt_rdsnag_firetrip", "tt_fire_nord")
    dir = live_sum_tl_check(_RSN_FX, k, FVSjl.Teton())
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        mp = Dict((Int(r.Year), Int(r.TreeIndex)) => Float32(r.MortPA) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,MortPA FROM FVS_TreeList"))
        bad = 0
        for ln in eachline(joinpath(_RSN_FX, k * "_tl_live.csv"))
            startswith(ln, "#") && continue
            f = split(ln, ',')
            get(mp, (parse(Int, f[1]), parse(Int, f[2])), nothing) === Float32(parse(Float64, f[6])) || (bad += 1)
        end
        @test bad == 0                                                       # MortPA = WK2 (dbstrls.f DP=WK2/GROSPC)
        isfile(joinpath(_RSN_FX, k * ".rd_sum.tsv")) && _rsn_table_check(_RSN_FX, db, k, ".rd_sum.tsv", "FVS_RD_Sum")
        _rsn_table_check(_RSN_FX, db, k, ".snag_sum.tsv", "FVS_SnagSum")
        _rsn_table_check(_RSN_FX, db, k, ".snag_det.tsv", "FVS_SnagDet")
    finally
        DBInterface.close!(db)
    end
end
