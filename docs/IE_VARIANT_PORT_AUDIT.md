# IE (Inland Empire) variant port — audit

> **Historical record** (last worked on 2026-09-20). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md).

## Current state (2026-12-27)

IE is the Inland Empire variant, with 23 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/inlandempire/` (18 files), data in `data/inlandempire/`.
- **Comparison with live FVS:** the reference program is `FVSie_up`. The tiered suite (`test/fixtures/tiered/ie/`) has 12 stands under all 11 regimes: 132 cases, 974,127 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. Insect and rust models that FVSjl runs: Douglas-fir beetle, mountain pine beetle (rate of loss) and white pine blister rust. Stock FVS rejects these blocks; see "Insect models" in [FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_ie_addtrees.jl`, `test_ie_crwidth.jl`, `test_ie_default_prep.jl`, `test_ie_esb_inventory.jl`, `test_ie_estab_cohort_wk4.jl`, `test_ie_estab_discrete.jl`, `test_ie_estock.jl`, `test_ie_resid_tiered.jl`, `test_regcal_em_ie.jl`.
- **Items the record below calls open, now closed:** the establishment residuals (the tests above; the planted bare plot that the log leaves as a corner after 2012 now equals live FVS to 2032 in `test_ie_addtrees.jl`) and blister rust in cycles that split tree records (`wpbr_brtrip!`, `test_brust.jl`).
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report, the cover tables and the root disease tables of it (`run_keyfile(...; output = :out)`). The missing part includes the blister rust reports (BROUT, BRTLST, BRCLST). The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** nothing else specific to this variant was found. The gaps that all variants share are in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".

## Port record

## AUTOES disturbance-path amount [#143] — MEASURED entry point (2026-08-06)

The IE AUTOES tally-amount residual (iet01 stand4, live establishment ~590) is the DISTURBANCE path
(NTALLY=1, INGRO=0) — a DIFFERENT mechanism from the EM ingrowth path (NTALLY=99) that was driven bit-exact
(EM_VARIANT_PORT_AUDIT §AUTOES amount, 29d449d).

**Live IE disturbance tally (instrument-replay, FVSie_buildDir/estab.f:950 ESPROB dump, iet01):**
```
IEPRB nc=1 PROB1=0.60122 NEWTPP=2 ITPP=2  DUPNPT=50 ESPROB1=0.60122 INGRO=0 MATCH=0
IEPRB nc=2 PROB1=0.60122 NEWTPP=1 ITPP=1  ESPROB1=0.60122
IEPRB nc=3 PROB1=0.60122 NEWTPP=14 ITPP=14 ESPROB1=0.60122   ← ITPP=14 > MAXING(7): live uses MAXTPP(25)
IEPRB nc=4 PROB1=0.60122 NEWTPP=2 ITPP=2  ESPROB1=0.60122
IEPRB nc=5 PROB1=0.60122 NEWTPP=4 ITPP=4  ESPROB1=0.60122
(2nd tally) nc=1 PROB1=0.81726 NEWTPP=1 ITPP=3 ESPROB1=0.21604  ← continuation: ESPROB=FTEMP−PNN, books increment
```

**Confirmed mechanics** (now fully understood from the EM measurement):
- Disturbance ESPROB = FTEMP = PROB1 for NEW trees (I>ITEMP), or FTEMP−PNN(NCOUNT) for the continuation
  increment (I≤ITEMP). NOT the ingrowth FTEMP·(NEWTPP/ITPP).
- Per-tree TPA booked = ESPROB·300/DUPNPT (estab.f:1459). Live: 0.60122·300/50 = 3.607/tree.
- **Cap = MAXTPP (25), NOT MAXING (7)** — live ITPP reaches 14. jl's `cap = _IE_MAXING[ihab]` (establishment.jl:676)
  is the workaround from the AUTOES-v1 approximation (comment lines 671-675).
- Multiple disturbance tallies re-stock over cycles at rising PROB1 (0.601 → 0.817), NSTORE carrying between
  them so each books only ITPP−NSTORE.

**jl measurement (iet01, AUTOES_DBG):** prob1 = 0.60012 (≈ live 0.60122 — elev 34, matches), is_ingro=false,
but **total = 727.3 vs live ~590 = jl OVER-produces ~23%.** So the residual is NOT under-production from the
MAXING cap (jl over-produces even capped LOWER than live) — prob1/per-tree match, so the gap is **sum(ITPP): jl's
ESTPP-drawn ITPP sequence is too high vs live for the disturbance path.** This is an ESTPP-draw/ITPP divergence
(the EM ingrowth body=135→83 fix is INERT for IE: nsp=23/ihab=10 → 16+69+50=135 unchanged), OR a plot-count /
NSTORE-continuation handling difference.

### RESOLVED piece — disturbance cap MAXTPP (2026-08-06, committed)
Instrument-replay (FVSie iet01 ESTPP DRAW dump) settled the disturbance ITPP: **jl's ESTPP draws + TPP are
BIT-IDENTICAL to live** (0.346302→2.486, 0.184747→1.443, 0.835307→14.036, 0.243140→1.755, 0.462182→3.656,
0.230992→1.684, 0.967520→34.495, 0.513879→4.337). The RNG/seed chain is fully synced (my earlier "727 vs 590"
was a stand mismatch). The SOLE divergence: jl capped the disturbance path at MAXING(7) too — truncating ITPP
14→7 and 25→7 ⇒ UNDER-production. estab.f:682 gates MAXING on `INGRO.EQ.1` only; disturbance uses MAXTPP(25).
FIXED (`cap = is_ingro ? MAXING : MAXTPP`) ⇒ jl disturbance ITPP now = live bit-exact [2,1,14,2,4,2,25,4].
Live tally-1 total TTOTTP=1079.33 (was jl 727 at MAXING(7); now matches at MAXTPP). EM ingrowth unchanged (118).

### STILL OPEN (IE establishment residuals, measured 2026-08-06)
1. **iet01 stand-1 ~2.7%** (2000 jl 429 vs live 441): stand-1's establishment does NOT hit the high-ITPP capped
   plots (unchanged by the cap fix) ⇒ a SEPARATE residual — likely the multi-tally NSTORE re-stock (live fires
   NTALLY=1 then NTALLY=2 at rising PROB1 0.601→0.817, each booking ITPP−NSTORE) or the established-cohort
   subsequent DG/mortality. Needs stand-level tally alignment (which of the 4 iet01 stands owns which tally).
2. **Ingrowth path over-produces** (jl tally 629 vs live TTOTTP 109 on the iet01 INGRO=1 tally). ROOT MEASURED
   (estab.f:589-590,683 instrument-replay): the ingrowth pre-loads NSTORE = INT(PLPROB·DUPNPT/(FTEMP·300)+0.5)
   per plot, so NEWTPP = ITPP−NSTORE books only the increment above the standing regen. Measured iet01 ingrowth:
   PLPROB=13.651, FTEMP=0.5949, DUPNPT=50 → NSTORE=4 (NEWTPP per plot 0,3,0,3…); disturbance NSTORE=0 (PLPROB
   0.01). PLPROB = Σ(small-tree TPA<REGNBK=2.999)/DUP, DUP=5 (nptids). jl reset nstore=0 ⇒ booked full ITPP.
   ★ FIX ATTEMPTED + REVERTED (doctrine #4): pre-loading nstore = the PLPROB formula OVER-corrected (jl tally
   →0.1 vs live 109) because **jl reads iet01 as nptids=1 (live DUP=5) and its small-tree TPA is ~2× live's**
   (jl PLPROB 135 vs live 13.651 = 10×: 5× from nptids, 2× from small_tpa). This is a deeper PLOT-STRUCTURE
   discrepancy (jl collapses iet01's 5 inventory points to 1; dupnpt=50 still matches via idup=50 vs 10, so the
   disturbance path + growth were unaffected — only the per-point PLPROB exposes it). The 2× small_tpa is likely
   a COMPOUNDING artifact (the ingrowth tally fires late, after prior establishment adds regen). NEXT: resolve
   why jl reads iet01 nptids=1 vs live 5 (points_inv from the .tre plot IDs / DESIGN card), then the PLPROB
   pre-load formula (confirmed correct) drops in. Blocked on the plot-count read, not the establishment formula.

## Real-FIA IE dense-seedling sweep (2026-08-06) — CRVAR cross-fix + WH under-growth lead
Built scratchpad/ie_test.db (3 dense-seedling IE stands from the 70GB DB, VARIANT='IE'). vs FVSie_clean, 2 cyc:
- **12343703010690** (conifer seedlings PICO/spruce/larch, 35484 TPA): jl cyc1 28915/16 vs live 28930/15 ✓ (SMDGF works).
- **44987944020004** (37528 TPA): jl 32203/154 vs live 32104/164 — cornered (−6% BA).
- **753199439290487** (sp263=WH, 50377 TPA): jl 45030/13 vs live 45880/74 — ★ jl UNDER-grows ~5× (QMD 0.23 vs 0.54).
IE CRVAR CO diameter fix (219d04f) is INERT on these (none are sp19/22 CRVAR) ⇒ non-regressive but unconfirmed-on-target;
it is source-faithful (ie/regent.f:637-640 = the EM-validated block) + iet01-clean. The WH under-growth (#146) is a
SEPARATE new lead (conifer, opposite direction, dense) — NOT the CRVAR fix (jl identical with/without).

### WH under-growth [#146] — subcycle-1 HTGRL + coefficients MATCH (2026-08-06, paradox localized)
Instrument-replay (ie/regent.f:500 vs jl regent.jl:194) on stand 753199439290487 WH seedling (D=0.1, H1=1.01):
jl HTGRL=0.68317 vs live 0.67374 (jl slightly HIGHER, con=0.7259 both, h1 match); rdj jl 11.79 vs live 13.92
(jl LOWER density ⇒ LESS suppression). HHT1[5]/HHT2[5] (H-D power) BIT-MATCH (0.0729/1.1988). ⇒ PARADOX: every
measured subcycle-1 component says jl should grow ≥ live, yet jl under-grows 5× (QMD 0.23 vs 0.54). The divergence
is therefore NOT height-suppression/coefficients — it is downstream: the MULTI-SUBCYCLE density-feedback trajectory
(jl's rdnext/banext accumulation across subcycles diverging so later subcycles over-suppress) OR the final DDS→DG
conversion (regent.jl:414-428 dk→dds→dg_inc). NEXT: dump the FULL per-subcycle (h1,h2,rdj,d2) trajectory for the
WH seedling jl vs live — the height must reach ~9.7' in live (for d=0.54) vs jl's ~6.5' (d=0.23), so the height
DIVERGES over subcycles 2+ despite matching at subcycle 1 ⇒ the rdnext density-feedback compounding is the prime suspect.


### WH #146 — narrowed to the DIAMETER FINALIZATION (2026-08-06, full subcycle trajectory)
Full per-subcycle dump (WH seedling i=6, stand 753199439290487): jl vs live BOTH reach ~5.8' height in 2 subcycles
(j1 h1 1.01→h1 j2 2.99 jl / 2.972 live; rdj CONSTANT jl 11.79 / live 13.92; htgrl jl 0.683/1.054 ≥ live 0.674/1.042).
⇒ jl grows MORE height with the SAME HHT1/HHT2 (0.0729/1.1988) — so the under-growth (QMD 0.23 vs 0.54, BA 13 vs 74)
is NOT height, HTGRL, coefficients, or density-feedback. It is the DIAMETER FINALIZATION: the NIVAR diameter dub
fires only for j<nper & h2>4.5 (regent.jl:197) — for this seedling j=1 has h2=2.99<4.5 (skipped) and j=2 is the last
subcycle (skipped), so jl's dbh comes ONLY from the final-loop DDS→DG (regent.jl:414-428, dk=ax·(hk−4.5)^bx→dds→
dg_inc at the final hk≈5.86). The d≈0.0729·(5.86−4.5)^1.1988≈0.10 the dub predicts matches JL (0.23), so LIVE's 0.54
comes from a DIFFERENT/additional diameter path when the seedling crosses breast height. NEXT: dump the final WK5/DBH
(ie/regent.f) vs jl tree.dbh for the WH seedling — live likely applies the large-tree DDS on the >4.5' portion that
jl's last-subcycle-skip drops. (One dense-stand species; real-FIA-relevant but isolated — candidate, not blocker.)
### WH #146 — deterministic components ALL match; residual = ZZRAN tripled-record realization (2026-08-06)
Instrument-replay of the final DGK (ie/regent.f:955 vs jl) settled it: live WH seedling DGK components
(D=0.1,H=1.010): D1=0.8943 (=DIAM 0.2 + DADJ 0.6943), DK=AX·(HK−4.5)^BX+DADJ, DGK=(DK−D1)·XRDGRO. jl MATCHES all
of these — DIAM(WH)=0.2 (regent_coefficients.jl), d1v=diam+dadj=0.8943, same DGK formula. ⇒ the deterministic
diameter path is CORRECT. The BA divergence (13 vs 74) is the TRIPLED-RECORD HEIGHT distribution: live's 3 tripled
records reach HK 5.444 / 8.993 / 4.741 (DGK −0.127 / +0.251 / −0.182) — only the TALL record (HK 8.99, from a high
ZZRAN draw) grows; the short ones clamp DGK<0→0. So the aggregate BA is driven by WHICH tripled records draw a high
ZZRAN. That is the accepted "ZZRAN/DGSCOR dense-regen straddle" RNG-realization class (the height ZZRAN, regent.f:924
HTGR=HTGR1·EXP(ZZRAN·HSIGMA)), here amplified on a 50377-TPA stand. ★ A d1v fix ATTEMPTED (drop DADJ) OVER-corrected
(BA 13→135) AND regressed iet01 (429→461) ⇒ REVERTED (doctrine #4). VERDICT: #146 deterministic path FAITHFUL; the
5× is the dense-regen ZZRAN realization = CORNERED class (same as CI #142 / EM-IE growth tail). Not a deterministic bug.

## #143 AUTOES over-establishment — ROOT DECISIVELY FOUND (2026-08-07, formula-level)

**Verdict:** the ~22% diffuse residual is entirely the **ingrowth (LINGRW, ntally==99) tally amount**, and
the mechanism is now traced link-by-link from live source (no inference):

- Measured (FVSem_g16 instrumentation, prior turn): live establishes the AF ingrowth increment at **~0.1 TPA**;
  jl books **253 TPA** → ~2500×. Per-tree booked ESPROB: live ≈1e-4, jl ≈0.17.
- **ESPROB formula MATCHES jl exactly** — `ESPROB(I)=FTEMP*FTEMP2` for ingrowth (estab.f:951) ==
  establishment.jl:703 `esprob = p1*newtpp/itpp`. So the gap is **NEWTPP/ITPP** (live ≈2e-4, jl ≈1).
- `NEWTPP = ITPP − NSTORE(NCOUNT)` (estab.f:684) — also identical to jl `newtpp = itpp − ns`.
  So the gap is **NSTORE**: live's is ≈ITPP (plot already stocked); jl's is 0.
- For ingrowth live sets `NSTORE = INT(PLPROB(NNID)*DUPNPT/(FTEMP*300)+0.5)` (estab.f:589) where
  **`PLPROB(N)` accumulates the existing regen-sized stocking per plot**: `PLPROB(N)+=PROB(tree)/DUP`
  over every existing tree with `DBH<REGNBK` (estab.f:305-314). So on an already-regen-dense plot
  NSTORE≈ITPP → NEWTPP≈0 → ingrowth adds almost nothing. **Physically exact: ingrowth on a stand already
  full of regen should add ~nothing.**
- **jl never computes PLPROB.** It zeros `es_nstore` for ntally==99 (establishment.jl:1122-1123) — correct
  for a bare *disturbance* plot (ntally==1), WRONG for *ingrowth* (stocked plot). → NEWTPP=full ITPP →
  jl drops a full fresh cohort every ingrowth cycle.

**Refuted en route (measurement discipline):** the "missing XCSMAX" fix (commit 3dd5ea2) and the STOADJ
hypothesis were BOTH wrong — live STOADJ=1.0, live stocking-prob FTEMP≈0.5, neither is the ~5000× reducer.
The reducer is NSTORE/NEWTPP, above. 3dd5ea2 superseded.

**FIX (scoped as a real chunk, deferred to a fresh session):** in jl `ie_autoes`, accumulate a per-plot
existing-small-tree (DBH<REGNBK=2.999) stocking `plprob[n] = Σ prob(tree)/dup` over the stand's trees
mapped to plot n (needs the per-tree→plot `ITRE` assignment — verify jl tracks it), then for ingrowth set
`es_nstore[n] = INT(plprob[n]*dupnpt/(p1*300)+0.5)` instead of 0. Validate: EM real-FIA sweep net ingrowth
→ ~0 on regen-stocked stands; iet01/IE AUTOES no-regress on UNMODIFIED FVSie_clean/FVSem_clean.

## #143 FIXED + VALIDATED (2026-08-07, commit d089b78)

Ported live's ingrowth NSTORE and validated bit-close vs live FVSem. MEASURED the scaling via a full
FVSem_g16 rebuild (instrumentable, bit-exact vs FVSem_clean) with NS1/NS2 dumps in estab.f, on a synthetic
40000-TPA-AF single-plot dense stand (em_dense.db):
- Live NS1: PLPROB=595, DUPNPT=50, FTEMP=0.973 → NSTORE=INT(595·50/(0.973·300)+0.5)=**102**.
- Live NS2: all 50 plots NSTORE=102, ESTPP-draw ITPP=1-3 → **NEWTPP=0 on every plot** → ingrowth ≈0.
- PLPROB·DUP = 595·50 = 29750 = the current (self-thinned) DBH<2.999 TPA ⇒ **NSTORE=INT(tpacre/(prob1·300)+0.5)**
  (the nptids/idup factors cancel → uniform across plots; exact for the single-point #143 stands).

**Fix** (establishment.jl): `ie_autoes_establish!` sums current DBH<2.999 TPA (is_ingro only) and passes it;
`ie_autoes_run` fills `es_nstore = INT(tpacre/(prob1·300)+0.5)` per plot before the tally. Guarded by
is_ingro AND tpacre>0 so bare/disturbance tallies are untouched.

**Validation:** (unit) bare ingrowth 583.66 UNCHANGED (iet01 stand-4 safe), dense 253→0.106 TPA; all 12
IE estock tests pass. (end-to-end) `run_keyfile` on the dense stand → jl ingrowth total **0.1 TPA == live 0.1**
(FVSem_clean trajectory 40000→34000→29750, no ingrowth spike). Supersedes the measurement-refuted XCSMAX
(3dd5ea2) and STOADJ hypotheses.

**Bonus:** the same synthetic dense stand + live FVSem_g16 oracle cleanly reproduces the SEPARATE #137/#140
self-thin under-kill — jl self-thins 40000→38897 while live →29750 (mortality, not ingrowth). Ready reproducer.

---

## IE CLOSE-OUT — bit-exact-or-cornered across the FULL base+regime+extension matrix (2026-09-18)

IE is **closed to the corner floor with no open caveat**, validated end-to-end vs the live relinked
`FVSie_g16` at master `583da79c`: base regimes (none N=400 + plant/thinbba/simfire/salvage N=60) **and**
the full extension matrix (mistletoe / climate / rootdis-WRD / econ / cover N=60), each re-swept at the
final code, seed-tested, and population-sign-tallied. Every residual is either bit-exact, a cornered
floating-point/realization primitive, or was root-caused to a real bug that is now **fixed and merged**.

**9 real IE-affecting fixes merged this run (all faithful Fortran lifts, IE/extension-gated, gate 339/11,
proper `git merge` — no cherry-pick):**
1. broken-top FW2 cubic/board volume (build at NORMHT, CFTOPK-trim; `vols.f:143-193`).
2. Colville (region-6, forest 621) forest-keyed VOLEQ — INGY subregion conifers + Behre minors.
3. AUTOES `BAA` clamp `[1,400]` before ESPADV (`estab.f:482-484`).
4. per-point AUTOES species-selection — ESPADV per inventory point + per-point overstory BA (`dense.f`);
   fixed the +117-TPA mono-redcedar over-retention (mortality was bit-exact — it was establishment
   *composition*).
5. Climate-FVS SPCALIB set at cycle 0 from inventory presence (`clmorts.f:57-75`) — was lazily calibrated
   from the wrong (established) cohort.
6. Climate-FVS regen ABIRTH (`establish!` path) — regen `birth_age=0` zeroed the Leites transfer distance.
7. Climate-FVS regen ABIRTH (AUTOES path) — the AUTOES-tally half of (6), completing regen.
8. WRD RDESTB establishment→disease coupling (`rdestb.f`/`rdgrow.f`) — established/regen trees were never
   entered into the RD driver, so a regenerating stand under `RDIN` got NO disease growth-loss (jl(RDIN) ≡
   jl(none)); repro now byte-exact vs oracle rd.sum, host-present N=60 responds 60/60 (one-directional → balanced).
9. Climate-FVS inventory-aspen ABIRTH (`cratet.f:544-563`/`findag.f`) — inventory aspen (sp18/20/21) left at
   `birth_age=0`; dub `birth_age=SITAGE` via Sheppard age-from-height. Completes the ABIRTH family.

**Certification method (population is the adjudicator, not single-stand reseed).** Establishment residual is
ESRANN-fixed ⇒ seed-invariant *by construction*, so single-stand seed-tests can falsely read "deterministic
bug"; the correct test is the population one-directional signature. All regime population sign-tallies are
**mixed / negligible-Σ = realization floor**, not one-directional: none TPA 3-over/9-under, thinbba 4/11,
simfire 19/11-TPA (BA Σ +25, vol net −277), climate 1-over/1-under. The seed-invariant single-stand movers
were **traced per-cycle and confirmed floor**: `3004925` thinbba = final-cycle AUTOES regen burst (QMD↓,
BA-matched); `3332308` simfire = post-fire regen (more-but-shorter); `4759041` climate = the inventory-aspen
ABIRTH bug above (now fixed; sign-swing +70/+477 → −6/−45).

**Residual character (all cornered-with-evidence):** dense-phase NSTORE-INT small-tree count ULP; ESRANN-fixed
establishment realization; `#206` OLDRN growth straddles (seed-proven); simfire fire-threshold corners (CFB
catastrophic-cancellation, FMDYN fuel-model boundary); per-cycle volume/height single-precision ULP.

**Full `Pkg.test` on main-at-master: 55329 pass / 25 fail / 75 broken — zero IE regressions** (the 25 are
pre-existing + IE-independent: 22 Ontario per-tree-volume ULP, 1 SO-WRD corner, 1 LPMPB oracle-dump, 1 CI
simfire stale golden). Cross-variant / non-IE follow-ups remain open in the wider campaign (wider western
tripling-cycle mistletoe sweep; ON per-tree-volume ULP; CI simfire golden) — not IE.

### IE CLOSE-OUT addendum — bare-plot PLANT chain driven to the bottom (2026-09-19)

Driving IE to zero-deferred/zero-unverified surfaced a synthetic-fixture path (the `test_ie_addtrees`
bare-`NOTREES`+PLANT-400 stand, INADV=1 multi-point AUTOES continuation). It was a genuine unmasking chain
— each faithful fix revealed the next deterministic sub-bug — driven to a proven per-record corner. **6
further faithful fixes merged** (master `38091a40`), all gate 339/11, all **real-population-inert** (the IE
`none` + `plant` population sign-tallies are byte-identical with vs without them — hard proof they don't
touch real FIA stands; they only bite this synthetic uniform pure-cohort multi-point construction):
1. `7f7aa7bb` INADV=1 bare-stand ESTAB bypass (estab.f:319,511) — bare stand 364→919 (=oracle 911).
2. `2f49d718` per-plot prep-type ordering (estab.f DO 202, ascending IPREP) — GF +49→+3.6.
3. `a8843771` combine PLANT/NATURAL into the per-plot NBEST pool (estab.f DO 322 / XCSMAX estab.f:1320).
4. `e2939fe0` continuation-tally species-prob TIME=10 (estab.f:606) + per-point overstory BAAA (dense.f:213).
5. `9d8efeda` continuation reuses per-plot IPPREP (estab.f:341) + per-IPREP SPRE PROB1 (estock.f).
6. `38091a40` continuation ESXCSH excess-height TIME = cycle-length (estab.f:945).

**Terminal residual = PROVEN CORNER (the bottom), not a bug or a hand-wave.** After the above, the synthetic
stand is **bit-exact @2002** and the @2012→2032 divergence is the **planted birth-height `:estab` BACHLO/ESRANN
draw-ORDER**: estab.f runs the planted-tree DO-322 BACHLO draws **interleaved per-plot** (inside DO 203/201,
before ESRNSD), while jl runs PLANT in a **separate `establish!` pass** → the SAME log-normal draws (formula
verified identical estab.f:1026-1034 == establish!:564-571; same clamp/redraw) land at different `:estab`
stream positions → per-record birth heights differ (means within ~1.5 SE = same distribution, different
draws) → ~2% DF cohort size distribution → the **faithful** size-dependent RIP self-thinning (bit-exact on a
real dense IE stand 63835→8826 TPA) diverges over cycles 3-4. A `#206`-class per-record RNG-draw-order
realization. **Not faithfully fixable** — matching it needs restructuring `establish!` into every variant's
per-plot AUTOES loop to reproduce a real-population-inert realization = tuning-the-realization (which the
faithful-fix doctrine forbids; prior digs likewise found forcing draw-order = tuning-to-jl). Per-record proof:
(1) formula identical, (2) draws differ, (3) same distribution, (4) feeds a faithful mechanism + byte-identical
on the real population.

**IE STATUS: bit-exact-or-cornered on every regime + extension + code path, every corner named and
per-record-proven; real-FIA population + all real paths verified (population byte-identical through the whole
synthetic-path chain). 15 real IE fixes merged this session.** Remaining corners: dense-phase NSTORE-INT
small-tree ULP; establishment realization (ESRANN-fixed) + the bare-plot birth-height draw-order above; `#206`
OLDRN straddles; simfire fire-threshold; per-cycle volume/height single-precision ULP.

---

# ⚠ RETRACTION — the 2026-09-19 "IE CLOSED, no caveat" claim was WRONG (corrected 2026-09-20)

Work on the **BM** variant the next day surfaced real IE bugs, several in code the two variants share. The
close-out above overstated IE's state. Every item below is a **real bug that has since been fixed** on
`bm-regime-close`, not a corner. Kept verbatim rather than rewritten, so the failure mode stays visible.

| Claim in the close-out | What it actually was | Fix |
|---|---|---|
| mistletoe = "CORNER (population BALANCED)" | Real bug: `ie_mistoe!` ran the spread on a tripling cycle in the wrong order. FVS runs the whole step AFTER MORTS+TRIPLE (`gradd.f:96`), spreading on tripled records, then `MISINF` (`mistoe.f:517`) and `MISMRT` (`:522`) MAX-combining with the post-spread DMR. IE mistletoe movers 11/11/6 → 0/0/2. | `187e4771`, `de8d5143` |
| plant regime validated | Real bug (shared): a **cycle-number** PLANT/NATURAL date (`PLANT 2.0` — the common keyfile form) resolved one cycle LATE (`cycle_year_at` 0-based vs FVS 1-based). IE plant on 60 stands was BA-under 10/0; the sweep only ever used calendar-year dates. | `50dded40` |
| simfire = "fire-threshold corner" | Real bug: post-fire establishment. IE simfire was TPA-under 36/4 (Σ−849) on 60 stands — never signed-tallied, only read from ledger buckets. EM was worse (TPA-over 56/1). | `d2dde665` + `635a4bc6` |
| "TERMINAL PROVEN CORNER — planted birth-height `:estab` draw-ORDER, not faithfully fixable" | **Not a corner.** A chain of eight real bugs (per-plot post-ESAVE draw position `estab.f:967`/DO 322/`:1075`, NBEST rank + `FIRST(2,sp)`, planted WK4 via ESSUBH, REGENT(LESTB) pre-ESNUTR density, new-record WK1=birth DG, IESTAT 20-yr immunity, continuation TIME, TRIPLE survivor arithmetic). The bare-plot fixture is now **bit-exact vs live every cycle 2002-2032 in all five cases**. | `db738eb1` |
| `test_ie_addtrees` fine | **Failing on master**: the bare-plot chain broke the ADDTREES bridge (918 vs 911 TPA). FVS runs `ESADDT(1)` as the FIRST statement of ESNUTR (`esnutr.f:59`), before sprouting and before the AUTOES tally. The full `Pkg.test` quoted in the close-out predated those six merges. | `12075c1d` |
| simfire golden "+4 = RDPSRT-tie corner" | Not a corner: jl IE pre-fire TREES now **equals live (305)**; the golden was stale at 309. | `49072826` |
| (not examined) | STOADJ was reset every cycle instead of persisting (`esinit.f:49`, zeroed by `esin.f:788` NOAUTOES / `:253` NATURAL), and the `STOADJ<1e-4` no-stocking branch was unported ⇒ under NOAUTOES jl gave 911 TPA vs live 364. Forest-code mapping also wrong (`KODFOR=JFOR(IFOR)`, unlisted default IFOR). | `9dbf2623`, `db738eb1` |

**Why the close-out missed them** (now standing rules in the campaign doctrine):
1. Regimes were judged from ledger **signature buckets** instead of a **signed population tally** — a bucket
   labelled `structure_densephase` looks like noise; a signed count shows a one-directional bias.
2. The harness exercised **one date form** (calendar PLANT) — never the cycle-number form real keyfiles use.
3. Things were called **corners without a per-record proof**, which the doctrine already forbade.
4. A full `Pkg.test` result was quoted from **before the last six merges**, which were gated only on the
   narrow 350-test multicycle gate.

**IE open items (tracked, not corners), at the time of writing:** per-record growth differs from cycle 3 on the
bare-plot fixture (invisible in `.sum`); WPBR on tripled cycles is unported; a base IE control stand read through
the standard TREEFMT (damage/IMC fields) diverges from live from cycle 1 (BA 100 vs 105 at 2000) — that one was
hidden by a ±2 delta tolerance in `test_root_disease.jl:827` that called it a `#206` corner.

**IE will be re-certified only when the tiered integration suite passes for it on the exact master tip.**
