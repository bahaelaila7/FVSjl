# Economics

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

All ECON keywords are placed **inside an `ECON … END` block**. They control the discounted cash-flow analysis of a stand's management. The block produces two outputs: `FVS_EconSummary` (the discounted **present net value** and its components) and, for the log-graded revenue units, `FVS_EconHarvestValue` (a per-species, per-DIB-class detail table). A **discount rate** is the annual interest rate used to convert future amounts to present value: a cost or revenue of `amt` occurring `t` years out is worth `amt / (1+rate)^t` now. Present net value (PNV) is discounted revenue minus discounted cost over the horizon (costs booked at the start of each year, revenues at the end). **SEV (soil expectation value / Faustmann land value)** is the present value of an infinite series of identical rotations — `net·(1+rate)^R / ((1+rate)^R − 1)` for rotation length `R` — i.e. the value of the bare land under permanent management of this type.

#### ECON
**What it does:** Opens (and, with its matching `END`, closes) the economic-analysis block. Everything between `ECON` and `END` — `STRTECON`, `ANNUCST`, `HRVVRCST`, `HRVRVN` — is parsed into the stand's `EconState` and marks the analysis active. The block itself takes no fields; it is a delimiter that enables discounting and collects the cost/revenue tables the discounting core (`econ_stand_pnv`) later evaluates. Without it, no economic output is produced.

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
- `compute_sev`(4) — `> 0`: the program computes the SEV. Default: not computed.

**Example:**
```text
STRTECON       2000       4.0
```
```yaml
- raw: "STRTECON       2000       4.0"
```
*Starts the economic analysis in 2000 and discounts all future cash flows at 4% per year.*

#### ANNUCST
**What it does:** Adds a fixed **annual management cost** ($/ac/yr) that accrues every year of the analysis horizon, discounted at the start of each year. Multiple `ANNUCST` cards accumulate (they are summed into a single per-year cost). It represents recurring overhead, such as administration, property tax and road maintenance, as opposed to the per-harvest variable costs from `HRVVRCST`. Default is 0 (no annual cost).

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
**What it does:** Defines a **variable harvest cost by DBH class** — the per-unit cost of cutting trees whose DBH falls in `[dbh_lo, dbh_hi)`. The cost is charged as `amount × volume` for each removed tree, where the volume interpretation depends on the unit code (per tree, per thousand board feet, or per hundred cubic feet). These costs are included in each harvest's undiscounted cost stream (`econ_value_harvest`) and then into PNV. Multiple cards define successive DBH classes (e.g. cheaper per-tree cost for small stems, higher for large); every card applies to all species.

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
**What it does:** Defines **harvest revenue by species and DBH/DIB class** — the per-unit price received for removed trees of a given species (or all species) at or above a diameter. For the per-tree/whole-tree units (1/2/3) the revenue is `amount × volume` and is included in PNV via `FVS_EconSummary`. For the **log-graded units (4/5)** each stem is bucked into logs, and each log is bucketed into the DIB class of its small-end inside-bark diameter and valued at that class's price; these populate the `FVS_EconHarvestValue` detail table and are **report-only** (they are not included in `FVS_EconSummary.Revenue`/PNV). Successive `HRVRVN` cards with the same unit and species define a ladder of DIB classes by their lower bounds (a class's upper bound is the next-larger class's lower bound, or 999.9 for the top class). A species-specific price overrides an `ALL` price for the same class.

**Parameters:**

- `amount`(1) — revenue (price) per unit ($/unit). Required. Default: 0.
- `unit`(2) — unit code: **1** = per tree (TPA); **2** = BF_1000, per thousand board feet of the **whole tree**; **3** = FT3_100, per hundred cubic feet of the **whole tree**; **4** = BF_1000_LOG, per thousand board feet **log-graded** (each stem bucked into logs, valued by log small-end DIB class — Scribner board feet, `FVS_EconHarvestValue`); **5** = FT3_100_LOG, per hundred cubic feet **log-graded** (per-log cubic bucking by DIB class). Units 4/5 are report-only. Default: 0. In CS, LS, NE and SN, unit 3 counts **sawtimber volume only** (cuts.f), so trees below sawtimber size bring no income; price them per tree (unit 1).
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
**What it does:** A **cut modifier** (not a thinning method itself) that adjusts each tree's cut-priority weight during a thinning by its **tree-condition class and special status**. FVS ranks trees for removal by a weight `WK2 = size + species-preference + TCWT·IMC + SPCLWT·ISPECL + point-density terms`; `TCONDMLT` supplies the `TCWT` (management-condition-code multiplier), `SPCLWT` (special-status multiplier), and the optional per-point density weights (basal area, CCF, TPA). A larger weight means the tree is removed earlier, so positive or negative multipliers increase or decrease the removal of trees in certain condition or status classes. All weights default to 0, which leaves only the base size + species-preference ranking (i.e. `TCONDMLT` is without effect until set). The point-density terms are exact for a single point and are relevant only for multi-point, point-density thinning.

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

Costs and revenues can increase or decrease over time. Where "rates" is given below, put `&` in that field; the next record then
holds up to eight pairs of fields of 5 columns: yearly change in percent, number of years.

| Keyword | Fields and effect |
|---|---|
| `ANNURVN` | Yearly revenue: (1) dollars per acre, (2) name, (3) rates. |
| `HRVFXCST` | Fixed cost of each harvest: (1) dollars per acre, (2) name, (3) rates. |
| `PCTFXCST` | The same for each pre-commercial thinning. |
| `PCTVRCST` | Variable cost of pre-commercial thinning: fields of `HRVVRCST` (dollars, unit 1–3, smallest and largest DBH, rates). |
| `PCTSPEC` | Definition of a pre-commercial cut: a cut whose trees have a quadratic mean diameter below (1), or a volume per acre below (3), in the unit (2): 2 thousand board feet, 3 hundred cubic feet. Without this card every cut is a sale. FVS counts no harvest without it; FVSjl has corrected this since version 0.4.4. With `0.1`, `3`, `0.001` FVS counts nearly every cut as well. In the eastern variants the cubic volume is that of sawtimber, so a cut of smaller trees is then pre-commercial. |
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
