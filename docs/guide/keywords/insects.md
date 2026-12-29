# Bark beetles, tussock moth and budworm

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

## Insect models — bark beetles (DFB / DFTM / MPB)

> **Availability.** Current FVS programs no longer include these models and reject their keywords with FVS11. FVSjl includes them. For `DFTM` and the
> options `POPDYN` (MPB), `GENDEFOL` and `SETPRBIO` (WSBW) the FVS code contains faults; FVSjl follows FVS with these faults repaired; see "Insect
> models" in [FVS_SOURCE_BUGS.md](../../FVS_SOURCE_BUGS.md). `BMIN`: see [Westwide pine beetle](pine-beetle.md).
>
> **Variants.** Each model is available in every variant that contains a host species:
>
> | Block | Available in | FVS11, no host species |
> |---|---|---|
> | `DFB` | BC BM CA CI CR EC EM IE KT NC OC OP PN SO TT UT WC WS | AK CS LS NE ON SN |
> | `DFTM` | the same and AK (subalpine fir) | CS LS NE ON SN |
> | `MPB` | AK BC BM CA CI CR EC EM IE KT OC OP PN SO TT UT WC WS | NC CS LS NE ON SN |
> | `WSBW` | every variant but CS and SN | CS SN (no message, as in stock FVS) |
> | `BRUST` | every variant but AK | AK |
>
> For some of these variants no FVS program included the model. In these cases the host tables are derived from those of other variants, species by species; "Insect models" in
> [FVS_SOURCE_BUGS.md](../../FVS_SOURCE_BUGS.md) lists the variants and the choices. The models have not been fitted or tested for these variants.

The three beetle and moth models are **keyword blocks**: each is opened by a single block keyword (`DFB`, `DFTM`, or `MPB`), reads its own
sub-keyword cards until a matching `END`, and populates a per-stand model state (`s.dfb`,
`s.dftm`, `s.mpb`). All three are gated: a stand that carries no block projects
byte-identically, and mortality and growth loss are applied only when the model's minimum
stand conditions are met **and** an outbreak is scheduled or drawn for the current cycle.
Each model uses a separate double-precision MINSTD random-number stream (seed 55329,
`RANNSEED`), never the FVS `ZRAND` stream, so its stochastic paths are reproducible
independently of the rest of the projection.

These keywords simulate an outbreak of a specific bark beetle or defoliator in a host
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
> entries, closed by `END`, as in the `ESTAB`/`FMIN`/`ECON` blocks.

---

### Douglas-fir beetle (DFB)

The Douglas-fir beetle model (`dfb/*.f`) projects bark-beetle mortality on large Douglas-fir.
Each cycle in which a regional outbreak is active and the stand meets the minimum condition
(≥1 TPA of DF ≥4.5″, average DF DBH ≥9″, ≥25 % of stand basal area in DF), it draws an
expected number of DF trees killed per outbreak-year (`EXYRMORT`, a normal deviate), scales it
by the DF share of ≥9″ basal area and the outbreak length, and distributes that kill across
the ≥9″ Douglas-fir records — raising their periodic mortality to the greater of background or
beetle mortality.

#### DFB
**What it does:** Opens the Douglas-fir beetle block and activates the model for the stand
(`LDFBON`). Every card up to the matching `END` is read as DFB configuration; with no interior
cards the model runs on its defaults (stochastic stand inclusion via `RANSTART`, auto-scheduled
regional outbreaks via `RANSCHED`, a 4-year outbreak, 6.0 ± 2.0 DF killed/ac/yr).

**Parameters:** *(none; `END` closes the block)*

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
outbreak (`ISMETH=1`), skipping the stochastic per-stand inclusion draw. This is the
deterministic outbreak method; combine it with `MANSCHED` for fully repeatable timing.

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
the card to schedule several outbreaks. The outbreak occurs in the cycle that contains the
date; whether *this* stand is affected then depends on `MANSTART`/`RANSTART`.

**Parameters:**

- `date`(1) — outbreak date: calendar year (the outbreak occurs in the cycle that contains it), 1-based cycle number (1–40), or `0` (every cycle). Default `1` (cycle 1).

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
Before the cycle loop, `DFBSCH` reads the `DFBRAN` stream (seeded at `ORSEED`), treating each
draw as one year and scheduling an outbreak whenever a draw is below the annual event
probability. The minimum period must elapse before the next outbreak, and each outbreak is assigned to the
FVS cycle that contains it. The resulting outbreak cycles are used by the test in each cycle.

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
`ORSEED`). An even seed is increased by 1 to obtain an odd seed. Changing it changes every
stochastic DFB realization (the `RANSTART` inclusion draw, the `EXYRMORT` normal deviate, and
the `RANSCHED` schedule) but does not affect the rest of the projection.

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
`RANSTART` inclusion draw with a fixed user-defined value (`EPIPRB`, `LEPI`). A value outside 0–1, or a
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
**What it does:** Changes the mortality-distribution method from the default DBH-weighted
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
(`LINPRG`), so the first cycle continues an existing outbreak instead of starting a new one.
Field 1 is how many years the outbreak has already run (used to look up the remaining fraction
of the 4-year kill curve); field 2, if given, is the TPA of DF already killed (the remaining
kill is then computed deterministically). If field 2 is blank, the already-killed count is read
from the tree list's beetle-damage codes (`LINV`); without such codes it is 0 and the remaining kill is drawn.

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
*Continues an outbreak that has already lasted 2 years, with 15 DF/ac already killed.*

#### WINDTHR
**What it does:** Schedules a windthrow event at a given date (OPNEW activity 2210). On that
cycle the model blows down a proportion of the eligible large, dominant trees (those in the
upper stand-BA percentile above a minimum height), by species susceptibility; when a regional
outbreak is also active that cycle and enough large Douglas-fir blow down, the fallen DF add
beetle mortality (`OKILL`) to that of the outbreak. When a regional outbreak is scheduled
and enough large Douglas-fir blow down, the windthrow itself starts the outbreak. If too few
stems are eligible, the event is postponed to the next cycle.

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
*Blows down 60 % of eligible dominant stems in 2010 if at least 25 stems/ac are eligible.*

#### DEBUG / NODEBUG
**What it does:** `DEBUG` makes the DFB model write its debug text to the main report; `NODEBUG` disables it. Neither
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

> Rejected by current FVS (FVS11). FVSjl runs a repaired version; see "Availability" above.

The Douglas-fir tussock moth model (`dftm/*.f`) is a coupled population/defoliation model on
Douglas-fir and grand/white fir. When a regional outbreak is scheduled, the model forces the
outbreak cycle to a fixed 5-year base period, classifies the host trees into DFTM size/foliage
classes, integrates the upper (regional) and lower (tree-class) population equations to a
per-class percent branch-defoliation, then maps defoliation → foliage-biomass loss →
diameter/height growth-loss, top-kill, and mortality back onto the host records. It is
the most complex of the three models.
The block is considerably larger than those of DFB and MPB. Most sub-keywords adjust the population model's internal
coefficient arrays (B0/R0/B1) or the egg/biomass distributions; the commonly-used ones are the
start method, the schedule, the host toggles, the report level, and the RNG seed.

#### DFTM
**What it does:** Opens the Douglas-fir tussock moth block and activates the model for the
stand. Every card up to the matching `END` is read as DFTM configuration; with no interior
cards the model runs on the Blue-Mountains default coefficients (both hosts on, deterministic
`MANSTART` start method, redistribution on, biomass method 4, report level 2).

**Parameters:** *(none; `END` closes the block)*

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
from the `TMRANN` stream at the given annual probability and minimum spacing, counting forward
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
**What it does:** Disables simulation on **Douglas-fir** (`LDF=false`); the outbreak then acts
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
**What it does:** Disables simulation on **grand/white fir** (`LGF=false`); the outbreak acts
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
*Reseeds the tussock-moth random stream to 24681 (an even seed is made odd).*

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
errors drawn from the `TMRANN` stream. Out-of-range values are ignored.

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
*Changes the Douglas-fir foliage-biomass and percent-new-foliage distributions.*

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
**What it does:** Control larval redistribution across the stand. `REDIST` enables it and sets
its coefficient (`B0(62)`); `NOREDIST` disables it (coefficient 0).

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
is 1–6. The keyword is intended for detailed calibration of the model.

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
**What it does:** Writes the initial state of each tussock moth outbreak to a file: the tree classes and the model parameters. The
file is the one that an `OPEN` card assigned to the unit, otherwise `fort.<unit>`. No effect on the projection.

**Parameters:**

- `unit`(1) — output unit number (>0 enables the output).

**Example:**
```text
PUNCH            30.
```
```yaml
- PUNCH: { unit: 30 }
```
*Writes the tussock-moth parameters to unit 30.*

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
occurs and the stand meets the minimum condition (≥1 LP record, ≥1 TPA of LP ≥4.5″), the model
bins the lodgepole by DBH size class, runs the Cole survival recursion over the outbreak years
(initial mortality by class × a per-class Q survival raised to the running dead count), converts
the class survival into a proportion killed, and raises each lodgepole record's periodic
mortality accordingly. An alternative **population-dynamics** path (`POPDYN`) models beetle
population and tree resistance; the corresponding FVS code contains faults, and FVSjl follows FVS with these faults repaired. Many sub-keywords
belong only to the population-dynamics / pheromone-baiting model and have **no effect** on the
default Cole mortality path — these are read (with their trailing data records) but
not used, as in FVS.

#### MPB
**What it does:** Opens the mountain pine beetle block and activates the model for the stand
(`LMPB1`). Every card up to the matching `END` is read as MPB configuration; with no interior
cards the model runs the default Cole rate-of-loss path on its default class mortality/survival
tables (10 size classes, up to 10 outbreak years).

**Parameters:** *(none; `END` closes the block)*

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
stand meets the minimum condition, the outbreak occurs deterministically. Repeat the card for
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
BA in LP, ≥20 % of relative density in LP, and ≥40 LP TPA) and draws `MPRANN` against it;
the outbreak occurs if the draw succeeds.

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
an even seed is increased by 1. Governs the `RANSTART` inclusion draw (the only stochastic branch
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
*Changes the first-year mortality fractions by lodgepole size class.*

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
*Changes the per-class Q survival values driving the epidemic recursion.*

#### CURRMORT
**What it does:** Supplies the **current** (already-observed) mortality by size class (`CURRMR`)
and schedules a cycle-1 outbreak, so the first-cycle Cole epidemic starts from the observed
attack instead of the natural initial mortality. Fields 1–7 set classes 1–7; a trailing record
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
*Initializes the cycle-1 epidemic with observed current mortality by size class.*

#### INVMORT
**What it does:** Uses **inventoried** attack data from the tree list (`LINVMR`): trees flagged
as successfully attacked (damage agent 2 / severity 3) are summed into the infested count per
size class that initializes the cycle-1 epidemic. On stands without MPB damage codes it has no
effect.

**Parameters:** *(none)*

**Example:**
```text
INVMORT
```
```yaml
- INVMORT: {}
```
*Initializes the epidemic from inventoried lodgepole-attack codes in the tree list.*

#### POPDYN / NOPOPDYN
> The FVS population-dynamics code relies on unsaved local variables. FVSjl follows the code with those repaired (docs/patches/insects_mpb_popdyn.patch).

**What it does:** `POPDYN` selects the beetle **population-dynamics** path (`LPOPDY`, the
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
ten plotted quantities), each between two 4-byte record lengths as gfortran writes them. The file is rewritten after each printed plot, so it
contains the last epidemic. FVSjl writes it with the main text report only.

#### LATITUDE
**What it does:** Sets the forest latitude (`FORLAT`) used by the population-dynamics
resistance/emergence model. It has no effect on the default Cole path.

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
**What it does:** `DEBUG` makes the MPB model write its debug text to the main report; `NODEBUG` disables it. Neither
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
| `AMP` | (1), (2) apparent size increase of a tree that emits attractant, default 1200 and 600. |
| `AGGTHRES` | Threshold at which beetles aggregate: (1) value 1.7, (2) largest 3.0, (3) smallest 1.7, (4) tolerance of the calibration 0.2. |
| `GENOTYPE` | (1) number of genotypes, 1–3, default 2, (2)–(4) feet each can fly, default 3000, 500, 500. |
| `STRONG` | (1) share of beetles in the first, strong genotype, default 0.95. |
| `HABSUIT` | (1) suitability of the habitat, default 1. |
| `STNDSIZE` | (1) size of the stand in acres, default 640. |
| `EMERINC` | (1) number of steps in which beetles emerge, default 10. |
| `BETTER` | (1)–(4) weight of each tree attribute in the classification of trees, default 1 and 4. |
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

## Western spruce budworm (WSBW)

Defoliation by the budworm reduces the growth of firs, spruces and Douglas-fir and causes topkill and mortality. The
defoliation is either specified (`DEFOL`) or computed by the population model BUDLITE (`GENDEFOL`). The model is available in **every variant except CS and SN**.
In these two variants the block is not read and no message is given, as in FVS (each card in it then raises FVS01). The model is available in FVSjl although
the released FVS programs no longer include it; see [FVS_SOURCE_BUGS.md](../../FVS_SOURCE_BUGS.md).

#### WSBW
**What it does:** Opens the block; `END` closes it. The block accepts the following keywords:

| Keyword | Fields and effect |
|---|---|
| `DEFOL` | (1) date, (2) species, 0 = all hosts, (3) part of the crown (tree size and third), 0 = all, defoliation in percent of (4) new, (5) one year old, (6) two years old, (7) older foliage. |
| `SETPRBIO` | Foliage at the start: (1) date, (2) species, (3) part of the crown, share remaining of (4) one year old, (5) two years old, (6) older foliage, default 1. |
| `GENDEFOL` | Defoliation is computed by BUDLITE. (1) 1 = an outbreak is in progress, (2) year in which the last one started, default 1950. |
| `OBSCHED` | Timing of outbreaks: (1) 1 start drawn from the regional record, end when there is little defoliation left (default); 2 start and end drawn; 3 from year (2) to (3), (4) to (5), (6) to (7); 4 the first from (2), then until the end of the run. |
| `OUTBRLOC` | (1) region of that record: 1 Southwest, 2 Northwest (default), 3 Montana; (2) seed. |
| `WEATHER` | (1) 1 = weather varies at random (default), 2 = averages; (2) unit, default 40; (3) seed; (4) source: 1 stations of the model (default, two more records), 2 a user-supplied file, 3 daily RAWS data (next records: file name, first and last year); (5) station, default 20; (6) state, default 7. |
| `PARASITE`, `FQUALDEV`, `FQUALWT` | (1) 1 = during an outbreak parasitism increases, larval development takes longer and pupal weight decreases (default); 2 = no change. |
| `NEMULT` | (1) group of natural enemies 1–4, (2)–(4) multipliers of their effect, default 1. |
| `BWSPRAY` | (1) 1 = in year (2), 2 = when defoliation exceeds (2) percent; (3) stage: 1 fourth, 2 fifth, 3 sixth instar; (4) percent killed; (5) greatest number per outbreak, default 1. |
| `DAMAGE` / `NODAMAGE` | Table of the damage to each tree class / no table (default). |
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
