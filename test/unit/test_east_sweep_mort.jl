# test_east_sweep_mort.jl — regression fixtures from the eastern FIA full-population re-sweep (2026-10).
# Each fixture = a real FIA stand (test/fixtures/east_sweep/<var>_<CN>.db, extracted from the FIA master) + the
# golden .sum captured from the LIVE stock oracle (FVS{sn,ne,cs,ls}_new, "NONE" regime, NUMCYCLE 5). Every
# .sum cycle row must match bit-for-bit (TPA..QMD + volumes + mortality + accretion columns).
#
# LS 18406903010661: morts.f IPASS QMD-convergence loop. Cycle 2 enters with the density rate OFF (RN=0, TN10=T);
# the first (background) pass still computes D10N, finds |D10-D10N|>0.1 and re-enters with D10=D10N, where the
# density rate turns ON; the loop then limit-cycles bg/density for all 10 passes and keeps the pass-10 state. jl
# used to `break` after any background pass (one pass), keeping the background kill (-13 TPA at 1998, −10% of
# every small tree's survival).
# SN 258567874010854: sn/crown.f LSTART dub reads RELDEN (CCF) from CRATET's DENSE that still holds the 10 cycle-0 DEAD
# records (live 94.8 vs live-FVS 554.2 ⇒ SCALE 0.84 vs 0.30); jl dubbed every seedling crown 7-10 points high.
# SN 1893364809290487: the same IPASS loop as the LS stand above (1011 TPA at 2030).
# SN 164089809010854: the LSTART DGDRIV's AVH = AVHT40 over CRATET's IND (sn/cratet.f:155-157 IND=IND1;RDPSRT(.FALSE.)), not a fresh
# sort. Three tied 8.0" LP (HT 56/60/62) at the 40-TPA boundary: live AVH 61.53 vs jl 59.57 ⇒ calibration COR/DG −0.25% every record.
# SN 1841480025290487: sn/htcalc.f:162 `IF(HTMAX-H.LE.1.) GO TO 900` returns HTG=0 to the REGENT small-tree calibration (regent.f:437
# floors it to 0.1); jl evaluated the Chapman-Richards increment for a tree within 1 ft of HTMAX ⇒ HCOR_init 0.15% high ⇒ small-tree HTG.
# SN 733700322290487: sn/forkod.f:470-505 FINAL EVALUATION normalizes the district — LOCATION 80705 (Chickasawhay; 5 is not
# an FVS district of forest 807) runs as 80707 ⇒ VOLEQDEF R8_CEQN GEOAREA '4' (841CLKE…); jl kept 80705 ⇒ GEOAREA '5'
# (851CLKE…) ⇒ every tree's volume off from cycle 0 (1597 SN FIA stands carry LOCATION 80705).
# LS 18655882010661: varmrt.f has NO PASS1 / TEMSUM<0 guard in the stock oracles — once exhausted records drive PASS1
# negative (cycle 3, IPASS 2: SHORT 4.94, PASS1 −0.207) FVS runs NPASS=IFIX(SHORT/PASS1)+1=−22 ⇒ TEMSUM<0 ⇒ ADJUST<0
# ⇒ an extra kill; jl stopped on PASS1≤0 (and floored instead of IFIX-truncating) ⇒ cycle mortality ~3% short.
# LS 193770838010661 / 167071378020004: REGENT(.FALSE.,1) small-tree HCOR calibration RELHTA uses the AVHT40 AVH over CRATET's
# IND (ls/cratet.f:535 → :577, no DENSE between), not the fresh-sort AVH — DBH tie at the 40-TPA boundary ⇒ HCOR_init off.
# LS 100191223010661 (2026-12, FIA FVS-prep 3.0.1 stand row, golden from FVSls_up): DG_MEASURE 4.9 ⇒ autcor.f:21
# NOLD = INT(OLDFNT) = 4 (truncation); jl rounded to 5 ⇒ first-cycle CORR off ⇒ diverged from 2015.
# CS 286469543489998 (2026-12, golden from FVScs_up built at FVS upstream-1220 9f4c056d): cycle 4 VARMRT TEMSUM −4.904
# (PASS1 < 0 ⇒ NPASS ≤ 0) ⇒ upstream divides, ADJUST −0.4232, NEW NPASS −42 ⇒ 2054 TPA 483. The July crash guard
# `IF(TEMSUM .LE. 0.)` skipped that path (TPA 490); the oracles now guard only TEMSUM == 0. Same path as LS 18655882010661.
using Test
using FVSjl

# The western FIA re-sweep (2026-12) adds test/fixtures/west_sweep/ — same format (<var>_<CN>.db + .live.sum, NUMCYCLE
# from the golden, NONE regime), so both directories run through this one loop; the variant is the file prefix.
# NC 1288175482290487 / 15371756010497 / 723045145290487 (goldens from FVSnc_up): nc/crown.f:202-203 floors the Weibull
# B at 3.0 and C at 2.0; jl had neither, so at RELSDI ≳ 1.1 the WF/DF C went negative ((−ln(1−X))^(1/C) ~1e6) and every
# cycling crown took the +1%/yr cap instead of live's −1%/yr (cycle 1 WF 35→36 vs 35→33) ⇒ CCF 455 vs 261 by 2047.
const ES_DIRS = [joinpath(@__DIR__, "..", "fixtures", d) for d in ("east_sweep", "west_sweep")]

_es_rows(text) = [split(strip(ln)) for ln in split(text, '\n')
                  if (f = split(strip(ln)); length(f) >= 20 && (y = tryparse(Int, f[1])) !== nothing && y >= 1000)]

@testset "FIA sweep regression fixtures vs live .sum" begin
    for ES_DIR in ES_DIRS, sumf in sort(filter(f -> endswith(f, ".live.sum"), readdir(ES_DIR)))
        base = replace(sumf, ".live.sum" => "")
        vcode, cn = split(base, '_'; limit = 2)
        live = _es_rows(read(joinpath(ES_DIR, sumf), String))
        ncyc = length(live) - 1
        dir = mktempdir()
        key = joinpath(dir, "s.key")
        write(key, """
STDIDENT
$cn
DATABASE
DSNin
$(abspath(joinpath(ES_DIR, base * ".db")))
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE         $(ncyc).0
ECHOSUM
PROCESS
STOP
""")
        jl = _es_rows(FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(uppercase(vcode))))
        @testset "$base" begin
            @test length(jl) == length(live)
            for (a, b) in zip(live, jl)
                @test a[1:21] == b[1:21]
            end
        end
    end
end
