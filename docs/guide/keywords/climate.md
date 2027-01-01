# Climate-FVS

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry) · [Metric units in BC and ON](../VARIANTS.md#units-of-the-keyword-cards-in-bc-and-on)

**Climate-FVS** includes the projected climate of a stand in the growth simulation. From a table of
per-year, per-attribute climate *scores* (a scenario such as `CGCM3_A2`, one row per
calendar year, one column per climate attribute — read via `CLIMDATA`), the model derives
time-varying multipliers that scale the ordinary FVS predictions. The block's sub-keywords
*also* allow these multipliers to be set directly, per species and per cycle:
`GROWMULT` scales diameter/height growth, `MORTMULT` scales background mortality rate,
`MXDENMLT` scales the stand's maximum-density (SDImax/BAMAX) ceiling that drives
density-dependent mortality, and `AUTOESTB` turns on climate-driven automatic
establishment (spontaneous ingrowth when the stand falls below a stocking threshold).
`CLIMREPT` requests the text report. The block has no effect if no `CLIMDATA` data for the stand are read.

The opening `CLIMATE` card itself takes **no fields**; it only opens the block. FVSjl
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
The last non-empty block that matches the stand is used.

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
*From cycle 4, lowers the stand's carrying-capacity ceiling to 85 %, so that density-dependent mortality begins earlier.*

#### AUTOESTB
**What it does:** Turns on **climate-driven automatic establishment** (clin.f option 4,
activity 2802) — the model adds ingrowth automatically when stand stocking is below a
threshold. Recorded as a `(cycle, aestock, aesntrees, nespecies)` event on
`s.climate.autoestb_events`.

**Parameters:**

- `cycle`(1) — schedule cycle/date; blank ⇒ 1.
- `aestock`(2) — stocking threshold, **percent**, below which automatic establishment takes place; blank ⇒ **40.0**.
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
*Requests the climate report; no effect on the projection.*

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
