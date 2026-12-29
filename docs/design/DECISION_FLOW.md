# FVS decision flow: from input to output

_Last checked against the code on 2026-12-29._

This is a map of one FVS run: which Fortran routine does which step, in which order, and which FVSjl function does the same
work. It names the steps and does not explain their formulas. The order of the steps is the same in all 24 variants; the growth
formulas differ.

- [DECISION_FLOW_DETAILED.md](DECISION_FLOW_DETAILED.md) goes one level deeper and lists the branches inside each routine.
- [call_graph.html](call_graph.html) is the clickable call graph of FVSjl: all functions, what each one calls, what calls it, and
  a link to its source. Download it and open it in a browser. After a change in `src/`, `node tools/gen_callgraph.js` makes it again.
- [ARCHITECTURE.md](ARCHITECTURE.md) explains how the code is laid out.

A step of an extension does nothing until a keyword of that extension is read.

## The whole run

The circled numbers are FVS's stop points, where a run can pause, be saved and go on later ([COMMAND_LINE.md](../guide/COMMAND_LINE.md)).

```mermaid
flowchart TD
    A[Read keywords and trees of the next stand] -->|STOP or end of file| Z[End: exit status]
    A --> B[Site, habitat, forest codes<br/>tree records, schedule of activities]
    B --> P7(("7")) --> C[Fill in missing heights and crowns<br/>calibrate growth to the measured trees<br/>inventory volumes and statistics]
    C --> D[Summary row and tables of the stand as it is<br/>changes of site values, structure class]
    D -->|last year reached| R[Reports, tables, pictures of the stand] --> A
    D --> P1(("1")) --> E[Event Monitor, first pass]
    E --> P2(("2")) --> F[Thinning and harvest<br/>density after the cut]
    F --> P3(("3")) --> G[Event Monitor, second pass]
    G --> P4(("4")) --> H[Growth of diameter and height<br/>insects and diseases, mortality, fire<br/>splitting of tree records, fertilizer, top damage]
    H --> P5(("5")) --> I[Apply the growth to the trees<br/>volumes]
    I --> P6(("6")) --> J[Sprouts, planting, natural regeneration<br/>economics, crowns, density]
    J --> D
```

## 1. One stand

| Step | Fortran | FVSjl |
|---|---|---|
| Next stand of the keyword file, until `STOP` | `main.f90`, `fvs.f` | `run_keyfile` (`src/engine/simulate.jl`), `run_next!`, `StandReader` (`src/engine/init.jl`) |
| Read keywords and trees | `INITRE`, `INTREE` | `initialize!`, `src/engine/keyword_dispatch.jl` |
| Site, habitat and forest codes | `HABTYP`, `FORKOD`, `SITSET` | `site_setup!` and the files of each variant |
| Tree records; activities sorted into cycles | `NOTRE`, `OPEXPN`, `OPCYCL` | `run_schedule!`: `notre!`, `setup_schedule!` |
| **Stop point 7** | | |
| Missing heights and crowns, calibration | `CRATET`, `DGDRIV` and `REGENT` with LSTART | `run_start!`: `setup_calibrate!` |
| Volumes and statistics of the inventory | `VOLS`, `STATS` | `compute_volumes!`, `inventory_stats` |
| The cycles | `TREGRO` | `sum_step!` (`src/io/summary.jl`), once per cycle and once for the last row |
| Reports of the stand | `GENPRT` and the report routines of the extensions | `run_finish!` |

Some values pass from one stand to the next in the same file, because FVS keeps them in COMMON (for example the tree format).
FVSjl copies this (`run_schedule!`).

## 2. One growth cycle

Fortran splits the cycle into `GRINCR` (work out the changes) and `GRADD` (apply them). FVSjl cuts it at the stop points into the
seven parts `sum_part1!` to `sum_part7!`. The growth itself is in `grow_increments!`, `grow_update!` and `grow_establish!` in
`src/engine/simulate.jl`; `grow_cycle!` runs these three in one go for tests.

| Part | Step | Fortran | FVSjl |
|:--:|---|---|---|
| 1 | Summary row, tree lists and mistletoe table of the stand as it is | `DISPLY`, `PRTRLS`, `MISPRT` | `summary_row`, `mr_tree_lists!`, `mistletoe_report` |
| 1 | Changes of site values; permafrost (AK) | `SETSITE`, `PRMFROST` | `apply_setsite!`, `apply_permafrost!` |
| 1 | Structure class before the cut | `SSTAGE` | `structure_report` |
| | **Stop point 1** | | |
| 2 | Event Monitor, first pass: events that fire add their activities to the cycle | `EVMON(1)` | `evmon!` |
| | **Stop point 2** | | |
| 3 | Start of root disease, economics, cover and pictures for the cycle | `RDMN2`, `ECSETP`, `CVGO`, `SVOUT` | `root_disease_mn2!`, `econ_cycle_start!`, `cover_grincr!`, `svs_grincr!` |
| 3 | Thinning and harvest, then density and structure class again | `CUTS`, `DENSE`, `SSTAGE` | `cuts!`, `compute_density!`, `structure_report` |
| | **Stop point 3** | | |
| 4 | Event Monitor, second pass, with the values after the cut | `EVMON(2)` | `evmon2!` |
| | **Stop point 4** | | |
| 5 | Drop records with almost no trees; merge records on `COMPRESS` | `COMCUP`, `COMPRS` | `comcup!`, `apply_compress!` |
| 5 | Fire activities of the year: salvage, fuel treatments | `FMMAIN` | `ffe_cycle_acts!`, `apply_salvage!`, `apply_pileburn!`, `apply_fuelmove!` |
| 5 | Insects and root disease: decide what happens this cycle | `DFBGO`, `MPBGO`, `BWEGO`, `RDCNTL` | `insect_go!`, `rd_cycle_start!` |
| 5 | Diameter growth of large trees | `DGDRIV`, `DGF` | `diameter_growth!` |
| 5 | Height growth; growth of small trees; `FIXDG`/`FIXHTG` | `HTGF`, `REGENT` | `height_growth!`, `small_tree_growth!`, `apply_fix_scalers!` |
| 5 | Mistletoe and root disease effects on growth | `MISTOE`, `RDTREG` | `ie_mistoe!` and the other mistletoe steps, `root_disease_treg!` |
| 5 | Mortality; death by fire | `MORTS`, `FMBURN`, `FMKILL` | `mortality_and_fire!` |
| 5 | Death by insects and blister rust | `MPBCUP`, `DFBWIN`, `BRTREG` | `insect_gradd!`, `wpbr_brtreg!` |
| 5 | Split each record into three (first two cycles by default) | `TRIPLE`, `REASS` | `triple_records!` |
| 5 | Snags and fuels of each year of the cycle | `FMSNAG`, `FMCWD`, `FMCADD` | `ffe_fuel_update!` |
| 5 | Fertilizer; defect changes; `HTGSTOP`/`TOPKILL` | `FFERT`, `VOLKEY`, `HTGSTP` | `fertilizer_growth!`, `apply_defect_changes!`, `htgstp!` |
| | **Stop point 5** | | |
| 6 | Apply growth to diameter and height; volumes | `UPDATE`, `VOLS` | `grow_update!`, `compute_volumes!` |
| | **Stop point 6** | | |
| 7 | Sprouts, planting, natural and automatic regeneration | `ESNUTR`, `ESTAB`, `ESUCKR`, `CLAUESTB` | `addtrees_bridge!`, `esuckr!`, `establish!`, `ie_autoes_establish!`, `ak_esnutr!`, `clim_autoestb!` |
| 7 | Economics of the cycle | `ECCALC` | `econ_calc!` |
| 7 | Density, crown ratio, crown width; stand age | `DENSE`, `CROWN`, `CWIDTH`, `RESAGE` | `compute_density!`, `crown_ratio_update_fvs!`, `cwidth!`, `resage!` |

Notes:

- In Fortran `VOLS` runs after `CROWN`, at the start of the next report. FVSjl runs it earlier, on the same tree sizes.
- The order of insects, blister rust, fire and splitting depends on the cycle: when records are split and there is a fire, the
  splitting happens inside `mortality_and_fire!`, before the fire, as in Fortran.
- `NOTRIPLE` turns the splitting off and `NUMTRIP` changes the number of cycles. It is also skipped when the records would not fit
  (more than a third of the maximum number).
- A keyword with formulas on its card (`PARMS`) gets its numbers when the step that uses it asks for them (`ev_opeval!`, Fortran `OPEVAL`).
- The Fortran names are the main routines. Some variants use others for the same step.

## 3. A landscape run

With the Parallel Processing Extension many stands grow side by side, one master cycle at a time. The loop is `ppe_main!` in
`src/engine/ppe_run.jl`; each stand goes through the same steps as above ([PPE_PORT.md](PPE_PORT.md)).

```mermaid
flowchart TD
    A[Read the master keywords] -->|ADDSTAND, ...| B[Read and calibrate one stand] --> A
    A -->|PROJECT| C[Start of a master cycle]
    C --> D[Harvest policies: rank the stands, choose which are cut]
    D --> E[Each stand: its own cycles up to the end of the master cycle<br/>an event may split a stand into alternatives]
    E --> H[Stands with the pine beetle, together: growth, beetle moves between stands, update]
    H --> F{Pause or last cycle?}
    F -->|no| C
    F -->|pause| A
    F -->|end| G[Reports: composite yields and single stands]
```

## 4. Output

| Output | Written | FVSjl |
|---|---|---|
| `.sum`, or the same as named columns | at the end of each stand | `src/io/summary.jl` |
| Database tables | during the cycle, in FVS's order, so that `SQLIN` and `SQLOUT` see them | `dbs_write!` (`src/io/dbs_output.jl`) |
| Main text report (`.out`) | the echo of the keywords while they are read, the rest as the steps run | `src/io/main_report.jl`, `echo_*.jl`, `report_*.jl` |
| Text of the `DEBUG` keyword | inside the report, where the routine runs | `src/io/debug_*.jl` ([DEBUG_TRACE_BASE.md](../testing/DEBUG_TRACE_BASE.md)) |
| Tree lists, snag list, pictures, extension files | as their keywords ask | `report_treelists.jl`, `report_snags.jl`, `src/engine/svs.jl` |

## 5. Why a step map is not enough

"Ported" at this level only says that a function exists. Several faults of the past were a missing branch inside a ported routine, for
example the cap on basal area in `MORTS`. Such a gap shows up only when a test reaches the branch. The branch lists in
[DECISION_FLOW_DETAILED.md](DECISION_FLOW_DETAILED.md) exist for that reason.

To test a branch: find the keyword that switches it on, make a small case with it, run live FVS and FVSjl, and compare.
`test/fixtures/kwcov*`, `kwmethods` and `kwgap` hold many such cases; [TEST_MAP.md](../testing/TEST_MAP.md) says which test protects what.
