# FVS-Southern decision flow — branch-level detail

_Last checked against the code on 2026-12-27._

This file goes one level below [DECISION_FLOW.md](DECISION_FLOW.md). For each main routine of the Southern variant (SN) it lists
the decision branches, the condition that switches each one on, and whether FVSjl has it. A routine can exist in FVSjl and still
miss a branch that no test reaches; several faults were found that way. Notes such as "bit-exact" and commit numbers are from the
time the branch was ported.

Legend: ✅ ported and compared with live FVS · 🟡 partly · ⛔ not ported · ⚪ does nothing in FVS either, so FVSjl leaves it out.

Fortran refs are `file.f`; FVSjl refs are `src/...`.

---

## INITRE — input (`initre.f`) → `initialize()`

| branch / condition | effect | status |
|---|---|---|
| keyword loop: dispatch each card by name | sets all run options | ✅ `engine/keyword_dispatch.jl` |
| STDINFO field 1 (forest code) | lat/long/elev defaults (FORKOD) | ✅ |
| LOCATE (option 113) | TLAT/TLONG/ISTATE/ICNTY when given (FORKOD only fills zeros) | ✅ `kw_locate!` (kw-gap; Hopkins crown index, WS NINT latitude class; `test_kwgap` locate) |
| SPCODES (option 50) | JSP alpha codes: ⌈MAXSP/20⌉ 20A4 records (IS=0) or one (single species); IS<0 ⇒ FVS04; after TREEDATA ⇒ FVS07 | ✅ `kw_spcodes!` (rebuilds `coef.code_alpha` ⇒ tree decode + SpeciesFVS; `test_kwgap` spcodes) |
| DATASCRN (127) / TREEDATA fields 3-5 (4) | input DBH screen: drop a screened-species record with DBH<SDLO or ≥SDHI; always drop DBH<0.0001 after the HT<4.5∧DBH=0 ⇒ 0.1 dub (intree.f:457-490) | ✅ `_kw_screen!` + `ingest_tree_records!` (.tre and DB paths; `test_kwgap` datascrn) |
| CWEQN (option 9) | per-species user crown-width equation (cwidth.f:67-74) | ✅ `kw_cweqn!` → `cweqn_crwdth` inside `tree_crwdth` (`test_kwgap` cweqn) |
| DEFECT (option 119) | DBH-class CFDEFT/BFDEFT curves; field 3 > 0 ⇒ IGNDEF clears input defect (initre.f:478-481) | ✅ `kw_defect!` (+ western `west_vols_defect!`; `test_kwgap` defect) |
| PTGROUP (option 142) | named point groups IPTGRP/PTGNAME | ✅ `kw_ptgroup!`; used by SETPTHIN in `cuts!` |
| SPLABEL / AGPLABEL (31/32), LBDSET at INITRE end | label sets; unlabelled groups get the stand set; no SPLABEL ⇒ stand set = ∪ AG labels | ✅ `kw_splabel!`, `kw_if!` AGPLABEL, `apply_label_sets!` (`test_kwgap` labels) |
| IF/THEN … ALSOTRY … ENDIF (evtact.f) | ALSOTRY closes the group and opens an alternative; single-stand EVMON schedules only the first group (evmon.f:262); outside IF ⇒ FVS16, >9 legs ⇒ FVS22 | ✅ `kw_if!` (`test_kwgap` alsotry; stock oracles SIGSEGV here — evtact.f:116) |
| STANDCN (121) | DBCN → FVS_Cases.Stand_CN (value at DBSCASE(1)) | ✅ (`Control.stand_cn`/`case_cn`) |
| CFVOLEQU / BFVOLEQU / ADDFILE(blank) | FVS46 / FVS45 / FVS04 | ✅ errgro rows; ADDFILE with a unit number reads on from that file (`switch_input!`, test_addfile.jl) |
| CHEAPO | unit-JOSUME econ records (ECVOLS, ECREMS, ECOPLS, ECEND, ECLBL) | ✅ src/io/report_cheapo.jl |
| DELOTAB | printed-table suppression | ⚪ KNOWN_NOOP (no DB/.sum effect) |
| ORGANON (OC/OP ORIN block) | ORGINFO/ORGVOLS/INPFILE/OSUCFVOL/OSUBFVOL/ORGOFF | ✅ ported (INPFILE = ORG_INTREE, organon_intree.jl); ORGINFO version 3 (SMC) ✅ in OP (`test_op_smc.jl`) |
| STDINFO field 2 = habitat (`HABTYP`/`HBDECD`) | numeric ⇒ index into 320-entry SNECU table; alpha ⇒ uppercased exact match; else default #122 "231DD" | ✅ `variants/southern/habitat.jl` |
| SITECODE / site-species (`SITSET`) | per-species site index array | ✅ `site_index.jl` |
| DESIGN / sample design | TPA expansion factors | ✅ |
| INVYEAR / NUMCYCLE / TIMEINT | cycle calendar | ✅ |
| thinning/harvest keywords (THIN*/SALVAGE/SPECPREF/…) | schedule CUTS + set cut modifiers | ✅ all methods and modifiers, see the **CUTS** section below |
| MORTMULT | mortality-rate multiplier (+ DBH window) | ✅ `active_mort_mult` (background rate, D1≤DBH<D2; bit-exact windowed + windowless, test_multipliers.jl) |
| FIXDG / FIXHTG | one-shot DG/HTG scalers (grincr.f:451) | ✅ `apply_fix_scalers!` (species×DBH window, scales tripled DG/HTG; bit-exact, test_fix_scalers.jl) |
| HTGSTOP / TOPKILL | top-damage events (htgstp.f) | ✅ `htgstp!` (HTG scale / top-kill + NORMHT/ITRUNC/crown; deterministic bit-exact, test_htgstp.jl) |
| FIXMORT | forced-mortality override (morts.f:781) | ✅ `apply_fixmort!` normal path (replace/add/max/mult; + TPAMRT-before-FIXMORT ordering) **+ full concentration** (PRM(6): KBIG size 10/20, KPOINT points 1, both 11/21): XMORE-pool then whole-record reallocation by ∓grown-DBH `_rdpsrt!` / point-by-point / size-within-point (morts.f:838-1012); bit-exact vs Fortran on the 11-point base stand (test_fixmort.jl) |
| MSB / FFERT | option activities | ✅ `msb_mortality!` (MORTMSB, `test_mortmsb.jl`) and `fertilizer_growth!` (FERTILIZ, `test_fertiliz.jl`) |
| BAMAX (SETSITE basal-area max) keyword | sets LBAMAX + BAMAX | ✅ BAMAX card, and SETSITE through `apply_setsite!` |

## NOTRE / SETUP — build records (`notre.f`, `setup.f`)

| branch | effect | status |
|---|---|---|
| expand tree records by sample design | live `TreeList` (SoA) | ✅ `notre!` |
| RNG seed (`GETSED`) | faithful LCG seed | ✅ `FVSRng` |
| DGCONS / site-dep DG constants | `calib.dg_const`, `atten` | ✅ `dgcons!` |
| SDICHK over-dense reset (`sdichk.f`) | if TPROB>(PMSDIU+0.05)·max ⇒ reset all SDIDEF | ✅ `sdi_max_check!` |
| LSTART DG calibration (`DGDRIV` cal pass) | per-species COR from input DG | ✅ `calibrate_diameter_growth!` |

---

## Per-cycle REPORT step (before growing)

| routine | branches | status |
|---|---|---|
| `CRATET` | dub HT=0 trees; resolve broken-top NORMHT; LSTART dub-crowns; ITRN==0 / TPROB≤0 early returns | ✅ `dub_missing_heights!` (init); per-cycle re-dub only matters with regen |
| `VOLS` | per-tree cuft (R8 Clark) / merch MCF (D≥DBHMIN) / sawtimber SCF / board-ft (Scribner); topkill CFTOPK/BFTOPK | ✅ `compute_volumes!` — reads per-stand merch standards (`Control.sp_*`, populated at LSTART by `init_merch_standards!`) so VOLUME/BFVOLUME overrides take effect |
| VOLEQNUM | per-species cubic NVEL volume-equation override (initre.f:5061) | ✅ `kw_voleqnum!`; cubic and board equation numbers separately (fields 2 and 3), every NVEL number the build accepts; the few numbers live has no answer for stop with an error |
| VOLUME / BFVOLUME | per-species cubic / board-foot merch-standard override (volkey.f) | ✅ `kw_volume!`/`kw_bfvolume!` → `apply_volume_overrides!`. DBHMIN gate (`test_volume_override.jl`) + BFVOLUME bit-exact via BFPFLG=0 separate board call + Region-8 zeroing (`test_bfvolume.jl`) |
| MCDEFECT / BFDEFECT | per-species cubic / board-foot defect curves (CFDEFT/BFDEFT, sdefet.f + FVSsn vols.f) | ✅ `kw_mcdefect!`/`kw_bfdefect!` → `Control.sp_cf_defect`/`sp_bf_defect`; cubic cuts pulpwood by ICDF%, board cuts BFV+SCFV by IBDF%, then MCFV=PULPV+post-board SCFV — all via ALGSLP over DBHCLS in `compute_volumes!`; bit-exact vs Fortran incl. the coupled case (`test_mcdefect.jl`). Per-tree DEFECT input also ported (basdam.f damage codes 25/26/27 → t.defect, `test_pertree_defect.jl`); the CFLA form model (MCFDLN/BFFDLN) is ported too |
| `CWIDTH` | crown-width by species eq; CWEQN user equation first when set (cwidth.f:67-74) | ✅ |
| `STATS`/`DISPLY`/`SUMOUT` | stand stats + `.sum` row | ✅ `io/summary.jl` |
| `EXTREE`/`CVGO`/`MISPRT`/`RDPR`/`BRPR` | tree list, cover, mistletoe, root disease and rust reports | tree list, cover, mistletoe and root disease tables ✅ in the database; cover and root disease also as text (`output = :out`); the rest of the text report ⛔ not written yet, planned in phase 4 ([ROADMAP.md](ROADMAP.md)) |

---

## GROW step — `GRINCR` then `GRADD`

### `CUTS` — scheduled thinning / harvest (`cuts.f` + `cutstk.f`) → `cuts!`

Runs at the top of `GRINCR` (before `DGDRIV`). The keyword dispatch (`cuts.f` computed-GOTO
on `ICFLAG`/`IACTK`) is **destructured below into atomic methods + modifiers**, each with port
status. `ICFLAG = IACTK − 220` for cut activities; modifiers use `IACTK` 201–206.

**Cut methods** (each removes TPA/BA over an eligibility class, ranked by `RDPSRT`):

| keyword | ICFLAG | cuts.f label | semantics | status |
|---|---|---|---|---|
| THINBTA | 3 | label_200 | from below to residual **TPA** | ✅ `_thin_sorted!` |
| THINATA | 4 | label_225 | from above to residual **TPA** | ✅ `_thin_sorted!` |
| THINBBA | 5 | label_250 | from below to residual **BA** | ✅ `_thin_sorted!` |
| THINABA | 6 | label_275 | from above to residual **BA** | ✅ `_thin_sorted!` |
| THINDBH | 8 | label_325 | proportional cut of a **DBH class** to residual TPA/BA | ✅ `_thindbh!` |
| THINAUTO | 1 | label_150 | auto-thin to FULSTK when stocking exceeds a trigger | ✅ `_thin_auto!` (`test_thinauto.jl`) |
| THINPRSC | 7 | label_300 | **prescription** thin (per-DBH-class residual table) | ✅ `_thinprsc!` |
| xSALVAGE | 9 | label_300 | **salvage** dead/damaged trees | ⚪ no upper-cased card can match this name (`keywds.f:27`). The `SALVAGE` card is the FFE one: ✅ `apply_salvage!` (removes snags) |
| THINSDI | 10/14/16 | label_400 | thin to a target **SDI** | ✅ `_thin_sdi!` |
| THINHT | 12 | label_325 | thin a **height** class | ✅ `_thindbh!` with the height window |
| THINCC | 11 | — | thin to a target **crown cover** | ✅ `_thin_cc!` |
| THINMIST | 13 | label_450 | mistletoe (DMR-based) thin | ✅ `_thin_mist!` |
| THINRDEN | 14 | label_400 | **relative-density** thin | ✅ `_thin_rden!`; `THINRDSL` (SILVAH relative density) ✅ `_thin_rdsl!` |
| SETPTHIN/THINPT | 15 | label_475 | **point** (plot-specific) thin | ✅ `_setpthin!`, `_thin_pt!` |
| THINQFA | 17 | label_350 | **Q-factor** (per-class diameter-dist) thin | ✅ `_thin_qfa!` |

**Cut modifiers** (set state the cut loop reads — do NOT remove trees themselves):

| keyword | IACTK | cuts.f label | effect on the cut | status |
|---|---|---|---|---|
| SPECPREF | 201 | label_1200 | per-species **cut preference** → reorders RDPSRT (which species go first) | ✅ `_apply_specpref!` + IORDER term in the `_thin_sorted!` key — cut_specpref year-2000 removal bit-exact vs Oracle A (single-species path; the species-GROUP path ✅ via SPGROUP — _cut_eligible threads sp_groups; THINDBH −1 bit-exact) |
| TCONDMLT | 202 | — | thin-**condition multiplier** (scales the trigger) | ✅ (`test_tcondmlt.jl`) |
| YARDLOSS | 203 | label_1325 | **yarding loss** → removed-volume accounting | ✅ `_cut_yard_loss!`; the lost wood goes to the FFE fuel pools |
| SPLEAVE/LEAVESP | 206 | label_1340 | **leave** named species (exclude from cut) | ✅ `_apply_spleave!` (`test_spleave.jl`) |
| SPGROUP | (125) | initre.f:4726 | define **species groups** (name + next-record species list) referenced by a −N species field | ✅ `kw_spgroup!` + `sp_field_matches` wired into FIXDG/FIXMORT/HTGSTP/MORTMULT/CRNMULT/TREESZCP/SPECPREF (test_spgroup.jl) |
| CUTEFF | (52) | — | default **cutting efficiency** | ✅ (`test_cuteff.jl`); `MINHARV` ✅ (`test_minharv.jl`); `PRUNE` ✅ `_cuts_prune!` |

| shared cut-loop branch | effect | status |
|---|---|---|
| `CLSSTK` class stocking (TPA jtyp=1 / BA jtyp=2) over eligibility window | budget | ✅ `_clsstk` |
| `RDPSRT` size rank (−DBH below / +DBH above) **+ IORDER[sp]** (SPECPREF) then whole-record removal ×cuteff | selection | ✅ `_rdpsrt!`, the same sort as Fortran, ties included |
| `TREDEL` compact removed (PROB≤0) records | RNG alignment + post-thin physical layout | ✅ `tredel_compact!` (swap-from-end: smallest-index vacancy ← largest-index survivor; faithful `tredel.f`. commit 625b970. No `.sum` change vs the old order-preserving `compact_live!` for single-thin — mortality/growth read RNG in `sort_key` order, not physical — but it reproduces the oracle's exact layout for a 2nd thin's TREDEL) |
| **post-thin DGSCOR traversal order** on the compacted set | stochastic draw alignment | ✅ fully closed (commit c705810): after TRIPLE, `REASS` rebuilds IND1 as U,C,L (FVSjl `sort_key`), but `SETUP`/spesrt is not re-run every cycle — a TREDEL removal triggers a rebuild to ASCENDING PHYSICAL order (no REASS). Fix = reset `sort_key[i]=i` after `tredel_compact!`. s29_thinbta `.sum` now BIT-IDENTICAL to Fortran every row. (Supersedes the earlier 29bea70 TRIPLE-interleave note.) |
| removed-volume columns (rem_tpa/cuft/mcuft/scuft/bdft) | `.sum` reporting | ✅ |

### `DGDRIV` — diameter growth (`dgdriv.f`) → `diameter_growth!`

| branch / condition | effect | status |
|---|---|---|
| `LSTART` (label_100) | **calibration pass** (once): predict DDS for input trees, derive per-species COR, set OLDRN | ✅ `calibrate_diameter_growth!` |
| ↳ IDG=1 or 3 | convert input DG to inside-bark | ✅ |
| ↳ poor-sample abort (fn<fnmin) | skip species calibration (SIGMA=SIGMAR) | ✅ **covered** — hit by ~135 single-species stands (few measured-growth trees); congruent (MCOV probe sweep). csnxx<0 sub-case is a degenerate negative-variance guard (unhit). |
| ↳ DGSD≥1 ⇒ set OLDRN residuals (BACHLO draws) | reproducible per-tree noise | ✅ |
| normal cycle: `MULTS(7)` cov, `AUTCOR` | serial-correlation params (σ,ρ) | ✅ `serial_correlation.jl` |
| `DGF(DBH)` | predicted ln(DDS) per tree | ✅ `dgf!` |
| `MULTS(1)` XDMULT | DG multiplier keyword (BAIMULT) | ✅ `active_multiplier(:bai)` → DDS·XDMULT; bit-exact vs Fortran |
| ICYC==1 special | first-cycle DG handling | ✅ |
| `LDGCAL[sp]` | apply species COR or not | ✅ |
| **`LTRIP` true** ⇒ deterministic tripling DG (central/upper/lower × `MISDGF`) | 3 weighted DGs | ✅ `triple_records!` stash |
| **`LTRIP` false** ⇒ `DGSCOR` serial-correlated DG (ssigma, frm, rho, OLDRN) × `MISDGF` | stochastic single DG | ✅ (this is the cyc3+ OLDRN tail source) |
| `MISDGF` mistletoe DG reduction | ×DG | ✅ in the variants with mistletoe; ⚪ in SN |
| **Fort Bragg (IFOR=20)**: dg5 special DG (sp 8/13), ATTEN override (2056/689), special bark (sp 5,6,8,11,13) | longleaf/loblolly growth | ✅ `dgf!`/`dgcons!` (dgf.f:515) — s30 bit-exact |
| **bark source** (BRATIO) for DG / volume / mortality | inside-bark conversion | ✅ unified to one per-stand `calib.bark_a/bark_b` (was two duplicate tables) |

### `HTGF` — height growth (`htgf.f`) → `height_growth!`

| branch / condition | effect | status |
|---|---|---|
| `MULTS(2)` XHMULT | HTG multiplier keyword (HTGMULT) | ✅ `active_multiplier(:htg)`; bit-exact |
| PROB≤0 ⇒ skip | dead record | ✅ |
| `HTCALC` mode 0 | back out tree AGE from current HT on Chapman-Richards curve | ✅ |
| `HTCALC` mode 9 | 5-yr HT increment from that age | ✅ |
| htmax−hti ≤ 1 ⇒ tiny floor, goto apply | near-max-height cap | ✅ |
| crown-ratio modifier `hgmdcr` (≤1) | scale HTG | ✅ |
| relative-height modifier (AVH>0, relht≤1.5) | scale HTG | ✅ |
| `htgmod` clamp [0.1, 2.0] | bound modifier | ✅ |
| HTG floor 0.1 | min growth | ✅ |
| **HT+HTG > SIZCAP[sp,4] ⇒ HTG=max(SIZCAP[sp,4]−HT, 0.1)** | species height cap | ✅ height_growth! (htgf.f:286-288, both growth paths); set by TREESZCP field 5 |
| `LTRIP` ⇒ repeat caps for upper/lower records | tripled HTG | ✅ |
| HTCONS entry: HTCON from HCOR2 calibration | per-species HT calib | ✅ (`htg_cor`, =0 for snt01) |

### `REGENT` — small-tree growth (`regent.f`) → `small_tree_growth!`

| branch / condition | effect | status |
|---|---|---|
| `LSTART` (label_40) | calibration of small-tree HT | ✅ |
| `MULTS(3/6)` XRHGRO/XRDGRO | regen HT/DG multipliers (REGHMULT/REGDMULT) | ✅ `active_multiplier(:regh/:regd)`; ±1 vs Fortran on regen cycles |
| `lestb` (establishment mode) | grow newly-established trees only (i≥itrnin), random CR draw, FINT≤5 split | ✅ inside `establish!` (phase 2 in `src/engine/establishment.jl`) |
| d ≥ xmx (=3") ⇒ skip (large tree) | hand off to DGF | ✅ |
| MANAGD==1 ⇒ ddum=1 | managed-stand modifier | ⚪ `DDUM` is only printed in debug output (regent.f:307) |
| `lskiph` height-skip vs HTCALC blend | height path select | ✅ |
| htmax−h ≤ 1 ⇒ floor | near-max | ✅ |
| [xmn,xmx] weight blend with large-tree HTG (xwt; d≤xmn or lestb ⇒ xwt=0) | small/large blend | ✅ |
| htgr floor 0.1 | min | ✅ |
| DGSD≥1 ⇒ BACHLO ±noise (uses ESRANN in estab) | reproducible noise | ✅ (RANN here, ESRANN in `establish!`) |
| HTDBH inverse (height→dbh) | derive DG from HT growth | ✅ `_htdbh_dbh` (incl. **Fort Bragg IFOR=20 p2/p3/p4 override** for sp 6/8/11/13 — htdbh.f:145) |

### `MORTS` — mortality (`morts.f`) → `mortality!`  *(see DECISION_FLOW.md §3)*

| branch / condition | effect | status |
|---|---|---|
| RMSQD==0 ⇒ reset line; PMSDIL/U rescale | init | ✅ |
| ICYC>1 & |t−TPAMRT|>1 ⇒ reset self-thinning line | per-cycle recompute | ✅ ported (mortality.jl tpa_mort) — resets after thinning/ingrowth; closed stands persist |
| SDIMAX<5 ⇒ background (Hamilton) only | sparse stand | ✅ |
| t>t85d0 ⇒ tn10=t85d10 (over-dense) | strong self-thin | ✅ |
| t55d0<t≤t85d0 ⇒ solve self-thinning line (iterate treeit) | intermediate | ✅ |
| t≤t55d10 ⇒ tn10=t (none) | low density | ✅ |
| per-tree rip = Hamilton ri or rn; XMMULT window (MORTMULT) | rate | ✅ MORTMULT wired to bg_tokill (background rate only + DBH window D1≤DBH<D2, active_mort_mult, morts.f:518/524) |
| `VARMRT` distribute (t−tn10) toward suppressed | kill assignment | ✅ |
| QMD-convergence: recompute d10n, re-iterate ≤10 | end-QMD fixed point | ✅ |
| **MSB alternate mortality** (d10>QMDMSB ⇒ MSBMRT) | extra mortality | ✅ `msb_mortality!` (only with MORTMSB; QMDMSB=999 otherwise) |
| **SIZE-CAP mortality** (d+g≥SIZCAP[,1] & IFIX(SIZCAP[,3])≠1 ⇒ kill floor P·SIZCAP[,2]·FINT/5) | cap big trees | ✅ `size_cap_mortality!`, one function for all variants; set by TREESZCP; G=(DG/BARK)·(FINT/5) outside bark |
| **BAMAX enforcement** (scale kills until BA≤BAMAX) | density BA cap | ✅ (commit aedecd1 — was the multi-cycle gap) |
| FIXMORT keyword | forced mortality | ✅ `apply_fixmort!` after BA-check; TPAMRT locked before it (normal + KBIG size + KPOINT point + combined concentration, all bit-exact) |
| TPAMRT = surviving TPA | next-cycle reset basis | ✅ `density.tpa_mort` |

### `TRIPLE` + `REASS` — record tripling (`triple.f`) → `triple_records!`

| branch | effect | status |
|---|---|---|
| only when `LTRIP` & ITRN>0 (cyc1-2) | split each live tree into 3 | ✅ `control.icl4` (2 by default; NOTRIPLE, NUMTRIP) and records ≤ maximum ÷ 3 |
| central 0.60 / upper 0.25 / lower 0.15 weights | record probs | ✅ |
| weight<0.2 ⇒ break (skip degenerate) | guard | ✅ |
| ITRN*=3, IREC1*=3, REASS reindex | record bookkeeping | ✅ |
| **append layout**: new records go to `ITRN+2i-1` (.25) and `ITRN+2i` (.15) — BOTH per parent contiguous, NOT all-uppers-then-all-lowers | physical record order CUTS/TREDEL walk | ✅ `u=nlive+2i-1; l=nlive+2i` (commit 29bea70 — was grouped; only surfaced under a thin: cut record set diverged from oracle) |

> The within-species RNG order is `sort_key`-driven (species_sort), so the grouped layout was still bit-exact for **unthinned** stands; the wrong *physical* append order only diverged once `TREDEL` (after a from-below thin) walked it. With the interleaved layout the s29 cyc2 THINBTA cut removes the IDENTICAL 79 record positions as the oracle.

### `ESNUTR` / `ESTAB` — regeneration / establishment (`esnutr.f`, `estab.f`, …) → ✅ PORTED (keyword-driven)

Called once per cycle from `GRADD` (after mortality, before CROWN). SN uses the keyword-driven
establishment model: without an establishment keyword (or sprouting after a cut or fire) no new trees appear.

| node (file) | role | status |
|---|---|---|
| empty/bare-stand engine support | run a NOTREES stand without crashing (all-zero .sum) | ✅ (summary `vtot` init) |
| `ESINIT` (esinit.f) | one-time establishment init at INITRE | ✅ |
| `ESIN` (esin.f) | parse the `ESTAB`…`END` packet: PLANT/NATURAL/TALLY/SPECMULT/… → schedule | ✅ `kw_estab!` |
| `ESNUTR` (esnutr.f) | per-cycle hook: decide if establishment runs (TALLY/PLANT/NATURAL triggers); IDSDAT/≤20-yr window | ✅ `establish!` |
| ↳ sprouting `ESUCKR` (esuckr.f) | stump sprouts after removal of LSPRUT species (ITRNRM≥1) | ✅ `esuckr!` in `src/engine/sprout.jl` (`test_sprout_regen.jl`) |
| `ESPLT1/2` (esplt.f) | per-plot stockability / replication setup | ✅ (single bare plot, MINREP=50) |
| `ESTAB` (estab.f) | create trees from PLANT & NATURAL (MODE 1): est. probability, count, assign | ✅ |
| ↳ helpers `ESSUBH/ESETPR/ESPREP/ESTIME/ESGENT` (estab_helpers.f) | height/age/CR of new trees, generate records | ✅ |
| keyword parsing: `ESTAB`/`PLANT`/`NATURAL`/`TALLY`/`NOAUTOES` | INITRE dispatch → schedule | ✅ |

The table above is the SN model, where trees come only from keywords. The western variants also have the automatic
regeneration model (AUTOES): `ie_autoes_establish!` in `src/engine/establishment.jl`, and `ak_esnutr!` for AK.

### `UPDATE` — apply growth (`update.f`) → inline in `grow_cycle!`

| branch | effect | status |
|---|---|---|
| DBH += DG/bark (bark at pre-growth DBH) | outside-bark DBH | ✅ |
| HT += HTG | height | ✅ |
| NORMHT>0 ⇒ NORMHT grows by HTG·100 (broken-top) | topkill cubic keeps growing | ✅ |
| wki cap (≤PROB) | mortality apply | ✅ |

### `SDICAL` / `SDICLS` — stand max SDI (`sdical.f`)

| branch | effect | status |
|---|---|---|
| BA-weighted SDIDEF over live trees ⇒ xmax | stand SDImax | ✅ `stand_sdimax` |
| IWHO=1 at LSTART ⇒ include dead (IMC==7) records | initial xmax | ⚪ in SN, where every call is `SDICAL(0,…)`; ✅ in CR, which uses it |
| `CLMAXDEN(SDIDEF,xmax)` climate SDImax reduction | shrink for climate | ✅ with Climate-FVS (`src/engine/climate.jl`); ⚪ in SN, whose build has no climate model |
| `!LBAMAX` ⇒ BAMAX = xmax·0.5454154·PMSDIU; else back-solve xmax from BAMAX | BA cap | ✅ (computed in `mortality!`) |
| SDICLS ⇒ SDI class / stand stage bounds | class | ✅ `_sdicls` in `cuts.jl` for the cuts |

### `CROWN` — crown-ratio update (`crown` / crownw) → `crown_ratio_update!`

| branch | effect | status |
|---|---|---|
| LSTART ⇒ dub initial crowns | init CR | ✅ |
| ITRN==0 / TPROB≤0 ⇒ early return | empty | ✅ |
| CRNMLT/DLOW/DHI/ICFLG keyword (per sp / group / all) | CR multipliers | ✅ `active_crn_mult` scales the limited CR change over [DLOW,DHI] (sn/crown.f:319); groups (ISPCC<0) ✅ via SPGROUP/sp_field_matches |
| relsdi = SDIAC/SDIDEF·10 clamp[1,12] | density driver | ✅ |
| acrnew via MCREQN form (5 eqn types `imceqn`) | mean CR | ✅ |
| Weibull draw at diameter percentile | per-tree CR | ✅ |
| ±1%/yr change limit; crown-length cap; clamp[10,95] | bound CR | ✅ |

---

## GRADD-only branches not in the growth core

| routine | role | status |
|---|---|---|
| `MPBCUP`/`DFBWIN`/`MISTOE`/`TMCOUP`/`BWECUP` | insect/disease record edits | ⚪ in SN. In the western variants ✅ mistletoe, Douglas-fir beetle, mountain pine beetle, budworm; tussock moth is rejected (FVS11) as in live |
| `FMMAIN` | **FFE fire effects + fire mortality** | ✅ `fmburn!`, `mortality_and_fire!` and the rest of `src/engine/fire/` |
| `BRTREG`/`RDTREG`/`CLAUESTB`/`ESNUTR` | rust and root disease effects, regeneration | ✅ `BRTREG` is blister rust, `RDTREG` root disease, `CLAUESTB` climate regeneration (`clim_autoestb!`); `ESNUTR` see above |
| `HTGSTP` | HTGSTOP/TOPKILL keyword height edits | ✅ `htgstp!` (act 110/111; + crown.f negative-ICR bypass in crown_ratio_update!) |
| `CVGO`/`CVBROW`/`CVCNOP` | canopy cover | ✅ COVER extension (`src/engine/cover.jl`), not in the SN build |

---

## Reading the table

- A ⛔ or 🟡 row is a gap. Few are left; the list for all variants is in [PORT_STATUS.md](PORT_STATUS.md#known-gaps).
- A ⚪ row is left out on purpose because FVS does nothing there either.
- This file covers SN. The other variants have their own growth, mortality and site routines under `src/variants/`; their branch
  lists were kept in the `<VARIANT>_VARIANT_PORT_AUDIT.md` files, which are work logs.
