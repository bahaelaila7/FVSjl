# FVSjl keyword reference

Every keyword of FVS, grouped by purpose. The common ones have an entry of their own: what the keyword does, its
**named parameters** (field position, units, defaults, codes) and a **worked example** in both input forms. The others
stand in **tables** — one row per keyword with its fields and its effect — with one example per table or group. In a
table `(n)` is the number of the field; a keyword without named fields is written in YAML as `keyword: "NAME"` with
`params: [ … ]`, or as `raw:`. A test (`test/unit/test_keyword_docs.jl`) checks that no keyword is missing here.

A keyword can be written in **two equivalent forms** — FVSjl reads either and runs them
identically:

1. **Legacy `.key`** — fixed-column Fortran cards. The keyword name is in cols 1–8; each
   parameter is a 10-column field (field `n` at cols `10·n+1 … 10·n+10`). The *field number*
   in parentheses below is that 1-based slot.
2. **Modern `.yaml`** — an **order-aware, hierarchical** document (see next section).
   Parameters are **named** and keep their natural type (numbers unquoted, codes quoted).

A blank date field defaults to **cycle 1**; a date from 1 to 40 is a cycle
number, any other a calendar year (opexpn.f:40-44), also 41 to 999, and most keywords
take a date ≤ 0 for every cycle. Convert between the forms with `bin/fvsjl-translate.jl` (or
`examples/key_to_structured_yaml.py`); the round-trip is lossless.

> **Variants.** This reference applies to **all 24 ported variants** (eastern SN/NE/CS/LS,
> the western Rockies, the Pacific/coastal variants, plus BC/ON/AK — see
> [PORT_STATUS.md](../status/PORT_STATUS.md)). The keyword grammar is *shared*: the variants differ in
> the underlying model coefficients (growth, volume, site, forest type) and species list, not
> in which keywords exist. Stock FVS has no variant keyword (you pick the `FVS<v>` binary); in
> FVSjl the variant is a run option (`--variant <CODE>`, the YAML `variant:` key, or
> `run_keyfile(...; variant=…)`) — see [FORMATS.md](FORMATS.md). A handful of keywords are
> recognized but `.sum`-inert in a given variant (noted inline below). Species codes and
> defaults in the examples are the Southern (SN) set unless stated; the *layout* is identical
> across variants.
>
> **Extension-model keywords.** Beyond the core simulator, the FFE (fire/fuels/carbon), ECON,
> and DBS-database sections, this reference now itemizes the **extension-model** keywords too:
> the [establishment packet](#establishment-packet--ingrowth-tally--site-prep) options, the
> [bark-beetle & defoliator models](#insect-models--bark-beetles-dfb--dftm--mpb) (DFB/DFTM/MPB),
> [dwarf mistletoe](#dwarf-mistletoe), [Western Root Disease](#western-root-disease-rdin),
> [WWPB / NEWSPRED](#western-pine-beetle--landscape-wwpb--newspred),
> [FVS-Climate](#fvs-climate-climate), and [canopy & shrub COVER](#canopy--shrub-cover). Each
> entry is written from the FVSjl parser and cross-checked against the Fortran keyword reader,
> and says where a keyword has no effect on the projection (report-only cards). The [`ORGANON`](#organon-oc-op) block sets
> options of the ORGANON growth model in OC and OP. See [PORT_STATUS.md](../status/PORT_STATUS.md) for validation status.

> There is also a **second, *semantic* YAML flavor** (`format: fvs-stand/v1`) that describes a
> stand by intent (`invyr`, `numcycle`, `treatments`, `treelist`…) rather than mirroring the
> keyword stream, and is unraveled into the canonical keyword order for you. That flavor —
> plus the tree **`.csv`** format and how the keyword and tree files pair up — is documented
> in **[FORMATS.md](FORMATS.md)**. The form shown in each YAML example below is the
> order-preserving image of a `.key`.

---

## Contents

- [The YAML form — order-aware hierarchy](#the-yaml-form--order-aware-hierarchy)
- [Order-significant relationships](#order-significant-relationships-you-must-preserve)
- **Keyword groups:**
  - [Stand identification & run setup](#stand-identification--run-setup) — STDIDENT · STDINFO · DESIGN · SITECODE · INVYEAR · NUMCYCLE · TIMEINT · CYCLEAT · TREEFMT · TREEDATA · NOTREES · TFIXAREA · MANAGED · RESETAGE · PROCESS · REWIND · STOP · MGMTID · STANDCN · LOCATE · MODTYPE · SPCODES · DATASCRN · POINTREF · PTGROUP · STATS · SPLABEL · AGPLABEL · OPEN · CLOSE · ADDFILE · ENDFILE · ECHO/NOECHO · NOSUM · SCREEN/NOSCREEN · DELOTAB · SVS
  - [Density limits](#density-limits) — SDIMAX · SDICALC · BAMAX
  - [Growth calibration & modifiers](#growth-calibration--modifiers) — GROWTH · NOCALIB · READCORD/H/R · REUSCORD/H/R · BAIMULT · HTGMULT · CRNMULT · REGDMULT · REGHMULT · DGSTDEV · SERLCORR · RANNSEED · FIXDG · FIXHTG · FIXMORT · MORTMULT · MORTMSB · TREESZCP · NOHTDREG · HTGSTOP · TOPKILL · FIXCW · CWEQN · CCADJ · PRMFROST
  - [Thinning & harvest](#thinning--harvest) — THINBBA · THINABA · THINBTA · THINATA · THINSDI · THINCC · THINHT · THINQFA · THINRDEN · THINDBH · THINPT · SETPTHIN · THINAUTO · THINPRSC · SPECPREF · LEAVESP · SPLEAVE · CUTEFF · MINHARV · SALVAGE · YARDLOSS · PRUNE · THINRDSL
  - [Establishment & regeneration](#establishment--regeneration) — ESTAB · PLANT · NATURAL · SPROUT · NOSPROUT · NOAUTOES
  - [Establishment packet — ingrowth, tally & site prep](#establishment-packet--ingrowth-tally--site-prep) — STOCKADJ · TALLY/TALLYONE/TALLYTWO · THRSHOLD · INGROW/NOINGROW · AUTALLY/NOAUTALY · MINPLOTS · MECHPREP · BURNPREP · SPECMULT · HTADJ · ADDTREES · HABGROUP · OUTPUT · PASSALL · PLOTINFO · BUDWORM · EZCRUISE · ESRANSD
  - [Species groups](#species-groups) — SPGROUP
  - [Site & treatments](#site--treatments) — SETSITE · FERTILIZ
  - [Volume & merchandising](#volume--merchandising) — VOLUME · BFVOLUME · VOLEQNUM · MCDEFECT · BFDEFECT · MCFDLN · BFFDLN · DEFECT · FIAVBC · CFVOLEQU · BFVOLEQU
  - [Output & database](#output--database) — ECHOSUM · CHEAPO · CALBSTAT · DATABASE · DSNOUT · SUMMARY · TREELIDB · CUTLIST · TREELIST · ATRTLIST · FVSSTAND · COMPUTDB · STRCLASS
  - [Event monitor](#event-monitor) — IF · COMPUTE · THEN · ALSOTRY · ENDIF
  - [Fire & fuels (FFE)](#fire--fuels-ffe) — FMIN · SIMFIRE · FLAMEADJ · FIRECALC · MOISTURE · DROUGHT · CANCALC · USECFIM · CFIMCALC · FUELINIT · FUELSOFT · FUELMODL · DEFULMOD · FUELDCAY · FUELMULT · FUELPOOL · FUELMOVE · FUELTRET · DUFFPROD · PILEBURN · SNAGINIT · SNAGFALL · SNAGDCAY · SNAGBRK · SNAGPSFT · SNAGPBN · SALVAGE · SALVSP · FMORTMLT · CARBREPT · CARBCALC · POTFIRE · POTFMOIS · POTFWIND/TEMP/SEAS/PAB · SOILHEAT
  - [Economics (ECON)](#economics-econ) — ECON · STRTECON · ANNUCST · HRVVRCST · HRVRVN · TCONDMLT · all other cost, revenue and table cards
  - **Extension models:**
    - [Insect models — bark beetles (DFB / DFTM / MPB)](#insect-models--bark-beetles-dfb--dftm--mpb) — DFB · DFTM · MPB blocks (MANSTART · RANSTART · MANSCHED · RANSCHED · RANNSEED · … + model-specific cards)
    - [Western spruce budworm (WSBW)](#western-spruce-budworm-wsbw) — WSBW block · DEFOL · GENDEFOL · OBSCHED · BWSPRAY · DAMAGE · …
    - [White pine blister rust (BRUST)](#white-pine-blister-rust-brust) — BRUST block · RUSTINDX · RIBES · PRUNE · EXCISE · STOCK · CANKDATA · BROUT · …
    - [Dwarf mistletoe](#dwarf-mistletoe) — MISTOE · MISTPRT · MISTMULT · MISTPINF · MISTPREF · THINMIST · DMAUTO · MISTGMOD · MISTHMOD · MISTMORT · MISTABLE · MISTOFF · DM… cards of the spatial model
    - [Western Root Disease (RDIN)](#western-root-disease-rdin) — RDIN block · RRTYPE · RRINIT · SAREA · RSEED · BBCLEAR · report cards
    - [Western pine beetle & landscape (WWPB / NEWSPRED)](#western-pine-beetle--landscape-wwpb--newspred) — BMIN block · NEWSPRED
    - [FVS-Climate (CLIMATE)](#fvs-climate-climate) — CLIMATE block · CLIMDATA · GROWMULT · MORTMULT · MXDENMLT · AUTOESTB
    - [Canopy & shrub COVER](#canopy--shrub-cover) — COVER block · CANOPY · SHRUBS · SHRBLAYR · SHRUBHT · SHRUBPC · output toggles
  - [Compression & tripling](#compression--tripling) — COMPRESS · NOTRIPLE · NUMTRIP
  - [ORGANON (OC, OP)](#organon-oc-op) — ORGANON block · ORGINFO · INPFILE · ORGVOLS · OSUCFVOL · OSUBFVOL · ORGOFF
  - [Landscape runs (PPE master keywords)](#landscape-runs-ppe-master-keywords) — ADDSTAND · PROJECT · YIELDS · MSPOLICY · BMPPIN · …

> **Conventions.** In each entry the number in `(n)` after a parameter is its 1-based **field
> position** on the `.key` card (field `n` at cols `10·n+1 … 10·n+10`); the same name is the
> YAML key (the full list is `data/keyword_parameters.csv`; a name that is not in it stops the run with an error).
> Keywords without named parameters are written `keyword: "NAME"` with `params: [...]`, one text per field. `date`(1) blank ⇒ cycle 1; 1 to 40 = cycle, else calendar year. `species`
> accepts an alpha/FIA/PLANTS code, `0`/`ALL`, or `−N` for [SPGROUP](#species-groups) *N*.
> The **structures** (the two YAML flavors, the tree `.tre`/`.csv`) are in [FORMATS.md](FORMATS.md).

---

## The YAML form — order-aware hierarchy

> **Order matters in FVS.** The keyword stream is an *ordered sequence*: activities schedule
> in input order, later keywords override earlier ones, and several keywords depend on the
> state a *prior* keyword established. The YAML form therefore stays an ordered list end-to-end
> — the hierarchy only **groups** that ordered stream into named, readable sections; it never
> reorders it.

The default (hierarchical) shape is a `stand:` map whose value is an **ordered list of section
blocks**, each block an **ordered list of keyword entries**:

```yaml
stand:
  - setup:               # ── stand setup & inventory ──
      - STDIDENT: { id: "my stand" }
      - STDINFO:  { forest_code: 80106, habitat: "231Dd", stand_age: 60 }
      - NUMCYCLE: { cycles: 5 }
  - species_groups:      # ── define groups BEFORE the THIN that names them ──
      - SPGROUP: { group: "MAPHIC" }
      - raw: "SM HI"     # the member-species list (carried verbatim)
  - treatments:          # ── ORDER MATTERS: same-cycle activities run top-to-bottom ──
      - THINBBA: { year: 2005, residual_basal_area: 90 }
      - THINDBH: { year: 2015, dbh_min: 0, dbh_max: 12, cut_efficiency: 0.8 }
  - setup:
      - TREEDATA: {}
      - PROCESS:  {}
      - STOP:     {}
```

**Flattening the blocks top-to-bottom reproduces the exact keyword order** — grouping is
strictly order-preserving (a section may appear more than once, e.g. `setup` above, precisely
so the original interleaving is kept). Section names are *labels only* on read; the list order
is the source of truth.

Each entry is one of:

| entry form | when used | example |
|---|---|---|
| `KEYWORD: { named: …, params: … }` | keyword is in the schema and every present field maps to a name | `THINBBA: { year: 2005, residual_basal_area: 90 }` |
| `keyword: "NAME"` + `params: [ … ]` | no schema, or a field has no name (positional, still lossless) | `keyword: "VOLEQNUM"`, `params: ["0", "203.0"]` |
| `raw: "…"` | a free-form continuation line (an `IF` condition, a `COMPUTE` body line, SPGROUP members, the `TREEFMT` format, a `READCOR*` value block) | `raw: "(FRAC(CYCLE/2.0) EQ 0.0)"` |

A legacy **flat** form is also accepted (and emitted with `--flat`): a single ordered
`keywords:` list of those same entries — no `stand:`/sections.

### Order-significant relationships you must preserve

These are the places where *relative order changes the result*. The hierarchical form keeps
each in a single contiguous, ordered block:

| relationship | rule | section |
|---|---|---|
| **SPGROUP → THIN** | a `SPGROUP` must come **before** any thinning that references the group (via a negative species code). | `species_groups` then `treatments` |
| **same-cycle activities** | two activities scheduled in the **same cycle/year** are applied in **input order** (e.g. a `THINBBA` then a `THINDBH` in 2005). | `treatments` |
| **COMPUTE def-before-use** | a `COMPUTE` variable must be **defined before** any later keyword or condition that uses it; variables defined in an earlier cycle persist. | `event_monitor` |
| **IF … THEN … ENDIF** | the condition and its guarded activities form one ordered block; the activities fire in order when the condition holds. | `event_monitor` |
| **ESTAB … END** | `PLANT` / `NATURAL` / `SPROUT` cards live **inside** the `ESTAB … END` packet, in order. | `regeneration` |
| **FMIN … END / ECON … END** | the FFE fire/fuels cards and the economics cards live **inside** their block, closed by `END`. | `fire_and_fuels` / `economics` |
| **override keywords** | a later `SETSITE`, multiplier, or merch-standard card **overrides** an earlier one for the overlapping date/species window. | various |

Everything else is grouped purely for readability; reordering *across* unrelated sections has
no effect, but the converter never does so — it preserves the input order.

---
## Stand identification & run setup

#### STDIDENT
**What it does:** Assigns the stand its identifying label and descriptive title. Unlike ordinary keywords, STDIDENT carries no fields on its own card — the identifier is read from the *next* line of the keyword file. The first whitespace-delimited token (up to 26 characters) becomes the stand ID (`NPLT`, the key that ties the run to its inventory and labels every `.sum`/database row); the remainder of the line (up to 72 characters) becomes the free-text title (`TITLE`) that is carried into the CSV/`.sum` output. It has no effect on the projection itself — it is pure bookkeeping.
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
*Places a 60-year-old stand on Talladega NF (ecological unit 231), on a 35 % west-facing (180°) slope at 1200 ft.*

#### DESIGN
**What it does:** Describes the inventory sampling design so FVS can expand the tree records to per-acre values. The **basal-area factor** (BAF) is the prism/angle-gauge constant: every tree tallied "in" on a variable-radius point represents BAF square feet of basal area per acre, so a larger tree stands for fewer trees/acre. The **break DBH** (BRK) is the threshold below which trees are tallied on a fixed small-tree subplot instead of the variable-radius point; `fixed_plot_area_inverse` (FPA) is the inverse of that subplot's area (e.g. 300 ⇒ 1/300-acre plots). The remaining fields count the sample points, flag nonstockable points, weight the sample, and give the stockable (gross) proportion of the stand.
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
**What it does:** Sets the **site index** — the height (in feet) that dominant/codominant trees of the site species reach at a reference base age — which is the model's core productivity measure: higher site index means faster diameter and height growth. Field 1 selects the species (0/blank = all species, −N = species group N, or a species sequence index), field 2 is the site-index value. The first SITECODE card whose field 1 is a real species (1…MAXSP) also fixes the *site species* (`ISISP`), the species whose site index represents the stand. Note FVS treats a field-2 value ≤ 5 as "not supplied" (SITEAR is only overwritten when the value exceeds 5).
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
**What it does:** Sets the length (in years) of a projection cycle. Field 1 is a cycle index: 0 or blank means "apply this length uniformly to all cycles" (setting the global `FINT`/year), while a positive N sets only cycle N's length (stored as an individual override that the schedule builder cumulates into the boundary years). Cycle length matters because the growth models scale by it — diameter and height increments scale by FINT/5, and the autocorrelation / age bookkeeping key off it — so a 10-year cycle grows roughly twice the increment of a 5-year cycle. If field 2 is left blank the length defaults to 10 years. (SN is calibrated to 5-year cycles, NE to 10-year.)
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
**What it does:** Requests an extra cycle boundary at a specific calendar year. FVS inserts the year as a new boundary strictly *inside* the run (it does not extend the end or move the start), which increases the effective cycle count and forces a reporting/growth-recomputation point at that year — useful to line the output up with a management event or a target reporting year. Duplicate and non-positive years are ignored.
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

#### TREEDATA
**What it does:** Triggers reading of the stand's tree records. FVSjl loads `<stem>.tre` (fixed-column, parsed with the current TREEFMT) or the self-describing `<stem>.csv` (named columns, no TREEFMT needed), where `<stem>` is the keyword file's path with the extension stripped. If no TREEDATA keyword appears at all, FVS still reads the tree file once at the end of keyword processing — so TREEDATA is mainly explicit control of *when* the inventory is read; NOTREES suppresses the default read.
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
**What it does:** Declares that the stand starts with no trees — a bare stand. It suppresses the automatic tree-file read that would otherwise happen at the end of keyword processing, so the projection begins from an empty tree list (typically to be populated by scheduled establishment: PLANT / NATURAL / ESTAB). Used to model afforestation or planting on open ground.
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
**What it does:** Flags the stand as managed/planted, which switches on the "planted/managed" diameter-growth term in the DGF large-tree growth model — a per-species increment `dg_planted[sp]` added to ln(DDS), so managed stands grow faster in diameter than the unmanaged default. A bare `MANAGED` card (or any field-2 value other than 0) sets the managed flag; an explicit field-2 value of 0 marks the stand unmanaged. A *dated* MANAGED (field 1 > 0) schedules the change (activity 82).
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
**What it does:** Rebases the stand age so that at the activity's date the stand age equals field 2 — i.e. `age = age − date + start`. This is used when the inventoried age is wrong or when a regeneration event effectively resets the stand clock. Because the reset is applied after the cycle's summary row is written, the reset year's own `.sum` row keeps the old age and the new age takes effect on the following row. Field 1 may be a calendar year or a 1-based cycle number resolved against INVYEAR.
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
**What it does:** Terminates the current stand's keyword block and runs its projection. Every keyword before PROCESS configures the stand; PROCESS closes that configuration and hands it to the growth engine. If the stand had no explicit TREEDATA and is not NOTREES, the tree file is read at this point before projecting. Multiple stands in one keyword file are separated by PROCESS cards.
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
**What it does:** In stock FVS, rewinds an input unit so the next stand re-reads it from the beginning — `REWIND 2` re-reads the tree-data unit, which is the mechanism for giving several stands (scenarios) the same inventory. FVSjl does the same: the next stand reads that unit from its first record. The semantic YAML converter auto-emits it between stands for fidelity.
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
| `ADDFILE` | (1) unit from which keywords are read from here on. |
| `ENDFILE` | (1) unit, default the summary file: ends the file. |
| `ECHO` / `NOECHO` | The keywords are listed in the text report (default) / are not. |
| `NOSUM` | No summary table in the text report. |
| `SCREEN` / `NOSCREEN` | Prints the summary table while the run goes on, (1) = unit / does not. No effect on results. On the terminal (unit 6, the default) it appears when FVSjl runs as the program FVS ([COMMAND_LINE.md](COMMAND_LINE.md)). |
| `DEBUG` | Writes the debug text of FVS's routines to the text report. (1) cycle, blank or 0 = all; (2) any number: the next record names the routines, separated by blanks, `&` at the end continues (without it: all routines); (3) unit of the report. Several cards add up. No effect on results. The routines and what each of them writes: [DEBUG_TRACE_BASE.md](../testing/DEBUG_TRACE_BASE.md). |
| `NODEBUG` | Ends all `DEBUG` cards read so far. |
| `DELOTAB` | (1) table to leave out of the text report: 1 stand composition, 2 sample trees, 3 summary, 4 activity schedule; blank = all of them. |
| `SVS` | Writes files for the Stand Visualization System. (1) plot shape: 0 square, 1 subdivided square (default), 2 round, 3 subdivided circle; (2) resolution of the ground file, default 100, 0 = none; (3) 1 = range poles; (4) 1 = subplot boundaries; (5) color of the ground, default 2, negative = uniform; (6) 1 = metric; (7) any value = run the model without writing files. |
| `ANIN`, `RRIN` | Old root disease models. FVS prints that they are obsolete and goes on; use [`RDIN`](#western-root-disease-rdin). |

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
**What it does:** Overrides the maximum **Stand Density Index** (SDImax) and the self-thinning mortality band. SDI (Reineke) is `TPA·(QMD/10)^1.605` — the number of trees per acre a stand would have if its quadratic mean diameter were 10 inches, a scale-independent density measure; SDImax is the biological upper limit for the species/site at which density-dependent (self-thinning) mortality drives the stand. Field 1 selects the species (blank/0 = all, −N = group, else a species *sequence index* — a numeric field is the species index, not an FIA code), field 2 (> 0) pins that species' SDImax as a flagged user value the site setup then leaves untouched. Fields 5/6 set the lower/upper self-thinning percents (PMSDIL/PMSDIU): below the lower percent of SDImax there is no density mortality, and it ramps to full at the upper percent.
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
*Caps species 11's SDImax at 480, with self-thinning mortality ramping between 55 % and 85 % of that.*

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
**What it does:** Pins the stand's maximum **basal area** (BAMAX, ft²/acre — basal area is the cross-sectional area of tree stems at breast height summed per acre, a standard stocking measure). When set (> 0), the site setup derives every species' default SDImax from it as `BAMAX / (0.5454154·PMSDIU)` instead of from the per-species SDI constants, so the whole stand's density-driven self-thinning mortality is keyed to the user's maximum basal area. Without the keyword the SDImax stays dynamic (per-species defaults).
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
## Growth calibration & modifiers

These keywords adjust FVS's growth, mortality, and calibration machinery. Two broad
families live here: **calibration controls** (how FVS tunes its diameter/height-growth
equations to your inventory, and the large-/small-tree correction terms `COR`) and
**modifiers** (multipliers, one-shot scalers, forced mortality, size caps, and top-damage
events that bend the projection).

> **Shared DBH-window convention.** Several cards carry a `dbh_min`(4)/`dbh_max`(5) pair
> that restricts the effect to trees inside it. FVS uses a **half-open** window `[dbh_min,
> dbh_max)` for the mortality/one-shot cards (`MORTMULT`, `FIXDG`, `FIXHTG`, `FIXMORT`)
> and a **closed** window `[dbh_min, dbh_max]` for `CRNMULT`. Defaults are `dbh_min = 0`,
> `dbh_max = 99999` (all trees). The plain growth multipliers `BAIMULT`/`HTGMULT`/
> `REGDMULT`/`REGHMULT` are **not** DBH-windowed. `HTGSTOP`/`TOPKILL` use a **height**
> window, not a DBH window.

> **Species field.** As everywhere, `species` accepts an alpha/FIA/PLANTS code, a numeric
> species **sequence index**, `0`/blank = all species, or `−N` for [SPGROUP](#species-groups) *N*.

> **Multiplier precedence.** For the persistent multipliers (`BAIMULT`, `HTGMULT`,
> `MORTMULT`, `CRNMULT`, `REGDMULT`, `REGHMULT`) the most recent card dated on or before
> the cycle wins, and a species-specific card beats an all-species (`species = 0`) card of
> the same date. The multiplier persists from its date onward; there is no useful default
> for the multiplier field itself — a blank reads `0.0` (which zeroes growth), so always
> supply it.

#### GROWTH
**What it does:** Declares the *type and measurement period* of the input growth data that
FVS uses when it self-calibrates its diameter- and height-growth equations to your stand
(the `LSTART`/calibration pass). It does not itself add growth — it tells the calibrator
how to read the DG/HTG fields on the tree records (an increment vs. a past diameter) and
over how many years they were measured, so the fitted correction (`COR`) is on the right
basis. The past-DBH readings (`idg` = 1 or 3) and other periods are applied too.
**Parameters:**
- `idg`(1) — diameter-data type: `0` none/increment, `1` or `3` the DG field is a *past DBH* (→ PDBH), `2` increment. Default `0`.
- `dg_period`(2) — FINT, the diameter-growth measurement period in years. Default `5`.
- `ihtg`(3) — height-data type (analogous to `idg`). Default `0`.
- `htg_period`(4) — FINTH, the height-growth measurement period in years. Default `5`.
- `mort_period`(5) — FINTM, the mortality-observation period in years. Default `5`.
**Example:**
```text
GROWTH           2.0       5.0       0.0
```
```yaml
- GROWTH: { idg: 2, dg_period: 5, ihtg: 0 }
```
*Declares the diameter-growth field as a 5-year increment and supplies no measured height growth.*

#### NOCALIB
**What it does:** Turns **off** FVS's diameter-growth *self-calibration* (`LDGCAL`) for a
species. Normally FVS compares the growth implied by your inventory's DG measurements to
its model prediction and fits a per-species scale correction (the `COR` factor) so the
projection starts consistent with your data; `NOCALIB` skips that fit and uses the raw,
uncalibrated coefficients instead. Use it when your DG measurements are unreliable or you
want the pure regional model. (SN also clears the height self-calibration flag, but FVSjl
does no large-tree height self-calibration, so the height side is already inert.)
**Parameters:**
- `species`(1) — species to un-calibrate: `0`/blank = all, `−N` = SPGROUP *N*, else a code. Default all.
**Example:**
```text
NOCALIB          0.0
```
```yaml
- NOCALIB: { species: 0 }
```
*Disables diameter-growth self-calibration for every species (project on the raw coefficients).*

#### READCORD
**What it does:** Reads a table of per-species **large-tree diameter-growth corrections**
(`COR2`). Each value is added as `ln(COR2)` to the diameter-growth constant `DGCON`
*before* calibration (dgf.f), so it directly scales the large-tree DDS (diameter-squared
growth) of that species — a way to hand-tune large-tree diameter growth up or down when
you have local knowledge the regional model lacks. The correction terms are read from the
**continuation line(s)** that follow the keyword, `8F10.0` (eight 10-column fields per
line), one value per species in species-index order; a blank field reads `0.0` and (being
`≤ 0`) applies no correction.
**Parameters:**
- *(continuation block)* — up to `MAXSP` values, 8 per line, `value[i]` = the COR2 multiplier for species `i`. Blank ⇒ no correction for that species.
**Example:**
```text
READCORD
       1.0       1.0      1.15       1.0       1.0       1.0       1.0       1.0
```
```yaml
- READCORD: {}
- raw: "       1.0       1.0      1.15       1.0       1.0       1.0       1.0       1.0"
```
*Boosts large-tree diameter growth of species 3 by 15 % (COR2 = 1.15) and leaves the other species unchanged.*

#### REUSCORD
**What it does:** Re-enables the previously-read `READCORD` diameter corrections **without
reading a new block** — the multi-stand carry-over form. In a run that projects several
stands, one stand's `READCORD` table can be reused by a later stand with a bare `REUSCORD`
card, avoiding re-typing the values.
**Parameters:** None.
**Example:**
```text
REUSCORD
```
```yaml
- REUSCORD: {}
```
*Re-applies the last-read large-tree diameter-growth corrections to this stand.*

#### READCORH
**What it does:** Reads a table of per-species **large-tree height-growth corrections**
(`HCOR2`). Each value is added as `ln(HCOR2)` to the height-growth constant `HTCON`
before calibration (htgf.f), scaling that species' large-tree height increment. Same
continuation-block layout as `READCORD` (`8F10.0`, one value per species, blank ⇒ no
correction).
**Parameters:**
- *(continuation block)* — up to `MAXSP` values, 8 per line, `value[i]` = the HCOR2 multiplier for species `i`. Blank ⇒ no correction.
**Example:**
```text
READCORH
       1.0      0.90       1.0       1.0       1.0       1.0       1.0       1.0
```
```yaml
- READCORH: {}
- raw: "       1.0      0.90       1.0       1.0       1.0       1.0       1.0       1.0"
```
*Reduces large-tree height growth of species 2 by 10 % (HCOR2 = 0.90).*

#### REUSCORH
**What it does:** Re-enables the previously-read `READCORH` height corrections without
reading a new block (the multi-stand carry-over form for large-tree height corrections).
**Parameters:** None.
**Example:**
```text
REUSCORH
```
```yaml
- REUSCORH: {}
```
*Re-applies the last-read large-tree height-growth corrections to this stand.*

#### READCORR
**What it does:** Reads a table of per-species **small-tree height-growth corrections**
(`RCOR2`). The value is the small-tree height constant `RHCON` — a multiplier on the
seedling/sapling (REGENT) height-growth constant (regent.f), so it tunes the height growth
of the smallest trees, below the large-tree model's DBH threshold. Same continuation-block
layout as the other `READCOR*` cards.
**Parameters:**
- *(continuation block)* — up to `MAXSP` values, 8 per line, `value[i]` = the RCOR2 multiplier for species `i`. Blank ⇒ no correction.
**Example:**
```text
READCORR
       1.1       1.1       1.0       1.0       1.0       1.0       1.0       1.0
```
```yaml
- READCORR: {}
- raw: "       1.1       1.1       1.0       1.0       1.0       1.0       1.0       1.0"
```
*Raises small-tree height growth of species 1 and 2 by 10 % (RCOR2 = 1.1).*

#### REUSCORR
**What it does:** Re-enables the previously-read `READCORR` small-tree height corrections
without reading a new block (the multi-stand carry-over form).
**Parameters:** None.
**Example:**
```text
REUSCORR
```
```yaml
- REUSCORR: {}
```
*Re-applies the last-read small-tree height-growth corrections to this stand.*

#### BAIMULT
**What it does:** Multiplies **large-tree diameter growth** — specifically the diameter-
squared / basal-area increment (`DDS`) — of the selected species from the given date
onward. FVS applies it as `ln(multiplier)` added to `ln(DDS)` (dgdriv.f), so a multiplier
of `1.20` grows diameters 20 % faster in the DDS sense. Use it to nudge diameter growth for
a species or the whole stand (e.g. to reflect a fertilization or genetic-gain effect the
base model doesn't capture). Not DBH-windowed.
**Parameters:**
- `date`(1) — cycle/year the multiplier takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the DDS multiplier (no default — supply it).
**Example:**
```text
BAIMULT       2010.0      11.0       1.2
```
```yaml
- BAIMULT: { date: 2010, species: 11, multiplier: 1.2 }
```
*From 2010 on, increases the basal-area increment (DDS) of species 11 by 20 %.*

#### HTGMULT
**What it does:** Multiplies **large-tree height growth** of the selected species from the
given date onward. The factor scales the computed height increment directly (htgf.f), so
`0.85` slows height growth by 15 %. Companion to `BAIMULT` for the height dimension. Not
DBH-windowed.
**Parameters:**
- `date`(1) — cycle/year the multiplier takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the height-increment multiplier (no default).
**Example:**
```text
HTGMULT       2010.0       0.0      0.85
```
```yaml
- HTGMULT: { date: 2010, species: 0, multiplier: 0.85 }
```
*From 2010 on, reduces every species' height growth by 15 %.*

#### CRNMULT
**What it does:** Multiplies the **crown-ratio change** of the selected species (sn/crown.f),
adjusting how quickly crowns recede or expand as the stand develops. Because crown ratio
feeds diameter and height growth, this is an indirect growth modifier as well as a crown
report adjustment. Unlike `BAIMULT`/`HTGMULT`, `CRNMULT` **is** DBH-windowed, using a
**closed** `[dbh_min, dbh_max]` window.
**Parameters:**
- `date`(1) — cycle/year it takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the crown-ratio-change multiplier (no default).
- `dbh_min`(4) — window lower bound (closed). Default `0`.
- `dbh_max`(5) — window upper bound (closed). Default `99999`.
**Example:**
```text
CRNMULT       2005.0       0.0       1.1       5.0      20.0
```
```yaml
- CRNMULT: { date: 2005, species: 0, multiplier: 1.1, dbh_min: 5, dbh_max: 20 }
```
*From 2005, increases the crown-ratio change by 10 % for all trees with DBH in [5, 20].*

#### REGDMULT
**What it does:** Multiplies **small-tree (regeneration) diameter growth** for the selected
species from the given date — the seedling/sapling analogue of `BAIMULT`, applied inside
the REGENT small-tree model rather than the large-tree DDS model. Useful for tuning early
diameter development of regenerating cohorts. Not DBH-windowed.
**Parameters:**
- `date`(1) — cycle/year it takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the small-tree diameter-growth multiplier (no default).
**Example:**
```text
REGDMULT      2005.0       0.0      1.15
```
```yaml
- REGDMULT: { date: 2005, species: 0, multiplier: 1.15 }
```
*From 2005, increases small-tree diameter growth of all species by 15 %.*

#### REGHMULT
**What it does:** Multiplies **small-tree (regeneration) height growth** for the selected
species from the given date — the seedling/sapling analogue of `HTGMULT`, applied in the
REGENT small-tree height model. Not DBH-windowed.
**Parameters:**
- `date`(1) — cycle/year it takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the small-tree height-growth multiplier (no default).
**Example:**
```text
REGHMULT      2005.0      11.0       0.9
```
```yaml
- REGHMULT: { date: 2005, species: 11, multiplier: 0.9 }
```
*From 2005, slows small-tree height growth of species 11 by 10 %.*

#### DGSTDEV
**What it does:** Sets `DGSD`, the number of standard deviations to which the **stochastic
serial-correlation diameter-growth variation** is bounded. FVS adds a random, serially-
correlated perturbation to each tree's diameter growth (the `DGSCOR` machinery); `DGSD`
caps how far that perturbation can stray from the mean. The default is `2.0`; setting
`DGSD < 1` turns the random variation **off** entirely, giving deterministic diameter
growth — the usual choice for reproducible, non-Monte-Carlo runs.
**Parameters:**
- `value`(1) — DGSD, the standard-deviation bound. Default `2.0`; `< 1` ⇒ deterministic DG.
**Example:**
```text
DGSTDEV          0.0
```
```yaml
- DGSTDEV: { value: 0 }
```
*Turns off the stochastic diameter-growth variation (deterministic growth).*

#### SERLCORR
**What it does:** Sets the two ARMA(1,1) **serial-correlation** parameters of the stochastic
diameter growth. "Serial correlation" means a tree that grew faster than predicted one
cycle tends to keep doing so the next — the perturbations are correlated through time
rather than independent. Field 1 is the autoregressive term `BJPHI` and field 2 the
moving-average term `BJTHET`; together they define the autocorrelation series (`autcor`),
so changing them alters the per-cycle variance/covariance of the DG perturbations.
**Parameters:**
- `ar`(1) — BJPHI, the AR(1) coefficient. Default `0.74`.
- `ma`(2) — BJTHET, the MA(1) coefficient. Default `0.42`.
**Example:**
```text
SERLCORR         0.6       0.3
```
```yaml
- SERLCORR: { ar: 0.6, ma: 0.3 }
```
*Sets a weaker serial correlation (AR 0.6, MA 0.3) in the stochastic diameter growth.*

#### RANNSEED
**What it does:** Reseeds the run's main random-number stream (`RANSED`) — the source for
all stochastic draws (DG perturbations, mortality, top-damage, fire). A non-zero seed makes
the whole random projection **reproducible**; the same seed always yields the same run.
Set at keyword-read time, before any draw. A field-1 value of `0` requests a clock-based
seed (`GETSED`) which is intentionally *not* reproduced here (it would be non-deterministic);
a blank field restarts the stream from its saved seed.
**Parameters:**
- `seed`(1) — RNG seed. Non-zero ⇒ install that seed (forced odd); `0` ⇒ a seed from the clock (GETSED), so two runs differ, as in FVS; blank ⇒ restart from the saved seed.
**Example:**
```text
RANNSEED     55329.0
```
```yaml
- RANNSEED: { seed: 55329 }
```
*Seeds the random-number stream with 55329 for a reproducible stochastic run.*

#### FIXDG
**What it does:** A **one-shot** diameter-growth scaler. In the single cycle whose year
range contains the keyword date, it multiplies the diameter increment (`DG`) of every
matching tree by `value`, then reverts — unlike `BAIMULT`, which persists. It fires after
all growth is computed but before mortality, so the mortality model sees the scaled growth,
and the tripled upper/lower records get the same factor. Use it to model a one-time growth
shock (e.g. a drought year, a release treatment) confined to one cycle. DBH-windowed
(`[dbh_min, dbh_max)`); multiple `FIXDG` cards in the same cycle compound in keyword order.
**Parameters:**
- `date`(1) — the cycle whose window contains this year gets scaled. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `value`(3) — the one-cycle DG multiplier (no default).
- `dbh_min`(4) — window lower bound (half-open). Default `0`.
- `dbh_max`(5) — window upper bound (half-open). Default `99999`.
**Example:**
```text
FIXDG         2015.0       0.0       0.7       0.0      12.0
```
```yaml
- FIXDG: { date: 2015, species: 0, value: 0.7, dbh_min: 0, dbh_max: 12 }
```
*In the 2015 cycle only, cuts diameter growth to 70 % for all trees under 12" DBH (a one-year drought shock).*

#### FIXHTG
**What it does:** The one-shot height-growth analogue of `FIXDG`: in the cycle containing
the date, multiply the height increment (`HTG`) of every matching tree by `value`, then
revert. Same firing point (after growth, before mortality) and same tripled-record handling.
DBH-windowed (`[dbh_min, dbh_max)`); same-cycle cards compound in order.
**Parameters:**
- `date`(1) — the cycle whose window contains this year gets scaled. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `value`(3) — the one-cycle HTG multiplier (no default).
- `dbh_min`(4) — window lower bound (half-open). Default `0`.
- `dbh_max`(5) — window upper bound (half-open). Default `99999`.
**Example:**
```text
FIXHTG        2015.0      11.0       0.5
```
```yaml
- FIXHTG: { date: 2015, species: 11, value: 0.5 }
```
*In the 2015 cycle only, halves the height growth of species 11.*

#### FIXMORT
**What it does:** A **one-shot forced-mortality override** applied in the cycle containing
the date, after the normal BA/self-thinning mortality (morts.f). It sets or adjusts the
periodic mortality rate for matching trees to a user value — a way to inject a specific
kill (a known insect/disease event, a sanitation cut modeled as mortality) instead of
relying on the background mortality model. How the given rate combines with the model's own
rate is controlled by the `combine` option. The rate is clamped to `[0,1]` unless
`combine = 3` (multiply). DBH-windowed (`[dbh_min, dbh_max)`).
**Parameters:**
- `date`(1) — cycle/year the override fires. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `mort_rate`(3) — the mortality rate/period, meaning set by `combine`.
- `dbh_min`(4) — window lower bound (half-open). Default `0`.
- `dbh_max`(5) — window upper bound (half-open). Default `999`.
- `combine`(6) — how to apply the rate: `0` replace the model rate (default), `1` add, `2` take the max, `3` multiply. (When absent, rate is capped at 1.)
- `point_flag`(7) — point/size-concentration flag; `≥ 10` concentrates the kill by tree size (10 from below, 20 from above), 1 onto points. Default `0`.
**Example:**
```text
FIXMORT       2020.0       0.0      0.25       6.0      99.0       2.0
```
```yaml
- FIXMORT: { date: 2020, species: 0, mort_rate: 0.25, dbh_min: 6, dbh_max: 99, combine: 2 }
```
*In 2020, forces at least a 25 % mortality (`combine = 2` = max with the model rate) on all trees ≥ 6" DBH.*

#### MORTMULT
**What it does:** Multiplies the **background mortality rate** of matching trees from the
given date onward (morts.f) — a persistent scaler, unlike the one-shot `FIXMORT`. A
multiplier above 1 kills faster, below 1 slower; combined with the DBH window it can, e.g.,
elevate mortality only in a small-diameter class. Use it to represent a chronic stressor
(ongoing disease pressure) or to reduce mortality where the base model over-predicts.
DBH-windowed (`[dbh_min, dbh_max)`).
**Parameters:**
- `date`(1) — cycle/year it takes effect. Default cycle 1.
- `species`(2) — target species (`0` = all). Default all.
- `multiplier`(3) — the mortality-rate multiplier (no default).
- `dbh_min`(4) — window lower bound (half-open). Default `0`.
- `dbh_max`(5) — window upper bound (half-open). Default `99999`.
**Example:**
```text
MORTMULT      2005.0      11.0       2.0       0.0       5.0
```
```yaml
- MORTMULT: { date: 2005, species: 11, multiplier: 2.0, dbh_min: 0, dbh_max: 5 }
```
*From 2005 on, doubles the mortality rate of species 11 for trees under 5" DBH.*

#### MORTMSB
**What it does:** Enables the alternate **"mature-stand breakup"** mortality model — a
DBH-range kill routine (`msbmrt.f`) that replaces the normal density-driven mortality once
the stand's quadratic mean diameter reaches a threshold, modeling the accelerating breakup
of an old, large-tree stand. The six fields set the QMD trigger, the slope of the breakup
mortality relationship, an efficiency, the DBH window it acts on, and a method flag. Field
validation mirrors FVS exactly: any out-of-range field prints an error and **resets all six
parameters to their MSB-off defaults** (so a bad card disables the alternate model rather
than partially applying it).
**Parameters:**
- `qmd`(1) — QMDMSB, the quadratic-mean-diameter threshold that triggers breakup mortality (`> 0`). Default `999` (off).
- `slope`(2) — SLPMSB, the breakup-mortality slope, must be in `[−10, −1.605]`.
- `efficiency`(3) — EFFMSB, the mortality efficiency in `(0, 1]`. Default `0.90`.
- `dbh_min`(4) — DLOMSB, lower DBH bound (`≥ 0`). Default `0`.
- `dbh_max`(5) — DHIMSB, upper DBH bound (`≥ 0`, must exceed `dbh_min`). Default `999`.
- `method`(6) — MFLMSB, the method flag ∈ `{1, 2, 3}`. Default `1`.
**Example:**
```text
MORTMSB         20.0      -3.0      0.90       5.0      40.0       1.0
```
```yaml
- MORTMSB: { qmd: 20, slope: -3.0, efficiency: 0.90, dbh_min: 5, dbh_max: 40, method: 1 }
```
*Switches on mature-stand-breakup mortality once QMD reaches 20", applied to trees of 5–40" DBH with slope −3.0.*

#### TREESZCP  *(SIZCAP)*
**What it does:** Imposes a per-species **maximum tree size** (a diameter cap, and
optionally a height cap). Once a tree reaches the cap, FVS stops it from growing past the
limit — the cap governs diameter growth (dgbnd), height growth (htgf), and, unless the
no-mortality flag is set, applies an annual mortality rate to the capped trees (a size-cap
mortality floor in morts.f). Use it to keep a species from growing to unrealistic sizes on
a good site, or to model a species that "tops out". There is **no date field** — the cap
holds for the whole projection. (`SIZCAP` is the internal array name; the recognized
keyword is `TREESZCP`.)
**Parameters:**
- `species`(1) — target species: `0` = all, `−N` = SPGROUP *N*, else a code. Default all.
- `dbh_cap`(2) — maximum DBH (in). Default `999`.
- `mort_rate`(3) — annual mortality rate applied to trees at the cap. Default `1`.
- `no_mort_flag`(4) — IDMFLG; if set, suppress the cap mortality (grow-cap only). Default `0`.
- `ht_cap`(5) — maximum height (ft); `> 0` to activate. Default `999`.
**Example:**
```text
TREESZCP        11.0      30.0      0.05       0.0     120.0
```
```yaml
- TREESZCP: { species: 11, dbh_cap: 30, mort_rate: 0.05, no_mort_flag: 0, ht_cap: 120 }
```
*Caps species 11 at 30" DBH and 120 ft tall, applying a 5 % annual mortality to trees that reach the cap.*

#### NOHTDREG
**What it does:** Switches the per-species **height–diameter (HT-DBH) calibration** (`LHTDRG`). Despite the "NO" in its
name it works both ways: field 2 > 0 turns the calibration on, blank or zero turns it off. With it on, a species with at
least three measured heights gets its own Wykoff intercept, and that curve then fills in missing heights, gives small and
newly established trees their diameter, and sets sprout diameters. All 24 variants support both settings.
**Parameters:**
- `species`(1) — target species: `0`/blank = all, `−N` = SPGROUP *N*, else a code. Default all.
- `invoke`(2) — `> 0` calibration on; blank/`0` off. Without the keyword the calibration is on in BC, CI, CR, EM, IE, KT,
  TT and UT (except bigtooth maple and curlleaf mountain-mahogany in TT and UT, and mountain-mahogany in CI) and for the
  native conifers of WS; it is off elsewhere.
**Example:**
```text
NOHTDREG         0.0       0.0
```
```yaml
- NOHTDREG: { species: 0, invoke: 0 }
```
*Turns the HT-DBH calibration off for all species (already the default in SN).*

#### HTGSTOP
**What it does:** A scheduled **top-damage event** that *scales height growth* (htgstp.f,
activity 110) — a way to model a top-damaging disturbance (ice, wind, browse) that stunts
height development without necessarily killing the top. In the cycle containing the date,
for each matching-species tree whose **height** falls in the window `(HT1, HT2]`, the height
increment is multiplied by a kill proportion `PKIL` drawn from `BACHLO(AVEPRB, STDPBR)`
(deterministic and equal to `AVEPRB` when `STDPBR ≤ 0`); a per-tree probability `PRB < 1`
can let some trees escape via an RNG draw. Runs after tripling/mortality, before the height
increment is applied.
**Parameters:**
- `date`(1) — cycle/year the event fires. Default cycle 1.
- `species`(2) — target species: `0`/negative = all/group. Default all.
- `ht_min`(3) — HT1, lower height bound (ft, exclusive). Default `0`.
- `ht_max`(4) — HT2, upper height bound (ft, inclusive). Default `9999`.
- `prob`(5) — PRB, per-tree probability the tree is affected. Default `1` (all).
- `mean_severity`(6) — AVEPRB, mean of the kill proportion. Default `0`.
- `sd_severity`(7) — STDPBR, standard deviation of the kill proportion (`≤ 0` ⇒ deterministic). Default `0`.
**Example:**
```text
HTGSTOP       2010.0       0.0       0.0      30.0       1.0       0.5       0.0
```
```yaml
- HTGSTOP: { date: 2010, species: 0, ht_min: 0, ht_max: 30, prob: 1.0, mean_severity: 0.5, sd_severity: 0 }
```
*In 2010, halves (severity 0.5) the height growth of every tree up to 30 ft tall.*

#### TOPKILL
**What it does:** A scheduled **top-damage event** that *top-kills* part of a tree's height
(htgstp.f, activity 111) — a stronger disturbance than `HTGSTOP`: it removes a fraction of
the standing height rather than just slowing growth. In the cycle containing the date, for
each matching tree whose height is in `(HT1, HT2]`, the height is reduced to `H·(1 − PKIL)`
(with `PKIL` capped at 0.8). For a tall, large tree (`H ≥ 25`, `D ≥ 6`) whose implied broken
top diameter is `≥ 4"`, FVS records a **permanent broken top** (sets NORMHT/truncation) and
cuts the crown ratio accordingly. `PKIL` and the per-tree escape probability work exactly as
in `HTGSTOP` (`BACHLO(AVEPRB, STDPBR)`, `PRB`).
**Parameters:**
- `date`(1) — cycle/year the event fires. Default cycle 1.
- `species`(2) — target species: `0`/negative = all/group. Default all.
- `ht_min`(3) — HT1, lower height bound (ft, exclusive). Default `0`.
- `ht_max`(4) — HT2, upper height bound (ft, inclusive). Default `9999`.
- `prob`(5) — PRB, per-tree probability the tree is affected. Default `1`.
- `mean_severity`(6) — AVEPRB, mean fraction of height killed (capped at 0.8). Default `0`.
- `sd_severity`(7) — STDPBR, standard deviation of the kill fraction (`≤ 0` ⇒ deterministic). Default `0`.
**Example:**
```text
TOPKILL       2010.0       0.0      25.0    9999.0       1.0       0.3       0.0
```
```yaml
- TOPKILL: { date: 2010, species: 0, ht_min: 25, ht_max: 9999, prob: 1.0, mean_severity: 0.3, sd_severity: 0 }
```
*In 2010, tops-kills 30 % of the height of every tree taller than 25 ft, recording a permanent broken top on large trees.*

### Crown width, canopy cover and frozen ground

| Keyword | Fields and effect |
|---|---|
| `FIXCW` | (1) date, (2) species, (3) multiplier of crown width, default 1, for trees with (4) DBH at least 0 and (5) below 999. |
| `CWEQN` | (1) species, blank = all, (2) DBH where the equation changes. Next record, eight fields of 10 columns: `C0`–`C3` below that DBH, `C0`–`C3` above it. Crown width = C0 + C1·DBH + C2·DBH^C3. |
| `CCADJ` | (1) date, (2) coefficient of crown overlap in percent canopy cover, default 1. Without a date it applies from the start of the run. |
| `PRMFROST` | AK only. (1) date, (2) 1 = the stand is on permafrost, any other value = it is not. Changes the growth of the species that respond to it. |

```text
FIXCW           2010        DF       0.9       5.0
```
```yaml
- keyword: "FIXCW"
  params: ["2010", "DF", "0.9", "5.0"]
```
*From 2010 on, the crowns of Douglas-fir of 5 inches and more are 10 percent narrower.*

## Thinning & harvest

Thinning keywords schedule a **cut** on a given cycle. FVSjl runs them in two passes each cutting cycle (mirroring FVS `cuts.f`): first the **modifiers** (`SPECPREF`, `SPLEAVE`/`LEAVESP`, `MINHARV`, `SETPTHIN`, `TCONDMLT`) set the state the methods read, then the **methods** (`THIN*`) actually remove trees. Same-cycle activities apply in input order.

### What "thin from below" vs "thin from above" means

Every removal method works against a **residual target** — a density (basal area, trees/acre, SDI, relative density, or crown cover) you want the stand *left at* after the cut. The amount to remove is `current stocking − target`. The **direction** decides which trees are taken first to reach that target:

- **From below (low thinning)** — trees are ranked by size and the **smallest-diameter (or shortest) trees are removed first**, working *up* the size distribution until the residual target is met. Silviculturally this imitates natural suppression mortality: it clears out the overtopped, small, low-vigor stems and concentrates future growth on the largest dominant/codominant crop trees. It is the usual "improvement/tending" thin. Keywords: **THINBBA**, **THINBTA** (and `THINSDI`/`THINCC`/`THINRDEN`/`THINPT` with direction = 1).
- **From above (high/crown thinning)** — trees are ranked by size and the **largest-diameter trees are removed first**, working *down* until the residual is met. This harvests the most valuable large stems now (financial maturity, an overstory-removal/shelterwood cut, or a deliberate shift of size/species composition) and releases the smaller trees left behind. Keywords: **THINABA**, **THINATA** (and the index thins with direction = 2).
- **Throughout (proportional)** — direction = 0 on the index thins removes the same *fraction* from every eligible tree, preserving the diameter distribution.

The direction and the target *metric* (BA vs TPA) are baked into the keyword **name** for the four density thins (`B`/`A` = below/above; `BA`/`TA` = basal area / trees-per-acre target). The index thins carry direction in a field.

### The shared `THIN*` card layout

A THIN card is `KEYWORD` in cols 1–8, then up to seven 10-column fields. `year`(1) is always the date (blank ⇒ cycle 1; 1 to 40 = cycle, else calendar year). Fields 2–7 are method parameters, and **which slot means what depends on the keyword family**; there are three layouts, and the YAML names of each keyword follow its own:

| field | **THINBBA/ABA/BTA/ATA** (density thins) | **THINDBH / THINHT** (class-residual) | **THINSDI/CC/RDEN/PT** (index thins) |
|---|---|---|---|
| 1 | date | date | date |
| 2 | **residual target** (BA or TPA) | class lower bound (DBH / HT) | **residual target** (SDI / cover % / RD / metric) |
| 3 | **cut_efficiency** | class upper bound | **cut_efficiency** |
| 4 | dbh_min (`≥`) | cut_efficiency | species (SPDECD) |
| 5 | dbh_max (`<`) | species (SPDECD) | dbh_min (`≥`) |
| 6 | ht_min | residual TPA in class | dbh_max (`<`) |
| 7 | ht_max | residual BA in class | direction (0 throughout / 1 below / 2 above) |

- **target**(2) — the density the stand (or class) is thinned *down to*. Its units are the metric named by the keyword. A target ≥ current stocking cancels the cut.
- **cut_efficiency**(3 or 4) — the fraction (0–1) of each **selected** tree's trees-per-acre actually removed (see CUTEFF). Blank ⇒ the global `CUTEFF` default (1.0). Where a residual target binds, the method computes its own efficiency (`remove/stock`) so the residual is hit exactly; efficiency only *caps* the cut when there is no target.
- **dbh_min**(4)/**dbh_max**(5) — restrict the cut to a diameter window, inches; `≥ dbh_min` and `< dbh_max`. Default 0 / 999. On a density thin an *explicit* max `≤ dbh_min` (or `≤ 0`) is an empty class ⇒ no cut; on the SDI/CC/RDEN/PT/RDSL thins it is rejected at parse (ERRGRO 4, keyword ignored). Trees outside the window are untouched.
- **species** (SPDECD-decoded, base/spdecd.f: `0`/blank/`ALL` = all, a positive integer = species **sequence index**, an SPGROUP name or `−N` for [SPGROUP](#species-groups) *N*, else the variant's **alpha** code matched on its first two characters — FVS does not decode FIA/PLANTS codes here; an unknown code or an index > MAXSP ⇒ ERRGRO 4 and the keyword is ignored) — only the class-residual and index thins read a species field; the four density thins ignore species selection (bias them with `SPECPREF`, protect species with `SPLEAVE`).
- **ht_min/ht_max** (density thins only) — an optional total-height window, feet, applied like the DBH window.

> **Note on `SALVAGE`.** The base-model `SALVAGE` thinning keyword is *abandoned* in FVS (`cuts.f`) and is a recognized no-op in FVSjl. The active salvage operation is the **Fire & Fuels (FFE)** `SALVAGE` keyword (removes standing dead / snags) — documented under [Fire & fuels](#fire--fuels-ffe).

#### THINBBA
**What it does:** Thins **from below to a residual basal area**. Trees in the (optional) DBH/height window are ranked smallest-diameter-first and whole records are removed (each at `cut_efficiency`) until the stand's live basal area drops to the field-2 target; the last record is a partial cut that lands exactly on the target. This is the classic low-thinning-to-a-BA improvement cut — it strips the suppressed understory and leaves the largest crop trees.
**Parameters:**
- `year`(1) — date; blank ⇒ cycle 1, 1 to 40 = cycle number, else calendar year.
- `residual_basal_area`(2) — target residual BA, ft²/acre. A value ≥ current BA cancels the cut.
- `cut_efficiency`(3) — fraction 0–1 of each selected tree removed; blank ⇒ global CUTEFF (1.0).
- `dbh_min`(4) — smallest DBH eligible to cut, inches (`≥`). Default 0.
- `dbh_max`(5) — largest DBH eligible, inches (`<`); blank/`≤ dbh_min` ⇒ no upper limit.
- `ht_min`(6) — smallest total height eligible, ft (`≥`). Default 0. *(YAML slot named `species`.)*
- `ht_max`(7) — largest total height eligible, ft (`<`); blank ⇒ no upper limit. *(YAML slot named `plot`.)*
**Example:**
```text
THINBBA         2010       70.
```
```yaml
- THINBBA: { year: 2010, residual_basal_area: 70 }
```
*Thins the stand from below in 2010 down to 70 ft²/acre residual basal area, all species, all sizes.*

#### THINABA
**What it does:** Thins **from above to a residual basal area**. Identical to THINBBA but trees are ranked largest-diameter-first, so the biggest stems are harvested until BA falls to the target. Used for overstory removal / harvesting the most valuable large trees while releasing the smaller understory.
**Parameters:**
- `year`(1) — date.
- `residual_basal_area`(2) — target residual BA, ft²/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches (`≥`/`<`); defaults 0 / no limit.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `species`/`plot`)*.
**Example:**
```text
THINABA         2020       40.       1.0       12.
```
```yaml
- THINABA: { year: 2020, residual_basal_area: 40, cut_efficiency: 1.0, dbh_min: 12 }
```
*In 2020 removes the largest trees ≥ 12 in DBH down to a 40 ft²/acre residual — a from-above harvest of the big stems.*

#### THINBTA
**What it does:** Thins **from below to a residual trees-per-acre**. Same as THINBBA but the target metric is stem count: smallest trees are removed first until live TPA reaches the field-2 target. A density-control thin expressed in stems rather than basal area.
**Parameters:**
- `year`(1) — date.
- `residual_tpa`(2) — target residual trees/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `species`/`plot`)*.
**Example:**
```text
THINBTA         2015      300.
```
```yaml
- THINBTA: { year: 2015, residual_tpa: 300 }
```
*Reduces the stand from below in 2015 to 300 trees/acre residual.*

#### THINATA
**What it does:** Thins **from above to a residual trees-per-acre** — largest stems removed first until TPA reaches the target. Used when you want to cut the biggest trees but express the residual as stem count.
**Parameters:**
- `year`(1) — date.
- `residual_tpa`(2) — target residual trees/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `species`/`plot`)*.
**Example:**
```text
THINATA         2025      150.
```
```yaml
- THINATA: { year: 2025, residual_tpa: 150 }
```
*In 2025 harvests the largest trees down to 150 trees/acre.*

#### THINSDI
**What it does:** Thins to a residual **Stand Density Index** (Zeide summation SDI in SN: `Σ tpa·(DBH/10)^1.605`). Field 7 sets the direction — 0 removes the same fraction from every eligible tree (proportional), 1 thins from below, 2 from above — until the class SDI reaches the field-2 target. SDI is a size-independent density measure, so this targets stocking directly.
**Parameters:**
- `year`(1) — date.
- `residual_sdi`(2) — target residual SDI.
- `cut_efficiency`(3) — fraction 0–1; blank ⇒ CUTEFF (1.0). Bounds the from-below/above cut; the proportional path derives its own efficiency to hit the target.
- `species`(4) — SPDECD species/group filter (0 = all).
- `dbh_min`(5) / `dbh_max`(6) — DBH window, inches.
- `direction`(7) — 0 = throughout (proportional), 1 = from below, 2 = from above. Default 0.
**Example:**
```text
THINSDI         2030      200.                   0                            1.
```
```yaml
- THINSDI: { year: 2030, residual_sdi: 200, species: 0, direction: 1 }
```
*Thins from below in 2030 to a residual SDI of 200, all species.*

#### THINCC
**What it does:** Thins to a residual **crown/canopy cover percent**. The class metric is crown-cover area (`Σ tpa·CW²`, forest-grown crown widths); the target cover % is converted to an equivalent crown area and trees are removed (proportional/below/above per field 7) until cover drops to the target. A target ≥ 100 % cancels the cut. Used to manage canopy closure / light directly.
**Parameters:**
- `year`(1) — date.
- `residual_ccf`(2) — target residual canopy cover, percent (0–100). *(Schema name is `residual_ccf`; the value is a cover percent, not a CCF.)*
- `cut_efficiency`(3) — fraction 0–1; blank ⇒ CUTEFF (1.0).
- `species`(4) — SPDECD filter (0 = all).
- `dbh_min`(5) / `dbh_max`(6) — DBH window, inches.
- `direction`(7) — 0 throughout / 1 below / 2 above. Default 0.
**Example:**
```text
THINCC          2035       60.                                                1.
```
```yaml
- THINCC: { year: 2035, residual_ccf: 60, direction: 1 }
```
*Opens the canopy from below in 2035 to 60 % residual crown cover.*

#### THINHT
**What it does:** Removes trees within a **total-height class** down to a residual density. Like THINDBH but the class is bounded by height (fields 2–3) instead of diameter; within that height band it cuts `cut_efficiency` of each eligible record in record order until the residual TPA (field 6) and/or BA (field 7) target is met. Useful for taking out a specific height stratum.
**Parameters:**
- `year`(1) — date.
- `ht_min`(2) — lower height bound, ft (`≥`).
- `ht_max`(3) — upper height bound, ft (`<`); blank/`≤ ht_min` ⇒ no upper limit.
- `cut_efficiency`(4) — fraction 0–1; blank ⇒ CUTEFF (1.0).
- `species`(5) — SPDECD filter (0 = all).
- `residual_tpa`(6) — residual trees/acre left in the class.
- `residual_ba`(7) — residual basal area left in the class (ft²/acre); if > 0 the target is BA, else TPA.
**Example:**
```text
THINHT          2012        0.       25.        .8                 50.
```
```yaml
- THINHT: { year: 2012, ht_min: 0, ht_max: 25, cut_efficiency: 0.8, residual_tpa: 50 }
```
*In 2012 cuts 80 % of the stems under 25 ft tall, leaving 50 trees/acre in that height class.*

#### THINQFA
**What it does:** Thins a diameter distribution to a target **Q-factor** (a De Liocourt reverse-J: each smaller 1-inch-class holds `Q` times the trees of the next-larger class). It back-computes a per-DBH-class residual TPA/BA/SDI from the overall target and the Q ratio, then thins each class to it — shaping an uneven-aged/selection structure rather than a single flat residual. This is a **two-record** keyword: the second line is the target-units switch.
**Parameters (record 1):**
- `year`(1) — date.
- `dbh_min`(2) — smallest DBH class, inches. Default 0.
- `dbh_max`(3) — largest DBH class, inches. Default 24.
- `species`(4) — SPDECD filter (0 = all).
- `q_factor`(5) — the between-class ratio Q. Default 1.4.
- `class_width`(6) — diameter class width, inches. Default 2.
- `target`(7) — overall residual target (interpreted per record 2).
**Parameters (record 2):**
- units switch — one integer: `≤ 0` ⇒ target is basal area, `= 1` ⇒ trees/acre, `> 1` ⇒ SDI.
**Example:**
```text
THINQFA         2040        2.       20.        0.       1.3        2.       60.
1
```
```yaml
- keyword: "THINQFA"
  params: ["2040", "2", "20", "0", "1.3", "2", "60"]
- raw: "1"
```
*In 2040 shapes a reverse-J distribution across the 2–20 in classes (Q = 1.3, 2-in classes) to a 60 trees/acre target (the trailing `1` = TPA units).*

#### THINRDEN
**What it does:** Thins to a residual **Curtis relative density** (RD, a density index linearised about QMD). Direction (field 7) selects proportional/below/above; trees are removed until the class RD reaches the field-2 target. An alternative density metric to SDI, common in eastern management.
**Parameters:**
- `year`(1) — date.
- `residual_relsdi`(2) — target residual relative density.
- `cut_efficiency`(3) — fraction 0–1; blank ⇒ CUTEFF (1.0).
- `species`(4) — SPDECD filter (0 = all).
- `dbh_min`(5) / `dbh_max`(6) — DBH window, inches.
- `direction`(7) — 0 throughout / 1 below / 2 above. Default 0.
**Example:**
```text
THINRDEN        2018       50.                                                1.
```
```yaml
- THINRDEN: { year: 2018, residual_relsdi: 50, direction: 1 }
```
*Thins from below in 2018 to a residual Curtis relative density of 50.*

#### THINDBH
**What it does:** Removes a proportion of trees within a **DBH class** down to a residual density. Within the diameter window (fields 2–3) and species filter it cuts `cut_efficiency` of each eligible record in record order until the residual TPA (field 6) and/or BA (field 7) is reached; with no residual target it simply removes `cut_efficiency` of every tree in the window. The workhorse "cut this size range of this species by X%" operation.
**Parameters:**
- `year`(1) — date.
- `dbh_min`(2) — lower DBH bound, inches (`≥`).
- `dbh_max`(3) — upper DBH bound, inches (`<`); blank/`≤ dbh_min` ⇒ no upper limit.
- `cut_efficiency`(4) — fraction 0–1 of each selected tree removed; blank ⇒ CUTEFF (1.0).
- `species`(5) — SPDECD filter (0 = all, `−N` = SPGROUP N).
- `residual_tpa`(6) — residual trees/acre left in the class (0 = cut to efficiency, no TPA floor).
- `residual_ba`(7) — residual basal area left in the class, ft²/acre (if > 0 the target is BA).
**Example:**
```text
THINDBH         2015        0.       12.        .8
```
```yaml
- THINDBH: { year: 2015, dbh_min: 0, dbh_max: 12, cut_efficiency: 0.8 }
```
*In 2015 removes 80 % of the trees under 12 in DBH (all species, no residual floor).*

#### THINPT
**What it does:** A **point-level** thin: each sample point is thinned independently to a residual, in the metric and on the point(s) named by a preceding `SETPTHIN` card this cycle (TPA, BA, SDI, crown cover, or Curtis RD). THINPT itself supplies the residual value, DBH window, and direction; the per-point stocking is scaled by the point count. Used to model treatments applied point-by-point rather than to the whole-stand average. (Requires a same-cycle `SETPTHIN`; without one it is a no-op.)
**Parameters:**
- `year`(1) — date.
- `residual`(2) — target residual, in the SETPTHIN metric.
- `cut_efficiency`(3) — fraction 0–1; blank ⇒ CUTEFF (1.0).
- `species`(4) — SPDECD filter (0 = all).
- `dbh_min`(5) / `dbh_max`(6) — DBH window, inches.
- `direction`(7) — 0 throughout / 1 below / 2 above.
**Example:**
```text
SETPTHIN        2020        0.        2.
THINPT          2020       40.                                                1.
```
```yaml
- SETPTHIN: { year: 2020, point: 0, metric: 2 }
- THINPT:   { year: 2020, residual: 40, direction: 1 }
```
*SETPTHIN selects all points with a basal-area metric; THINPT then thins each point from below to 40 ft²/acre residual BA in 2020.*

#### SETPTHIN
**What it does:** Sets the point-thinning **prescription** that a same-cycle `THINPT` reads: which sample point to treat (0 = every point) and which density **metric** the THINPT residual is expressed in. It removes no trees itself — it only arms THINPT.
**Parameters:**
- `year`(1) — date.
- `point`(2) — sample-point number to thin; `0` = all points. Default 0.
- `metric`(3) — residual metric code: `1` = trees/acre, `2` = basal area, `3` = SDI (Zeide), `4` = crown cover, `5` = Curtis relative density.
**Example:**
```text
SETPTHIN        2020        3.        1.
```
```yaml
- SETPTHIN: { year: 2020, point: 3, metric: 1 }
```
*Arms a trees-per-acre-metric point thin on point 3 in 2020 (paired with a THINPT that supplies the residual TPA).*

#### THINAUTO
**What it does:** **Automatic density-triggered** thinning. When the stand's stocking reaches `autmax` % of full/normal stocking (Reineke SDImax basis in SN/NE) the stand is thinned **from below** down to `autmin` % of full stocking; below the trigger it does nothing. Lets a single card impose a repeating "thin whenever it gets too dense" regime keyed to natural stocking rather than a fixed year.
**Parameters:**
- `year`(1) — date the automatic rule becomes active.
- `autmin`(2) — lower stocking bound, percent of full stocking (the residual). Default 45.
- `autmax`(3) — upper stocking bound, percent — the trigger. Default 60.
- `cut_efficiency`(4) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
**Example:**
```text
THINAUTO        2000       50.       70.
```
```yaml
- THINAUTO: { year: 2000, autmin: 50, autmax: 70 }
```
*From 2000 on, whenever stocking reaches 70 % of full it is thinned from below back to 50 %.*

#### THINPRSC
**What it does:** A **prescription** thin: it removes exactly the tree records the user **pre-marked** with a cut code in the input tree data (cut code ≥ 2), at `cut_efficiency`, across all species and diameters. Rather than a density rule, this replays a marked-tree cruise/marking — the model cuts the stems the field crew flagged.
**Parameters:**
- `year`(1) — date.
- `cut_efficiency`(2) — fraction 0–1 of each marked record removed; blank ⇒ CUTEFF (1.0). (A record left at ≤ 0.0005 residual is removed whole.)
**Example:**
```text
THINPRSC        2010       1.0
```
```yaml
- keyword: "THINPRSC"
  params: ["2010", "1.0"]
```
*In 2010 removes every tree record marked with a cut code ≥ 2 in the tree list, at full efficiency.*

#### SPECPREF
**What it does:** Sets a per-species **removal preference** that biases the ordering of any thin: the preference value is added to each tree's cut-priority weight, so a species with a higher value is removed *before* others of the same size. It does not by itself remove trees — it steers *which* species the density thins take first (e.g. "when thinning, take the pines before the oaks"). Persists until changed.
**Parameters:**
- `year`(1) — date the preference takes effect.
- `species`(2) — SPDECD species/group: a code, a positive sequence index, `0` = all, `−N` = SPGROUP N.
- `preference`(3) — integer priority added to the removal weight; higher ⇒ removed earlier.
**Example:**
```text
SPECPREF        2010        LP        5.
```
```yaml
- SPECPREF: { year: 2010, species: "LP", preference: 5 }
```
*From 2010, loblolly pine gets a +5 removal preference, so thins take loblolly ahead of equally-sized trees of other species.*

#### LEAVESP
**What it does:** Marks a species as **protected (leave)** — a "leave" species is excluded from *every* thin: its trees count toward neither the class stocking nor the removal, so no cut touches them. `LEAVESP` is an alias of `SPLEAVE`. Use it to hold a species entirely out of harvest (e.g. protect a hardwood or a rare species while thinning conifers).
**Parameters:**
- `year`(1) — date the flag takes effect.
- `species`(2) — SPDECD species/group: a code/index, `0` = reset all species to *not* protected, `−N` = SPGROUP N.
- `leave_flag`(3) — `> 0` ⇒ protect (leave); `≤ 0` ⇒ clear the flag. Default protects when the species field is given.
**Example:**
```text
LEAVESP         2010        WO        1.
```
```yaml
- LEAVESP: { year: 2010, species: "WO", leave_flag: 1 }
```
*Protects white oak from all thinning starting in 2010.*

#### SPLEAVE
**What it does:** Identical to `LEAVESP` (same handler, cut code 206): flags a species as a **leave species** that is excluded from every thinning operation. Provided as the alternate spelling FVS accepts.
**Parameters:**
- `year`(1) — date.
- `species`(2) — SPDECD species/group; `0` = reset all, `−N` = SPGROUP N.
- `leave_flag`(3) — `> 0` protect, `≤ 0` clear.
**Example:**
```text
SPLEAVE         2010        -2        1.
```
```yaml
- SPLEAVE: { year: 2010, species: -2, leave_flag: 1 }
```
*Protects every species in [SPGROUP](#species-groups) 2 from thinning starting in 2010.*

#### CUTEFF
**What it does:** Sets the **default cut efficiency** — the proportion of the **selected** trees that a thin actually removes when its own `cut_efficiency` field is left blank. "Selected trees" are the stems a thinning rule picked for removal: those inside the DBH/height window and passing the species filter (and not protected by `SPLEAVE`), ranked by the method. An efficiency of 1.0 removes the whole selection to the target; 0.8 models an imperfect operation that removes 80 % of each marked stem's trees-per-acre and misses 20 %. It also supplies the default proportion for the blank-field forms of THINPRSC/THINAUTO (and TOPKILL/HTGSTOP damage proportions).
**Parameters:**
- `proportion`(1) — default cut/affect fraction, 0–1. FVS default is 1.0.
**Example:**
```text
CUTEFF           0.9
```
```yaml
- CUTEFF: { proportion: 0.9 }
```
*Makes every later thin that omits its efficiency field remove 90 % of the trees it selects instead of 100 %.*

#### MINHARV
**What it does:** Sets **minimum-harvest thresholds** that gate a cut: after a cutting cycle's thins are computed, if the total removal falls **below any** threshold that is set (basal area, total cubic, merch cubic, sawlog cubic, or board feet), the *entire* cut is **canceled** and the stand restored to pre-thin. This models "don't bother logging unless the sale is big enough to be worthwhile." Thresholds persist across cycles once set; defaults of 0 leave the gate off.
**Parameters:**
- `year`(1) — date the thresholds take effect.
- `ba_min`(2) — minimum removed basal area, ft²/acre.
- `tcf_min`(3) — minimum removed total cubic volume, ft³/acre.
- `cf_min`(4) — minimum removed merchantable cubic volume, ft³/acre.
- `scf_min`(5) — minimum removed sawlog cubic volume, ft³/acre.
- `bf_min`(6) — minimum removed board-foot volume, bd ft/acre.
**Example:**
```text
MINHARV         2010       20.
```
```yaml
- MINHARV: { year: 2010, ba_min: 20 }
```
*From 2010, any scheduled cut that would remove less than 20 ft²/acre of basal area is canceled outright.*

#### SALVAGE  *(outside `FMIN`: not a keyword)*
**What it does:** Nothing. FVS took its base-model `SALVAGE` out of the keyword table, so that a `SALVAGE` card outside a block raises
error FVS01 and is skipped; FVSjl does the same. To remove dead trees use [`SALVAGE` or `SALVSP` inside `FMIN`](#salvage-ffe).
**Parameters:** *(none acted on — inert in the base model.)*
**Example:**
```text
SALVAGE         2010
```
```yaml
- keyword: "SALVAGE"
  params: ["2010"]
```
*Error FVS01, no effect; use the FFE SALVAGE keyword (inside an FMIN block) to actually salvage dead trees.*

#### YARDLOSS
**What it does:** Models **yarding / logging loss** — a fraction of the harvested volume that is left on site during extraction instead of being hauled out. It scales the **reported** removed merchantable, sawlog, and board-foot volumes by `(1 − PRLOST)` (total cubic and basal area still reflect the full physical removal), and routes the lost material into the fuel/down-wood pools, split into downed vs standing pieces. Used to make harvest-yield reporting reflect real extraction losses.
**Parameters:**
- `year`(1) — date the loss fractions take effect.
- `prlost`(2) — proportion of the harvested merch/saw/board volume lost in yarding (left on site), 0–1. Default 0 (inactive).
- `prdsng`(3) — of that yarding loss, the proportion left as **downed** material; the remainder `(1 − prdsng)` becomes standing snags. 0–1.
- `prcrwn`(4) — the crown proportion of the loss, 0–1.
**Example:**
```text
YARDLOSS        2015       0.1       0.7       0.5
```
```yaml
- keyword: "YARDLOSS"
  params: ["2015", "0.1", "0.7", "0.5"]
```
*From 2015, 10 % of harvested merchantable/sawlog/board volume is lost in yarding (70 % of it downed, 30 % left as snags), reducing reported yields and adding to the down-wood pools.*

### Pruning and the northeastern density thinning

| Keyword | Fields and effect |
|---|---|
| `PRUNE` | (1) date, (2) method: 1 to a height of (3) feet, 2 (default) the same but at most the share (4) of the crown, 3 the same but not at all beyond that share, 4 the share (4) of the crown, 5 (3) feet off the crown, 6 and 7 like 2 and 3 with (3) as the length of the crown; (3) feet; (4) share, default 0.5; (5) species, (6) smallest DBH, (7) DBH below which trees are pruned, default 99. Raises the crown base. |
| `THINRDSL` | NE only; elsewhere FVS prints that the keyword is not valid and goes on. Thins to a residual relative density of the SILVAH guide. Fields as in [`THINRDEN`](#thinrden): (1) date, (2) residual (required), (3) efficiency, (4) species, (5) smallest and (6) largest DBH, (7) 0 throughout, 1 from below, 2 from above. |

## Establishment & regeneration

The Southern (SN) variant — like NE/CS/LS — implements a **partial, keyword-driven** establishment model: FVSjl does not spontaneously add ingrowth on its own. New trees enter the stand only where you explicitly schedule them inside an **establishment packet**. A packet is the block of cards bracketed by `ESTAB … END`: `ESTAB` opens it and carries the *date of the triggering disturbance* (a harvest, fire, site-prep, etc.); the `PLANT`, `NATURAL`, and `SPROUT` cards inside it each schedule one regeneration activity relative to that disturbance; `END` closes the packet. The bracket matters because the sub-keywords (`PLANT`/`NATURAL`/`SPROUT`/`NOSPROUT`/`TALLY`) are *establishment-extension* keywords read by the ESIN parser only **inside** a packet — a bare `SPROUT` at top level is an "INVALID KEYWORD" in stock FVS (FVSjl still tolerates the standalone `NOSPROUT`/`NOAUTOES` disable forms).

#### ESTAB
**What it does:** Opens an establishment packet and reads cards until `END`. Field 1 is the *date of the disturbance* that this regeneration responds to (`IDSDAT`), which anchors the timing of every `PLANT`/`NATURAL` inside (age/height are grown from it via the ESNUTR/ESSUBH delay-and-generation-time logic). At `END`, FVSjl schedules a `TALLY` establishment trigger (activity 427) at the disturbance date and marks the packet's date sentinel so downstream defaulting applies. The packet is what makes regeneration *conditional on a disturbance year* rather than a free-standing planting.
**Parameters:**
- `date`(1) — calendar year or cycle number (1 to 40) of the disturbance the packet responds to; blank ⇒ treated as unset (defaulted downstream). No other fields.
**Example:**
```text
ESTAB         2000.0
PLANT         2000.0      LP       300.0      90.0
NATURAL       2000.0      WO        50.0      80.0       3.0       1.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - PLANT: { year: 2000, species: "LP", tpa: 300, survival_pct: 90 }
    - NATURAL: { year: 2000, species: "WO", tpa: 50, survival_pct: 80, age: 3, height: 1 }
    - END: {}
```
*Opens a packet keyed to a year-2000 disturbance, plants 300 loblolly pine/ac at 90 % survival, and adds 50 natural white-oak seedlings/ac, then closes the packet.*

#### PLANT
**What it does:** Schedules a **planting** — an operator-established cohort (`MANAGD`/artificial regeneration) of a chosen species at a given date. FVSjl creates the seedling records at that cycle: it spreads `tpa · survival_pct/100` across the inventory point replicates, drawing an established height per replicate from the species' establishment height-at-age curve (ESSUBH) plus a BACHLO random draw, then back-solves DBH. A planted cohort also flips the managed-stand flag that feeds the `dg_planted` diameter-growth term. Species must resolve (alpha code like `LP`, an FIA number, or a numeric sequence index) or the card silently plants nothing.
**Parameters:**
- `year`(1) — planting year or cycle number (1 to 40); blank ⇒ cycle 1.
- `species`(2) — species to plant: 2-letter alpha code (e.g. `LP`), FIA number, or numeric sequence index (SPDECD-decoded). Required; unresolved ⇒ no trees.
- `tpa`(3) — trees per acre established (before survival). **Must be > 0** or the card is skipped (esin.f:143).
- `survival_pct`(4) — percent surviving to the tally, applied as `tpa·survival/100`. Out-of-range (< 0.001 or > 100) ⇒ defaults to **100 %** (esin.f:149).
- `age`(5) — age of the planting stock at establishment, years; default 0 (seedling). Feeds the ESSUBH base-height computation.
- `height`(6) — override established height, feet; default 0 ⇒ model-derived height.
- `shade`(7) — shade/tolerance code carried for the seedling; default 0.
**Example:**
```text
ESTAB         2005.0
PLANT         2005.0      LP       435.0      85.0       1.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2005 }
    - PLANT: { year: 2005, species: "LP", tpa: 435, survival_pct: 85, age: 1 }
    - END: {}
```
*Plants 435 loblolly pine/ac of age-1 stock in 2005 at 85 % survival (≈ 370 surviving seedlings/ac).*

#### NATURAL
**What it does:** Schedules **natural regeneration** — seedlings arriving on their own (seed-fall/advance regeneration) after the disturbance, as opposed to operator planting. It uses the identical field layout and creation path as `PLANT`, but does **not** set the managed-stand flag, and its established heights are drawn on the natural-height acceptance window (estab.f) rather than the planted path. Use it to represent expected volunteer ingrowth of a species you did not plant.
**Parameters:**
- `year`(1) — regeneration year or cycle number (1 to 40); blank ⇒ cycle 1.
- `species`(2) — species (alpha/FIA/numeric index, SPDECD-decoded). Required.
- `tpa`(3) — trees per acre; **must be > 0** or skipped.
- `survival_pct`(4) — percent surviving; out-of-range ⇒ 100 %.
- `age`(5) — seedling age at establishment, years; default 0.
- `height`(6) — override height, feet; default 0 ⇒ model-derived.
- `shade`(7) — shade/tolerance code; default 0.
**Example:**
```text
ESTAB         2000.0
NATURAL       2000.0      WO        80.0      75.0       2.0
NATURAL       2000.0      RM       120.0     100.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - NATURAL: { year: 2000, species: "WO", tpa: 80, survival_pct: 75, age: 2 }
    - NATURAL: { year: 2000, species: "RM", tpa: 120, survival_pct: 100 }
    - END: {}
```
*Adds 80 white-oak/ac (age 2, 75 % survival) and 120 red-maple/ac (100 % survival) as natural ingrowth after a year-2000 disturbance.*

#### SPROUT
**What it does:** Enables (and parameterizes) **stump sprouting** — vegetative regeneration where cut or killed hardwood stumps re-sprout. It is an establishment sub-keyword read inside an `ESTAB` packet (esin.f option 26). By itself it sets the sprouting flag `LSPRUT = true`; its fields optionally scale the sprout **count** and **height** and restrict which parent-stump diameters sprout. Species selection is variant-aware: FVSjl validates the chosen species (or every member of a species group) against the variant's known sprouters (`is_sprouting`/ISPSPE) — a species that cannot sprout, a group where not all members sprout, or the −999 "no-species" sentinel instead **disables** sprouting. A bare `SPROUT <date>` (blank species ⇒ 0 ⇒ ALL) enables all-species sprouting.
**Parameters:**
- `date`(1) — activation date (year or cycle).
- `species`(2) — SPDECD selector: `0`/blank = all sprouting species, `−N` = SPGROUP group *N*, `> 0` = a single species; must be a valid sprouter or sprouting is turned off.
- `smult`(3) — sprout-count multiplier applied to the parent; default **1**.
- `hmult`(4) — sprout-height multiplier; default **1**.
- `dbh_lo`(5) — lower parent-stump DBH bound for the override window, inches; default **0**.
- `dbh_hi`(6) — upper parent-stump DBH bound, inches; default **999**.
**Example:**
```text
ESTAB         2010.0
SPROUT        2010.0      WO         3.0       1.0       0.0      20.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2010 }
    - SPROUT: { year: 2010, species: "WO", smult: 3, hmult: 1, dbh_lo: 0, dbh_hi: 20 }
    - END: {}
```
*Enables stump sprouting in 2010, tripling the sprout count of white-oak stumps 0–20 in DBH (with default sprout height).*

#### NOSPROUT
**What it does:** Disables stump sprouting (`LSPRUT = false`, esin.f option 27). It is the explicit "off" switch for the sprouting process — the counterpart to `SPROUT`. FVSjl accepts it both **inside** an `ESTAB` packet (its native ESIN position) and as a standalone top-level card.
**Parameters:** *(none)* — a date field, if present, is ignored.
**Example:**
```text
NOSPROUT
```
```yaml
- regeneration:
    - NOSPROUT: {}
```
*Turns off all stump sprouting for the run.*

#### NOAUTOES
**What it does:** Disables **automatic establishment** — the model's would-be spontaneous ingrowth/auto stump-sprouting (estab.f `LFLAG`). In FVSjl this clears the same sprouting/auto-establishment flag (`LSPRUT = false`), so no trees are added except those you schedule with `PLANT`/`NATURAL`/`SPROUT`. Note the SN variant is already a *partial, keyword-driven* model with no full automatic ingrowth, so `NOAUTOES` chiefly documents intent and suppresses any auto stump-sprouting; the deliberately scheduled regeneration in a packet is unaffected.
**Parameters:** *(none)*
**Example:**
```text
NOAUTOES
```
```yaml
- regeneration:
    - NOAUTOES: {}
```
*Suppresses automatic establishment so only explicitly scheduled regeneration enters the stand.*

> **Order-significance.** Within a packet the cards apply in the order written, and the bracket is mandatory: `ESTAB` first, then any mix of `PLANT`/`NATURAL`/`SPROUT`/`NOSPROUT`, then `END`. A `SPROUT`/`NOSPROUT` that both appear resolve to whichever came **last**. `PLANT`/`NATURAL` cards with the same year accumulate (multiple species/cohorts). A `SPROUT` naming a `−N` group requires that `SPGROUP` group to have been defined earlier in the file.

## Establishment packet — ingrowth, tally & site prep

These are the remaining sub-keywords read **inside** an `ESTAB … END` packet by the establishment
parser (`kw_estab!`, src/engine/keyword_dispatch.jl; ESIN reader estb/esin.f). Where `ESTAB`/`PLANT`/
`NATURAL`/`SPROUT`/`NOSPROUT` schedule *what* regenerates, these cards tune *how* the establishment/AUTOES
model tallies ingrowth, replicates plots, prepares the site, and scales per-species occurrence and height —
plus a few cards that only control what the text report prints. They all live between the `ESTAB` line and its `END`.

#### STOCKADJ
**What it does:** Sets the **stockability adjustment** — a multiplier on the establishment stocking probability. The AUTOES model draws each plot's regeneration off `PROB1 = logistic(PN + ESB − ESB1) · STOADJ` (estab.f:579), so `STOADJ < 1` thins the predicted natural regeneration and `STOADJ = 0` cancels it entirely (this is exactly what a `NATURAL` card implies — esin.f:1230 `NATURAL IMPLIES STOCKADJ = 0.0`). Default 1.0 is inert.
**Parameters:**
- `date`(1) — the date/cycle the adjustment takes effect (`STOCKADJ <date> <mult>`).
- `mult`(2) — stockability multiplier `STOADJ`. A **blank field 2 ⇒ 0.0** (which cancels natural-regeneration prediction — the oracle echo prints `MULTIPLIER= 0.00`); clamped to ≥ 0.001 before the multiply (estab.f:578). When no `STOCKADJ` card is present the multiplier is 1.0 (inert).
> **Field layout (fixed 2026-09).** `esin.f` opt 13 reads **field 1 = date/cycle** (`IDT = IFIX`) and **field 2 = the multiplier**, scheduling it at activity 440 for that date (echo: `DATE/CYCLE=…; MULTIPLIER=…`). FVSjl now matches — validated against the live FVSie echo (`STOCKADJ 2000. 0.5` → `DATE/CYCLE= 2000; MULTIPLIER= 0.50`; the multiplier applies at the scheduled establishment cycle). Put the date in field 1 and the multiplier in field 2.
**Example:**
```text
ESTAB         2000.0
STOCKADJ      2000.       0.5
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - STOCKADJ: { date: 2000, mult: 0.5 }
    - END: {}
```
*Halves the predicted natural-regeneration stocking probability at the 2000 establishment cycle.*

#### TALLY
**What it does:** Schedules a **user establishment tally** at a date — a one-off request to run the establishment model (count/add regeneration) in the cycle containing that date, independent of the automatic disturbance/ingrowth tallies. FVSjl pushes a scheduled activity (code 427) at the date; the tally is honored inside the AUTOES scheduler's staleness window (`KDT+1 − IDSDAT ≤ 20`, esnutr.f). `TALLYONE` (code 428) and `TALLYTWO` (code 429) are the same mechanism keyed to establishment tally #1 vs #2 (a continuation), where `NTALLY = IACTK − 427`.
**Parameters:**
- `date`(1) — date/cycle of the tally (calendar year or cycle number from 1 to 40); **required** (a blank date is an error in FVS). Scheduled at `max(1, date)`.
- `disturbance_date`(2) — date of the triggering disturbance (esin.f defaults it to the packet's `IDSDAT`); a number below 1000 is a cycle. A tally more than 20 years after it is not made.
**Example:**
```text
ESTAB         2000.0
TALLY         2005.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - TALLY: { date: 2005 }
    - END: {}
```
*Requests an establishment tally in the 2005 cycle.*

#### TALLYONE
**What it does:** Schedules establishment **tally #1** (activity 428, `NTALLY = 1` — the disturbance tally) at a date. Same field layout and scheduling path as `TALLY`; distinguished only by its activity code so the AUTOES bookkeeping treats it as the first tally of a disturbance sequence rather than a continuation.
**Parameters:**
- `date`(1) — date/cycle of the tally; required.
- `disturbance_date`(2) — disturbance date (defaults to the packet `IDSDAT`); parsed by FVS, unused by FVSjl.
**Example:**
```text
ESTAB         2000.0
TALLYONE      2000.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - TALLYONE: { date: 2000 }
    - END: {}
```
*Schedules the disturbance-year establishment tally at 2000.*

#### TALLYTWO
**What it does:** Schedules establishment **tally #2** (activity 429, `NTALLY = 2` — the continuation tally) at a date, i.e. a follow-up counting pass after `TALLY`/`TALLYONE` that books only the increment over the prior tally. Same field layout as `TALLY`.
**Parameters:**
- `date`(1) — date/cycle of the continuation tally; required.
- `disturbance_date`(2) — disturbance date (defaults to `IDSDAT`); parsed by FVS, unused by FVSjl.
**Example:**
```text
ESTAB         2000.0
TALLYONE      2000.0
TALLYTWO      2005.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - TALLYONE: { date: 2000 }
    - TALLYTWO: { date: 2005 }
    - END: {}
```
*Adds a 2005 continuation tally that counts the regeneration added since the 2000 tally.*

#### THRSHOLD
**What it does:** Sets the **removal-fraction thresholds** that gate automatic (AUTOES) tallies after a thinning. When a within-cycle thin removes at least `THRES1` of the stand it triggers a single regeneration tally; a removal reaching `THRES2` triggers a full tally sequence (a heavier disturbance persists into the next cycle). Lets you tune how aggressive a harvest must be before the model adds regeneration.
**Parameters:**
- `lower_pct`(1) — lower removal percent → `THRES1 = field/100`, clamped to **[0.025, 0.950]**; default **10 %** (0.10). Blank ⇒ unchanged.
- `upper_pct`(2) — upper removal percent → `THRES2 = field/100`, clamped to **[0.050, 0.975]**; default **30 %** (0.30). Blank ⇒ unchanged.
**Example:**
```text
ESTAB         2000.0
THRSHOLD      20.0      50.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - THRSHOLD: { lower_pct: 20, upper_pct: 50 }
    - END: {}
```
*Requires ≥ 20 % removal to fire a single regen tally and ≥ 50 % for a full tally sequence.*

#### INGROW
**What it does:** Enables **automatic ingrowth** (`LINGRW = true`) — the model's periodic addition of ingrowth trees on the estab-gap rule. It is the "on" switch (the default is already on); use it to re-enable ingrowth after a `NOINGROW`, or to document intent.
**Parameters:** *(none)*
**Example:**
```text
ESTAB         2000.0
INGROW
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - INGROW: {}
    - END: {}
```
*Turns automatic ingrowth back on.*

#### NOINGROW
**What it does:** Disables **automatic ingrowth** (`LINGRW = false`), so no periodic ingrowth trees are added — only the tallies/plantings you schedule explicitly enter the stand. A `NATURAL` card implies `NOINGROW` (esin.f:1230).
**Parameters:** *(none)*
**Example:**
```text
ESTAB         2000.0
NOINGROW
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - NOINGROW: {}
    - END: {}
```
*Suppresses the automatic periodic ingrowth.*

#### AUTALLY
**What it does:** Enables **automatic tallies** after thinnings (`LAUTAL = true`) — the AUTOES trigger that runs a regeneration tally whenever a thin removes at least the `THRSHOLD` fraction of the stand. The "on" switch (default on); the counterpart to `NOAUTALY`.
**Parameters:** *(none)*
**Example:**
```text
ESTAB         2000.0
AUTALLY
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - AUTALLY: {}
    - END: {}
```
*Re-enables the automatic post-thinning regeneration tallies.*

#### NOAUTALY
**What it does:** Disables **automatic tallies** after thinnings (`LAUTAL = false`), so a heavy harvest does not itself trigger a regeneration tally. A `NATURAL` card implies `NOAUTALY` (esin.f:1230).
**Parameters:** *(none)*
**Example:**
```text
ESTAB         2000.0
NOAUTALY
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - NOAUTALY: {}
    - END: {}
```
*Suppresses the automatic post-thinning regeneration tallies.*

#### MINPLOTS
**What it does:** Sets the **minimum number of establishment plots to project** (`MINREP`). The establishment model replicates the inventory points up to this target — `DUPNPT = NPTIDS · ceil(MINREP / NPTIDS)` plots are looped — which sets the length of the ESRANN establishment random-draw stream. Raising it therefore changes both plot replication and the RNG sequence (measured model-affecting: on the under-stocked IE fixture `MINPLOTS 100` shifts the tally-2 seed 61997 → 31334). Default 50 (esinit.f).
**Parameters:**
- `minplots`(1) — minimum plots to project (`MINREP`); values **< 20 are raised to 20** (esin.f:587-588). Default **50**.
**Example:**
```text
ESTAB         2000.0
MINPLOTS     100.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - MINPLOTS: { minplots: 100 }
    - END: {}
```
*Replicates the inventory to at least 100 establishment plots (lengthening the regen draw stream).*

#### MECHPREP
**What it does:** Schedules **mechanical site preparation** (activity 493). On the disturbance tally, a fraction of the replicated establishment plots is flagged as mechanically prepped, and each prepped plot draws its regeneration from a site-prep-specific species/advance mix (the per-plot `IPPREP` sampled off the WK6 site-prep RNG vector; estb/esetpr.f + estab.f:373-399). Represents scarification/scalping done to favor regeneration.
**Parameters:**
- `date`(1) — date/cycle of the site prep; scheduled at `max(1, date)`.
- `pct_plots`(2) — percent of plots to prepare, **0–100** (clamped); default **0**.
**Example:**
```text
ESTAB         2000.0
MECHPREP      2000.0     50.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - MECHPREP: { date: 2000, pct_plots: 50 }
    - END: {}
```
*Mechanically prepares 50 % of the establishment plots in 2000.*

#### BURNPREP
**What it does:** Schedules **broadcast-burn site preparation** (activity 491). Identical mechanism to `MECHPREP` but assigns the burn site-prep code to the sampled plots, so their regeneration is drawn from the burn-prep species/advance mix. Represents prescribed slash/broadcast burning to prepare a seedbed.
**Parameters:**
- `date`(1) — date/cycle of the burn prep; scheduled at `max(1, date)`.
- `pct_plots`(2) — percent of plots to prepare, **0–100** (clamped); default **0**.
**Example:**
```text
ESTAB         2000.0
BURNPREP      2000.0     75.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - BURNPREP: { date: 2000, pct_plots: 75 }
    - END: {}
```
*Broadcast-burns 75 % of the establishment plots in 2000.*

#### SPECMULT
**What it does:** Sets a per-species **establishment-occupancy multiplier** (`XESMLT`). The advance-regen occupancy each species contributes is `occ = OCURHT · XESMLT · OCURNF`, so `SPECMULT` scales a species' share of the regenerating stand linearly (e.g. ×2 doubles its predicted advance-regen probability). Default lookup 1.0 (inert). Scheduled by date (activity 95).
**Parameters:**
- `date`(1) — date/cycle field; the change applies from that cycle on.
- `species`(2) — SPDECD selector: `0`/blank = **all** species, `−N` = SPGROUP group *N*, `> 0` = a single species index.
- `mult`(3) — occupancy multiplier `XESMLT`; **negative values are set to 0** (esin.f:305); default **1.0**.
**Example:**
```text
ESTAB         2000.0
SPECMULT      2000.0      3.0       2.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - SPECMULT: { date: 2000, species: 3, mult: 2.0 }
    - END: {}
```
*Doubles the establishment occupancy of species 3; a later `SPECMULT … 0 …` (all species) would overwrite it.*

#### HTADJ
**What it does:** Sets a per-species **height adjustment** (`HTADJ`) added to each established tree's height before the `XMIN`/`HHTMAX` clamps (estab.f). Positive shifts the regen cohort taller, negative shorter. Default lookup 0.0 (inert). Scheduled by date (activity 442).
**Parameters:**
- `date`(1) — date/cycle field; the change applies from that cycle on.
- `species`(2) — SPDECD selector: `0`/blank = all, `−N` = SPGROUP group *N*, `> 0` = a single species.
- `adj`(3) — height adjustment, feet, added to the established height; default **0.0**.
**Example:**
```text
ESTAB         2000.0
HTADJ         2000.0      3.0       5.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - HTADJ: { date: 2000, species: 3, adj: 5.0 }
    - END: {}
```
*Adds 5 ft to the established height of species 3's regeneration (validated ~bit-exact vs FVSci: Δmean 4.993 ft).*

#### ADDTREES
**What it does:** Bridges regeneration to an **external regeneration-model executable** (esin.f opt 28 → `estb/esaddt.f`, activity `432`). With `method = 1` the NEXT card is a shell command line (`CMDLN`). When the scheduled activity fires at the ESNUTR establishment seam, FVSjl writes a `.es1` stand-summary file (`<KWDFIL>_<NPLT>_<KDT>_<VARACD>.es1`; stand id, planting year, habitat/slope/aspect/elevation, before/after SDI & BA, per-species regen TPA), runs `CMDLN` (the external model reads the `.es1` and writes a `.es2`), then reads the model's `.es2` **activity block** and schedules each returned activity. A `.es2` is a first line `IKEEP` (1 = keep the file, else delete it after reading), then a block keyed by the stand id of free-format `IACTK IDT NPRMS PRMS…` records ending at an `End` line; `430`/`431` records route into the **already-validated PLANT/NATURAL** regen path — so the added trees come from a scheduled PLANT firing, not a raw tree reader. When the external model returns no `.es2` (or an empty block) the card is **inert** — it adds nothing. Only `method = 1` is wired (the in-tree data-base variants are a no-op in esaddt.f).
**Parameters:**
- `date`(1) — calendar year or cycle number (1 to 40) the bridge fires in (`IDT`); blank ⇒ cycle 1.
- `offset`(2) — planting-year offset `IYR1` added to the cycle-end year to form the `IPYR` written into the `.es1`; default 0.
- `method`(3) — `1` = run an external program (the only portable path; reads the next card as `CMDLN`). Other/blank ⇒ no in-tree effect.
- *(next card, method = 1 only)* — the verbatim external command line (`CMDLN`); FVSjl appends the `.es1` filename before running it.
**Example:**
```text
ESTAB         1992
NOAUTOES
NOINGROW
ADDTREES      1992         0         1
/path/to/regen_model
END
```
```yaml
- regeneration:
    - ESTAB: { date: 1992 }
    - NOAUTOES: {}
    - NOINGROW: {}
    - ADDTREES: { date: 1992, offset: 0, method: 1, command: "/path/to/regen_model" }
    - END: {}
```
*Schedules the external regen model to run in 1992; the model's `.es2` PLANT/NATURAL records are scheduled into the validated regen path. Validated by a staged-read A/B vs live FVSie: `ADDTREES` + a staged `.es2` PLANT is **byte-identical to a native `PLANT` keyword** on both the oracle and FVSjl, and a null bridge (no `.es2`) is **byte-identical to the packet with no `ADDTREES` card**.*

#### HABGROUP
**What it does:** Requests a printed listing of the **habitat-type groups** table (esin.f opt 14 → ESMSGS report). It is pure report control: the table goes to the main text report (`run_keyfile(...; output = :mainout)`), and the projection does not change.
**Parameters:** *(none)*
**Example:**
```text
ESTAB         2000.0
HABGROUP
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - HABGROUP: {}
    - END: {}
```
*Prints the table; no effect on the projection.*

#### OUTPUT
**What it does:** Controls the **establishment `.out` report** (esin.f opt 6): field 1 is the print flag and field 2 the output unit. It is pure report control: it acts on the main text report (`run_keyfile(...; output = :mainout)`) only.
**Parameters:**
- `print`(1) — output flag (`0` = no output, `1` = normal output); negatives forced to 0.
- `unit`(2) — Fortran output unit (`JOREGT`); the unit of the main report puts the tables there as they are made.
**Example:**
```text
ESTAB         2000.0
OUTPUT         1.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - OUTPUT: { print: 1 }
    - END: {}
```
*Asks for the regeneration tables; no effect on the projection.*

#### PASSALL
**What it does:** Sets `PASMAX`, the maximum number of excess regeneration trees passed per plot and species (esin.f:551-558). A plot's `EXCESS` trees become `INT(EXCESS/5+1)` records of `min(EXCESS, PASMAX)/records` trees each (estab.f:1318-1321). No random draw depends on it. The automatic ingrowth tally sets `PASMAX` to 15 itself (estab.f:249), so the card acts on the dated tallies.
**Parameters:**
- `confid`(1) — the maximum. Default 5.0; values below 1.0 and a blank field become 1.0.
**Example:**
```text
ESTAB         2000.0
PASSALL        5.0
END
```
```yaml
- regeneration:
    - ESTAB: { date: 2000 }
    - PASSALL: { confid: 5 }
    - END: {}
```

#### PLOTINFO
**What it does:** Says that per-plot site cards (ID, slope, aspect, habitat, physiography, site preparation) follow, and reads them (esin.f option 10 → esplt1/esplt2).
**Parameters:**
- `unit`(1) — input unit to read the plot cards from (`≥ 1`; default: the keyword file).
- *(following records)* — one per plot: `(ID, slope, aspect, habitat, physio, prep)`.
**Example:**
```text
ESTAB         2000.0
PLOTINFO
END
```

> **Order & scope.** All of the above are read only between `ESTAB` and its `END`; cards apply in the order written and same-target cards resolve to whichever came **last** (e.g. a later all-species `SPECMULT 0` overwrites an earlier single-species multiplier). An unknown word in the block raises FVS01; a rejected field raises FVS04. `HABGROUP` and `OUTPUT` only affect the text report.

### Age, budworm, survey and random numbers

| Keyword | Fields and effect |
|---|---|
| `RESETAGE` | (1) date, (2) new stand age, as the [main keyword](#resetage). |
| `BUDWORM` | (1) first and (2) last year of a budworm outbreak, up to 20 cards. The regeneration equations use the number of outbreak years in the five years before the disturbance and since it. |
| `EZCRUISE` | Regeneration is predicted at the time of the disturbance or of the inventory. |
| `ESRANSD` | (1) seed of the random numbers of the establishment model; 0 = from the clock, blank = the original seed. |

## Species groups

A **named species group** lets you refer to several species at once with a single negative code. You define the group with `SPGROUP`, and thereafter any keyword's species field written as `−N` means "every member of the *N*-th group defined" (groups are numbered in definition order). This is the mechanism behind e.g. thinning "all oaks and hickories" with one card.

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

## Site & treatments

These keywords change the **site conditions or growth environment** partway through a run, rather than the tree list directly. Schedule them at a date and they fire in the cycle that contains that date.

#### SETSITE
**What it does:** Schedules a **mid-run change to site parameters** (initre.f:13800, activity 120). You would schedule it to represent a site becoming more/less productive over time, or to correct a site index for a species after an event — anything that should change the growth potential without editing the tree records. When the scheduled cycle arrives, FVSjl updates the per-species **site index** (directly or as a percent change), and optionally the maximum basal area (`BAMAX`) and maximum SDI (`SDImax`), then re-seeds the site-dependent diameter-growth constants (the FVS `RCON`) so subsequent growth uses the new site. The habitat-type field (2) goes through the variant's HABTYP again when the change takes effect.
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
**What it does:** Schedules a **fertilizer application** (ffin.f/ffert.f), modeling a 200-lb-nitrogen dose. When it fires, FVSjl applies a multiplicative boost to each tree's squared-diameter change (DDS) and height growth for up to **10 years** after application, scaled by the application efficacy and prorated to the cycle years falling inside that window; the effect carries across cycles until it expires. Only nitrogen at the single representable amount (200 lb) is modeled — the phosphorus/potassium fields are read but ignored — and only the efficacy multiplier actually feeds the response (activity 260). (SN lies outside the model's calibrated Douglas-fir/grand-fir range; stock FVS warns but still applies the species-agnostic factor, and FVSjl matches that.)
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

*Both `SETSITE` and `FERTILIZ` are scheduled activities: a date that lands mid-cycle fires in the cycle **containing** it (OPCYCL bucketing), and the change persists from the cycle start — so place them at the year you want the effect to begin.*
## Volume & merchandising

FVSjl reports four stem volumes per tree, and these keywords control how each is
computed. **Total cubic** is the whole-stem cubic-foot wood volume. **Merch(antable)
cubic** and **sawtimber cubic** are the cubic-foot volumes of the *merchantable* portion
of the stem — the piece left after you cut a **stump** off the bottom and stop at a
**top diameter inside bark** (DIB), and only if the tree is at least a **minimum DBH**.
Those three numbers (stump height, top DIB, min DBH) are the *cubic merchandising
standards*. **Board feet** is a lumber-yield measure (Scribner or International ¼″ log
rule) computed on the sawtimber-sized part of the stem — always larger minimums than
cubic. A **volume equation number** picks which taper/volume model (an NVEL string such
as a Clark equation) turns DBH + height into that cubic profile. A **defect curve**
deducts a percentage of the *gross* volume as cull/rot, given as a fraction at each
5″ DBH class (interpolated between classes); cubic defect (`MCDEFECT`) trims the
pulpwood/topwood part while board defect (`BFDEFECT`) trims board feet *and* sawtimber
cubic. The **log-linear form model** (`MCFDLN`/`BFFDLN`) is an alternative defect source:
a two-parameter correction `VOLCOR = exp(B0 + B1·ln V)` whose implied shrinkage competes
(as a max) with the DBH curve and the per-tree input defect.

#### VOLUME
**What it does:** Overrides the **cubic** merchandising standards — for the merch-cubic
product and, separately, the sawtimber-cubic product — for one species, a species group,
or all species (`volkey.f`, activity 217). It resets, per species, the minimum DBH a tree
must reach to yield merch cubic, the top diameter inside bark the merchantable bole is
cut back to, and the stump height, plus the three sawtimber-cubic counterparts. These
standards feed the Clark taper integration (and the broken-top `CFTOPK` re-fit), so
lowering the top DIB or min DBH makes more of each stem merchantable and raises reported
`Mcuft`/`Scuft`. Field 7 (`method`) selects the cubic model — 6 = Clark (the default and
the only model SN/NE use), 5 = the Central-States Gevorkiantz/DVEE model (CS variant
only). Undated cards take effect immediately; a dated card is scheduled to its cycle.
**Parameters:**
- `year`(1) — schedule year (1 to 40 = cycle number, else calendar year); blank ⇒ cycle 1.
- `species`(2) — `0`/`ALL` = every species, a positive alpha/FIA/PLANTS code = one species, `−N` = [SPGROUP](#species-groups) *N*. Default `0`.
- `dbh_min`(3) — DBHMIN, minimum DBH (in) for a tree to yield **merch cubic**. SN default ≈ 4″ (softwoods) / 4–6″ (some hardwoods); higher on North-Carolina forests.
- `top_diam`(4) — TOPD, **merch-cubic** top diameter inside bark (in). Default 4.0″.
- `stump`(5) — STMP, **merch-cubic** stump height (ft). Default 0.5.
- `form_class`(6) — FRMCLS, Girard form class. Not read by the Clark taper path (inert in SN/NE/CS/LS).
- `method`(7) — METHC, cubic-volume method: 6 = Clark (default), 5 = CS Gevorkiantz/DVEE (Central-States only; ignored elsewhere).
- `scf_min_dbh`(8) — SCFMIND, minimum DBH (in) to be **sawtimber**. SN default ≈ 10″ (softwood) / 12″ (hardwood).
- `scf_top_dib`(9) — SCFTOPD, **sawtimber-cubic** top diameter inside bark (in). Default ≈ 7″ (softwood) / 9″ (hardwood).
- `scf_stump`(10) — SCFSTMP, **sawtimber-cubic** stump height (ft). Default 1.0.
**Example:**
```text
VOLUME      2010.0       0.0       5.0       4.0       0.5                          11.0       8.0       1.0
```
```yaml
- VOLUME:
    year: 2010
    species: 0            # 0 = all species
    dbh_min: 5.0          # merch-cubic min DBH (in)
    top_diam: 4.0         # merch-cubic top DIB (in)
    stump: 0.5            # merch-cubic stump height (ft)
    scf_min_dbh: 11.0     # sawtimber-cubic min DBH (in)
    scf_top_dib: 8.0      # sawtimber-cubic top DIB (in)
    scf_stump: 1.0        # sawtimber-cubic stump height (ft)
```
*From 2010 on, every species must reach 5″ DBH for merch cubic and 11″ DBH for sawtimber, with sawtimber cut back to an 8″ top — a larger-log utilization standard (`form_class`/`method` fields 6–7 left blank keep their defaults).*

#### BFVOLUME
**What it does:** Overrides the **board-foot** merchantability standards — the minimum
DBH, top diameter inside bark, and stump height used for the Scribner/International board
computation — for a species, group, or all species (`volkey.f`, activity 218). Board
minimums are normally set equal to the sawtimber-cubic minimums ("bf-equal") in the
eastern variants, so `BFVOLUME` is what you use to make the board rule *differ* from the
sawtimber-cubic rule. When the board standards (or the board equation via `VOLEQNUM`)
diverge from the sawtimber ones, FVS recomputes board feet from a separate board taper
call rather than riding the sawtimber call. The FVSjl SN Clark path carries only the
three standards; the `form_class`/`method` fields are read but unused by that taper.
**Parameters:**
- `year`(1) — schedule year; blank ⇒ cycle 1.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `bf_min_dbh`(3) — BFMIND, minimum DBH (in) for board feet. Default = the sawtimber-cubic min (≈ 10″ softwood / 12″ hardwood).
- `bf_top_dib`(4) — BFTOPD, board-foot top diameter inside bark (in). Default ≈ 7″.
- `bf_stump`(5) — BFSTMP, board-foot stump height (ft). Default 1.0.
- `form_class`(6) — FRMCLS, form class; read but not used by the Clark taper path.
- `method`(7) — METHB, board-volume method; read but not used by the Clark taper path.
**Example:**
```text
BFVOLUME    2010.0       0.0      12.0       8.0       1.0
```
```yaml
- BFVOLUME:
    year: 2010
    species: 0
    bf_min_dbh: 12.0      # board min DBH (in)
    bf_top_dib: 8.0       # board top DIB (in)
    bf_stump: 1.0         # board stump height (ft)
```
*Requires a 12″ DBH and cuts boards back to an 8″ top for every species from 2010 — a stricter board rule than the sawtimber-cubic standard, so board feet are recomputed from their own taper call.*

#### VOLEQNUM
**What it does:** Overrides the NVEL cubic volume-equation identifier for a species, so
that species' cubic profile is built from a different taper/volume model than the one
`VOLEQDEF`/the location default assigned (`initre.f:5061`). The equation id is the 10-character
NVEL string (a Clark equation such as `841CLKE318`, where the digits encode
species/region/model). The override is stored and applied **after** the defaults are set,
so it wins. Because board feet ride the sawtimber cubic call by default, changing the
cubic equation also changes board feet unless a separate board equation/standard splits
them (see `BFVOLUME`). This keyword has **no date field** — field 1 is the species.
**Parameters:**
- `species`(1) — the species to override: alpha/FIA/PLANTS code, or `−N` for SPGROUP *N* (applies the id to every member).
- `equation`(2) — the NVEL volume-equation id, a text token up to 10 characters (e.g. `841CLKE318`); a bare number is accepted too. Blank ⇒ the card is ignored.
**Example:**
```text
VOLEQNUM         131841CLKE318
```
```yaml
- VOLEQNUM: { species: 131, equation: "841CLKE318" }   # 131 = loblolly pine (FIA); NVEL Clark cubic eqn
```
*Forces loblolly pine to use NVEL Clark equation `841CLKE318` instead of its location default, changing that species' cubic (and, by default, board) volumes.*

#### MCDEFECT
**What it does:** Sets a per-species **cubic** defect curve (`CFDEFT`, `sdefet.f`,
activity 215): the fraction of *gross* cubic volume treated as cull/rot at DBH classes
5, 10, 15, 20 and 25″, interpolated linearly between classes and held flat above 25″
(out to 30/35/40″) and anchored at 0% at DBH 0. In the volume path (`vols.f`) the curve
value is turned into an integer percent `ICDF` and cuts the **pulpwood/topwood** cubic
(the merch-cubic-minus-sawtimber part, `MCFV − SCFV`); the sawtimber part is left for the
board step. `ICDF` is the **largest** of three sources: this DBH curve, the per-tree
input defect, and the `MCFDLN` log-linear form model — so `MCDEFECT` only raises the cull,
never lowers it. Blank fields are ALGSLP-filled (clamped/interpolated from the supplied
points), **not** taken as 0. An undated card applies now; a dated card is scheduled to
its cycle.
**Parameters:**
- `year`(1) — schedule year; blank/undated ⇒ apply immediately.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `defect_5`(3) — cull **fraction** (0.0–1.0) at DBH 5″.
- `defect_10`(4) — cull fraction at DBH 10″.
- `defect_15`(5) — cull fraction at DBH 15″.
- `defect_20`(6) — cull fraction at DBH 20″.
- `defect_25`(7) — cull fraction at DBH 25″ (extended flat to 30/35/40″). Default curve is all 0 (no defect).
**Example:**
```text
MCDEFECT    2010.0       0.0      0.02      0.05      0.10      0.15      0.20
```
```yaml
- MCDEFECT: { year: 2010, species: 0, defect_5: 0.02, defect_10: 0.05, defect_15: 0.10, defect_20: 0.15, defect_25: 0.20 }
```
*Deducts 2%–20% of gross topwood/pulpwood cubic across the 5″→25″ DBH classes (rising with tree size) for all species from 2010.*

#### BFDEFECT
**What it does:** Sets a per-species **board-foot** defect curve (`BFDEFT`, `sdefet.f`,
activity 216) with the same 5/10/15/20/25″ layout, interpolation, and flat extension as
`MCDEFECT`. The difference is what it reduces: the resulting percent `IBDF` cuts **both
board feet and sawtimber cubic** (`vols.f`), and because reported merch cubic includes
the surviving sawtimber, a board defect also lowers merch cubic. An input board-defect is
applied to sawtimber cubic even for trees too small to yield board feet, while the
curve/form contributions only update where board feet exist. `IBDF` is again the max of
the DBH curve, the per-tree input defect, and the `BFFDLN` form model. Board defect
fractions are typically higher than cubic ones because sawtimber grading is stricter.
**Parameters:**
- `year`(1) — schedule year; blank/undated ⇒ apply immediately.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `defect_5`(3) — cull **fraction** (0.0–1.0) at DBH 5″.
- `defect_10`(4) — cull fraction at DBH 10″.
- `defect_15`(5) — cull fraction at DBH 15″.
- `defect_20`(6) — cull fraction at DBH 20″.
- `defect_25`(7) — cull fraction at DBH 25″ (extended flat to 30/35/40″). Default curve is all 0.
**Example:**
```text
BFDEFECT    2010.0      -2.0      0.05      0.10      0.15      0.20      0.25
```
```yaml
- BFDEFECT: { year: 2010, species: -2, defect_5: 0.05, defect_10: 0.10, defect_15: 0.15, defect_20: 0.20, defect_25: 0.25 }
```
*Culls 5%–25% of board feet (and sawtimber cubic) with DBH for the species in group 2 from 2010 — a steeper defect than the cubic curve, reflecting stricter sawlog grading.*

#### MCFDLN
**What it does:** Sets the two **cubic** log-linear form-model coefficients B0/B1
(`CFLA0`/`CFLA1`, `sdefln.f`, option 39), activating an alternate cubic defect source.
For each tree the model computes a corrected volume `VOLCOR = exp(B0 + B1·ln(V))` from the
topwood cubic `V = MCFV − SCFV`, and the implied shrinkage `(V − VOLCOR)/V` (as a percent)
competes — as a maximum — with the `MCDEFECT` DBH curve and the per-tree input defect for
`ICDF`. The defaults B0 = 0, B1 = 1 give `VOLCOR = V`, i.e. no correction, so the model is
inert until you set it. This keyword has **no date field** — field 1 is the species — and
only the fields you supply are written (a blank B0 or B1 keeps its default).
**Parameters:**
- `species`(1) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*.
- `b0`(2) — B0, intercept of the log-linear form model. Default 0.
- `b1`(3) — B1, slope on `ln(V)`. Default 1.
**Example:**
```text
MCFDLN           0.0  -0.10536       1.0
```
```yaml
- keyword: "MCFDLN"
  params: ["0.0", "-0.10536", "1.0"]   # species=0, B0=-0.10536, B1=1.0
```
*With B1 = 1 and B0 = −0.10536, `VOLCOR = V·e^-0.10536 ≈ 0.90 V`, i.e. a ~10% topwood-cubic reduction for all species — applied only where it exceeds the tree's other defect sources.*

#### BFFDLN
**What it does:** Sets the two **board-foot** log-linear form-model coefficients B0/B1
(`BFLA0`/`BFLA1`, `sdefln.f`, option 40) — the board-side analogue of `MCFDLN`. It
computes `VOLCOR = exp(B0 + B1·ln(BFV))` from the tree's board feet, and the implied
percent reduction competes (as a max) with the `BFDEFECT` DBH curve and the per-tree input
defect for `IBDF`, which then trims board feet and sawtimber cubic. Defaults B0 = 0,
B1 = 1 make it a no-op. No date field — field 1 is the species; only supplied fields are
written.
**Parameters:**
- `species`(1) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*.
- `b0`(2) — B0, intercept of the board log-linear form model. Default 0.
- `b1`(3) — B1, slope on `ln(BFV)`. Default 1.
**Example:**
```text
BFFDLN          -1.0  -0.22314       1.0
```
```yaml
- keyword: "BFFDLN"
  params: ["-1.0", "-0.22314", "1.0"]   # SPGROUP 1, B0=-0.22314, B1=1.0
```
*Applies `VOLCOR = BFV·e^-0.22314 ≈ 0.80 BFV`, a ~20% board-foot (and sawtimber-cubic) reduction for every species in group 1, taken whenever it beats that species' other board-defect sources.*

### Defect by diameter, FIA volumes and old equations

| Keyword | Fields and effect |
|---|---|
| `DEFECT` | (1) 0 or blank both volumes, 1 cubic feet (east: pulpwood), 2 board feet (east: sawtimber); (2) species; (3) above 0 = ignore the defects in the tree data. Next record, eight fields of 10 columns: share of defect at 5, 10, 15, 20, 25, 30, 35 and 40 inches. |
| `FIAVBC` | Cubic volumes, biomass and carbon by the FIA's national equations. (1) merchantability limits: 0 those of FIA (default), 1 those of the National Forest System; (3) species for the following limits: (4) smallest DBH, (5) top diameter, (6) stump height, and for sawlogs (7), (8), (9). Other keywords that change cubic volume or defect are then ignored. Field 2 is not used. |
| `CFVOLEQU`, `BFVOLEQU` | BC and ON: (1) species, (2) size at which the equation changes and (3) its code; two more records of 14 coefficients of a cubic or board foot equation. Elsewhere FVS no longer uses them: it warns (FVS46, FVS45) and goes on. |

```text
DEFECT             1        PP
      0.00      0.00      0.02      0.05      0.08      0.10      0.12      0.15
```
```yaml
- keyword: "DEFECT"
  params: ["1", "PP"]
- raw: "      0.00      0.00      0.02      0.05      0.08      0.10      0.12      0.15"
```
*Cubic volume of ponderosa pine: no defect up to 10 inches, rising to 15 percent at 40 inches.*

## Output & database

#### ECHOSUM
**What it does:** `ECHOSUM` requests that FVS write the stand-summary table (the `.sum` file) to output. The `.sum` file is FVS's canonical fixed-column projection report: one row per cycle giving the start-of-period and after-treatment stand statistics — year, age, trees/acre, basal area, SDI, CCF, top height, QMD, total and merchantable cubic and board-foot volumes, periodic and mean annual increment, mortality, and the sampling weight. FVSjl computes this table in every run and returns it with `run_keyfile(...; output = :sum)`. With the main text report (`output = :mainout`) `ECHOSUM` also writes it to a file, as FVS does: `<keyword file>.sum`, or the file an `OPEN` card gave the unit. The modern CSV form of the same table carries the extra `Title` column that the fixed-column `.sum` drops.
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
**What it does:** writes the text file of the old CHEAPO economics program (`ecvols.f`, `ecopls.f`): in each cycle, for every 1-inch
DBH class from the largest down and every species in it, total cubic, merchantable cubic and board foot volume, trees and basal area
per acre, first of the stand (`1`) and, when trees are cut, of the trees cut (`2`). After the run come the PLANT, MECHPREP, BURNPREP,
PRUNE, CHEMICAL, NPV2 and NPV3 activities that were carried out, and a label with stand, management id and variant. The numbers are
in inches, cubic feet and acres in every variant, also in BC and ON, where the merchantable volume is 0, as in FVS. FVSjl writes the file only
with the main text report (`run_keyfile(...; output = :mainout)`).
**Parameters:**
- `unit`(1) — file unit, 13 if no card has named one. It also applies to the later stands of the run. The file is the one an `OPEN` card
  gave the unit, otherwise `fort.<unit>` in the working directory. Units that FVS itself uses: 16 is the main text report; 17 the regeneration
  report, so the text comes before the regeneration tables in the main report; 3 (tree lists) and 4 (`ECHOSUM`) share one file with these, `fort.3` or
  `fort.4` if the card writes first, else `<keyword file>.trl` or `.sum`. A unit that is read from (15, the keyword file, and 2 when it holds the tree
  data) is left alone, and the text goes to `fort.<unit>`; FVS writes into that file. The same holds for unit 8, where FVS stops.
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
**What it does:** writes the calibration statistics to a text file (`dgdriv.f`, `regent.f`): a heading with the stand and its site, a line
`CAL: LD` for each species whose large-tree diameter growth was calibrated (number of trees, scale factor, ratio of standard errors,
weight) and a line `CAL: SH` for small-tree height growth (number, scale factor). The card also decides how
many measured trees a calibration needs. The same statistics go to the table `FVS_CalibStats` with `CALBSTDB`. As with `CHEAPO`, the file is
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
**What it does:** `CUTLIST` requests the list of trees **removed** by thinning/harvest — the FVS_CutList table (dbscuts.f). Whenever a cut fires in a cycle, each removed record is captured and written as a row with the same fields as the tree list — tree id/index, species, removed TPA, DBH and its growth, height and height growth, crown ratio/width, BA percentile, point BAL, the four volumes, truncated height, the two merch heights, and tree age — keyed by cut year and period length. As a top-level keyword it enables the DBS FVS_CutList table (`dbs_cutlist = true`) and, when the main text report is requested, writes the text list (next entry).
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
**What it does:** these cards write one line per tree record to a text file next to the keyword file. `TREELIST` lists the trees at the end of a cycle and those of the inventory with its dead trees, `CUTLIST` the trees removed, `ATRTLIST` the trees left after a treatment; all three go to `<key>.trl`. `FVSSTAND` writes the longer records that the FVSStand program reads, for the end of a cycle and for the removed trees, to `<key>.fst`. The lists of BC and ON are metric. FVSjl writes the files when the main text report is requested (`run_keyfile(...; output = :mainout)`); the files of an earlier run are deleted first, as FVS does.
**Parameters of `TREELIST`:**
- `date`(1) — cycle or year; 0 = every cycle (default 1)
- `unit`(2) — unit number; default 3, `<key>.trl`. An `OPEN` card gives a unit another file, 16 is the main report, and a negative number asks for unformatted records.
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
**What it does:** `COMPUTDB` (inside a `DATABASE` block) enables the **FVS_Compute** table (dbscmpu.f): the per-cycle values of the event-monitor `COMPUTE` variables. Its schema is *dynamic* — one REAL column per named COMPUTE variable, in declaration order, created on first write — so the columns depend on the run's `COMPUTE` blocks. Each row is one growing cycle (`Year`), with a variable written NULL in cycles before it becomes active. This lets the user's derived quantities (e.g. a computed density index or ratio) be queried alongside the standard summary.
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
**What it does:** `STRCLASS` activates the stand **structural-stage classification** (SSTAGE, ksstag.f) and can override its classification thresholds. The classifier assigns the stand to a structural stage (e.g. stand-initiation, stem-exclusion, understory-reinitiation, old-forest single/multi-story) from canopy cover, the size (DBH) of the uppermost stratum, and gap/sawtimber percentages. Turning it on makes six event-monitor variables available for conditional logic — `BSCLASS`/`ASCLASS` (structural class before/after thin), `BSTRDBH`/`ASTRDBH` (uppermost-stratum DBH), and `BCANCOV`/`ACANCOV` (canopy cover). FVSjl always computes the class when `STRCLASS` is present and writes the database table FVS_StrClass; a normal run does not print the text table.
**Parameters:**
- `print`(1) — print code; 0 = compute but don't print, else compute and print (FVSjl always computes and never prints).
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

Each of these cards asks for one or more output tables. Field 1 is blank or 1 = the table and the text report, 2 = the table
only (where FVS has a text report of it). In the metric variants (BC, ON) most table names end in `_Metric`. "Needs …" names
the keyword that makes the model produce the numbers; without it the table stays empty.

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
| `PPBMMAIN`, `PPBMTREE`, `PPBMBKP`, `PPBMVOL` | `FVS_BM_Main`, `_Tree`, `_BKP`, `_Vol`: Westwide Pine Beetle. |
| `VBCSUMDB`, `VBCTRLDB`, `VBCCUTDB`, `VBCATRDB` | `FVS_FIAVBC_Summary`, `_TreeList`, `_CutList`, `_ATRTList`. Need `FIAVBC`. |

Input, and SQL of your own:

| Keyword | Fields and effect |
|---|---|
| `DSNOUT` / `DSNIN` | Next record: name of the output / input database. The output name cannot be changed once a table has been opened. |
| `STANDSQL`, `TREESQL` | Next records, up to `ENDSQL`: the query that gives the stand, the trees. Column names are those of `FVS_StandInit` and `FVS_TreeInit`. |
| `SQLOUT`, `SQLIN` | Next records, up to `ENDSQL`: a command for the output / input database. (1) blank = run now, otherwise the date at which it runs. A query of the input database sets Event Monitor variables with the names of its columns. |
| `STANDIN` | Next records, up to `ENDSQL`: names of columns to read from `FVS_StandInit` for this stand and inventory year. In stock FVS the query it builds never succeeds, so the keyword changes nothing; FVSjl does the same. |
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
*Writes the newer summary table and the carbon tables, and runs a command of your own in 2020.*

## Event monitor

The **event monitor** (evmon.f) is FVS's per-cycle expression evaluator. Each cycle it can read *stand variables* — quantities describing the current stand — and evaluate arithmetic/logical expressions over them, so management can be made *conditional* on the stand's state rather than fixed to calendar years. Example stand variables include `BBA` (before-thin basal area per acre), `BSDI` (before-cut Reineke stand density index), `TPA` (trees per acre), `AGE` (stand age = inventory age + elapsed years), `CYCLE`, `YEAR`, the structural-stage variables from `STRCLASS` (`BSCLASS`/`BSTRDBH`/`BCANCOV` and their `A…` after-thin counterparts), and the constants `YES`/`NO`/`ALL`. Expressions support `+ - * /`, `**` exponentiation, the comparators `GT GE LT LE EQ NE`, and functions `FRAC INT MOD EXP SQRT ALOG ABS RANN`. Two constructs drive it: `IF…THEN…{activities}…ENDIF` schedules activities only in cycles where a condition is true, and `COMPUTE…END` defines named user variables (evaluated def-before-use) that later conditions can read.

#### IF
**What it does:** `IF` begins an event-monitor conditional. The lines after `IF`, up to a line reading `THEN`, form the condition expression (over the stand variables above); the keywords after `THEN`, up to `ENDIF`, are the activities to schedule if the condition is true. Each cycle the monitor re-evaluates the condition and, when it holds, fires the enclosed activities (e.g. a thinning) with their year filled in at that time. This is how a prescription like "thin to a target basal area whenever the stand exceeds a density threshold" is expressed. The enclosed activities carry no date of their own (field 1 blank) — the trigger cycle supplies the year — and unrecognized keywords inside the block (such as a nested `COMPUTE`) are currently skipped.
**Parameters:**
- condition (raw lines before `THEN`) — an event-monitor boolean expression, e.g. `BBA GT 150`.
- activities (keyword cards between `THEN` and `ENDIF`) — the cards that schedule an activity, those of the extension blocks too (`FMIN`, `RDIN`, `BRUST`, `DFB`, `DFTM`, `MPB`, `WSBW`, `BMIN`, `COVER`, `MISTOE`, …). Field 1 (date) is the delay: the activity is dated that many years after the start of the cycle in which the event happens, blank meaning the card's own default. Fields 2-7 are the activity's own parameters. A card that only sets an option acts when it is read, also inside an event.
- `ENDIF` — closes the block.
**Example:**
```text
IF
BBA GT 150
THEN
THINBBA                    100                   0       999
ENDIF
```
```yaml
- event_monitor:
    - IF: {}
    - raw: "BBA GT 150"
    - THEN: {}
    - THINBBA: { residual_basal_area: 100, dbh_min: 0, dbh_max: 999 }
    - ENDIF: {}
```
*Each cycle, if before-thin basal area exceeds 150 ft²/ac, thins from below to a residual 100 ft²/ac.*

#### COMPUTE
**What it does:** `COMPUTE` opens an event-monitor **user-variable** block (initre.f option 33 → EVUSRV), read as `NAME = expression` assignments until a closing `END`. Field 1 is the start year/date (`IDT`, default 1): the block fires at that date only (`IDT=0` = every cycle; a cycle number `0<IDT<1000` = that 1-based cycle; else the calendar-year cycle that contains it), *not* automatically every cycle — so `COMPUTE MYCYC = CYCLE` with the default date freezes `MYCYC` at 1. Assignments are evaluated in order so a later definition may reference an earlier one (def-before-use), and each defined name persists in the event-monitor variable table for use in subsequent `IF` conditions (and, with `COMPUTDB`, is written to FVS_Compute). This lets you build derived quantities — ratios, indices, flags — from the built-in stand variables.
**Parameters:**
- `date`(1) — start year/cycle `IDT` for the block. Default: 1 (cycle 1). Codes: `0` = all cycles; `1…40` = that cycle number; any other = a calendar year.
- block body — `NAME = expression` lines (evaluated in order, def-before-use), terminated by `END`.
**Example:**
```text
COMPUTE            0
DENSE = BBA / BSDI
HEAVY = DENSE GT 1.2
END
IF
HEAVY GT 0
THEN
THINBBA                    120                   0       999
ENDIF
```
```yaml
- event_monitor:
    - COMPUTE: { date: 0 }
    - raw: "DENSE = BBA / BSDI"
    - raw: "HEAVY = DENSE GT 1.2"
    - END: {}
    - IF: {}
    - raw: "HEAVY GT 0"
    - THEN: {}
    - THINBBA: { residual_basal_area: 120, dbh_min: 0, dbh_max: 999 }
    - ENDIF: {}
```
*Defines `DENSE` (a BA-to-SDI ratio) and the flag `HEAVY` every cycle, then thins to 120 ft²/ac basal area whenever `HEAVY` is set.*

### `THEN`, `ALSOTRY`, `ENDIF`

| Keyword | Fields and effect |
|---|---|
| `THEN` | Ends the condition of an `IF`. The keywords after it are scheduled when the condition becomes true; their date fields then count years from that moment. (1) share of the stand's weight this alternative gets in a landscape run. |
| `ALSOTRY` | Starts another set of activities for the same condition. In a run of one stand only the first set is used; a [landscape run](#landscape-runs-ppe-master-keywords) goes on with one stand for each set. (1) as in `THEN`. |
| `ENDIF` | Ends the `IF`. |

## Fire & fuels (FFE)

The **Fire and Fuels Extension (FFE)** bolts a fire/fuels/carbon model onto the growth simulation. All of its keywords live **inside an `FMIN … END` block** — `FMIN` opens the extension (and activates it for the stand), the keywords in between configure it, and `END` closes the block (exactly like the `ESTAB … END` regeneration packet). Once active, the FFE tracks, every cycle:

- **Surface fuel loadings** — dead woody debris on the ground, split into **size classes** by piece diameter: **1-hour** (`< ¼″`, the fast-drying fine fuels), **10-hour** (`¼–1″`), **100-hour** (`1–3″`), and **1000-hour** (`> 3″`, further binned 3–6″, 6–12″, 12–20″, 20–35″, 35–50″, `> 50″`), plus the **litter** (freshly-fallen needles/leaves) and **duff** (the decomposed organic layer beneath the litter) pools. Each pool exists in two states: **hard** (sound wood) and **soft** (rotten/decayed wood), which burn and decay differently.
- **Snags** — standing dead trees. The model ages each snag cohort, letting it lose height (**breakage**), decay from hard to soft, and eventually **fall** over into the down-wood pools, where it feeds the surface fuels.
- **Fuel dynamics** — fuels are added (tree mortality, crown-lift, litterfall), decayed (a fraction of each decayed pool passing to duff, the rest respired to the air), moved between pools, and treated (piling, crushing) year over year.
- **Fire behavior & effects** — a **scheduled fire** (`SIMFIRE`) or the hypothetical **potential fire** (`POTFIRE`) is run through a **fuel model** (a standard Rothermel fire-spread model that maps the fuel bed to spread rate and intensity) at a given **fuel moisture**, wind, and temperature, yielding a **flame length**, a **scorch height** (how high the crown is heated), fuel **consumption**, and tree **mortality** (larger/thicker-barked trees survive; small and thin-barked trees are killed and become snags).
- **Carbon** — the FFE rolls the live biomass, standing/down dead wood, forest floor, and (optionally) removed/released carbon into a per-cycle **Stand Carbon Report**.

**Variant note (SN).** `DROUGHT` is recognized but has no effect in the Southern (SN) variant: drought-year fuel effects apply only to UT, CR and LS. The report keywords (`BURNREPT`, `FUELOUT`, `SNAGSUM`, `MORTREPT`, `FUELREPT`, `DWDVLOUT`, `SOILHEAT`, …) do not change the projection in any variant; their tables are in the main text report (`output = :mainout`) and, where FVS has one, in the database. A keyword FFE does not know gives FVS's warning.

### Fire event & behavior

#### FMIN
**What it does:** Opens the Fire and Fuels Extension keyword block and activates the FFE for the stand. Everything up to the matching `END` is read as FFE configuration (the fire event, fuel loadings, snag parameters, and report requests). With no interior keywords the FFE still runs its fuel/snag dynamics from the default loadings; it just has no scheduled fire. This is the FFE analogue of the `ESTAB` and `ECON` block openers.
**Parameters:** *(none — a bare block opener; `END` closes the block)*
**Example:**
```text
FMIN
SIMFIRE         2000     10.00         1      50.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SIMFIRE: { date: 2000, wind: 10, moisture_code: 1, temp: 50 }
    - END: {}
```
*Opens the FFE, schedules one fire in 2000, then closes the block.*

#### SIMFIRE
**What it does:** Schedules a simulated fire and specifies the weather it burns under. In the fire's cycle the FFE runs the fuel bed through the fuel model at the given wind/moisture/temperature to compute flame length, scorch height, fuel consumption, and fire-caused tree mortality (killed trees become snags). Each `SIMFIRE` card is its own event, so repeating the keyword schedules several fires. A bare `SIMFIRE` (no fields) fires in cycle 1 (the inventory year), not "never".
**Parameters:**
- `date`(1) — calendar year, or a cycle number if `≤ MAXCYC`; blank ⇒ cycle 1.
- `wind`(2) — 20-ft wind speed, mi/hr. Default `20`.
- `moisture_code`(3) — fuel-dryness scenario, `1`=very dry … `4`=very moist. Default `1`. A code outside 1–4 (e.g. `9`) is a no-op that leaves moisture at the last (moderate, model-3) value.
- `temp`(4) — air temperature, °F (drives scorch). Default `70`.
- `mort_code`(5) — `0` = no fire mortality, `1` = compute mortality. Default `1`.
- `pct_burn`(6) — percent of the stand area that burns, %. Default `100`.
- `season`(7) — burn season, `1`=spring/dormant … `4`. Default `1`.
**Example:**
```text
FMIN
SIMFIRE         2015     15.00         2      75.0         1      60.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SIMFIRE: { date: 2015, wind: 15, moisture_code: 2, temp: 75, mort_code: 1, pct_burn: 60 }
    - END: {}
```
*Burns 60 % of the stand in 2015 under a 15 mph wind, moderately-dry fuels, 75 °F, with mortality computed.*

#### FLAMEADJ
**What it does:** Adjusts the fire's computed flame length and the fraction of crown material consumed, letting the user tune fire intensity without changing the fuel bed. The flame multiplier scales the modeled flame length (and hence scorch and mortality); the crown-burn fraction sets what proportion of the tree crowns is consumed by the fire.
**Parameters:**
- `date`(1) — date/cycle the adjustment applies to.
- `flame_mult`(2) — multiplier on the computed flame length (`FLMULT`). Default `1.0` (no change).
- `crown_burn`(4) — percent of crown burned; stored as a fraction (`×0.01`). A value `≤ −1` means 0. Default: model-computed.
**Example:**
```text
FMIN
FLAMEADJ        2015      1.50                25.0
SIMFIRE         2015     15.00         2      75.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FLAMEADJ: { date: 2015, flame_mult: 1.5, crown_burn: 25 }
    - SIMFIRE: { date: 2015, wind: 15, moisture_code: 2, temp: 75 }
    - END: {}
```
*Amplifies the 2015 fire's flame length by 1.5× and burns 25 % of the crowns.*

#### FIRECALC
**What it does:** Selects the fire-behavior calculation logic. The default (`0`, "old FM logic") maps the fuel bed to weighted standard fuel models. `1` is the new FM logic and `2` uses the modelled loads (custom model 89), with their surface-area-to-volume / bulk-density / heat-content overrides.
**Parameters:**
- `date`(1) — date/cycle.
- `method`(2) — `0` = old FM logic (default), `1` = new FM logic, `2` = modelled loads.
- *(fields 4–9)* — `USAV`/`UBD`/heat-content overrides for methods 1/2.
**Example:**
```text
FMIN
FIRECALC                     0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FIRECALC: { method: 0 }
    - END: {}
```
*Explicitly selects the (default) old-FM-logic fire-behavior path — a no-op in SN.*

#### MOISTURE
**What it does:** Overrides the seven fuel-moisture values used by a scheduled fire on a given date, replacing the moisture-code table lookup with explicit percentages. Moisture is the water content (as % of dry weight) of each fuel class; drier fuels spread fire faster and burn more completely. The seven values cover the dead 1-/10-/100-hr and `3″+` woody classes, the duff, and the live woody and live herbaceous fuels.
**Parameters:**
- `date`(1) — date/cycle the override applies to; blank ⇒ cycle 1.
- `1hr`(2), `10hr`(3), `100hr`(4), `3in_plus`(5), `duff`(6), `live_woody`(7), `live_herb`(8) — fuel moisture, %. Blank ⇒ 0, **except** a blank `live_herb`(8) defaults to the `live_woody`(7) value.
**Example:**
```text
FMIN
MOISTURE        2015       4.0       5.0       8.0      12.0      40.0      90.0
SIMFIRE         2015     15.00
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - MOISTURE: { date: 2015, "1hr": 4, "10hr": 5, "100hr": 8, "3in_plus": 12, duff: 40, live_woody: 90 }
    - SIMFIRE: { date: 2015, wind: 15 }
    - END: {}
```
*Sets explicit dry-fuel moistures for the 2015 fire (live herb defaults to the 90 % live-woody value).*

#### DROUGHT  *(no-op in SN)*
**What it does:** Marks a span of drought years that (in the UT/CR/LS variants) dry the fuel model and raise fire intensity. **Recognized but a no-op in SN** — the Southern FFE ("OZ-FFE") does not apply the drought adjustment (`fmvinit.f`: "not used in OZ-FFE"). Included so an SN key using it parses cleanly.
**Parameters:**
- `year_begin`(1), `year_end`(2) — first/last drought year (`IDRYB`/`IDRYE`). *Inert in SN.*
**Example:**
```text
FMIN
DROUGHT         2005      2007
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - DROUGHT: { year_begin: 2005, year_end: 2007 }
    - END: {}
```
*Declares a 2005–2007 drought — recognized but has no effect in the SN variant.*

#### CANCALC
**What it does:** Sets how the FFE computes canopy base height and canopy bulk density for the potential-fire and crown-fire calculations (fmin.f option 40).
**Parameters:**
- `method`(1) — base-height / bulk-density method. `min_height`(2) — minimum tree height included (ft; metres in BC/ON). `species`(3) — species option. `cutoff`(4) — bulk-density cutoff for the base height. `foliar_moisture`(5) — foliar moisture content (%).
**Example:**
```text
FMIN
CANCALC            1
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - CANCALC: { method: 1 }
    - END: {}
```

#### USECFIM
**What it does:** BC and ON only (elsewhere the keyword is unknown: FVS01). Uses the crown fire initiation model CFIM for actual and potential fires, in place of the FFE's fireline intensity, flame length and crown fire type. Fuel consumption under 1 inch, of litter and of duff then follows the Canadian buildup index.
**Parameters** (blank ⇒ the default):
- `bulk_density`(1) — duff bulk density, kg/m³ (80). `drought_code`(2) — drought code (300).
- `fuel_density`(3) — kg/m³ (398). `sav_surface`(4) and `sav_canopy`(5) — surface-area-to-volume ratios, 1/m (3092, 5401).
- `particle_diameter`(6) and `particle_length`(7) — canopy fuel particle, m (0.00074, 0.10).

**Notes:** FVS stops at this card unless NOECHO is on, and seeds the model's random integral from the clock; FVSjl does neither (see [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), CFIM). In ON the setting stays on for the stands that follow, as in FVS.
**Example:**
```text
FMIN
USECFIM         80.0     300.0
END
```

#### CFIMCALC
**What it does:** Sets the time steps of the CFIM model (USECFIM). Values under 1 become 1.
**Parameters:** `time_step`(1) — seconds (1). `iterations`(2) — number of steps (150). `start`(3) — first distance between fire and canopy particle, m (8).
**Notes:** without this card BC uses the defaults. ON has no iterations then, so the canopy ignites only when the flame reaches it.
**Example:**
```text
FMIN
USECFIM
CFIMCALC         1.0     150.0       8.0
END
```

### Fuel loadings & dynamics

#### FUELINIT
**What it does:** Sets the stand's initial **hard** (sound) surface-fuel loadings, in tons/acre, by piece-size class — overriding the FFE's modeled starting fuel bed. Use it to initialize a stand to a measured or known fuel load. Any field left blank (or `−1`) keeps the model default for that size class; the lumped `< 1″` field is split between the two finest classes unless they are given explicitly.
**Parameters:**
- `lt1in`(1) — `< 1″` fuels lumped (split into `<¼″` + `¼–1″`), tons/ac.
- `1to3in`(2), `3to6in`(3), `6to12in`(4), `12to20in`(5) — the coarser woody classes.
- `litter`(6), `duff`(7) — forest-floor litter and duff.
- `lt025in`(8), `025to1in`(9) — the `<¼″` (1-hr) and `¼–1″` (10-hr) fine classes explicitly.
- `20to35in`(10), `35to50in`(11), `gt50in`(12) — the largest woody classes.
- All: tons/ac; blank/`−1` ⇒ keep default.
**Example:**
```text
FMIN
FUELINIT                 2.0       1.5       1.0                 3.5       8.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELINIT: { "1to3in": 2.0, "3to6in": 1.5, "6to12in": 1.0, litter: 3.5, duff: 8.0 }
    - END: {}
```
*Initializes the hard woody, litter (3.5 t/ac) and duff (8 t/ac) fuel pools to measured values.*

#### FUELSOFT
**What it does:** Sets the stand's initial **soft** (rotten/decayed) surface-fuel loadings, in tons/acre, for the nine woody size classes directly (classes 1–9). Soft fuels are the decayed counterpart of the hard pools — they hold more moisture, decay faster, and consume differently in a fire. Blank/`−1` keeps the model default.
**Parameters:**
- `s1`(1), `s2`(2), `s3`(3), `s4`(4), `s5`(5), `s6`(6), `s7`(7), `s8`(8), `s9`(9) — soft-fuel loading for woody size classes 1 through 9 (finest → coarsest), tons/ac; blank/`−1` ⇒ keep default.
**Example:**
```text
FMIN
FUELSOFT       0.30      0.50      0.80      0.60
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELSOFT: { s1: 0.30, s2: 0.50, s3: 0.80, s4: 0.60 }
    - END: {}
```
*Seeds the four finest soft (rotten) woody-fuel classes with measured loadings.*

#### FUELMODL
**What it does:** Forces the fire to use one or more specified **standard fire-behavior fuel models** (instead of the FFE auto-selecting them from cover type and fuel load). A fuel model is a parameterized fuel bed (loadings, depth, surface-area ratios, moisture of extinction) that the Rothermel equations turn into spread rate and intensity. Up to four models can be blended with weights (normalized to sum 1) to represent a mixed fuel bed. The keyword always reads a **supplemental record** (the next line, two 10-column fields).
**Parameters:**
- `date`(1) — date/cycle; blank ⇒ cycle 1.
- `model1`(2), `weight1`(3), `model2`(4), `weight2`(5), `model3`(6), `weight3`(7) — up to **3** pairs of model number and weight, the supplemental record a fourth; leave that line blank otherwise. If it cannot be read (for example because the next keyword stands there), the card is dropped with error FVS04. The model number is a standard model 1–53; a blank/`≤0` weight defaults to `1`. Weights are normalized to sum 1. No valid model ⇒ auto-selection.
**Example:**
```text
FMIN
FUELMODL        2010         9      0.70        10      0.30

END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELMODL: { date: 2010, model1: 9, weight1: 0.70, model2: 10, weight2: 0.30 }
    - raw: ""
    - END: {}
```
*From 2010, forces a 70/30 blend of standard fuel models 9 and 10.*

#### DEFULMOD
**What it does:** Defines a new custom fuel model or alters an existing standard one, so the user can supply a site-specific fuel bed. It starts from a chosen standard model and overrides the fuel loadings, surface-area-to-volume ratios, bed depth, and moisture of extinction. Because a model has many parameters, this keyword reads a **supplemental record** (the next line, seven 10-column fields) for the remaining values. Any parameter left `−1`/blank keeps the base model's value.
**Parameters:**
- `date`(1) — date/cycle.
- `model`(2) — the fuel model number to define/alter.
- `dead_1hr_sav`(3), `dead_10hr_sav`(4), `dead_100hr_sav`(5), `live_sav`(6), `dead_1hr_load`(7) — surface-to-volume ratios and the 1-hr load.
- **supplemental line** (7×`F10`) — dead 10-/100-hr load, live-woody load, bed depth, moisture of extinction, live-herb SAV, live-herb load (`PRMS(7–13)`).
- All overrides: `−1`/blank ⇒ keep the standard model's value.
- Error FVS04, card dropped: unreadable record, no model number or one outside 1–256, a negative surface-to-volume ratio, no fuel at all, depth 0, moisture of extinction above 1.
**Example:**
```text
FMIN
DEFULMOD        2010        14      1800       109        30      1500      0.10
       0.10      0.05      0.10       1.0      0.20      1600      0.03
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - DEFULMOD: { date: 2010, model: 14, dead_1hr_sav: 1800, dead_10hr_sav: 109, dead_100hr_sav: 30, live_sav: 1500, dead_1hr_load: 0.10 }
    - raw: "       0.10      0.05      0.10       1.0      0.20      1600      0.03"
    - END: {}
```
*Redefines fuel model 14 with custom loadings, a 1.0-ft depth and 0.20 moisture of extinction.*

#### FUELDCAY
**What it does:** Sets the annual **decay rate** of specific fuel size classes for one fuel decay class (the species-group decay speed, 1 = slow-rotting … 4 = fast). Decay is the fraction of a pool that breaks down each year; the FFE moves some of it to duff (see `DUFFPROD`) and respires the rest. Setting the decay-class ID to `≥ 5` copies decay-class 4's rates onto **all** classes. Woody/litter rates are capped at 1.0.
**Parameters:**
- `decay_class`(1) — decay-class ID 1–4 (`≥5` ⇒ apply class-4 rates to all).
- `litter`(2) — decay rate for the litter pool (size 10).
- `duff`(3) — decay rate for the duff pool (size 11).
- `s1`(4), `s2`(5), `s3`(6) — decay rates for woody size classes 1–3.
- `s4to9`(7) — decay rate applied to woody size classes 4–9.
**Example:**
```text
FMIN
FUELDCAY           2      0.50      0.02      0.30      0.15      0.08      0.04
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELDCAY: { decay_class: 2, litter: 0.50, duff: 0.02, s1: 0.30, s2: 0.15, s3: 0.08, s4to9: 0.04 }
    - END: {}
```
*Sets per-size-class annual decay rates for decay class 2.*

#### FUELMULT
**What it does:** Scales the total fuel decay rate of every size class by a per-decay-class multiplier — a quick way to speed up or slow down overall fuel breakdown without re-specifying each rate. One multiplier per decay class (1–4); a blank field leaves that class unchanged. The resulting rates are capped at 1.0.
**Parameters:**
- `class1`(1), `class2`(2), `class3`(3), `class4`(4) — decay-rate multiplier for decay classes 1–4; blank ⇒ leave as-is.
**Example:**
```text
FMIN
FUELMULT        1.20      1.20      1.50      1.50
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELMULT: { class1: 1.20, class2: 1.20, class3: 1.50, class4: 1.50 }
    - END: {}
```
*Speeds up decay by 20 % for the slow classes and 50 % for the fast classes.*

#### FUELPOOL
**What it does:** Assigns a species to a fuel **decay class**, controlling how fast that species' dead wood rots once it becomes surface fuel or a fallen snag. The four decay classes range from slow-decaying (durable species) to fast-decaying. This routes each species' contributed debris to the right decay-rate set (`FUELDCAY`/`FUELMULT`).
**Parameters:**
- `species`(1) — species (alpha/FIA code, `0`/blank = all, `−N` = SPGROUP *N*).
- `decay_class`(2) — decay class `1`–`4`.
**Example:**
```text
FMIN
FUELPOOL          LP         3
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELPOOL: { species: "LP", decay_class: 3 }
    - END: {}
```
*Puts loblolly-pine dead wood into decay class 3.*

#### FUELMOVE
**What it does:** Transfers fuel from one size pool to another on a given date — used to model mechanical treatments (chipping, crushing, redistribution) that reshuffle the fuel bed among size classes. The transfer can be an absolute amount, a proportion of the source pool, with a floor to leave behind and a ceiling target for the destination.
**Parameters:**
- `date`(1) — date/cycle.
- `from`(2) — source size pool, 0–11. Default `6`.
- `to`(3) — destination size pool, 0–11. Default `11`.
- `amount`(4) — absolute tons/ac to move. Default `0`.
- `proportion`(5) — fraction of the source pool to move. Default `0`.
- `leave`(6) — amount to leave in the source (`Z`). Default `9999`.
- `target_final`(7) — cap on the destination final amount (`Q`). Default `0`.
**Example:**
```text
FMIN
FUELMOVE        2012         3        11                0.50
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELMOVE: { date: 2012, from: 3, to: 11, proportion: 0.50 }
    - END: {}
```
*In 2012 moves half of size-pool 3 into the duff pool (11).*

#### FUELTRET
**What it does:** Adjusts the surface-fuel **bed depth** after a fuel treatment (piling, lop-and-scatter, crushing), which changes fire spread and intensity. The depth multiplier can be given directly or looked up from the built-in `DPMULT` table keyed by treatment type and harvest type. A shallower bed (multiplier `< 1`) slows fire; a fluffed bed (`> 1`) speeds it.
**Parameters:**
- `date`(1) — date/cycle.
- `treatment`(2) — treatment type `0`–`2`. Default `0`.
- `harvest`(3) — harvest type `1`–`3`. Default `1`.
- `depth_mult`(4) — depth multiplier; `−1` (or blank) ⇒ use the `DPMULT` table: treatment 0 → 1.0/1.3/1.6 by harvest type; treatment 1 → 0.83; treatment 2 → 0.75.
**Example:**
```text
FMIN
FUELTRET        2012         2         1
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FUELTRET: { date: 2012, treatment: 2, harvest: 1 }
    - END: {}
```
*In 2012 applies treatment type 2 (a 0.75× depth reduction from the table).*

#### DUFFPROD
**What it does:** Sets the proportion of each decayed fuel pool that becomes **duff** (versus being respired to the air) as it breaks down — the split between building up the forest-floor organic layer and carbon loss. Specified per size class of one decay class (ID `≥ 5` copies class-4 values to all). Values are clamped to [0, 1]; the default is 0.02 (2 % to duff).
**Parameters:**
- `decay_class`(1) — decay-class ID 1–4 (`≥5` ⇒ apply class-4 values to all).
- `litter`(2) — proportion for the litter pool (size 10).
- `s1`(3), `s2`(4), `s3`(5) — proportions for woody size classes 1–3.
- `s4to9`(6) — proportion for woody size classes 4–9.
- `all`(7) — set all sizes 1–10 at once.
- All: fraction in [0, 1]; default `0.02`.
**Example:**
```text
FMIN
DUFFPROD           1                                                        0.10
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - DUFFPROD: { decay_class: 1, all: 0.10 }
    - END: {}
```
*Routes 10 % of all decayed woody material in decay class 1 into the duff pool.*

#### PILEBURN
**What it does:** Simulates a **jackpot or pile burn** — igniting concentrations of activity fuels (slash piles) rather than a broadcast surface fire. It consumes a share of the affected fuel and can kill a fraction of the trees near the piles. The parameters control how much of the stand is affected, how much fuel is treated/consumed, and the resulting tree mortality.
**Parameters:**
- `date`(1) — date/cycle.
- `type`(2) — pile/burn type. Default `1`.
- `affect`(3) — percent of stand area affected, %. Default `70`.
- `treat`(4) — percent of fuel treated/piled, %. Default `10`.
- `consumption`(5) — percent of piled fuel consumed (`FULCON`), %. Default `80`.
- `mortality`(6) — percent tree mortality near piles (`TRMORT`), %. Default `0`.
**Example:**
```text
FMIN
PILEBURN        2013         1      70.0      15.0      90.0       5.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - PILEBURN: { date: 2013, type: 1, affect: 70, treat: 15, consumption: 90, mortality: 5 }
    - END: {}
```
*In 2013 burns piles over 70 % of the stand, consuming 90 % of the piled fuel with 5 % tree mortality.*

### Snags & salvage

#### SNAGINIT
**What it does:** Adds user-specified **snags** (standing dead trees) to the stand at the start of the run, letting you initialize known standing dead wood that the tree list does not carry. Each card describes one snag cohort by species, size, height at death and current top height (a snag whose current height is below its death height has already broken), age since death, and density. These snags then age, decay, break, and fall through the normal FFE snag dynamics.
**Parameters:**
- `species`(1) — species (SPDECD code); `0`/`−999` ⇒ ignored.
- `dbh`(2) — DBH at death, inches.
- `ht_at_death`(3) — total height at death (`HTDEAD`; sets taper & dead volume), ft.
- `cur_ht`(4) — current top height (`HTIH`; the present, possibly-broken top), ft.
- `age`(5) — years since death.
- `density`(6) — snag density, stems/ac.
**Example:**
```text
FMIN
SNAGINIT          LP      14.0      60.0      50.0       8.0      12.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGINIT: { species: "LP", dbh: 14.0, ht_at_death: 60.0, cur_ht: 50.0, age: 8.0, density: 12.0 }
    - END: {}
```
*Adds 12 stems/ac of 14″ loblolly-pine snags, dead 8 years and already broken from 60 ft to a 50-ft top.*

#### SNAGFALL
**What it does:** Sets per-species snag **fall-rate** parameters — how quickly standing dead trees topple to the ground and become down wood. `FALLX` scales the rate of falling; `ALLDWN` is the snag age by which the last 5 % have fallen (i.e. essentially all are down). Faster fall shortens the standing-dead phase and feeds the surface fuels sooner.
**Parameters:**
- `species`(1) — species (SPDECD; `0`/blank = all, `−N` = SPGROUP *N*).
- `fallx`(2) — rate-of-fall correction (`FALLX`), clamped `≥ 0.001`.
- `alldwn`(3) — snag age (yr) by which the last 5 % fall (`ALLDWN`), clamped `≥ 0`.
**Example:**
```text
FMIN
SNAGFALL          LP      1.50      25.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGFALL: { species: "LP", fallx: 1.50, alldwn: 25.0 }
    - END: {}
```
*Makes loblolly-pine snags fall 1.5× faster, with all down by age 25.*

#### SNAGDCAY
**What it does:** Sets a per-species snag **decay-rate multiplier** (`DECAYX`), controlling how fast a hard snag decays into a soft (rotten) snag. Soft snags fall and break differently and count differently for fuel/carbon. Larger `DECAYX` decays snags faster. Defaults are roughly 0.07/0.21/0.35 across the decay classes. *(In SN snags do not lose height — `HTX = 0` — so the height-loss coupling is inert; `DECAYX` still drives the hard→soft transition, which is fully honored.)*
**Parameters:**
- `species`(1) — species (SPDECD; `0`/blank = all, `−N` = SPGROUP *N*).
- `decayx`(2) — snag decay-rate multiplier (`DECAYX`), clamped `≥ 0`.
**Example:**
```text
FMIN
SNAGDCAY          LP      0.25
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGDCAY: { species: "LP", decayx: 0.25 }
    - END: {}
```
*Speeds loblolly-pine snag hard→soft decay to a 0.25 rate multiplier.*

#### SNAGBRK
**What it does:** Sets per-species snag **breakage** (height-loss) rates — how a standing dead tree loses its top over time, expressed as the years to lose 50 % of its height and the years to reach 30 % of its original height, separately for hard and soft snags. These are converted to the FFE's `HTX` height-loss coefficients. **By default (empty) `HTX = 0` in SN and NE — snags keep their full height** (no breakage); this keyword turns breakage on.
**Parameters:**
- `species`(1) — species (SPDECD).
- `yrs50_hard`(2), `yrs50_soft`(3) — years to lose 50 % of height, for hard / soft snags (`YRS50`).
- `yrs30_hard`(4), `yrs30_soft`(5) — years to reach 30 % of original height, for hard / soft snags (`YRS30`).
**Example:**
```text
FMIN
SNAGBRK           LP      20.0      10.0      40.0      25.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGBRK: { species: "LP", yrs50_hard: 20, yrs50_soft: 10, yrs30_hard: 40, yrs30_soft: 25 }
    - END: {}
```
*Turns on loblolly-pine snag breakage: hard snags lose 50 % of height by 20 yr, soft ones by 10 yr.*

#### SNAGPSFT
**What it does:** Sets the per-species proportion of newly-created snags that start out **soft** (already partly decayed) at the moment of death, rather than hard. Fire-killed or disease-killed trees can enter the snag pool already rotten; this fraction seeds them directly into the soft state, changing subsequent fall/decay/fuel behavior.
**Parameters:**
- `species`(1) — species (SPDECD; `0`/blank = all, `−N` = SPGROUP *N*).
- `prop_soft`(2) — proportion soft at creation (`PSOFT`), clamped [0, 1].
**Example:**
```text
FMIN
SNAGPSFT          LP      0.20
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGPSFT: { species: "LP", prop_soft: 0.20 }
    - END: {}
```
*Makes 20 % of new loblolly-pine snags start in the soft (decayed) state.*

#### SNAGPBN
**What it does:** Sets the **post-burn** snag-fall parameters — how fire-killed trees fall in the years after a fire, which differs from ordinary snag fall (fire-weakened boles fall faster, and small/scorched stems fall soonest). It controls the soft fraction, the small-stem fraction, the time window over which post-burn fall is accelerated, and size/scorch thresholds.
**Parameters:**
- `pb_soft`(1) — post-burn soft fraction (`PBSOFT`), clamped [0, 1].
- `pb_small`(2) — post-burn small-stem fraction (`PBSMAL`), clamped [0, 1].
- `pb_time`(3) — accelerated-fall window (`PBTIME`), years, min `1`.
- `pb_size`(4) — size threshold (`PBSIZE`), min `0`.
- `pb_scorch`(5) — scorch threshold (`PBSCOR`), min `0`.
**Example:**
```text
FMIN
SNAGPBN        0.50      0.80       5.0       6.0      50.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SNAGPBN: { pb_soft: 0.50, pb_small: 0.80, pb_time: 5, pb_size: 6, pb_scorch: 50 }
    - END: {}
```
*Accelerates post-fire snag fall over a 5-year window, dropping 80 % of small (< 6″) stems.*

#### SALVAGE (FFE)
**What it does:** Schedules a **salvage** operation that removes standing snags (dead-tree harvest) on a given date, within a DBH window and up to a maximum snag age, optionally restricted to hard or soft snags. A fraction is removed from the stand; a further proportion of the removed material can be **left on site as down wood** (adding to surface fuels) rather than hauled off. *(This is the functioning salvage keyword — the base-model `SALVAGE` under [Thinning](#thinning--harvest) is inert.)*
**Parameters:**
- `date`(1) — date/cycle; blank ⇒ cycle 1.
- `dbh_min`(2) — minimum snag DBH, in. Default `0`.
- `dbh_max`(3) — maximum snag DBH, in. Default `999`.
- `max_age`(4) — maximum snag age to salvage, yr. Default `5`.
- `ok_soft`(5) — `0` = all, `1` = hard only, `2` = soft only. Default `1`.
- `prop_removed`(6) — fraction of eligible snags removed (`PROP`). Default `0.9`.
- `prop_left`(7) — proportion of removed material left as down wood (`PROPLV`). Default `0`.
**Example:**
```text
FMIN
SALVAGE         2017      10.0     999.0       3.0         1      0.80      0.10
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SALVAGE: { date: 2017, dbh_min: 10, dbh_max: 999, max_age: 3, ok_soft: 1, prop_removed: 0.80, prop_left: 0.10 }
    - END: {}
```
*In 2017 salvages 80 % of hard snags ≥ 10″ and ≤ 3 yr old, leaving 10 % of the removed wood on site.*

#### SALVSP
**What it does:** Defines a species cut/leave list that scopes which species a co-scheduled FFE `SALVAGE` acts on — a cut-list (salvage only these species) or a leave-list (salvage all *except* these). This mirrors the `LEAVESP`/`SPECPREF` species filtering for live-tree thinning, but for the snag salvage.
**Parameters:**
- `date`(1) — date/cycle; blank ⇒ cycle 1.
- `species`(2) — species (SPDECD; `0`/`ALL`, index, or `−N` group).
- `flag`(3) — `< 1` ⇒ cut-list (salvage these), `≥ 1` ⇒ leave-list (spare these).
**Example:**
```text
FMIN
SALVSP          2017        LP         0
SALVAGE         2017
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SALVSP: { date: 2017, species: "LP", flag: 0 }
    - SALVAGE: { date: 2017 }
    - END: {}
```
*Restricts the 2017 salvage to loblolly-pine snags only (a cut-list).*

#### FMORTMLT
**What it does:** Multiplies the **fire-caused mortality** probability for a species within a DBH window — a knob to calibrate how many trees a fire kills (independently of ordinary background mortality). It is applied as `PMORT = PMORT · FMORTMLT` when the fire computes per-tree kill. **Note its field order differs from the growth `*MULT` keywords: the multiplier comes before the species.**
**Parameters:**
- `date`(1) — date/cycle.
- `multiplier`(2) — fire-mortality multiplier (applied to `PMORT`).
- `species`(3) — species (SPDECD; `0` = all, `−N` = group).
- `dbh_min`(4), `dbh_max`(5) — DBH window `[d1, d2)` the multiplier applies within. Defaults `0` / `99999`.
**Example:**
```text
FMIN
FMORTMLT        2015      1.50         0       0.0      12.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - FMORTMLT: { date: 2015, multiplier: 1.50, species: 0, dbh_min: 0, dbh_max: 12 }
    - END: {}
```
*From 2015, raises fire-caused mortality 1.5× for all species with DBH under 12″.*

### Reports & potential fire

#### CARBREPT
**What it does:** Requests the per-cycle **Stand Carbon Report**, which tallies the stand's carbon pools — live above/below-ground biomass, standing dead (snags), down dead wood, forest floor (litter/duff), and (with a fire) released and removed carbon. It is a flag: it only turns on report-row collection; the FFE fuel/snag dynamics run regardless.
**Parameters:** *(none — a flag)*
**Example:**
```text
FMIN
CARBREPT
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - CARBREPT: {}
    - END: {}
```
*Turns on the per-cycle Stand Carbon Report.*

#### CARBCALC
**What it does:** Selects the carbon-accounting **method** and reporting **units** for the Stand Carbon Report. The method chooses between the FFE fuel-based biomass and the Jenkins national biomass equations (the default, and the set FVSjl's live pools implement). The units field converts the reported values between US and metric conventions.
**Parameters:**
- `method`(1) — `0` = FFE fuel-based, `1` = Jenkins national biomass (default). Clamped to 0–1.
- `units`(2) — `0` = US tons/ac (default), `1` = metric t/ha, `2` = metric t/ac. Clamped to 0–2.
**Example:**
```text
FMIN
CARBREPT
CARBCALC           1         1
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - CARBREPT: {}
    - CARBCALC: { method: 1, units: 1 }
    - END: {}
```
*Reports carbon by the Jenkins method in metric tonnes/hectare.*

#### POTFIRE
**What it does:** Requests the **Potential Fire report**, which characterizes how a fire *would* behave in each cycle under specified severe and moderate weather **without actually burning the stand**. It reports the hypothetical flame length, scorch, mortality, and fuel consumption, so the user can gauge fire hazard as the stand and fuels evolve. `POTFLAME` is an accepted alias.
**Parameters:** *(none — a flag; the scenario weather is set by the `POTF*` keywords below)*
**Example:**
```text
FMIN
POTFIRE
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - POTFIRE: {}
    - END: {}
```
*Turns on the per-cycle Potential Fire hazard report.*

#### POTFMOIS
**What it does:** Sets the fuel **moisture** values for one Potential Fire weather scenario (severe or moderate), overriding the built-in scenario defaults. It supplies the seven moisture percentages (dead 1-/10-/100-hr, `3″+` woody, duff, live-woody, live-herb) used when computing that scenario's potential fire behavior.
**Parameters:**
- `scenario`(1) — `1` = severe, `2` = moderate. Default `1`.
- `1hr`(2), `10hr`(3), `100hr`(4), `3in_plus`(5), `duff`(6), `live_woody`(7), `live_herb`(8) — moisture in % for that scenario. A blank field uses the scenario's `FMMOIS` default; a blank live-herb(8) ⇒ the (resolved) live-woody value.
**Example:**
```text
FMIN
POTFIRE
POTFMOIS           1       3.0       4.0       6.0      10.0      30.0      80.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - POTFIRE: {}
    - POTFMOIS: { scenario: 1, "1hr": 3, "10hr": 4, "100hr": 6, "3in_plus": 10, duff: 30, live_woody: 80 }
    - END: {}
```
*Sets dry fuel moistures for the severe potential-fire scenario.*

#### POTFWIND / POTFTEMP / POTFSEAS / POTFPAB
**What it does:** Each of these sets one weather/effect parameter for the two Potential Fire scenarios (a **severe** value in field 1 and a **moderate** value in field 2): `POTFWIND` the 20-ft wind speed (mi/hr, higher ⇒ faster spread and longer flames), `POTFTEMP` the air temperature (°F, feeds scorch height), `POTFSEAS` the burn-season code (shapes live-fuel moisture/mortality assumptions), and `POTFPAB` the percent of stand area burned (the fraction assumed to burn when the potential fire's effects are tallied). They only take effect when `POTFIRE` is on.
**Parameters (each keyword):**
- `severe`(1) — the value for the severe scenario.
- `moderate`(2) — the value for the moderate scenario.
**Example:**
```text
FMIN
POTFIRE
POTFWIND        20.0       6.0
POTFTEMP        90.0      70.0
POTFPAB        100.0      50.0
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - POTFIRE: {}
    - POTFWIND: { severe: 20, moderate: 6 }
    - POTFTEMP: { severe: 90, moderate: 70 }
    - POTFPAB: { severe: 100, moderate: 50 }
    - END: {}
```
*Sets 20/6 mph winds, 90/70 °F temperatures, and 100/50 % area-burned for the severe/moderate potential-fire scenarios.*

#### SOILHEAT  *(report only)*
**What it does:** Requests the **soil-heating report** — how deeply a fire heats the soil (relevant to root and seed-bank survival). FVS prints that report (FOFEM soil temperatures, `fmsoilheat.f`) after every simulated fire that spreads, asked for or not, and so does FVSjl in the main text report (`run_keyfile(...; output = :mainout)`). The projection does not change.
**Parameters:** *(none — a report flag)*
**Example:**
```text
FMIN
SOILHEAT
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - SOILHEAT: {}
    - END: {}
```
*Requests the soil-heating report.*

### Fire reports and their classes

These cards do not change the projection, except `FUELFOTO`, `FMODLIST` and `STATFUEL`. The text tables are printed in the
main report (`run_keyfile(...; output = :mainout)`); most are also [database tables](#all-keywords-of-the-database-block).

| Keyword | Fields and effect |
|---|---|
| `BURNREPT` | Conditions of each fire: moisture, wind, fuel models, flame length, scorch height, type of fire. |
| `FUELREPT` | Fuel consumed by each fire, exposed mineral soil, smoke. |
| `MORTREPT` | Trees killed by each fire, by species and diameter class. |
| `MORTCLAS` | (1)–(7) lower DBH bounds of the classes of `MORTREPT`. |
| `FUELOUT` | All fuels, year by year: surface fuel by size, snags, live trees, removals. |
| `SNAGSUM` | Snag summary: hard and soft snags above six diameters. A negative field 1 turns it off. |
| `SNAGOUT` | List of snags: (1) first date, (2) number of years, (4) unit, (5) headings. |
| `SNAGCLAS` | (1)–(6) lower DBH bounds of the classes of `SNAGOUT`. |
| `DWDVLOUT`, `DWDCVOUT` | Volume (cubic feet per acre), cover (percent) of down wood by size and hardness. |
| `CARBCUT` | Carbon in harvested products: in use, in landfills, emitted. |
| `CANFPROF` | Canopy fuel by height, one row per foot, to the database table `FVS_CanProfile`. |
| `SVIMAGES` | (1) number of Stand Visualization System images per fire, default 3. Needs `SVS`. |
| `FUELFOTO` | Initial fuels from a photo guide: (1) number of the guide, 1–32 without 4 and 10, (2) number of the photo in it. Both are required. |
| `FMODLIST` | (1) date, (2) fuel model, (3) 0 = the model may be chosen, 1 = it may not, −1 = as by default. |
| `STATFUEL` | One fuel model at a time instead of a weighted set of models. |
| `LANDOUT` | For landscape runs; FVS refuses it in the keywords of a stand, and so does FVSjl. |
| `MOREOUT` | Accepted; nothing in FVS reads it. |

```text
FMIN
BURNREPT
MORTREPT
MORTCLAS         0.0       5.0      10.0      20.0
FUELFOTO           2        12
END
```
```yaml
- fire_and_fuels:
    - FMIN: {}
    - BURNREPT: {}
    - MORTREPT: {}
    - keyword: "MORTCLAS"
      params: ["0.0", "5.0", "10.0", "20.0"]
    - keyword: "FUELFOTO"
      params: ["2", "12"]
    - END: {}
```
*Reports the conditions and the mortality of each fire, and starts with the fuels of photo 12 of guide 2.*

## Economics (ECON)

The ECON keywords all live **inside an `ECON … END` block** and drive FVS's discounted cash-flow analysis of a stand's management. The block produces two outputs: `FVS_EconSummary` (the discounted **present net value** and its components) and, for the log-graded revenue units, `FVS_EconHarvestValue` (a per-species, per-DIB-class detail table). A **discount rate** is the annual interest rate used to bring future dollars back to today: a cost or revenue of `amt` occurring `t` years out is worth `amt / (1+rate)^t` now. Present net value (PNV) is discounted revenue minus discounted cost over the horizon (costs booked at the start of each year, revenues at the end). **SEV (soil expectation value / Faustmann land value)** is the present value of an infinite series of identical rotations — `net·(1+rate)^R / ((1+rate)^R − 1)` for rotation length `R` — i.e. what the bare land is worth if managed this way forever.

#### ECON
**What it does:** Opens (and, with its matching `END`, closes) the economic-analysis block. Everything between `ECON` and `END` — `STRTECON`, `ANNUCST`, `HRVVRCST`, `HRVRVN` — is parsed into the stand's `EconState` and marks the analysis active. The block itself takes no fields; it is purely a delimiter that turns on discounting and collects the cost/revenue tables the discounting core (`econ_stand_pnv`) later values. Without it, no economic output is produced.
**Parameters:** *(none — block delimiter; must be terminated by an `END` card)*
**Example:**
```text
ECON
STRTECON       2000       4.0
ANNUCST        2.50
HRVVRCST      12.00         1       0.0      12.0
HRVVRCST      20.00         1      12.0     999.0
HRVRVN       180.00         4       6.0     ALL
HRVRVN       350.00         4      12.0     ALL
HRVRVN       525.00         4      18.0     ALL
END
```
```yaml
- economics:
    - ECON: {}
    - raw: "STRTECON       2000       4.0"
    - raw: "ANNUCST        2.50"
    - raw: "HRVVRCST      12.00         1       0.0      12.0"
    - raw: "HRVVRCST      20.00         1      12.0     999.0"
    - raw: "HRVRVN       180.00         4       6.0     ALL"
    - raw: "HRVRVN       350.00         4      12.0     ALL"
    - raw: "HRVRVN       525.00         4      18.0     ALL"
    - END: {}
```
*Opens an economic analysis discounting at 4%, with a $2.50/ac/yr fixed cost, per-tree cutting costs, and log-graded board-foot revenue in three DIB classes.*

#### STRTECON
**What it does:** Sets the start of the economic analysis, the discount rate, and how the soil expectation value (SEV) is
handled. The rate is entered as a **percent** (`4.0` = 4%/yr) and applies to every cost and revenue. Without this keyword
the analysis starts at the inventory year, undiscounted.
**Parameters:**
- `start`(1) — analysis start year, or a delay in years when scheduled by the Event Monitor. Default: inventory year.
- `discount_rate`(2) — annual discount rate, in **percent**. Default: 0.
- `known_sev`(3) — a known end-of-horizon soil expectation value ($/ac). Default: 0.
- `compute_sev`(4) — `> 0` has the program compute the SEV. Default: not computed.
**Example:**
```text
STRTECON       2000       4.0
```
```yaml
- raw: "STRTECON       2000       4.0"
```
*Starts the economic analysis in 2000 and discounts all future cash flows at 4% per year.*

#### ANNUCST
**What it does:** Adds a fixed **annual management cost** ($/ac/yr) that accrues every year of the analysis horizon, discounted at the start of each year. Multiple `ANNUCST` cards accumulate (they are summed into a single per-year cost). This is the recurring overhead — administration, property tax, road maintenance — as opposed to the per-harvest variable costs from `HRVVRCST`. Default is 0 (no annual cost).
**Parameters:**
- `amount`(1) — annual cost per acre per year ($/ac/yr). Accumulates across cards. Default: 0.
**Example:**
```text
ANNUCST        2.50
```
```yaml
- raw: "ANNUCST        2.50"
```
*Charges $2.50 per acre every year of the analysis, discounted as an annual cost.*

#### HRVVRCST
**What it does:** Defines a **variable harvest cost by DBH class** — the per-unit cost of cutting trees whose DBH falls in `[dbh_lo, dbh_hi)`. The cost is charged as `amount × volume` for each removed tree, where the volume interpretation depends on the unit code (per tree, per thousand board feet, or per hundred cubic feet). These costs flow into each harvest's undiscounted cost stream (`econ_value_harvest`) and then into PNV. Multiple cards define successive DBH classes (e.g. cheaper per-tree cost for small stems, higher for large); every card applies to all species.
**Parameters:**
- `amount`(1) — cost per unit ($/unit). Required. Default: 0.
- `unit`(2) — unit code: **1** = per tree (TPA), **2** = per MBF (thousand board feet, `bdft·tpa/1000`), **3** = per CCF (hundred cubic feet, `cuft·tpa/100`). Default: 0.
- `dbh_lo`(3) — lower DBH bound of the class, inclusive (inches). Default: 0.
- `dbh_hi`(4) — upper DBH bound, exclusive (inches). Default: 999 (blank or ≤0 ⇒ 999, i.e. no upper limit).
**Example:**
```text
HRVVRCST      12.00         1       0.0      12.0
HRVVRCST      20.00         1      12.0     999.0
```
```yaml
- raw: "HRVVRCST      12.00         1       0.0      12.0"
- raw: "HRVVRCST      20.00         1      12.0     999.0"
```
*Charges $12 to cut each tree under 12" DBH and $20 to cut each tree 12" and larger.*

#### HRVRVN
**What it does:** Defines **harvest revenue by species and DBH/DIB class** — the per-unit price received for removed trees of a given species (or all species) at or above a diameter. For the per-tree/whole-tree units (1/2/3) the revenue is `amount × volume` and flows into PNV via `FVS_EconSummary`. For the **log-graded units (4/5)** each stem is bucked into logs, and each log is bucketed into the DIB class of its small-end inside-bark diameter and valued at that class's price; these populate the `FVS_EconHarvestValue` detail table and are **report-only** (they do not feed `FVS_EconSummary.Revenue`/PNV). Successive `HRVRVN` cards with the same unit and species define a ladder of DIB classes by their lower bounds (a class's upper bound is the next-larger class's lower bound, or 999.9 for the top class). A species-specific price overrides an `ALL` price for the same class.
**Parameters:**
- `amount`(1) — revenue (price) per unit ($/unit). Required. Default: 0.
- `unit`(2) — unit code: **1** = per tree (TPA); **2** = BF_1000, per thousand board feet of the **whole tree**; **3** = FT3_100, per hundred cubic feet of the **whole tree**; **4** = BF_1000_LOG, per thousand board feet **log-graded** (each stem bucked into logs, valued by log small-end DIB class — Scribner board feet, `FVS_EconHarvestValue`); **5** = FT3_100_LOG, per hundred cubic feet **log-graded** (per-log cubic bucking by DIB class). Units 4/5 are report-only. Default: 0.
- `dbh_lo`(3) — the class lower bound, inclusive: DBH for whole-tree units, or log-end **DIB** class bound for the log-graded units (inches). The upper bound is always taken from the next class (internally 999). Default: 0.
- `species`(4) — species the price applies to: an alpha/FIA/PLANTS code, or `ALL`/blank = every species. Default: ALL.
**Example:**
```text
HRVRVN       180.00         4       6.0     ALL
HRVRVN       350.00         4      12.0     ALL
HRVRVN       525.00         4      18.0     ALL
HRVRVN       600.00         4      18.0     SM
```
```yaml
- raw: "HRVRVN       180.00         4       6.0     ALL"
- raw: "HRVRVN       350.00         4      12.0     ALL"
- raw: "HRVRVN       525.00         4      18.0     ALL"
- raw: "HRVRVN       600.00         4      18.0     SM"
```
*Prices log-graded board feet (BF_1000_LOG) at $180/$350/$525 per MBF for the 6"/12"/18" DIB classes, with sugar maple in the top class overriding to $600/MBF.*

#### TCONDMLT
**What it does:** A **cut modifier** (not a thinning method itself) that adjusts each tree's cut-priority weight during a thinning by its **tree-condition class and special status**. FVS ranks trees for removal by a weight `WK2 = size + species-preference + TCWT·IMC + SPCLWT·ISPECL + point-density terms`; `TCONDMLT` supplies the `TCWT` (management-condition-code multiplier), `SPCLWT` (special-status multiplier), and the optional per-point density weights (basal area, CCF, TPA). A larger weight means the tree is removed earlier, so positive/negative multipliers bias cutting toward or away from trees in certain condition or status classes. All weights default to 0, which leaves only the base size + species-preference ranking (i.e. `TCONDMLT` is inert until set). The point-density terms are faithful for a single point and only matter for multi-point, point-density thinning.
**Parameters:**
- `date`(1) — schedule year, or cycle number if from 1 to 40 (blank ⇒ cycle 1).
- `TCWT`(2) — weight multiplying the tree's management-condition code `IMC`. Default: 0.
- `SPCLWT`(3) — weight multiplying the tree's special-status flag `ISPECL`. Default: 0.
- `PBAWT`(4) — weight on the point's basal area (`PTBAA`). Default: 0.
- `PCCFWT`(5) — weight on the point's crown competition factor (`PCCF`). Default: 0.
- `PTPAWT`(6) — weight on the point's trees per acre (`PTPA`). Default: 0.
**Example:**
```text
TCONDMLT       2000       5.0      10.0
```
```yaml
- raw: "TCONDMLT       2000       5.0      10.0"
```
*Biases the year-2000 thinning to remove poorer-condition and special-status trees first, by adding 5×condition-code + 10×special-status to each tree's cut-priority weight.*

### Further economics keywords

Costs and revenues can grow or shrink with time. Where "rates" is given below, put `&` in that field; the next record then
holds up to eight pairs of fields of 5 columns: yearly change in percent, number of years.

| Keyword | Fields and effect |
|---|---|
| `ANNURVN` | Yearly revenue: (1) dollars per acre, (2) name, (3) rates. |
| `HRVFXCST` | Fixed cost of each harvest: (1) dollars per acre, (2) name, (3) rates. |
| `PCTFXCST` | The same for each pre-commercial thinning. |
| `PCTVRCST` | Variable cost of pre-commercial thinning: fields of `HRVVRCST` (dollars, unit 1–3, smallest and largest DBH, rates). |
| `PCTSPEC` | What counts as pre-commercial: a cut whose trees have a quadratic mean diameter below (1), or a volume per acre below (3), in the unit (2): 2 thousand board feet, 3 hundred cubic feet. |
| `BURNCST`, `MECHCST` | Cost of a burn, of mechanical site preparation: (1) dollars per acre, (2) rates. |
| `PLANTCST` | Cost of planting: (1) dollars, (2) unit, 6 per acre or 7 per thousand trees, (3) rates. At most two cards. |
| `SPECCST`, `SPECRVN` | One cost, one revenue: (1) date, (2) name, (3) dollars per acre. |
| `LBSCFV` | (1) pounds per cubic foot, (2) species: puts tons into the log stock table. |
| `PRETEND` | Values harvests without removing the trees: (1) date, (2) for how many years, default 999. |
| `NOTABLE` | (1) 1 = no economic tables in the text report, 2 = no log stock table. |

```text
ECON
STRTECON        2000       4.0
PLANTCST      250.00         6
SPECCST         2005 ROAD             75.00
PRETEND         2030        20
END
```
```yaml
- economics:
    - ECON: {}
    - raw: "STRTECON        2000       4.0"
    - raw: "PLANTCST      250.00         6"
    - raw: "SPECCST         2005 ROAD             75.00"
    - raw: "PRETEND         2030        20"
    - END: {}
```
*Planting at 250 dollars per acre, a road at 75 dollars per acre in 2005, and harvests from 2030 to 2050 that are only valued.*

## Insect models — bark beetles (DFB / DFTM / MPB)

> **What runs.** Current FVS programs no longer link these models and answer their keywords with FVS11. FVSjl runs them. For `DFTM` and the
> options `POPDYN` (MPB), `GENDEFOL` and `SETPRBIO` (WSBW) the FVS code has faults, and FVSjl follows FVS with those repaired; see "Insect
> models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md). `BMIN`: see [Western pine beetle](#western-pine-beetle--landscape-wwpb--newspred).
>
> **Where.** In every variant that has a host tree of the model:
>
> | Block | Runs in | FVS11, no host tree |
> |---|---|---|
> | `DFB` | BC BM CA CI CR EC EM IE KT NC OC OP PN SO TT UT WC WS | AK CS LS NE ON SN |
> | `DFTM` | the same and AK (subalpine fir) | CS LS NE ON SN |
> | `MPB` | AK BC BM CA CI CR EC EM IE KT OC OP PN SO TT UT WC WS | NC CS LS NE ON SN |
> | `WSBW` | every variant but CS and SN | CS SN (no message, as in stock FVS) |
> | `BRUST` | every variant but AK | AK |
>
> In some of them no FVS program had the model. There the host tables come from those of other variants, species by species; "Insect models" in
> [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) lists the variants and the choices. Nobody has fitted or tested the models there.

FVS ships three western insect event-extensions that FVSjl ports as **supervisory keyword
blocks**: each is opened by a single block keyword (`DFB`, `DFTM`, or `MPB`), reads its own
sub-keyword cards until a matching `END`, and populates a per-stand model state (`s.dfb`,
`s.dftm`, `s.mpb`). All three are gated: a stand that carries no block projects
byte-identically, and the mortality/growth-loss seam fires only when the model's minimum
stand conditions are met **and** an outbreak is scheduled or drawn for the current cycle.
Each model reads its own private double-precision MINSTD random-number stream (seed 55329,
`RANNSEED`), never the FVS `ZRAND` stream, so its stochastic paths are reproducible
independently of the rest of the projection.

Use these when you want to project a named bark-beetle or defoliator outbreak on a host
stand: the **Douglas-fir beetle** (`DFB`) kills large (≥9″) Douglas-fir through a normal-draw
"expected trees killed" model; the **Douglas-fir tussock moth** (`DFTM`) is a coupled
population/defoliation model that converts percent-defoliation into growth-loss, top-kill, and
mortality on Douglas-fir and grand/white fir; and the **mountain pine beetle** (`MPB`) drives
lodgepole-pine mortality through the deterministic Cole (1983) rate-of-loss epidemic. Each
model runs only on variants whose host species is present.

> **Note on the block keyword.** The Douglas-fir beetle block opener is the keyword `DFB`
> (the model is historically called *DFBEETLE*); the tussock-moth opener is `DFTM`; the
> mountain-pine-beetle opener is `MPB`. Everything up to the block's `END` is that model's
> configuration. In the YAML form each block is one mapping key (`douglas_fir_beetle:` /
> `tussock_moth:` / `mountain_pine_beetle:`) whose value is the ordered list of sub-keyword
> entries, closed by `END` — exactly like the `ESTAB`/`FMIN`/`ECON` blocks.

---

### Douglas-fir beetle (DFB)

The Douglas-fir beetle model (`dfb/*.f`) projects bark-beetle mortality on large Douglas-fir.
Each cycle in which a regional outbreak is active and the stand meets the minimum condition
(≥1 TPA of DF ≥4.5″, average DF DBH ≥9″, ≥25 % of stand basal area in DF), it draws an
expected number of DF trees killed per outbreak-year (`EXYRMORT`, a normal deviate), scales it
by the DF share of ≥9″ basal area and the outbreak length, and distributes that kill across
the ≥9″ Douglas-fir records — raising their periodic mortality to the greater of background or
beetle mortality. The port is validated bit-exact (Float32) against a relinked oracle for
every numeric path (`START` binning, stand statistics, the `BACHLO`/`DFBRAN` normal draw, the
kill distribution, and windthrow).

#### DFB
**What it does:** Opens the Douglas-fir beetle block and activates the model for the stand
(`LDFBON`). Every card up to the matching `END` is read as DFB configuration; with no interior
cards the model runs on its defaults (stochastic stand inclusion via `RANSTART`, auto-scheduled
regional outbreaks via `RANSCHED`, a 4-year outbreak, 6.0 ± 2.0 DF killed/ac/yr).
**Parameters:** *(none — a bare block opener; `END` closes the block)*
**Example:**
```text
DFB
MANSTART
MANSCHED       2020.
END
```
```yaml
- douglas_fir_beetle:
    - DFB: {}
    - MANSTART: {}
    - MANSCHED: { date: 2020 }
    - END: {}
```
*Opens the DFB block, includes the stand in every regional outbreak, and schedules one outbreak in 2020.*

#### MANSTART
**What it does:** Deterministic stand-inclusion: the stand is included in **every** regional
outbreak (`ISMETH=1`), skipping the stochastic per-stand inclusion draw. This is the validated
deterministic outbreak path — pair it with `MANSCHED` for fully repeatable timing.
**Parameters:** *(none)*
**Example:**
```text
MANSTART
```
```yaml
- MANSTART: {}
```
*Forces this stand into all scheduled regional Douglas-fir-beetle outbreaks.*

#### RANSTART
**What it does:** Stochastic stand inclusion (`ISMETH=2`, the default). On each scheduled
regional outbreak the model draws one `DFBRAN` uniform against the stand-outbreak probability
`PROTBK` (the ≥9″ DF share of basal area, capped at 0.9, or the `STOPROB` value) and includes
the stand only when the draw succeeds.
**Parameters:** *(none)*
**Example:**
```text
RANSTART
```
```yaml
- RANSTART: {}
```
*Includes the stand in regional outbreaks only when a random draw falls under the stand-outbreak probability.*

#### MANSCHED
**What it does:** Manually schedules a regional Douglas-fir-beetle outbreak at a given date
(sets the scheduling mode to manual, `IDBSCH=1`, and records an OPNEW activity 2209). Repeat
the card to schedule several outbreaks. The outbreak fires in whichever cycle contains the
date; whether *this* stand is affected then depends on `MANSTART`/`RANSTART`.
**Parameters:**
- `date`(1) — outbreak date: calendar year (fires in the cycle whose window contains it), 1-based cycle number (1–40), or `0` (every cycle). Default `1` (cycle 1).
**Example:**
```text
MANSCHED       2015.
```
```yaml
- MANSCHED: { date: 2015 }
```
*Schedules a regional outbreak in the cycle containing 2015.*

#### RANSCHED
**What it does:** Auto-schedules regional outbreaks (`IDBSCH=2`, the default scheduling mode).
Before the cycle loop, `DFBSCH` walks the `DFBRAN` stream (seeded at `ORSEED`) treating each
draw as one year and firing an outbreak whenever a draw falls under the annual event
probability, then waiting the minimum period before the next — snapping each outbreak to the
enclosing FVS cycle. The generated outbreak cycles are what the per-cycle gate then matches.
**Parameters:**
- `wait`(1) — `IWAIT`, minimum years between regional outbreaks. Default `10`.
- `event_prob`(2) — `DBEVNT`, annual probability that a regional outbreak begins. Default `0.05`.
- `last_outbreak`(3) — `IPAST`, calendar year of the last recorded outbreak (the schedule counts forward from it). Default `1950`.
**Example:**
```text
RANSCHED         15.      0.04     1985.
```
```yaml
- RANSCHED: { wait: 15, event_prob: 0.04, last_outbreak: 1985 }
```
*Auto-schedules outbreaks at ≥15-year spacing, 4 %/yr probability, counting from a 1985 outbreak.*

#### RANNSEED
**What it does:** Sets the seed of the DFB model's own random-number generator (`DFBRAN`,
`ORSEED`). An even seed is bumped up by 1 to force an odd seed. Changing it changes every
stochastic DFB realization (the `RANSTART` inclusion draw, the `EXYRMORT` normal deviate, and
the `RANSCHED` schedule) while leaving the rest of the projection untouched.
**Parameters:**
- `seed`(1) — RNG seed (forced odd). Default `55329`.
**Example:**
```text
RANNSEED      12345.
```
```yaml
- RANNSEED: { seed: 12345 }
```
*Reseeds the Douglas-fir-beetle random stream to 12345.*

#### EXYRMORT
**What it does:** Sets the mean and standard deviation of the number of Douglas-fir trees
killed per acre per outbreak-year. Each outbreak the model draws `BACHLO(mean, sd)` (a normal
deviate on the `DFBRAN` stream), multiplies by the ≥9″ DF share of basal area and the outbreak
length, and that is the total DF kill distributed across the large-DF records.
**Parameters:**
- `expected`(1) — `EXPCTD`, expected DF trees killed/ac/yr. Default `6.0`.
- `std_dev`(2) — `EXSTDV`, standard deviation of the kill draw. Default `2.0`.
**Example:**
```text
EXYRMORT         8.0       3.0
```
```yaml
- EXYRMORT: { expected: 8.0, std_dev: 3.0 }
```
*Raises the outbreak kill to 8 ± 3 Douglas-fir/ac each outbreak-year.*

#### OLENGTH
**What it does:** Sets the outbreak length in years (`ILENTH`), which scales the total kill:
the per-year expected kill is multiplied by the number of outbreak years falling in the cycle
(capped at 10). Values outside 1–10 are ignored.
**Parameters:**
- `years`(1) — outbreak length, 1–10 years. Default `4`.
**Example:**
```text
OLENGTH           6.
```
```yaml
- OLENGTH: { years: 6 }
```
*Sets a 6-year outbreak.*

#### STOPROB
**What it does:** Overrides the model-computed stand-outbreak probability used by the
`RANSTART` inclusion draw with a fixed user value (`EPIPRB`, `LEPI`). A value outside 0–1, or a
blank field, is ignored (the model then computes the probability from the stand's DF basal-area
share).
**Parameters:**
- `probability`(1) — stand-inclusion probability, 0.0–1.0.
**Example:**
```text
STOPROB         0.75
```
```yaml
- STOPROB: { probability: 0.75 }
```
*Fixes the stand's outbreak-inclusion probability at 0.75 for the RANSTART draw.*

#### MORTDIS
**What it does:** Switches the mortality-distribution method from the default DBH-weighted
allocation to the **basal-area** method (`LBAMOD`): the total DF kill is apportioned to each
≥9″ DF record by its share of ≥9″ DF basal area instead of its share of ΣDBH.
**Parameters:** *(none)*
**Example:**
```text
MORTDIS
```
```yaml
- MORTDIS: {}
```
*Distributes beetle mortality across the large Douglas-fir by basal area rather than by diameter.*

#### CUROUTBK
**What it does:** Declares that an outbreak is already **in progress** at the start of the run
(`LINPRG`), so the first cycle continues an existing outbreak rather than starting a fresh one.
Field 1 is how many years the outbreak has already run (used to look up the remaining fraction
of the 4-year kill curve); field 2, if given, is the TPA of DF already killed (the remaining
kill is then computed deterministically). If field 2 is blank, the already-killed count is read
from the tree list's beetle-damage codes (`LINV`) — in FVSjl the tree reader carries no such
codes, so it stays 0 and the remaining kill is drawn.
**Parameters:**
- `year_in_outbreak`(1) — `IYOUT`, years the in-progress outbreak has already run (an outbreak >4 years old is assumed over ⇒ no further kill).
- `killed_tpa`(2) — `PREKLL`, DF trees/ac already killed by the beetle; blank ⇒ take the count from the tree list.
**Example:**
```text
CUROUTBK          2.       15.
```
```yaml
- CUROUTBK: { year_in_outbreak: 2, killed_tpa: 15 }
```
*Continues an outbreak already 2 years along with 15 DF/ac already killed.*

#### WINDTHR
**What it does:** Schedules a windthrow event at a given date (OPNEW activity 2210). On that
cycle the model blows down a proportion of the eligible large, dominant trees (those in the
upper stand-BA percentile above a minimum height), by species susceptibility; when a regional
outbreak is also active that cycle and enough large Douglas-fir blow down, the downed DF feed
extra beetle mortality (`OKILL`) into the outbreak kill. When a regional outbreak is scheduled
and enough large Douglas-fir blow down, the windthrow itself starts the outbreak. If too few
stems qualify, the event moves to the next cycle.
**Parameters:**
- `date`(1) — windthrow date (year / cycle / `0`). Default `1`.
- `proportion`(2) — `PRPWIN`, proportion of eligible stems to windthrow. Default `0.8`.
- `min_stems`(3) — `MINDEN`, minimum eligible stems/ac for the event to occur. Default `0.0`.
**Example:**
```text
WINDTHR        2010.       0.6       25.
```
```yaml
- WINDTHR: { date: 2010, proportion: 0.6, min_stems: 25 }
```
*Blows down 60 % of eligible dominant stems in 2010 if at least 25 stems/ac qualify.*

#### DEBUG / NODEBUG
**What it does:** `DEBUG` makes the DFB model write its debug text to the main report; `NODEBUG` turns it off. Neither
affects the projection.
**Parameters:** *(none)*
**Example:**
```text
DEBUG
```
```yaml
- DEBUG: {}
```
*Enables Douglas-fir-beetle debug output.*

#### DFBECHO
**What it does:** Requests the DFB post-processor output file (`JODFBX`); the following record
names the file. FVSjl recognizes the keyword but produces no post-processor file, so it has no
effect on the projection.
**Parameters:** *(none read into model state — the supplemental record names the output file)*
**Example:**
```text
DFBECHO
DFBOUT
```
```yaml
- DFBECHO: {}
- raw: "DFBOUT"
```
*Requests the DFB post-processor report (no state effect in FVSjl).*

#### END
**What it does:** Closes the `DFB` block; keyword processing returns to the main stream.
**Parameters:** *(none)*
*Terminates the Douglas-fir-beetle keyword block.*

---

### Douglas-fir tussock moth (DFTM)

> Rejected by current FVS (FVS11). FVSjl runs a repaired version; see "What runs" above.

The Douglas-fir tussock moth model (`dftm/*.f`) is a coupled population/defoliation model on
Douglas-fir and grand/white fir. When a regional outbreak is scheduled, the model forces the
outbreak cycle to a fixed 5-year base period, classifies the host trees into DFTM size/foliage
classes, integrates the upper (regional) and lower (tree-class) population equations to a
per-class percent branch-defoliation, then maps defoliation → foliage-biomass loss →
diameter/height growth-loss, top-kill, and mortality back onto the host records. It is by far
the most elaborate of the three models; its integrator, classification, biomass, damage
functions, and RNG stream are validated bit-exact (Float32) against a relinked oracle, and the
coupling seam is wired into the projection.
The block is far larger than DFB/MPB — most sub-keywords tune the population model's internal
coefficient arrays (B0/R0/B1) or the egg/biomass distributions; the commonly-used ones are the
start method, the schedule, the host toggles, the report level, and the RNG seed.

#### DFTM
**What it does:** Opens the Douglas-fir tussock moth block and activates the model for the
stand. Every card up to the matching `END` is read as DFTM configuration; with no interior
cards the model runs on the Blue-Mountains default coefficients (both hosts on, deterministic
`MANSTART` start method, redistribution on, biomass method 4, report level 2).
**Parameters:** *(none — a bare block opener; `END` closes the block)*
**Example:**
```text
DFTM
MANSTART
MANSCHED       2020.
REPORT            1.
END
```
```yaml
- tussock_moth:
    - DFTM: {}
    - MANSTART: {}
    - MANSCHED: { date: 2020 }
    - REPORT: { level: 1 }
    - END: {}
```
*Opens the DFTM block, deterministically starts the outbreak scheduled for 2020, and sets a brief report.*

#### MANSTART
**What it does:** Deterministic start method (`ITMETH=1`, the default): a scheduled regional
outbreak always begins on this stand (no probability test).
**Parameters:** *(none)*
**Example:**
```text
MANSTART
```
```yaml
- MANSTART: {}
```
*Starts every scheduled tussock-moth outbreak deterministically.*

#### CRTSTART
**What it does:** Critical-probability start method (`ITMETH=2`): a scheduled outbreak begins on
this stand only when the model-computed stand-outbreak probability exceeds 0.5.
**Parameters:** *(none)*
**Example:**
```text
CRTSTART
```
```yaml
- CRTSTART: {}
```
*Starts an outbreak only where the stand-outbreak probability exceeds 0.5.*

#### RANSTART
**What it does:** Stochastic start method (`ITMETH=3`): a scheduled outbreak begins on this
stand when a `TMRANN` random draw falls under the model-computed stand-outbreak probability.
**Parameters:** *(none)*
**Example:**
```text
RANSTART
```
```yaml
- RANSTART: {}
```
*Starts an outbreak randomly, weighted by the stand-outbreak probability.*

#### MANSCHED
**What it does:** Manually schedules a regional tussock-moth outbreak at a date (sets the
schedule mode to manual, `ITMSCH=1`, OPNEW activity 810). Whether the stand then starts an
outbreak depends on the start method (`MANSTART`/`CRTSTART`/`RANSTART`).
**Parameters:**
- `date`(1) — outbreak date: calendar year, cycle (1–40), or `0` (every cycle). Default `1`.
**Example:**
```text
MANSCHED       2015.
```
```yaml
- MANSCHED: { date: 2015 }
```
*Schedules a regional outbreak in the cycle containing 2015.*

#### RANSCHED
**What it does:** Auto-schedules regional outbreaks (`ITMSCH=2`): the model draws outbreak years
off the `TMRANN` stream at the given annual probability and minimum spacing, counting forward
from the last recorded outbreak.
**Parameters:**
- `wait`(1) — `TMWAIT`, minimum years between outbreaks. Default `30`.
- `event_prob`(2) — `TMEVNT`, annual outbreak probability. Default `0.1`.
- `last_outbreak`(3) — `TMPAST`, year of the last recorded outbreak. Default `1492`.
**Example:**
```text
RANSCHED         25.      0.08     1980.
```
```yaml
- RANSCHED: { wait: 25, event_prob: 0.08, last_outbreak: 1980 }
```
*Auto-schedules outbreaks ≥25 years apart at 8 %/yr, counting from 1980.*

#### NODFRUN
**What it does:** Turns off simulation on **Douglas-fir** (`LDF=false`); the outbreak then acts
only on grand/white fir.
**Parameters:** *(none)*
**Example:**
```text
NODFRUN
```
```yaml
- NODFRUN: {}
```
*Excludes Douglas-fir from the tussock-moth outbreak.*

#### NOGFRUN
**What it does:** Turns off simulation on **grand/white fir** (`LGF=false`); the outbreak acts
only on Douglas-fir.
**Parameters:** *(none)*
**Example:**
```text
NOGFRUN
```
```yaml
- NOGFRUN: {}
```
*Excludes grand/white fir from the tussock-moth outbreak.*

#### RANNSEED
**What it does:** Reseeds the DFTM random stream (`TMRANN`). With a value present the seed is
forced odd and stored as both the working state and the reseed default; with no value the
generator resets to the current default. Governs the `RANSTART`/`RANSCHED` draws and the
`RANLARVA` and normal-error biomass draws.
**Parameters:**
- `seed`(1) — RNG seed (forced odd). Default `55329`; blank ⇒ reset to the current default.
**Example:**
```text
RANNSEED      24680.
```
```yaml
- RANNSEED: { seed: 24680 }
```
*Reseeds the tussock-moth random stream to 24681 (bumped to odd).*

#### REPORT
**What it does:** Sets the DFTM report verbosity (`ITMREP`); higher is more detailed. Does not
affect the projected trees.
**Parameters:**
- `level`(1) — report level 0 / 1 / 2. Default `2`.
**Example:**
```text
REPORT            1.
```
```yaml
- REPORT: { level: 1 }
```
*Requests a brief tussock-moth report.*

#### NUMCLASS
**What it does:** Sets the number of DFTM tree-classes built for Douglas-fir and grand fir
(`NCLAS`), and optionally the tree-difference proportion (`TMPN1`) that splits classes. The two
class counts must sum to ≤100 or the card is ignored. More classes = finer defoliation
resolution.
**Parameters:**
- `df_classes`(1) — Douglas-fir class count. Default `20`.
- `gf_classes`(2) — grand-fir class count. Default `20`.
- `split_prop`(3) — `TMPN1`, proportion splitting classes by tree difference. Default `0.5`.
**Example:**
```text
NUMCLASS         15.       15.
```
```yaml
- NUMCLASS: { df_classes: 15, gf_classes: 15 }
```
*Builds 15 Douglas-fir and 15 grand-fir defoliation classes.*

#### TOPO
**What it does:** Sets the stand topographic-position code used by the stand-outbreak
probability (methods that read topography). Values >3 are ignored.
**Parameters:**
- `position`(1) — topographic position 1–3. Default `1`.
**Example:**
```text
TOPO              2.
```
```yaml
- TOPO: { position: 2 }
```
*Sets a mid-slope (2) topographic position for the outbreak-probability model.*

#### ASHDEPTH
**What it does:** Sets the soil-ash depth (inches, `TMASHD`) used by the Mika-Moore
stand-outbreak probability methods (2 and 3).
**Parameters:**
- `depth`(1) — soil ash depth, inches. Default `15.93`.
**Example:**
```text
ASHDEPTH        10.0
```
```yaml
- ASHDEPTH: { depth: 10.0 }
```
*Sets a 10-inch ash depth for the Mika-Moore outbreak probability.*

#### PROBMETH
**What it does:** Selects the stand-outbreak conditional-probability method (`IPRBMT`): 1 =
Heller (elevation/slope/aspect/topo/crown), 2 = Mika-Moore (topo/ash/%grand-fir/basal area),
3 = Mika-Moore without the ash term; and an overall probability scale (`PRBSCL`).
**Parameters:**
- `method`(1) — probability method 1–3. Default `1`.
- `scale`(2) — `PRBSCL`, probability scaling factor. Default `1.0`.
**Example:**
```text
PROBMETH          2.       1.0
```
```yaml
- PROBMETH: { method: 2, scale: 1.0 }
```
*Uses the Mika-Moore outbreak-probability method at full scale.*

#### BIOMASS
**What it does:** Selects the foliage-biomass assignment method (`IBMTYP`, 1–4) that gives each
host tree its nominal-branch foliage biomass and percent-new-foliage feeding the defoliation
integrator. Method 2 is the fully deterministic Hatch-Mika regression; methods 1/3/4 add normal
errors drawn off the `TMRANN` stream. Out-of-range values are ignored.
**Parameters:**
- `method`(1) — biomass method 1–4. Default `4`.
**Example:**
```text
BIOMASS           2.
```
```yaml
- BIOMASS: { method: 2 }
```
*Uses the deterministic Hatch-Mika foliage-biomass regressions.*

#### DFBIOMAS / GFBIOMAS
**What it does:** Override the foliage-biomass and percent-new-foliage distribution parameters
for Douglas-fir (`DFBIOMAS`) or grand/white fir (`GFBIOMAS`) — the mean and standard deviation
of foliage biomass and of percent-new-foliage used by the biomass methods that draw them.
**Parameters:**
- `biomass_mean`(1) — foliage-biomass mean, g. (DF default 213.8; GF 227.0)
- `biomass_sd`(2) — foliage-biomass standard deviation. (DF 64.2; GF 63.7)
- `pctnew_mean`(3) — percent-new-foliage mean. (DF 26.9; GF 35.2)
- `pctnew_sd`(4) — percent-new-foliage standard deviation. (DF 12.6; GF 7.3)
**Example:**
```text
DFBIOMAS       220.0      60.0      28.0      12.0
```
```yaml
- DFBIOMAS: { biomass_mean: 220, biomass_sd: 60, pctnew_mean: 28, pctnew_sd: 12 }
```
*Retunes the Douglas-fir foliage-biomass and percent-new-foliage distributions.*

#### RANLARVA
**What it does:** Sets a **random** egg-mass distribution (`IEGTYP=1`) for one host: the mean,
within-tree variance, and between-tree variance of the egg count. Field 1 selects the host
(1 = Douglas-fir, 2 = grand fir).
**Parameters:**
- `host`(1) — 1 = Douglas-fir, 2 = grand fir.
- `mean`(2) — egg-mass mean. (DF default 9; GF 11)
- `within`(3) — within-tree variance. (DF 2; GF 3)
- `between`(4) — between-tree variance. Default `0`.
**Example:**
```text
RANLARVA          1.       10.        2.        0.
```
```yaml
- RANLARVA: { host: 1, mean: 10, within: 2, between: 0 }
```
*Sets a random Douglas-fir egg-mass distribution (mean 10).*

#### DETLARVA
**What it does:** Sets a **deterministic** egg-mass distribution (`IEGTYP=2`) for one host: the
egg counts in the three tree thirds. Field 1 selects the host (1 = DF, 2 = GF).
**Parameters:**
- `host`(1) — 1 = Douglas-fir, 2 = grand fir.
- `top`(2) — top-third egg count. (DF default 11; GF 15)
- `middle`(3) — middle-third egg count. (DF 9; GF 10)
- `bottom`(4) — bottom-third egg count. (DF 7; GF 7)
**Example:**
```text
DETLARVA          2.       15.       10.        7.
```
```yaml
- DETLARVA: { host: 2, top: 15, middle: 10, bottom: 7 }
```
*Sets deterministic grand-fir egg counts of 15/10/7 by tree third.*

#### WEIGHT
**What it does:** Sets the two weighting factors (`WEIGHT`, percent-new-foliage and biomass
weights) applied when combining foliage classes.
**Parameters:**
- `pctnew_weight`(1) — percent-new-foliage weight. Default `1.0`.
- `biomass_weight`(2) — biomass weight. Default `1.0`.
**Example:**
```text
WEIGHT           1.0       1.0
```
```yaml
- WEIGHT: { pctnew_weight: 1.0, biomass_weight: 1.0 }
```
*Weights new-foliage and biomass equally.*

#### SALVAGE
**What it does:** Enables post-outbreak salvage (`ITMSLV=1`): after each outbreak, survivors are
salvaged when defoliation exceeded a critical percentage.
**Parameters:**
- `critical_defol`(1) — `TMDEFL`, critical defoliation percent triggering salvage. Default `50`.
**Example:**
```text
SALVAGE         60.0
```
```yaml
- SALVAGE: { critical_defol: 60 }
```
*Salvages stands defoliated more than 60 %.*

#### CHEMICAL
**What it does:** Applies a larvicide treatment: reduces the tussock-moth survival for one
life-phase / instar by the given efficacy (mapped into the population-model coefficient array).
**Parameters:**
- `phase`(1) — treatment phase 1–4. Default `3`.
- `instar`(2) — larval instar 1–6. Default `4`.
- `efficacy`(3) — kill efficacy 0.0–1.0. Default `0.95`.
**Example:**
```text
CHEMICAL          3.        4.      0.90
```
```yaml
- CHEMICAL: { phase: 3, instar: 4, efficacy: 0.90 }
```
*Sprays the 4th-instar larvae at 90 % efficacy.*

#### NPV2 / NPV3
**What it does:** Apply a nucleopolyhedrosis-virus override, setting four population-model
coefficients (`NPV2` → `B0(9..12)`; `NPV3` → `B0(15..18)`) that raise virus-induced larval
mortality. Blank fields take the standard virus defaults (0.036 / 0.039 / 0.042 / 0.072).
**Parameters:**
- `c1`(1), `c2`(2), `c3`(3), `c4`(4) — the four virus mortality coefficients.
**Example:**
```text
NPV2
```
```yaml
- NPV2: {}
```
*Applies the standard nucleopolyhedrosis-virus mortality override.*

#### REDIST / NOREDIST
**What it does:** Control larval redistribution across the stand. `REDIST` turns it on and sets
its coefficient (`B0(62)`); `NOREDIST` turns it off (coefficient 0).
**Parameters:** (`REDIST`)
- `coeff`(1) — redistribution coefficient (`B0(62)`); nonzero ⇒ redistribution on.
**Example:**
```text
NOREDIST
```
```yaml
- NOREDIST: {}
```
*Disables larval redistribution.*

#### TMPARMS
**What it does:** Sets a single element of the population-model coefficient arrays by (row,
column). Rows 2–12 address `B0`, rows 19–21 address `R0`, rows 22–25 address `B1`; the column
is 1–6. A deep-tuning hook for the integrator.
**Parameters:**
- `row`(1) — coefficient row (2–12 → B0, 19–21 → R0, 22–25 → B1).
- `col`(2) — column 1–6.
- `value`(3) — the coefficient value.
**Example:**
```text
TMPARMS           5.        3.      0.02
```
```yaml
- TMPARMS: { row: 5, col: 3, value: 0.02 }
```
*Overrides one upper-module (B0) coefficient.*

#### PUNCH
**What it does:** Writes what each tussock moth outbreak starts from to a file: the tree classes and the model's parameters. The
unit is that of an `OPEN` card, else the file is `fort.<unit>`. No effect on the projection.
**Parameters:**
- `unit`(1) — output unit number (>0 enables the dump).
**Example:**
```text
PUNCH            30.
```
```yaml
- PUNCH: { unit: 30 }
```
*Dumps the tussock-moth parameters to unit 30.*

#### DATELIST
**What it does:** Requests a date-list report of scheduled outbreaks. Report-only; no state
effect.
**Parameters:** *(none read into model state)*
*Requests the tussock-moth outbreak date-list report.*

#### DEBUG / DEBUTREE
**What it does:** `DEBUG` makes the model write its debug text to the main report (and forces the report level to 2);
`DEBUTREE` adds two lists of the trees of each outbreak to the main report, the foliage biomass of each host and every record after the damage. Neither affects the projection.
**Parameters:** *(none)*
*Enables tussock-moth debug (`DEBUG`) or per-tree debug (`DEBUTREE`) output.*

#### DFTMECHO
**What it does:** Requests the DFTM post-processor output file; the following record names the
file. Recognized (the supplemental record is consumed), no projection effect in FVSjl.
**Parameters:** *(none read into model state — the supplemental record names the output file)*
*Writes the DFTM report to that file as well (no effect on the projection).*

#### END
**What it does:** Closes the `DFTM` block; keyword processing returns to the main stream.
**Parameters:** *(none)*
*Terminates the Douglas-fir-tussock-moth keyword block.*

---

### Mountain pine beetle (MPB)

The mountain pine beetle model (`lpmpb/*.f`) drives lodgepole-pine mortality. Its default path
is the deterministic **Cole (1983) rate-of-loss** epidemic: each cycle in which an outbreak
fires and the stand meets the minimum condition (≥1 LP record, ≥1 TPA of LP ≥4.5″), the model
bins the lodgepole by DBH size class, runs the Cole survival recursion over the outbreak years
(initial mortality by class × a per-class Q survival raised to the running dead count), converts
the class survival into a proportion killed, and raises each lodgepole record's periodic
mortality accordingly. The default deterministic path is validated bit-exact (Float32) against
a relinked oracle. An alternative **population-dynamics** path (`POPDYN`) models beetle
population and tree resistance; the FVS code behind it has faults, and FVSjl follows FVS with those repaired. Many sub-keywords
belong only to the population-dynamics / pheromone-baiting model and have **no effect** on the
default Cole mortality path — those are read (with their trailing data records) and do
nothing there, as in FVS.

#### MPB
**What it does:** Opens the mountain pine beetle block and activates the model for the stand
(`LMPB1`). Every card up to the matching `END` is read as MPB configuration; with no interior
cards the model runs the default Cole rate-of-loss path on its default class mortality/survival
tables (10 size classes, up to 10 outbreak years).
**Parameters:** *(none — a bare block opener; `END` closes the block)*
**Example:**
```text
MPB
MPBSTART       2020.
END
```
```yaml
- mountain_pine_beetle:
    - MPB: {}
    - MPBSTART: { date: 2020 }
    - END: {}
```
*Opens the MPB block and schedules a lodgepole outbreak in 2020.*

#### MPBSTART / MANSTART
**What it does:** Schedule a mountain-pine-beetle outbreak at a date (OPNEW activity 555,
`MPBON=1`); the two spellings are equivalent. When the cycle containing the date arrives and the
stand meets the minimum condition, the outbreak fires deterministically. Repeat the card for
several outbreaks.
**Parameters:**
- `date`(1) — outbreak date: calendar year, cycle (1–40), or `0` (every cycle). Default `1`.
**Example:**
```text
MPBSTART       2015.
```
```yaml
- MPBSTART: { date: 2015 }
```
*Schedules a lodgepole outbreak in the cycle containing 2015.*

#### RANSTART
**What it does:** Stochastic-inclusion outbreak method (`LRANST`): starting at a given date, each
eligible cycle the model computes the stand-outbreak probability (`MPOTPR`, a logistic in the
lodgepole basal-area share and stand relative density, requiring average LP DBH ≥6″, ≥25 % of
BA in LP, ≥20 % of relative density in LP, and ≥40 LP TPA) and draws `MPRANN` against it,
firing when the draw succeeds.
**Parameters:**
- `start_date`(1) — `ISTDT`, start date: ≤40 ⇒ cycle number, >40 ⇒ calendar year. Default `1`.
**Example:**
```text
RANSTART          2.
```
```yaml
- RANSTART: { start_date: 2 }
```
*Begins stochastic outbreak eligibility at cycle 2.*

#### EPIPROB
**What it does:** Overrides the model-computed stand-outbreak probability used by `RANSTART` with
a fixed value (`EPIPRB`, `LEPI`). Values outside 0–1 are ignored.
**Parameters:**
- `probability`(1) — outbreak probability 0.0–1.0. Default `0.5`.
**Example:**
```text
EPIPROB          0.7
```
```yaml
- EPIPROB: { probability: 0.7 }
```
*Fixes the stand outbreak probability at 0.7 for the RANSTART draw.*

#### PRBSCALE
**What it does:** Scales the model-computed stand-outbreak probability (`PRBSCL`) used by the
`RANSTART` draw.
**Parameters:**
- `scale`(1) — probability scaling factor. Default `1.0`.
**Example:**
```text
PRBSCALE         0.8
```
```yaml
- PRBSCALE: { scale: 0.8 }
```
*Scales the computed outbreak probability by 0.8.*

#### RANNSEED
**What it does:** Sets the seed of the MPB model's random-number generator (`MPRANN`, `ORSEED`);
an even seed is bumped to odd. Governs the `RANSTART` inclusion draw (the only stochastic branch
of the default path).
**Parameters:**
- `seed`(1) — RNG seed (forced odd). Default `55329`.
**Example:**
```text
RANNSEED      13579.
```
```yaml
- RANNSEED: { seed: 13579 }
```
*Reseeds the mountain-pine-beetle random stream to 13579.*

#### MAXYEARS
**What it does:** Sets the maximum number of years the Cole epidemic runs in a projection cycle
(`MPMXYR`); the effective outbreak length is the smaller of this and the cycle length, capped at
10. Values outside 1–30 are ignored.
**Parameters:**
- `years`(1) — max outbreak years, 1–30. Default `10`.
**Example:**
```text
MAXYEARS          7.
```
```yaml
- MAXYEARS: { years: 7 }
```
*Runs the Cole epidemic for at most 7 years per cycle.*

#### NUMCLASS
**What it does:** Sets the number of lodgepole DBH size classes the model builds (`NCLASS`).
Values outside 1–30 are ignored. (The Cole tables are 10-class; this sets the requested
resolution.)
**Parameters:**
- `classes`(1) — number of size classes, 1–30. Default `10`.
**Example:**
```text
NUMCLASS         10.
```
```yaml
- NUMCLASS: { classes: 10 }
```
*Builds 10 lodgepole size classes.*

#### INITMORT
**What it does:** Overrides the Cole **initial mortality** by size class (`ZINMOR`, the fraction
of each class killed in the first outbreak year). Fields 1–7 set classes 1–7 on the card; a
trailing record supplies classes 8–10.
**Parameters:**
- `class1`(1), `class2`(2), `class3`(3), `class4`(4), `class5`(5), `class6`(6), `class7`(7) — initial-mortality fraction for size classes 1–7 (classes 8–10 from the following record).
**Example:**
```text
INITMORT          0.        0.     0.004     0.013     0.021     0.035      0.05
```
```yaml
- INITMORT: { class1: 0, class2: 0, class3: 0.004, class4: 0.013, class5: 0.021, class6: 0.035, class7: 0.05 }
```
*Retunes the first-year mortality fractions by lodgepole size class.*

#### QVALUES
**What it does:** Overrides the Cole **Q survival** values by size class (`PRNOIN`, the
per-class survival base raised to the running dead count in the epidemic recursion). Fields 1–7
set classes 1–7; a trailing record supplies classes 8–10.
**Parameters:**
- `class1`(1), `class2`(2), `class3`(3), `class4`(4), `class5`(5), `class6`(6), `class7`(7) — Q survival value for size classes 1–7 (classes 8–10 from the following record).
**Example:**
```text
QVALUES           1.        1.     0.994     0.982     0.965     0.909     0.743
```
```yaml
- QVALUES: { class1: 1, class2: 1, class3: 0.994, class4: 0.982, class5: 0.965, class6: 0.909, class7: 0.743 }
```
*Retunes the per-class Q survival values driving the epidemic recursion.*

#### CURRMORT
**What it does:** Supplies the **current** (already-observed) mortality by size class (`CURRMR`)
and schedules a cycle-1 outbreak, so the first-cycle Cole epidemic starts from the observed
attack rather than the natural initial mortality. Fields 1–7 set classes 1–7; a trailing record
supplies classes 8–10. Sets the current-mortality mode (`LCURMR`).
**Parameters:**
- `class1`(1), `class2`(2), `class3`(3), `class4`(4), `class5`(5), `class6`(6), `class7`(7) — current mortality (trees/ac) for size classes 1–7 (classes 8–10 from the following record).
**Example:**
```text
CURRMORT          0.        0.        1.        2.        3.        1.        0.
```
```yaml
- CURRMORT: { class1: 0, class2: 0, class3: 1, class4: 2, class5: 3, class6: 1, class7: 0 }
```
*Seeds the cycle-1 epidemic with observed current mortality by size class.*

#### INVMORT
**What it does:** Uses **inventoried** attack data from the tree list (`LINVMR`): trees flagged
as successfully attacked (damage agent 2 / severity 3) are summed into the infested count per
size class that seeds the cycle-1 epidemic. On stands without MPB damage codes this contributes
nothing.
**Parameters:** *(none)*
**Example:**
```text
INVMORT
```
```yaml
- INVMORT: {}
```
*Seeds the epidemic from inventoried lodgepole-attack codes in the tree list.*

#### POPDYN / NOPOPDYN
> The FVS population-dynamics code relies on unsaved local variables. FVSjl follows the code with those repaired (docs/patches/insects_mpb_popdyn.patch).

**What it does:** `POPDYN` switches to the beetle **population-dynamics** path (`LPOPDY`, the
`MPBDRV`/`MPGR` tree-resistance epidemic) instead of the default Cole rate-of-loss.
`NOPOPDYN` selects the rate-of-loss path (the default) and optionally the Q-value bounding
method: field 1 ≥1 selects the Bousfield-bounded Q, 0 the simple Q.
**Parameters:** (`NOPOPDYN`)
- `bound_method`(1) — `IBOUSE`: 0 = simple Q (default), ≥1 = Bousfield-bounded Q.
**Example:**
```text
NOPOPDYN          1.
```
```yaml
- NOPOPDYN: { bound_method: 1 }
```
*Runs the Cole rate-of-loss path with the Bousfield-bounded Q survival.*

`POPDYN` also writes the points of its plots to `fort.20`, unless `NOMPBGRF` is given: unformatted records of 11 four-byte reals (day, then the
ten plotted quantities), each between two 4-byte record lengths as gfortran writes them. The file starts again after each printed plot, so it
holds the last epidemic. FVSjl writes it with the main text report only.

#### LATITUDE
**What it does:** Sets the forest latitude (`FORLAT`) used by the population-dynamics
resistance/emergence model. Inert on the default Cole path.
**Parameters:**
- `latitude`(1) — forest latitude, degrees. Default `44.0`.
**Example:**
```text
LATITUDE        47.0
```
```yaml
- LATITUDE: { latitude: 47.0 }
```
*Sets the forest latitude to 47° for the population-dynamics model.*

#### DEBUG / NODEBUG
**What it does:** `DEBUG` makes the MPB model write its debug text to the main report; `NODEBUG` turns it off. Neither
affects the projection.
**Parameters:** *(none)*
*Enables (`DEBUG`) or disables (`NODEBUG`) mountain-pine-beetle debug output.*

#### END
**What it does:** Closes the `MPB` block; keyword processing returns to the main stream.
**Parameters:** *(none)*
*Terminates the mountain-pine-beetle keyword block.*

#### Keywords of the population model of the mountain pine beetle

These cards are read with either mortality model, but only the population model (`POPDYN`) uses them. "Yearly values" means:
(1) number of records that follow, each with eight fields of 10 columns, one value per year of the outbreak, up to 30 years.

| Keyword | Fields and effect |
|---|---|
| `BEETLES` | (1) beetles per acre at the start, default 500. |
| `CRITAD` | (1) beetles per unit of bark surface that kill a tree, default 1.5. |
| `AMP` | (1), (2) by how much a tree that sends out attractant seems larger, default 1200 and 600. |
| `AGGTHRES` | Threshold at which beetles gather: (1) value 1.7, (2) largest 3.0, (3) smallest 1.7, (4) tolerance of the calibration 0.2. |
| `GENOTYPE` | (1) number of genotypes, 1–3, default 2, (2)–(4) feet each can fly, default 3000, 500, 500. |
| `STRONG` | (1) share of beetles in the first, strong genotype, default 0.95. |
| `HABSUIT` | (1) suitability of the habitat, default 1. |
| `STNDSIZE` | (1) size of the stand in acres, default 640. |
| `EMERINC` | (1) number of steps in which beetles emerge, default 10. |
| `BETTER` | (1)–(4) weight of each tree attribute when trees are put into classes, default 1 and 4. |
| `ACTSRF` | Yearly values: bark surface actually killed, for calibration. |
| `AGGPHERM`, `REPPHERM` | Yearly values: multipliers of the population for attracting, repelling pheromones. |
| `PSFOUND`, `PSDBHLIM`, `PSPKILL` | Preventive spraying, yearly values: share of the target surface found and sprayed, smallest DBH treated, share of landing beetles killed. |
| `DCFOUND`, `DCPKILL` | Direct control, yearly values: share of attacked trees sprayed, share of beetles killed. |
| `PARTIAL` | (1) year of the outbreak the inventory was taken in, (2) bark surface of dead lodgepole pine, blank = computed. |
| `MPBGRF` / `NOMPBGRF` | Prints the graphs of the outbreak in the text report (default) / does not. |
| `MPBECHO` | Next record: name of a file for the numbers of the outbreak. |

```text
MPB
POPDYN
BEETLES         1000
AGGPHERM           1
       1.0       1.0       0.7       0.7       0.7       1.0       1.0       1.0
END
```
```yaml
- insects:
    - MPB: {}
    - POPDYN: {}
    - keyword: "BEETLES"
      params: ["1000"]
    - keyword: "AGGPHERM"
      params: ["1"]
    - raw: "       1.0       1.0       0.7       0.7       0.7       1.0       1.0       1.0"
    - END: {}
```
*The population model with 1000 beetles per acre at the start and pheromones in the third to fifth year.*

---

## Western spruce budworm (WSBW)

Defoliation by the budworm lowers the growth of firs, spruces and Douglas-fir, kills trees and tops. You either give the
defoliation (`DEFOL`) or let the population model BUDLITE compute it (`GENDEFOL`). It runs in **BM, CI, EC, EM, SO, TT and BC**.
Elsewhere FVS and FVSjl leave the block unread without a message (each card in it then raises FVS01). FVSjl can run it although
the released FVS programs no longer can; see [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

#### WSBW
**What it does:** Opens the block; `END` closes it. The keywords in between:

| Keyword | Fields and effect |
|---|---|
| `DEFOL` | (1) date, (2) species, 0 = all hosts, (3) part of the crown (tree size and third), 0 = all, defoliation in percent of (4) new, (5) one year old, (6) two years old, (7) older foliage. |
| `SETPRBIO` | Foliage at the start: (1) date, (2) species, (3) part of the crown, share still there of (4) one year old, (5) two years old, (6) older foliage, default 1. |
| `GENDEFOL` | Defoliation comes from BUDLITE. (1) 1 = an outbreak is going on, (2) year in which the last one started, default 1950. |
| `OBSCHED` | When outbreaks come: (1) 1 start drawn from the regional record, end when there is little defoliation left (default); 2 start and end drawn; 3 from year (2) to (3), (4) to (5), (6) to (7); 4 the first from (2), then until the end of the run. |
| `OUTBRLOC` | (1) region of that record: 1 Southwest, 2 Northwest (default), 3 Montana; (2) seed. |
| `WEATHER` | (1) 1 = weather varies at random (default), 2 = averages; (2) unit, default 40; (3) seed; (4) source: 1 stations of the model (default, two more records), 2 a file of your own, 3 daily RAWS data (next records: file name, first and last year); (5) station, default 20; (6) state, default 7. |
| `PARASITE`, `FQUALDEV`, `FQUALWT` | (1) 1 = during an outbreak parasitism rises, larvae take longer, pupae weigh less (default); 2 = it stays the same. |
| `NEMULT` | (1) group of natural enemies 1–4, (2)–(4) multipliers of their effect, default 1. |
| `BWSPRAY` | (1) 1 = in year (2), 2 = when defoliation exceeds (2) percent; (3) stage: 1 fourth, 2 fifth, 3 sixth instar; (4) percent killed; (5) greatest number per outbreak, default 1. |
| `DAMAGE` / `NODAMAGE` | Table of the damage to each tree class / none (default). |
| `PERDAM` / `NOPERDAM` | The same for each cycle / none (default). |
| `BWOUTPUT` | (1)–(7) 1 = write `<stem>_WITHIN.TAB`, `_CANOPY`, `_DEFSUM`, `_PARAMS`, `_ANNUAL`, `_DEFOL`, `_DYNAMICS`. |
| `RECOVERY` | FVS prints "under development". No effect. |
| `TITLE` | Next record: title of the tables, 72 characters. |
| `MGMTID`, `RANNSEED`, `STARTYR`, `OPEN`, `CLOSE`, `COMMENT` | Management id (next record), seed, first year for a run without FVS, files, text up to `END`. |

```text
WSBW
DEFOL           2005         0         0        80        40        20        10
DAMAGE
END
```
```yaml
- keyword: "WSBW"
- keyword: "DEFOL"
  params: ["2005", "0", "0", "80", "40", "20", "10"]
- keyword: "DAMAGE"
- END: {}
```
*In 2005 all hosts lose 80 percent of the new foliage and less of the older. The damage is printed.*

---

## White pine blister rust (BRUST)

The blister rust model follows the cankers on white and sugar pine: new infections from the *Ribes* nearby, growth of the cankers
along branch and stem, topkill and death of the tree. It runs in **CR, IE and SO**. Elsewhere the block is refused (FVS11), as in
FVS. FVSjl can run it although the released FVS programs no longer can; see [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

#### BRUST
**What it does:** Opens the block; `END` closes it. The keywords in between:

| Keyword | Fields and effect |
|---|---|
| `RUSTINDX` | How strong the rust is. (1) rust index, default 0.015; (3) method: 0 the index stays the same (default), 1 computed once from basal area, 2 computed from basal area each cycle, 3 a bell-shaped curve over stand age, 4 a logarithmic curve over stand age. Methods 1 and 2: (4)–(6) shares of the three *Ribes* species, default 0, 0.5, 0.5. Methods 3 and 4 read a record of four values: smallest and largest index, age of the peak, shape; 0 = default. |
| `RIBES` | *Ribes* bushes per acre: (1) date, 0 = now, then old and new number for each of three species: (2), (3) default 0, 0; (4), (5) 200, 75; (6), (7) 200, 75. |
| `STOCK` | Kinds of planting stock: (1) date, 0 = now, (2) species, (3) type 1 wild, 2 F1, 3 F2, 4 GCOP, (4) share of the trees, (5) adjustment of the rust index for them. |
| `DEVFACT` | (1) date, 0 = now, (2) species, (3)–(6) spread of the infection between trees for the stock types 1–4, 0.01 to 6. |
| `GROWRATE` | Canker growth in centimeters per year: (1) species, 0 = all, (2) stock type, 0 = all, (3) on the stem, default 4.5, (4) on branches, default 5.0; 0.1 to 10. |
| `INACT` | (1) date, 0 = now, share of cankers that become inactive each year (2) on branches, default 0.05, (3) on the stem, default 0.01. |
| `PRUNE` | (1) year, default 1, (2) success, default 0.9, (3) 1 = prune infected trees that can be saved, (4) 1 = prune clean trees, (5) not 0 = remove only infected branches, so that the crown base stays. Without (3) and (4) the card is ignored. |
| `PRNSPECS` | Limits for `PRUNE`: (1) date, 0 = now, (2) share of the tree height that may be pruned, default 0.5, (3) greatest height, default 8 ft, (4) smallest distance of a canker from the stem, default 6 in, (5) distance beyond which it is harmless, default 24 in. |
| `EXCISE` | Cuts cankers out of the stem: (1) year, default 1, (2) success, default 0.5. |
| `EXSPECS` | Limits for `EXCISE`: (1) date, 0 = now, (2) smallest DBH, default 3 in, (3) greatest height of the canker, 6 ft, (4) greatest girdling that can still be cut out, 50 percent, (5) girdling that kills the top, 100 percent, (6) smallest height of the canker, 3 in. |
| `CANKDATA` | Canker inventory: (1) unit, default 55; 15 = the data follow in the keyword file, otherwise the next record names the file (blank = `<stem>.can`); (2) 1 = centimeters, otherwise feet and inches; (3) 1 = only the number of cankers is given, the model places them. |
| `CANFMT` | Next record: Fortran format of those data. Default `(I7,1X,I1,1X,F3.0,1X,F5.1,1X,F5.1,1X,F4.0,1X,F4.0)`. |
| `BROUT` | (1) summary table, 0 = off, default on; (2) table by diameter class, default off. |
| `BRTLST`, `BRCLST` | List of trees, list of cankers: (1) cycle, 0 = all, (2) unit, default 56 / 57, (3) any value = the next record names the file, otherwise `<stem>.brt` / `<stem>.brc`. |
| `BRSEED` | (1) seed of the random numbers of the model. |
| `COMMENT` | Text up to `END`, copied into the report. |

```text
BRUST
RUSTINDX       0.010
RIBES              0       0.0       0.0     150.0      50.0     150.0      50.0
PRUNE           2010       0.9         1         1
BROUT              1         1
END
```
```yaml
- keyword: "BRUST"
- keyword: "RUSTINDX"
  params: ["0.010"]
- keyword: "RIBES"
  params: ["0", "0.0", "0.0", "150.0", "50.0", "150.0", "50.0"]
- keyword: "PRUNE"
  params: ["2010", "0.9", "1", "1"]
- keyword: "BROUT"
  params: ["1", "1"]
- END: {}
```
*A site with a moderate rust index and few bushes; in 2010 infected and clean trees are pruned. Both tables are printed.*

---

## Dwarf mistletoe

Dwarf mistletoe (*Arceuthobium*) is an obligate parasitic plant that infects the
crowns of conifers, robbing them of growth and eventually killing heavily
infected trees. FVS rates each tree on the **Hawksworth 6-class Dwarf Mistletoe
Rating (DMR, 0–6)** and applies rating-dependent multipliers to diameter growth,
height growth, and mortality, while the infection spreads and intensifies from
crown to crown over time. The model runs in the 19 western variants, BC and AK included; SN, NE, CS, LS and ON
refuse the block (FVS11), as FVS does. In the 19 variants the ratings of the damage codes in the tree data count even without
this block; `MISTOFF` switches them off. In BC, `NEWSPRED` (in the landscape section below) replaces the spread model by
the spatial one.

#### MISTOE
**What it does:** Opens the block of mistletoe keywords; `END` closes it. In BC it also switches the model on. The
rating of each tree comes from its damage codes (30 any mistletoe, 31 lodgepole pine, 32 western larch, 33 Douglas-fir,
34 ponderosa pine; the severity is the rating 0 to 6).
**Parameters:** *(none — a bare activator; any date field is ignored)*
**Example:**
```text
MISTOE
MISTPRT
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - MISTPRT: {}
    - END: {}
```
*Prints the mistletoe tables.*

#### MISTPRT
**What it does:** Requests the dwarf-mistletoe summary reports — the by-DBH-class
DMR / DMI statistical tables (emitted through the DBS `FVS_DM_*` tables, e.g.
`FVS_DM_Sz_Sum`). Field 1 optionally sets the **minimum DBH** at which a tree is
counted in the DMR/DMI statistics. Setting the global `mistprt_on` flag makes the
report request take effect on any variant that produces the DM tables; the DBH
threshold is stored only for BC.
**Parameters:**
- `min_dbh`(1) — minimum tree DBH (inches) to include in the DMR/DMI statistics;
  values `< 0` are ignored. Default **1.0** (misin.f `DMRMIN`).
**Example:**
```text
MISTOE
MISTPRT          5.0
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - MISTPRT: { min_dbh: 5.0 }
    - END: {}
```
*Prints the DM summary tables, counting only trees ≥ 5″ DBH in the DMR/DMI stats.*

#### DMAUTO
**What it does:** Sets the two decay terms of the NISI double-exponential
**spatial-autocorrelation** kernel — how strongly an infected crown's seed rain
falls off with distance for like-class (`alpha`) versus unlike-class (`beta`)
targets. It only matters when the NISI spatial model is on (`NEWSPRED`). FVS
treats a *positive or missing* value as "unset": a supplied value **> 0** is an
input error that is replaced by the −999 sentinel and left unchanged, so only a
non-positive value actually overrides. Unset terms fall back in DMOPTS to
`alpha = −0.50`, `beta = 0.0`.
**Parameters:**
- `date`(1) — activation date/cycle (cycle number from 1 to 40, else year). Default cycle 1.
- `alpha`(2) — like-class autocorrelation decay (`DMALPHA`). A value **> 0** is
  rejected (→ −999 unset). Unset ⇒ **−0.50**.
- `beta`(3) — unlike-class autocorrelation decay (`DMBETA`). A value **> 0** is
  rejected (→ −999 unset). Unset ⇒ **0.0**.
**Example:**
```text
MISTOE
NEWSPRED
DMAUTO          2000     -0.45     -0.10
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - NEWSPRED: {}
    - DMAUTO: { date: 2000, alpha: -0.45, beta: -0.10 }
    - END: {}
```
*Overrides the NISI spread-kernel decay terms (only negative values are honored).*

#### MISTMULT  *(implemented)*
**What it does:** In stock FVS the mistletoe block (misin.f opt 1) reads a
per-species spread-probability tuning card: `MISTMULT` scales the dwarf-mistletoe
increase/decrease probabilities (`YPLMLT`/`YNGMLT`), applied at mistoe.f:331/359
as `PPLUS·=YPLMLT` / `PMINUS·=YNGMLT`.
- `MISTMULT`: `date`(1), `species`(2, 0 = all hosts), `prob(+)_mult`(3, dflt 1), `prob(−)_mult`(4, dflt 1).

**FVSjl implements this** (`kw_mistmult!`): the two multipliers are stored as
`GrowthMultiplier` kinds `:dm_inc`/`:dm_dec` (date-onward, latest-wins,
species-specific-beats-all — same precedence as MULTS) and threaded into
`cr_mistoe!`/`ie_mistoe!` at the logistic-spread hook. It is RNG-safe (it scales
the probability, never the `rann!` draw), so a `mult=1.0` (or absent) card is
byte-identical. Validated vs the live `FVScr_clean` oracle: `mult=1.0` byte-identical
to baseline, cyc0 DM report bit-exact with the card, and an `inc=2.0` card raises
the DM rating + DM-mortality the same direction as the oracle (cyc1+ magnitude
tracks the pre-existing DM-report AUTOES-regen projection straddle).

#### MISTPINF  *(implemented — misin.f opt 10 → misinf.f MISINF, activity 2006)*
**What it does:** Introduces a forced initial dwarf-mistletoe infection on a
proportion of a species' trees at a chosen rating. Fields: `date`(1, blank ⇒
cycle 1), `species`(2, SPDECD: 0/blank/`ALL` = all host species, else a code /
sequence index), `proportion_to_infect`(3, dflt 0, range 0–1), `dmr_level`(4,
dflt 1, DMR 1–6), `method`(5, dflt 0 — 0 = random, 1 = tallest→shortest, 2 =
shortest→tallest). An out-of-range card is rejected at parse (as in `misin.f`).
**Parsed by `kw_mistpinf!`** into `s.control.mistpinf` (a `ScheduledActivity`,
activity 2006) and applied by **`dm_misinf!`** each cycle its date falls in
(single-cycle, after the spread model — `mistoe.f:517`), setting the tree DMR
(0-trees only) round-robin `1..LEVEL` over the chosen visit order. The random
method draws the separate **MISRAN JRAN LCG** (`misran.f`, seed 123231) — never
the main `rann!` stream, so a stand with **no `MISTPINF` card is byte-identical**.

Validated vs live `FVScr_clean` on the 6-tree CR DM stand: with `LEVEL=1` and a
proportion that saturates the uninfectable trees, the introduction cycle is
**bit-exact** (Mean_DMR / Inf_TPA / Mort_TPA), for all three methods (order is
irrelevant when every infected tree gets DMR 1). **Cornered** (`LEVEL>1` /
partial proportion): FVS round-robins the rating over the *tripled* treelist —
assigning DMR 1,2,3 across one tree's three sub-records — whereas FVSjl carries a
single DMR per central record (the sub-records are materialized later, at
`UPDATE`); the exact `LEVEL>1` rating spread and the random selection for a
partial proportion straddle the oracle (same central-record-DMR / tripling gap
the DM spread report documents), though the direction is correct.

#### MISTPREF  *(implemented — misin.f opt 4 :400-490 → miscpf.f MISCPF, activity 2002)*
**What it does:** Adds a dwarf-mistletoe-rating term to the thinning removal priority. Record 1: `date`(1,
blank ⇒ cycle 1), `species`(2, SPDECD: 0/blank/`ALL` = every species, code or index; a group, a decode
failure or an index > MAXSP ⇒ ERRGRO 4 and the next record is NOT consumed). Record 2 (list-directed): six
preference values for DMR 1..6. **Parsed by `kw_mistpref!`** into `s.control.mistpref`; at each CUTS entry
(cuts.f:423) **`_miscpf!`** folds the due cards into `PRFMST(ISPC,IDMR) = pref·MISFIT(ISPC)` (persistent), and
`_cut_pref_wt` adds `PRFMIS(IS,IDMR)` to WK2 for IDMR > 0 (cuts.f:1080, non-LSPECL thins). Only the 19 mistoe/
variants act; base/exmist.f variants (NE/SN/CS/LS/ON) leave the priority unchanged. Bit-exact vs live IE/UT/WC
(test_thinmist `*_pref_*`).

#### THINMIST  *(implemented — initre.f opt 122 → cuts.f label 450, ICFLAG 13)*
Removes trees by dwarf-mistletoe rating. Fields: `date`(1), `IDMCUT`(2, 0 = every infected record, 1..6 = only
that DMR; < 0 or > 6 ⇒ 0), DBH low (3, dflt 0), DBH high (4, dflt 999; ≤ low ⇒ keyword ignored), efficiency (5,
dflt CUTEFF). `_thin_mist!` = DO 850 LNOCUT (cuts.f:1048-1057: outside [low, high), wrong class, or IDMR = 0) then
PREM = WK4·CUTEFF for every eligible record, DO 1700 removal. Live only where MISGET is real (mistoe/ variants with
MISFLG on); NE/SN/CS/LS/ON link base/exmist.f (IDMR = 0) ⇒ no removal. Bit-exact vs live IE/UT/WC (test_thinmist).

### Growth, mortality and switching mistletoe off

| Keyword | Fields and effect |
|---|---|
| `MISTGMOD`, `MISTHMOD` | (1) date, (2) species, 0 = all. Next record: six values, the share of diameter growth, of height growth, that trees with rating 1 to 6 keep. |
| `MISTMORT` | (1) date, (2) species, (3) multiplier of mistletoe mortality, default 1. |
| `MISTABLE` | (1) date, (2) species: table by diameter class for that species in the text report. |
| `MISTOFF` | The stand is projected without mistletoe. Also needed to switch off the ratings that come from the damage codes of the tree data. |

```text
MISTOE
MISTGMOD        2000        DF
      1.00      0.98      0.97      0.85      0.80      0.52
MISTMORT        2000         0       0.5
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - keyword: "MISTGMOD"
      params: ["2000", "DF"]
    - raw: "      1.00      0.98      0.97      0.85      0.80      0.52"
    - keyword: "MISTMORT"
      params: ["2000", "0", "0.5"]
    - END: {}
```
*Other growth losses for Douglas-fir and half the mistletoe mortality for all species.*

### Keywords of the spatial model (BC)

They need `NEWSPRED`. In the other variants they are unknown words in the block (FVS01).

| Keyword | Fields and effect |
|---|---|
| `DMSED` | (1) seed, 0 = from the clock. |
| `DMCRTHRD` | Five records of three fields (10 columns): how ratings 1 to 5 are divided over the upper, middle and lower third of the crown. Each record must add up to its rating. |
| `DMCLUMP` | (1) date, (2) variance divided by mean of the number of stems per plot: how clumped the trees stand. |
| `DMOPAQ`, `DMOPQMLT` | How much foliage stops seeds: (1) species, (2) relative opacity, default 1; (1) multiplier for all species, default 0.20. |
| `DMKTUNE` | (1) species, (2) rating from which a tree spreads seeds, 0 to 6. |
| `DMSTUNE`, `DMITUNE`, `DMETUNE` | (1) species, (2) multiplier of spread to other trees, of increase within a tree, of both. A blank field 2 is 0. |
| `DMFLOWER` | (1) species, (2) years until a mistletoe plant flowers, default 4. |
| `DMDEATH` | (1) species, (2) yearly death rate of mistletoe plants, default 0.08. |
| `DMCAP` | (1) species, (2) greatest density of infection, default 3. |
| `DMLIGHT` | (1) species. Next records: points of two curves from light (0 to 1) to the share of latent plants that become active, x and y in fields 1 and 2, and of active plants that become latent, fields 3 and 4; at least two points each; ends with `-999`. |
| `DMBCI`, `DMBCA` | Biological control. FVS refuses `DMBCA` (FVS25), so that `DMBCI` (agent, host, three records of effects) has no use; the same in FVSjl. |
| `DMTABLE` | Accepted; nothing in FVS reads it. |

---

## Western Root Disease (RDIN)

The Western Root Disease (WRD) extension models the soil-borne root pathogens —
**annosus (P- and S-type), Armillaria, and Phellinus (laminated) root rot** —
that spread through a stand as expanding **infection centers**. Roots of trees
inside a center become infected; once the modeled proportion of a tree's root
system reaches its species' lethal threshold the tree dies, and the infection
persists in the stumps and root systems to attack the next generation. WRD is
modeled as a **supervisory block**: a header keyword opens it and a run of
sub-keywords configures the disease type, the initial center geometry, the stand
area, the RNG, the default bark-beetle coupling, and the report requests, until
`END` closes the block. The header is **`RDIN`**; `RRIN` belonged to an older model that FVS calls obsolete. FVSjl's WRD
port is oracle-validated bit-exact against the live `FVSkt` binary (RDSUM
summary + per-record mortality WK2 and diameter-growth loss).

#### RDIN
**What it does:** Opens the Western Root Disease keyword block and activates WRD
for the stand (`IROOT = 1`, loads the per-variant host crosswalk `IRTSPC`).
Everything up to the matching `END` is read as WRD configuration. With no
interior keywords the block still activates the extension with all defaults
(random-center placement patched at `END`). This is the WRD analogue of the
`FMIN`/`BMIN` block openers.
**Parameters:** *(none — a bare block opener; `END` closes the block)*
**Example:**
```text
RDIN
RRTYPE             3
RRINIT             0        10        10        20       0.1        10         3
SAREA            100
RRDOUT
BBCLEAR
END
```
```yaml
- root_disease:
    - RDIN: {}
    - RRTYPE: { disease: 3 }
    - RRINIT: { placement: 0, n_centers: 10, inf_tpa: 10, uninf_tpa: 20, root_prop: 0.1, area: 10, disease: 3 }
    - SAREA: { acres: 100 }
    - RRDOUT: {}
    - BBCLEAR: {}
    - END: {}
```
*Runs Armillaria (type 3) on a 100-acre stand seeded with 10 infection centers,
requests the detail output, and clears the default bark beetles.*

#### RRTYPE
**What it does:** Selects the active root-disease type(s) (rdin.f option 42).
Only one disease is modeled at a time, with the single exception of the
**annosus P+S pair (types 1 and 2)** which may run together. The parser scans all
supplied fields for the min/max disease number, clamps them to the valid range
`1…ITOTRR`, and collapses any other multi-type request down to the single
minimum type.
**Parameters:**
- `disease`(1…) — one or more disease-type numbers in successive fields
  (`1` = annosus P, `2` = annosus S, `3` = Armillaria, `4` = Phellinus…). Blank
  ⇒ type 1. Multiple values other than the `{1,2}` annosus pair collapse to the minimum.
**Example:**
```text
RRTYPE             3
```
```yaml
- RRTYPE: { disease: 3 }
```
*Selects Armillaria root rot as the active disease.*

#### RRINIT
**What it does:** Manually seeds the initial infection centers (rdin.f option 5;
`RRMAN = true`). Field 1 chooses placement (`< 1` ⇒ random centers, the common
path; `≥ 1` ⇒ explicit-center geometry, read from following records). Fields 2–6
set the number of centers, the infected and uninfected host TPA inside the
diseased area, the initial root-infection proportion, and the diseased-area
acreage; field 7 optionally overrides the disease type for this init (else
`MINRR`). Center count is capped at 100.
**Parameters:**
- `placement`(1) — `< 1` (or blank) ⇒ **random** center placement (`IPCFLG = 0`);
  `≥ 1` ⇒ explicit-center geometry branch (`IPCFLG = 1`).
- `n_centers`(2) — number of infection centers (`NCENTS`), capped at **100**.
- `inf_tpa`(3) — infected host trees/acre inside the diseased area (`PRKILL`); `< 0` ignored.
- `uninf_tpa`(4) — uninfected host trees/acre inside the diseased area (`PRUN`); `< 0` ignored.
- `root_prop`(5) — initial proportion of roots infected (`RRINCS`), range **0–1**; out-of-range ignored.
- `area`(6) — diseased-area size, acres (`PAREA`). Blank ⇒ patched at `END` to `0.25 × SAREA`.
- `disease`(7) — disease type for this init; blank ⇒ `MINRR` (the `RRTYPE` minimum).
**Example:**
```text
RRINIT             0        10        10        20       0.1        10         3
```
```yaml
- RRINIT: { placement: 0, n_centers: 10, inf_tpa: 10, uninf_tpa: 20, root_prop: 0.1, area: 10, disease: 3 }
```
*Randomly places 10 Armillaria centers on a 10-acre diseased patch with 10
infected + 20 uninfected host TPA and 10 % initial root infection.*

#### SAREA
**What it does:** Sets the total stand area used by the root-disease spatial model
(rdin.f option 10). The center-spread geometry works in a square of side
`DIMEN = √SAREA × 208.7` feet (√acres × feet/chain), so `SAREA` scales the whole
disease landscape. Only a positive value is accepted.
**Parameters:**
- `acres`(1) — stand area, acres (`SAREA`); must be `> 0`. Sets `DIMEN = √SAREA × 208.7`.
**Example:**
```text
SAREA            100
```
```yaml
- SAREA: { acres: 100 }
```
*Sets the root-disease stand area to 100 acres.*

#### RSEED
**What it does:** Reseeds the root-disease Monte-Carlo RNG (rdin.f option 25) so a
spread realization is reproducible. A non-zero value seeds the generator (`DSEED`
→ `RDRANI`); a value of `0` takes a seed from the clock (`GETSED`), so two runs
differ, as in FVS. A blank field changes nothing.
**Parameters:**
- `seed`(1) — RNG seed. Non-zero ⇒ deterministic reseed; `0` ⇒ a seed from the clock; blank ⇒ no change.
**Example:**
```text
RSEED          55329
```
```yaml
- RSEED: { seed: 55329 }
```
*Reseeds the WRD spread RNG for a reproducible realization.*

#### BBCLEAR
**What it does:** Suppresses the model's **default bark-beetle** coupling
(rdin.f option 41): clears the auto-enabled bark-beetle-on-root-disease flag
(`LBBON = false`), so beetle-driven mortality of root-diseased trees is not added
on top of the direct root-disease kill.
**Parameters:** *(none)*
**Example:**
```text
BBCLEAR
```
```yaml
- BBCLEAR: {}
```
*Turns off the default bark beetles that would otherwise attack root-diseased trees.*

#### RRDOUT / RRECHO / SMCOUT / BBOUT  *(report requests)*
**What they do:** Request WRD diagnostic / echo outputs — `RRDOUT` the
root-disease detail output, `RRECHO` the keyword echo, `SMCOUT` the
spore-model-center output, `BBOUT` the bark-beetle output (each on its own
unit). FVSjl writes them too, `RRECHO` and `SMCOUT` to their units (`fort.<n>` or the file an `OPEN` bound).
The other keywords of the block are [below](#further-root-disease-keywords). An unknown word in the block raises FVS01; a block that ends
with neither `RRTREIN` nor `RRINIT` raises FVS04.
**Parameters:** *(the output unit for `RRECHO` / `SMCOUT`)*
**Example:**
```text
RDIN
RRTYPE             3
RRDOUT
END
```
```yaml
- root_disease:
    - RDIN: {}
    - RRTYPE: { disease: 3 }
    - RRDOUT: {}
    - END: {}
```
*Armillaria with the detailed report. The report cards do not change the projection.*

#### END
**What it does:** Closes the `RDIN` block (rdin.f option 9). At close it
patches every not-explicitly-sized diseased area to `0.25 × SAREA` and finalizes
the single-center flag (`LONECT`). Required to terminate the block.
**Parameters:** *(none)*
**Example:**
```text
END
```
```yaml
- END: {}
```
*Ends the root-disease keyword block and applies default patch areas.*

### Further root disease keywords

"Disease" is 1 annosus of pines (P), 2 annosus of firs (S), 3 Armillaria, 4 *Phellinus*; blank = the active ones. In the
metric variant lengths and diameters are in meters and centimeters.

**Infection and death of trees**

| Keyword | Fields and effect |
|---|---|
| `TTDMULT` | Multiplier of the time to death: (1) date, blank = only print the values, (2) disease, (3) species, (4) value. Species 0 = the next record holds one value for each species. |
| `INFMULT` | Probability of infection: fields as in `TTDMULT`. |
| `INFKILL` | Share of the roots that is infected when a tree dies: (1) disease, (2) species, blank = only print, 0 = values on the next record, (3) value. |
| `INFSIMS` | (1) number of simulations of the infection inside centers, default 1, (2) any value = report, (3) its unit. |
| `RRMINK` | (1)–(4) smallest number of years in which each disease kills a tree, default 0. |
| `RRHOSTS` | (1) species, 0 = values on the next record, (2) annosus type of the species: 0 no host, 1 P, 2 S. |
| `SDIRMULT` | Root radius depends on density: (1) SDI at which the multiplier is 1, default 369, (2) slope, default −0.0033. |

**Centers and their spread**

| Keyword | Fields and effect |
|---|---|
| `SPREAD` | (1) date, (2) 0 fixed rates, 1 computed each cycle, 2 computed and averaged, (3), (4) fixed rates in feet per year, (5) number of simulations, (6) disease. |
| `TDISTN` | (1) year in which the pattern changes to the other one, (2) trees stand 0 at random (default), 1 in a lattice, (3) spread around the lattice points, default 1. |
| `RRJUMP` | (1)–(4) by how many root radii the centers of each disease grow after a cut, default 0, 0, 1, 0. |
| `PLREAD` | (1) disease. Next records: numbers of the sample points inside centers, ended by `-999`. |
| `PLOTINF` | (1) disease. Next records: number of a sample point (4 columns), share of its trees infected (5 columns). |
| `RRTREIN` | The start of the disease is taken from the damage codes of the tree data instead of `RRINIT`. |
| `CARRY` | Accepted; FVS does not use it. |

**Stumps and dead roots**

| Keyword | Fields and effect |
|---|---|
| `STREAD` | One group of old stumps per card: (1) species, (2) size class, (3) number, (4) disease, (5) years since death. |
| `TIMEDEAD` | (1)–(5) years since death of dead trees in the inventory, for DBH up to 12, 24, 48, 100 and above, default 5, 10, 15, 15, 15. |
| `INFCOLO` | Share of the roots that the disease takes over after death: (1) species, blank = only print, 0 = values on the next record, (2) value, (3) disease. |
| `INOCSPAN` | (1)–(4) shortest life of the disease in dead roots, in years. |
| `INOCLIFE` | Decay of dead roots: (1) slope and (2) intercept, (3), (4) the radius at which it stops, (5), (6) years before it starts, (7) disease. |
| `PSTUMP` | Pushes stumps out: (1) date, (2) share removed, default 1, (3) smallest diameter, default 0. |
| `BORATE` | Borax on fresh stumps, annosus only: (1) date, (2) share protected, default 0.95, (3) smallest diameter. |
| `SPORE` | New annosus centers from stumps: (1) date, (2) share of stumps, default 0.1, (3) smallest diameter, 14, (4) multiplier of the time to death, 3, (5) of the probability of infection, (6) disease. |

**Bark beetles that follow the disease**

| Keyword | Fields and effect |
|---|---|
| `BBTYPE1` | Attack when many trees are large: (1) date, (2) species, (3) smallest DBH, default 8, (4) smallest number of trees per acre, 150, (5) mortality, 0.1, (6) 1 = only one outbreak. |
| `BBTYPE2` | After windthrow: the same fields; defaults 0, 10, 0.88. |
| `BBTYPE3` | On infected trees: (1)–(4) the same, defaults 10 and 10, (5) smallest share of roots infected, 0.3, (6) 1 = only one outbreak, (7) mortality, 0.88. |
| `BBTYPE4` | Fields of `BBTYPE3`, defaults 4, 1, 0.4, 0.75. Next record, three fields of 10 columns: mortality of trees without infection inside centers 0.3, at their edge 0.15, outside 0.01. |
| `DNSCALC` | Density in `BBTYPE1`: (1) not 0 = stand density index instead of trees per acre, (2) 1 = only outside centers, (3) 1 = with standing dead trees, (4) slope, −2.5 to −0.5, default −1.605. |

**Other**

| Keyword | Fields and effect |
|---|---|
| `WINDTHR` | Windthrow inside and outside centers: (1) date, (2) share of the stems thrown, (3) smallest number of stems per acre for which it happens. |
| `RRCOMP` | (1) number of records that may stand for the trees inside centers, 1 to 400, default 400. |
| `OPEN` | Connects a file to a unit, as in the main keywords. |
| `COMMENT` | Text up to `END`. |

```text
RDIN
RRTYPE             3
RRINIT             0        10        10        20       0.1        10         3
SPREAD             1         0       0.0       1.5                             3
PSTUMP          2010       0.9      10.0
BBTYPE3         2005        DF
END
```
```yaml
- root_disease:
    - RDIN: {}
    - RRTYPE: { disease: 3 }
    - raw: "RRINIT             0        10        10        20       0.1        10         3"
    - raw: "SPREAD             1         0       0.0       1.5                             3"
    - raw: "PSTUMP          2010       0.9      10.0"
    - raw: "BBTYPE3         2005        DF"
    - END: {}
```
*Armillaria that spreads at a fixed rate; 90 percent of the stumps of 10 inches and more are pushed out in 2010, and beetles may attack infected
Douglas-fir in 2005.*

---

## Western pine beetle & landscape (WWPB / NEWSPRED)

The **Westwide Pine Beetle (WWPB)** model is a *landscape* Parallel-Processing
Extension: it runs a bark-beetle **outbreak** — Mountain Pine Beetle, Western
Pine Beetle, and Ips on lodgepole (sp 7) and ponderosa (sp 10) pine — across
**many stands** with spatial location/area data and beetle **dispersal between
stands**, then hands per-record mortality back to each stand's growth. In stock
FVS the outbreak lives entirely in the PPE landscape driver (BMPPIN/BMDRV/BMKILL,
activated by a `DISPERSE` card in the parallel-processing input); the shipped
single-stand programs link the **no-op stub** `exbm.f`. In FVSjl the landscape
model runs from a PPE master keyword file (`ADDSTAND`, `AREALOCS`,
`BMPPIN` … `END`, `PROJECT`; see [Landscape runs](#landscape-runs-ppe-master-keywords)), as in
the historical FVS program that still had it, and in an ordinary keyword file, where the stand
is a landscape of its own ([below](#the-beetle-in-an-ordinary-run)). `NEWSPRED` is unrelated to the beetle — it is the BC dwarf-mistletoe
switch that activates the **NISI** spatial spread-and-intensification model
(the model `DMAUTO`, above, parameterizes); it is grouped here as the other
spatial/landscape flag.

#### BMIN
> Rejected by current FVS (FVS11). FVSjl reads it in AK BC BM CA CI CR EC EM IE KT NC OC OP PN SO TT UT WC WS; CS LS NE ON SN have no lodgepole,
> ponderosa or sugar pine and keep FVS11.

**What it does:** Opens the Westwide Pine Beetle stand-level keyword block
(keywds.f option 126) and marks WWPB active. Its only sub-keywords are the four
output-scheduling cards plus `END`. Each output card schedules a beetle report
(`.bmm`/`.bmt`/`.bmb`/`.bmv`) at a start date with a year window and increment.
The tables are filled when a `BMPPIN` block starts an outbreak (`DISPERSE`): the landscape's,
or in an ordinary run one among the stand's keywords. Without it no beetle runs and no
`.bm*` file is opened.
**Parameters:** *(none — a bare block opener; `END` closes the block)*
| Keyword | File and table |
|---|---|
| `MAINOUT` | `<stem>.bmm` or `FVS_BM_Main`: main numbers of the stand. |
| `TREEOUT` | `<stem>.bmt` or `FVS_BM_Tree`: trees by size class. |
| `BKPOUT` | `<stem>.bmb` or `FVS_BM_BKP`: beetle kill by size class. |
| `VOLOUT` | `<stem>.bmv` or `FVS_BM_Vol`: volume by size class. |

Sub-keywords (`MAINOUT` / `TREEOUT` / `BKPOUT` / `VOLOUT`) each take:
- `date`(1) — start date/cycle (`IDT`), INT-truncated. Default **1**.
- `nyears`(2) — number of years to print (`PRMS(1)`). Default **100**.
- `incr`(3) — year increment (`PRMS(2)`). Default **5**.

where `MAINOUT` = stand main-summary (.bmm), `TREEOUT` = by-size-class tree
detail (.bmt), `BKPOUT` = beetle-killing-potential/brood detail (.bmb), and
`VOLOUT` = volume detail (.bmv).
**Example:**
```text
BMIN
MAINOUT         2000       100         5
TREEOUT
END
```
```yaml
- pine_beetle:
    - BMIN: {}
    - MAINOUT: { date: 2000, nyears: 100, incr: 5 }
    - TREEOUT: {}
    - END: {}
```
*Opens the WWPB block and schedules the main and tree reports.*

#### The beetle in an ordinary run
In FVS the outbreak is described in the landscape's master file. FVSjl also reads these cards among the keywords of a stand, after `STDIDENT`
(or the `DATABASE` block that gives the stand's id) and before `PROCESS`, and runs the stand as a landscape of one. Each growth cycle is a master cycle.

| Card | Needed for |
|---|---|
| `AREALOCS` and its records up to `-999` | The area of the stand; form as in [Landscape runs](#landscape-runs-ppe-master-keywords). The id is that of the stand. Without an area the outbreak is cancelled. |
| `BMPPIN` … `END` | The [options of the model](#keywords-of-the-bmppin-block-landscape-runs): `BMPARM` gives beetle and hosts, `DISPERSE` starts the outbreak. Without `DISPERSE` nothing happens. There can be several blocks. |
| `BMIN` … `END` | The tables. Not needed for the outbreak itself. |

```text
STDIDENT
STAND1                    PINE STAND
...
AREALOCS
STAND1                             0.0     100.0      40.0
-999
BMPPIN
BMPARM            1.                  7.       10.
DISPERSE                   40.
BMOUT
END
BMIN
MAINOUT
END
PROCESS
```
*Mountain pine beetle on lodgepole and ponderosa pine (species 7 and 10 in BM), on 40 acres, for up to 40 years from the first cycle on; the
files `<stem>.bml`, `.bmc` (`BMOUT`) and `.bmm` (`MAINOUT`).* The results are those of a landscape run of the same stand. In a file with several stands each has its own
outbreak and its own cards. The other insect models rest in a cycle in which the beetle runs, as in a landscape run.

#### NEWSPRED
**What it does:** Switches the BC dwarf-mistletoe extension to the **NISI**
(New Interference / spatial Spread-and-Intensification) model (misin.f option 12,
`NEWMOD = true`) — the spatial crown-to-crown seed-dispersal model whose decay
kernel is tuned by `DMAUTO`. It is used **with** `MISTOE`, and (like the other DM
keywords) takes effect only on the BC variant; elsewhere it is recorded as
unrecognized.
**Parameters:** *(none — a bare switch)*
**Example:**
```text
MISTOE
NEWSPRED
DMAUTO          2000     -0.45     -0.10
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - NEWSPRED: {}
    - DMAUTO: { date: 2000, alpha: -0.45, beta: -0.10 }
    - END: {}
```
*Selects the NISI spatial dwarf-mistletoe spread model (BC), tuned by `DMAUTO`.*

# CLIMATE-FVS & COVER extension keywords

> Column convention (fixed-format keyfiles): the keyword name occupies columns 1–10, and
> the numeric fields follow in 10-column groups — **field N = columns 10·N+1 … 10·N+10**
> (field 1 = cols 11–20, field 2 = cols 21–30, …). Both blocks below are **supervisory
> blocks**: an opening card (`CLIMATE` / `COVER`) starts the block, its sub-keyword cards
> follow one per record, and `END` closes it. In the YAML keyfile form each block is a
> single list whose first entry is the block keyword and whose last entry is `END`.

### Keywords of the `BMPPIN` block (landscape runs)

`BMPPIN` … `END` stands in the [master keyword file](#landscape-runs-ppe-master-keywords), after the stands, or in an [ordinary run](#the-beetle-in-an-ordinary-run) among the stand's keywords. "Unit": blank = the records follow
in the keyword file. Lists end with `-999`; lines that start with `*` are skipped. A list of stands holds one stand id per record;
a card with such a list acts on those stands, without it on all. "Rating" is the attractiveness of a stand to beetles.
Beetle species: 1 mountain pine beetle, 2 western pine beetle, 3 *Ips*.

**The outbreak**

| Keyword | Fields and effect |
|---|---|
| `DISPERSE` | Starts the model: (1) first year, (2) greatest number of years, default 50. |
| `BMPARM` | (1) beetle: 1 mountain pine, 2 western pine, 3 *Ips*, 4 both pine beetles (FVS reads outside its arrays there; FVSjl runs them as one population), (2) generations per year, 1 to 5, (3)–(7) host species. |
| `BMHIST` | Trees attacked before the start: (1) unit, (2) beetle. Records: stand id (columns 1-26), size class (31-40), trees per acre (41-50). |
| `BMDAMAGE` | Attacks found in the inventories count, if the inventory is at most (1) years old, default 2. Without the card they do not. |
| `ATTRACT` | (1) beetle, (2) smallest DBH that attracts, (3) multiplier for damaged trees, default 1, (4) factor from the distance unit to miles, (5) weight of the attraction, default 1, (6) greatest flight in miles, default 15. |
| `REPRODN` | (1) beetle, (2) DBH at which a tree gives as many beetles as attacked it, default 6, (3) greatest increase, 4, (4) DBH from which it applies, 36. |
| `BKPKILL` | Bad years for the beetles: (1) date, (2) years, default 1, (3) beetle, (4) their reproduction then, default 0.35 (*Ips* 0.035), (5) that of *Ips* when all beetles are named, 0.035. |
| `BMFDBK` | The outbreak dampens itself once the mean beetle kill of the landscape exceeds (1), default 50. |
| `RVDENSE` | The rating does not depend on stand density. |
| `IPSDV` | *Ips* weaken trees for the main beetle: (1) smallest and (2) largest DBH, (3) generations, (4) share that breeds in slash. |
| `NONSTOCK` | (1) unit. List of stands without trees. |
| `RANNSEED` | (1) seed. |

**Weather, disturbance and other causes of death.** Those with (2) years act for that many years, default 20.

| Keyword | Fields and effect |
|---|---|
| `VARYRAIN` | (1) date, (2) 0 = random drought, −1 = off, else a fixed change, (3) standard deviation, default 3, or the change, (4)–(7) effect of DBH 0, elevation 0, density −1, other 0. |
| `WETSCORE` | (1) unit. Records: stand id, moisture score (31-40). |
| `LIGHTN` | (1) date, (2) strikes per acre and year, default 0.002. |
| `QWINDTH` | Windthrow: (1) date, (2) years, (3) smallest height, 8 ft, (4) smallest number of stems, 1, (5) share thrown, 0.4. FVS does not store field 5; FVSjl neither. |
| `QFIRE` | (1) date, (2) years, (3) strength 1 to 4, default 3. |
| `QDEFOL` | Defoliators: (1) date, (2) years, (3) mortality, 0.25, (4) smallest DBH, 8, (5) largest DBH, 30. |
| `QRROT`, `QSRUST` | Root rot, stem rust: (1) yearly spread, 0 to 1. |
| `OTHERBB` | Other bark beetles: (1) date, (2) years, (3) smallest DBH, (4) smallest number of stems, 10, (5) share attacked, 0.75, (6) greatest vigor attacked, 0.7. |
| `QMORT` | Any other cause: (1) date, (2) years, (3) species, (4) smallest and (5) largest DBH, 0 and 100, (6) mortality, 0.5. |

**Management**

| Keyword | Fields and effect |
|---|---|
| `SANITIZE` | Cuts attacked trees: (1) date, (2) unit, (3) smallest DBH, 6, (4) largest, 999, (5) greatest vigor, 0, (6) smallest volume that is worth it, 10, (7) efficiency, 0.95. List of stands. |
| `SALVAGE` | Cuts dead trees: (1) date, (2) unit, (3) smallest DBH, 10, (4) largest, 60, (5) most years dead, 2, (6) smallest volume, 10, (7) efficiency, 0.8. List of stands. |
| `SLASHMGT` | (1) date, (2) unit, share of slash removed (3) below 3 inches, 0, (4) above, 0.8. List of stands. |
| `RPHERO`, `APHERO` | Repelling, attracting pheromone: (1) date, (2) unit, (3) efficiency in percent, 75. List of stands. |
| `SPRAY` | (1) date, (2) unit, (3) share protected. List of stands. |

**Around the landscape**

| Keyword | Fields and effect |
|---|---|
| `OWTYPE` | (1) 0 = there is nothing outside, (2) outside follows the average of the landscape, −1 = stays constant, (3) percent without trees. |
| `OWVALUES` | (1) date, (2) beetle kill, (3) host basal area, (4) basal area and (5) density of damaged trees, (6) total basal area, (7) vigor; −1 = the average. |
| `OWIPSDV` | The same for *Ips*: (1) date, (2) beetle kill, (3) basal area, (4), (5) damaged trees. |

**Output**

| Keyword | Fields and effect |
|---|---|
| `BMOUT` | (1) blank or 0 = file `<stem>.bmc`, one line per stand and year; (2) the same for `<stem>.bml`, the landscape. |
| `BMTOTALS` | Read as `BMOUT`. |
| `NOTOTAL` | No tables of the landscape. |
| `BMDETAIL`, `BMDVOUT` | Obsolete; FVS prints a message. |
| `DEBUG` / `NODEBUG`, `COMMENT` | Debug output, text up to `END`. |

---

## FVS-Climate (CLIMATE)

**Climate-FVS** feeds a stand's projected climate into the growth engine. From a table of
per-year, per-attribute climate *scores* (a scenario such as `CGCM3_A2`, one row per
calendar year, one column per climate attribute — read via `CLIMDATA`), the model derives
time-varying multipliers that scale the ordinary FVS predictions. The block's sub-keywords
let you *also* impose those multipliers directly, per species and per cycle:
`GROWMULT` scales diameter/height growth, `MORTMULT` scales background mortality rate,
`MXDENMLT` scales the stand's maximum-density (SDImax/BAMAX) ceiling that drives
density-dependent mortality, and `AUTOESTB` turns on climate-driven automatic
establishment (spontaneous ingrowth when the stand falls below a stocking threshold).
In FVSjl the CLIMATE parser (`kw_climate!`, clim/base/clin.f) parses the scenario table
into `s.climate` (a `ClimateState`, active only when the data block has ≥1 attribute and
≥1 year) and records the scheduled multiplier/establishment events; `CLIMREPT` asks for
the text report only. The block is inert (no `s.climate`) if no
stand-matching `CLIMDATA` block is read.

The opening `CLIMATE` card itself takes **no fields** — it only opens the block. FVSjl
reads sub-keyword cards until `END` (or EOF).

#### CLIMATE
**What it does:** Opens the Climate-FVS block and reads sub-keyword cards (`CLIMDATA`,
`GROWMULT`, `MORTMULT`, `MXDENMLT`, `AUTOESTB`, `CLIMREPT`, `SETATTR`) until `END`. The
opening card carries no parameters; all climate configuration is on the cards inside the
block. The block only takes effect for a stand once a stand-matching `CLIMDATA` block has
supplied at least one attribute-year of scores.
**Parameters:** *(none on the opening card)*
**Example:**
```text
CLIMATE
CLIMDATA
CGCM3_A2
*
STAND_CN,CGCM3_A2,2020,DDGDD,MAT
0602010101,CGCM3_A2,2020,1234.0,7.1
0602010101,CGCM3_A2,2030,1290.0,7.6
-999
GROWMULT          2.        DF       1.1
END
```
```yaml
- climate:
    - CLIMATE: {}
    - CLIMDATA:
        scenario: "CGCM3_A2"
        source: "*"                      # inline rows follow; "-999" ends them
    - raw: "STAND_CN,CGCM3_A2,2020,DDGDD,MAT"     # attribute-header row, then data rows
    - raw: "0602010101,CGCM3_A2,2020,1234.0,7.1"
    - raw: "0602010101,CGCM3_A2,2030,1290.0,7.6"
    - raw: "-999"
    - GROWMULT: { cycle: 2, species: "DF", value: 1.1 }
    - END: {}
```
*Activates Climate-FVS for the stand with an inline two-year scenario table and boosts Douglas-fir growth 10 % from cycle 2 on.*

#### CLIMDATA
**What it does:** Supplies the climate **attribute-score table** that drives the whole
extension. FVSjl reads two raw lines after the keyword — the **scenario name** (line 1,
e.g. `CGCM3_A2`) and a **source** (line 2): a literal `*` means the score rows follow
inline (terminated by a `-999` line), otherwise it is a CSV **filename** resolved relative
to the run directory. Each data row is `STAND_CN, scenario, year, <attr1>, <attr2>, …`;
the first data row's header names the attributes. Only rows matching this stand's ID and
this scenario are kept; the surrounding quotes on quoted CSV fields are stripped. A block
whose year count exceeds the model maximum (`MXCLYEARS`) is rejected (treated as no data).
The last stand-matching, non-empty block wins.
**Parameters:** *(read as free-form records, not fixed columns)*
- *line 1* — scenario name (matched against column 2 of the data rows).
- *line 2* — `*` for inline data (ended by a `-999` line) **or** a CSV filename.
- *data rows* — `STAND_CN, scenario, year, attr…`; first row's trailing labels name the climate attributes; only this stand + scenario rows are retained.
**Example:**
```text
CLIMDATA
RCP85
climate_scores.csv
```
```yaml
- climate:
    - CLIMDATA: { scenario: "RCP85", source: "climate_scores.csv" }
```
*Loads climate scores for scenario RCP85 for this stand from an external CSV, building the attribute-year matrix that Climate-FVS scales growth/mortality/max-density by.*

#### GROWMULT
**What it does:** Applies a **climate-caused growth multiplier** to a species (or all
species) starting at a cycle (clin.f option 5, activity 2803). The factor multiplies the
species' diameter/height growth. Recorded in FVSjl as a `(cycle, species, value)` event on
`s.climate.grow_events`.
**Parameters:**
- `cycle`(1) — schedule cycle/date; blank ⇒ 1.
- `species`(2) — species: 2-letter alpha code, FIA/numeric index, or `ALL`/`0`/blank = all species (SPDECD-decoded).
- `value`(3) — growth multiplier applied to that species; blank ⇒ **1.0** (no change).
**Example:**
```text
GROWMULT          3.        LP       0.9
```
```yaml
- climate:
    - GROWMULT: { cycle: 3, species: "LP", value: 0.9 }
```
*From cycle 3, scales loblolly-pine growth to 90 % under the climate scenario.*

#### MORTMULT
**What it does:** Applies a **climate-caused mortality multiplier** to a species (or all
species) starting at a cycle (clin.f option 3, activity 2801). `CLMRTMLT1` scales the
viability-driven mortality (SPMORT1/FYRMORT); `CLMRTMLT2` scales the climate transfer-distance
mortality (SPMORT2/DMORT, clmorts.f:223/237). Recorded as a `(cycle, species, CLMRTMLT1, CLMRTMLT2)`
event on `s.climate.mort_events`.
**Parameters:**
- `cycle`(1) — schedule cycle/date; blank ⇒ 1.
- `species`(2) — species (alpha/FIA/numeric) or `ALL`/`0`/blank = all species.
- `value`(3) — first mortality multiplier (`CLMRTMLT1`), on the viability mortality; blank ⇒ **1.0**.
- `value2`(4) — second mortality multiplier (`CLMRTMLT2`), on the transfer-distance DMORT; blank ⇒ **1.0**.
  **Implemented** (both weights parsed and applied): validated vs the live FVSie_clean oracle
  (`FVS_Climate.dClimMort`) — the CLMRTMLT2=2.0 doubling reproduces the oracle bit-exact for the
  deterministic dominant species (2040 DF/LP/PP/WL 0.20628→0.41256), late cycles/minor species
  cornered on the same OLDRN/DGSD growth straddle the `.sum` corners.
**Example:**
```text
MORTMULT          2.        AF       1.5
```
```yaml
- climate:
    - MORTMULT: { cycle: 2, species: "AF", value: 1.5 }
```
*From cycle 2, raises subalpine-fir mortality to 1.5× under the climate scenario.*

#### MXDENMLT
**What it does:** Applies a **climate-caused maximum-density multiplier** starting at a
cycle (clin.f option 6, activity 2804). It scales the stand's maximum-density ceiling
(`CLMXDENMULT` — the SDImax/BAMAX limit that governs density-dependent mortality), so a
value < 1 makes the stand self-thin at lower density. Recorded as a `(cycle, value)` event
on `s.climate.mxden_events`.
**Parameters:**
- `cycle`(1) — schedule cycle/date; blank ⇒ 1.
- `value`(2) — maximum-density multiplier (`CLMXDENMULT`); blank ⇒ **1.0**.
**Example:**
```text
MXDENMLT          4.      0.85
```
```yaml
- climate:
    - MXDENMLT: { cycle: 4, value: 0.85 }
```
*From cycle 4, lowers the stand's carrying-capacity ceiling to 85 %, so density-dependent mortality kicks in earlier.*

#### AUTOESTB
**What it does:** Turns on **climate-driven automatic establishment** (clin.f option 4,
activity 2802) — the model adds ingrowth on its own when stand stocking is below a
threshold. Recorded as a `(cycle, aestock, aesntrees, nespecies)` event on
`s.climate.autoestb_events`.
**Parameters:**
- `cycle`(1) — schedule cycle/date; blank ⇒ 1.
- `aestock`(2) — stocking threshold, **percent**, below which auto-establishment fires; blank ⇒ **40.0**.
- `aesntrees`(3) — base number of trees/acre to add; blank ⇒ **500.0**.
- `nespecies`(4) — maximum number of species to add; blank ⇒ **4** (stock FVS caps this at the variant `MAXSP`).
**Example:**
```text
AUTOESTB          1.       50.      400.        3.
```
```yaml
- climate:
    - AUTOESTB: { cycle: 1, aestock: 50, aesntrees: 400, nespecies: 3 }
```
*Enables climate auto-establishment from cycle 1: when stocking drops below 50 %, add up to 400 trees/ac across at most 3 species.*

#### CLIMREPT
**What it does:** Requests the Climate-FVS output report (clin.f option 7), printed in
the main text report (`run_keyfile(...; output = :mainout)`); the same data goes to `FVS_Climate` with `CLIMREDB` in a `DATABASE` block.
**Parameters:** *(none)*
```yaml
- climate:
    - CLIMREPT: {}
```
*Asks for the climate report; no effect on the projection.*

#### SETATTR
**What it does:** Replaces the values of one climate attribute for the first four years of the `CLIMDATA` table (clin.f:534-560).
It must follow `CLIMDATA` (else FVS30), and the name must be one of the table's column names (else FVS04).
**Parameters:**
- `attribute`(1) — column name, as in the `CLIMDATA` header.
- `value1`..`value4`(2-5) — the values for the first four climate years. All four are written: a blank field sets 0.
**Example:**
```text
SETATTR           PSME       0.9       0.8       0.5       0.2
```
*Sets the viability of Douglas-fir (`PSME`) in the first four climate years.*

#### END (CLIMATE)
**What it does:** Closes the Climate-FVS block. `END` (or EOF/end-of-keywords) stops
sub-keyword reading; `s.climate` is committed only if a stand-matching `CLIMDATA` produced
a non-empty attribute-year table.
```yaml
    - END: {}
```
*Closes the CLIMATE block.*

---

## Canopy & shrub COVER

The **COVER** extension is a **report-only** understory/canopy model. Given the projected
tree list and stand density it computes and prints, at the end of the projection, a
**CANOPY COVER STATISTICS** table (per-tree crown width → crown area → percent canopy
cover, by height class) plus, when the shrub option is enabled, **SHRUB STATISTICS**, a
**SUMMARY**, and a shrub–small-conifer competition table. It **does not modify** any tree's
DBH/height/growth/mortality and draws **no random numbers**: a run without the `COVER`
keyword is byte-identical, and the only observable effect is the emitted report text
(validated bit-exact for the canopy table against the live FVS oracle). In FVSjl the parser
is `kw_coverin!` (covr/cvin.f); the report is scheduled as activity 900 at the requested
date.

The opening `COVER` card both opens the block **and** schedules the report — field 1 is the
date/cycle to emit it and field 2 is the output unit. Sub-keyword cards (`CANOPY`,
`SHRUBS`, `SHRBLAYR`, `SHRUBHT`, `SHRUBPC`, `SHOWSHRB`, the `NO*OUT` suppressors,
`CVNOHEAD`, `DEBUG`, and a nested `COVER`) follow until `END`.

#### COVER
**What it does:** Opens the COVER block **and** schedules the cover report. Field 1 sets
the date/cycle at which the report fires (activity 900); field 2 sets the data-set
reference number (output unit) for the shrub/cover output. FVSjl marks cover active on the
opening card, so a bare `COVER … END` with no inner cards still emits the canopy report.
The same `COVER` card may also appear **inside** the block to (re)schedule the report.
**Parameters:**
- `date`(1) — date/cycle at which to emit the report (`IDT`); ≤ 0 or blank ⇒ **1**.
- `dsn`(2) — output data-set reference number for shrub/cover output (`JOSHRB`); blank ⇒ leave at default.
**Example:**
```text
COVER         2020.        26.
CANOPY
END
```
```yaml
- cover:
    - COVER: { date: 2020, dsn: 26 }
    - CANOPY: {}
    - END: {}
```
*Schedules the cover report for 2020 to data-set 26 and enables the canopy-cover calculations.*

#### CANOPY
**What it does:** Enables the **canopy model** (cvin.f option 2; one row per cycle, plus a POST-THIN row after a cut): per-tree crown width,
crown shape, and foliage biomass, aggregated into the CANOPY COVER STATISTICS table. Sets
the canopy flag and the foliage-biomass equation option `COVOPT` (default 2 when the card
is present). This is the bit-exact-validated half of COVER.
**Parameters:**
- `covopt`(1) — foliage-biomass equation option; blank ⇒ **2**. `1` = the equations that use tree age, `2` = those that use crown ratio, height and growth (cvcbms.f); both are ported.
**Example:**
```text
CANOPY             2
```
```yaml
- cover:
    - CANOPY: { covopt: 2 }
```
*Turns on canopy crown-width / crown-shape / foliage-biomass calculations for the cover report.*

#### SHRUBS
**What it does:** Enables the **shrub model** (cvin.f option 3) and sets its stand
descriptors: time since disturbance, habitat type, physiographic position, and disturbance
type. These parameterize the understory shrub height/cover predictions that feed the SHRUB
STATISTICS report.
**Parameters:**
- `sage`(1) — time since disturbance, years (`SAGE`); blank ⇒ **−1** (fall back to stand age from STDINFO, else 3 yr).
- `ihtype`(2) — habitat-type code for shrub processing; blank ⇒ **0**.
- `iphys`(3) — physiographic-position code (1 = bottom, 2 = lower slope, 3 = midslope, 4 = upper slope, 5 = ridge); blank ⇒ **2**.
- `idist`(4) — disturbance-type code (1 = none, 2 = mechanical, 3 = burn, 4 = road); blank ⇒ **1**.
**Example:**
```text
SHRUBS           5.        12.        3.        2.
```
```yaml
- cover:
    - SHRUBS: { sage: 5, ihtype: 12, iphys: 3, idist: 2 }
```
*Enables shrub modeling 5 years after a mechanical disturbance on a midslope habitat-type-12 site.*

#### SHRBLAYR
**What it does:** Calibrates the shrub model to **observed shrub layers** (cvin.f option 4):
up to three observed (height, cover) pairs. FVSjl stores the heights/covers, counts the
layers with a non-blank cover, sums the total observed cover, and sorts the layers by
decreasing height. Sets the layer-calibration flags.
**Parameters:**
- `ht1`(1), `pc1`(2) — height (ft) and cover (%) of shrub layer 1.
- `ht2`(3), `pc2`(4) — layer 2 height/cover.
- `ht3`(5), `pc3`(6) — layer 3 height/cover. (Fields 1,3,5 = heights; 2,4,6 = covers; blanks ⇒ 0.)
**Example:**
```text
SHRBLAYR        4.5       40.        2.0       25.
```
```yaml
- cover:
    - SHRBLAYR: { ht1: 4.5, pc1: 40, ht2: 2.0, pc2: 25 }
```
*Calibrates the shrub model to two observed layers: 40 % cover at 4.5 ft and 25 % cover at 2.0 ft.*

#### SHRUBHT
**What it does:** Calibrates **observed shrub heights by species** (cvin.f option 5). Reads
up to 4 following data records, each holding up to 8 `(species-abbrev, height)` pairs in a
`8(A4,F6.1)` layout (10 columns per pair). A `-999` abbreviation ends the data; a blank
abbreviation keeps the species' dummy value; an unrecognized abbreviation is skipped. Sets
the by-species calibration flag.
**Parameters:** *(species/value pairs on the following record(s), fixed 10-column pairs)*
- each pair — 4-char shrub-species abbreviation (from the 31-species SNAME table) + observed height (ft).
**Example:**
```text
SHRUBHT
VASC   1.5XETE   0.8-999
```
```yaml
- cover:
    - SHRUBHT: {}
    - raw: "VASC   1.5XETE   0.8-999"
```
*Calibrates observed heights of grouse whortleberry (1.5 ft) and beargrass (0.8 ft).*

#### SHRUBPC
**What it does:** Calibrates **observed shrub percent-cover by species** (cvin.f option 6).
Same record layout and terminator as `SHRUBHT` (`8(A4,F6.1)`, `-999` ends), but the value
is percent cover. Sets the by-species calibration flag.
**Parameters:** *(species/value pairs on the following record(s))*
- each pair — 4-char shrub-species abbreviation + observed percent cover.
**Example:**
```text
SHRUBPC
VASC  35.0PHMA  20.0-999
```
```yaml
- cover:
    - SHRUBPC: {}
    - raw: "VASC  35.0PHMA  20.0-999"
```
*Calibrates observed cover of grouse whortleberry (35 %) and ninebark (20 %).*

#### SHOWSHRB
**What it does:** Selects up to 6 shrub species for the output report (cvin.f option 13).
The species are listed on the **following** data record (6 fields of 10 columns, name in columns 7-10). The SHRUB
STATISTICS table then gets their cover, height and probability as "user-selected indicator species". An unknown name raises
FVS01.
**Parameters:** *(one following record: up to 6 species abbreviations)*
```yaml
- cover:
    - SHOWSHRB: {}
    - raw: "      VASC      XETE      PHMA"
```
*Adds three indicator species to the shrub table.*

#### NOCOVOUT
**What it does:** Suppresses the **canopy-cover** output section (cvin.f option 8; clears
`lcover`). Compact toggle, no fields.
```yaml
- cover:
    - NOCOVOUT: {}
```
*Omits the canopy-cover table from the cover report.*

#### NOSHBOUT
**What it does:** Suppresses the **shrub** output section (cvin.f option 9; clears
`lshrub`). Compact toggle, no fields.
```yaml
- cover:
    - NOSHBOUT: {}
```
*Omits the shrub-statistics table from the cover report.*

#### NOSUMOUT
**What it does:** Suppresses the **summary** output section (cvin.f option 10; clears
`lcvsum`). Compact toggle, no fields.
```yaml
- cover:
    - NOSUMOUT: {}
```
*Omits the summary table from the cover report.*

#### CVNOHEAD
**What it does:** Also writes the cover data, one line per row and without headings, to the unit in field 1 (cvin.f
option 14, cvnohd.f). A unit that no OPEN card names becomes the file `fort.<unit>`.
```yaml
- cover:
    - CVNOHEAD: {}
```
*Writes the headerless cover lines.*

#### DEBUG
**What it does:** Nothing: FVS prints that COVER no longer processes `DEBUG` (cvin.f option 7). The debug text of the
COVER routines comes from the base `DEBUG` card.
```yaml
- cover:
    - DEBUG: {}
```
*No effect on the projection or the cover tables.*

#### END (COVER)
**What it does:** Closes the COVER block. `END` (or EOF/end-of-keywords) stops sub-keyword
reading; the scheduled report fires at the date on the `COVER` card.
```yaml
    - END: {}
```
*Closes the COVER block.*

> **Block notes.** Both blocks are order-sensitive only in that the opening card must come
> first and `END` last; between them the sub-keyword cards may appear in any order and
> accumulate (e.g. multiple `GROWMULT`/`MORTMULT` cards for different species/cycles, or
> `CANOPY` + `SHRUBS` together). An unrecognized card inside `COVER` is collected as an
> unrecognized keyword; inside `CLIMATE` an unrecognized card is skipped. Neither block
> perturbs growth/mortality RNG state — CLIMATE only when `CLIMDATA` supplies data (its
> multipliers then scale predictions), COVER never (it is report-only).

## Compression & tripling

FVS represents a stand as a list of tree **records**, each carrying a species, diameter, height, and a trees-per-acre (TPA) expansion factor. Two mechanisms manage that list. **Record tripling** splits each record into three — a central record plus a slightly larger and a slightly smaller one, with the TPA divided roughly 0.60/0.25/0.15 — so a single inventory record represents a small spread of diameters. This better captures within-record variance and, crucially, drives the stochastic mortality and diameter-growth serial-correlation machinery in the early cycles. **Compression** goes the other way: when the record list grows too large (from tripling and regeneration), similar records are clustered — via a principal-component score over their attributes — and merged into representative classes to keep the projection fast.

#### COMPRESS
**What it does:** Schedules **tree-record compression** at a given date: the record list is clustered down to a target number of classes to speed the projection, with a fraction of the classes found by simple attribute breaks (Method 1) and the remainder by principal-component splitting (Method 2, `comprs.f`). Similar records are merged into representative classes (species, DBH, height, and TPA-weighted), reducing record count with minimal loss of stand structure. In FVSjl the full IBM-EIGEN PCA clustering algorithm is ported and validated bit-exact against Fortran. Compression also suppresses tripling in the following cycle (the merged records are already the working set).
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
**What it does:** **Disables record tripling** entirely for the stand by setting the tripling-cycle count (`ICL4`) to 0. With tripling off, each inventory record is projected as a single record with no diameter spread, so the deterministic early-cycle variance expansion does not happen. This is used when the input already resolves diameter distribution finely, or to reduce record count and runtime, at the cost of the extra within-record variance tripling would provide. Takes no fields.
**Parameters:** *(none — sets the tripling count `ICL4` to 0)*
**Example:**
```text
NOTRIPLE
```
```yaml
- NOTRIPLE: {}
```
*Turns off record tripling so every tree record is projected as a single record with no diameter spread.*

#### NUMTRIP
**What it does:** Sets **how many early cycles use record tripling** (the `ICL4` count). By default the first 2 cycles triple each record (spreading diameters and driving stochastic mortality); after that, growth switches to the stochastic serial-correlation path with the un-tripled list. `NUMTRIP` overrides that count — e.g. `NUMTRIP 3` extends tripling to the first 3 cycles, `NUMTRIP 0` is equivalent to `NOTRIPLE`. Use it to tune how long the variance-expansion tripling stays active.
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
---

### Notes

- Every keyword's fields, units, defaults, and codes above are taken from the FVSjl keyword
  handlers in `src/engine/keyword_dispatch.jl` — each handler's `# OPTION n — NAME
  (initre.f:…)` comment is the authoritative field-by-field source — cross-checked against the
  FVS Fortran (`initre.f`, `cuts.f`, the `fm*.f` FFE, `volkey.f`/`sdefet.f`/`sdefln.f` volume,
  `esin.f`/`estab.f` establishment, `econ*` economics, `comprs.f`).
- The parameter names (`data/keyword_parameters.csv`) and the section grouping (`_KW_SECTION` in
  `src/io/yaml_keywords.jl`) are the machine-readable source for the YAML form; extend
  them to add named params / a section for more keywords. A keyword without a schema entry
  still round-trips via the positional `keyword:`/`params:` form, and an unrecognized section
  falls into `other`. Where an example uses the positional `keyword:`/`params:` form, that
  keyword has no (or partial) named schema yet — the positional form is exact and lossless.
- The hierarchical grouping is **order-preserving by construction**: the writer emits
  consecutive same-section records as one block and never reorders, so flattening the blocks
  reproduces the exact `.key` keyword sequence. The reader treats section names as labels only
  — list order is authoritative. Both directions are lossless w.r.t. the dispatch-relevant
  record (name, values, presence, field text); the original card's exact column padding is
  not preserved (it carries no meaning the handlers use).
- Keywords accepted but treated as `.sum`-inert no-ops in some variants (certain FFE cards in
  SN — `DROUGHT`/`CANCALC` and the report-only family; the base-model `SALVAGE`;
  certain calibration cards) still parse without error, and are noted inline where relevant.
- Runnable end-to-end examples live in [`../examples/`](../../examples/); the input **structures**
  (both YAML flavors, the tree `.tre`/`.csv`) are in [FORMATS.md](FORMATS.md).

## ORGANON (OC, OP)

In the variants **OC** and **OP** the equations of ORGANON grow the trees of the species it knows; FVS grows the others.
Elsewhere FVS does not know the block.

#### ORGANON
**What it does:** Opens the block; `END` closes it. The keywords in between:

| Keyword | Fields and effect |
|---|---|
| `ORGINFO` | (1) version: 1 southwest Oregon (OC), 2 northwest Oregon, 3 Stand Management Cooperative (OP); (2) 1 = even-aged, default; (3) 1 = mortality obeys the greatest density, default; calibrate (4) heights, (5) crown bases, (6) diameter growth, default 1 = yes. |
| `INPFILE` | Next record: an ORGANON input file (`.INP`) with the stand and the trees. |
| `ORGVOLS` | (1) 1 = volumes by the equations of Oregon State University. |
| `OSUCFVOL` | For these, cubic feet: (1) top diameter of softwoods, 0 in, (2) stump, 0 ft, (3) top diameter of hardwoods, 0 in. |
| `OSUBFVOL` | Board feet: (1) top diameter, 6 in, (2) trim, 8 in, (3) stump, 0 ft, (4) log length, 32 ft, (5) shortest log, 8 ft. |
| `ORGOFF` | FVS grows all trees. |

```text
ORGANON
ORGINFO            1         1         1
ORGVOLS            1
END
```
```yaml
- keyword: "ORGANON"
- keyword: "ORGINFO"
  params: ["1", "1", "1"]
- keyword: "ORGVOLS"
  params: ["1"]
- END: {}
```
*An even-aged stand in southwest Oregon, with ORGANON growth and Oregon State volumes.*

---

## Landscape runs (PPE master keywords)

A landscape run projects many stands together, one *master cycle* at a time, so that they can share a harvest target, act on
the growth of their neighbours, or pass pine beetles on. It is the Parallel Processing Extension that FVS had until 2014.
The keywords stand in a **master keyword file**; between `ADDSTAND` and `PROCESS` it holds the ordinary keywords of one stand.
Run it with `run_landscape(path; variant = …)` or `bin/fvsjl-run.jl --landscape master.key --variant EC`. Only the `.key` form
is read (no YAML). [PPE_PORT.md](../design/PPE_PORT.md) lists what was compared with the program of 2014.

```text
STARTYR         1990
MSTRINT                     10
MSTRCYCS           4
MSPOLICY           1         1
MSPLABEL= ALL
TARGET= 150
PRIORITY= BBA
CREDIT= BBA-ABA
END
ADDSTAND
STDIDENT
STAND1
…keywords of the stand…
IF
SELECTED EQ 1
THEN
THINBBA                   60.0
ENDIF
SPLABEL
ALL
PROCESS
ADDSTAND
…next stand…
PROCESS
PROJECT
YIELDS
STOP
```

*Four master cycles of ten years. In each, stands are cut in the order of their basal area until 150 square feet per acre
(times the stands' weights) are removed.*

"Unit" means a data set reference number, connected to a file by `OPEN`; records without a unit follow in the keyword file. A
number in `(n)` is the field on the card.

**Schedule and stands**

| Keyword | Fields and effect |
|---|---|
| `STARTYR` | (1) first year of the master schedule. Before the first stand. |
| `MSTRCYCS` | (1) number of master cycles, 1 to 40. Before the first stand. |
| `MSTRINT` | (1) master cycle, blank = all; (2) its length in years, default 10. Before the first stand. |
| `ADDSTAND` | (1) number of copies of the stand, each with random numbers of its own. The stand's keywords follow, up to `PROCESS`. |
| `PROJECT` | Projects all stands. After `RESTORE` it continues the paused run. |
| `AUTOID` / `NOAUTOID` | Makes management ids: (1) first number; negative = the first id (4 characters) is on the next record. |
| `TEMPLATE` | The options of the next stand are kept and given to every later stand. |
| `TMPLINIT` | Forgets the template. |
| `LDMGMTID` | (1) unit of records "stand id, new management id (columns 10-13)", ended by `-999`. |
| `NEWEIGHT` | Next record: internal stand number (columns 2-11) and its new branch weight (columns 21-30). |
| `AREALOCS` | (1) unit, (2) factor for x and y, (3) factor for the area. Records: id (1-26), x (29-38), y (39-48), area (49-58); `-999` ends. The area is the weight of the stand. |
| `NEIGHBOR` | (1) unit, (2) factor. Records: id (1-26), id of the neighbour (29-54), length of the common border (55-64). |
| `RDACCESS` | (1) unit, (2) factor. Records: id (1-26), distance to a road (30-39); used as variable `RDACCESS`. |
| `INTERACT` | (1) year whose master cycle is done in two phases, so that stands see each other in the middle of the cycle. |

An event (`IF`/`THEN`) with several alternatives (`ALSOTRY`) splits a stand in a landscape run: each alternative goes on as a stand of
its own, with a share of the weight. Further variables for expressions: `SELECTED`, `BRCHWT`, `STNDAREA`, `RDACCESS`, `STARTYR`,
`STANDWT`, `NODES`.

**Harvest over all stands**

| Keyword | Fields and effect |
|---|---|
| `MSPOLICY` | Opens a policy: (1) number, 1 to 10; (2) any value = report; (3) first value of `OLDTARG`; (4) 1 with policy 1 = stands taken by it are closed to the others; (6) unit of a machine readable report; (7) 1 = the choice is made by outside programs. Then `MSPLABEL=` (stands whose `SPLABEL` holds the label take part), `TARGET=`, `PRIORITY=`, `CREDIT=` with expressions of event monitor variables, and `END`. |
| `EXACT` / `NOTEXACT` | Split the last stand so that the target is met exactly (default) / take whole stands. |
| `CMUNIT` / `NOCMUNIT` | Stands with one management id are chosen together / one by one (default). |
| `MXCLRCUT` | (1) largest contiguous clear cut in acres, default 40. Needs `NEIGHBOR` or places. Turns `EXACT` off. |
| `DEFCCUT` | A stand is clear cut below (1) a top height, default 10 ft, and (2) a density, default 60 trees per acre. |
| `NBDENEFF` | (1) stand size in acres, default 1. Growth then depends on the density of the neighbours (KT, IE, SO, CI, and diameters in BM; no effect elsewhere). Turns `EXACT` off. |

With field 7 = 1, FVSjl writes the fire and stand attributes of every candidate to `PPE_FFESelData.txt`, runs the program `ComputePriority`,
reads priorities from `PPE_FFERdAccess.txt`, writes the choice to `PPE_ActualSelections.txt`, runs `MakeNewActivities` and reads activities
from `PPE_MoreActivities.txt`. Both programs must be on the search path; they run in the folder of the keyword file.

**Reports**

| Keyword | Fields and effect |
|---|---|
| `YIELDS` | Prints the reports that are switched on, for the selected stands. |
| `SUMMARY` / `NOSUM`, `ACTSUM` / `NOACTSUM`, `COMPOSIT` / `NOCOMPOS` | Summary table and activity summary of each stand; table of all selected stands together, weighted by area and branch. |
| `COPYSUM` / `NOCOPSUM`, `COPYCOMP` / `NOCOPCMP` | (1) unit, default 4 = `.sum`: the same tables without headings. |
| `STNDTABS` with `SNDCMP` / `NOSNDCMP`, `SMPTRE` / `NOSMPTRE` | Stand composition and sample tree tables from the history file. |
| `READHIST` | (1) unit: reads the history file of an earlier run for `STNDTABS`. |
| `CVOUTPUT` | Prints the `COVER` reports; (1) to (4) switch canopy cover, shrubs, summary, table without headings: above 0 on, 0 off, blank unchanged; (5) unit of the last. |
| `LABWTS` / `NOLABWTS` | (1) unit: writes labels and weights of the stands. |
| `COMPID`, `LABWTSID` | Next record: 4 characters that name the composite tables, the label records. |
| `SELSTAND`, `SELMGMID`, `SELISN` | Next record: first and last stand id (columns 1-26, 29-54), management id (1-4, 11-14), internal number (1-11, 21-31) to report. |
| `SELSPLAB`, `SELMSPLB` | Next record: labels; only stands with one of them, or of that policy, are reported. |
| `NOSELECT` | Reports all stands again. |
| `BYSTAND`, `BYMGMID`, `BYSPLAB`, `BYMSPLB` / `NOBYGRP` | Groups the output of `YIELDS`, with a composite table for each group. |

**Beetles, budworm**

| Keyword | Fields and effect |
|---|---|
| `BMPPIN` … `END` | The Westwide Pine Beetle for all stands (every variant but CS, LS, NE, ON and SN, which give error 11). The `BMIN` block of a stand gives the tables `.bmm`, `.bmt`, `.bmb`, `.bmv` or the DATABASE tables `PPBMMAIN`, `PPBMTREE`, `PPBMBKP`, `PPBMVOL`. |
| `WSBWALL` | Prints that the option is not available. It never was. |

**The run itself**

| Keyword | Fields and effect |
|---|---|
| `PAUSE` | Saves everything and stops: now, or after master cycle (1). The file is `<stem>.ppe`, in a format of FVSjl. |
| `RESTORE` | Continues from that file. The results are those of a run without a pause. |
| `PPSINIT` | Starts over with no stands and the default options. |
| `OPEN`, `CLOSE`, `REWIND`, `ENDFILE` | (1) unit. |
| `ADDFILE` | (1) unit from which keywords are read next. |
| `SYSTEM` | Next record: a command that is run (`run_landscape(…; system = false)` only notes it). |
| `COMMENT` … `END` | Text. |
| `DEBUG` / `NODEBUG` | (1) unit of the report. Writes the debug text of the landscape routines to the landscape report. |
