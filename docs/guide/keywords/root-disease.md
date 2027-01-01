# Western Root Disease

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry) · [Metric units in BC and ON](../VARIANTS.md#units-of-the-keyword-cards-in-bc-and-on)

The Western Root Disease (WRD) extension models the soil-borne root pathogens —
**annosus (P- and S-type), Armillaria, and Phellinus (laminated) root rot** —
that spread through a stand as expanding **infection centers**. Roots of trees
inside a center become infected; once the modeled proportion of a tree's root
system reaches its species' lethal threshold the tree dies, and the infection
persists in the stumps and root systems and infects the next generation. WRD is
modeled as a **supervisory block**: a header keyword opens it and a run of
sub-keywords configures the disease type, the initial center geometry, the stand
area, the RNG, the default bark-beetle coupling, and the report requests, until
`END` closes the block. The header is **`RDIN`**; `RRIN` belonged to an older model that FVS declares obsolete.

#### RDIN
**What it does:** Opens the Western Root Disease keyword block and activates WRD
for the stand (`IROOT = 1`, loads the per-variant host crosswalk `IRTSPC`).
Everything up to the matching `END` is read as WRD configuration. With no
interior keywords the block still activates the extension with all defaults
(random-center placement patched at `END`). This is the WRD analogue of the
`FMIN`/`BMIN` block openers.

**Parameters:** *(none; `END` closes the block)*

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
disease area. Only a positive value is accepted.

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
→ `RDRANI`); a value of a value of `0` uses a seed from the clock (`GETSED`), so two runs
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
unit). FVSjl also writes them, `RRECHO` and `SMCOUT` to their units (`fort.<n>` or the file an `OPEN` bound).
The other keywords of the block are [below](#further-root-disease-keywords). An unrecognized keyword in the block raises FVS01; a block that ends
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
| `TDISTN` | (1) year in which the pattern changes to the other one, (2) tree positions: 0 random (default), 1 in a lattice, (3) spread around the lattice points, default 1. |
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
| `PSTUMP` | Removes stumps: (1) date, (2) share removed, default 1, (3) smallest diameter, default 0. |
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
*Armillaria that spreads at a fixed rate; 90 percent of the stumps of 10 inches and more are removed in 2010, and beetles may attack infected
Douglas-fir in 2005.*
