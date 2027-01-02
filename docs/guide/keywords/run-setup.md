# Stand and run setup

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

## Stand identification & run setup

#### STDIDENT
**What it does:** Assigns the stand its identifying label and descriptive title. Unlike ordinary keywords, STDIDENT carries no fields on its own card — the identifier is read from the *next* line of the keyword file. The first whitespace-delimited token (up to 26 characters) becomes the stand ID (`NPLT`, the key that ties the run to its inventory and labels every `.sum`/database row); the remainder of the line (up to 72 characters) becomes the free-text title (`TITLE`) that is carried into the CSV/`.sum` output. It has no effect on the projection.

**Parameters:**

- `id` — the label, taken from the line that follows the keyword. First token (≤26 chars) = stand ID; the rest of the line (≤72 chars) = descriptive title.

**Example:**
```text
STDIDENT
LOBLOLLY01                Loblolly pine demo, Talladega NF
```
```yaml
- STDIDENT: { id: "LOBLOLLY01                Loblolly pine demo, Talladega NF" }
```
*Names the stand `LOBLOLLY01` and titles it "Loblolly pine demo, Talladega NF".*

#### STDINFO
**What it does:** Supplies the stand's location, site, and topography attributes. Field 1 is the FVS location/forest code (`KODFOR`), which selects the region-8/9 volume equations, default latitude/longitude/elevation, and (in SN) certain growth overrides; a code that resolves to no recognized Southern forest is remapped to Talladega NF (80106), and Savannah River / Fort Bragg / reservation "pseudo-codes" are collapsed to their canonical 5-digit forest. Field 2 is the ecological-unit / habitat code (decoded by HABTYP into the PCOM ecological classification). The remaining fields set physical stand geometry — age, aspect, slope, elevation — that feed the topographic modifiers in the growth and site models.

**Parameters:**

- `forest_code`(1) — FVS location/national-forest code (`KODFOR`); drives volume equations and default geography. Blank/foreign SN codes default to 80106 (Talladega NF).
- `habitat`(2) — ecological-unit / habitat-type code (numeric → SNECU index, or an alpha unit like `231Dd`).
- `stand_age`(3) — stand age in years at inventory.
- `aspect`(4) — aspect in degrees (0–360); stored internally as radians.
- `slope`(5) — slope in percent; stored internally as a fraction (÷100).
- `elevation`(6) — elevation in hundreds of feet (e.g. 12 = 1200 ft); only applied when > 0.
- `stand_origin`(9) — 0 = natural, 1 = plantation; any out-of-range value is treated as 0.

**Example:**
```text
STDINFO      80106.      231.       60.      180.       35.       12.
```
```yaml
- STDINFO: { forest_code: 80106, habitat: "231", stand_age: 60, aspect: 180, slope: 35, elevation: 12 }
```
*Places a 60-year-old stand on Talladega NF (ecological unit 231), on a 35 % south-facing (180°) slope at 1200 ft.*

#### DESIGN
**What it does:** Describes the inventory sampling design so FVS can expand the tree records to per-acre values. The **basal-area factor** (BAF) is the prism/angle-gauge constant: every tree tallied "in" on a variable-radius point represents BAF square feet of basal area per acre, so a larger tree represents fewer trees/acre. The **break DBH** (BRK) is the threshold below which trees are tallied on a fixed small-tree subplot instead of the variable-radius point; `fixed_plot_area_inverse` (FPA) is the inverse of that subplot's area (e.g. 300 ⇒ 1/300-acre plots). The remaining fields count the sample points, flag nonstockable points, weight the sample, and give the stockable (gross) proportion of the stand.

**Parameters:**

- `basal_area_factor`(1) — BAF for the variable-radius (prism) plot, ft²/ac per tallied tree. Default 40.
- `fixed_plot_area_inverse`(2) — inverse fixed-subplot area (FPA), e.g. 300 = 1/300 acre. Default 300.
- `break_dbh`(3) — DBH (in) below which trees are on the fixed subplot, above which on the variable plot (BRK). Default 5.0.
- `number_of_plots`(4) — number of sample points/plots (IPTINV), rounded to integer.
- `nonstockable_code`(5) — count of nonstockable points (NONSTK), rounded to integer.
- `sample_weight`(6) — per-stand sample weight (SAMWT); if ≤ 0 and points > 0, it defaults to the plot count.
- `stockable_proportion`(7) — gross stockable proportion of the stand (GROSPC, 0–1). A value entered as 1 < g ≤ 100 is read as a percent and divided by 100. Default 1.0.

**Example:**
```text
DESIGN        40.      300.        5.        1.
```
```yaml
- DESIGN: { basal_area_factor: 40, fixed_plot_area_inverse: 300, break_dbh: 5, number_of_plots: 1 }
```
*A single-point cruise: BAF-40 prism for trees ≥ 5" DBH, a 1/300-acre fixed subplot for smaller trees.*

#### SITECODE
**What it does:** Sets the **site index** — the height (in feet) that dominant/codominant trees of the site species reach at a reference base age — which is the main productivity measure of the model: a higher site index means faster diameter and height growth. Field 1 selects the species (0/blank = all species, −N = species group N, or a species sequence index), field 2 is the site-index value. The first SITECODE card whose field 1 is a real species (1…MAXSP) also fixes the *site species* (`ISISP`), the species whose site index represents the stand. Note FVS treats a field-2 value ≤ 5 as "not supplied" (SITEAR is only overwritten when the value exceeds 5).

**Parameters:**

- `site_species`(1) — species selector: 0/blank = all species, −N = SPGROUP N, else a species index; the first ≥1 value also sets the site species.
- `site_index`(2) — site index (ft at base age) applied to the selected species; in FVS a value ≤ 5 is ignored.

**Example:**
```text
SITECODE       0.       70.
```
```yaml
- SITECODE: { site_species: 0, site_index: 70 }
```
*Sets a site index of 70 ft for all species in the stand.*

#### INVYEAR
**What it does:** Records the calendar year of the inventory, i.e. the year the tree list was measured. This becomes the run's start year (`cycle_year[1]`) — the anchor from which every projection cycle boundary, scheduled activity date, and reported summary year is counted. All later "cycle number" dates (dates < 1000) are resolved relative to this year.

**Parameters:**

- `year`(1) — the inventory / start calendar year, rounded to an integer.

**Example:**
```text
INVYEAR     2000.
```
```yaml
- INVYEAR: { year: 2000 }
```
*Anchors the projection to a year-2000 inventory.*

#### NUMCYCLE
**What it does:** Sets how many projection cycles FVS runs — the stand is grown forward one cycle at a time, and this is the count of cycles (hence the length of the projection = cycles × cycle length). The value is accepted only if it is between 1 and MAXCYC (40); anything outside that range leaves the previous cycle count unchanged.

**Parameters:**

- `cycles`(1) — number of projection cycles, integer 1…40 (MAXCYC).

**Example:**
```text
NUMCYCLE       5.
```
```yaml
- NUMCYCLE: { cycles: 5 }
```
*Projects the stand for 5 cycles.*

#### TIMEINT
**What it does:** Sets the length (in years) of a projection cycle. Field 1 is a cycle index: 0 or blank means "apply this length uniformly to all cycles" (setting the global `FINT`/year), while a positive N sets only cycle N's length (stored as an individual override that the schedule builder cumulates into the boundary years). Cycle length matters because the growth models scale by it — diameter and height increments scale by FINT/5, and the autocorrelation and age calculations depend on it — so a 10-year cycle grows roughly twice the increment of a 5-year cycle. If field 2 is left blank the length defaults to 10 years. (SN is calibrated to 5-year cycles, NE to 10-year.)

**Parameters:**

- `cycle`(1) — cycle index to set (0/blank = all cycles uniformly, else the individual cycle N), absolute value taken.
- `length`(2) — cycle length in years. Default 10.

**Example:**
```text
TIMEINT        0.       10.
```
```yaml
- TIMEINT: { cycle: 0, length: 10 }
```
*Makes every cycle 10 years long.*

#### CYCLEAT
**What it does:** Requests an extra cycle boundary at a specific calendar year. FVS inserts the year as a new boundary strictly *inside* the run (it does not extend the end or move the start), which increases the effective cycle count and forces a reporting/growth-recomputation point at that year — used to align the output with a management event or a given reporting year. Duplicate and non-positive years are ignored.

**Parameters:**

- `year`(1) — the calendar year at which to insert a cycle boundary (must be positive and inside the run), rounded to integer.

**Example:**
```text
CYCLEAT     2013.
```
```yaml
- CYCLEAT: { year: 2013 }
```
*Adds a cycle break at 2013 so the projection reports (and re-grows) exactly at that year.*

#### TREEFMT
**What it does:** Supplies a custom FORTRAN FORMAT statement describing the column layout of the fixed-column `.tre` tree-record file, overriding the built-in default format. Like STDIDENT it carries no fields on its own card; the FORMAT string is read from the next (up to two) 80-column lines and concatenated. This lets non-standard tree files be read without reformatting. It is ignored when the companion tree file is a self-describing `.csv` (named columns).

**Parameters:**

- `format` — the FORTRAN FORMAT string, read from the following one or two ≤ 80-column lines (concatenated to 160 chars).

**Example:**
```text
TREEFMT
(I4,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,2(1X,2F3.1),I1,3(F3.0,I1),6F3.0,F2.0,
2I1,I2,2I3,2I1,F3.0)
```
```yaml
- TREEFMT: { format: "(I4,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,2(1X,2F3.1),I1,3(F3.0,I1),6F3.0,F2.0,2I1,I2,2I3,2I1,F3.0)" }
```
*Reads the `.tre` file with an explicit column layout instead of the default tree-record format.*

If a number column of a tree record contains text, the run stops with an error that names the record and the columns. Usually the format does not fit the file.

#### TREEDATA
**What it does:** Triggers reading of the stand's tree records. FVSjl loads `<stem>.tre` (fixed-column, parsed with the current TREEFMT) or the self-describing `<stem>.csv` (named columns, no TREEFMT needed), where `<stem>` is the keyword file's path with the extension stripped. If no TREEDATA keyword appears at all, FVS still reads the tree file once at the end of keyword processing — so TREEDATA mainly controls *when* the inventory is read; NOTREES suppresses the default read.

**Parameters:** None.

**Example:**
```text
TREEDATA
```
```yaml
- TREEDATA: {}
```
*Reads the inventory tree list (`<stem>.tre` or `<stem>.csv`).*

#### NOTREES
**What it does:** Declares that the stand starts without trees (bare ground). It suppresses the automatic tree-file read that would otherwise happen at the end of keyword processing, so the projection begins from an empty tree list (typically to be populated by scheduled establishment: PLANT / NATURAL / ESTAB). Used to model afforestation or planting on open ground.

**Parameters:** None.

**Example:**
```text
NOTREES
```
```yaml
- NOTREES: {}
```
*Starts the stand bare (no inventory), to be populated by planting/natural regeneration.*

#### TFIXAREA
**What it does:** Sets the total fixed-plot area (`TFPA`) used when expanding the small-tree (DBH < break) sample to a per-acre basis. When present, the small-tree expansion factor becomes 1/TFPA rather than the default derived from the fixed-plot inverse; this corrects the trees-per-acre representation of the small-tree tally when the fixed subplots cover a known total area.

**Parameters:**

- `area`(1) — total fixed-plot area (TFPA), used as the small-tree expansion 1/TFPA.

**Example:**
```text
TFIXAREA     300.
```
```yaml
- TFIXAREA: { area: 300 }
```
*Expands the small-tree tally by 1/300 for the per-acre estimate.*

#### MANAGED
**What it does:** Flags the stand as managed/planted, which activates the "planted/managed" diameter-growth term in the DGF large-tree growth model — a per-species increment `dg_planted[sp]` added to ln(DDS), so managed stands grow faster in diameter than the unmanaged default. A bare `MANAGED` card (or any field-2 value other than 0) sets the managed flag; an explicit field-2 value of 0 marks the stand unmanaged. A *dated* MANAGED (field 1 > 0) schedules the change (activity 82).

**Parameters:**

- `date`(1) — optional date; a date > 0 schedules the change. Blank/0 = immediate.
- `flag`(2) — 0 sets unmanaged; any other value (or a bare card) sets managed.

**Example:**
```text
MANAGED
```
```yaml
- MANAGED: {}
```
*Marks the stand as managed, enabling the planted-tree diameter-growth term.*

#### RESETAGE
**What it does:** Rebases the stand age so that at the activity's date the stand age equals field 2 — i.e. `age = age − date + start`. This is used when the inventoried age is wrong or when a regeneration event effectively resets the stand age. Because the reset is applied after the cycle's summary row is written, the reset year's own `.sum` row keeps the old age and the new age takes effect on the following row. Field 1 may be a calendar year or a 1-based cycle number resolved against INVYEAR.

**Parameters:**

- `date`(1) — the date to rebase at: a calendar year or a cycle number (1 to 40, resolved from INVYEAR + cycle length). Default cycle 1.
- `age`(2) — the stand age (years) the stand should have at that date. Default 0.

**Example:**
```text
RESETAGE    2010.       40.
```
```yaml
- RESETAGE: { date: 2010, age: 40 }
```
*Sets the stand age to 40 years as of 2010, rebasing the age track from then on.*

#### PROCESS
**What it does:** Terminates the current stand's keyword block and runs its projection. Every keyword before PROCESS configures the stand; PROCESS closes that configuration and passes it to the growth simulation. If the stand had no explicit TREEDATA and is not NOTREES, the tree file is read at this point before projecting. Multiple stands in one keyword file are separated by PROCESS cards.

**Parameters:** None.

**Example:**
```text
PROCESS
```
```yaml
- PROCESS: {}
```
*Closes this stand's keywords and projects it.*

#### REWIND
**What it does:** In stock FVS, rewinds an input unit so the next stand re-reads it from the beginning — `REWIND 2` re-reads the tree-data unit, which is the mechanism for giving several stands (scenarios) the same inventory. FVSjl does the same: the next stand reads that unit from its first record. The semantic YAML converter writes it automatically between stands.

**Parameters:**

- `unit`(1) — the Fortran input unit to rewind (e.g. 2 = tree data). Default: the tree-data unit.

**Example:**
```text
REWIND         2.
```
```yaml
- REWIND: { unit: 2 }
```
*The next stand reads the tree-data unit again from the beginning.*

#### STOP
**What it does:** Ends the entire run. STOP marks the end of the keyword stream — no further stands are read. It is the run-level terminator, as opposed to PROCESS, which only ends one stand and continues to the next.

**Parameters:** None.

**Example:**
```text
STOP
```
```yaml
- STOP: {}
```
*Ends the keyword run.*

### More run setup, input and printing keywords

| Keyword | Fields and effect |
|---|---|
| `MGMTID` | Next record: management id, 4 characters, printed in the report headings and written to the tables. |
| `STANDCN` | Next record: the control number of the stand in a database. It is written to `FVS_Cases` and replaces `%Stand_CN%` in SQL text. |
| `LOCATE` | (1) latitude, (2) longitude, (3) state code, (4) county code. Blank = value of the forest. |
| `MODTYPE` | (1) CR only: model type, 1 southwestern mixed conifer, 2 southwestern ponderosa pine, 3 Black Hills ponderosa pine, 4 spruce-fir, 5 lodgepole pine. (3) forest type; 1000 + the type keeps it for the whole run. |
| `SPCODES` | (1) species, blank = all. Next record: new 4-character code of the species, or of all species (20 per record). The new codes are used to read the tree data. |
| `DATASCRN` | (1) smallest and (2) largest DBH of the tree records to read (largest is excluded), (3) species they apply to, 0 = all. Other records are skipped. |
| `POINTREF` | (1) 1 = point numbers in keywords are those of the tree data (default), 2 = FVS's own numbers 1, 2, 3 … |
| `PTGROUP` | (1) name of a group of sample points, blank = `PTGROUP01`, … Next record(s): point numbers, up to 50; `&` at the end continues. Up to 30 groups. Used by the point thinnings. |
| `STATS` | (1) significance level, default 0.05. Prints the statistics of the inventory (means, standard errors, confidence limits). |
| `SPLABEL` | Next record(s): labels of the stand, separated by commas; `&` at the end continues; `ALL` = every label in use. |
| `AGPLABEL` | Next record(s), inside `IF` … `THEN`: labels of this group of activities. The group is used only for stands that share a label with it. |
| `OPEN` | (1) unit, and the status and format codes of FVS; next record: file name. Connects a file to a unit. |
| `CLOSE` | (1) unit to close, (2) unit from which keywords are read next, default 15 = the keyword file. |
| `ADDFILE` | (1) unit from which keywords are read from here on. At the end of that file the reader goes back to this one. An added file can add another file; FVS ends with FVS02 there. |
| `ENDFILE` | (1) unit, default the summary file: ends the file. |
| `ECHO` / `NOECHO` | The keywords are listed in the text report (default) / are not listed. |
| `NOSUM` | No summary table in the text report. |
| `SCREEN` / `NOSCREEN` | Prints the summary table during the run, (1) = unit / does not print it. No effect on results. On the terminal (unit 6, the default) it appears when FVSjl runs as the program FVS ([COMMAND_LINE.md](../COMMAND_LINE.md)). |
| `DEBUG` | Writes the debug text of FVS's routines to the text report. (1) cycle, blank or 0 = all; (2) any number: the next record names the routines, separated by blanks, `&` at the end continues (without it: all routines); (3) unit of the report. Several cards are cumulative. No effect on results. The routines and what each of them writes: [DEBUG_TRACE_BASE.md](../../testing/DEBUG_TRACE_BASE.md). |
| `NODEBUG` | Ends all `DEBUG` cards read so far. |
| `DELOTAB` | (1) table to leave out of the text report: 1 stand composition, 2 sample trees, 3 summary, 4 activity schedule; blank = all of them. |
| `SVS` | Writes files for the Stand Visualization System. (1) plot shape: 0 square, 1 subdivided square (default), 2 round, 3 subdivided circle; (2) resolution of the ground file, default 100, 0 = none; (3) 1 = range poles; (4) 1 = subplot boundaries; (5) color of the ground, default 2, negative = uniform; (6) 1 = metric; (7) any value = run the model without writing files. |
| `ANIN`, `RRIN` | Old root disease models. FVS prints that they are obsolete and continues; use [`RDIN`](root-disease.md). |

```text
MODTYPE            3
MGMTID
A001
LOCATE         43.90    103.50
PTGROUP   WETPLOTS
1 4 7
```
```yaml
- keyword: "MODTYPE"
  params: ["3"]
- MGMTID: {}
- raw: "A001"
- keyword: "LOCATE"
  params: ["43.90", "103.50"]
- keyword: "PTGROUP"
  params: ["WETPLOTS"]
- raw: "1 4 7"
```
*A Black Hills stand with management id A001, a location, and a named group of three sample points.*

## Density limits

#### SDIMAX
**What it does:** Overrides the maximum **Stand Density Index** (SDImax) and the self-thinning mortality band. SDI (Reineke) is `TPA·(QMD/10)^1.605` — the number of trees per acre a stand would have if its quadratic mean diameter were 10 inches, a scale-independent density measure; SDImax is the biological upper limit for the species/site at which density-dependent (self-thinning) mortality drives the stand. Field 1 selects the species (blank/0 = all, −N = group, else a species *sequence index* — a numeric field is the species index, not an FIA code), field 2 (> 0) fixes the SDImax of that species as a user-defined value that the site setup does not change. Fields 5/6 set the lower/upper self-thinning percents (PMSDIL/PMSDIU): below the lower percent of SDImax there is no density mortality, and it increases to its full value at the upper percent.

**Parameters:**

- `species`(1) — species selector: blank/0 = all, −N = SPGROUP N, else a species sequence index (SPDECD; the numeric field is the index, e.g. `11`, not an FIA code).
- `sdimax`(2) — the maximum SDI (SDIDEF) for the selected species; applied only when > 0.
- `pct_lo`(5) — lower self-thinning percent PMSDIL (floored at 10); stored as the fraction (÷100). FVS default 55.
- `pct_hi`(6) — upper self-thinning percent PMSDIU (capped at 95); stored as the fraction (÷100). FVS default 85.

**Example:**
```text
SDIMAX        11.      480.                            55.       85.
```
```yaml
- SDIMAX: { species: 11, sdimax: 480, pct_lo: 55, pct_hi: 85 }
```
*Caps species 11's SDImax at 480, with self-thinning mortality increasing between 55 % and 85 % of that value.*

#### SDICALC
**What it does:** Selects how Stand Density Index is computed and the minimum DBH each method counts. The **Reineke** method uses the single stand quadratic-mean-diameter formula `TPA·(QMD/10)^1.605`; the **Zeide** (summation) method instead sums each tree's `(d/10)^1.605` over the stand, which handles irregular diameter distributions better. Field 3 chooses the method (≥ 1 ⇒ Zeide, else Reineke), and fields 1/2 give the minimum DBH included by each method. The chosen method drives *both* the reported `.sum` SDI column and the SDImax self-thinning mortality, matching FVS's shared `LZEIDE` flag.

**Parameters:**

- `dbh_stage`(1) — minimum DBH (in) for the Reineke/Curtis SDI (DBHSTAGE). Default 0.
- `dbh_zeide`(2) — minimum DBH (in) for the Zeide summation SDI (DBHZEIDE). Default 0.
- `method`(3) — SDI method: ≥ 1 ⇒ Zeide summation, else Reineke (LZEIDE).

**Example:**
```text
SDICALC        1.        3.        1.
```
```yaml
- SDICALC: { dbh_stage: 1, dbh_zeide: 3, method: 1 }
```
*Uses the Zeide summation SDI (counting trees ≥ 3" DBH) for both the report and self-thinning.*

#### BAMAX
**What it does:** Sets the stand's maximum **basal area** (BAMAX, ft²/acre — basal area is the cross-sectional area of tree stems at breast height summed per acre, a standard stocking measure). When set (> 0), the site setup derives every species' default SDImax from it as `BAMAX / (0.5454154·PMSDIU)` instead of from the per-species SDI constants, so the whole stand's density-driven self-thinning mortality is based on the specified maximum basal area. Without the keyword the SDImax remains dynamic (per-species defaults).

**Parameters:**

- `bamax`(1) — the stand maximum basal area (ft²/ac); applied only when > 0.

**Example:**
```text
BAMAX        300.
```
```yaml
- BAMAX: { bamax: 300 }
```
*Fixes the stand's maximum basal area at 300 ft²/ac, from which every species' SDImax is derived.*

## Site & treatments

These keywords change the **site conditions or growth environment** during a run rather than the tree list. They are scheduled at a date and take effect in the cycle that contains that date.

#### SETSITE
**What it does:** Schedules a **mid-run change to site parameters** (initre.f:13800, activity 120). It represents a change in site productivity over time or a correction of the site index of a species after an event, that is, a change in growth potential without a change in the tree records. When the scheduled cycle arrives, FVSjl updates the per-species **site index** (directly or as a percent change), and optionally the maximum basal area (`BAMAX`) and maximum SDI (`SDImax`), then recomputes the site-dependent diameter-growth constants (the FVS `RCON`) so subsequent growth uses the new site. The habitat-type field (2) is decoded again by the HABTYP routine of the variant when the change takes effect.

**Parameters:**

- `year`(1) — date of the change (calendar year or cycle number from 1 to 40); blank ⇒ cycle 1.
- `habitat`(2) — habitat-type / ecological-unit code; 0 or blank ⇒ leave unchanged.
- `bamax`(3) — new maximum basal area (sq ft/ac); 0 ⇒ leave unchanged. Also updates the BAMAX-derived SDImax default.
- `species`(4) — species the change applies to (SPDECD: `0`/blank = all, `−N` = group, else a code).
- `site_index`(5) — new site index (feet); interpretation set by `si_flag`. Clamped to ≥ 1.
- `si_flag`(6) — 0 ⇒ field 5 is a **direct** site-index value; non-zero ⇒ field 5 is a **percent change** applied to the current site index.
- `sdimax`(7) — new maximum SDI; 0 ⇒ leave unchanged (overrides the BAMAX-derived value if both given).

**Example:**
```text
SETSITE         2020                                      75         0
```
```yaml
- site:
    - SETSITE: { year: 2020, site_index: 75, si_flag: 0 }
```
*In 2020, sets the site index of all species to 75 (direct value) and rebuilds the diameter-growth constants for the new site.*

#### FERTILIZ
**What it does:** Schedules a **fertilizer application** (ffin.f/ffert.f), modeling a 200-lb-nitrogen dose. When it takes effect, FVSjl applies a multiplicative increase to each tree's squared-diameter change (DDS) and height growth for up to **10 years** after application, scaled by the application efficacy and prorated to the cycle years falling inside that window; the effect carries across cycles until it expires. Only nitrogen at the single representable amount (200 lb) is modeled — the phosphorus/potassium fields are read but ignored — and only the efficacy multiplier affects the response (activity 260). (SN lies outside the model's calibrated Douglas-fir/grand-fir range; stock FVS warns but still applies the species-agnostic factor, as does FVSjl.)

**Parameters:**

- `year`(1) — application date (year or cycle); blank ⇒ cycle 1.
- `nitrogen`(2) — N applied; forced to **200 lb** (the only representable amount).
- *(field 3 = P, field 4 = K)* — parsed but **ignored**.
- `efficacy`(5) — application efficacy multiplier scaling the response; default **1**.

**Example:**
```text
FERTILIZ        2015       200                             1
```
```yaml
- site:
    - FERTILIZ: { year: 2015, nitrogen: 200, efficacy: 1 }
```
*Applies 200 lb N/ac in 2015 at full efficacy, boosting diameter and height growth for the following 10 years.*

*Both `SETSITE` and `FERTILIZ` are scheduled activities: a date within a cycle takes effect in the cycle **containing** it (OPCYCL), and the change applies from the start of that cycle. Specify the year in which the effect is to begin.*

## Species groups

A **named species group** is a reference to several species by a single negative code. The group is defined with `SPGROUP`; thereafter `−N` in the species field of any keyword means "every member of the *N*-th group defined" (groups are numbered in definition order). It can be used, for example, to thin all oaks and hickories with one card.

#### SPGROUP
**What it does:** Defines a species group (vbase/initre.f:4726). The keyword card's field 1 is the (optional) group **name**; the group's members are listed on the **next record** as space-separated species (alpha codes like `SM HI`, FIA numbers, or numeric indices). `ALL`/`0`/duplicates are skipped; up to 90 members, up to 30 groups total; a blank name auto-generates `GROUPnn`. Once defined, the group is referenced from any species field by its negative index `−N` (first group = −1, second = −2, …). Because the reference is by definition order, **every `SPGROUP` must be declared before the keyword that names it.**

**Parameters:**

- `group`(1) — group name (optional); blank ⇒ auto-named `GROUP01`, `GROUP02`, …
- *(next record)* — the member list: space-separated species codes (alpha/FIA/numeric); `ALL`, `0`, and duplicates are dropped; max 90 members.

**Example:**
```text
SPGROUP   OAKHIC
WO RO BO SO HI
THINDBH       2010.0       0.0      99.0      1.00        -1     100.0
```
```yaml
- species_groups:
    - SPGROUP: { group: "OAKHIC" }
    - raw: "WO RO BO SO HI"        # member species, carried verbatim
- treatments:
    - keyword: "THINDBH"           # species -1 references OAKHIC above
      params: ["2010.0", "0.0", "99.0", "1.00", "-1", "100.0"]
```
*Defines the group `OAKHIC` (white/red/black/scarlet oak + hickory) and thins that group across all diameters in 2010; the `SPGROUP` block must come before the `THINDBH −1` that references it.*

## Compression & tripling

FVS represents a stand as a list of tree **records**, each carrying a species, diameter, height, and a trees-per-acre (TPA) expansion factor. Two mechanisms manage that list. **Record tripling** splits each record into three — a central record plus a slightly larger and a slightly smaller one, with the TPA divided roughly 0.60/0.25/0.15 — so a single inventory record represents a small spread of diameters. This improves the representation of variance within records and is the basis of the stochastic mortality and diameter-growth serial-correlation machinery in the early cycles. **Compression** is the reverse process: when the record list grows too large (from tripling and regeneration), similar records are clustered — via a principal-component score over their attributes — and merged into representative classes to limit the computation time.

#### COMPRESS
**What it does:** Schedules **tree-record compression** at a given date: the record list is clustered to a target number of classes to reduce the computation time, with a fraction of the classes found by simple attribute breaks (Method 1) and the remainder by principal-component splitting (Method 2, `comprs.f`). Similar records are merged into representative classes (species, DBH, height, and TPA-weighted), reducing record count with minimal loss of stand structure. Compression also suppresses tripling in the following cycle (the merged records are already the working set).

**Parameters:**

- `date`(1) — schedule year, or cycle number if from 1 to 40. Default: 1.
- `target`(2) — target number of records/classes to compress to. Default: MAXTRE/2 = 1500.
- `pn1`(3) — percent of the target classes to form by Method 1 (attribute breaks); the rest by Method-2 PC splitting. Units: %. Default: 50.

**Example:**
```text
COMPRESS       2.0     200.0      60.0
```
```yaml
- keyword: "COMPRESS"
  params: ["2.0", "200.0", "60.0"]
```
*At cycle 2, compresses the tree-record list to 200 classes, 60% of them by Method-1 attribute breaks and the rest by principal-component splitting.*

#### NOTRIPLE
**What it does:** **Disables record tripling** entirely for the stand by setting the tripling-cycle count (`ICL4`) to 0. Without tripling, each inventory record is projected as a single record with no diameter spread, so the deterministic early-cycle variance expansion does not happen. This is used when the input already resolves diameter distribution finely, or to reduce record count and runtime, at the cost of the additional within-record variance that tripling provides. Takes no fields.

**Parameters:** *(none — sets the tripling count `ICL4` to 0)*

**Example:**
```text
NOTRIPLE
```
```yaml
- NOTRIPLE: {}
```
*Disables record tripling so every tree record is projected as a single record with no diameter spread.*

#### NUMTRIP
**What it does:** Sets **how many early cycles use record tripling** (the `ICL4` count). By default the first 2 cycles triple each record (spreading diameters and driving stochastic mortality); after that, growth switches to the stochastic serial-correlation path with the un-tripled list. `NUMTRIP` overrides that count — e.g. `NUMTRIP 3` extends tripling to the first 3 cycles, `NUMTRIP 0` is equivalent to `NOTRIPLE`. It determines the number of cycles in which tripling is active.

**Parameters:**

- `count`(1) — number of initial cycles to apply record tripling (`ICL4`). Default: 2.

**Example:**
```text
NUMTRIP           3
```
```yaml
- NUMTRIP: { count: 3 }
```
*Applies record tripling for the first 3 cycles instead of the default 2 before switching to the stochastic serial-correlation growth path.*
