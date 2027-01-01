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
# --- 2026-12-21 east-resid-1221 (regime fixtures: <var>_<CN>@<regime> + .kw = the sweep's regime keyword block;
# goldens from FVS{sn,cs,ls}_up) ---
# LS 445333529489998 SIMFIRE: fmburn.f:495-510 runs FMCFIR for every variant but SN/CS; LS/ON were missing from jl's
# explicit list ⇒ CRBURN 0 ⇒ no crowning kill (live CRBURN 0.1517, OH CURKIL 954.57 vs jl 919.54 ⇒ 2035 TPA 556 vs 654).
# LS 234730104020004 SIMFIRE: ls/habtyp.f sets ITYPE (no habitat ⇒ 1) and ls/fmcfmd.f selects fuel models by ITYPE; jl
# used the forest index (6) ⇒ FMD 2 instead of 10 (flame 5.47 vs 6.90).
# CS 66696633010661 PLANT: {ne,cs,ls}/regent.f:224-225 REGENT(LESTB) HTGR = HTCALC·CON·SCALE·XRHGRO with CON=RHCON·EXP(HCOR);
# jl's CS estab dropped CON (planted SP HTGR 11.12 vs 12.2875 before GMOD).
# CS 152156768010661 PLANT: with only an ESTAB activity due, CUTS removes nothing and no DENSE follows (cuts.f:255-275,
# grincr.f:302-321) — jl compacted the list early (cuts_entry_tredel!) and re-summed BA over 27 records (300.10934) instead
# of the GRADD DENSE over 93 (300.1094) ⇒ cycle-2 EC DG 1 ULP ⇒ 2057 TCuFt ±1.
# SN 212263919010854 PLANT: {sn,cs,ls,ne}/estab.f:644-660 zero DG/HTG/OLDPCT/OLDRN/WK1/WK2 of every planted record; the
# planted records reuse slots COMCUP freed, and jl kept the stale OLDRN ⇒ DGSCOR drew 2301 vs 2280 numbers in cycle 4
# ⇒ RNG desync (2031 TPA 1335 vs 1450).
# SN 253447536010854 THINBBA: disply.f:317-318 prints a CUT row's start TPA from OLDTPA (grincr.f:291 OLDTPA=TPROB, the
# DENSE IND1-order sum, 4699.499 ⇒ 4699), not gradd.f:289's PCTILE total (4699.5005 ⇒ 4700).
# CS 1910887002290487: REGCAL (regent.f label 40) keeps HTGR across records — htcalc.f:389 returns without assigning it
# for a tree within 1 ft of HTMAX, so record 14 (sp 91, H 33 vs HTMAX 33.83) reused record 4's 1.40976 ⇒ HCOR 0.2623
# (scale 1.30); jl evaluated the curve (0.304) ⇒ small-tree HTG/RNG desync from cycle 1 (2075 SCuFt 2495 vs 2531).
# CS 152039540010661@thinbba (2026-12-21) — PROVENANCE: the stock FVScs_up SIGFPEs on this stand, so the golden comes from
# the PATCHED oracle /workspace/.fvsup/tmp/cs_essprt/FVScs_essprt (sha256 e69e06135ee88e86307e4a2fda2a66cb8c7cf50371367604931e5d3d96c4a67a)
# = FVScs_up's objects with only essprt.o rebuilt from docs/patches/livecrash_cs_essprt_overflow.patch (same gfortran 16.2.0 +
# flags). vstrp/essprt.f:216-217 CS CASE(57,58) logistic 1/(1+EXP(-(-2.8058+22.6839/((DSTMP/0.7788)-0.4403)))): THINBBA cuts a
# sp-57 PO with DSTMP 0.2075 ⇒ denominator −0.1738 ⇒ EXP(133.3) overflows REAL*4 ⇒ SIGFPE under -ffpe-trap=overflow. The patch
# returns the IEEE limit (factor 0) that jl already computes; docs/FVS_SOURCE_BUGS.md "CS essprt.f:216-217".
# CS 224878157010661@plant / LS 224710613010661@plant (2026-12-21) — PROVENANCE: the stock FVScs_up / FVSls_up SIGFPE on these
# stands, so the goldens come from PATCHED oracles: /workspace/.fvsup/tmp/cs_varmrt/FVScs_varmrt (sha256
# 58cbc0d703ef4a0186f1f6acaef819e700aec2f437f719d269c589855e57beef = FVScs_up's objects with varmrt.o rebuilt from
# docs/patches/livecrash_varmrt_negpass1.patch AND essprt.o from livecrash_cs_essprt_overflow.patch; the varmrt-only build gives
# the same .sum) and /workspace/.fvsup/tmp/cs_varmrt/FVSls_varmrt (sha256 47652f6643df98d62d998d6c28dd5038f5499d0c2b94392f384c231512616d67
# = FVSls_up's objects with varmrt.o rebuilt from the same patch); gfortran 16.2.0, the objects' DW_AT_producer flags.
# {cs,ls}/varmrt.f:175/172 NPASS=NPASS-MAX(MINSTP,IFIX((TEMSUM-TEMKIL)/PASS1)): exhausted records drive PASS1 negative
# (PASS1=PASS1-EFFTR(I)), a tiny negative PASS1 makes NPASS=IFIX(SHORT/PASS1)+1 very negative, (1-EFFTR)**NPASS makes TEMSUM huge
# and negative, and the quotient overflows INTEGER*4 (SIGFPE invalid). Cycle 4, JPASS 2: CS NPASS −1251, TEMSUM −1.2986e11,
# TEMKIL 4.871, PASS1 −0.003889 ⇒ 3.339e13; LS NPASS −918, TEMSUM −5.271e7, TEMKIL 1.854, PASS1 −0.002016 ⇒ 2.615e10. The same
# negative-PASS1 path as CS 286469543489998 / LS 18655882010661 above, where |PASS1| ~0.2 keeps the quotient in range (LS: 59). The patch goes
# to 110 for a step ≥ 2^31 (or ≥ NPASS+2^31 when NPASS < 0) — the new NPASS is ≤ 0 — which is what jl's Int64 step already
# gave; jl now runs the same guard (_varmrt_step_down). docs/FVS_SOURCE_BUGS.md "varmrt.f:175 IFIX((TEMSUM-TEMKIL)/PASS1)".
# --- east-resid3-1221 (goldens from FVS{sn,ls}_up @ upstream-1220) ---
# SN 161242846010854@plant: SN 8x1CLK equations take NVEL R9CLARK (volinit.f:397 VOLEQ(3:3)='1'); r9clark.f:372-390 R9LOGS
# ERRFLG 12 (> 20 logs) keeps the rounded cubic, zeroes VOL(2) and skips R9BDFT. jl's board-foot path never checked the log
# count (AS 19.8"×262' sawtimber 175 ft: BdFt 0 live vs 1054 jl ⇒ stand BdFt +23% from the inventory year).
# LS 21863944010661@simfire: esnutr.f:113-118 / esuckr.f:252-256 call ESCPRS (strp/escprs.f: COMPRS(ITRGT,0.5) without zeroing
# WK2 ⇒ WK2 merged as an unweighted sum, then SPESRT + FINDAG) when the 1404 fire-killed stump sprouters would overflow
# MAXTRE; jl dropped the sprouts at capacity (2008: two COMPRS 3001→2100 live). COMPRS's PC scores are REAL (comprs.f:121,
# 301-318: HTI/XICRI/X/DBHI/DGI = REAL(·−RMEANS), TERM1 REAL, WK3/WK4 REAL, REAL gaps/ALGTOL/RNGMIN/XRANG); jl's Float64
# scores split the class partition from class 308 on.
# SN 161526522010854@simfire (Fort Bragg, LOCATION 701 ⇒ IFOR 20): fmcrowe.f:365/407 DOBF/DIB use BRATIO(SPIYV,D,H) — the SN
# bratio.f:106-118 IFOR-20 LP equation — and fmsvol.f:109 the same; jl's FFE crown/snag code read the raw species bark
# columns ⇒ LP 9.5"×52' CROWNW(1..4) 8.6494/21.6577/39.1731/11.4131 vs live 8.6935/21.7703/39.4319/11.5556 (LILPCE 7.03 vs
# 7.59) ⇒ class-1 down wood ⇒ FMDYN fuel-model weights ⇒ SIMFIRE flame 1.5393 vs 1.5396 ⇒ Regelbrugge kill (1998 TCuFt ±1).
# SN 1893394086290487@simfire: cwcalc.f:1039 CASE('13105') LP open-grown crown width `0.000809*(D*2.54)**2` squares first;
# jl's c·dcm·dcm (left-assoc) was 1 ULP off ⇒ LP 17.52"/21.64" CCFT 2 ULP ⇒ stand CCF 257.5 vs live 257.49997 (2044 .sum
# CCF 258 vs 257).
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
# 713/7400 goldens re-captured 2026-12-22 from FVSak_strict: r10tap.f read the DEM equation's CHARACTER ISP unset —
# a stale 'RA' after any large AD/RA tree under -fno-automatic ⇒ red-alder taper for later DEM trees (2025 TCuFt 2145);
# oracle patch nvel-03 blanks ISP first ⇒ always the Demars taper (2140).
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
# --- west-resid3-1221 (goldens from FVS{ec,cr,ca,ci}_up) ---
# EC 15279268010497@simfire: ec/fmcfmd.f:171-176 the QMD loop `DO J=1,ITRN` reads FMPROB(I)·DBH(I)² with the leftover
# I=14 of the EQWT-init loop (:163-165) ⇒ QMD = DBH(14); jl used the stand QMD (ALGSLP split 94% model 5 / 6% model 8;
# live burned model 5 alone, flame 10.51 vs 10.10 ⇒ 2030 BA 8 vs 7). 63 of 64 EC digs.
# EC 24153557010900: NVEL profile.f:378-382 ERRFLAG 12 (LMERCH/(MAXLEN+TRIM) > 20 logs, added 20250626) returns before
# bucking ⇒ merch/board 0 on DF/WL taller than ~345 ft (TCuFt kept); jl bucked them (2052 MCuFt 12639 vs 4550).
# CR 2538893010690: fvsvol.f:164 the CF VOLINIT call passes PROD='02' (PROD '01' only R8/R9/LFIANVB) ⇒ R3 DVE
# (r3d2hv.f) MCuFt = GCUFT4; jl passed UNT=1 for D≥SCFMIND (GCUFT6+TWVOL: CI 300DVEW122 D10.43 6.0208 vs 5.0212).
# CA 15373875010497@simfire and CI 1627680182290487@simfire: the height of the new snags of a class whose trees have broken tops. Stock FVS gives all of them
# the height of the last tree of the class (fmsadd.f:345-349); their mean is right (docs/patches/fmsadd_broken_top_mean_height.patch), and HTIH/HTIS is not
# capped at the mean height HTDEAD of the class (DF 5.5": HTDEAD 32 = mean(36, 28)). Values of the corrected FVS, 2027-01-01.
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

# The patched VARMRT NPASS step (docs/patches/livecrash_varmrt_negpass1.patch; FVS_SOURCE_BUGS.md "varmrt.f:175"): a
# quotient past INTEGER*4 — or past NPASS+2^31 for NPASS < 0, where NPASS−step would wrap — goes to 110 (returned 0);
# below −2^31 it is MINSTP; in range it is MAX(MINSTP,IFIX(q)). Operands: the CS 224878157010661 cycle-4 crash (3.339e13).
@testset "VARMRT step past INTEGER*4 goes to 110 (patched varmrt.f:175)" begin
    sd = FVSjl._varmrt_step_down
    @test sd(-1.2985738f11, 4.8712053f0, -0.0038890429f0, 1, -1251) == 0           # CS crash: q = 3.339e13
    @test sd(-5.2712168f7, 1.854187f0, -0.002016101f0, 1, -918) == 0                # LS crash: q = 2.615e10
    @test sd(2.147483648f9, 0f0, 1f0, 5, 60) == 0                                    # q = 2^31 exactly
    @test sd(2.1474835f9, 0f0, 1f0, 5, 60) == 2147483520                             # largest float below 2^31, NPASS > 0
    @test sd(2.1474835f9, 0f0, 1f0, 1, -1251) == 0                                   # same q, NPASS −1251: NPASS−q would wrap
    @test sd(2.1474820f9, 0f0, 1f0, 1, -1251) == 2147481984                          # below NPASS+2^31: in range
    @test sd(-1f12, 0f0, 1f0, 2, 30) == 2                                            # q < −2^31 ⇒ MINSTP
    @test sd(-12.710814f0, 2.66446f0, -0.12387129f0, 1, -20) == 124                  # in-range negative-PASS1 step (crash stand, JPASS 3)
end
