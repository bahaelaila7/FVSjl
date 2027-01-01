# Planting and regeneration

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

## Establishment & regeneration

The Southern (SN) variant, like NE/CS/LS, implements a **partial, keyword-driven** establishment model: FVSjl does not add ingrowth automatically. New trees enter the stand only if they are scheduled explicitly in an **establishment packet**. A packet is the block of cards bracketed by `ESTAB … END`: `ESTAB` opens it and carries the *date of the triggering disturbance* (a harvest, fire, site-prep, etc.); the `PLANT`, `NATURAL`, and `SPROUT` cards inside it each schedule one regeneration activity relative to that disturbance; `END` closes the packet. The bracket matters because the sub-keywords (`PLANT`/`NATURAL`/`SPROUT`/`NOSPROUT`/`TALLY`) are *establishment-extension* keywords read by the ESIN parser only **inside** a packet — a bare `SPROUT` at top level is an "INVALID KEYWORD" in stock FVS (FVSjl still tolerates the standalone `NOSPROUT`/`NOAUTOES` disable forms).

#### ESTAB
**What it does:** Opens an establishment packet and reads cards until `END`. Field 1 is the *date of the disturbance* that this regeneration responds to (`IDSDAT`), which anchors the timing of every `PLANT`/`NATURAL` inside (age/height are grown from it via the ESNUTR/ESSUBH delay-and-generation-time logic). At `END`, FVSjl schedules a `TALLY` establishment trigger (activity 427) at the disturbance date and marks the packet's date sentinel so downstream defaulting applies. The packet is what makes regeneration *conditional on a disturbance year* rather than an independent planting.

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
**What it does:** Schedules a **planting** — an operator-established cohort (`MANAGD`/artificial regeneration) of a chosen species at a given date. FVSjl creates the seedling records at that cycle: it spreads `tpa · survival_pct/100` across the inventory point replicates, drawing an established height per replicate from the species' establishment height-at-age curve (ESSUBH) plus a BACHLO random draw, then derives the DBH. A planted cohort also sets the managed-stand flag that activates the `dg_planted` diameter-growth term. Species must resolve (alpha code like `LP`, an FIA number, or a numeric sequence index) otherwise the card plants no trees and gives no message.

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
**What it does:** Schedules **natural regeneration** — seedlings from seed fall or advance regeneration after the disturbance, as opposed to planting. It uses the identical field layout and creation path as `PLANT`, but does **not** set the managed-stand flag, and its established heights are drawn on the natural-height acceptance window (estab.f) rather than the planted path. It is used to represent expected natural ingrowth of species that were not planted.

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
- `species`(2) — SPDECD selector: `0`/blank = all sprouting species, `−N` = SPGROUP group *N*, `> 0` = a single species; must be a sprouting species, otherwise sprouting is disabled.
- `smult`(3) — sprout-count multiplier applied to the parent; default **1**.
- `hmult`(4) — sprout-height multiplier; default **1**. Keep sprouts well below the height their species can reach: close to it the height curve ends and their diameters become meaningless, as in FVS.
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
**What it does:** Disables stump sprouting (`LSPRUT = false`, esin.f option 27). It is the counterpart to `SPROUT`. FVSjl accepts it both **inside** an `ESTAB` packet (its native ESIN position) and as a standalone top-level card.

**Parameters:** *(none)* — a date field, if present, is ignored.

**Example:**
```text
NOSPROUT
```
```yaml
- regeneration:
    - NOSPROUT: {}
```
*Disables all stump sprouting for the run.*

#### NOAUTOES
**What it does:** Disables **automatic establishment** — the automatic ingrowth and stump sprouting of the model (estab.f `LFLAG`). In FVSjl this clears the same sprouting/auto-establishment flag (`LSPRUT = false`), so no trees are added except those scheduled with `PLANT`/`NATURAL`/`SPROUT`. Note the SN variant is already a *partial, keyword-driven* model with no full automatic ingrowth, so `NOAUTOES` mainly suppresses automatic stump sprouting; the scheduled regeneration in a packet is unaffected.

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

> **Order-significance.** Within a packet the cards apply in the order written, and the bracket is mandatory: `ESTAB` first, then any mix of `PLANT`/`NATURAL`/`SPROUT`/`NOSPROUT`, then `END`. If both `SPROUT` and `NOSPROUT` appear, the **last** one applies. `PLANT`/`NATURAL` cards with the same year accumulate (multiple species/cohorts). A `SPROUT` naming a `−N` group requires that `SPGROUP` group to have been defined earlier in the file.

## Establishment packet — ingrowth, tally & site prep

These are the remaining keywords of an `ESTAB … END` packet (esin.f). Where `ESTAB`/`PLANT`/
`NATURAL`/`SPROUT`/`NOSPROUT` schedule *what* regenerates, these cards control *how* the establishment/AUTOES
model tallies ingrowth, replicates plots, prepares the site, and scales per-species occurrence and height —
plus a few cards that only control what the text report prints. All of them are placed between the `ESTAB` line and its `END`.

#### STOCKADJ
**What it does:** Sets the **stockability adjustment** — a multiplier on the establishment stocking probability. The AUTOES model draws the regeneration of each plot from `PROB1 = logistic(PN + ESB − ESB1) · STOADJ` (estab.f:579), so `STOADJ < 1` reduces the predicted natural regeneration and `STOADJ = 0` cancels it entirely (a `NATURAL` card has the same effect — esin.f:1230 `NATURAL IMPLIES STOCKADJ = 0.0`). The default 1.0 changes nothing.

**Parameters:**

- `date`(1) — the date/cycle the adjustment takes effect (`STOCKADJ <date> <mult>`).
- `mult`(2) — the multiplier. **Blank means 0**, which cancels the predicted natural regeneration. Without the card it is 1.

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
**What it does:** Schedules a **user establishment tally** at a date — a single request to run the establishment model (count/add regeneration) in the cycle containing that date, independent of the automatic disturbance/ingrowth tallies. FVSjl pushes a scheduled activity (code 427) at the date; the tally is carried out within the AUTOES scheduler's staleness window (`KDT+1 − IDSDAT ≤ 20`, esnutr.f). `TALLYONE` (code 428) and `TALLYTWO` (code 429) are the same mechanism keyed to establishment tally #1 vs #2 (a continuation), where `NTALLY = IACTK − 427`.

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
- `disturbance_date`(2) — disturbance date (defaults to the packet `IDSDAT`). If the tally falls more than 20 years after it, no regeneration is added in that cycle, including `PLANT` and `NATURAL`, as in FVS.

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
**What it does:** Schedules establishment **tally #2** (activity 429, `NTALLY = 2` — the continuation tally) at a date, i.e. a follow-up counting pass after `TALLY`/`TALLYONE` that records only the increment over the prior tally. Same field layout as `TALLY`.

**Parameters:**

- `date`(1) — date/cycle of the continuation tally; required.
- `disturbance_date`(2) — disturbance date (defaults to `IDSDAT`). If the tally falls more than 20 years after it, no regeneration is added in that cycle, including `PLANT` and `NATURAL`, as in FVS.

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
**What it does:** Sets the **removal-fraction thresholds** for automatic (AUTOES) tallies after a thinning. When a within-cycle thin removes at least `THRES1` of the stand it triggers a single regeneration tally; a removal reaching `THRES2` triggers a full tally sequence (a heavier disturbance persists into the next cycle). The thresholds determine the harvest intensity above which the model adds regeneration.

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
*Requires ≥ 20 % removal for a single regeneration tally and ≥ 50 % for a full tally sequence.*

#### INGROW
**What it does:** Enables **automatic ingrowth** (`LINGRW = true`) — the model's periodic addition of ingrowth trees on the estab-gap rule. Ingrowth is enabled by default; the keyword is used to enable it again after a `NOINGROW`.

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
*Enables automatic ingrowth again.*

#### NOINGROW
**What it does:** Disables **automatic ingrowth** (`LINGRW = false`), so no periodic ingrowth trees are added — only explicitly scheduled tallies and plantings enter the stand. A `NATURAL` card implies `NOINGROW` (esin.f:1230).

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
**What it does:** Enables **automatic tallies** after thinnings (`LAUTAL = true`) — the AUTOES trigger that runs a regeneration tally whenever a thin removes at least the `THRSHOLD` fraction of the stand. Enabled by default; the counterpart to `NOAUTALY`.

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
**What it does:** Schedules **mechanical site preparation** (activity 493). On the disturbance tally, a fraction of the replicated establishment plots is flagged as mechanically prepped, and each prepped plot draws its regeneration from a site-prep-specific species/advance mix (the per-plot `IPPREP` sampled from the WK6 site-prep RNG vector; estb/esetpr.f + estab.f:373-399). Represents scarification/scalping done to favor regeneration.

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
**What it does:** Sets a per-species **establishment-occupancy multiplier** (`XESMLT`). The advance-regen occupancy each species contributes is `occ = OCURHT · XESMLT · OCURNF`, so `SPECMULT` scales a species' share of the regenerating stand linearly (e.g. ×2 doubles its predicted advance-regen probability). Default 1.0, no change. Scheduled by date (activity 95).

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
**What it does:** Sets a per-species **height adjustment** (`HTADJ`) added to each established tree's height before the `XMIN`/`HHTMAX` clamps (estab.f). Positive values increase and negative values decrease the height of the cohort. Default 0.0, no change. Scheduled by date (activity 442).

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
*Adds 5 ft to the established height of species 3's regeneration.*

#### ADDTREES
**What it does:** Connects regeneration to an **external regeneration-model executable** (esin.f opt 28 → `estb/esaddt.f`, activity `432`). With `method = 1` the NEXT card is a shell command line (`CMDLN`). When the scheduled activity is carried out in the ESNUTR establishment step, FVSjl writes a `.es1` stand-summary file (`<KWDFIL>_<NPLT>_<KDT>_<VARACD>.es1`; stand id, planting year, habitat/slope/aspect/elevation, before/after SDI & BA, per-species regen TPA), runs `CMDLN` (the external model reads the `.es1` and writes a `.es2`), then reads the model's `.es2` **activity block** and schedules each returned activity. A `.es2` is a first line `IKEEP` (1 = keep the file, else delete it after reading), then a block keyed by the stand id of free-format `IACTK IDT NPRMS PRMS…` records ending at an `End` line; `430`/`431` records are treated like `PLANT` and `NATURAL` cards — so the trees are added by scheduled PLANT activities, not by reading tree records. When the external model returns no `.es2` (or an empty block) the card adds nothing. Only `method = 1` is supported (the database methods have no effect in esaddt.f).

**Parameters:**

- `date`(1) — calendar year or cycle number (1 to 40) in which the external model is run (`IDT`); blank ⇒ cycle 1.
- `offset`(2) — planting-year offset `IYR1` added to the cycle-end year to form the `IPYR` written into the `.es1`; default 0.
- `method`(3) — `1` = run an external program (the only supported method; reads the next card as `CMDLN`). Other/blank ⇒ no effect.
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
*Schedules the external regen model to run in 1992; the plantings in the `.es2` file it returns are then carried out.*

#### HABGROUP
**What it does:** Requests a printed listing of the **habitat-type groups** table (esin.f opt 14 → ESMSGS report). It only affects the report: the table is written to the main text report (`run_keyfile(...; output = :mainout)`), and the projection does not change.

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
**What it does:** Controls the **establishment `.out` report** (esin.f opt 6): field 1 is the print flag and field 2 the output unit. It only affects the main text report (`run_keyfile(...; output = :mainout)`).

**Parameters:**

- `print`(1) — output flag (`0` = no output, `1` = normal output); negatives forced to 0.
- `unit`(2) — Fortran output unit (`JOREGT`); the unit of the main report writes the tables there as they are produced.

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
*Requests the regeneration tables; no effect on the projection.*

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
**What it does:** Specifies that per-plot site cards (ID, slope, aspect, habitat, physiography, site preparation) follow, and reads these cards (esin.f option 10 → esplt1/esplt2).

**Parameters:**

- `unit`(1) — input unit to read the plot cards from (`≥ 1`; default: the keyword file).
- *(following records)* — one per plot: `(ID, slope, aspect, habitat, physio, prep)`.

**Example:**
```text
ESTAB         2000.0
PLOTINFO
END
```

> **Order & scope.** All of the above are read only between `ESTAB` and its `END`; cards apply in the order written and of several cards with the same target the **last** one applies (e.g. a later all-species `SPECMULT 0` overwrites an earlier single-species multiplier). An unrecognized keyword in the block raises FVS01; a rejected field raises FVS04. `HABGROUP` and `OUTPUT` only affect the text report.

### Age, budworm, survey and random numbers

| Keyword | Fields and effect |
|---|---|
| `RESETAGE` | (1) date, (2) new stand age, as the [main keyword](run-setup.md#resetage). |
| `BUDWORM` | (1) first and (2) last year of a budworm outbreak, up to 20 cards. The regeneration equations use the number of outbreak years in the five years before the disturbance and since it. |
| `EZCRUISE` | Regeneration is predicted at the time of the disturbance or of the inventory. |
| `ESRANSD` | (1) seed of the random numbers of the establishment model; 0 = from the clock, blank = the original seed. |
