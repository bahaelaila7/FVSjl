# FVS decision flow: from input to output

_Last checked against the code on 2026-12-27._

This is a map of one FVS run: which Fortran routine does which step, in which order, and which FVSjl function does the same
work. It names the steps and does not explain their formulas. It was first written for the Southern variant (SN); the order of
steps is the same in all 24 variants, and the growth formulas differ.

- [DECISION_FLOW_DETAILED.md](DECISION_FLOW_DETAILED.md) goes one level deeper and lists the branches inside each routine.
- [ARCHITECTURE.md](ARCHITECTURE.md) explains how the code is laid out.
- [PORT_STATUS.md](PORT_STATUS.md) lists what is not ported.

**Clickable call graphs** (open in a browser; click a node to see what it calls):

| Page | Shows | Made |
|---|---|---|
| [decision_flow.html](decision_flow.html) | the SN routines of the older line-by-line port FVSjulia, 588 routines | 2026-06-30 |
| [decision_flow_fvsjl.html](decision_flow_fvsjl.html) | FVSjl, 2618 routines | 2026-12-27 |

Both are made by `node tools/gen_callgraph.js <srcRoot> <outHtml> <rootsCSV> "<title>" "<subtitle>"`; the root name must be in
capitals (`RUN_KEYFILE`). The status colors come from a hand-kept list in `tools/decision_flow.template.html`. That list is out of
date. It was corrected in the two pages only, so a new run brings the old colors back until the template is corrected.

Every step below is ported unless the text says otherwise. A step of an extension does nothing until the keyword of that
extension is read.

---

## 1. One run

| Step | Fortran | FVSjl |
|---|---|---|
| Next stand of the keyword file, until `STOP` | `main.f`, `fvs.f` | `run_keyfile` (`src/engine/simulate.jl`), `StandReader` (`src/engine/init.jl`) |
| Read keywords and trees | `INITRE` | `initialize!`, `src/engine/keyword_dispatch.jl` |
| Site, habitat and forest codes | `HABTYP`, `FORKOD`, `SITSET` | `site_setup!` and the files of each variant |
| Build the live tree records | `NOTRE` | `notre!` |
| Starting values, calibration of growth to measured trees | `SETUP`, `CRATET`, `DGDRIV` with LSTART | `setup_growth!` |
| Volumes of the inventory trees | `VOLS` | `compute_volumes!` |
| Inventory statistics | `STATS` | `inventory_stats` |
| Repeat for each cycle: report, then grow | `TREGRO` | `write_sum_file` (`src/io/summary.jl`) calls `summary_row`, then `grow_cycle!` |
| Write the database tables | `DBS*` | `src/io/dbs_output.jl` |

Some values pass from one stand to the next in the same file, because FVS keeps them in COMMON (for example the tree format).
FVSjl copies this.

## 2. One growth cycle

Fortran splits the cycle into `GRINCR` (work out the changes) and `GRADD` (apply them). FVSjl has one function, `grow_cycle!` in
`src/engine/simulate.jl`. The order is:

| # | Step | Fortran | FVSjl |
|--:|---|---|---|
| 1 | Stand density | `DENSE` | `compute_density!` |
| 2 | Start of economics and root disease for the cycle | `ECSTATUS`, `RDMN2` | `econ_cycle_start!`, `root_disease_mn2!` |
| 3 | Event monitor, first pass | `EVMON` | `ev_opeval!` |
| 4 | Changes of site values; permafrost (AK) | `SETSITE` | `apply_setsite!`, `apply_permafrost!` |
| 5 | Cover and picture files, before the cut | `CVGO`, `SVS*` | `cover_grincr!`, `svs_grincr!` |
| 6 | Thinning and harvest | `CUTS` | `cuts!`, then density again if trees were cut |
| 7 | Drop records with almost no trees; merge records on `COMPRESS` | `COMCUP`, `COMPRS` | `comcup!`, `apply_compress!` |
| 8 | Event monitor for fire; fire, salvage and fuel treatments | `FMMAIN` and others | `ffe_cycle_acts!`, `apply_salvage!`; the fire itself is in step 14 |
| 9 | Economics status, volume keyword changes | `ECSTATUS`, `VOLKEY` | `econ_status!`, `apply_volume_overrides!` |
| 10 | Insects and root disease: decide what happens this cycle | `DFBGO`, `MPBGO`, `BWEGO` | `insect_go!`, `rd_cycle_start!` |
| 11 | Diameter growth of large trees | `DGDRIV`, `DGF` | `diameter_growth!` |
| 12 | Height growth; growth of small trees; `FIXDG`/`FIXHTG` | `HTGF`, `REGENT` | `height_growth!`, `small_tree_growth!`, `apply_fix_scalers!` |
| 13 | Mistletoe and root disease effects on growth | `MISTOE`, `RDTREG` | mistletoe step, `root_disease_treg!` |
| 14 | Mortality, and death by fire | `MORTS`, `FMBURN`, `FMKILL` | `mortality_and_fire!` |
| 15 | Death by insects and blister rust | `MPBCUP`, `DFBWIN`, `BRTREG` | `insect_gradd!` and the blister rust step |
| 16 | Split each record into three (first two cycles by default) | `TRIPLE`, `REASS` | `triple_records!` |
| 17 | Fertilizer | `FFERT` | `fertilizer_growth!` |
| 18 | Event monitor, second pass; `HTGSTOP`/`TOPKILL`; defect changes | `EVMON`, `HTGSTP` | `ev_opeval!`, `htgstp!`, `apply_defect_changes!` |
| 19 | Apply growth to diameter and height | `UPDATE` | inside `grow_cycle!` |
| 20 | Volumes | `VOLS` | `compute_volumes!` |
| 21 | Sprouts, planting, natural and automatic regeneration | `ESNUTR`, `ESTAB`, `ESUCKR` | `addtrees_bridge!`, `esuckr!`, `establish!`, `ie_autoes_establish!`, `ak_esnutr!`; with Climate-FVS also `clim_autoestb!` |
| 22 | Economics for the cycle | `ECCALC` | `econ_calc!` |
| 23 | Density, crown ratio, crown width | `DENSE`, `CROWN`, `CWIDTH` | `compute_density!`, `crown_ratio_update_fvs!`, `cwidth!` |
| 24 | Reset of stand age; blister rust report | `RESAGE`, `BRPR` | `resage!`, `wpbr_brpr!` |

Notes:

- In Fortran `VOLS` runs after `CROWN`, as the first step of the next report. FVSjl runs it earlier, on the same tree sizes.
- The order inside steps 13 to 16 depends on the cycle: when records are tripled and there is a fire, the tripling happens inside
  `mortality_and_fire!`, before the fire, as in Fortran.
- `NOTRIPLE` turns step 16 off and `NUMTRIP` changes the number of cycles. It is also skipped when the records would not fit
  (more than a third of the maximum number).
- The Fortran names in this table are the main routines. Some variants use others for the same step.

## 3. Why a step map is not enough

"Ported" at this level only says that a function exists. Several faults of the past were a missing branch inside a ported routine, for
example the cap on basal area in `MORTS`. Such a gap shows up only when a test reaches the branch. The branch lists in
[DECISION_FLOW_DETAILED.md](DECISION_FLOW_DETAILED.md) exist for that reason.

To test a branch: find the keyword that switches it on, make a small case with it, run live FVS and FVSjl, and compare.
`test/fixtures/kwcov*`, `kwmethods` and `kwgap` hold many such cases.

## 4. What is not in the flow

- FVS's main text report (`.out`, routines such as `GENPRT`, `DISPLY`, `PRTRLS`) is not written yet, except for the carbon, cover and
  root disease tables that `run_keyfile(…; output = :out)` returns. It is planned in phase 4 ([ROADMAP.md](ROADMAP.md)).
- The westwide pine beetle (`BMIN`), which runs only in landscape runs; elsewhere FVSjl rejects it as live FVS does.
- Landscape runs (PPE) have their own loop over stands, in `src/engine/ppe_landscape.jl`.
