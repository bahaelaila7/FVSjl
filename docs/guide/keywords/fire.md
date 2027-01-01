# Fire, fuels and snags

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry) · [Metric units in BC and ON](../VARIANTS.md#units-of-the-keyword-cards-in-bc-and-on)

The **Fire and Fuels Extension (FFE)** adds a model of fire, fuels and carbon to the growth simulation. All of its keywords are placed **inside an `FMIN … END` block**: `FMIN` opens the extension and activates it for the stand, the keywords inside the block configure it, and `END` closes the block (as in the `ESTAB … END` regeneration packet). Once active, the FFE tracks, every cycle:

- **Surface fuel loadings** — dead woody debris on the ground, split into **size classes** by piece diameter: **1-hour** (`< ¼″`, the fast-drying fine fuels), **10-hour** (`¼–1″`), **100-hour** (`1–3″`), and **1000-hour** (`> 3″`, further binned 3–6″, 6–12″, 12–20″, 20–35″, 35–50″, `> 50″`), plus the **litter** (freshly-fallen needles/leaves) and **duff** (the decomposed organic layer beneath the litter) pools. Each pool exists in two states: **hard** (sound wood) and **soft** (rotten/decayed wood), which burn and decay differently.
- **Snags** — standing dead trees. The model ages each snag cohort, simulating height loss (**breakage**), decay from hard to soft, and eventual **fall** into the down-wood pools, where it adds to the surface fuels.
- **Fuel dynamics** — fuels are added (tree mortality, crown-lift, litterfall), decayed (a fraction of each decayed pool is converted to duff, the rest is released to the air), moved between pools, and treated (piling, crushing) in annual steps.
- **Fire behavior & effects** — a **scheduled fire** (`SIMFIRE`) or the hypothetical **potential fire** (`POTFIRE`) is run through a **fuel model** (a standard Rothermel fire-spread model that maps the fuel bed to spread rate and intensity) at a given **fuel moisture**, wind, and temperature, yielding a **flame length**, a **scorch height** (how high the crown is heated), fuel **consumption**, and tree **mortality** (larger/thicker-barked trees survive; small and thin-barked trees are killed and become snags).
- **Carbon** — the FFE combines the live biomass, standing/down dead wood, forest floor, and (optionally) removed/released carbon in a per-cycle **Stand Carbon Report**.

**Variant note (SN).** `DROUGHT` is recognized but has no effect in the Southern (SN) variant: drought-year fuel effects apply only to UT, CR and LS. The report keywords (`BURNREPT`, `FUELOUT`, `SNAGSUM`, `MORTREPT`, `FUELREPT`, `DWDVLOUT`, `SOILHEAT`, …) do not change the projection in any variant; their tables are in the main text report (`output = :mainout`) and, where FVS has one, in the database. An unrecognized keyword produces the FVS warning.

### Fire event & behavior

#### FMIN
**What it does:** Opens the Fire and Fuels Extension keyword block and activates the FFE for the stand. Everything up to the matching `END` is read as FFE configuration (the fire event, fuel loadings, snag parameters, and report requests). Without interior keywords the FFE simulates fuel and snag dynamics from the default loadings, but no fire is scheduled. This is the FFE analogue of the `ESTAB` and `ECON` block openers.

**Parameters:** *(none; `END` closes the block)*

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
**What it does:** Schedules a simulated fire and specifies the weather conditions. In the cycle of the fire the FFE applies the fuel model to the fuel bed at the given wind/moisture/temperature to compute flame length, scorch height, fuel consumption, and fire-caused tree mortality (killed trees become snags). Each `SIMFIRE` card is a separate event, so repeating the keyword schedules several fires. A `SIMFIRE` card without fields schedules a fire in cycle 1 (the inventory year).

**Parameters:**

- `date`(1) — calendar year, or a cycle number if `≤ MAXCYC`; blank ⇒ cycle 1.
- `wind`(2) — 20-ft wind speed, mi/hr. Default `20`.
- `moisture_code`(3) — fuel-dryness scenario, `1`=very dry … `4`=very moist. Default `1`. A code outside 1–4 (e.g. `9`) has no effect and leaves the moisture at the last (moderate, model-3) value.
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
**What it does:** Adjusts the fire's computed flame length and the fraction of crown material consumed, so that fire intensity can be adjusted without changing the fuel bed. The flame multiplier scales the modeled flame length (and hence scorch and mortality); the crown-burn fraction sets what proportion of the tree crowns is consumed by the fire.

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
*Explicitly selects the (default) old-FM-logic fire-behavior method, which has no effect in SN.*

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

#### DROUGHT  *(no effect in SN)*
**What it does:** Marks a span of drought years that (in the UT/CR/LS variants) dry the fuel model and raise fire intensity. **Recognized but without effect in SN**: the Southern FFE ("OZ-FFE") does not apply the drought adjustment (`fmvinit.f`: "not used in OZ-FFE"). The keyword is accepted so that SN keyword files containing it can be read.

**Parameters:**

- `year_begin`(1), `year_end`(2) — first/last drought year (`IDRYB`/`IDRYE`). *No effect in SN.*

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
*Declares a 2005–2007 drought; the keyword has no effect in the SN variant.*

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
**What it does:** BC and ON only (elsewhere the keyword is not recognized: FVS01). Uses the crown fire initiation model CFIM for actual and potential fires, in place of the FFE's fireline intensity, flame length and crown fire type. Fuel consumption under 1 inch, of litter and of duff then follows the Canadian buildup index.

**Parameters** (blank ⇒ the default):
- `bulk_density`(1) — duff bulk density, kg/m³ (80). `drought_code`(2) — drought code (300).
- `fuel_density`(3) — kg/m³ (398). `sav_surface`(4) and `sav_canopy`(5) — surface-area-to-volume ratios, 1/m (3092, 5401).
- `particle_diameter`(6) and `particle_length`(7) — canopy fuel particle, m (0.00074, 0.10).

**Notes:** FVS stops at this card unless NOECHO is active, and seeds the model's random integral from the clock; FVSjl does neither (see [FVS_SOURCE_BUGS.md](../../FVS_SOURCE_BUGS.md), CFIM). In ON the setting remains active for the following stands, as in FVS.

**Example:**
```text
FMIN
USECFIM         80.0     300.0
END
```

#### CFIMCALC
**What it does:** Sets the time steps of the CFIM model (USECFIM). Values under 1 become 1.

**Parameters:** `time_step`(1) — seconds (1). `iterations`(2) — number of steps (150). `start`(3) — first distance between fire and canopy particle, m (8).
**Notes:** Without this card BC uses the defaults. In ON no iterations are carried out in this case, so the canopy ignites only when the flame reaches it.

**Example:**
```text
FMIN
USECFIM
CFIMCALC         1.0     150.0       8.0
END
```

### Fuel loadings & dynamics

#### FUELINIT
**What it does:** Sets the stand's initial **hard** (sound) surface-fuel loadings, in tons/acre, by piece-size class — overriding the modeled initial fuel bed. It is used to initialize a stand with a measured or known fuel load. Any field left blank (or `−1`) keeps the model default for that size class; the lumped `< 1″` field is split between the two finest classes unless they are given explicitly.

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
**What it does:** Sets the stand's initial **soft** (rotten/decayed) surface-fuel loadings, in tons/acre, for the nine woody size classes directly (classes 1–9). Soft fuels are the decayed counterpart of the hard pools — they contain more moisture, decay faster and are consumed differently in a fire. Blank/`−1` keeps the model default.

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
*Initializes the four finest soft (rotten) woody-fuel classes with measured loadings.*

#### FUELMODL
**What it does:** Forces the fire to use one or more specified **standard fire-behavior fuel models** (instead of the FFE auto-selecting them from cover type and fuel load). A fuel model is a parameterized fuel bed (loadings, depth, surface-area ratios, moisture of extinction) from which the Rothermel equations compute spread rate and intensity. Up to four models can be combined with weights (normalized to sum 1) to represent a mixed fuel bed. The keyword always reads a **supplemental record** (the next line, two 10-column fields).

**Parameters:**

- `date`(1) — date/cycle; blank ⇒ cycle 1.
- `model1`(2), `weight1`(3), `model2`(4), `weight2`(5), `model3`(6), `weight3`(7) — up to **3** pairs of model number and weight, the supplemental record a fourth; otherwise leave that line blank. If it cannot be read (for example because it contains the next keyword), the card is rejected with error FVS04. The model number is a standard model 1–53; a blank/`≤0` weight defaults to `1`. Weights are normalized to sum 1. No valid model ⇒ auto-selection.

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
**What it does:** Defines a new custom fuel model or alters an existing standard one, so that a site-specific fuel bed can be specified. It starts from a chosen standard model and overrides the fuel loadings, surface-area-to-volume ratios, bed depth, and moisture of extinction. Because a model has many parameters, this keyword reads a **supplemental record** (the next line, seven 10-column fields) for the remaining values. Any parameter left `−1`/blank keeps the base model's value.

**Parameters:**

- `date`(1) — date/cycle.
- `model`(2) — the fuel model number to define/alter.
- `dead_1hr_sav`(3), `dead_10hr_sav`(4), `dead_100hr_sav`(5), `live_sav`(6), `dead_1hr_load`(7) — surface-to-volume ratios and the 1-hr load.
- **supplemental line** (7×`F10`) — dead 10-/100-hr load, live-woody load, bed depth, moisture of extinction, live-herb SAV, live-herb load (`PRMS(7–13)`).
- All overrides: `−1`/blank ⇒ keep the standard model's value.
- Error FVS04, card rejected: unreadable record, no model number or one outside 1–256, a negative surface-to-volume ratio, no fuel at all, depth 0, moisture of extinction above 1.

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
**What it does:** Sets the annual **decay rate** of specific fuel size classes for one fuel decay class (the decay speed of a species group, 1 = slow … 4 = fast). Decay is the fraction of a pool that breaks down each year; the FFE transfers part of it to duff (see `DUFFPROD`) and releases the rest to the air. Setting the decay-class ID to `≥ 5` copies decay-class 4's rates onto **all** classes. Woody/litter rates are capped at 1.0.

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
**What it does:** Scales the total fuel decay rate of every size class by a per-decay-class multiplier, which increases or decreases overall fuel decay without specifying each rate again. One multiplier per decay class (1–4); a blank field leaves that class unchanged. The resulting rates are capped at 1.0.

**Parameters:**

- `class1`(1), `class2`(2), `class3`(3), `class4`(4) — decay-rate multiplier for decay classes 1–4; blank ⇒ unchanged.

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
**What it does:** Assigns a species to a fuel **decay class**, controlling how fast that species' dead wood rots once it becomes surface fuel or a fallen snag. The four decay classes range from slow-decaying (durable species) to fast-decaying. This assigns the debris of each species to the corresponding set of decay rates (`FUELDCAY`/`FUELMULT`).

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
*Assigns loblolly-pine dead wood to decay class 3.*

#### FUELMOVE
**What it does:** Transfers fuel from one size pool to another on a given date — used to model mechanical treatments (chipping, crushing, redistribution) that redistribute the fuel among size classes. The transfer can be an absolute amount or a proportion of the source pool, with a minimum amount to leave in the source and a maximum for the destination.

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
**What it does:** Adjusts the surface-fuel **bed depth** after a fuel treatment (piling, lop-and-scatter, crushing), which changes fire spread and intensity. The depth multiplier can be given directly or looked up from the built-in `DPMULT` table keyed by treatment type and harvest type. A shallower bed (multiplier `< 1`) reduces the spread rate; a deeper, looser bed (`> 1`) increases it.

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
**What it does:** Sets the proportion of each decayed fuel pool that becomes **duff** as it decays; the rest is released to the air. It determines the split between accumulation in the organic layer of the forest floor and carbon loss. Specified per size class of one decay class (ID `≥ 5` copies class-4 values to all). Values are clamped to [0, 1]; the default is 0.02 (2 % to duff).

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
*Transfers 10 % of all decayed woody material in decay class 1 to the duff pool.*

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
**What it does:** Adds user-specified **snags** (standing dead trees) to the stand at the start of the run, in order to represent known standing dead wood that is not part of the tree list. Each card describes one snag cohort by species, size, height at death and current top height (a snag whose current height is below its death height has already broken), age since death, and density. These snags then age, decay, break, and fall through the normal FFE snag dynamics.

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
**What it does:** Sets per-species snag **fall-rate** parameters — how quickly standing dead trees fall and become down wood. `FALLX` scales the rate of falling; `ALLDWN` is the snag age by which the last 5 % have fallen (i.e. essentially all are down). Faster fall shortens the standing-dead phase and adds to the surface fuels earlier.

**Parameters:**

- `species`(1) — species (SPDECD; `0`/blank = all, `−N` = SPGROUP *N*).
- `fallx`(2) — rate-of-fall correction (`FALLX`), clamped `≥ 0.001`.
- `alldwn`(3) — snag age (yr) by which the last 5 % fall (`ALLDWN`), clamped `≥ 0`.

A blank `fallx` or `alldwn` keeps the default of the species.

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
**What it does:** Sets a per-species snag **decay-rate multiplier** (`DECAYX`), controlling how fast a hard snag decays into a soft (rotten) snag. Soft snags fall and break differently and count differently for fuel/carbon. Larger `DECAYX` decays snags faster. Defaults are roughly 0.07/0.21/0.35 across the decay classes. *(In SN snags do not lose height — `HTX = 0` — so only the change from hard to soft depends on `DECAYX`.)*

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
**What it does:** Sets per-species snag **breakage** (height-loss) rates — how a standing dead tree loses its top over time, expressed as the years to lose 50 % of its height and the years to reach 30 % of its original height, separately for hard and soft snags. These are converted to the FFE's `HTX` height-loss coefficients. **By default (empty) `HTX = 0` in SN and NE — snags keep their full height** (no breakage); this keyword enables breakage.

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
**What it does:** Sets the per-species proportion of newly-created snags that start out **soft** (already partly decayed) at the moment of death, rather than hard. Fire-killed or disease-killed trees can enter the snag pool in a decayed state; this fraction is assigned directly to the soft state, which changes subsequent fall/decay/fuel behavior.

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

A blank field keeps the default of the variant (in SO, of the forest).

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
**What it does:** Schedules a **salvage** operation that removes standing snags (dead-tree harvest) on a given date, within a DBH window and up to a maximum snag age, optionally restricted to hard or soft snags. A fraction is removed from the stand; a further proportion of the removed material can be **left on site as down wood** (adding to surface fuels) instead of being removed from the site. *(This is the functional salvage keyword; the base-model `SALVAGE` under [Thinning](thinning.md) has no effect.)*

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
**What it does:** Defines a species cut/leave list that scopes which species a co-scheduled FFE `SALVAGE` acts on — a cut-list (salvage only these species) or a leave-list (salvage all *except* these). This mirrors the `SPLEAVE`/`SPECPREF` species filtering for live-tree thinning, but for the snag salvage.

**Parameters:**

- `date`(1) — date/cycle; blank ⇒ cycle 1.
- `species`(2) — species (SPDECD; `0`/`ALL`, index, or `−N` group).
- `flag`(3) — `< 1` ⇒ cut-list (salvage these), `≥ 1` ⇒ leave-list (retain these).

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
**What it does:** Multiplies the **fire-caused mortality** probability for a species within a DBH window. It calibrates the number of trees killed by a fire, independently of background mortality. It is applied as `PMORT = PMORT · FMORTMLT` when the fire computes per-tree kill. **Note its field order differs from the growth `*MULT` keywords: the multiplier comes before the species.**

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
**What it does:** Requests the per-cycle **Stand Carbon Report**, which tallies the stand's carbon pools — live above/below-ground biomass, standing dead (snags), down dead wood, forest floor (litter/duff), and (with a fire) released and removed carbon. It only enables the collection of report rows; the FFE fuel and snag dynamics are simulated in any case.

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
**What it does:** Requests the **Potential Fire report**, which characterizes how a fire *would* behave in each cycle under specified severe and moderate weather **without actually burning the stand**. It reports the hypothetical flame length, scorch, mortality, and fuel consumption, so that the development of fire hazard with the stand and its fuels can be assessed. `POTFLAME` is an accepted alias.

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
**What it does:** Requests the **soil-heating report** — how deeply a fire heats the soil (relevant to root and seed-bank survival). FVS prints that report (FOFEM soil temperatures, `fmsoilheat.f`) after every simulated fire that spreads, whether requested or not; FVSjl does the same in the main text report (`run_keyfile(...; output = :mainout)`). The projection does not change.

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
main report (`run_keyfile(...; output = :mainout)`); most are also [database tables](output.md#all-keywords-of-the-database-block).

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
| `CANFPROF` | Canopy fuel by height, one row per foot, written to the database table `FVS_CanProfile`. |
| `SVIMAGES` | (1) number of Stand Visualization System images per fire, default 3. Needs `SVS`. |
| `FUELFOTO` | Initial fuels from a photo guide: (1) number of the guide, 1–32 without 4 and 10, (2) number of the photo in it. Both are required. |
| `FMODLIST` | (1) date, (2) fuel model, (3) 0 = the model may be selected, 1 = it may not be selected, −1 = default behavior. |
| `STATFUEL` | One fuel model at a time instead of a weighted set of models. |
| `LANDOUT` | For landscape runs; FVS and FVSjl reject it in the keywords of a stand. |
| `MOREOUT` | Accepted, but not used by FVS. |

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
