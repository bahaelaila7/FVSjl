# Growth and mortality

[All keywords](../KEYWORDS.md) · [How to read an entry](../KEYWORDS.md#how-to-read-an-entry)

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
> species **sequence index**, `0`/blank = all species, or `−N` for [SPGROUP](run-setup.md#species-groups) *N*.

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
does no large-tree height self-calibration, so nothing is left to turn off for heights.)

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
