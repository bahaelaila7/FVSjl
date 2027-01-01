# Thinning and harvest

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry) · [Metric units in BC and ON](../VARIANTS.md#units-of-the-keyword-cards-in-bc-and-on)

Thinning keywords schedule a **cut** on a given cycle. FVSjl processes them in two passes in each cutting cycle, as in FVS `cuts.f`: first the **modifiers** (`SPECPREF`, `SPLEAVE`/`LEAVESP`, `MINHARV`, `SETPTHIN`, `TCONDMLT`) set the parameters used by the methods, then the **methods** (`THIN*`) remove trees. Same-cycle activities apply in input order.

### Thinning from below and from above

Every removal method works against a **residual target** — the density (basal area, trees/acre, SDI, relative density, or crown cover) that is to *remain* after the cut. The amount to remove is `current stocking − target`. The **direction** decides which trees are taken first to reach that target:

- **From below (low thinning)** — trees are ranked by size and the **smallest-diameter (or shortest) trees are removed first**, working *up* the size distribution until the residual target is met. Silviculturally this imitates natural suppression mortality: it removes the overtopped, small, low-vigor stems and concentrates future growth on the largest dominant/codominant crop trees. It is the usual improvement or tending thinning. Keywords: **THINBBA**, **THINBTA** (and `THINSDI`/`THINCC`/`THINRDEN`/`THINPT` with direction = 1).
- **From above (high/crown thinning)** — trees are ranked by size and the **largest-diameter trees are removed first**, working *down* until the residual is met. This harvests the most valuable large stems immediately (financial maturity, an overstory-removal/shelterwood cut, or a deliberate shift of size/species composition) and releases the smaller trees left behind. Keywords: **THINABA**, **THINATA** (and the index thins with direction = 2).
- **Throughout (proportional)** — direction = 0 on the index thins removes the same *fraction* from every eligible tree, preserving the diameter distribution.

The direction and the target *metric* (BA vs TPA) are part of the keyword **name** for the four density thins (`B`/`A` = below/above; `BA`/`TA` = basal area / trees-per-acre target). The index thins carry direction in a field.

### Common card layout of the `THIN*` keywords

A THIN card is `KEYWORD` in cols 1–8, then up to seven 10-column fields. `year`(1) is always the date (blank ⇒ cycle 1; 1 to 40 = cycle, else calendar year). Fields 2–7 are method parameters, and **the meaning of each field depends on the keyword group**; there are three layouts, and the YAML names of each keyword follow its own:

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
- **cut_efficiency**(3 or 4) — the fraction (0–1) of each **selected** tree's trees-per-acre actually removed (see CUTEFF). Blank ⇒ the global `CUTEFF` default (1.0). Where a residual target binds, the method computes its own efficiency (`remove/stock`) so that the residual is reached exactly; the efficiency *limits* the cut only when there is no target.
- **dbh_min**(4)/**dbh_max**(5) — restrict the cut to a diameter window, inches; `≥ dbh_min` and `< dbh_max`. Default 0 / 999. On a density thin an *explicit* max `≤ dbh_min` (or `≤ 0`) is an empty class ⇒ no cut; on the SDI/CC/RDEN/PT/RDSL thins it is rejected at parse (ERRGRO 4, keyword ignored). Trees outside the window are not affected.
- **species** (SPDECD-decoded, base/spdecd.f: `0`/blank/`ALL` = all, a positive integer = species **sequence index**, an SPGROUP name or `−N` for [SPGROUP](run-setup.md#species-groups) *N*, else the variant's **alpha** code matched on its first two characters — FVS does not decode FIA/PLANTS codes here; an unknown code or an index > MAXSP ⇒ ERRGRO 4 and the keyword is ignored) — only the class-residual and index thins read a species field; the four density thins ignore species selection (use `SPECPREF` to set preferences and `SPLEAVE` to protect species).
- **ht_min/ht_max** (density thins only) — an optional total-height window, feet, applied like the DBH window.

> **Note on `SALVAGE`.** The base-model `SALVAGE` thinning keyword is *abandoned* in FVS (`cuts.f`) and has no effect in FVSjl. The active salvage operation is the **Fire & Fuels (FFE)** `SALVAGE` keyword (removes standing dead / snags) — documented under [Fire & fuels](fire.md).

#### THINBBA
**What it does:** Thins **from below to a residual basal area**. Trees in the (optional) DBH/height window are ranked smallest-diameter-first and whole records are removed (each at `cut_efficiency`) until the stand's live basal area reaches the field-2 target; the last record is cut partially so that the target is reached exactly. This is the standard improvement cut by low thinning to a residual basal area: it removes the suppressed understory and leaves the largest crop trees.

**Parameters:**

- `year`(1) — date; blank ⇒ cycle 1, 1 to 40 = cycle number, else calendar year.
- `residual_basal_area`(2) — target residual BA, ft²/acre. A value ≥ current BA cancels the cut.
- `cut_efficiency`(3) — fraction 0–1 of each selected tree removed; blank ⇒ global CUTEFF (1.0).
- `dbh_min`(4) — smallest DBH eligible to cut, inches (`≥`). Default 0.
- `dbh_max`(5) — largest DBH eligible, inches (`<`); blank/`≤ dbh_min` ⇒ no upper limit.
- `ht_min`(6) — smallest total height eligible, ft (`≥`). Default 0. *(YAML slot `hmin`.)*
- `ht_max`(7) — largest total height eligible, ft (`<`); blank ⇒ no upper limit. *(YAML slot `hmax`.)*

**Example:**
```text
THINBBA         2010       70.
```
```yaml
- THINBBA: { year: 2010, residual_basal_area: 70 }
```
*Thins the stand from below in 2010 down to 70 ft²/acre residual basal area, all species, all sizes.*

#### THINABA
**What it does:** Thins **from above to a residual basal area**. Identical to THINBBA but trees are ranked largest-diameter-first, so the largest stems are harvested until BA reaches the target. Used for overstory removal / harvesting the most valuable large trees while releasing the smaller understory.

**Parameters:**

- `year`(1) — date.
- `residual_basal_area`(2) — target residual BA, ft²/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches (`≥`/`<`); defaults 0 / no limit.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `hmin`/`hmax`)*.

**Example:**
```text
THINABA         2020       40.       1.0       12.
```
```yaml
- THINABA: { year: 2020, residual_basal_area: 40, cut_efficiency: 1.0, dbh_min: 12 }
```
*In 2020 removes the largest trees ≥ 12 in DBH down to a 40 ft²/acre residual — a harvest of the large stems from above.*

#### THINBTA
**What it does:** Thins **from below to a residual trees-per-acre**. Same as THINBBA but the target metric is stem count: smallest trees are removed first until live TPA reaches the field-2 target. The density is controlled by the number of stems rather than by basal area.

**Parameters:**

- `year`(1) — date.
- `residual_tpa`(2) — target residual trees/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `hmin`/`hmax`)*.

**Example:**
```text
THINBTA         2015      300.
```
```yaml
- THINBTA: { year: 2015, residual_tpa: 300 }
```
*Reduces the stand from below in 2015 to 300 trees/acre residual.*

#### THINATA
**What it does:** Thins **from above to a residual trees-per-acre** — largest stems removed first until TPA reaches the target. Used when the largest trees are to be cut and the residual is expressed as a number of stems.

**Parameters:**

- `year`(1) — date.
- `residual_tpa`(2) — target residual trees/acre.
- `cut_efficiency`(3) — fraction 0–1 removed per selected tree; blank ⇒ CUTEFF (1.0).
- `dbh_min`(4) / `dbh_max`(5) — DBH window, inches.
- `ht_min`(6) / `ht_max`(7) — optional height window, ft *(YAML slots `hmin`/`hmax`)*.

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
- `cut_efficiency`(3) — fraction 0–1; blank ⇒ CUTEFF (1.0). Bounds the from-below/above cut; the proportional path computes its own efficiency to reach the target.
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
**What it does:** Thins to a residual **crown/canopy cover percent**. The class metric is crown-cover area (`Σ tpa·CW²`, forest-grown crown widths); the target cover % is converted to an equivalent crown area and trees are removed (proportional/below/above per field 7) until cover reaches the target. A target ≥ 100 % cancels the cut. Used to manage canopy closure / light directly.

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
**What it does:** Removes trees within a **total-height class** down to a residual density. Like THINDBH but the class is bounded by height (fields 2–3) instead of diameter; within that height band it cuts `cut_efficiency` of each eligible record in record order until the residual TPA (field 6) and/or BA (field 7) target is met. It is used to remove a specific height stratum.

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
**What it does:** Thins a diameter distribution to a target **Q-factor** (a De Liocourt reverse-J: each smaller 1-inch-class holds `Q` times the trees of the next-larger class). It back-computes a per-DBH-class residual TPA/BA/SDI from the overall target and the Q ratio, then thins each class to it — shaping an uneven-aged/selection structure rather than a single residual for the stand. This is a **two-record** keyword: the second line is the target-units switch.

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
**What it does:** Removes a proportion of trees within a **DBH class** down to a residual density. Within the diameter window (fields 2–3) and species filter it cuts `cut_efficiency` of each eligible record in record order until the residual TPA (field 6) and/or BA (field 7) is reached; with no residual target it simply removes `cut_efficiency` of every tree in the window. It is the general method for removing a given proportion of a species within a diameter range.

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
**What it does:** A **point-level** thin: each sample point is thinned independently to a residual, in the metric and on the point(s) named by a preceding `SETPTHIN` card this cycle (TPA, BA, SDI, crown cover, or Curtis RD). THINPT itself supplies the residual value, DBH window, and direction; the per-point stocking is scaled by the point count. Used to model treatments applied point-by-point rather than to the whole-stand average. (Requires a same-cycle `SETPTHIN`; without one it has no effect.)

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
**What it does:** Sets the point-thinning **prescription** that a same-cycle `THINPT` reads: which sample point to treat (0 = every point) and which density **metric** the THINPT residual is expressed in. It removes no trees itself; it only sets the parameters of THINPT.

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
*Prepares a point thinning of point 3 in 2020 with a trees-per-acre metric (combined with a THINPT that supplies the residual TPA).*

#### THINAUTO
**What it does:** **Automatic density-triggered** thinning. When the stand's stocking reaches `autmax` % of full/normal stocking (Reineke SDImax basis in SN/NE) the stand is thinned **from below** down to `autmin` % of full stocking; below this value it has no effect. A single card therefore defines a repeated thinning regime based on stocking rather than on a fixed year.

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
**What it does:** A **prescription** thin: it removes exactly the tree records the user **pre-marked** with a cut code in the input tree data (cut code ≥ 2), at `cut_efficiency`, across all species and diameters. It does not use a density rule; the model cuts the stems that were marked in the field.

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
**What it does:** Sets a per-species **removal preference** that affects the order of removal in any thinning: the preference value is added to each tree's cut-priority weight, so a species with a higher value is removed *before* others of the same size. It does not remove trees; it determines *which* species the density thinnings remove first (e.g. pines before oaks). It remains in effect until changed.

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
*From 2010, loblolly pine gets a +5 removal preference, so thinnings remove loblolly pine before trees of the same size of other species.*

#### LEAVESP
**What it does:** Marks a species as **protected (leave)**. A leave species is excluded from *every* thinning: its trees are included neither in the class stocking nor in the removal. `LEAVESP` is an alias of `SPLEAVE`. It is used to exclude a species from harvest entirely (e.g. to protect a hardwood or a rare species while thinning conifers).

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
*Protects every species in [SPGROUP](run-setup.md#species-groups) 2 from thinning starting in 2010.*

#### CUTEFF
**What it does:** Sets the **default cut efficiency** — the proportion of the **selected** trees that a thinning removes when its own `cut_efficiency` field is left blank. "Selected trees" are the stems a thinning rule picked for removal: those inside the DBH/height window and passing the species filter (and not protected by `SPLEAVE`), ranked by the method. An efficiency of 1.0 removes the whole selection to the target; 0.8 represents an operation that removes 80 % of the trees-per-acre of each selected record and leaves 20 %. It also supplies the default proportion for the blank-field forms of THINPRSC/THINAUTO (and TOPKILL/HTGSTOP damage proportions).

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
**What it does:** Sets **minimum-harvest thresholds** for a cut: after a cutting cycle's thins are computed, if the total removal falls **below any** threshold that is set (basal area, total cubic, merch cubic, sawlog cubic, or board feet), the *entire* cut is **canceled** and the stand restored to pre-thin. This represents the minimum volume at which a harvest is economically feasible. Thresholds remain in effect in later cycles; with the default of 0 no threshold applies.

**Parameters:**

- `year`(1) — date the thresholds take effect.
- `ba_min`(2) — minimum removed basal area, ft²/acre.
- `tcf_min`(3) — minimum removed total cubic volume, ft³/acre.
- `cf_min`(4) — minimum removed merchantable cubic volume, ft³/acre.
- `scf_min`(5) — minimum removed sawlog cubic volume, ft³/acre.
- `bf_min`(6) — minimum removed board-foot volume, bd ft/acre.

**BC and ON:** the card has other fields and metric units. In a YAML file the names stand for the fields of this card when the file (`variant:`)
or the call names the variant:

- `year`(1) — date the thresholds take effect.
- `cf_min`(2) — minimum removed merchantable volume, m³/ha.
- `bf_min`(3) — minimum removed net merchantable volume, ft³/acre (ON only; BC has no such volume).
- `ba_min`(4) — minimum removed basal area, m²/ha.
- `tcf_min`(5) — minimum removed total volume, m³/ha.

**Example:**
```text
MINHARV         2010       20.
```
```yaml
- MINHARV: { year: 2010, ba_min: 20 }
```
*From 2010, any scheduled cut that would remove less than 20 ft²/acre of basal area is canceled.*

#### SALVAGE  *(outside `FMIN`: not a keyword)*
**What it does:** Has no effect. FVS removed its base-model `SALVAGE` from the keyword table, so a `SALVAGE` card outside a block raises
error FVS01 and is skipped; FVSjl does the same. To remove dead trees use [`SALVAGE` or `SALVSP` inside `FMIN`](fire.md#salvage-ffe).

**Parameters:** *(none)*

**Example:**
```text
SALVAGE         2010
```
```yaml
- keyword: "SALVAGE"
  params: ["2010"]
```
*Error FVS01, no effect; use the FFE SALVAGE keyword (inside an FMIN block) to salvage dead trees.*

#### YARDLOSS
**What it does:** Models **yarding / logging loss** — a fraction of the harvested volume that is left on site during extraction. It scales the **reported** removed merchantable, sawlog, and board-foot volumes by `(1 − PRLOST)` (total cubic and basal area still reflect the full physical removal), and routes the lost material into the fuel/down-wood pools, split into downed vs standing pieces. It is used to include extraction losses in the reported yields.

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
| `PRUNE` | (1) date, (2) method: 1 to a height of (3) feet, 2 (default) the same but at most the share (4) of the crown, 3 the same but not at all beyond that share, 4 the share (4) of the crown, 5 (3) feet of the crown, 6 and 7 like 2 and 3 with (3) as the length of the crown; (3) feet; (4) share, default 0.5; (5) species, (6) smallest DBH, (7) DBH below which trees are pruned, default 99. Raises the crown base. |
| `THINRDSL` | NE only; elsewhere FVS prints that the keyword is not valid and continues. Thins to a residual relative density of the SILVAH guide. Fields as in [`THINRDEN`](#thinrden): (1) date, (2) residual (required), (3) efficiency, (4) species, (5) smallest and (6) largest DBH, (7) 0 throughout, 1 from below, 2 from above. |
