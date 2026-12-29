# test_timeint5_live.jl — 5-year cycles in YR=10 variants vs LIVE oracles (gradd.f:79-90 DG rescale after GRINCR).
#
# The FVS tests/FVS<v> keys (pnt01, ect01, wct01, bmt01, cit01) re-run with `TIMEINT 5` before every PROCESS, so
# FINT=5 ≠ YR=10. Goldens: the live FVS<v>_g16 .sum data rows of the same keys (<stem>_t5_live.rows).
# RE-BLESSED 2026-12-20 from /workspace/.fvsup/oracles/FVS<v>_up (upstream FVS 5fa2d247 + NVEL 3d9780d; FVS<v>_ctl
# reproduces every previous rows file byte-for-byte; ttpp_t5 and the 3 BC files are unchanged under the new oracle).
#
# gradd.f:79-90 rescales DG from the YR-year basis to FINT years only AFTER GRINCR: DGDRIV bounds it, HTGF reads
# DBH+DG/BARK (the 10-year diameter), REGENT blends it, MORTS forms G=(DG/BARK)·(FINT/YR) and TRIPLE copies it, all on
# the 10-year basis. jl scaled DG to FINT inside the DG driver, so under 5-year cycles the height growth and the
# diameter-driven mortality ran on a half-size DG (PN pnt01: 53 of 56 rows off; now 0).

using Test, FVSjl
const _T5 = FVSjl
const _T5_FX = joinpath(@__DIR__, "..", "fixtures", "timeint5")

function _t5_rows(stem, variant)
    dir = mktempdir()
    for ext in ("key", "tre"); cp(joinpath(_T5_FX, "$stem.$ext"), joinpath(dir, "$stem.$ext")); end
    txt = cd(() -> _T5.run_keyfile("$stem.key"; variant = variant, output = :sum), dir)
    return [split(l) for l in split(txt, '\n') if occursin(r"^\d{4} ", l)]
end
_t5_live(stem) = [split(l) for l in readlines(joinpath(_T5_FX, "$(stem)_live.rows"))]
# Every row of every variant is equal, the bare ground stand with PLANT 1992 of bmt01 and cit01 included (measured again 2026-12-29). Until then the test left that
# stand out, and KT, CR, WS, CA, SO and EM only had to reach a number of equal rows.
const _T5_CASES = [("pnt01_t5", _T5.PacificNorthwest()), ("ect01_t5", _T5.EastCascades()), ("wct01_t5", _T5.WestCascades()), ("bmt01_t5", _T5.BlueMountains()),
                   ("cit01_t5", _T5.CentralIdaho()), ("ktt01_t5", _T5.Kootenai()), ("crt01_t5", _T5.CentralRockies()), ("wst01_t5", _T5.WestSierra()),
                   ("cat01_t5", _T5.CentralCalifornia()), ("sot01_t5", _T5.SouthCentralOregon()),
                   ("emt01_t5", _T5.EasternMontana()),       # /CONTRL/ YR is the models' base period (blkdat.f), not the TIMEINT length: em/regent.f:218
                   ("akt01_t5", _T5.SoutheastAlaska())]      # ak/dgf.f:521 DGPRED=YR·BASEDG·PFMOD, ak/regent.f:200 SCALE2=YR/FNT

@testset "TIMEINT 5, variants with YR=10: every .sum row == live (gradd.f:79-90)" begin
    for (stem, v) in _T5_CASES
        jl = _t5_rows(stem, v); lv = _t5_live(stem)
        @test length(jl) == length(lv)
        for i in eachindex(lv); @test (stem, i, jl[i]) == (stem, i, lv[i]); end
    end
end

# tt/htgf.f:309-315 + :728: the PP case (CASE 10, the CI equation) falls into the common label-201 tail like every other
# case, HTG·SCALE·XHMULT·EXP(HTCON) with SCALE=FINT/YR. jl returned the 10-year HTG for PP, so under 5-year cycles a PP
# stand doubled its height growth (S248112 PP, TIMEINT 5: 1995 TopHt 67 live; live FVStt_g16 rows).
@testset "TIMEINT 5, TT ponderosa HTG scaled by FINT/YR (tt/htgf.f:728)" begin
    jl = _t5_rows("ttpp_t5", _T5.Teton()); lv = _t5_live("ttpp_t5")
    @test length(jl) == length(lv)
    for i in eachindex(lv); @test (i, jl[i][7]) == (i, lv[i][7]); end     # TopHt
end

# tt/morts.f:228,701,812,836 (and ut/morts.f:214,571,682,706) G=(DG(I)/BARK)*(FINT/10.0): MORTS reads the 10-year DG
# (GRADD rescales after GRINCR), so the Zeide D10, the D10N re-pass and the BAMAX check scale it to the cycle. jl used the
# 10-year G under 5-year cycles ⇒ over-thinning (S248112 PP TIMEINT 5: 1995 TPA 516 jl / 521 live).
@testset "TIMEINT 5, TT MORTS G on FINT/10 (tt/morts.f:228) — every row == live" begin
    jl = _t5_rows("ttpp_t5", _T5.Teton()); lv = _t5_live("ttpp_t5")
    @test length(jl) == length(lv)
    for i in eachindex(lv); @test (i, jl[i]) == (i, lv[i]); end
end
