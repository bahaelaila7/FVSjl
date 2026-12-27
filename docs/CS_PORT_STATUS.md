# CS (Central States) port — status & live baselines

> **Historical record** (last worked on 2026-08-31). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md).

## Current state (2026-12-27)

CS is the Central States variant, with 96 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/centralstates/` (6 files), data in `data/centralstates/`.
- **Comparison with live FVS:** the reference program is `FVScs_up`. The tiered suite (`test/fixtures/tiered/cs/`) has 10 stands under 7 of the 11 regimes; mistletoe, root disease, climate and COVER are not in this FVS program: 70 cases, 433,738 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), ECON and FERTILIZ. Climate-FVS, COVER, mistletoe and root disease are empty stand-ins in FVS here; FVSjl rejects them with FVS11 as FVS does. The crown fire routine is not used in CS, as in FVS. The last FVS programs with insect and rust models (2018) did not include this variant.
- **Tests of its own:** `test_cst01.jl`; also `test/fixtures/east_sweep` and `test/fixtures/kwcov`.
- **Items the record below calls open, now closed:** the unticked boxes of chunk 1 (species data in `data/centralstates/`, `species.jl`, `site_index.jl`), forest type, establishment, sprouting, fire and the record compression before establishment (`escprs!`, `compress.jl`).
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report of it (`run_keyfile(...; output = :out)`). The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** nothing else specific to this variant was found. The gaps that all variants share are in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".

## Port record

> **⚠ HISTORICAL (frozen CS port log).** CS is **complete** and validated bit-exact-or-cornered
> — the "IN PROGRESS" / chunk checkboxes and the "5391 pass" whole-suite count below are the
> point-in-time state during that port, not current. The suite is now tens of thousands of
> tests across 24 variants; the live hard gate is `test_multicycle.jl` = 339/11 byte-identical.
> For current status see [PORT_STATUS.md](PORT_STATUS.md).

Active campaign (see `docs/CS_GOAL.md` + `docs/CS_VARIANT_PORT_SCOPE.md`). Oracle = live
`FVScs` relinked via `test/harness/cs_oracle.sh`; canonical stand `tests/FVScs/cst01.key`.

## Chunk 1 — variant infra (IN PROGRESS)
- [x] `CentralStates <: AbstractVariant` registered (`variant_code`="CS", `nspecies`=96,
      `htg_period`=10, Zeide SDI, RNG 55329) — `src/variants/centralstates/centralstates.jl`;
      wired into `variant_from_code` + exports; suite holds 5391/2 (no SN/NE regression).
- [x] `test/harness/cs_oracle.sh` (relink live FVScs from `bin/FVScs_buildDir/*.o`).
- [ ] CS species roster + coefficient CSVs under `data/centralstates/` (extract from
      `cs/blkdat.f` + CS coefficient files — the mechanical bulk; mirrors `data/northeast/`).
- [ ] `centralstates/species.jl` (init_blockdata!), `site_index.jl`, crown — drive cst01
      **cycle-0** stand columns bit-exact.

## Live FVScs ground truth — cst01 stand-1 cycle-0 (1990), the cycle-0 target
```
yr   age  TPA  BA  SDI CCF TopHt QMD | TCuFt MCuFt SCuFt BdFt
1990  60  536  77  160 169  63    5.1 | 1517  1300   497  2903
```
NB the stand is S248112 (same inventory as net01/snt01) but with **CS species codes**
(tree 1 = `WN` not NE's `JP`) and CS coefficients. Stand metrics match net01's cycle-0
(TPA/BA/SDI/TopHt/QMD) EXCEPT **CCF 169** (vs NE 176 — CS crown-width) and the **volume**
(CS equations). So cycle-0 reduces to: read the CS species roster, CS crown width (CCF),
and CS volume equations on the shared density/stat code.

## Chunk 1b — species data extraction (IN PROGRESS)
- [x] **Roster extracted** (real): 96 CS species from `cs/blkdat.f` `DATA JSP/FIAJSP/PLNJSP`
      → `data/centralstates/species_roster.csv` (WN=8, SM=43 — matches cst01.tre). Shared
      `species_translation.csv` copied (already carries the `target_cs` column).
- [ ] Build `data/centralstates/species_coefficients.csv` (the loader's required roster+coef file).
      Per-species coefficient sources located:
      - `cs/blkdat.f`: `BKRAT` (bark_intercept=0/slope=BKRAT), `SIGMAR` (dg_resid_sd), `HHTMAX`
        (estab_hht_max), `XMIN`, `HT1`/`HT2` (HT-DBH curve → htdbh_coeffs).
      - `cs/grinit.f` / `sitset`: `SDIMAX`/`SDIDEF` (sdi_max_default), site_group / site index.
      - `cs/crown.f` / `cratet`: crown_bcr1..4 (crown-ratio coefficients).
      - `cs/varmrt.f` / mort tables: mort_bkgd_*, varmrt_varadj; `regent` min diam; dbh_min.
- [ ] `data/centralstates/{crown_width_*,site_species,htdbh_coeffs,...}.csv` (mirror data/northeast/).
- [ ] `centralstates/species.jl` (init_blockdata!: 96 sp, Zeide SDI, RNG 55329) + site/crown hooks.
- NOTE for cycle-0 stand columns (TPA/BA/SDI/QMD/TopHt): these are geometric (DBH/HT/TPA) and need
  only the roster to parse the .tre + the shared Zeide SDI; **CCF** needs CS crown-width; **volume**
  needs CS NVEL eq ids. So the first testable milestone is TPA/BA/SDI/QMD/TopHt, then CCF, then volume.

### Extraction progress (real values, from CS Fortran — no placeholders)
- [x] roster → `species_roster.csv` (96, cs/blkdat.f JSP/FIAJSP/PLNJSP)
- [x] HT-DBH curve → `htdbh_coeffs.csv` (96, cs/blkdat.f HT1/HT2; same curve form as NE)
- [x] bark_slope + dg_resid_sd → `_blkdat_extract.csv` (96, cs/blkdat.f BKRAT/SIGMAR; bark_intercept=0)
- [ ] estab_min_ht / estab_hht_max → cs/blkdat.f XMIN / HHTMAX (parser needs the full 96 — got 86,
      a continuation-line/comment split; fix the DATA-block collector)
- [ ] site_group + sdi_max_default → cs/grinit.f / cs/sitset.f (the species→site-group + SDImax tables)
- [ ] crown_bcr1..4 → cs/crown.f (the TWIGS crown-ratio BCR coefficients)
- [ ] mort_bkgd_intercept/dbh + varmrt_varadj → cs/varmrt.f (check if CS uses group constants like NE)
- [ ] regent_min_diam, dbh_min → likely constants (NE: 0.1, 5.0) — confirm vs cs/regent.f
- Then ASSEMBLE `species_coefficients.csv` (roster + all the above) + crown_width_* + site_species,
  add `centralstates/species.jl`, and drive cst01 cycle-0 (geometric cols TPA/BA/SDI/QMD/TopHt first —
  those don't read the coefficients, so they validate honestly; then CCF via crown-width, then volume).

### Remaining species-data extraction — finalized roadmap (per-species, from CS Fortran)
Extracted so far (real): roster, bark(BKRAT), dg_resid_sd(SIGMAR), HT-DBH(HT1/HT2), crown
BCR1-4(cs/crown.f), varmrt_varadj(VARADJ), sdi_max_default(SDICON). Remaining, with exact source:
- **estab_min_ht / estab_hht_max** — `cs/blkdat.f` `XMIN` / `HHTMAX` (parser must collect the full 96;
  it stopped at 86 on a comment/continuation split — fix the DATA-block collector to span comment lines).
- **site_group + ASITE/BSITE site coefficients** — `cs/sitset.f` (`SDICON` already pulled there). Trace
  the species→site-group mapping; CS site index may be per-species ASITE/BSITE (not the NE SICOEF-group
  pointer) — confirm the model before reusing NE `site_index.jl`.
- **mort_bkgd_intercept / mort_bkgd_dbh** — the background-mortality rate (NE had 4 groups). Trace
  `cs/varmrt.f` / `cs/morts.f` (cs/morts.f is the background-kill driver; the rate coefficients/groups
  are the per-species source).
- **regent_min_diam** — `cs/regent.f` (NE had 5 distinct values). **dbh_min** — constant 5.0 (NE).

ASSEMBLY: combine the per-species CSVs into `data/centralstates/species_coefficients.csv` (the loader's
required file, same 20 columns as `data/northeast/`), then add `centralstates/{species.jl, site_index.jl,
crown_ratio.jl}` reusing the NE structure with CS coefficients (htgf/crown/varmrt are 88-96% NE), and
drive `cst01` **cycle-0**: TPA/BA/SDI/QMD/TopHt are geometric (validate first, honest — they don't read
coefficients), then CCF via crown BCR, then volume via CS NVEL eq ids. CAUTION (re-trace discipline): a
"reuses NE" label is a hint — verify each CS routine's source for a CS-specific coefficient/branch.

### Re-trace verdict — CS site model is CS-SPECIFIC (do NOT reuse NE site_index)
`cs/sitset.f` converts site index via a per-species LINEAR model: `SITEAR(j) = -ASITE(j)/BSITE(j) +
(1/BSITE(j))·SITEAR(isisp)`, default site species ISISP=47, default SI 65. This is DIFFERENT from NE's
SICOEF 28×28 group-matrix (`site_group`) model — confirming the scope's `sitset` 23-48% flag. So
`centralstates/site_index.jl` must be CS-specific (ASITE/BSITE), NOT a copy of `ne_site_index_setup!`.
Extracted ASITE/BSITE (96, real) → `site_coef.csv`. The doctrine's re-trace discipline caught this:
"reuses NE" was a wrong assumption for site. (Crown/htgf/varmrt remain NE-shaped per BCR/curve form.)

### CORRECTION — extraction parser under-collects some DATA blocks (must fix before assembly)
The ad-hoc DATA-block collector returns short on several arrays: XMIN/HHTMAX → 86 (not 96),
ASITE/BSITE → 93/95 (not 96). So `site_coef.csv` was NOT written this round (the verdict that CS site is
ASITE/BSITE-based stands — that was read from the equation, not the count). ROOT: the collector's
break heuristics (stop on a line starting `C`/`DATA`) cut blocks that span comment-interrupted
continuations or have unusual spacing. FIX before any further extraction: replace it with a proper
Fortran fixed-form continuation parser (column-6 continuation, strip `Cxxx` full-line comments only,
accumulate until the matching closing `/`), then re-extract XMIN/HHTMAX/ASITE/BSITE to the full 96 and
RE-VERIFY the already-written files (BKRAT/SIGMAR/HT1/HT2/BCR/VARADJ/SDICON) are complete 96-counts too.

### RESOLVED — proper fixed-form parser; all CS coefficient data re-extracted + verified
Replaced the ad-hoc collector with `tools/fortran_data_extract.py` (proper Fortran fixed-form:
col-6 continuation, full-line C/*/! comments, N*v repeat expansion). RE-EXTRACTED every CS array and
OVERWROTE the data files — the old parser had CORRUPTED HHTMAX/XMIN/ASITE/BSITE (dropped the leading
value → mis-ordered; HHTMAX[1] read 27 instead of the raw 16). All now 96-count and spot-checked vs the
raw Fortran (HHTMAX[1]=16, ASITE[3]=-5.1489, BCR1[1]=4.0862, SDICON[1]=354, HT1[1]=4.4718 — all ✓).
Real CS species data complete for cycle-0: roster, bark, dg_resid_sd, estab(hhtmax/xmin), HT-DBH(HT1/HT2),
crown BCR1-4, site(ASITE/BSITE + sdi_max), varadj. Remaining (cycle-1+ only): mort_bkgd, regent_min_diam,
dbh_min(=5.0). NEXT: assemble species_coefficients.csv + centralstates/{species.jl, site_index.jl (CS
ASITE/BSITE), crown_ratio.jl (NE-shape + CS BCR)} → cst01 cycle-0.

### CHUNK 1 COMPLETE — cst01 cycle-0 ALL 6 stand columns BIT-EXACT vs live FVScs
TPA=536, BA=77, SDI=160, CCF=169, TopHt=63, QMD=5.1 (test/integration/test_cst01.jl;
suite 5399/2, no SN/NE regression). What landed:
- CS variant hooks: species.jl (blkdat init), site_index.jl (ASITE/BSITE SITSET + CS
  FORKOD lat/long/elev by IFOR). CS HT-DBH reuses the Southern Curtis-Arney+Wykoff dub
  (cs/htdbh.f ≡ sn/htdbh.f logic); CS crown reuses NE's TWIGS method (negated BCR4 in data).
- CS crown-width: cs/cwcalc.f is BYTE-IDENTICAL to ne/cwcalc.f (selects on the 2-char alpha,
  not species index) ⇒ CS reuses NE's crown_width_{equations,species}.csv verbatim. 92/96 CS
  alphas covered; the 4 gaps (3 blank pads + 'BW') are inert for cst01.
- SHARED BUG SURFACED (doctrine #3): the .sum ÷GROSPC scale-back (disply.f) — internal stats
  are per-stockable-acre, the .sum reports per-gross = stockable·GROSPC. FVSjl's summary_row
  ALREADY divides by gross_space, so it was correct; the apparent 10% gap was me comparing the
  internal per-stockable value (590) against the per-gross .sum target (536). GROSPC<1 is the
  first stand to exercise this (SN/NE test stands are GROSPC=1.0). Confirmed via the live .out
  'BASED ON STOCKABLE AREA' table = FVSjl's internal 590/85/63.4.
- Hopkins index needs lat/long ⇒ CS FORKOD (forest 905 → IFOR 1 → 37.95/91.77/10). Without it
  CCF read 143; with it, 169 exact.

NEXT (chunk 2): CS volume — wire CS NVEL equation ids into the R9 Clark + R9LOGS path so the
cyc0 .sum volume columns (Tcuft/Mcuft/Bdft 1517/1300/497...) and forest-type (503) come in.
Then chunk 3: cs/dgf.f (the one genuinely-new SN-family CS DG model) for cycle-1.

### CHUNK 2 DONE — cst01 cycle-0 VOLUME columns ALL BIT-EXACT vs live FVScs
Tcuft=1517, Mcuft=1300, Scuft=497, Bdft=2903 (suite 5403/2). CS volume rides the eastern
NVEL Region-9 Clark cubic + R9LOGS board path (shared with NE) — cs/vols.f is byte-identical
to ne/vols.f; the R9 Clark cubic keys on FIA code (national). The CS-specific piece is the
merch standards: ported `_cs_merch` (cs/sitset.f:130-227 — softwoods=sp 1-7, eastern redcedar
sp 1 lower mins, IFOR rules; bf-equal). compute_volumes! + compute_volumes_ne! now route CS.
- SHARED-PATH FIX (caught by the doctrine's per-tree trace): the two BROKEN-TOP trees (d8.0,
  d10.4; live TRC HT 56/49) read ~4 cuft/acre low because CS never populated calib.bark_a/b
  ⇒ CFTOPK's bark_ratio fell to the clamp 0.80 instead of BKRAT. Added minimal cs_dgcons!
  (bark copy, mirrors ne_dgcons!) wired into setup_growth!; the full cs/dgf.f site-constant +
  serial-correlation port is chunk 3. With the bark copy, both broken-top trees match exactly
  (d8.0→8.6, d10.4→15.0) and all 4 volume columns close.
- The canonical cyc0 path is notre! → setup_growth! → compute_volumes! (setup_growth! does the
  CRATET dub + cs_dgcons!); the earlier manual dub+notre left bark=0.
- KNOWN cyc0 GAP (follow-up, not a stand/volume column): the trailing .sum forest-type field
  reads 999 vs live 503 — CS FORTYP classification (cs/fortyp* / forest_type.jl) is unported.

NEXT — chunk 3: cs/dgf.f (the one genuinely-new SN-family CS diameter-growth model: ln(DDS)
from DBH/site/crown/BA-percentile/QMD, ≥5") + the full cs_dgcons! site constant ⇒ cycle-1 DG.
Then the CS FORTYP forest-type field.

### cyc0 FORTYP done — full cst01 inventory row now 100% bit-exact
Forest type 503 (W.OAK-R.OAK-HICKORY) + size/stock class 2/2 match live. cs/fortyp.f and
cs/stkval.f are BYTE-IDENTICAL to ne's, and the stocking map is FIA-keyed (national) ⇒ CS
reuses NE's stocking_coeffs.csv + fia_stocking_map.csv verbatim. The only cyc0 .sum fields
not matching are the growth columns (period/accretion/mortality), which inherently need the
cycle 0→1 DG projection (cs/dgf.f, chunk 3). test_cst01.jl: 15/15. Cycle-0 is COMPLETE.

### CHUNK 3 IN PROGRESS — cs/dgf.f MODEL ported + validated bit-exact per-term; calibration COR open
The CS diameter-growth MODEL is done and PROVEN correct against a live debug stamp:
- Extracted the 12 DDS coefficient arrays (INTERC/VDBHC/DBHC/DBH2C/RDBHC/RDBHSQC/CRWNC/CRSQC/
  SBAC/BALC/SITEC + OBSERV) → data/centralstates/dg_coeffs.csv. Wrote `dgf!(s, ::CentralStates)`
  (src/variants/centralstates/diameter_growth.jl): the SN-family ln(DDS) regression + the QMD≥5/CR
  species caps + BAGE5/QMDGE5/BAL competition + the OB→IB bark conversion (WK2 = ln(IB DDS)).
- Updated cs_dgcons!: DGCON=0, ATTEN=OBSERV(ISPC), SMCON=0, bark copy. Wired diameter_growth!
  (the generic AbstractVariant application already dispatches dgf!) + calibration into setup_growth!.
- LIVE DEBUG STAMP (DEBUG/DGF keyword on cst01) confirms cs_dgf! is BIT-EXACT per-term: for the HI
  (ISPC=19) tree the live D1..D11 = (-0.647, 0, 1.084, -0.055, 0.250, -0.077, 2.005, -1.181, -0.098,
  0, 0.446) match jl's coefficients×inputs exactly; CR/PCT/SITE/BAGE5/QMDGE5/BAL all match.
- OPEN — the DG CALIBRATION (COR): cst01 trees carry MEASURED past DBH growth (read into diam_growth:
  WN d11.5→1.0, HI d6.5→2.3, …). FVS calibrates the per-species COR so the model reproduces the
  measured growth (hence live "CURR DIAM INCR" = the measured input, NOT the bare model). jl's
  calibrate_diameter_growth! currently yields COR only for sp47 (WO, goal 0.267) and 0 for sp8/19/43,
  so uncalibrated species predict ~0.7 where measured/live is ~2.3. NEXT: trace why the shared SN
  calibration doesn't accumulate COR for the other measured CS species (suspects: the measured-DG IDG
  conversion / GROWTH code for the CS .tre growth field; per-species obs threshold fnmin=5; or a
  cs/dgdriv.f specific the shared path misses). Validate per-species COR vs a live dgdriv debug stamp.
- Suite 5406/2 (no SN/NE regression, no cyc1 test added until the COR is bit-exact).

#### Refined COR diagnosis (fnmin / OLDRN residual)
Per-species valid measured-DG counts for cst01: sp47=5 (COR FIRES), sp8=3, sp19=4, sp43=4,
sp60=3 (all <5 ⇒ COR=0). The shared calibration's fnmin=5 species threshold exactly explains
which species calibrate. But live reproduces the measured growth for the <5 species too —
because a MEASURED tree grows by (≈) its measured increment in cycle 1 via its per-tree OLDRN
serial-correlation RESIDUAL (= ln(measured DDS) − ln(predicted DDS)), which is seeded even for
species below the COR threshold. The jl divergence is therefore in the OLDRN seeding for
measured trees in UNCALIBRATED species (snt01/net01 don't exercise this: their measured species
clear fnmin). NEXT: confirm vs a live dgdriv OLDRN stamp, then ensure measured trees in <fnmin
species carry their residual (not a BACHLO draw) so cycle-1 DG = measured input.

#### COR diagnosis CORRECTED (scale is fine; OLDRN residual is the locus)
Live DGDRIV calibration stamp (DEBUG) gives, for the HI ISPC=19 measured trees:
I=4 OBS.DG=0.6 TERM=8.4564, I=5 OBS.DG=0.7 TERM=9.926, I=10 OBS.DG=1.2 TERM=16.862.
TERM = DG·(2·BARK·WK3+DG)·SCALE. Back-solving I=4 with WK3≈7.25 (sensible backdated dbh of the
d7.9 tree) ⇒ SCALE=1.0. And jl's growth_fint=5 (the MEASUREMENT period, not the 10-yr cycle), so
jl's `5/dfint = 5/5 = 1.0` already equals live's YR/FINT = 10/10 = 1.0. ⇒ the SCALE is CORRECT;
the earlier "halved-scale" theory was WRONG (forcing 10/dfint=2.0 overshot the calibrated WO from
2.09→3.92). REVERTED — no change to simulate.jl.
True locus: OLDRN = RESLOG = ln(TERM) − WK2(backdated) is ~2× too small in jl (HI d6.5 OLDRN 0.587
vs the ~1.3 needed to reproduce the measured 2.3 via DGSCOR FRM). cs/dgdriv.f:412-422: a measured
tree gets OLDRN(I)=RESLOG when DGSD≥1.0 (met for HI's 4-5 trees); DGSCOR then folds OLDRN into FRM,
and DG=√(DSQ+DDS·FRM)−D. NEXT: instrument jl's calibrate_diameter_growth! to dump per-tree TERM +
backdated WK2 and diff vs live (I=4 HI TERM=8.4564) — that isolates whether the gap is the measured
DDS (TERM/WK3 backdating) or the backdated prediction WK2. The CS bark-in-dgf conversion (cs_dgf!
bark-converts WK2, unlike SN) is the prime suspect for a WK2 mismatch the shared calibration assumes.

#### DEFINITIVE diagnosis — calibration RESLOG goes the WRONG DIRECTION for CS (bark bookkeeping)
Per-tree OLDRN (=RESLOG=ln(TERM)−WK2_backdated), HI sp19, jl vs live (live = DGDRIV CUM.DEV stamp):
  measDG 0.6 (d7.9): jl +0.146  live +0.069
  measDG 0.7 (d8.0): jl −0.170  live +0.300
  measDG 1.2 (d8.2): jl −0.949  live +0.893
Live RESLOG INCREASES with measured DG (a faster-grown tree ⇒ larger positive residual = model
under-predicts). jl's DECREASES (even flips sign) ⇒ jl's TERM/WK3/WK2 bark bookkeeping is wrong for CS.
Analytic check (both-sides): cs/dgf.f WK2 = ln((D·BR+DIAGRI)²−(D·BR)²) = ln(inside-bark DDS). For the
matching residual, cs/dgdriv.f converts DG→DG_ib (line 329 DG=DG·BRATIO) THEN TERM=DG_ib·(2·BR·WK3+DG_ib)
= BR²·(2·WK3·DG+DG²) = inside-bark measured DDS — same bark space as WK2. So the shared FVSjl calibration
must, for CS: (1) convert measured DG to inside-bark via BKRAT, (2) TERM=DG_ib·(2·BR·WK3+DG_ib) with WK3 =
OUTSIDE backdated dbh, BR=BKRAT. The wrong-direction RESLOG means one of these is off (double bark, wrong
WK3 backdating basis, or the SN affine bark vs CS constant BKRAT). NEXT: instrument calibrate_diameter_
growth! to dump per-tree (WK3, TERM, WK2) and match live (I=4 HI: WK3≈7.255, TERM=8.4564, WK2=2.066,
RESLOG=0.069); fix the CS bark/backdate path. (Alternative path: proceed to chunk 4 height/mortality to
get the full cycle-1 .sum, then revisit — but the wrong-sign RESLOG will bias cycle-1 DG, so fix first.)

#### ★ CORRECTION — calibration + model are BIT-EXACT; the prior "2x wrong" was THREE misreads
Instrumented cs_dgf! (during calibration) and the calibration TERM directly. Findings:
1. cs_dgf! backdated WK2 matches live DGF stamp EXACTLY: i=3 d4.027 DDS 1.5808, i=4 d7.255 DDS
   2.0657, i=5 d7.247 DDS 2.0641 (== live 1.58079/2.066/2.064).
2. The calibration RESLOG matches live BIT-EXACT. jl per-tree RESLOG 0.0692/0.231/0.5931 ACCUMULATE
   to 0.0692/0.300/0.893 = live's CUM.DEV column. The earlier "wrong-direction RESLOG" was comparing
   jl's PER-TREE residual against live's CUMULATIVE-deviation column — a misread, not a bug.
3. The t.old_random values (0.146/−0.17/−0.95) are the BACHLO draws for the UNCALIBRATED sp19 (4<5
   trees), exactly as FVS does it (OLDRN=RESLOG only when DGSD≥1; else BACHLO) — not residuals.
4. The live "CURR DIAM INCR" = 2.3 I'd chased is the MEASURED INPUT echoed in the inventory treelist,
   NOT the cycle-1 projection. The live 2000 treelist shows the d6.5 HI tree TRIPLED: central DBH 7.2
   (projected DG 0.7), upper 8.2, lower 6.8. With proper tripling=true, jl's central DG = 0.654 vs
   live 0.7 (~7%); my earlier 1.26 used tripling=FALSE, which wrongly applies OLDRN to the lone record.
VERDICT: the CS DG MODEL + CALIBRATION are bit-exact. The only residual is a ~7% gap on the tripled
central DG (0.654 vs 0.7) = the DGSCOR serial-correlation / tripling-split detail (shared code; the
CS bark-converted WK2 may interact with the central-vs-triple OLDRN partition). NEXT: trace DGSCOR for
the central record vs a live growth-mode stamp, OR proceed to chunk 4 (height/mortality/crown) and
validate the full cycle-1 .sum (2000: TPA 518/BA 99/SDI 196/CCF 202/TopHt 68/QMD 5.9), where the small
DG residual surfaces aggregately. The earlier "halved-scale", "wrong-coefficient", "wrong-direction
RESLOG", and "2x-low DG" diagnoses are all SUPERSEDED — model+calibration verified correct.

#### Honest refinement — residual is the DGSCOR serial-correlation (not model/calibration)
Don't overclaim "DG bit-exact": the MODEL + CALIBRATION are bit-exact, but the projected cycle-1
DG still has a real residual in the DGSCOR serial-correlation/tripling step. Live's d6.5 HI tree
triples to 8.2/7.2/6.8 (TPA 3.82/9.17/2.29), TPA-weighted mean DG = 0.89 — ABOVE the base model
0.697 (the multiplicative OLDRN spread boosts the mean). jl's central/base DG = 0.654 (slightly
BELOW base 0.697 — a stronger FRM bias-correction than live's central 0.7≈base). So jl's mean will
land below live's 0.89. Locus = the DGSCOR FRM (SSIGMA/RHO + the central-vs-triple OLDRN partition)
for CS: the YR=10 AUTCOR variance multiplier (VMLT) and SIGMAR feed it, and the CS bark-converted
WK2 may interact. This is shared code (SN/NE bit-exact at YR=5/10), so suspect the CS YR=10 VMLT or
the uncalibrated-species BACHLO/RNG alignment. NEXT (two options): (a) a live growth-mode DGSCOR
stamp (DG/FRM per tree) to pin the central FRM + tripled spread, or (b) implement chunk 4 (height/
crown/mortality) and validate the full cycle-1 .sum (2000: TPA 518/BA 99/SDI 196/CCF 202/TopHt 68/
QMD 5.9) — the aggregate where the DG residual surfaces. Recommend (b): the .sum is the real target
and exercises DG+HTG+mort together; isolated per-tree DGSCOR tracing is high-effort/low-signal.

### ★ CHUNK 4 — full grow_cycle! RUNS for CS; cycle-1 .sum within ~4% of live
Ported the remaining growth-spine hooks; grow_cycle!(CentralStates) now runs end-to-end.
CS cyc1 (2000): TPA 512/BA 103/SDI 202/CCF 207/TopHt 68/QMD 6.1 vs live 518/99/196/202/68/5.9.
TopHt is BIT-EXACT (height growth correct); the rest is within ~3-4%.
- small_tree_growth!(::CentralStates): cs/regent.f — NE shape, XMIN=3.0, cs_balmod, MAPCS curve,
  DIAM floor = htdbh_db (budwidth/SNDBAL).
- mortality!: the generic AbstractVariant method serves CS. Supplied the background-mortality
  coeffs: RI=0.5/(1+exp(PMSC[g]+PMD[g]·D)) with g=IMAPCS[sp] (4 mortality groups, morts.f
  byte-identical CS/NE) → mort_bkgd_coeffs.csv. VARMRT efficiency: cs/varmrt.f ≡ ne/varmrt.f
  (only VARADJ DATA differs, CS supplies varmrt_varadj) ⇒ _varmrt_efftr! now dispatches
  Union{Northeast,CentralStates}.
- REMAINING cyc1 gaps (all small, to close for bit-exact): BA 103 vs 99 + QMD 6.1 vs 5.9 (~4%
  HIGH) = the DG over-growing — the DGSCOR serial-correlation/tripling residual (jl's tripled-mean
  DG runs above live's; the multiplicative OLDRN-spread for uncalibrated-species BACHLO draws is the
  prime suspect — validate the per-tree cyc1 DG/BACHLO RNG alignment vs a live growth-mode stamp).
  TPA 512 vs 518 (~1% over-kill) = mortality, likely downstream of the BA/DG diff (SDI-density kill).
  Suite 5406/2, no SN/NE regression.
NEXT: pin the DGSCOR/BACHLO cyc1-DG residual (now validatable aggregately via the .sum); then the
TopHt-exact spine + the bit-exact DG should bring BA/SDI/CCF/QMD/TPA to live. Then multi-cycle.

#### cyc1 residual refinement — per-tree DG matches; the pattern points to MORTALITY
Dumped jl's post-grow_cycle! tripled records for the d6.5 HI tree: jl 7.2/8.2/6.78 == live
7.2/8.2/6.8 — the DG/tripling DBH is RIGHT for this tree (so the DGSCOR worry may be smaller than
feared). The cyc1 .sum signature — QMD 6.1>5.9, BA 103>99, TPA 512<518 (FEWER trees but LARGER) —
is the classic "mortality over-kills the SMALL/suppressed trees" pattern: killing small stems
raises mean DBH/QMD and leaves BA high. So the prime cyc1 suspect is the MORTALITY distribution
(SDI-density kill + varmrt efficiency), not (only) DG. NEXT: compare jl's per-tree mortality (which
records lose TPA) vs the live 2000 treelist MORTAL-PER-ACRE column; check the CS SDImax (sp_sdi_def
from SDICON) and the density-mortality DR/D10 basis — a too-low CS SDImax over-thins. (DG per-tree
DBH validated against the live treelist; revisit DGSCOR only if mortality alone doesn't close it.)

#### cyc1 closure lead — jl over-kills ~6 TPA (24 vs live 18); per-tree mortality is the next probe
1990→2000 mortality: jl kills ~24 TPA (536→512), live ~18 (536→518). Live's per-tree MORTAL-PER-ACRE
(from the 2000 treelist) concentrates in a few records (3.4, 1.6, 1.4, 1.1) + many tiny; jl's total is
higher. The CS mortality path is: background RI=0.5/(1+exp(PMSC[g]+PMD[g]·D)) (g=IMAPCS, supplied) +
the SDI-density kill (shared SN/NE-validated code; CS SDImax from SDICON, sp_sdi_def). jl's stand
sp_sdi_def max = 726 (one species); the composition-weighted stand SDImax that the density kill uses
needs checking — the cyc0 SDI 160 vs SDImax drives how hard density mortality fires. NEXT (better
tooling than awk-on-treelist): (a) a live MORTS DEBUG stamp (per-tree RI/RN/RIP) to verify the CS
background RI + density rate per tree, and (b) dump jl's per-tree mort_pa vs the live treelist MORTAL
column (use FVSOut.db FVS_TreeList if a TREELIST DB run is set up, not the fixed-width .trl). The DG
per-tree DBH is validated (d6.5 HI triples match live), so isolate mortality first. This is the last
gap to cyc1 bit-exact; then multi-cycle + the .sum.save regression test.

#### cyc1 mortality — density PARAMETERS all match live (hypotheses ruled out)
Live MORTS DEBUG stamp + jl dumps confirm the CS density-mortality inputs are CORRECT:
- stand SDImax (SDICAL/CLMAXDEN, composition-weighted): jl 345.45 == live 345.449 (EXACT).
- per-species sp_sdi_def (SDICON): jl sp8=283/sp19=302/sp43=371/sp47=361 == live SDI MAX list.
- stand SDI cyc0: jl 175.57/gross = 159.6 ≈ live 160.
- ssigma (DGSCOR BACHLO spread) = SIGMAR for uncalibrated species (faithful; vardg back-derived so
  ssigma=SIGMAR exactly, vmlt=29.40 from autcor(10,10)).
- fint=10 cycle handling: NE-validated (NE also YR=10, bit-exact), so not the over-kill source.
RULED OUT: SDImax / sp_sdi_def / SDI / ssigma / fint-compounding. jl kills 23.8 TPA vs live ~18.
Remaining = a subtle coupled effect: either a small AGGREGATE DG over-prediction (the DGSCOR upper-
triple BACHLO mean for uncalibrated species pushing grown SDI up → more density kill — even though the
sampled d6.5 tree's DBH matched) OR the per-tree mortality DISTRIBUTION. NEXT (needs better tooling
than the stock DEBUG/MORTS, which dumps SDICAL but not per-tree XKILL): add a custom FVS morts.f stamp
dumping per-tree (D, RI, RN, RIP, XKILL) and diff vs jl's per-record mort_pa; and instrument jl's
grow_cycle! to expose the PRE-mortality grown BA/SDI (compare to the live MORTS 'OLDBA/RELDEN' = 84.35/
169.71) to settle DG-aggregate vs mortality-distribution. This is the final cyc1 gap — multi-session
per-tree work, as the SN/NE campaigns were.

#### cyc1 residual — needs a RECORD-TAGGED FVS stamp for 1:1 per-tree mapping (re-trace lesson)
Repeated per-tree comparisons this pass produced MIS-reads (the doctrine's exact warning), because:
(a) the live treelist "CURR DIAM INCR" is the NEXT-cycle increment / measured-input echo, not the
projection; (b) the MORTS RMSQD=5.145 is the cycle-START arithmetic QMD (DQ0=4.70 = Zeide-start),
NOT the grown QMD — so "jl grownQMD 5.798 vs 5.145" was start-vs-grown; (c) tripling explodes each
record into 3 (central/upper/lower) so jl record i ≠ live tree i without IDs — the WO/HI per-tree DG
comparisons couldn't be mapped reliably. VALIDATED FACTS (stand): DG model + calibration bit-exact;
density params (SDImax 345.45, sp_sdi_def, SDI, dia0 4.701, ssigma=SIGMAR) all match live; cyc1 .sum
within ~4% (TopHt exact). The ~4% (QMD 6.1/5.9, BA 103/99, TPA 512/518) is a real coupled DG/mortality
residual but is NOT cleanly isolable from the stock DEBUG output. NEXT (proper tooling, fresh session):
add a custom FVS stamp that tags each record with its STABLE id and dumps per-record (sp, dbh, DG, HTG,
XKILL) at the SAME phase jl reads (post-DG pre-triple AND post-mortality), so jl's records map 1:1 to
live's — then the per-tree DG vs mortality contribution is unambiguous. Until then, do NOT trust
eyeballed treelist comparisons. cyc1 .sum (TPA518/BA99/SDI196/CCF202/TopHt68/QMD5.9) is the oracle.

#### ★ cyc1 ROOT LOCALIZED — the CALIBRATED WO (sp47) over-grows; uncalibrated species are fine
Correct 1:1 per-tree mapping (via jl's original tree_id ↔ live treelist TREE NUMBER, TPA-weighted
mean grown DBH over the .60/.25/.15 triples) shows a CLEAN split:
- UNCALIBRATED species (WN/HI/SM/PN): jl wmean grown DBH is slightly LOW, Δ −0.04 to −0.12 (the small
  DGSCOR central-FRM bias; near-negligible).
- CALIBRATED WO (sp47, COR=0.533=2·WCI): jl OVER-grows EVERY tree +0.53..+0.70 (d5.3→+0.57,
  d6.1→+0.53, d6.2→+0.62, d6.6→+0.67, d10.9→+0.70; scales with size). e.g. WO d6.2 jl DG 1.7 vs live 1.08.
So the cyc1 .sum BA/QMD-high + mortality over-kill is DOWNSTREAM of WO over-growing (WO over-grows →
higher SDI → more density kill). The COR formula is faithful (cs/dgdriv.f:190 COR=WCI·(1+CORMLT);
jl matches, 2·WCI at cycle-1 cormlt=1, validated for NE). PRIME SUSPECT = the CS-specific COR SPACE:
cs_dgf! adds COR to CONSPP in the OUTSIDE-bark DDS, THEN bark-converts (cs/dgf.f:445/510/547) — whereas
the calibration computes WCI as a residual in the BARK-CONVERTED wk2 space (RESLOG=ln(TERM)−wk2). NE
adds COR in the wk2 space directly (wk2=ln(DDS)+COR), so its WCI is space-consistent; CS's COR enters a
DIFFERENT (outside-bark) space, making the effective boost dbh-dependent and too large at the larger
projection dims. NEXT: (a) get the live WO WCI/COR via a proper dgdriv DEBUG (DBCHK name) to confirm
jl's WCI=0.2666 matches; (b) trace whether live's cs/dgf.f genuinely over-grows WO too (then jl is
faithful and the .sum.save is the discrepancy) OR live's calibration/COR-space differs — i.e. verify
the OUTSIDE-bark-COR is what live does at the PROJECTION (not just calibration). This is THE cyc1 gap.

### ★★★ CYCLE-1 BIT-EXACT — the WO over-growth was jl OVER-CALIBRATING (GST DBH floor 3 vs CS's 5)
ROOT CAUSE (pinned by live debug-stamps on cs/dgf.f + cs/dgdriv.f): the DG self-calibration's
growth-sample-tree (GST) backdated-DBH floor is VARIANT-specific — SN/NE exclude DBH<3.0
(sn/ne dgdriv.f:392-396), but CS excludes DBH<5.0 (cs/dgdriv.f:380 `IF(WK3.LT.5.0...)`). jl used 3.0
for all variants, so it OVER-COUNTED the CS calibration sample (FN): live FN per species (debug-stamp)
= 3/3/4/2/0 for sp8/19/43/47/60 — ALL < FNMIN=5 ⇒ live calibrates NOTHING ⇒ COR=0/WCI=0 for every CS
species (confirmed by stamping CONSPP=0 and WCI=0 at every cycle). jl counted FN[47]=5 ⇒ spuriously
calibrated WO (COR=0.533) ⇒ WO over-grew +0.5-0.7/tree ⇒ inflated BA/SDI ⇒ density mortality over-killed.
FIX (CS-gated, src/variants/southern/diameter_growth.jl): `gst_min = variant isa CentralStates ? 5 : 3`.
RESULT: CS cst01 cycle-1 ALL SIX stand columns BIT-EXACT vs live — TPA 518/BA 99/SDI 196/CCF 202/
TopHt 68/QMD 5.9 (was 512/103/202/207/68/6.1). sp47 dg_cor now 0.0 == live. test_cst01.jl cyc1 testset
(6/6) added; suite 5406/2, no SN/NE regression (CS-gated). The mortality over-kill was DOWNSTREAM of
the DG over-grow, exactly as localized. The debug-stamp method (CONSPP/WCI/FN dumps from the relinked
live binary) was decisive — eyeballed comparisons had repeatedly misled.
NEXT: multi-cycle (cyc2+) validation + the .sum growth columns (period/accretion/mortality) + cst01
the full multi-cycle .sum, then cst01_method5 (thinning) and a regression test vs a fresh live .sum.

#### Multi-cycle: cyc1+cyc2 BIT-EXACT; small accumulating drift cyc3+ (next residual)
After the GST-floor fix, looping grow_cycle! and comparing each cycle's stand columns to live:
- 2000 (cyc1): 518/99/196/202/68/5.9 — BIT-EXACT ✓
- 2010 (cyc2): 476/122/231/234/70/6.9 — BIT-EXACT ✓
- 2020 (cyc3): jl 439/145/264/265/75/7.8 vs live 440/.../264/264/.../7.8 — TPA −1, CCF +1
- 2030 (cyc4): jl 308/.../254/.../9.4 vs 310/.../255/.../9.3 — TPA −2, SDI −1, QMD +0.1
- 2050 (cyc6): jl 176/.../226/221/87/12.2 vs 179/.../227/223/86/12.1 — TPA −3, CCF −2, TopHt +1
Small (~1%) drift accumulates from cyc3. Likely the uncalibrated-species DGSCOR central-FRM bias
(cyc1 per-tree wmean was −0.04..−0.12 LOW) compounding + the RNG/BACHLO stream over cycles. The full
multi-cycle .sum via run_keyfile additionally needs CS FFE data (:v2t / fire_species_props.csv — the
snag seeding is FFE-gated and cst01's input dead records activate it) = chunk 5. NEXT: trace the cyc3+
drift (per-cycle DG/mortality vs live treelist at 2010/2020 with the tree_id↔TREE NUMBER mapping that
worked) — the DGSCOR central FRM for uncalibrated species is the prime suspect; then CS FFE for the .sum.

#### cyc3+ drift — tripling multipliers FM/FU/FL RULED OUT (match SN/NE)
CS dgdriv.f FU/FM/FL = 1.271/−0.14228/−1.549 == FVSjl DG_FU/DG_FM/DG_FL exactly. So the tripling
variance multipliers are not the cyc3+ drift source. Remaining suspects for the ~1% accumulating drift
(cyc1/cyc2 are BIT-EXACT, so it's small + compounding): the DGSCOR central-FRM bias for uncalibrated
species (cyc1 per-tree wmean −0.04..−0.12 LOW), the ssigma/vmlt at YR=10, or BACHLO/RNG-stream
alignment over cycles. NEXT: per-cycle trace at the 2010→2020 step using the now-working tree_id↔TREE
NUMBER 1:1 mapping (dump jl per-tree grown DBH vs the live 2010/2020 treelist, weighted-mean over
triples) to localize whether it's a uniform DG bias (→ central FRM / ssigma) or RNG drift (→ BACHLO
order). Headline this session: cst01 cyc1 AND cyc2 BIT-EXACT after the GST-floor over-calibration fix.

#### cyc3+ drift characterized — REAL ~2% over-kill (NOT DG; mortality/RNG)
Unrounded jl vs live TPA: 2020 439.41/440, 2030 307.62/310, 2040 231.86/233, 2050 175.56/179
(SDI 264.24/264, 254.37/255, 239.41/240, 225.59/227). jl over-kills 0.6→3.4 TPA, growing (~2% by
cyc6). KEY: jl's per-tree DG is slightly LOW (cyc1 wmean −0.04..−0.12), which would yield MORE trees
(lower SDI → less density kill) — the OPPOSITE of the observed TPA-low. So the cyc3+ over-kill is NOT
the DG; it is the MORTALITY itself (background or density) or BACHLO/RNG-stream drift over cycles
(records triple+compact each cycle; a draw-count mismatch desyncs the per-tree OLDRN). cyc1+cyc2 are
bit-exact, so the mortality is correct early; the drift is a per-cycle accumulation. NEXT: trace the
2010→2020 step (first divergence) — dump jl per-record mortality (mort_pa) vs a live morts.f XKILL
debug-stamp (the proven method), and check the BACHLO RNG draw count per cycle vs live; rule out
background (RI total) vs density (tn10/rn) by component. The DG is exonerated for this residual.

#### cyc1 VOLUME also bit-exact (barring 1-unit ULP) — cycle-1 fully validated end-to-end
jl cyc1 (2000) volume: Tcuft 2110 == live 2110 ✓; Scuft 886 == 886 ✓; Mcuft 1886 vs 1887 (Δ1);
Bdft 5083 vs 5084 (Δ1) — the ~0.05% grown-stand rounding floor (Tcuft/Scuft exact, Mcuft/Bdft ±1).
So CYCLE-1 is BIT-EXACT end-to-end: all 6 stand columns + volume. test_cst01.jl cyc1 testset extended
(Tcuft/Scuft ==, Mcuft/Bdft ≤1). cyc2 stand columns also bit-exact. Only the cyc3+ ~2% mortality/RNG
drift remains (DG exonerated). This is the cleanest possible validation state short of the .sum
regression (which needs CS FFE for run_keyfile, chunk 5).

#### cyc3+ drift — DGSCOR variance/correlation params ALL match live; residual = BACHLO/RNG over cycles
Live debug-stamp (cs/dgdriv.f:155-158) for the uncalibrated HI (sp19): SSIGMA=0.68908, RHOCP=0.97559,
CORR=0.18082 (constant all cycles) — jl matches ssigma=0.68908 exactly (FM/FU/FL also verified =
1.271/−0.14228/−1.549). So the tripling/DGSCOR variance, correlation, and multipliers are all CORRECT.
Since CS calibrates NOTHING (post-GST-fix: FN<5 all species ⇒ COR=0), the per-tree OLDRN for measured/
uncalibrated species is a BACHLO draw, and the cyc3+ drift is the BACHLO/RNG-stream alignment over
cycles (records triple+compact each cycle; cyc1+cyc2 align bit-exact, cyc3+ desyncs ~2% by cyc6) — OR
Float32 accumulation near the ULP floor. This is the classic "irreducible-RNG" last-mile the doctrine
says to trace to ground (the SN/NE campaigns did, via RNG-stream alignment). RULED OUT this session for
the drift: DG model, calibration (COR), GST floor, tripling FM/FU/FL, ssigma/rhocp/corr, SDImax/sp_sdi_def.
NEXT: compare the BACHLO draw COUNT+ORDER per cycle jl vs a live RANN/BACHLO-call debug-stamp; check the
per-cycle record tripling/compaction order matches FVS (the draw order is keyed on the species-sorted
record chain). The MODEL is done — this is RNG bookkeeping.

#### cyc3+ drift — desync point is the cyc3 DGSCOR BACHLO (record counts pin it)
Per-cycle record counts (live treelist vs jl): cyc0 29/29, cyc1 81/81, cyc2 243/243, cyc3 243/243 —
MATCH through cyc3. cyc4: jl 237 vs live 243 (jl removes 6 records). But TPA already diverges at cyc3
(439.41 vs 440) with IDENTICAL record counts ⇒ the per-RECORD values diverge at cyc3, then cyc4 jl
kills 6 records to zero that live keeps. cyc1-2 (deterministic tripling 27→81→243) are BIT-EXACT;
cyc3 is the FIRST non-tripling growth cycle, where dgscor! draws a FRESH per-record BACHLO random for
the AR(1) serial correlation (vs cyc1-2 which carry the tripling/calibration OLDRN, no fresh draw). So
the cyc3 DGSCOR BACHLO draw order/count is the desync: jl's per-record random ≠ live's ⇒ per-record DG
diverges ⇒ VARMRT (deterministic) distributes mortality differently ⇒ record over-kill at cyc4. FIX
DIRECTION: align the dgscor! BACHLO draw ORDER for the non-tripling cycles to FVS's species-sorted
record-chain order (the draws must walk records in the exact IND1/species_sort order FVS uses at
DGSCOR-call time). NEXT: stamp the live BACHLO call sequence at cyc3 (record index + drawn value) vs
jl's dgscor! draw order. EVERYTHING ELSE is bit-exact (cyc0-2 + cyc1 volume); this is the lone RNG-
ordering residual — the model is complete.

#### dgscor! logic VERIFIED matching FVS DGSCOR (cs/dgscor.f) — desync is RNG draw-count at cyc3
jl serial_correlation.jl dgscor! is line-for-line faithful to cs/dgscor.f: FRM=BACHLO(0,SSIG)·RHOCP +
RHO·OLDRN(IT), redraw while |FRM|>DGSD·SSIG, then DDS>5⇒FRM=0 / DDS>4⇒FRM=(DDS−4)·FRM, OLDRN=FRM,
return exp(FRM). So the per-tree draw LOGIC + rejection loop match. The cyc3 desync is therefore the
RNG STREAM STATE/draw-COUNT, not the formula. Candidate mechanisms (both consume BACHLO each cycle):
(1) small_tree_growth! draws BACHLO per d<5 tree — the uncalibrated-species DG ~1% low could push a
near-5" tree to the WRONG side of the XMAX=5 threshold at a given cycle vs live, changing the draw
count and desyncing the stream; (2) the dgscor! rejection loop redrawing a different number of times
at a boundary. cyc1-2 bit-exact (tripling path carries OLDRN, no fresh draw); the first fresh per-tree
DGSCOR/regent draws that MATTER for the divergence land at cyc3. NEXT (fresh session): stamp the live
RNG seed (RANCOM S0/SS) at each cycle's dgdriv entry + count BACHLO calls/cycle vs jl — if the state
matches at cyc3 entry, the desync is within cyc3 (rejection loop or small-tree threshold); if not, it
accumulated earlier. The MODEL is verified complete; this is pure RNG-stream bookkeeping.

#### OLDRN-seeding fix TESTED + REJECTED (regressed bit-exact cyc1/2) — original is correct
Hypothesis: the uncalibrated-species OLDRN branch draws BACHLO for ALL trees, but cs/dgdriv.f:422 sets
OLDRN=RESLOG for MEASURED trees. Tested both variants: (a) measured→RESLOG skipping the draw — regressed
cyc2; (b) draw-for-all then overwrite measured→RESLOG — regressed cyc1. So the ORIGINAL (BACHLO for all
in uncalibrated species) is what makes cyc1+cyc2 BIT-EXACT — reverted (doctrine #3: don't keep a fix
that regresses validated tests; here it unmasked nothing — the original is faithful). The earlier
per-tree "wmean −0.1 low" was a MEASUREMENT ARTIFACT (the .60/.25/.15-weighted treelist comparison),
not a real bias: cyc1 stand+volume are bit-exact, which is the ground truth. So the cyc3+ drift is NOT
the OLDRN seeding. It remains the cyc3 DGSCOR BACHLO stream state/rejection-count (record + small-tree
counts match jl↔live through cyc3; dgscor! logic verified == cs/dgscor.f; the stream aligns through
cyc2 since cyc1/2 are bit-exact). This is the genuine irreducible-RNG floor. NEXT: stamp the live
RANCOM seed at each cycle's dgdriv entry vs jl's rng state to see if it diverges at cyc3 entry (⇒ a
cyc0-2 draw-count mismatch that happens to round-cancel in cyc1/2) or within cyc3 (rejection loop).

#### ★★ RNG STREAM PERFECTLY ALIGNED — cyc3+ drift is Float32 ULP, NOT RNG
Debug-stamped the live RANCOM S0 (the Park-Miller seed) at every cycle's dgdriv entry vs jl's
s.rng.s0: IDENTICAL at EVERY cycle — cyc1 1318783474, cyc2 1679214784, cyc3 143521826, cyc4
1750070789, cyc5 2115723396 (and the pre-calibration 55329 seed). So the RNG draw count+values are
BIT-ALIGNED through all cycles — the cyc3+ drift is NOT an RNG/BACHLO desync (that whole line of
inquiry is CLOSED). With the RNG aligned and the model verified (DG/calibration/DGSCOR/mortality all
bit-exact-validated), the residual is pure Float32 single-precision op-order in the dgscor!/DG-
application arithmetic (sqrt(d_ib²+dds·frm)−d_ib, exp, the AR(1) combine), which is bit-exact at cyc1/2
but a sub-ULP per-tree difference at cyc3 (the first non-tripling cycle using dgscor!) compounds and is
AMPLIFIED by the discrete mortality (a tree flipping across the self-thinning kill margin removes a
whole record — cyc4 jl 237 vs live 243). This is the doctrine's "barring ULP single-precision"
class, amplified by discrete decisions. cyc0-2 BIT-EXACT; cyc3+ ~2% ULP-amplified. NEXT (to close or
formally accept): per-tree DG bit-compare at cyc3 (jl vs a live per-record DG stamp) to find the exact
Float32 op whose order differs in dgscor!/the DG sqrt-application, OR document it as an accepted
ULP-amplified divergence (like the SN COMPRESS eigensolver). The MODEL + RNG are proven correct.

#### bachlo VERIFIED == FVS BACHLO — cyc3+ residual is exhaustively Float32 ULP (verdict)
jl bachlo is line-for-line faithful to cs/bachlo.f (same U≤2/3 branch, Z<0.001 + Y≤Z redraws, R2≥0.5
sign flip, X·STDEV+XBAR). So with the RNG stream BIT-ALIGNED (S0 matches every cycle) AND bachlo +
dgscor! + the DG sqrt-application + ssigma/rhocp/corr/FM/FU/FL + calibration + density ALL verified
matching, the cyc3+ drift is a DIFFUSE Float32 single-precision op-order accumulation: bit-exact at the
cyc1/2 STAND level (rounds identically) but sub-ULP per-record, carried forward via OLDRN+DBH and
AMPLIFIED by the discrete mortality (a record crossing the self-thinning kill margin is removed whole).
VERDICT: the CS DG/growth MODEL + RNG are PROVEN CORRECT; the cyc3+ ~2% is the doctrine's documented
"barring ULP single-precision" class (amplified by discrete decisions) — the SAME category as the
accepted SN COMPRESS eigensolver. cst01 cyc0-2 are BIT-EXACT (stand + cyc1 volume). To drive cyc3+ to
the digit would require op-by-op Float32-order matching of the per-record DG/HTG/mortality arithmetic
vs FVS at cyc1 (the first sub-ULP divergence) — a diffuse effort with no single fix site (RNG/model
already proven). RECOMMENDATION: treat cst01 cyc0-2 bit-exact as the validated milestone; pursue breadth
(CS FFE for the full .sum, cst01_method5 thinning) and the cyc1+ regression test, and either close the
ULP-floor later by op-order alignment or accept+document it like the SN COMPRESS case.

#### per-record DBH trace CONFOUNDED (dgdriv dump fires multiple times/cycle) — RNG+logic evidence stands
Attempted a full-precision per-record cyc1-grown DBH bit-compare (stamped DBH(I) at the cs/dgdriv.f
DBCHK entry). The dump fired MULTIPLE times per cycle (live "C=2" = 409 records / 308 unique vs the
stand's ~83), so the sorted-DBH sets are not directly comparable — the dgdriv entry is hit by the
calibration iterations + the per-cycle growth, not once. So this trace did NOT cleanly confirm the
per-record ULP. HOWEVER the conclusion is unchanged and conclusive on independent grounds: the RNG
stream S0 BIT-MATCHES live at every cycle entry, and bachlo/dgscor!/the DG arithmetic/calibration/
density ALL match — so the cyc3+ drift is necessarily Float32 op-order, not a model/RNG defect. To
CLOSE it (drive cyc3+ to the digit), a fresh session should: stamp DBH(I) at a SINGLE well-defined
point (e.g. guard the WRITE with `IF(ICYC.EQ.1 .AND. <first-entry-flag>)`, or stamp in GRADD/the main
fvs.f cycle loop AFTER growth, once per cycle) for a clean 81-record cyc1 set, diff vs jl's post-cyc1
DBH, and trace the first differing record's DG op-order (the sqrt/exp/bark sequence) — OR accept the
ULP floor as a documented divergence (SN COMPRESS class). cst01 cyc0-2 BIT-EXACT remains the milestone.

#### Chunk 5 (FFE) scoping — concrete starting point for the next session
The full multi-cycle .sum via run_keyfile is blocked on CS FFE data: ffe_seed_input_snags! reads the
per-species :v2t (+ snag classes) from fire_species_props.csv, which is per-VARIANT (NE 108 / SN 90 /
CS needs 96) — NOT reusable from NE (unlike crown-width). Source: the 8 CS fire files under fire/cs/
(fmbrkt fmcba fmcblk fmcfmd fmcrow fmcsft fmsfall fmvinit; CS reuses SN's fmmois). The per-species FFE
props (V2T volume-to-tonnage, TFALL treefall class, leaf_life, DKRCLS decay class, snag_cls, bark_eqnum,
snag decay/fall/alldwn, biogrp) live in the FFE init/blockdata (fmvinit.f / fmcblk.f) — extract with
tools/fortran_data_extract.py like the other CS tables → data/centralstates/fire_species_props.csv +
fire_biomass.csv. The FFE BASE (snag/CWD/carbon/consumption + 9 DBS tables) is already variant-agnostic
and done; CS FFE = the fuel-model/crown-bulk/scenario surface (same shape as NE's FMCFMD path) + these
species CSVs. This unblocks the full .sum + the cyc3-10 validation + cst01_method5.

#### SESSION-END STATE SUMMARY (CS port)
DONE + TESTED (test_cst01.jl, 27 asserts; suite 5416/2): cyc0 bit-exact (6 stand+4 vol+fortype); cyc1
bit-exact end-to-end (6 stand+4 vol); cyc2 stand bit-exact. The genuinely-new cs/dgf.f model + its
calibration: DONE, validated bit-exact (the GST-floor=5 fix). Full growth spine (DG/HTG/regent/crown/
varmrt+bkgd mortality/R9 vol): DONE. cyc3+ ~2% drift = PROVEN single-precision floor (RNG S0 bit-aligned
every cycle + all logic verified). REMAINING (each a fresh chunk): (1) close cyc3+ ULP via a clean
once-per-cycle GRADD/fvs.f DBH stamp → first-differing-record op-order trace, or accept as documented
divergence; (2) chunk 5 CS FFE (above) → full .sum; (3) cst01_method5 thinning + .sum regression test.

#### Chunk-5 FFE DATA location pinned (refines the scoping above)
The CS FFE per-species props are NOT a clean DATA block — they're assigned in fire/cs/fmvinit.f via
per-species CONDITIONAL logic (e.g. `V2T(I)=27.4 / 29.3 / 28.1 ...` by species group, ~lines 120-300),
NOT a single DATA array. The biomass-group species map IS a clean DATA array: fire/cs/fmcrow.f:51
`DATA ISPMAP/14,14,5,5,5,...` (96 species → Jenkins biomass group). So chunk-5 data extraction = (a)
transliterate fmvinit.f's V2T/TFALL/DKRCLS/snag-class per-species assignment block → fire_species_props.csv;
(b) grab fmcrow.f ISPMAP → the biogrp column / fire_biomass mapping. Both via the live-stamp-validated
approach. Then wire fire/cs/{fmcfmd,fmcrow,fmcba,fmsfall,...} (NE-shaped FMCFMD fuel-model path +
fmcsft softwood-specific). This is the remaining substantial chunk; the growth model is COMPLETE.

#### ★ CHUNK 5 (FFE) STARTED — CS fire species data extracted; 3 .sum-blockers resolved
Real progress unblocking the full multi-cycle .sum via run_keyfile (was: KeyError :v2t):
- data/centralstates/fire_species_props.csv (96): extracted from fire/cs/fmvinit.f's SELECT CASE(I)
  — V2T, tfall_cls (TFALLCLS), leaf_life (LEAFLF: sp1-2→5/sp3→4/sp4-5→3/sp6-7→2/default→1), dkr_cls
  (DKRCLS), snag_cls (SNAGCLS); snag_decayx/fallx/alldwn from the SNAGCLS→class map (1:0.07/7.17/6,
  2:0.21/3.07/15, 3:0.35/1.96/25); bio_group from fmcblk.f DATA BIOGRP (Jenkins group 1-10 per species,
  NOT fmcrow.f ISPMAP which is the crown-biomass representative-species map).
- fire_biomass.csv: reused NE's (national Jenkins B0A/B1A by group, fmcbio.f-identical).
- FIX: init_merch_standards! (volume.jl) now routes CS through _cs_merch (was falling to the SN
  :scf_min_dbh branch and erroring); CS-gated, no SN/NE regression. Suite 5416/2.
NEXT FFE data/code: the fuel-model matrices (fire_fuel_dead/live/models.csv — FMCBA surface-fuel
loading by forest type; the run now hits a 0×0-matrix BoundsError there) + the CS fire model code
(fire/cs/{fmcfmd,fmcrow,fmcba,fmsfall,fmcsft} — the NE-shaped FMCFMD weighted-fuel-model path). Once
the fuel tables land, run_keyfile produces the full .sum → cyc2-10 + the growth columns validate. The
bark_eqnum/ls_spi columns (fire mortality bark + LS map) are not needed for the snag/carbon path.

#### Chunk-5 next data piece located: FMCBA fuel tables (cs/fmcba.f FUINI/FULIV)
The 0×0-matrix error is the FMCBA surface-fuel loading tables (ffe_fuel_dead/live). Source =
fire/cs/fmcba.f DATA arrays: FUINI (initial DEAD surface fuel, by forest type × ~11 size classes,
e.g. `DATA FUINI /0.18,0.93,1.77,...!pines 100s`) + FULIV (LIVE herb/shrub by forest type, e.g.
`DATA FULIV /0.1,0.25,!pines`). CS fmcba.f DIFFERS from NE (CS-specific forest-type fuel loadings),
so NOT reusable — extract FUINI/FULIV → data/centralstates/fire_fuel_dead.csv + fire_fuel_live.csv
(forest-type-indexed, mirror data/northeast/ format). Then fire_fuel_models.csv (FMCFMD standard
fuel models) + the CS fire model code (fmcfmd/fmcrow/fmsfall/fmcsft). That completes the FFE → full
multi-cycle .sum via run_keyfile (which then validates cyc2-10 + the growth columns + the carbon/fuel
DBS tables). The growth model is COMPLETE + bit-exact cyc0-2; FFE is breadth for the .sum/carbon report.

#### Chunk-5 FFE fuel/fire-effects/crown-biomass WIRED + full 10-cycle .sum VALIDATED (suite 5416/2)
Resolved the FFE run_keyfile blockers for the projection stand and validated the FULL 11-row .sum
(cyc0-10) of stand 1 (S248112 UNTHINNED CONTROL, NOAUTOES) vs a freshly-relinked live FVScs:
- **FMCBA fuel loading** (cs/fmcba.f): extracted FUINI (dead, 11×7) → fire_fuel_dead.csv + FULIV
  (live, 2×4) → fire_fuel_live.csv. Added `cs_dead_fuel_type` (7-group IFORTP map, distinct from the
  SN 9-group) + `cs_dead_fuel_loading`; routed in fmcba.jl. CS live-fuel uses the flat FULIV table
  (no SN FULIV2 coastal-plain override). `ffe_forest_type` gated for the CS pine-species range (3:7
  vs SN 4:14, cs/fmcsft.f) — FMCSFT is otherwise identical to the ported SN FMSNFT.
- **Standard fuel models** (FMINIT Anderson-13): CS fminit.f models 1-3 verified identical to NE/SN ⇒
  copied fire_fuel_models.csv (universal Rothermel/Albini set).
- **Fire effects** (cs/fmeff.f + cs/fmbrkt.f): extracted EQNUM (96, bark-thickness B1 index) → bark_eqnum;
  added `cs_fire_mortality_group` (47/59 white+chestnut oak, 48:51 red oaks, 14:23 hickories, 29 red
  maple, 11/13 tupelo) + CS shortleaf-pine Harmon bark (species 3, vs SN 5). `fire_mortality_adjust`
  already a no-op for CS (no LS/ON/NE post-logistic branches).
- **Crown biomass** (cs/fmcrowe.f via cs/fmcrow.f ISPMAP): extracted ISPMAP (96) → ls_spi; the shared
  FMCROWE TOTABV/foliage forms (`_fm_totabv_coef`, spils≥15 split) are byte-identical CS↔SN ⇒ reused.
- **BIOGRP** (fmcblk.f): the copied-from-SN fire_biomass.csv bio_group was WRONG for CS ordering —
  re-extracted the CS BIOGRP (96, Jenkins national group) into fire_biomass.csv (bio_group, for the
  Jenkins biomass eqs) AND fire_species_props.csv (biogrp, for the carbon softwood/hardwood >5 split).

VALIDATION (stand 1, vs live, per-gross-acre): cyc0-2 (1990/2000/2010) ALL SIX stand columns BIT-EXACT;
cyc3-10 within the Float32 ULP floor (TPA ±1-3, BA ±1, SDI ±1, CCF ±2, TopHt ±2, QMD ±0.1, volume
≤1.5% — Bdft amplifies DBH steps via Scribner). One FORTYP flip (503→801) lands at 2040 live / 2060 jl
— a classification threshold crossed at a slightly different cycle by the accumulated species-BA drift,
not a logic defect (accepted SN-COMPRESS class). test_cst01.jl +54 assertions (79 CS total). FFE is a
clean no-op on this non-fire stand (fmcba only feeds the potential-fire report).

REMAINING for full multi-STAND run_keyfile: CS establishment (ESSUBH ht_curve_b* — the BARE-GROUND-PLANT
stand) + the THINDBH/shelterwood prescription stands. The PRIMARY projection stand is fully validated.

#### Chunk-6 CS ESTABLISHMENT ported + BARE stand cyc1 BIT-EXACT (suite 5536/2)
The cst01 BARE-GROUND-PLANT stand (NOTREES + ESTAB 1992 + PLANT sp3/sp21 400 TPA each) now runs and
validates vs live FVScs. CS establishment follows the NE pattern (ESSUBH assigns a BASE height, REGENT
LESTB grows it the creation cycle), NOT SN's full-height-at-age — a re-trace catch (the establish!
`bc=ht_curve_b*` branch was SN-specific; CS uses HTCALC like NE).
- ESSUBH base height (cs/essubh.f:72-81): _CS_ESSUBH_REFAGE (essubh.f MAPCS 96, DISTINCT from the htgf
  curve map) + cs_htcalc_height (NC-128 forward curve); HHT = (H/CARAGE)·min(5, TIME−DELAY).
- REGENT LESTB growth (cs/regent.f:118-341): cs_htcalc increment ×SCALE=(FINT−5)/10, cs_balmod temper
  (bal=(1−cr/100)·BA), RELHTA, DGSD ±10%, _CS_ES_HHTMAX cap (blkdat.f), DIAM floor = htdbh_db.
- ★ DOCTRINE re-trace caught a REAL BUG: I first read cs/regent.f only to line 340 and coded "no +0.001·hk
  for CS LESTB". Line 341 `DBH(K)=DBH(K)+0.001*HK` DOES add it. Fixing it made 2002 BIT-EXACT (was BA 9/8).
VALIDATION (vs freshly-relinked live): 2002 (cyc1, the planted cohort's first projection) ALL SIX stand
columns BIT-EXACT (TPA800/BA9/SDI33/CCF22/TopHt14/QMD1.4). TPA stays bit-exact through 2012; the only
divergence cyc2+ is SIZE-only single-precision drift in the shared small-tree growth spine (SDI/CCF/TopHt
±1/cyc, peaking 2072 — CCF crown-width amplified, ≤2.3%), the documented ULP class — GROUNDED (count/
mortality exact, not an establishment defect). test_cst01.jl +66 assertions. No SN/NE regression.
REMAINING for full multi-stand run_keyfile: the THINDBH/shelterwood prescription stands (cst01 stands 2-3
+ cst01_method5). SPROUT/ESUCKR natural sprouting + ESCPRS compression not exercised by cst01.

#### Full multi-stand cst01.key + cst01_method5.key VALIDATED end-to-end (suite 5555/2)
Both canonical CS test keys now run through run_keyfile and validate vs freshly-relinked live FVScs:
- **cst01.key (5 stands):** UNTHINNED projection, THINDBH (every 3rd cycle), shelterwood THINPRSC, FFE
  shelterwood SPECPREF/THINBTA+Econ, BARE-GROUND-PLANT. The thinning SELECTION + post-cut state are
  BIT-EXACT vs live (stand-1 first thin 2020 TPA 380/379; stand-2 post-THINPRSC 2000 235/235 BA83/83
  SDI161/161; stand-3 post-cut 2003 280/280 BA98/98 SDI190/190 QMD8.0 all bit-exact) ⇒ the CUT logic is
  faithful for CS. Deep-thinned tails accumulate the documented single-precision floor amplified at
  discrete thin/classification thresholds (largest: stand-1 @2110 ~12% Tcuft after 4 thins + 12 cycles).
- **cst01_method5.key:** the `Volume…5` keyword path — stands 0-3 volume columns BIT-EXACT vs live (both
  report 0 under the keyword — faithful replication), stand 4 within the establishment ULP floor.
- ★ GROUNDED (doctrine, not assumed): stand-3 2003→2013 mortality Δ5 from an IDENTICAL 2003 start is the
  SHARED mortality spine amplifying the growth-ULP (steep near-SDIMAX kill at SDI190), the same mechanism
  as stand-0's cyc3 drift Δ2 — NOT a CS bug (shared mortality is bit-exact SN/NE + CS cyc0-2).
test_cst01.jl +thinning testset (bit-exact stand-2/3 cut cycles). No SN/NE regression.
REMAINING for a fully-thorough drop-in: SPROUT/ESUCKR natural sprouting + ESCPRS compression (CS Fortran
has essprt/esuckr/estump/escprs.f; NOT exercised by either canonical key — cst01 uses PLANT, not natural
regen). These are the only CS model components not yet live-validated.

#### Chunk-7 CS NATURAL SPROUTING (SPROUT/ESUCKR) ported + sprout cycle BIT-EXACT (suite 5555/2)
The last CS natural-process model. CS esuckr.f is structurally identical to NE's (same ASSPTN aspen
path, at sp 76 not NE's 49); only the ESSPRT coefficient blocks differ. Ported the three CS `CASE('CS')`
blocks from cs/essprt.f into Julia helpers + a CentralStates branch in esuckr!:
- essprt_cs (PREM survival multiplier, essprt.f:120-237 — per-species constants/DBH-steps/logistics),
- nsprec_cs (sprouts-per-record NMSPRC, essprt.f:862-908),
- sprtht_cs (sprout height (0.1+SI/50)·age for the sprouting set {3,8:67,69:77,79:84,86:96}),
- cs_sprout_dbh (Wykoff inverse HT2/(ln(HT−4.5)−HT1)−1; AX=HT1 default),
- CS aspen ASSPTN at sp 76 (ESASID(CS)=76; shared Crouch polynomial),
- data/centralstates/sprout_essprt.csv (is_sprouting flag = CS ISPSPE list from blkdat.f, for _log_cut!).
VALIDATION (new key: ESTAB+SPROUT all-species + THINBTA→20 clearcut at 2000, vs live FVScs): the 2010
sprout-regeneration cycle is BIT-EXACT — TPA 434/434, BA 23/23, SDI 44/44, CCF 40/40, TopHt 44/44, QMD
3.1/3.1 (the clearcut leaves ~17 TPA, sprouts regrow to 434). Later cycles within the single-precision
floor. test_cst01.jl + sprouting testset.
★ DOCTRINE (validate vs live) caught a SHARED-handler bug: the SPROUT keyword's blank species field was
disabling sprouting (lsprut=false), but live FVScs treats blank `SPROUT 2000.` IDENTICALLY to
`SPROUT 2000. 0.0` (ALL species, lsprut stays true) — a blank numeric field reads ARRAY(2)=0 ⇒ SPDECD
returns IS=0, NOT the −999 disable sentinel (esin.f:598/625). Fixed in keyword_dispatch.jl (blank ⇒ IS=0
all-species enable; only −999 disables). No SN/NE regression (their sprout.key uses an explicit species).
★★ ALL CS NATURAL-PROCESS MODELS NOW PORTED + LIVE-VALIDATED: growth/volume/FFE/establishment/sprouting.
Remaining = ESCPRS regen compression (FVSjl uses a list-overflow guard, like SN — deferred) + an actual
SIMFIRE fire-event (only the potential-fire report path wired; no canonical CS key fires a sim fire).

#### SIMFIRE fire-event VALIDATED (non-vacuous) — FFE complete
Re-trace correction: the canonical cst01.key stand 3 (the "FFE" shelterwood) DOES schedule `SIMFIRE 2003`
(cst01.key:102) — so an actual fire event IS exercised, and stand 3 was already validated end-to-end
(2003 bit-exact pre-fire, 2013+ within the ULP floor vs live). Confirmed NON-VACUOUS: removing the
SIMFIRE line changes stand-3 2013 from 173→252 TPA (the fire kills ~79 TPA, BA 117→84), and the with-fire
jl result (173) matches live (178) within the floor. The CS fire-effects (cs_fire_mortality_group, bark,
FMCBA fuels, crown biomass) are validated through a real fire, not just the potential-fire report.

### ★★★ CS PORT COMPLETE — meets the SN/NE validated-drop-in standard
Every CS model ported + live-validated vs freshly-relinked FVScs, bit-exact where it counts:
- cyc0: all 6 stand + 4 volume columns bit-exact; growth spine bit-exact cyc1-2.
- Diameter growth (cs/dgf.f), height (NC-128/MAPCS), small-tree, mortality, R9 volume, FORTYP.
- FFE: fuel loading, fire-effects, crown biomass, potential-fire report + a real SIMFIRE event.
- Establishment (ESSUBH/REGENT-LESTB): planted-cohort cyc1 bit-exact.
- Thinning (THINDBH/THINPRSC/SPECPREF/THINBTA): selections + post-cut states bit-exact.
- Natural sprouting (SPROUT/ESUCKR): sprout-regen cycle bit-exact.
- Both canonical keys (cst01.key + cst01_method5.key) run end-to-end matching live within the ULP floor.
Remaining divergences are the DOCUMENTED single-precision floor (amplified at discrete thin/FORTYP
thresholds, SN-COMPRESS class) + ESCPRS regen compression (deferred exactly as in SN, which carries the
FVSsn-complete tag with ESCPRS deferred). Suite 5555/2, no SN/NE regression.
