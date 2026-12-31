# test_rd_stand_entry_live.jl — WRD stand entry (RDSTR at cuts.f:1718) vs FVStt_up: .sum, every FVS_TreeList TPA/DBH/Ht and
# every numeric FVS_RD_Sum column, Float32-exact.
#
# A cut record enters the root-disease model through RDSTR (rd/rdstr.f): TP = 1 − PREM/PREPRB scales the record's
# PROBIU/FPROB/PROBI, the removed infected trees become stumps (RDSADD → RDSTP, DEN = PROBIT·(1−TP)), the cut roots join
# RROOTT/WK22, and INFLAG/AGECUR arm the post-entry carryover. RDJUMP (RDCNTL DO 75) then grows every live center by
# 2·RRJINC·TNJUMP once (Armillaria only, TNJUMP = (0,0,1,0)) and refreshes RRJINC; RDCNTL cancels the carryover when the
# centers are not shrinking. For annosus (SPINF > 0) RDSTR also books spore-infected stumps (RDSPUP), which RDSPOR (RDCNTL,
# after RDINSD) releases > 5 years later — inside stumps into the stump list, outside ones seeding spore centers (RDSPL2,
# RD random stream) and setting SPPROP, read by RDINF/RDINSD/RDMORT/RDSPRD. jl had no RDSTR at all (MEASURED FVStt_up
# 2012 RD_Sum Stumps_per_Acre 0.996 live vs 0.131 jl on tt_rdstr_arm). RDMN2 now runs ahead of the .sum driver's CUTS,
# as grincr.f:225 precedes :302 (the stumps land in this cycle's ISTEP slot; RDROOT reads this cycle's OLDTPA/ORMSQD).
#
#   tt_rdstr_arm      RRTYPE 3, THINDBH 2002 (inventory year) of all AS
#   tt_rdstr_arm12    the same entry in 2012 (a later cycle)
#   tt_rdstr_prsc     RRTYPE 3, THINPRSC 2002 at 0.8 on pre-marked records (the _thinprsc! RDSTR site, TP = 0.2)
#   tt_rdstr_annosus  RRTYPE 1, THINDBH 2002 of all ES (≥ 14" ES ⇒ S-type spore stumps, RDSPOR in 2012). The spore
#                     centers land in the INACTIVE S type (rdspor.f DO 900 runs IDI = 1,2; FVStt_up NCENTS(2) 20 → 44).
#   tt_rdstr_annosus_s  the same with RRTYPE 2: the spore centers are the simulated type's, so SPPROP(2) > 0 reaches
#                     RDINF/RDINSD/RDMORT/RDSPRD. RDSPOR's DO 950 runs the COMMON IRRSP = 1,2 into RDAREA, which
#                     zeroes PAREA(1) (NCENTS(1) centers of radius 0); jl kept the stale RDINIT PAREA(1) = 25, so
#                     RDGROW (rdgrow.f IF(PAREA(IDI).LE.0) skip) re-weighted the P-type PP/LP records' HTG/DG by
#                     X·OUTNUM/OUTNUM — 279 TreeList rows 1 ULP off (MEASURED rdgrow.f PAREA live 0.0 in 2012/2022).
# The cases with stump sprouts come from FVStt with docs/patches/esuckr_root_disease.patch (sprouts enter the root disease model).
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _RSE_FX = joinpath(@__DIR__, "..", "fixtures", "rd_stand_entry")

function _rse_rd_sum_check(fx::String, dir::String, k::String)
    lines = readlines(joinpath(fx, k * ".rd_sum.tsv")); cols = split(lines[1], '\t')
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

@testset "WRD stand entry (RDSTR/RDSADD/RDJUMP/RDSPUP/RDSPOR) == FVStt_up: $k" for k in
        ("tt_rdstr_arm", "tt_rdstr_arm12", "tt_rdstr_prsc", "tt_rdstr_annosus", "tt_rdstr_annosus_s")
    dir = live_sum_tl_check(_RSE_FX, k, FVSjl.Teton())
    _rse_rd_sum_check(_RSE_FX, dir, k)
end

# Shrinking centers after an entry (rd/rdshrk.f, RDCNTL DO 75 ahead of RDSPRD). Once the hosts on the patches TCLAS =
# Σ(PROBIU+PROBIT) fall below NCENTS, NCENTS − INT(TCLAS) centers (smallest first) decay their inoculum and shrink
# (RRATES < 0), and RDSPRD averages those rates when no center grows (rdsprd.f:37-45). jl assumed NSCEN ≡ 0 and skipped
# RDSHRK. MEASURED FVStt_up NSCEN(1) 13 → 16 → 7 on tt_rdshrk_thin_p (jl: 24124 TreeList rows off); clearcut RRRATE(1)
# −1.92 / −1.26 ft/yr. A clearcut also leaves ITRN = 0, where RDTREG still runs RDPUSH + RDCNTL (rdtreg.f:79 → 9999).
# jl returned at n == 0 (and ignored the LSPFLG half of the TPAREA gate, rdtreg.f:38-42). RDINSD's gate is ITRN/PAREA,
# not "any host of this type" (rdinsd.f:32): the stump classes draw the RD stream even under non-host regen.
#   tt_rdshrk_cc_p    RRTYPE 1, clearcut 2002 (THINDBH all species), 8 cycles: AUTOES regen, spore centers in 2022
#   tt_rdshrk_cc_s    RRTYPE 2, the same clearcut
#   tt_rdshrk_thin_p  RRTYPE 1, THINBBA 2002 to 20 ft²: NSCEN 13 → 16 → 7 (RDZERO drops collapsed centers)
#   tt_rdshrk_cc_plant  tt_rdshrk_cc_p + PLANT 2012 PP 2/ac: the planted hosts lift TCLAS, so ISHR < NSCEN un-shrinks the
#                     largest shrinkers (MEASURED NSCEN 67 → 27 → 28, NCENTS 67 → 40)
const _RSH_FX = joinpath(@__DIR__, "..", "fixtures", "rd_shrink")
@testset "WRD shrinking centers (RDSHRK) after an entry == FVStt_up: $k" for k in
        ("tt_rdshrk_cc_p", "tt_rdshrk_cc_s", "tt_rdshrk_thin_p", "tt_rdshrk_cc_plant")
    dir = live_sum_tl_check(_RSH_FX, k, FVSjl.Teton())
    _rse_rd_sum_check(_RSH_FX, dir, k)
end
