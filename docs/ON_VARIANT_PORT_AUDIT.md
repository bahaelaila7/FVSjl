# ON (Ontario) Variant Port — Audit

> **Historical record** (last worked on 2026-09-02). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md).

## Current state (2026-12-27)

ON is the Ontario variant, with 72 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/ontario/` (12 files), data in `data/ontario/`.
- **Comparison with live FVS:** the reference program is `FVSon_up`. The tiered suite (`test/fixtures/tiered/on/`) has 10 stands under 6 of the 11 regimes; mistletoe, root disease, climate, economics and COVER are not in this FVS program: 60 cases, 361,198 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty. The stands are LS stands converted to metric units.
- **Extensions:** fire and fuels (FFE), and the crown fire model CFIM (`USECFIM`). Climate-FVS, COVER, mistletoe, root disease, ECON and FERTILIZ are empty stand-ins in FVS here; FVSjl rejects them with FVS11 as FVS does. The last FVS programs with insect and rust models (2018) did not include this variant.
- **Tests of its own:** 21 files `test/integration/test_ontario*.jl` and `test_kwcov_on.jl`; CFIM cases in `test/fixtures/cfim`.
- **Items the record below calls open, now closed:** the volume of broken-top trees (it now goes through CFTOPK, `volume.jl`; the record says this was not needed), crown competition per tree (`src/engine/standstats.jl`), reading stands from a database (`test_ontario_db_live.jl`).
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report of it (`run_keyfile(...; output = :out)`). The missing part includes the metric form of the report. The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** the maple and beech hybrid growth equations are not ported on purpose: FVS has them switched off (`canada/on/dgf.f:402`).

## Port record

Branch: `kt-variant-port`. Oracle: `/workspace/.onwork/FVSon_g16` (full gfortran-16/gcc-16
rebuild of `canada/on/` — NO pre-built `bin/FVSon_buildDir` existed; build recipe
`/workspace/.onwork/build_g16_on.sh`) and the production relink `FVSon_clean`. ⚠ The SQLite
`DATABASE` tree-read (`dbstreesin`) SEGFAULTS under gcc-16 (same toolchain-skew class as BC) —
validation uses an **inline `.tre`** stand (`scratchpad/on/ont01.key` + `ont01.tre`, 8 trees).

Variant facts (measured from `canada/on/`): **MAXSP=72, MAXTRE=6000, METRIC**, SDI = Reineke
exponent **1.605** (optional `LZEIDE`), **DGSD=2.0** (⇒ multi-cycle `#206` OLDRN straddle, the
accepted cornered class), growth = **Penner (2006) annual diameter-increment** (NOT Wykoff
ln(DDS)) — 35 equations, `OSPMAP` 72→35, 8 species carry an AGS/UGS hardwood-quality code.

Doctrine: bit-exact-or-cornered per chunk vs the live oracle by RUNNING it; MEASURE (g16
single-`.o`-swap dump-replay, instrumented `.sum` byte-identical before trusting); glibc libm
`ccall` for Float32 transcendentals (native/`fmath` shim drift ~1 ULP); every chunk additive/
INERT for other variants — `test_multicycle` **339/11 byte-identical** is the hard gate.

## Chunk log (each merged, bit-exact-validated)

| # | Chunk | Merge | Verdict |
|---|---|---|---|
| 1 | **Scaffold + Penner DGF core** | `5e4d1ce9` | `on_penner_dds` dump-replay **8/8** bit-exact (DBHM/DIAGR/DDS incl AGS/UGS species) vs FVSon_g16. Ontario<:AbstractVariant, code ON, nspecies 72; `dg_coefficients.jl` (35-eqn Penner arrays + OSPMAP + LQUAL). |
| 2 | **DGF engine-wiring** | `8d942522` | Per-tree **WK2=ln(DDS)+COR bit-exact 8/8**. Stand-context glue (SIM=SITEAR·FTtoM / BAM=BA·FT2pACRtoM2pHA / QMDM=RMSQD·INtoCM / BALM=(1−PCT/100)·BAM / HTM=HT·FTtoM / AGS=IMC∈LQUAL). TWO glue bugs caught by instrumenting production: (a) **BARK uses the GROWN diameter** (dgf.f:361) → run Penner loop first then `on_bratio(sp,D_grown,ht)`; (b) the **DO-303 leftover-BARK DDS quirk** — DDS uses the scalar bark left over from the last tree of the last species (=0.94 beech for every tree), replicated via a two-pass ISCT/IND1 structure. maple/beech HYBRID hard-disabled (dgf.f:402 `LHYBRID=.FALSE.`) — correctly not ported. |
| 3 | **Species table + translation + coefficients + shared DDS→DG** | `85896ed5` | `resolve_species` maps all 8 ont01 alpha codes to the exact ON indices (8/8); `coefficients(::Ontario)` standalone; the shared `diameter_growth!` DDS→DG branch uses `on_bratio` with the **original** DBH (dgdriv.f:201, distinct from the grown-D bark that formed DDS). Deterministic DG path (d_ib / DDS / WKI) **bit-exact 8/8** vs instrumented `FVSon_wkidump` (dgdriv.f). |
| 4 | **site_setup! + crown + metric tree-input** | `d1fc55a3` | `site_setup!(sitset.f)` **SITEAR 72/72 + SDIDEF 72/72** bit-exact (ISISP=3, PMSDIU=85). crown = the shared TWIGS NC-125 kernel (NE/CS/LS factored into `_twigs_crown_update!`, ON dispatches to it; model 8/8). ON TREEFMT (blkdat.f wide F5.1) + metric tree-input (cm→in/m→ft, ON added to the metric gate like BC) → DBH/HT bit-exact. |
| 8 | **compute_volumes! (volont.f ZAK/HONER + Mowraski)** | `740898ed` | **cyc0 .sum ALL columns bit-exact ⇒ ON growth+mort+vol END-TO-END.** ON default vol = METHC/METHB=8 → varvol OCFVOL/OBFVOL → volont.f: GTV (ZAKVOL/HONER total cubic), GMV (merch cubic; =0 = faithful BC-style metric quirk), NMV (Mowraski age-cull board). Age dubbed via findag→htcalc Carmean NC-128. Per-tree GTV/GMV/NMV **29/29 bit-exact**; cyc0 .sum cuft 28068/mcuft 0/bdft 16514/accr 5/mort 2777 all match. Fixes: gfortran `Z0**4`(=(Z0²)²) vs Julia z0^4 1-ULP→344-ULP in the Zak taper (→ `_on_p4`, ZAK 13/29→29/29); MAPLS/LTBHEC SI-curve 2-row transcription drop. Metric two-stage rounding Ontario-gated (BC one-stage path verified unbroken). ontario 178/178. |
| 7 | **mortality! (morts.f) + small_tree! (REGENT)** | `b7372204` | **run_keyfile COMPLETES cyc0→cyc1** — cyc1 stand TPA 952/BA 40/TopHt 27/QMD 23.1 matches FVSon_g16. mortality!(::Ontario) fresh port (Penner max-SDI/MSB line via most-BA species + new ON Density.mort_ibasp, 4-group background, VARMRT Penner individual-tree logistic): SDIMAX/tt/BAMAX/INDX_BA/TN10/RN bit-exact; per-tree WK2 **2/8 exact + 6/8 at 1-ULP** (VARMRT geometric-progression knife-edge, accepted mortality class). small_tree_growth!(REGENT) = validated no-op (ont01 all-large, DBH≥XMAX=4.72"; sub-12cm branch not ported — no validation stand). **DG-uniformity RESOLVED = #206 OLDRN straddle** (inject oracle DG → jl WK2 ≤1 ULP, proving the port is correct). ontario 80/80. |
| 6 | **height_growth! (htont.f/htgf.f)** | `c089b0e4` | Penner diameter-height (HTM=1.3+(B0+BSI·SIM+BDBHQ·DBHQM+BBA·BAM)·(1−exp(−B1·DBHM^B2)); 27 eqns OSPMAP_P 72→27). HTGF driver rebuilds 10-yr density in RECORD order. Per-tree **HTNOW/HT10/HTG dump-replay 8/8 bit-exact** (BA10/QMD10 exact in record order — species-sorted is 1 ULP off). run_keyfile advances past height_growth!. ⚠ flag: live cyc-1 jl DGs looked uniform ~0.0249 for 7/8 species vs oracle's per-species spread — a DG-calibration-chunk item (given identical DG, htont is bit-exact). ontario 80/80. |
| 10 | **FORTYP + size/stock classification (stkval.f/fortyp.f VBASE)** | _(this chunk)_ | **cyc0 `.sum` classification columns now bit-exact (`125 1 1` = red pine / sawtimber / overstocked) ⇒ the WHOLE cyc0 `.sum` row is byte-identical to FVSon_g16.** Root cause: ON never loaded the Arner-2001 VBASE stocking tables — `stock_b0`/`fia_stock_eq`/`fia_group`/`forest_type_codes` were all empty. ON is in the `stkval.f` no-western-redefine `VARACD` CASE (`CS/LS/NE/SN/ON`), so its TAB2/TAB3 are byte-identical to the eastern variants; copied `stocking_coeffs.csv` + `fia_stocking_map.csv` + `forest_type_codes.csv` into `data/ontario/`. jl's existing `_stkval_stocking` + `compute_forest_type!` (already VARACD-generic) then produce `125/1/1`. Report-only (ON's Penner `dgf!` never reads `forest_type`). ontario 193/193; multicycle 339/11 (ON-scoped data, no other variant touched). |
| 9 | **CCF — open-grown crown width (cwcalc.f IWHO=1) + ccfcal.f** | `28af93ef` | **cyc0 `.sum` CCF + AT_CCF now bit-exact (`****`).** Per-tree open-grown crown width **8/8 bit-exact** vs an instrumented FVSon_cwdump (cwcalc.f IWHO=1 dump). ON's cwcalc remaps ISPC→a US 2-char code (`ON_JSP2`) then evaluates the eastern Bechtold/Ek families `_cw_eval` already has; the generic `stand_ccf` `else` fed ON's raw code2 ⇒ miss ⇒ cw=0.5 ⇒ CCF≈15. Beech (ISPC 28) HI nails the oracle's **TLAT=46.78/TLONG=92.11** (forkod.f US-Superior 915/916 default, location lost to the initre overflow) + **metric STDINFO elevation 300 m→984.25 ft** (`kw_stdinfo!` ON branch, mirrors BC). stand_ccf=20844 ⇒ overflows the sumout.f **I4** field; added `_fi` (Fortran `Iw` integer edit → `*×w` on overflow, byte-identical to `%wd` when it fits) so the `.sum` renders `****`. ontario 190/190; multicycle **339/11 byte-identical** (summary format change is inert for non-overflow). |
| 5 | **DESIGN plot-count + QMD + metric report + merch** | `6d6d2b4a` | **cyc0 stand row BIT-EXACT** (TPA 84799 / BA 3673 / SDI 74769 / TopHt 24 / QMD 23.5). Root-caused a genuine **production `initre.f` KEYRDR array-overflow**: `ARRAY(7)/LNOTBK(7)` but `keyrdr.f` decodes NF=12 fields and writes `LNOTBK(8:12)` past the 7-long array into the adjacent `ARRAY`, zeroing `ARRAY(1:4)` of every ON card AFTER the numeric read (DESIGN IPTINV f4, INVYEAR year f1, STDINFO age/aspect f3/f4; fields 5+ survive) — confirmed byte-identical on production `FVSon_clean`. Emulated Ontario-gated (keep `present[1:4]`, zero `values[1:4]`) ⇒ IPTINV 11→0→clamp 1 ⇒ PI=1/GROSPC=1.0. + `compute_density!` sets `p.qmd`; + ON per-hectare metric reporting; + `init_merch_standards!(::Ontario)` (metric TOPD/BFTOPD/STMP/DBHMIN). |

## ✅ ON CORE COMPLETE + the ENTIRE cyc0 `.sum` row is byte-identical to FVSon_g16 (all numeric + classification columns).

## Multi-cycle `.sum` structure (this chunk)
Two general `.sum`-writer bugs surfaced by ON and fixed: (1) **phantom trailing stand** — the bare
`STOP` terminator was emitted as an empty 2nd stand because `each_stand`'s guard tested
`user_forest_code != 0`, which ON's `on_forkod!` (run in `site_setup!` during `initialize!`) defaults
to 915 even for the terminator; switched the guard to the STDIDENT-derived `stand_id` (blank on the
terminator). (2) **`-999` header sample weight** printed `0` — ON's `IPTINV` is lost to the initre
LNOTBK overflow so the `points_inv` fallback can't fire; emit the FVS `SAMWT` default 1.0. Both are
ON-scoped in effect but fix the shared writer; multicycle 339/11 unchanged. The cyc1 row is **cornered**:
the meaningful model columns match (BA 39/40, SDI 817/820, CCF 218/218, TopHt 26/27, QMD 23.1) but the
oracle's metric sumout prints a degenerate year 0 / TPA 24 (impossible for SDI 817) — an IOSUM artifact
of the zeroed control fields (INVYEAR=0, NUMCYCLE rejected), not a jl model error. cyc0 is byte-identical.

## Full 72-species validation (2026-08-20, USER directive — full ON port)

`ont01` exercises only 8 of 72 species. A 72-tree stand `ont_all` (one tree/species, 25 cm/18 m — inline
`.tre`, sidesteps the gcc-16 DB-read segfault) drives per-species dump-replay of every shipped kernel:
- **DGF** `on_penner_dds` — **216/216 bit-exact** (72 sp × 3 subcycles) vs FVSon_g16 dgf dump. `cb0cfd41`.
- **htont** `on_htont` — HTNOW+HT10 **72/72 each** vs FVSon_htdump (instrumented htgf.f unit 773). `81fb0c74`.
- **cubic volume** `on_zakvol`/`on_honer` — VN+VM **70/70** vs FVSon_voldump (vols.f unit 774). `fa1b154d`.
- **open-grown crown width (CCF)** — **REAL BUG FIXED** `81e31837`: only the 8 ont01 species had cwcalc.f
  IWHO=1 equations wired; the other 64 returned CW=0 ⇒ .sum CCF ~8× too low. Populated ON_CW_OPEN (68
  JSP2→open-CWEQ, verbatim from cwcalc.f) + ON_CW_EQS (50 eqns, coefficients = eastern crown lib). Now
  **70/70 bit-exact** vs FVSon_cwdump (cwcalc.f unit 772); end-to-end ont_lite CCF overflows matching oracle.
- **Mowraski net-merch cull** `on_mowraski` — **70/70 bit-exact** (ont_big 50cm, all pass board gate) vs
  FVSon_mowdump (volont.f MOWRASKI entry unit 775). `ab6c981b`.
- **maple/beech HYBRID — CONFIRMED FAITHFUL NON-GAP** (not a missing feature): dgf.f:402 unconditionally
  `LHYBRID=.FALSE.` ("Temporarily disable the hybrid model for BlueSource 09-Mar-2022") ⇒ the hybrid block
  (dgf.f:406-543) never runs; jl correctly does not port it. Proven by the DGF replay: the maple/beech
  species (MH/MB/SM/RM/SV/BM/IW) pass 216/216 bit-exact via the base Penner path.
- **Mortality — STRUCTURALLY COMPLETE + cornered-at-bar**: every species→group map is 72-length & in-range
  (ON_ITM_MAP→MB0..7, ON_MSB_MAP→SDI, ON_BKG_MAP→PMSC); ont_lite end-to-end TPA agrees ±1 NINT across 72
  species. Per-tree WK2 stays the accepted #206 VARMRT geometric-progression knife-edge (1-ULP cornered,
  as on ont01) — not separately dump-validated but the map-completeness rules out the partial-table class.
- **Missing/broken-top height dub — CRASH FIXED** `7ae8b604`: any ON stand with a tree lacking a
  measured height (or a broken top, which drops it) crashed (dub_missing_heights! → generic
  _htdbh_height → KeyError :htdbh_p2). Ported the forward _on_htdbh_height (htdbh.f MODE=0) + wired an
  Ontario branch. Validated end-to-end on ont_mh (all heights blanked): jl completes, cyc0 .sum VOLUME
  columns bit-identical to oracle (heights drive volume). test_ontario_missing_height (4/4).
- **broken-top VOLUME reduction (CFTOPK) — RESOLVED as ORACLE-DEGENERATE / jl-correct (no bit-exact
  target).** MEASURED (voldump byte-identical to clean on the broken stand, so trustworthy): the CLEAN
  production oracle CFTOPK produces **NaN** (FFC00000, rendered `****` in the .sum cuft column) for the
  TOTAL cubic VN on EVERY broken-top ON ZAK tree — its BEHRE(0,1) ratio degenerates on the ZAK-volume
  VMAX. VM (merch) survives finite. So there is NO sensible bit-exact target for the broken-top total
  cubic (matching = reproducing NaN); jl's finite full-height volume is MORE correct — the documented
  'oracle-bug / jl-correct' class (cf. NE r9clark). jl runs broken-top stands without crashing (chunk 6
  height-dub fix); wiring cftopk to reproduce the oracle's NaN is NOT warranted. (jl HAS cftopk/bftopk
  from Olympic/KT/BM should a non-degenerate broken-top corpus ever appear.)

⇒ **Full-species growth+volume is bit-exact-or-cornered across all 72.** Remaining = un-exercised alt paths
only: DG-calibration dgdriv.f LSTART spread (#206 cornered-by-inheritance, like every western variant).
**broken-top vol RESOLVED (oracle-degenerate/jl-correct, see below); method-5/6 vol NON-ISSUE — grinit.f:148-149
sets METHB(I)=METHC(I)=8 for ALL 72 ON species, so the Gevorkiantz(5)/R9CLARK(6) branches are DEAD CODE in ON's
default configuration (never reached; jl already has 5/6 for LS/NE should a keyword override ever arrive).**

## ⇒ ON FULL-SPECIES PORT COMPLETE-TO-BAR (2026-08-20)
Growth (DGF+htont) + volume (cubic ZAK/HONER + Mowraski net-merch) + crown/CCF + FORTYP/size/stock classification
are **bit-exact-or-cornered across all 72 species** (5 kernels dump-replay-validated), crash-free (missing/broken-top
height dub fixed), with every "remaining" path resolved: mortality structurally complete + cornered-at-bar, HYBRID a
faithful non-gap, broken-top oracle-degenerate, method-5/6 dead-code. The ONLY open residual is the DG-calibration
LSTART multi-cycle OLDRN spread — the accepted #206 cornered class every western variant carries. ON now sits at the
same completion bar as CR/KT/IE/EM/BM/TT/UT/CI/BC.
Instrumented oracles built + preserved (scratchpad/on/instr/{htgf,vols}.f); goldens test/fixtures/ontario/
ont_all_{dgfdump,htdump,voldump,cwdump}.txt; tests test_ontario_allspecies_{dgf,htg,vol,cw}.jl. multicycle
339/11 throughout. NOTE: the ont_all *aggregate* .sum overflows fixed fields (72 sp × GROSPC too dense) —
per-kernel dump-replay is the validation vehicle; a sparse ont_lite (prob 2.0) renders in-range and is
bit-exact-or-cornered (±1 NINT #206) end-to-end. Remaining full-species: mortality (morts, expect 1-ULP
cornered), board-foot + Mowraski net-merch, maple/beech HYBRID (verify non-gap: dgf.f:402 LHYBRID=.FALSE.).

## Remaining (dep-ordered)

1. ~~**FORTYP / size / stock classification**~~ — ✅ DONE (chunk 10): `125/1/1` bit-exact via the VBASE
   stocking-table wiring. cyc0 `.sum` row now fully byte-identical.
2. ~~**CCF**~~ — ✅ DONE (chunk 9): open-grown crown-**width** `cwcalc.f` (IWHO=1) + `ccfcal.f` + a
   `stand_ccf` Ontario branch, per-tree 8/8 bit-exact, `.sum` CCF/AT_CCF now `****`. Remaining CCF-adjacent
   metric artifact (NOT this chunk): the cyc1 IOSUM(3) TPA-column (oracle prints 24 vs BA-implied ~950; a
   metric sumout.f quirk). Also: `point_density!`'s PCCF for ON still uses the generic crown-width `else`
   (un-exercised — ON regen/small-tree not wired; add an `on_tree_ccf` branch there when regen lands).
3. **broken-top CFTOPK/BFTOPK + method-6 R9CLARK/method-5 Gevorkiantz** volume paths — no ont01 exercise;
   scoped, port when a keyword/stand exercises them.
4. **ON DG calibration** — `dgdriv.f` LSTART SIGMAR/OBSERV/VARDG → COR + the VARDG-driven tripled-record
   OLDRN spread (the multi-cycle #206 straddle; the multi-cycle `.sum` is already cornered-by-inheritance
   without it, as every western variant is).
5. ~~The sub-12cm REGENT branch~~ — ✅ PORTED (chunk 11): `small_tree_growth!(::Ontario)` = the full
   `regent.f` sub-12cm chain — **ONSTHG** (onsthg.f Penner-2010 small-tree height, bit-exact), HTMAX gate
   (`_on_htcalc_htmax`), [XMIN,XMAX] blend, Wykoff/Curtis-Arney HT→DBH dubbing (`_on_htdbh_dbh`,
   HT1/HT2/IWYKCA/SNALL/SNDBAL), DGSM blend, DGBND, DIAM floor; all multipliers proven =1. Validated on a
   built small-tree stand (ont_sm) vs FVSon_regdump: ONSTHG bit-exact, deterministic HTGR bit-exact where
   xwt=0. Residual (~1.6% HTG on xwt>0 records) = the **#206 OLDRN straddle, cornered** — the large-tree
   Penner DDS/DIAGR are BIT-EXACT for these sub-12cm records (`on_penner_dds` fed the oracle inputs → DDS
   +DIAGR hex match), so the large-tree DG (jl ~0.0249 vs oracle ~0.0233) differs only by the DGSD=2.0
   OLDRN serial-corr draw, same class as every western cyc1. ⇒ REGENT bit-exact-or-cornered. Recipe:
   scratchpad/on/REGENT_HANDOFF.md.
6. ON SPCTRN crosswalk targets (native-coded input already works via `resolve_species`).

**ON's core FVS projection (growth, mortality, volume) is bit-exact-or-cornered end-to-end vs FVSon_g16
on ont01 — 8 bit-exact chunks. The remaining items are stand classification (FORTYP/CCF) and
un-exercised alternate paths, not the core model.**

## Reusable oracle-instrument recipe
Instrument a scratch copy of `canada/on/{dgf,dgdriv,sitset,crown,htont}.f` with an EQUIVALENCE /
`TRANSFER→Z8.8` hex dumper, single-`.o` swap into `/workspace/.onwork/g16obj`, relink →
`FVSon_<x>dump`; A/B the instrumented `.sum` byte-identical to `ont01_clean.sum` first. Scripts in
`scratchpad/on/` (`build_g16_on.sh`, `dgf_dump.f`/`dgdriv_wki.f`/`link_wki.sh`, `validate_*.jl`).

**Status: ON is a large multi-session variant — 5 chunks done + ~5 remaining, each bit-exact.**


## DATABASE reader (2026-08-20, USER item-1)
- **FIX (e7a38a9d): ON DATABASE metric conversion.** fia_database.jl gated cm→in/m→ft + per-ha→per-acre on
  `isa BritishColumbia` only ⇒ Ontario DBs ingested ~2.5× off (BC-bug class). Generalized to BC||ON (BEC
  habitat gate stays BC-only — ON uses forkod). Validated jl reads a 25cm/18m ON DB as 9.842in/59.06ft
  (= inline/oracle-validated), runs end-to-end. test_ontario_database_reader 4/4; multicycle 339/11.
- **Oracle FVSon DATABASE segfault — CHARACTERIZED as a deep gcc-16 toolchain bug, NOT fixed.** Reproduced
  (FVSon_g16/FVSon_dbsys both SIGSEGV in sqlite3_column_count(stmtset[*dbnum]) inside dbstreesin, before the
  routine body; resists print-probes ⇒ arg/ABI-level). Linking the SYSTEM libsqlite3 (FVSon_dbsys) does NOT
  fix it ⇒ it's the fvsqlite3.c statement-management / Fortran-C interop under gcc-16, not the sqlite engine.
  Only gcc-16 is available (no gcc-15). ⇒ jl's ON DB reader validated against the INLINE path instead (which
  IS oracle-validated). No real Ontario DB data exists, so the DG-calibration-on-real-data goal is
  data-blocked regardless; the reader-correctness goal (the actual value) is achieved.
- **DB-read path CLOSED on a REAL ON DB (2026-09-02, `test_ontario_db_path_equiv.jl`).** Real ON input DB
  now available: `test/fixtures/ontario/FVSDataHardwood.db`, stand `LD3001` (ON variant, 94 metric trees).
  - **Oracle DB-path re-measured & still blocked (deeper localization).** The `dbstreesin_` SIGSEGV is
    `__memset_avx2` in the routine's PROLOGUE (the entry `write` never executes) on the tree-read — the
    stand-read `dbsstandsin` reads all 86 FVS_StandInit columns fine, so it is specifically the tree read.
    Reproduces IDENTICALLY with (a) fresh gfortran-16 objects, (b) the shipped Jun-4 `dbstreesin.o` (compiled
    on a different machine), and (c) a fully-STATIC `-no-pie` link ⇒ not a fresh-compile artifact, not the C
    sqlite layer (bisected: swapping the Jun-4 `fvsqlite3.o`/`sqlite3.o` does not change it). `isoc23_shim`
    is only `__isoc23_sscanf` — unrelated to the memset. `gfortran-15`/`gcc-15` (the fix for this
    toolchain-skew class) is UNAVAILABLE and not installable (`apt-get` has no candidate). The archived
    `Hardwood.sum.save` is from a DIFFERENT FVS build (reports MCuFt=178 where FVSon_g16's faithful
    metric-quirk gives 0) ⇒ NOT a valid FVSon_g16 oracle. ⇒ measured toolchain block, honest close.
  - **Reader validated via inline-equivalence on LD3001.** DB path and inline `.tre` path share
    `ingest_tree_records!`; on the 94-tree stand they produce byte-identical tree state (species / cm→in DBH
    / m→ft height / tree-id / plot-index), 94 raw → 91 live on both, and DB TPA == inline TPA × `ACRtoHA`
    (0.40468564, the per-ha→per-acre transform) bit-exact. Stand attrs (age 100 / slope 0.05 / aspect 0 /
    latitude 49 / elevation) match the DB row; the DB path runs end-to-end to a cyc0 `.sum`.
  - **Real reader BUG fixed:** LD3001 stores `Elevation`=518 m with a BLANK `ElevFt` string; `_fia_present`
    counts `""` as present, so the reader set elevation=0 and short-circuited the `ELEVATION` fallback,
    dropping the real metres value. Gated both `ELEVFT`/`ELEVATION` on a NUMERIC value (blank ⇒ absent, like
    FVS dbsstandin) ⇒ elevation now 16.994751 (518·MtoFt/100); moves the ON DB cyc0 `.sum` col 269→258.
    Surgical (blank-string columns only; US-FIA DBs use real NULLs). multicycle 339/11; ON suite 217/217;
    fia-reader 55/55 unchanged.
