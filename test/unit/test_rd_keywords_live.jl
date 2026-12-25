# test_rd_keywords_live.jl — two-type annosus (RRTYPE 1 2) with the RDCNTL post-entry carryover, and the SPREAD / SPORE /
# BORATE keywords, vs FVStt_up: .sum, FVS_TreeList (every column for the two-type stands; TPA/DBH/Ht/MortPA otherwise) and
# every FVS_RD_Sum column, Float32-exact.
#
# RRTYPE 1 2 runs both annosus types (rdin.f:2990-3027 allows only that pair): RDCNTL's DO 525/75/300 loop IRRSP =
# MINRR..MAXRR, each type on its own hosts (IDITYP), TOTCEN shared across the types (rdcntl.f:83), and RDPR writes one
# FVS_RD_Sum row per type. MRAT = MAX(RRRATE(1), RRRATE(2)) < 0 after an entry keeps INFLAG = 1, which RDTREG's label 10000
# turns into 2 with CRNSTO = PROBD; in the AGECUR cycle (IY(ICYC+4)) with MRAT ≥ RRGEN(1,7) = 0 the centers are rebuilt from
# CRNSTO (RDCENT) and the lost area is moved out of PROBIU/FPROB/PROBDA (rdcntl.f:262-447). MEASURED instrumented rdcntl.f
# (tt_rd2t_cc): INFLAG 1 → 2 in 2002, AGECUR 2042, carryover at cycle 5 (MRAT 0.0), INFLAG 0 after. jl had one type only.
#
#   tt_rd2t_cc          RRTYPE 1 2, RRINIT per type (field 7), clearcut 2002 (tt_rdshrk_cc_p's stand)
#   tt_rd2t_thin        the same with THINBBA 2002 to 20 ft² (tt_rdshrk_thin_p's stand)
#   tt_rdspread_static  tt_rdstr_annosus + SPREAD 2012 0 2.5 3.0: IRSPTY 0 from the read (RRRATE = RRRSET = 1.0), then the
#                       2401 activity loads RRRSET(MINRR) 2.5 and RRRSET(MAXRR) 3.0 (MINRR = MAXRR ⇒ 3.0)
#   tt_rdspread_mean    tt_rdstr_annosus + SPREAD 2012 2 (blank) (blank) 5: IRSPTY 2 (no RDRATE, centers grow by the mean
#                       RRRATE), NMONT 5
#   tt_rdspore          tt_rdstr_annosus_s + SPORE 2002 .2 14 2 .8 2: SPINF/SPDBH read at the entry (RDSPUP), all four at
#                       RDCNTL (SPYTK in RDMORT/RDSPRD HABSP, SPTRAN in RDINF/RDINSD PNSP)
#   tt_rdborate         tt_rdstr_annosus_s + BORATE 2002 .5 8: ADJBOR = BOTRT for stumps ≥ BODBH in RDSPUP
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _RKW_FX = joinpath(@__DIR__, "..", "fixtures", "rd_kw")

_rkw_val(v) = v isa AbstractString ? String(v) : Float32(v)
function _rkw_table_check(db, path::String, table::String, order::String)
    lines = readlines(path); cols = split(lines[1], '\t')
    got = [Tuple(_rkw_val(v) for v in values(NamedTuple(r)))
           for r in DBInterface.execute(db, "SELECT " * join(cols, ",") * " FROM " * table * " ORDER BY " * order)]
    @test length(got) == length(lines) - 1
    isempty(got) && return
    want = [Tuple(g isa String ? String(x) : Float32(parse(Float64, x)) for (g, x) in zip(got[1], split(l, '\t')))
            for l in lines[2:end]]
    bad = [i for i in eachindex(want) if i > length(got) || got[i] != want[i]]
    @test isempty(bad)
end

@testset "WRD RRTYPE 1 2 / SPREAD / SPORE / BORATE == FVStt_up: $k" for k in
        ("tt_rd2t_cc", "tt_rd2t_thin", "tt_rdspread_static", "tt_rdspread_mean", "tt_rdspore", "tt_rdborate")
    dir = live_sum_tl_check(_RKW_FX, k, FVSjl.Teton())
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        _rkw_table_check(db, joinpath(_RKW_FX, k * ".rd_sum.tsv"), "FVS_RD_Sum", "Year, RD_Type")
        full = joinpath(_RKW_FX, k * ".tl_full.tsv")
        isfile(full) && _rkw_table_check(db, full, "FVS_TreeList", "Year, TreeIndex")
        mp = Dict((Int(r.Year), Int(r.TreeIndex)) => Float32(r.MortPA) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,MortPA FROM FVS_TreeList"))
        bad = 0
        for ln in eachline(joinpath(_RKW_FX, k * "_tl_live.csv"))
            startswith(ln, "#") && continue
            f = split(ln, ',')
            get(mp, (parse(Int, f[1]), parse(Int, f[2])), nothing) === Float32(parse(Float64, f[6])) || (bad += 1)
        end
        @test bad == 0
    finally
        DBInterface.close!(db)
    end
end
