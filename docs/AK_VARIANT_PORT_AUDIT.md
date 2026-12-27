# AK (Southeast Alaska) variant port — audit (chunk 0 beachhead)

> **Historical record** (last worked on 2026-08-15). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md).

## Current state (2026-12-27)

AK is the Southeast Alaska variant, with 23 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/southeastalaska/` (12 files), data in `data/southeastalaska/`.
- **Comparison with live FVS:** the reference program is `FVSak_up`. The tiered suite (`test/fixtures/tiered/ak/`) has 10 stands under 9 of the 11 regimes; root disease and climate are not in this FVS program: 90 cases, 433,208 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, COVER, ECON and FERTILIZ. The last FVS programs with insect and rust models (2018) did not include this variant.
- **Tests of its own:** `test_ak_port.jl`, `test_ak_crwidth.jl`, `test_ak_xstore_live.jl`.
- **Items the record below calls open, now closed:** the volume equations listed under "What remains" (`_ak_dve_vol`, `_ak_cur_vol` and the forest 04 code in `volume.jl`); crown, height, regeneration, mortality and establishment have their files in the variant folder.
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report and the cover tables of it (`run_keyfile(...; output = :out)`). The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** nothing else specific to this variant was found. The gaps that all variants share are in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".

## Port record

FVS variant **AK** = "ALASKA", USFS **Region 10**, **MAXSP = 23**, standalone. A standard
**Wykoff DDS** diameter-growth variant (Zeide SDI) with three AK-unique subsystems: a
**PERMAFROST** diameter-growth modifier, the **SEAMRT** mortality-distribution routine, and
**Region-10 volume**. Source: `/workspace/ForestVegetationSimulator/ak/*.f` +
`bin/FVSak_buildDir`. This run is a bounded, validated beachhead — foundation + oracle +
large-tree DGF cyc0 validated bit-exact + a scope note on the three unique subsystems.

Reuse anchor = the ported Utah variant (`src/variants/utah/`), itself a Wykoff-DDS
specialization of the shared engine. AK mirrors that structure.

## Oracle

- Relinked live Fortran: `/workspace/.akwork/FVSak_clean` (596 `bin/FVSak_buildDir/*.o` +
  `/workspace/.crwork/isoc23_shim.o`, gfortran-16). Script: `/workspace/.akwork/relink_ak.sh`
  (`clean` = pristine; `<name> <patched.o>` = single-object swap for instrumentation).
- Reference stand: `tests/FVSak/akt01` (INV 1990, 27 records, species YC/WH/RC/LP/MH/SS).
- DGF per-tree dump obtained with the built-in `DEBUG / DGF / END` keyword block — no custom
  instrumentation needed; the routine's own `IF(DEBUG)WRITE` statements dump every
  intermediate (D, D², ln D, PBAL, PRD, CR, ln CR, TEMEL/TEMSLP/TEMSASP, SSITE, DGCONB1,
  DGCOMP1, DGCOMP2, BASEDG, PFMOD, DGPRED, BRAT, TEMPD1/TEMPD2, COR, DGCON, DDS, WK2).
  Invoke `FVSak_clean --keywordfile=akdbg.key` (auto-derives the `.tre`); dump lands in the
  main `.out` / `fort.16`.

## Chunk verdicts

| Chunk | Scope | Verdict |
|---|---|---|
| 0 Foundation | `SoutheastAlaska <: AbstractVariant`, `variant_from_code("AK")`, 23-species table, grinit constants, `FVSjl.jl` include + export | **DONE** — module loads, resolves, coefficients load |
| 3 Large-tree DGF | `ak/dgf.f` ln(DDS) equation + all coefficient DATA arrays + `ak/bratio.f` bark | **VALIDATED BIT-EXACT** vs live oracle: 54 tree-records, 0 mismatches, WK2 rel-err **0.0** (BASEDG 8e-8 = Float32 ULP on `exp`); AK 3-type bark path also exact (no BRAT drift) |
| 2 Site index / SDImax / forkod | `ak/sitset.f` SITEAR (ISISP=0→11, TEM=70, SLO/SHI interp) + SDIDEF (SDICON) + `ak/forkod.f` (Tongass 1005/IFOR 2 default) | **VALIDATED BIT-EXACT** — akt01 XSITE dump: YC=50, SS=82.5, LP=35, RC=57.5, WH=70, MH=42.5 all match |
| 4 Large-tree HTGF | `ak/htgf.f` single Wykoff HG equation + NOPERM/PERM coeffs + HTLO/HTHI bounding + species mult, wired via `height_growth!(::SoutheastAlaska)` | **VALIDATED BIT-EXACT** vs live FVSak `DEBUG HTGF` on akt01: **27 trees, HTG rel-err 0.0** (POTHTG to F8.4 print precision, ULP-level). Primary gate PASSED. `tools/southeastalaska/validate_htgf.jl` |
| 4b Height-diameter dub | `ak/cratet.f` Curtis-Arney INVENTORY-EQN (LHTDRG=false): H=4.5+HTT11·(1−exp(HTT12·D))^HTT13 ×spmult; HTT11/12/13 MEASURED from `DEBUG CRATET` (all 23 sp) | **DONE** — wired into `dub_missing_heights!`; akt01 dubbed heights match (5-decimal coeff precision) |
| 5 Crown | `ak/crown.f` logistic CR (PRD/HDR/D-QMD) + `ak/dubscr.f` (bachlo RNG) + point-Zeide `ak/sdical.f` SDICAL/SDICLS (XMAXPT/ZRD) | **PORTED** — point-Zeide PRD reproduces the oracle (365.0/592=0.6166 verified); feeds DGF ln(CR) from cyc2+. Not yet independently per-tree-validated |
| 7 Mortality | `ak/morts.f` logistic survival (BM1-5) + SDI/BA iterative-PASS multiplier (**NOT SEAMRT** — dead code, 0 `CALL`s in the AK build) | **VALIDATED** — per-tree logistic survival RIP bit-exact vs live `morts.f` DEBUG (single-.o relink, all 27 akt01 cyc1 trees, max ΔRIP 6.4e-8); SDIMAX self-thin threshold bit-exact (660.606). akt01 SDI (≤467) stays below SDIUPR (561) so the PASS self-thin doesn't fire — faithful port validated by the bit-exact RIP+SDIMAX inputs. TPA ~1%; multi-cycle TopHt/TPA divergence = the DGSD=2.0 OLDRN growth straddle (cornered), not a mortality bug |
| 6 REGENT small-tree | `ak/regent.f` | **STUB (no-op)** — small trees keep large-tree DGF/HTGF; akt01 is mature so bounded. LATER chunk |
| 8 Volume (F32 conifers) | `ak/sitset.f` VOLEQDEF(VAR='AK',IREGN=10)→NVEL F32 Flewelling profile (reuses shared `_fw2_*` kernels) + `setcubicdflts.f`/`mrules.f` R10 merch + 32-ft-log board | **VALIDATED BIT-EXACT (per-tree) vs live FVSak_clean TREELIST on akt01 cyc0** — all 29 trees' total cubic + merch cubic + Scribner board match (e.g. LP 21.4/14.5/60, WH 24.9/17.8/60, MH 13.2/10.1/30, YC-dead 240.3/223.9/1010). .sum aggregates: **MCuFt 732 = live 732, BdFt 2417 = live 2417 bit-exact**; TCuFt 2316 vs 2315 (±1 = Float32 summation of the per-acre total, below integer precision). See §Chunk 8 below |
| 8b Volume (DVE woodland) | `ak/r10d2h.f` Region-10 D²H direct estimators (Larsen & Winterberger PNW-RN-478/495) via grossvol MDL='DVE'→DVEST→R10D2H; driver gates (fvsvol.f NATCRS) | **VALIDATED BIT-EXACT** vs live FVSak_clean on an all-white-spruce (WS, sp5, `A00DVEW094`) interior stand cyc0 — instrumented NATCRS per-tree dump: **28/29 trees bit-exact on total + merch cubic + Scribner board** (the 29th is a synthetic broken-top height-input difference, not volume — see §Chunk 8b). Covers TA/WS/LS/BE/OS=094, PB/AB/AS=375, BA/CW/WI/SU/OH=747 (13 of the 15 previously-stubbed species, incl. the documented ~4000-cuft WS gap). akt01 F32 non-regression bit-exact. CUR (AD/RA) done in chunk 8c below. |
| 8c Volume (CUR hardwood) | `ak/r10tap.f` red-alder DVREDA taper via grossvol MDL='CUR'→PROFILE (D≥9: TCUBIC + R10HTS merch length + A32 32-ft bucking) and `ak/r10vol.f` FSTGRO/SECGRO (D<9); merch top 7·ak_bratio, DBHMIN=9 gate | **VALIDATED BIT-EXACT** vs live FVSak_clean TREELIST cyc0 — all-AD **28/29** + all-RA **27/29** per-tree bit-exact; **merch cubic + Scribner board bit-exact for ALL trees** in both stands; mismatches are total-cubic-only ≤0.2 cuft on the damage-97 broken-top tree + Float32 straddles on dead trees. jl `.sum`: **MCuFt 917/BdFt 3187 bit-exact** (both stands), TCuFt ±1–2. akt01 non-regression bit-exact. See §Chunk 8c. **⇒ AK volume COMPLETE.** |

### End-to-end akt01 `.sum` vs `akt01.sum.save` (unthinned control, NUMCYCLE 10, NOTRIPLE off)

Fix that unblocked it: **AK GRINIT `BAF=62.5`** (ak/grinit.f:173) — jl was using the generic 40 default; akt01's DESIGN omits BAF, so the 62.5 default is load-bearing for the plot expansion (added in `engine/init.jl`). With it, **cycle 0 (1990) is BIT-EXACT**: TPA 669 / BA 118 / SDI 242 / TopHt 64 / QMD 5.7 all match.

| Year | jl TPA/BA/SDI/QMD | oracle TPA/BA/SDI/QMD | ΔBA |
|---|---|---|---|
| 1990 | 669/118/242/5.7 | 669/118/242/5.7 | **0% (exact)** |
| 2000 | 615/144/284/6.6 | 615/147/290/6.6 | −2% |
| 2020 | 545/188/348/8.0 | 553/198/373/8.1 | −5% |
| 2050 | 467/240/416/9.7 | 482/256/453/9.9 | −6% |
| 2070 | 424/266/447/10.7 | 421/270/462/10.8 | −1.5% |
| 2090 | 386/286/467/11.7 | 354/268/446/11.8 | +7% (jl retains more TPA) |

**Residual classification (chunk 1, #209 stream — RESOLVED):** the ~3% YC-COR deficit was a **REAL deterministic bug, now FIXED** (commit below). ROOT CAUSE (MEASURED via `FVSak_g16 DEBUG DGDRIV` + jl per-tree dump): jl's LSTART calibration left the point BA-in-larger-trees (`density.point_bal`, PTBALT) at the **backdated**-dbh value, but FVS's `dense.f` two-pass backdating recomputes WK5 at **current** dbh on the second pass (dense.f:184 sets `D=WK3` only when `LREDO`), and `PTBAL` (dense.f:280 → ptbal.f:148) reads that current WK5 — so the calibration DGF's `PBAL=PTBALT(I)` is **current**, exactly like PTBAA. On akt01 YC (sp 3) tree i=3 jl had PBAL=52.8 vs live 187.5 (=3×BAF 62.5) ⇒ the DGF prediction WK2 over-predicted ⇒ RESLOG under-shot ⇒ **COR[YC]=1.3894 vs live 1.4342** (goal 0.6947 vs 0.7171). FIX: `calibrate_diameter_growth!` now stashes the current-dbh `point_bal` alongside `cur_point_ba` and restores it after backdating (AK-guarded `_ak_pbal_fix`; shared-faithful — same latent gap likely applies to all western variants but is validated here only for AK). After the fix, **COR[YC]=1.4342394 == live 1.4342394 BIT-EXACT** (goal 0.7171197), cyc0 stays bit-exact, and **cyc1 (2000) BA=144 == live 144, TPA=615 == live 615 BIT-EXACT** vs the relinked live `FVSak_clean` (NOTE: the shipped `akt01.sum.save` was produced by an older build — 2000 BA 147 — the LIVE relinked oracle gives 144, which jl now matches; doctrine: validate vs the live oracle, not the shipped save). The remaining multi-cycle BA residual is a **±straddle that OSCILLATES sign** (2010–2030 ~−2…−5%, 2050 exact, 2060–2090 +4…+7%) with NO compounding deterministic bias = the DGSD=2.0 **OLDRN serial-correlation + mortality-selection straddle** = **CORNERED** (the western-cluster bar). Deterministic DDS proven equal: COR and the calibration-pass per-tree WK2 are now bit-exact, and cyc0+cyc1 aggregates match live. (Volume + the summary CCF column were stubs at the time of chunk 1; both are now ported — CCF via `ak/ccfcal.f` (cyc0 **CCF=184=live bit-exact**), volume via chunk 8 below.)

Reproduce: `julia --project=. tools/southeastalaska/validate_dgf_cyc0.jl <FVSak-DEBUG.out>`
(pulls the *shipped* `src/variants/southeastalaska` coefficients + `ak_bratio`, feeds the
oracle's dumped raw inputs, checks WK2).

### grinit constants (ak/grinit.f, ak/blkdat.f) — all faithful

VARACD `AK`; MAXSP 23; `LZEIDE=.TRUE.` (Zeide SDI, like CR/UT); `DGSD=2.0`; `FINT=10`
(YR=10-yr cycle); `FINTH=5`; `FINTM=5`; `LHTDRG(I)=.FALSE.` (default — **unlike** UT's
`.TRUE.`); RNG seed 55329 (shared blkdat). Species (1..23): SF AF YC TA WS LS BE SS LP RC WH
MH OS AD RA PB AB BA AS CW WI SU OH. FIA: 011 019 042 071 094 094 095 098 108 242 263 264 299
350 351 375 376 741 746 747 920 928 998. (LS "Lutz's/hybrid spruce" has no native FIA; `sitset.f:321`
maps JSP='LS' → 94. `OS` FIA is 299 in blkdat's species-list header but the `dgf.f` header comment
says 298 — a source inconsistency, flagged; irrelevant to DGF, matters only for volume-eq lookup.)

### AK DGF model (single equation, all species — no per-species DDS branches)

```
BASEDG = exp( b1 + b2·D² + b3·ln(D) + b4·PBAL + b5·PRD + b6·ln(CR)
              + b7·ELEV + b8·SLOPE + b9·SLOPE·cos(ASPECT) + b10·ln(SI) )   # annual, outside-bark
DGPRED = YR · BASEDG · PFMOD · ak_dgmult(sp)                              # period, +permafrost, +sp mult
DDS    = ln( (D+DGPRED)²·BRAT² − D²·BRAT² ) + COR(sp) + DGCON(sp)         # inside-bark Δdib², WK2
```
with `ELEV=elevation·100`, `SLOPE=slope·100`, `CR`=crown ratio **percent**, `SI=SITEAR(sp)`,
`PRD`=point ZeideSDI/point maxSDI, `BRAT=ak_bratio(sp,D)` (3 equation types). Species DG
multipliers: AD/WI/OH → 0.45, SU → 0.65, else 1.0. `DGCON` = READCORD term (+ln COR2 if LDCOR2);
`COR` = the shared-engine DGSCOR self-calibration. This is a cleaner form than UT/IE (which
branch DDS per species group); AK converts an annual DOB increment through bark to Δdib².

## Scope notes on the three AK-unique subsystems (LATER runs)

**1. PERMAFROST DG modifier (PFCON) — `ak/dgf.f`.** A multiplicative modifier `PFMOD` on the
annual base DG, applied to permafrost-affected species (SELECT CASE `4:7, 13, 16:23` = TA/WS/LS/BE,
OS, PB/AB/BA/AS/CW/WI/SU/OH). Second regression (own coeffs PFCON/PFDSQ/PFLD/PFDBAL/PFRD/PFLNCR/
PFEL/PFSLOP/PFSASP + presence factor PFPRES): `PFMOD = exp(PFCON + [PFPRES if LPERM] + …)/BASEDG`.
`LPERM` true (PERMAFROST keyword on) ⇒ cap `PFMOD ≤ 1` (permafrost *slows* growth); off ⇒ floor
`PFMOD ≥ 1`. **WIRED + VALIDATED BIT-EXACT (#209).** The `PRMFROST` keyword (keywds.f TABLE(146) —
NOT "PERMAFROST"; field 2 = 1 ON / 0 OFF) is parsed (`kw_permafrost!`) into `control.permafrost` and
`dgf!` reads it. **KEY TIMING (MEASURED):** grincr sets LPERM before the GROWTH DGDRIV, but the LSTART
DG/crown calibration runs earlier in **CRATET with LPERM still .FALSE.** — verified from the live dump
(the CRATET DGF passes show PFMOD>1 = the floor≥1 branch even with `PRMFROST` ON). So jl applies LPERM
only on the growth pass, not calibration (gated on `calib_dbh` non-empty). VALIDATED on a white-spruce
(WS, permafrost sp 5) stand vs `FVSak_g16 DEBUG DGF`: (A) same backdated stand, LPERM=false — jl PFCOMP2
(**the PFRD·PRD term**) + PFMOD bit-exact per-tree (max Δ 2.5e-7 / 5.3e-7, 27 trees); (B) LPERM=true —
jl PFMOD = the oracle-derived `min(1, exp(PFCON+PFPRES+PFCOMP1+PFCOMP2)/BASEDG)` from the live-dumped
intermediates, bit-exact (max Δ 2.6e-7, 27 trees). The live LPERM=true GROWTH-pass dump itself is blocked
by the DVE-volume segfault (all permafrost species map to DVE/CUR volume, unported+crashing in the g16
build), so LPERM=true is validated against the live intermediates on the identical stand rather than a
direct growth dump. Inert for akt01 (all `DGRD=0` non-permafrost species: YC COR 1.4342394 + cyc0
unchanged). Composes with the now-live PRD (scope note 2) via the PFRD·PRD term.

**2. PRD = point Zeide relative density — PORTED + WIRED + VALIDATED BIT-EXACT (#209).** Both the base
`b5·PRD` term and the permafrost `PFRD·PRD` term use `PRD = point ZeideSDI / point maxSDI` (`ak/dgf.f`
via `SDICAL`→`XMAXPT` + `SDICLS`→`ZRD` per subplot). `ak_point_zeide!` (crown.jl) ports SDICAL (XMAXPT =
BA-weighted SDIDEF per point) + SDICLS (ZRD = Σ PROB·(PI−NONSTK)·(D/10)^1.605, D≥DBHZEIDE=0), and `dgf!`
now reads `PRD = ZRD(pt)/XMAXPT(pt)` per tree (was a 0 stub). **KEY (MEASURED, same class as the chunk-1
PTBALT fix): during LSTART calibration SDICAL/SDICLS sum the UNCHANGED `DBH(I)` = CURRENT dbh** (FVS
backdates only `DIAM(I)`), so jl stashes the current dbh (`calib.calib_dbh`) for `ak_point_zeide!` —
without it jl computed PRD on the backdated stand (WS D11.5 → PRD 0.2257 vs live 0.2645). VALIDATED vs
`FVSak_g16 DEBUG DGF`: (a) akt01 per-point PRD bit-exact (pt1 0.160517558, pt2 0.441927820, pt4
0.311797887, … all = live to Float32 ULP); (b) a white-spruce (WS, `DGRD=−0.4555`) stand — **all 27
trees' DGF WK2 (deterministic ln-DDS, incl. the b5·PRD term) bit-exact, max rel-err 3.4e-6**. Inert for
akt01 (all-`DGRD=0` species: YC COR 1.4342394 + cyc0 unchanged). The interior/permafrost path now has
its PRD; the PFRD·PRD permafrost term still needs the PERMAFROST keyword wired (scope note 1).

**3. SEAMRT mortality — `ak/seamrt.f` = DEAD CODE (#209).** MEASURED: `grep -rn "CALL SEAMRT"` over the
entire `FVSak_buildDir` returns **zero** — SEAMRT is defined but never invoked (no direct call, no
external/pointer reference). AK's real periodic mortality is **`ak/morts.f`** (per-tree logistic survival
+ the SDI/BA iterative-PASS density self-thin), ported in chunk 7 and validated bit-exact (per-tree RIP,
SDIMAX). So there is nothing to port for SEAMRT — it is not on the AK execution path. (Description of the
unused routine retained below for reference only.)

**3b. SEAMRT (reference only, unused) — `ak/seamrt.f`.** AK's density-mortality *distribution* routine (analogous
to eastern VARMRT): given a stand kill target `TOKILL`, it distributes deaths across records by a
per-tree efficiency `EFFTR = PEFF·((100−CR)/100)·VARADJ(sp)·0.01`, where `PEFF = 0.84525 −
0.01074·PCT + 2e-7·PCT³` (BA-percentile) and `VARADJ` = a 23-species shade-tolerance array
(0.100 most-tolerant … 0.900 most-intolerant; transcribed below). A geometric-progression
`NPASS` search converges the distributed kill onto `TOKILL`. `TOKILL` itself comes from the AK
`morts.f` SDIMAX self-thin driver. `VARADJ` (SF..OH): 0.300 0.100 0.300 0.500 0.500 0.500 0.500
0.300 0.700 0.100 0.100 0.300 0.700 0.500 0.500 0.500 0.500 0.900 0.900 0.900 0.500 0.500 0.500.

**4. Region-10 volume — `ak/sitset.f` + NVEL.** `sitset.f` assigns per-species NVEL equation
codes via `VOLEQDEF(VAR='AK', IREGN=10, FORST, DIST, IFIASP, PROD, …) → VEQNNC`; volume then runs
through the shared National Volume Estimator library plus AK-local taper (`ak/logs.f` cubic/board
via `cubrds.f` defaults). `IREGN` derives from `KODFOR/100`; BC/Makah/adjacent location codes
(713/720/703, IREGN 74/81) are remapped into Region 10 forests 04/05. This is the standard
`VEQNNC → NVEL` path already used by the other western variants' volume chunks (reuse candidate).

## Files added

- `src/variants/southeastalaska/{southeastalaska,species,dg_coefficients,diameter_growth}.jl`
- `data/southeastalaska/{species_coefficients,species_translation}.csv` (identity + real AK bark;
  other per-species subsystem columns are later chunks)
- wired: `src/variants/variant.jl` (`variant_from_code`), `src/FVSjl.jl` (includes + export)
- `tools/southeastalaska/{validate_dgf_cyc0.jl,akdbg.key}` (reproducible cyc0 validation)
- `/workspace/.akwork/{FVSak_clean,relink_ak.sh}` (oracle, outside the repo)

## What remains for AK (later runs)

Site index / SITEAR (`ak/sitset.f`) · crown ratio (`ak/crown.f`) · height growth
(`ak/htgf.f`, which also carries a permafrost modifier) · small-tree REGENT (`ak/regent.f`) ·
per-point **Zeide-SDI density** (SDICAL/SDICLS) to unlock **PRD** + the **permafrost** DG/HTGF
path · **SEAMRT** mortality + `ak/morts.f` SDIMAX driver · **Region-10 volume** (VEQNNC → NVEL +
ak logs/cubrds) · establishment · full engine-pipeline integration + a multi-cycle `.sum`
differential vs `FVSak_clean` (incl. an interior permafrost-species stand). The DBH-update step
must use `ak_bratio` (3-type), not the engine's `b+a/d` bark surrogate.

## Chunk 8 — Region-10 volume (F32 Flewelling profile) — VALIDATED BIT-EXACT (per-tree, akt01 cyc0)

**Crosswalk (MEASURED from live `FVSak_clean` NVEL equation dump):** `ak/sitset.f` VOLEQDEF (VAR='AK',
IREGN=`KODFOR/100`=10) → `A00F32W###` (R10 Flewelling 2-pt, inside bark; SF/AF/YC/SS/LP/RC/WH/MH),
`A00DVEW###` (DVEST woodland), `A32CURW###` (R10 CUR hardwoods). **akt01 is 100% F32.** DVE/CUR are
not yet ported (return 0 — akt01 has none).

**F32 = the shared engine.** grossvol.f dispatches `MDL='F32'` to the SAME NVEL `PROFILE` (Flewelling)
routine jl already ports (INGY/CR FW2). FWINIT GEOCODE 'A': 042(YC)→JSP31, 242(RC)→32, 098(SS)→33,
260/263/264(WH/MH/LP/SF/AF)→34; `SHP_AK` (f_alaska.f) is byte-for-byte the shared `_fw2_shp_core`
kernel with an AK F-coefficient column (JRSP=JSP−30, hemlock folds onto spruce's F3). So the port
reuses `_fw2_shp_core`/`_fw2_sf_taper`/`_fw2_sf_yhat`/`_fw2_tcubic`/`_fw2_hs`/`_nvb_numlog`/
`_nvb_segmnt`/`_scrib`/`_fw2_dclass` unchanged and adds only the AK F-table
(`data/southeastalaska/volume_coefficients.jl`) + the driver (`src/variants/southeastalaska/volume.jl`).
`COR_AK`/`SF_CORR` is only in the 3-point path — correctly skipped.

**Three MEASURED root-causes closed (instrumented the live NVEL via single-`.o` relinks of `sf_2pt.f`
/ `profile.f`, dumping DBH_IB / F / RFLW/RHFW and LMERCH/MINLEN/NUMSEG/VOL4/VOL2 per tree):**
1. **Bark is the AK VARIANT bark, NOT NVEL FDBT_AK.** FVS's volume driver passes `DBT_USER =
   DBHOB−DBHOB·BRATIO(ISPC)` from `ak/bratio.f`, so SF_SHP's FDBT_AK branch is bypassed. The profile
   is scaled to — and the merch tops converted with — `DBHIB = D·ak_bratio(sp,d)` (bit-exact vs live
   SF2PT `DBH_IB`: SS D5.8→5.16169, LP D11.5→10.93604, …). Using FDBT_AK gave the wrong DBHIB (SS
   5.517) ⇒ the ~1-3% total-cubic error. Fixing it made **total cubic per-tree bit-exact**.
2. **Merch standards** (`setcubicdflts.f`, VARACD 'AK', KODFOR 1005 → AKMERCHCAT 3): DBHMIN=9, TOPD=7,
   SCFMIND=9, SCFTOPD=7, STMP=1. Merch top = TOPD·bark (inside), DBH≥9 gate.
3. **Bucking + board** (`profile.f`): the **Region-10 F3 special** resets `MINLEN=2` when
   `N16SEG=INT(LMERCH/(MAXLEN+TRIM))` is odd (else 8); merch cubic VOL(4) = Σ 0.1-rounded inch-class
   Smalian logs; **board VOL(2) uses the 32-FOOT log rule** (pair 16-ft logs → 32-ft, DIB=INT(raw
   small-end), Σ SCRIB·10) — that 32-ft pairing was the ~1.3× board error. Region-10 NUMLOG/SEGMNT
   params: OPT=23 EVOD=2 MAXLEN=16 MINLEN=8 MERCHL=8 TRIM=0.5.
Also: the total-cubic volume floor is `H>4.5` (not `H≤5`) — a broken-top D8.4/H5.0 tree gets 1.7 cuft
(the H≤5 guard wrongly zeroed it, the −24 cuft aggregate gap).

**Validation vs `FVSak_clean` akt01 cyc0 (TREELIST + .sum):** all **29 trees bit-exact** on total
cubic, merch cubic, and Scribner board (LP 21.4/14.5/60, WH 24.9/17.8/60, LP D9.5 11.6/6.8/20, MH
13.2/10.1/30, YC-dead 240.3/223.9/1010, …). .sum aggregates **MCuFt 732 = live 732** and **BdFt 2417 =
live 2417 bit-exact**; **TCuFt 2316 vs 2315** (±1 = Float32 non-associative summation of the per-acre
0.1-rounded per-tree cuft, below the integer .sum precision — every per-tree value matches). This meets
the CI MCuFt/BdFt exact-at-cyc0 bar. Growth columns unchanged (cyc0 still bit-exact). DVE + CUR
families remain unported (0) — a follow-on chunk; akt01 exercises neither.

## Chunk 8b — DVE woodland/interior volume (R10D2H) — VALIDATED BIT-EXACT (per-tree, WS interior stand)

**Which equation the missing species hit (MEASURED from the live FVSak_clean VOLEQHEAD `.out` table):**
the 15 previously-stubbed species split into two NVEL families — **DVE** (`A00DVEW###`, grossvol MDL='DVE'
→ `DVEST` → `R10D2H`) and **CUR** (`A32CURW351`, MDL='CUR' → `PROFILE` → `R10TAP`). White spruce
(WS, sp5) = **`A00DVEW094`** → DVE → **R10D2H** (Larsen & Winterberger PNW-RN-478/495 D²H direct
estimators). DVE FIA-code groups: **094**=TA/WS/LS/BE/OS, **375**=PB/AB/AS, **747**=BA/CW/WI/SU/OH.
CUR: AD/RA → 351.

**R10D2H model (coastal AK `A00`, EQN='00'; DBHOB = OUTSIDE-bark dbh — no bark conversion):**
```
D2H = DBHOB²·HTTOT
VOL(1) total  = c1 + c2·D2H     [094: 0.65559,0.00191 | 375: 0.64456,0.00206 | 747: 0.9864,0.00181]
                minus small-tree corr c1·(1−(D/6)³) when DBH<6
VOL(4) merch  = c3 + c4·D2H     [094: −0.21849,0.00189 | 375: −0.7126,0.00211 | 747: −1.39764,0.00188], DBH>4
VOL(2) board  = 094/375 power-law k·D2H^p ; 747 linear −28.0674+0.00937·D2H, DBH>6, then ANINT
```
dvest.f rounds ONLY VOL(2)=ANINT (2025/05/07: VOL(1)/VOL(4) left unrounded for biomass — the F32 0.1-cuft
rounding lives in profile.f and does NOT apply here); r10d2h clamps every VOL<0 → 0.

**The driver gate is the key non-obvious piece (MEASURED — instrumented fvsvol.f NATCRS single-`.o`
relink → `FVSak_r10dbg`, per-tree dump of D/H/DBHMIN/BFMIND/TVOL/TCF/MCF/BBFV):** R10D2H's own inner
gates are DBH>4 (merch) / DBH>6 (board), but the FVS driver (`fvsvol.f` NATCRS→VOLINITNVB→…) then applies
the **AK merch STANDARDS**: `TCF=VOL(1)` unconditionally, but **`MCF=VOL(4)+VOL(7)` only if DBH≥DBHMIN**
and **`BBFV=VOL(2)` only if DBH≥BFMIND** (fvsvol.f:512/519). For KODFOR 1005 (AKMERCHCAT 3,
setcubicdflts.f) **DBHMIN=BFMIND=SCFMIND=9** (dump confirmed 9.0/9.0). Without the 9″ gate the initial
port over-reported merch ~1.9× and board ~1.5×; with it, per-tree bit-exact. (VOL(7)=0 for AK — only the
r10d2h 108/310/351/660 branch sets it, and those codes are never assigned in AK.)

**Validation vs live `FVSak_clean` on an all-white-spruce interior stand (`A00DVEW094`, DGRD=−0.4555,
NOTRIPLE, cyc0):** instrumented NATCRS per-tree dump — **28 of 29 trees BIT-EXACT on total cubic, merch
cubic, AND Scribner board** (e.g. D11.5/H73 → 19.095/18.028/53; D34.6/H108.87 → 249.602/249.601 Float32
ULP; D9.5 → 10.998/10.016/24; D<9 → total-only, merch/board correctly 0). The 29th tree (record 22,
damage-code-97 broken top) differs ONLY in the height fed to volume (jl 55.00 vs oracle 61.03 — a
broken-top height-reconstruction difference exposed by the synthetic WS species-substitution; its volume
is correct for its height) and accounts for the entire aggregate residual (.sum TCuFt 2212 vs 2222, MCuFt
977 vs 989, BdFt 2562 vs 2601). akt01's real broken-top trees are bit-exact end-to-end, so this is a
cornered synthetic-stand height artifact, NOT a volume bug.

**akt01 F32 non-regression (RUN vs a fresh clean oracle, not trusted):** cyc0 BIT-EXACT — TPA 669 / BA
118 / SDI 242 / CCF 184 / TopHt 64 / QMD 5.7 / MCuFt 732 / BdFt 2417 all match; TCuFt 2316 vs 2315 = the
documented ±1 Float32 (unchanged). Full jl suite: my change is **failure-neutral** (37169 passed / 854
failed / 21 errored / 130 broken with AND without the change — the 854 are pre-existing WIP failures on
kt-variant-port; none touch AK/southeastalaska/DVE).

**Files:** `src/variants/southeastalaska/volume.jl` (`_ak_dve_vol` + `_AK_DVE_GRP` species→FIA-group map +
DBHMIN gate in `compute_volumes_ak!`). Reproduce the oracle dump:
`gfortran-16 -c -std=legacy -w -fno-automatic -O0 -I<buildDir>` a NATCRS-instrumented `fvsvol.f`, then
`relink_ak.sh r10dbg fvsvol.o` and run any WS stand.

## Chunk 8c — CUR hardwood volume (R10TAP red-alder taper) — VALIDATED BIT-EXACT (per-tree, all-AD/RA)

**The last AK volume gap, now closed.** Red alder (RA, sp15) and the "other hardwood" AD (sp14) BOTH map to
NVEL **`A32CURW351`** (MEASURED from the live VOLEQHEAD table — AD and RA share the red-alder equation).
grossvol MDL='CUR' with VOLEQ(1:3)='A32'. The path is **two routines**, split by the FVS driver
(`volinit.f:466` — `((HTTYPE='F' & HTTOT≤40) OR DBHOB<9) & REGN=10` → R10VOL, else PROFILE):

- **D≥9 → `PROFILE`** (profile.f). Total cubic = `TCUBIC` 1-ft stump cylinder + 4-ft Smalian of the
  **R10TAP** red-alder taper (`DVREDA`, a closed-form inside-bark DIB ratio; **BK=0 for RA** so profile
  diameters are used directly — no bark conversion). Merch length comes from **`R10HTS`** (Newton solve
  `DVREDA(RH)=TOP²/D²`, RA branch; **NOT MERLEN** — measured: `CURMERLEN` never fired, `R10HTS` sets
  LMERCH=41.514 for D11.5), then A32 **32-ft-log** bucking → VOL4 merch cubic + VOL2 Scribner board.
  Merch top `MTOPP = BFTOPD·bark = 7·ak_bratio(sp,D)` (`fvsvol.f:382`, MEASURED bit-exact: D11.5→6.652,
  D34.6→6.621). JSP=0 (no FWSMALL), STUMP=1 (DEM/CUR `DBHOB/36` fix only for D>36).
- **D<9 → `R10VOL`** small-tree (r10vol.f): **FSTGRO** (D≤3.5 or H<18) / **SECGRO** (else) cubic
  estimators — total cubic only, merch/board driver-gated to 0 (D<DBHMIN=9). Verified by hand:
  D6.5/H30→SECGRO 3.3, D7.9/H75→11.4, D1.2/H11→FSTGRO 0.1 — all bit-exact.

**MEASURED via single-`.o` relinks of instrumented copies of `profile.f` (dump VOLEQ/DBHOB/HTTOT/JSP/
MTOPP/STUMP/NUMSEG/VOL + LMERCH) and `r10tap.f` (dump per-HTUP D2) — shared buildDir kept PRISTINE
(edits in `/tmp` copies, relinked via `relink_ak.sh`-style object swap; marker count 0).** The two
non-obvious finds: (1) small trees D<9 bypass PROFILE entirely (R10VOL), and (2) the merch length is
R10HTS's Newton solve, not the tenth-inch MERLEN bisection.

**Validation vs live `FVSak_clean` TREELIST cyc0 (per-tree):** all-AD stand **28/29 bit-exact** on total
cubic + merch cubic + Scribner board; all-RA stand **27/29**. Every mismatch is **total-cubic only, ≤0.2
cuft, on damaged/dead trees**: the damage-97 broken-top tree (record 22 — the SAME synthetic broken-top
height artifact documented for chunk 8b, the live oracle's own PROFILE returns 14.8 but its treelist
reports 14.7 after a broken-top reduction) and Float32 0.1-cuft summation straddles on tall dead trees.
**Merch cubic and Scribner board are bit-exact for ALL trees in both stands.** End-to-end jl `.sum` cyc0:
all-AD **MCuFt 917 = 917, BdFt 3187 = 3187 bit-exact**, TCuFt 2514 vs 2512 (+2 Float32/broken-top);
all-RA **MCuFt 917 = 917, BdFt 3187 = 3187 bit-exact**, TCuFt 2579 vs 2580 (−1). **akt01 non-regression
(RUN): cyc0 BIT-EXACT** — TPA 669 / BA 118 / SDI 242 / CCF 184 / TopHt 64 / QMD 5.7 / TCuFt 2316 / MCuFt
732 / BdFt 2417 (CUR is inert on akt01, which has no AD/RA). **⇒ AK volume is now COMPLETE (F32 + DVE +
CUR).**

**Files:** `src/variants/southeastalaska/volume.jl` (`_ak_cur_dvreda`/`_ak_cur_dib`/`_ak_cur_lmerch`
(R10HTS)/`_ak_cur_smalltree` (FSTGRO/SECGRO)/`_ak_cur_buck`/`_ak_cur_vol` + `iscur` routing in
`compute_volumes_ak!`), reusing the shared `_fw2_tcubic`/`_nvb_numlog`/`_nvb_segmnt`/`_fw2_dclass`/
`_scrib` kernels. Reproduce: build an all-AD/all-RA stand (akt01.tre species→AD/RA) + `TREELIST`, run
`FVSak_clean`, diff the `.trl` cyc0 per-tree volumes against `_ak_cur_vol`.
