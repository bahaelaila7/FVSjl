# NE variant — chunk plan & data-extraction map (working tracker)

> **Historical record** (last worked on 2026-12-20). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](../../status/CERTIFICATION_STATUS.md) and [ROADMAP.md](../../status/ROADMAP.md).

Goal: port FVS NE into FVSjl with the SN standard + methodology (most-upstream first, port faithfully
from the Fortran, validate bit-exact per chunk). Sole oracle: live `bin/FVSne_buildDir/FVSne` +
`tests/FVSne/net01.sum.save` (FVSjulia/Oracle-A has NO NE). Scope: `docs/archive/plans/NE_VARIANT_PORT_SCOPE.md`.

## Validation target — net01.sum.save, stand 1 (UNTHINNED), cycle-0 (1990) row
`1990  60  536  77  160 176  63  5.1  1558  1347  292  1633 …`
= year, age, **TPA 536, BA 77, SDI 160, CCF 176, TopHt 63, QMD 5.1**, cuft 1558, mcuft 1347, scuft 292,
bdft 1633. The cycle-0 row needs only **tree parse + density + volume** (no growth) — the first gate.

## Architectural findings (uncovered by driving net01 through the load path)
1. **Tolerant loader — DONE.** `load_species_coefficients` now treats per-subsystem/FFE CSVs as optional
   (empty if absent) so a variant-in-progress loads with what it has; SN unaffected (all files present,
   suite 4392+10). **NE now loads its 108 species.**
2. **`MAXSP=90` is Southern-baked (NEXT architectural blocker — ATTEMPTED, harder than it looks).**
   Every per-species array (`plot.sp_*`, the coefficient vectors) is sized `MAXSP=90`; NE has **108**.
   **Attempted the obvious fix** (bump `MAXSP=108` + zero-pad SN's coefficient/code vectors to 108) and
   it **broke SN in 57 tests** — and not subtly: a `.sum` row came out TPA `0` (vs 536) while SDI was
   `189` (vs 160) in the SAME row, i.e. a structural/column/count coupling shifted, not just an
   out-of-bounds. So `MAXSP` is wired into SN behavior more deeply than array capacity (some `1:MAXSP`
   loop's iteration count or a MAXSP-derived quantity feeds an SN result). **Reverted** to keep SN green
   (4392+10). CONCLUSION: the generalization is a genuine, careful refactor — each of the 57 couplings
   must be traced, and the right design is almost certainly **per-variant species count** (a `nspecies(v)`
   the shared loops iterate, with arrays sized to the MAXSP capacity) rather than a blanket bump. This is
   its own validated chunk and the hard gate before any NE growth (`site_setup!`/DG/mortality) can run on
   net01 — they all touch per-species arrays.
3. **NE site model is structurally different** — `ne/sitset.f` converts SI between species via a 28×28
   `SICOEF` matrix + the `IPOINT` group map (extracted), not SN's `site_species`/`master_group`. So
   `site_setup!(::Northeast)` is a genuine port, not a CSV reshape. (NE uses Zeide SDI like SN —
   `ne/grinit.f:129 LZEIDE=.TRUE.`; RNG seed 55329, same as SN.)

## ★ net01 ORACLE VALIDATION — cycle-0 stand state BIT-EXACT (6 columns)
`net01` cycle-0 now matches `net01.sum.save` exactly on **TPA 536, BA 77, SDI 160, CCF 176, QMD 5.1,
TopHt 63** (test/integration/test_net01.jl, 8 asserts). **CCF landed this pass** via two faithful fixes:
(1) the per-species crown-width equation map (`data/northeast/crown_width_species.csv`) was re-extracted
**mechanically from `bin/FVSne_buildDir/cwcalc.f`** (`SELECT CASE(NSP(ISPC,1)(1:2))` → forest/open CWEQ;
165 species codes, zero transcription) — the prior heuristic (default=01/open=03) was wrong (e.g. YB open
is 37101 not 37102; HI was unmapped). (2) The **NE FORKOD default location** (`ne_forkod_defaults!`,
ne/forkod.f): net01 carries no STDINFO/LOCATION, so the variant default `IFOR=2` → lat=43.53/long=71.47/
elev=20 must be applied; without it lat/long=0 drove the Hopkins bioclimatic index to −250 (vs +13.28),
inflating every Bechtold crown (CCF 227). The reused national `crown_width_equations.csv` was verified
correct against the NE source (eqn 01201 etc. match: linear-D Bechtold Model 2, no D²/HI). NOTE: the
`crown_width_equations` are shared-national and confirmed identical for NE — only the species→equation
**selection** is variant-specific. CANONICAL TEST RUNNER: `julia --project=. test/runtests.jl`
(**4400 pass + 10 broken**); `Pkg.test()` reports spurious `NTuple{9} index[0]` errors from a
stale-sandbox-manifest artifact, NOT a code bug (runtests.jl is green).

### (historical) FIRST net01 validation — TPA/BA/QMD/TopHt
`net01` cycle-0 matched `net01.sum.save`: **TPA 536, BA 77, QMD 5.1, TopHt 63**
(test/integration/test_net01.jl). This validates the whole chain landed: CR-tolerant IO + roster +
translation + init + MAXSP generalization + SICOEF site model + the shared density. The breakthrough was
an IO bug: net01.key uses **old-Mac CR-only line endings** (133 CR, 0 LF) → `readline` read it as one
4192-byte line → total desync; fixed `KeywordReader` to normalize CR/CRLF/LF→LF (SN unaffected, suite
4398+10). Remaining cycle-0 columns (SDI 160, CCF 176, cuft 1558/mcuft 1347/scuft 292/bdft 1633) need the
density-SDImax/crown + volume subsystems; cycle-1+ needs growth.

### Next: the VOLUME subsystem (cycle-0 cuft/mcuft/scuft/bdft) — CORRECTED AGAIN (NVEL R9 Clark)
RE-INVESTIGATED against the live build (bin/FVSne_buildDir): the earlier "cubrds/nbolt/gvrvol" guess was
WRONG. NE sets **METHB=METHC=6** (ne/grinit.f:95-96) → the **National Volume Estimator Library (NVEL)
Region-9 Clark Profile Model** (`volume/r9clark_fvsMod.f`, 1678 ln; entry NATCRS→VOLINITNVB→`r9clark`).
The `.sum` cols come from one `r9clark` call per tree: vol(1)=total cuft, vol(4)+vol(7)=merch cuft,
vol(4)=saw cuft (SCF), vol(2)=board ft.
KEY REUSE: FVSjl's `r8clark_vol.jl` header says it was translated *from r9clark.f* — the **taper-
integration core (the Clark profile math) is shared between R8 and R9**; r9clark dispatches on
`volEq(1:1)=='9'/'8'`. So the R9 port = (a) R9 coefficient tables + (b) `r9Prep` (species lookup + the
<300 conifer / spruce 90-99 / pine 100-199 / hardwood-group fallback, r9clark_fvsMod.f:592-620) +
(c) `r9dia417` (DIB at 4.5'/17.3') + `r9totHt`, **reusing the existing taper core** — NOT a 1678-ln
rewrite.
- ✅ **R9 coefficient tables EXTRACTED** (mechanically from `volume/NVEL/r9coeff.inc`, 47 species):
  `data/northeast/volume/r9clark_coef.csv` — per-species `dib4in,a4,b4` (coefA) + the height-0/4/7-9
  profile params `a17,b17,r,c,e,p,a/b/q` (coef0/coef4/coef79). net01 species 105/129/318/371/746 present.
- Merch standards: NE defaults in `ne/sitset.f:506-560` — softwood DBHMIN 5/TOPD 4/BFTOPD 7.6/SCFTOPD 7.6,
  hardwood DBHMIN 6/TOPD 4-5/BFTOPD 9.6/SCFTOPD 9.6, stump 0.5; → `data/northeast/volume/merch_specs.csv`.
- Merch standards are **IFOR-dependent RULES** (ne/sitset.f:505-560), NOT a static per-species CSV.
  Softwood = species index **≤25**. Defaults (the `<=0` fall-through): softwood DBHMIN 5 / TOPD 4 /
  BFMIND 9 / BFTOPD 7.6 / SCFMIND 9 / SCFTOPD 7.6; hardwood DBHMIN {IFOR 1,3→6; 4→8; **2,5→5**} /
  TOPD {IFOR 3→5; else 4} / BFMIND 11 / BFTOPD 9.6 / SCFMIND 11 / SCFTOPD 9.6; stump STMP/BFSTMP/SCFSTMP
  = 0.5 (CONTRL default). net01 is IFOR=2 → softwood 5/4, hardwood 5/4, bf/scf 9·7.6 / 11·9.6. Port as a
  per-species code rule keyed on (IFOR, ispc≤25), into `init_merch_standards!`/a NE variant hook.
- The r9clark MATH (read & mapped — `volume/r9clark_fvsMod.f`): `r9Prep` (parse volEq + species lookup vs
  coef0 + <300 conifer/90-99 spruce/100-199 pine/hardwood-group fallback + MRULES); `r9dia417`
  (dbhIb=a4+b4·dbhOb; dib17=dbhIb·(a17+b17·(17.3/topHt)²), :856-906 — CLEAN); `r9totHt` (quadratic
  inversion, :920-958 — CLEAN); `r9cuft` (3-segment cubic profile integral ×0.005454154, :1010-1099 —
  CLEAN, self-contained); `r9ht` (height-to-diameter); `r9dib`; `R9LOGS`+`r9bdft` (Scribner board-ft —
  needed only for vol(2)/bdft); `r9cor` (R9 per-species/product correction factors — MUST port, applied
  last). Driver fvsvol.f NATCRS: per tree call r9clark twice (cubic prod + board), assemble
  MCF=vol(4)+vol(7), SCF=vol(4), TCF=vol(1), BBFV=vol(2); final `nint` rounding of vol().
- ✅ **LIVE NE ORACLE BUILT** — `test/harness/ne_oracle.sh` relinks `/tmp/FVSne_new` from the 552 resolved
  `.o` files in `bin/FVSne_buildDir` + the glibc shim (the shipped `bin/FVSne` needs GLIBC 2.38/2.43, absent
  here — same as SN). Runs net01 and reproduces **cuft 1558 / mcuft 1347 / scuft 292 / bdft 1633 bit-exact**
  at cycle-0. This removes the "no per-tree oracle" blocker for the WHOLE remaining NE port (volume +
  growth + mortality + fire). ⚠️ **`tests/FVSne/net01.sum.save` is STALE** (source 20250930; current tree
  20260401) — cycle-0 matches but cycle-1+ diverge from the .save due to model updates; **validate cycle-1+
  against the live `FVSne_new`, not the committed .save** (regenerate the .save baseline before promoting any
  cycle-1+ assertion).
- TODO (the volume MATH port): now per-tree-validatable — port `r9Prep`/`r9dia417`/`r9totHt`/`r9cuft`/`r9ht`
  + merch rules + `r9cor` + (for bdft) R9LOGS/r9bdft, wire `compute_volumes!`/`setup_volume_equations!`
  variant-dispatch to the R9 path for NE, validate per-tree (DBS FVS_TreeList from FVSne_new) then net01
  cyc0 cuft/mcuft/scuft/bdft bit-exact.

## Chunk status
- [x] **C1 — skeleton + roster.** `struct Northeast`, `variant_code="NE"`, `NE_DATADIR`; the 108-species
  roster `data/northeast/species_translation.csv` (alpha/FIA/PLANTS from ne/blkdat.f JSP/FIAJSP/PLNJSP).
- [~] **C2 — NE data foundation (in progress).** `data/northeast/species_coefficients.csv` started with the
  per-species blkdat blocks: `estab_min_ht` (XMIN), `estab_hht_max` (HHTMAX), `dg_resid_sd` (SIGMAR).
  **Reused the 5 genuinely-national CSVs verbatim** (faithful — not variant-specific): `species_translation`
  (the 563-species master crosswalk), `crown_width_equations` (equation FORMS keyed by name),
  `stocking_coeffs`, `fia_stocking_map`, `forest_locations`. **Still NE-specific & pending** (the C3–C7
  per-subsystem extractions): `site_species`, `site_master_group`, `valid_habitat_codes`,
  `forest_type_codes`, `crown_width_species`, `crown_ratio_coeffs`, `htdbh_coeffs`, `merch_specs`, plus the
  growth/mortality/volume coefficient COLUMNS of `species_coefficients`. The loader needs ALL present, so
  net01 won't LOAD until each subsystem's data lands — there is no shortcut to a cycle-0 validation that
  bypasses the crown/site/volume coefficients. This is why C3–C7 are genuine per-subsystem porting, not a
  data-copy.
- [ ] **C3 — site + height + diameter growth (incl. BAL competition badist/balmod).** net01 cyc-1 DG.
- [ ] **C4 — mortality + crown + small-tree/establishment.** net01 density columns.
- [ ] **C5 — volume** (cubrds/nbolt/logs/gvrvol + ie/vols.f NE branch). net01 cuft/mcuft/scuft/bdft.
- [ ] **C6 — NE-active shared branches** (THINRDSL/RDCLS2, FMEFF LS/NE/ON season+maple, fmsvol NE).
  - [x] THINRDSL / RDCLS2 / RDSLTR / SILFTY (+ THINPT SETPTHIN attribute 6, BRDEN2/SILVAHFT event variables) —
        `_thin_rdsl!` in cuts.jl; 40 cases bit-exact vs FVSne_up (test/unit/test_thinrdsl.jl, 2026-12-20).
  - [ ] FMEFF LS/NE/ON season + maple.
  - [ ] fmsvol NE snag-volume branch.
- [ ] **C7 — NE FFE fire data** (`data/northeast/fire_*.csv` from fire/ne/* + fmneft).

## Data-extraction map — which CSV/column comes from which NE Fortran routine
The species CSV accumulates columns as each subsystem is ported (exactly how SN's was built). Extract
VERBATIM from the loaded Fortran DATA values (dump → CSV; zero transcription risk), as for SN/FAPROP.

| CSV / column | NE Fortran source | for chunk |
|---|---|---|
| species roster (alpha/fia/plants) | `ne/blkdat.f` JSP / FIAJSP / PLNJSP | C1 ✅ |
| estab_min_ht / estab_hht_max | `ne/blkdat.f` XMIN / HHTMAX | C2 ✅ |
| dg_resid_sd | `ne/blkdat.f` SIGMAR | C2 ✅ |
| DBHMID (10 dbh class midpoints) | `ne/blkdat.f` DBHMID | C2 (shared const) |
| JTYPE / forest-type codes | `ne/blkdat.f` JTYPE, `ne/forkod.f` | C3 |
| site-index curves / mapping | `ne/sitset.f`, `ne/findag.f`, `so/adjmai.f` | C3 |
| height-growth coeffs (Chapman-Richards) | `ne/htgf.f`, `ls/htcalc.f`, `ne/htdbh.f` | C3 |
| diameter-growth coeffs + **BAL term (B3)** | `ne/dgf.f`, `ne/dgdriv.f`, `ie/dgbnd.f`, **`ne/badist.f`/`ne/balmod.f`** | C3 ★ |
| bark ratio | `kt/bratio.f` | C3 |
| background-mortality b0/b1, density (Pretzsch) | `vls/morts.f`, `ne/varmrt.f` | C4 |
| VARMRT shade-adjust | `ne/varmrt.f` | C4 |
| crown-ratio (Weibull) + crown-width | `ne/crown.f`, `ne/cratet.f`, cwidth | C4 |
| SDImax / SDI defaults | `ne/dgf.f` / blkdat | C4 (needed for net01 SDI col) |
| regen min-diam, establishment | `ne/regent.f`, `ne/essubh.f`, `ls/estab.f` | C4 |
| volume eqn numbers + cubic/board coeffs | `ne/cubrds.f`, `ne/nbolt.f`, `ne/logs.f`, `ls/gvrvol.f` | C5 |
| FFE fuel models / bark / snag / moisture / decay | `fire/ne/*` (fmcfmd/fmbrkt/fmsfall/fmmois/fmvinit/fmcblk) | C7 |

## NE-active branches to un-gate in SHARED code (already-ported SN code, add the NE path)
- `cuts!` — **THINRDSL** (RDCLS2 SILVAH relative-density thin) — ✅ DONE (`_thin_rdsl!`, test_thinrdsl.jl).
- `fire_effects.jl` (FMEFF) — the LS/NE/ON season + maple mortality adjustments SN skips.
- volume dispatch (`ie/vols.f` lines 179/200/288/320/338/365/437) — NE total-vs-merch + Region-9 path.
- `fmsvol.f:149` — NE snag-volume branch.

## Variant-interface methods to implement for `Northeast` (`variants/variant.jl`)
`load_species_coefficients!`, `site_setup!`, `height_growth!`, `height_from_dbh`, `diameter_growth!`
(+ BAL), `mortality!`, `crown_ratio!`, `regenerate!`, `form_class`, `bark_ratio`, `max_sdi`,
`variant_noop_keywords`. Mirror `src/variants/southern/` file-by-file into `src/variants/northeast/`.

## Key structural difference from SN
NE diameter growth adds a **BAL (basal-area-in-larger-trees) distance-independent competition** term
(`badist` builds the BAL by species/size; `balmod` is the growth modifier) — SN has no equivalent. This
is the one genuinely-new growth mechanism; everything else is the same model structure, different coeffs.
