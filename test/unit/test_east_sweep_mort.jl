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
# --- 2026-12-20 pb-dig (print_boundary residuals of the eastern sweep; goldens from FVS{sn,cs,ls}_up) ---
# SN 220182607010854 / CS 95835924010661 / LS 224810617010661: R9LOGDIB (r9logs.f:334) is HT=HT+TRIM+LOGLEN(I) —
# LEFT-assoc (HT+TRIM)+LOGLEN; jl's `ht += trim + len` rounded TRIM+LEN (0.3f0+8) first ⇒ log-top heights 1 ULP off ⇒
# a log's DIB+0.499 straddled its INT() (11.501003 vs 11.500999 ⇒ 12" vs 11") ⇒ BdFt −1..−31 (R8 Intl, R9 Intl/Scribner).
# SN 158072208010854: ccfcal.f:59 CCFT = 0.001803*TEMCW**2. (square first); jl (0.001803*cw)*cw ⇒ per-tree 1 ULP ⇒
# stand CCF 129.49998 vs live 129.5 (0x43018000) ⇒ .sum CCF 129 vs 130.
# CS 1910897518290487: the CS REGCAL small-tree HCOR BAL reads PCT of the cratet.f:170 backdated DENSE (dense.f:86
# zeroes IMC=9 / FIA HISTORY-8 dead; IND=IND1;RDPSRT(.FALSE.) ties; pctile.f PCT=cum/(TOT/100)); jl ran a separate
# re-percentile (own sort order, hist-8 dead kept at full dbh) — this stand has no hist-8 dead, yet its sp-29 PCTs
# differed (1.5" ties 15.86/18.28 swapped, 2.1" 24.66 vs 20.71) ⇒ HCOR off ⇒ small-tree HTG ⇒ 2074 TPA/BdFt diverged.
# (CS 1822394254290487, the directly instrumented case: OH PCT live 15.2 vs jl 18.41 from a hist-8 2.2" dead ×75 TPA.)
# SN 502211475126144: regent.f SNX=SNX/SNP; SNY=SNY/SNP; CORNEW=SNY/SNX (jl SNY/SNX directly ⇒ HCOR 1 ULP ⇒ TCuFt ±1).
# CS 146320246010661: regent.f:147 CON=RHCON*EXP(HCOR) is glibc expf; Julia exp(0x3D3E0D0C)=3F86143B vs expf 3F86143C.
using Test
using FVSjl

# The western FIA re-sweep (2026-12) adds test/fixtures/west_sweep/ — same format (<var>_<CN>.db + .live.sum, NUMCYCLE
# from the golden, NONE regime), so both directories run through this one loop; the variant is the file prefix.
# NC 13144576010497 / 301987782489998 (goldens from FVSnc_up @ upstream-1220 9f4c056d): nc/dgf.f:358-362 redwood
# PRD = ZRD/XMAXPT — jl used a 0 placeholder (RW DG high from cycle 1 on every NC redwood stand), and the calibration
# DGF must sum the CURRENT dbh in SDICAL/SDICLS (nc/dgf.f:274-294), not the backdated stand (scale factor 1.418 vs 1.474).
# NC 1288175482290487 / 15371756010497 / 723045145290487 (goldens from FVSnc_up): nc/crown.f:202-203 floors the Weibull
# B at 3.0 and C at 2.0; jl had neither, so at RELSDI ≳ 1.1 the WF/DF C went negative ((−ln(1−X))^(1/C) ~1e6) and every
# cycling crown took the +1%/yr cap instead of live's −1%/yr (cycle 1 WF 35→36 vs 35→33) ⇒ CCF 455 vs 261 by 2047.
# NC 449515583489998 (goldens from FVSnc_up): nc/crown.f:236/417 BAPLT = PTBAA(ITRE(I)) — at LSTART the CRATET
# dead-inclusive current-DBH PTBAL (vbase/ptbal.f:144-153 via base/dense.f:280), not the backdated DENSE pass jl used
# (RW sprout QMDPLT 1.0 vs live 1.917 ⇒ ICR 38 vs 37 ⇒ 2026 RW DBH/Ht drift, 2041 MCuFt 528 vs 497).
# CA 850418536290487 / 1123879722290487, WC 645013738126144 / 1288168745290487 (crown-resid; NC/PN FIA redwood stands run
# under FVSca_up / FVSwc_up — the FIA DB has no native CA/WC redwood stand; CA keeps their forest 508/611, WC defaults):
# {wc,ca}/crown.f:252-273 the RW (CA: GS/RW) cycling crown and DUBSCR read the point PRD = ZRD/XMAXPT and QMDPLT from
# PTBAA/PTPA; jl used stand RELSDI / stand QMD (19 of 20 candidate stands diverged by cycle 2-4, all 20 bit-exact after).
# EM 1806683137290487 / 1807152569290487 (crown-resid; goldens from FVSem_up, NUMCYCLE 10): vvolume/fvsvol.f:505 gates
# MCF on DBHMIN (7") for every NATCRS equation, the OH aspen R2OLDV (200DVEW746) included — jl returned its GCUFT for
# OH D4.7-6.7 (2024 MCuFt 620 vs 581).
# EM 303115292489998: PV_REF_CODE 112 with no PV_CODE ⇒ em/habtyp.f label-21 default (ITYPE 4, CW SI 62); jl used 112
# as the habitat (ITYPE 1, CW SI 44) ⇒ cottonwood DG low from cycle 1.
# NC 7690356010901: NVEL profile.f:117 `HTTOT.LT.5` is strict — a DF of H = 5.0 ft gets FW2 volume (TCuFt +8 in 2006).
# AK 44962796020004 / 15061063010497 (FIA LOCATION 703, WA Olympic peninsula; goldens from FVSak_up): ak/fvsvol.f:89-95
# hands VOLINIT IREGN = KODFOR/100 = 7 (sitset.f's IREGN=10 is only for VOLEQDEF) ⇒ mrules.f:321 REGN-7 rules (COR 'N'
# whole-board-foot Scribner, MINLEN 2), profile.f:485 short odd top log = 0, and volinit.f:466 sends small AD/RA (CUR)
# to PROFILE instead of R10VOL. jl used the REGN-10 rules for every AK forest (2011 MCuFt 4692 vs 4787, BdFt 17693 vs
# 16465). SYNTHETIC: ak_13047363010497L713 / ak_15522394010497L7400 / ak_851609589290487L8134 are real FIA AK stands
# with LOCATION relabelled 713 (REGN 7, FORST '04' DEM equations) / 7400 / 8134 (REGN 74/81 ⇒ mrules.f default rules
# COR 'Y', MINLEN 2, OPT 22) — no FIA plot carries those codes; goldens from FVSak_up on the relabelled stands.
# PN 7691101010901 (bmpn-resid; golden from FVSpn_up): pn/ccfcal.f:113 `IF(CCFT .LT. 0.001) CCFT=0.001` before ×P — 6337
# TPA of 0.1" CW (INDCCF 18, D·ΣRD = 0.00081) ⇒ live stand CCF 315 vs jl 314 at 2006 (same floor in op/ccfcal.f).
# PN 22404296010497: SITE_SPECIES 351 (RA) with a NULL SITE_INDEX — dbsstandin.f:358-362/722-756 sets ISISP from the
# site species on its own; jl read it only with a SITE_INDEX ⇒ SITSET ran ISISP=DF (SF SI 139 vs 130) ⇒ DG off from cycle 1.
# --- west-resid-1221 (goldens from FVS{ca,cr}_up; `@<regime>` fixtures carry the sweep's regime block in <base>.kw) ---
# CA 850369084290487 / 446526010497 / 1288124772290487@mistletoe / 723055510290487@thinbba / 723006932290487@thinbba:
# spctrn.f SPCOUT='XX ' (FIA 763 chokecherry is in no ASPT row) ⇒ CASE('CA','OC') ISPC1=49 OH; jl filed it as OS (25)
# ⇒ R5CRWD/CCF, growth and mortality of every such record off from the inventory year (CCF 72 vs 74 at 2020).
# CR 756436076290487 / 31669602010690 / 490815924126144 / 12226088010690 @simfire: cr/sitset.f:321/388/449 set TLAT=44
# (model 3) / 40 (models 4,5) over the DB latitude; the cwcalc.f:860-866 Hopkins index of the Bechtold crown widths
# (06602 RM/UJ, 10602 PI) read 37.43 instead ⇒ CRWDTH +0.44 ft ⇒ FMCBA canopy cover ⇒ SIMFIRE crown scorch/mortality.
# CR 1928738519290487 / 1528473407290487@rootdis: the LSTART CROWN (cratet.f:522) runs BEFORE the IHTG past-height
# conversion (cratet.f:578-585) and cr/crown.f:159 reads HF = H + HTG(I) with HTG still the as-read past height
# (record 6: HT 26, HTG 25 ⇒ HF 51, ICR 40); jl converted first (HF 27 ⇒ ICR 46).
# WC 449724406489998@plant (golden from FVSwc_up): cuts.f:255-275 compacts the zero-PROB records only when CUTS has a
# cut to do; a cycle whose only due activities are ESTAB's (PLANT 2026) grew on the uncompacted list in live, but jl's
# early cuts! TREDEL compacted it ⇒ RDPSRT/PCT order ⇒ 87 cycle-2 DGs off (2036 TCuFt 8379 vs 8377).
# SYNTHETIC cr_htg309 (STAND_CN 'htg309'; cr_1928738519290487 with HT blanked on the 3 records 1/17/25 that carry HTG;
# golden from FVScr_up): cratet.f:308-309 "ONE LINE FIX" zeroes HTG of a missing-height record before the dub, the
# LSTART CROWN and the IHTG conversion — no FIA record has HT missing with HTG present, so the sweep never reaches it.
# --- west-resid2-1221 (goldens from FVS{ci,ie,ws,so,bm}_up) ---
# CI 11792778010690@simfire: vestb/essprt.f CASE('CI') — PY/AS/CW (12/13/17) stump/root sprout, aspen ESASID=13; fmkill.f
# fire-killed sprouters reach ESTUMP. jl had no CI sprouting (live 12 AS/ac sprouts in 2025, jl none).
# CI 531013883126144: ci/cratet.f:416-418 keeps the AA-fit switch in a local IABF, so the COMMON IABFLG stays grinit.f's 1
# and ci/regent.f / esuckr.f read AX=HT1; jl kept IABFLG 0 ⇒ aspen REGENT AA 3.73 vs HT1 4.442 (2037 BA +60%).
# IE 39617011010690: NVEL dvest.f:142 VOL(2)=ANINT(VOL(2)) on every DVE board-foot volume (AS 102DVEW746) + R1KEMP
# D2H·(…+CB2·D·D…) grouping; jl kept the unrounded board feet.
# CI 387673234489998: ci/dgdriv.f:256-262 caps CW/OH (17,19) DG at WK1·1.33 after the DGSCOR draw (copies uncapped,
# :289-321); jl had no CI cap (CW D4.34 cycle-3 DG 0.6224 vs live 0.6145).
# WS 7689598010901: ws/htgf.f CASE(41) MC never writes HTG(ITFN)/HTG(ITFN+1) — the tripled copies keep the slot's stale
# HTG (0 if never used; TREDEL leaves the swapped-out record); jl handed them the central's HTG (2016 TCuFt 2275 vs 2223).
# WS 22958823010497: ws/cratet.f:428-496 — native conifers keep the Wykoff dub (no HTDBH) and, uncalibrated with a site,
# take the R5 large-tree dub A+B√D+C√D√(6−SC) for D>3; jl sent them to HTDBH (broken-top SP NORMHT, BdFt −40%).
# SO 644959130126144: so/smhtgf.f:234 CASE(27) WO BAL uses PCT(I) with I the SPECIES index ⇒ PCT of tree slot 27 (0 on
# a 3-record stand); jl used the tree's own PCT (POTHTG 5.502 vs 5.468; 2038 TCuFt +46%).
# IE 49325473020004@plant: initre.f:280-323 IPTKNT=0 when no projectable tree was read (8 dead records) ⇒ esplt2.f:72-77
# keeps PSLO/PASP 0 on the record-less point for the whole run; jl switched to the stand slope once cycle-1 ingrowth existed.
# BM 722677303290487@plant: bm/regent.f:257 LESTB crown reads the gradd.f:192 DENSE PCCF (pre-regen); jl used the post-
# regen PCCF (36.60 vs 37.00 ⇒ planted DF ICR 87 vs 86).
# IE 31356592010690@plant: estab.f per-point ESB1=ESTOCK(BAAINV(NNID)) at the plot-loop PSLO/PASP (stand slope on the
# record-less point, esplt2.f:216-227); jl used 0 there (ESB1 −1.0062 vs −1.0128 ⇒ ingrowth TPA ×0.9962).
# SO 41133383010497: so/htgf.f:379-380 the cycle-1 Targhee SBB accelerator window (10<IXAGE<40) reads IAGE, the plot's
# ORIGINAL STAND AGE (65 here); jl used the record AGE (AS tree 107: 36) ⇒ Z bump ⇒ HTG 6.025 vs 5.408.
# SO 1123914297290487: so/htgf.f:388 ZADJ=.3564*DG*FINT/YR — FINT is the cycle length (grincr.f:68-69), not the FIA
# DG_MEASURE period (9.9) jl used ⇒ AS accelerator ZADJ 0.13068 vs 0.13200 ⇒ HTG 5.124 vs 5.136.
# WS 177191361020004@simfire: ws/crown.f:535-541 the LSTART dead-record dub of GB (21) is CL=−0.59373+0.67703·H with no
# DUBSCR draw; jl dubbed it through DUBSCR (ICR 10 vs 66) and its BACHLO draw shifted the next dead record (LM 45 vs 42)
# ⇒ snag pool ⇒ SIMFIRE fuels/mortality (2062 BA −0.7%).
# CI 531034077126144: ci/smhtgf.f:85-89 keeps ONE persistent ZRAND per record, drawn by the LSTART calibration
# (regent.f:1446) and reused in cycle 1; jl's cycling SMHTGF read a second, zero-initialised array and redrew every
# WB record (HTGRL 0.543 vs live 1.356), shifting the RNG stream (2027 BA 44 vs 45).
# CI 3371393010690@climate: clauestb.f:53 SDICAL re-sets the common BAMAX every Climate-FVS cycle (post-growth species
# BA mix) before the cycle-end CROWN's RELSDI=BA/BAMAX; jl kept MORTS's value (273.50 vs 274.34 ⇒ AF ICR 55 vs 56).
const ES_DIRS = [joinpath(@__DIR__, "..", "fixtures", d) for d in ("east_sweep", "west_sweep")]

_es_rows(text) = [split(strip(ln)) for ln in split(text, '\n')
                  if (f = split(strip(ln)); length(f) >= 20 && (y = tryparse(Int, f[1])) !== nothing && y >= 1000)]

@testset "FIA sweep regression fixtures vs live .sum" begin
    for ES_DIR in ES_DIRS, sumf in sort(filter(f -> endswith(f, ".live.sum"), readdir(ES_DIR)))
        base = replace(sumf, ".live.sum" => "")
        # <var>_<CN>[@<regime>]: a regime fixture carries its keyword block VERBATIM in <base>.kw (the ledger_fia.jl
        # regime_block the sweep ran — e.g. FMIn/SIMFIRE, RDIN, MISTOE, THINBBA, the plant date, inline CLIMDATA).
        vcode, rest = split(base, '_'; limit = 2)
        cn = split(rest, '@')[1]
        kwf = joinpath(ES_DIR, base * ".kw")
        kw = isfile(kwf) ? read(kwf, String) : ""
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
$(kw)ECHOSUM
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

# R8 Clark International ¼" board feet (volinit.f:423-427 VOL(2)=VOL(10) for forest 08) — SN 163923038010854 RO record 22 at
# 1986: D 38.0070419 H 99.6587753, VOLEQ 831CLKE833. Live FVSsn_up DEBUG FVSVOL: TVOL(2)=TVOL(10)=1960 (log 9 top DIB 11.5010033
# ⇒ INT(+0.499)=12 ⇒ 35 bf); the right-assoc log heights gave 1950.
@testset "R8 International log-top heights are left-assoc (r9logs.f:334)" begin
    v, ht1, _ = FVSjl._R8CLARK_VOL("831CLKE833", 38.0070419f0, 99.6587753f0, 9f0, 4f0, 1f0, "01"; intl_bf = true)
    @test v[10] == 1960f0
    @test v[1] == 282.6f0 && v[4] == 280.2f0
end

# dense.f:84-86 (backdating DENSE) loads WK3=0 for every IMC=9 dead record, and dbstreesin.f:244-247 / intree.f:562 give
# IMC=9 to HISTORY 8 AND 9. The calibration DGF's backdated pass (diameter_growth.jl) zeroed only HISTORY 8. FIA prep emits
# no HISTORY 9, so this is a SYNTHETIC fixture: CS 1822394254290487 with its one HISTORY-8 dead record recoded to 9.
# Live FVScs_up gives the byte-identical .sum for 8 and 9; jl (history-8-only) drifted (2034 TCuFt 1715 vs 1716).
@testset "backdated DGF DENSE zeroes HISTORY 9 dead like 8 (dense.f:86 IMC=9)" begin
    hd = joinpath(@__DIR__, "..", "fixtures", "hist9")
    live = _es_rows(read(joinpath(hd, "cs_1822394254290487_h9.live.sum"), String))
    dir = mktempdir(); key = joinpath(dir, "s.key")
    write(key, """
STDIDENT
1822394254290487
DATABASE
DSNin
$(abspath(joinpath(hd, "cs_1822394254290487_h9.db")))
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE         $(length(live) - 1).0
ECHOSUM
PROCESS
STOP
""")
    jl = _es_rows(FVSjl.run_keyfile(key; variant = FVSjl.CentralStates()))
    @test length(jl) == length(live)
    for (a, b) in zip(live, jl)
        @test a[1:21] == b[1:21]
    end
end
