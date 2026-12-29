# Output and database

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

#### ECHOSUM
**What it does:** `ECHOSUM` requests that FVS write the stand-summary table (the `.sum` file) to output. The `.sum` file is FVS's canonical fixed-column projection report: one row per cycle giving the start-of-period and after-treatment stand statistics — year, age, trees/acre, basal area, SDI, CCF, top height, QMD, total and merchantable cubic and board-foot volumes, periodic and mean annual increment, mortality, and the sampling weight. FVSjl computes this table in every run and returns it with `run_keyfile(...; output = :sum)`. With the main text report (`output = :mainout`) `ECHOSUM` also writes it to a file, as FVS does: `<keyword file>.sum`, or the file an `OPEN` card gave the unit. The modern CSV form of the same table carries the additional `Title` column that the fixed-column `.sum` does not contain.

**Parameters:**

- `unit`(1) — file unit, 4 if no card has named one. It also applies to the later `ECHOSUM` cards of the run.

**Example:**
```text
ECHOSUM
```
```yaml
- ECHOSUM: {}
```
*Requests the per-cycle `.sum` stand-summary table for the stand.*

#### CHEAPO
**What it does:** Writes the text file of the former CHEAPO economics program (`ecvols.f`, `ecopls.f`): in each cycle, for every 1-inch
DBH class from the largest down and every species in it, total cubic, merchantable cubic and board foot volume, trees and basal area
per acre, first of the stand (`1`) and, when trees are cut, of the trees cut (`2`). These are followed after the run by the PLANT, MECHPREP, BURNPREP,
PRUNE, CHEMICAL, NPV2 and NPV3 activities that were carried out, and a label with stand, management id and variant. The numbers are
in inches, cubic feet and acres in every variant, also in BC and ON, where the merchantable volume is 0, as in FVS. FVSjl writes the file only
with the main text report (`run_keyfile(...; output = :mainout)`).

**Parameters:**

- `unit`(1) — file unit, 13 if no card has named one. It also applies to the later stands of the run. The file is the one an `OPEN` card
  gave the unit, otherwise `fort.<unit>` in the working directory. Units that FVS itself uses: 16 is the main text report; 17 the regeneration
  report, so the text precedes the regeneration tables in the main report; 3 (tree lists) and 4 (`ECHOSUM`) share one file with these, `fort.3` or
  `fort.4` if the card writes first, else `<keyword file>.trl` or `.sum`. A unit that is read from (15, the keyword file, and 2 when it holds the tree
  data) is not modified, and the text is written to `fort.<unit>`; FVS writes into that file. The same applies to unit 8, where FVS stops.
- `debug`(6) — any value: also print the sums of each class in the main text report.

**Example:**
```text
OPEN            50.0
stand42_cheapo.txt
CHEAPO          50.0
```
```yaml
- OPEN: { unit: 50 }
- raw: "stand42_cheapo.txt"
- CHEAPO: { unit: 50 }
```
*Writes the classes of the stand and of each cut to `stand42_cheapo.txt` (the `OPEN` card names the file of unit 50).*

#### CALBSTAT
**What it does:** Writes the calibration statistics to a text file (`dgdriv.f`, `regent.f`): a heading with the stand and its site, a line
`CAL: LD` for each species whose large-tree diameter growth was calibrated (number of trees, scale factor, ratio of standard errors,
weight) and a line `CAL: SH` for small-tree height growth (number, scale factor). The card also determines how
many measured trees a calibration needs. The same statistics are written to the table `FVS_CalibStats` with `CALBSTDB`. As with `CHEAPO`, the file is
written only with the main text report.

**Parameters:**

- `unit`(1) — file unit; if blank, the unit of `CHEAPO` (13). In AK and NC the card also applies to the later stands of the run, as in FVS.
- `min_dg`(2) — measured diameter growths per species that a calibration needs. Default 5, at least 3.
- `min_htg`(3) — measured height growths per species. Default 5, at least 3.

**Example:**
```text
CALBSTAT                   3.0       3.0
```
```yaml
- CALBSTAT: { min_dg: 3, min_htg: 3 }
```
*Calibrates species with three or more measured trees, and writes the statistics to `fort.13`.*

#### DATABASE
**What it does:** `DATABASE` opens the DBS (DataBase Structured output) block, read line-by-line until a closing `END` (dbsin.f). It directs FVS to emit its outputs into a SQLite database file instead of / in addition to the text reports, and it can also pull the stand and tree list *in* from a FIA "FVS-ready" SQLite database. Inside the block, sub-keywords select which tables are written (`SUMMARY`→FVS_Summary, `TREELIDB`→FVS_TreeList, `COMPUTDB`→FVS_Compute, plus `CUTLIST` for FVS_CutList) and name the output/input files (`DSNOUT`/`DSNIN`); `StandSQL`/`TreeSQL` … `EndSQL` provide the SQL queries used to read an input database. Each table shares a `CaseID`/`StandID` key so a run's stand-, tree-, cut-, carbon-, fuels-, and fire-event tables all join together.

**Parameters:** block contents (read until `END`):
  - `DSNOUT` — the *next raw line* is the output SQLite filename.
  - `DSNIN` — the next raw line is the input SQLite filename to load the stand/tree data from.
  - `STANDSQL` / `TREESQL` — SQL query text over the following raw lines up to a line reading `EndSQL`; used with `DSNIN` to load the FIA stand + tree list.
  - `SUMMARY` — enable the FVS_Summary table (the `.sum` columns, per cycle).
  - `TREELIDB` — enable the FVS_TreeList per-tree snapshot table.
  - `COMPUTDB` — enable the FVS_Compute event-monitor-variable table.

**Example:**
```text
DATABASE
DSNOUT
FVSOut.db
SUMMARY
TREELIDB
COMPUTDB
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "FVSOut.db" }
    - SUMMARY: {}
    - TREELIDB: {}
    - COMPUTDB: {}
    - END: {}
```
*Writes the run's per-cycle summary, per-tree list, and COMPUTE variables to the SQLite file `FVSOut.db`.*

#### DSNOUT
**What it does:** `DSNOUT` names the output SQLite database file for the `DATABASE` block. It is a sub-keyword of `DATABASE` (not a top-level keyword): FVS reads the filename from the raw line that *follows* the `DSNOUT` card. Every DBS table selected in the block (FVS_Summary, FVS_TreeList, FVS_CutList, FVS_Compute, and the FFE fire/fuels/carbon tables) is written into this one file. Without `DSNOUT` the DBS block selects tables but has no destination file.

**Parameters:** filename (next raw line) — path to the SQLite database to create/append.

**Example:**
```text
DATABASE
DSNOUT
/runs/stand42_out.db
SUMMARY
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "/runs/stand42_out.db" }
    - SUMMARY: {}
    - END: {}
```
*Sends the FVS_Summary table to the SQLite file `/runs/stand42_out.db`.*

#### SUMMARY
**What it does:** `SUMMARY` (inside a `DATABASE` block) enables the **FVS_Summary** table, the SQLite mirror of the text `.sum` file. Its columns are exactly the `.sum` columns FVSjl already computes for each cycle — year, age, TPA, BA, SDI, CCF, top height, QMD, total/merch cubic and board volumes, PAI/MAI, mortality, and sample weight — one row per period, keyed by `CaseID`/`StandID`. It is the DBS analog of `ECHOSUM`: `ECHOSUM` controls the text report, `SUMMARY` controls the database table.

**Parameters:** *(none)* — bare sub-keyword; sets the internal `ISUMARY=1` flag.

**Example:**
```text
DATABASE
DSNOUT
out.db
SUMMARY
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "out.db" }
    - SUMMARY: {}
    - END: {}
```
*Enables the per-cycle FVS_Summary stand-statistics table in the SQLite output.*

#### TREELIDB
**What it does:** `TREELIDB` (inside a `DATABASE` block) enables the **FVS_TreeList** table: a per-tree snapshot for each cycle. Each row is one tree record with its identity and full state — tree id and index, species in three code systems (FVS/PLANTS/FIA), trees-per-acre and mortality-per-acre, DBH, diameter growth, height, height growth, crown ratio and crown width, BA percentile, point BAL, the four volumes (total cubic, merch cubic, sawlog cubic, board feet), truncated/broken-top height, the two merch-height-to-top-diameter values, and tree age. This is the database form of the FVS `TREELIST` text report.

**Parameters:** *(none)* — bare sub-keyword; sets `dbs_treelist = true`.

**Example:**
```text
DATABASE
DSNOUT
out.db
SUMMARY
TREELIDB
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "out.db" }
    - SUMMARY: {}
    - TREELIDB: {}
    - END: {}
```
*Adds a per-tree, per-cycle FVS_TreeList snapshot table alongside the summary in `out.db`.*

#### CUTLIST
**What it does:** `CUTLIST` requests the list of trees **removed** by thinning/harvest — the FVS_CutList table (dbscuts.f). Whenever a cut is carried out in a cycle, each removed record is captured and written as a row with the same fields as the tree list — tree id/index, species, removed TPA, DBH and its growth, height and height growth, crown ratio/width, BA percentile, point BAL, the four volumes, truncated height, the two merch heights, and tree age — keyed by cut year and period length. As a top-level keyword it enables the DBS FVS_CutList table (`dbs_cutlist = true`) and, when the main text report is requested, writes the text list (next entry).

**Parameters:** *(none)* — bare keyword; toggles emission of the FVS_CutList table.

**Example:**
```text
CUTLIST
THINBBA         2010       80.
```
```yaml
- output:
    - CUTLIST: {}
- treatments:
    - THINBBA: { year: 2010, residual_basal_area: 80 }
```
*Enables the FVS_CutList table so every tree removed by the 2010 thin-to-basal-area is recorded.*

#### TREELIST, CUTLIST, ATRTLIST and FVSSTAND (text files)
**What it does:** These cards write one line per tree record to a text file next to the keyword file. `TREELIST` lists the trees at the end of a cycle and those of the inventory with its dead trees, `CUTLIST` the trees removed, `ATRTLIST` the trees left after a treatment; all three are written to `<key>.trl`. `FVSSTAND` writes the longer records that the FVSStand program reads, for the end of a cycle and for the removed trees, to `<key>.fst`. The lists of BC and ON are metric. FVSjl writes the files when the main text report is requested (`run_keyfile(...; output = :mainout)`); the files of an earlier run are deleted first, as FVS does.

**Parameters of `TREELIST`:**
- `date`(1) — cycle or year; 0 = every cycle (default 1)
- `unit`(2) — unit number; default 3, `<key>.trl`. An `OPEN` card gives a unit another file, 16 is the main report, and a negative number requests unformatted records.
- `headings`(3) — headings: 0 = page headings; above 0 = none, but a first record (`-999`) with the stand; below 0 = neither
- `inventory`(4) — 1 = no list of the inventory; 2 = only that list
- `dead`(5) — above 0: list the trees that died (the trees per acre are 0, the mortality remains)
- `growth`(7) — above 0: the list of the inventory has the estimated diameter growth in place of the measured one

`CUTLIST` and `ATRTLIST` have fields 1–3 of these. `FVSSTAND` has `date`(1) and, as field 2, `inventory`.

**Example:**
```text
OPEN              71
trees.txt
TREELIST           0        71
CUTLIST            0
FVSSTAND           0
```
```yaml
- output:
    - OPEN: { unit: 71 }
    - raw: "trees.txt"
    - TREELIST: { date: 0, unit: 71 }
    - CUTLIST: { date: 0 }
    - FVSSTAND: { date: 0 }
```
*The tree list of every cycle in `trees.txt`, the removed trees in `<key>.trl` and the FVSStand records in `<key>.fst`.*

#### COMPUTDB
**What it does:** `COMPUTDB` (inside a `DATABASE` block) enables the **FVS_Compute** table (dbscmpu.f): the per-cycle values of the event-monitor `COMPUTE` variables. Its schema is *dynamic* — one REAL column per named COMPUTE variable, in declaration order, created on first write — so the columns depend on the run's `COMPUTE` blocks. Each row is one growing cycle (`Year`), with a variable written NULL in cycles before it becomes active. User-defined quantities (e.g. a computed density index or ratio) can therefore be queried together with the standard summary.

**Parameters:** *(none)* — bare sub-keyword; sets `dbs_compute = true`.

**Example:**
```text
DATABASE
DSNOUT
out.db
COMPUTDB
END
COMPUTE            0
STOCK = BBA / BSDI
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "out.db" }
    - COMPUTDB: {}
    - END: {}
- event_monitor:
    - COMPUTE: { date: 0 }
    - raw: "STOCK = BBA / BSDI"
    - END: {}
```
*Records the per-cycle value of the user variable `STOCK` into the FVS_Compute table.*

#### STRCLASS
**What it does:** `STRCLASS` activates the stand **structural-stage classification** (SSTAGE, ksstag.f) and can override its classification thresholds. The classifier assigns the stand to a structural stage (e.g. stand-initiation, stem-exclusion, understory-reinitiation, old-forest single/multi-story) from canopy cover, the size (DBH) of the uppermost stratum, and gap/sawtimber percentages. It makes six event-monitor variables available for conditional logic — `BSCLASS`/`ASCLASS` (structural class before/after thin), `BSTRDBH`/`ASTRDBH` (uppermost-stratum DBH), and `BCANCOV`/`ACANCOV` (canopy cover). FVSjl always computes the class when `STRCLASS` is present and writes the database table FVS_StrClass; a normal run does not print the text table.

**Parameters:**

- `print`(1) — print code; 0 = compute without printing, else compute and print (FVSjl always computes and never prints).
- `GAPPCT`(2) — gap-percent threshold. Default: internal.
- `SSDBH`(3) — stem-exclusion DBH threshold. Default: internal.
- `SAWDBH`(4) — sawtimber DBH threshold. Default: internal.
- `CCMIN`(5) — minimum canopy cover. Default: internal.
- `TPAMIN`(6) — minimum trees/acre. Default: internal.
- `PCTSMX`(7) — max small-tree percent. Default: internal.

**Example:**
```text
STRCLASS           1
```
```yaml
- output:
    - STRCLASS: { print: 1 }
```
*Turns on structural-stage classification (default thresholds), enabling the BSCLASS/BCANCOV event-monitor variables.*

### All keywords of the `DATABASE` block

Each of these cards requests one or more output tables. Field 1 is blank or 1 = the table and the text report, 2 = the table
only (where FVS has a text report of it). In the metric variants (BC, ON) most table names end in `_Metric`. "Needs …" names
the keyword that causes the model to produce the values; without it the table remains empty.

| Keyword | Table, fields |
|---|---|
| `SUMMARY` | `FVS_Summary`; (1) 2 = `FVS_Summary2`. |
| `COMPUTDB` | `FVS_Compute`: the variables of `COMPUTE`. |
| `TREELIDB`, `CUTLIDB`, `ATRTLIDB` | `FVS_TreeList`, `FVS_CutList`, `FVS_ATRTList`. Need `TREELIST`, `CUTLIST`, `ATRTLIST` outside the block. (2) species code: 1 FVS, 2 FIA, 3 PLANTS. |
| `STRCLSDB` | `FVS_StrClass`. Needs `STRCLASS`. |
| `CALBSTDB` | `FVS_CalibStats`: the scale factors found by calibration. |
| `INVSTATS` | `FVS_Stats_Species`, `FVS_Stats_Stand`: statistics of the inventory. |
| `REGREPTS` | `FVS_Regen_SitePrep`, `_HabType`, `_Tally`, `_Ingrow`, `_Sprouts`. |
| `CLIMREDB` | `FVS_Climate`. Needs `CLIMATE`. |
| `ECONRPTS` | `FVS_EconSummary`, `FVS_EconHarvestValue`; (1) 1 = only the first. Needs `ECON`. |
| `POTFIRDB` | `FVS_PotFire` (east: `FVS_PotFire_East`), `FVS_PotFire_Cond`. Needs `POTFIRE`. |
| `FUELSOUT` | `FVS_Fuels`. Needs `FUELOUT`. |
| `FUELREDB` | `FVS_Consumption`. Needs `FUELREPT`. |
| `BURNREDB` | `FVS_BurnReport`. Needs `BURNREPT`. |
| `MORTREDB` | `FVS_Mortality`; (2) species code. Needs `MORTREPT`. |
| `SNAGSUDB` | `FVS_SnagSum`. Needs `SNAGSUM`. |
| `SNAGOUDB` | `FVS_SnagDet`; (2) species code. Needs `SNAGOUT`. |
| `CARBREDB` | `FVS_Carbon`, `FVS_Hrv_Carbon`. Need `CARBREPT`, `CARBCUT`. |
| `DWDVLDB`, `DWDCVDB` | `FVS_Down_Wood_Vol`, `FVS_Down_Wood_Cov`. Need `DWDVLOUT`, `DWDCVOUT`. |
| `MISRPTS` | `FVS_DM_Spp_Sum`, `FVS_DM_Stnd_Sum`, `FVS_DM_Sz_Sum`: dwarf mistletoe. |
| `RDSUM`, `RDDETAIL`, `RDBBMORT` | `FVS_RD_Sum`, `FVS_RD_Det`, `FVS_RD_Beetle`. Need `RDIN`. |
| `PPBMMAIN`, `PPBMTREE`, `PPBMBKP`, `PPBMVOL` | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol`: Westwide Pine Beetle. CS, LS, NE, ON and SN reject them with error 11, as every released FVS does. |
| `VBCSUMDB`, `VBCTRLDB`, `VBCCUTDB`, `VBCATRDB` | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList`. Need `FIAVBC`. |

Input and user-defined SQL:

| Keyword | Fields and effect |
|---|---|
| `DSNOUT` / `DSNIN` | Next record: name of the output / input database. The output name cannot be changed once a table has been opened. |
| `STANDSQL`, `TREESQL` | Next records, up to `ENDSQL`: the query that gives the stand, the trees. Column names are those of `FVS_StandInit` and `FVS_TreeInit`. |
| `SQLOUT`, `SQLIN` | Next records, up to `ENDSQL`: a command for the output / input database. (1) blank = run now, otherwise the date at which it runs. A query of the input database sets Event Monitor variables with the names of its columns. |
| `STANDIN` | Next records, up to `ENDSQL`: names of columns to read from `FVS_StandInit` for this stand and inventory year. In stock FVS the generated query never succeeds, so the keyword has no effect; FVSjl behaves in the same way. |
| `DRIVERS`, `DSNESTAB` | No longer supported by FVS. No effect. |

```text
DATABASE
DSNOUT
results.db
SUMMARY            2
CARBREDB
SQLOUT          2020
CREATE TABLE IF NOT EXISTS Notes (Stand TEXT);
ENDSQL
END
```
```yaml
- output:
    - DATABASE: {}
    - DSNOUT: { filename: "results.db" }
    - keyword: "SUMMARY"
      params: ["2"]
    - CARBREDB: {}
    - keyword: "SQLOUT"
      params: ["2020"]
    - raw: "CREATE TABLE IF NOT EXISTS Notes (Stand TEXT);"
    - raw: "ENDSQL"
    - END: {}
```
*Writes the newer summary table and the carbon tables, and runs a user-defined SQL command in 2020.*
