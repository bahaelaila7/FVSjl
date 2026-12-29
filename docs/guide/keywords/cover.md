# Canopy and shrub cover

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

The **COVER** extension is a **report-only** understory/canopy model. Given the projected
tree list and stand density it computes and prints, at the end of the projection, a
**CANOPY COVER STATISTICS** table (per-tree crown width → crown area → percent canopy
cover, by height class) plus, when the shrub option is enabled, **SHRUB STATISTICS**, a
**SUMMARY**, and a shrub–small-conifer competition table. It **does not modify** any tree's
DBH/height/growth/mortality and draws **no random numbers**: a run without the `COVER`
keyword is byte-identical, and the only observable effect is the emitted report text.

The opening `COVER` card both opens the block **and** schedules the report — field 1 is the
date/cycle to emit it and field 2 is the output unit. Sub-keyword cards (`CANOPY`,
`SHRUBS`, `SHRBLAYR`, `SHRUBHT`, `SHRUBPC`, `SHOWSHRB`, the `NO*OUT` suppressors,
`CVNOHEAD`, `DEBUG`, and a nested `COVER`) follow until `END`.

#### COVER
**What it does:** Opens the COVER block **and** schedules the cover report. Field 1 sets
the date/cycle at which the report is written (activity 900); field 2 sets the data-set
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
is present).

**Parameters:**

- `covopt`(1) — foliage-biomass equation option; blank ⇒ **2**. `1` = the equations that use tree age, `2` = those that use crown ratio, height and growth (cvcbms.f).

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
**What it does:** Has no effect: FVS prints that COVER no longer processes `DEBUG` (cvin.f option 7). The debug text of the
COVER routines is requested with the base `DEBUG` card.
```yaml
- cover:
    - DEBUG: {}
```
*No effect on the projection or the cover tables.*

#### END (COVER)
**What it does:** Closes the COVER block. `END` (or EOF/end-of-keywords) stops sub-keyword
reading; the scheduled report is written at the date on the `COVER` card.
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
