# Dwarf mistletoe

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

Dwarf mistletoe (*Arceuthobium*) is an obligate parasitic plant that infects the
crowns of conifers. It reduces their growth and eventually kills heavily
infected trees. FVS rates each tree on the **Hawksworth 6-class Dwarf Mistletoe
Rating (DMR, 0–6)** and applies rating-dependent multipliers to diameter growth,
height growth, and mortality, while the infection spreads and intensifies from
crown to crown over time. The model runs in the 19 western variants, BC and AK included; SN, NE, CS, LS and ON
reject the block (FVS11), as FVS does. In the 19 variants the ratings of the damage codes in the tree data are used even without
this block; `MISTOFF` disables them. In BC, `NEWSPRED` (in the landscape section below) replaces the spread model by
the spatial one.

#### MISTOE
**What it does:** Opens the block of mistletoe keywords; `END` closes it. In BC it also activates the model. The
rating of each tree comes from its damage codes (30 any mistletoe, 31 lodgepole pine, 32 western larch, 33 Douglas-fir,
34 ponderosa pine; the severity is the rating 0 to 6).

**Parameters:** *(none; any date field is ignored)*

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
targets. It has an effect only when the NISI spatial model is active (`NEWSPRED`). FVS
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
*Overrides the NISI spread-kernel decay terms (only negative values are accepted).*

#### MISTMULT
**What it does:** Scales the yearly chances that the mistletoe rating of a tree goes up or down.

**Parameters:**

- `date`(1) — year or cycle from which it applies; blank = cycle 1. The latest card applies; a card for a species takes precedence over one for all species.
- `species`(2) — 0 or blank = all host species.
- (3) — multiplier of the chance that the rating rises. Default 1.
- (4) — multiplier of the chance that it falls. Default 1.

**Example:**
```text
MISTMULT        2010         0       1.5       0.8
```
```yaml
- keyword: "MISTMULT"
  params: ["2010", "0", "1.5", "0.8"]
```
*From 2010 on mistletoe spreads faster and recedes more slowly.*

#### MISTPINF
**What it does:** Infects trees without mistletoe once, in the cycle of the date (date 0: in every cycle).

**Parameters:**

- `date`(1) — year or cycle; blank = cycle 1.
- `species`(2) — 0, blank or `ALL` = all host species.
- (3) — share of the trees to infect, 0 to 1. Default 0.
- (4) — highest rating given, 1 to 6. The trees get 1, 2, … up to it in turn. Default 1.
- (5) — which trees first: 0 at random (default), 1 from the tallest down, 2 from the shortest up.

A value outside these ranges makes FVS skip the card with an error message; FVSjl does the same.

**Example:**
```text
MISTPINF           1         0       0.5       3.0         1
```
```yaml
- keyword: "MISTPINF"
  params: ["1", "0", "0.5", "3.0", "1"]
```
*In the first cycle half of the host trees are infected, the tallest first, with ratings 1 to 3.*

#### MISTPREF
**What it does:** Includes the mistletoe rating in the selection of trees for a thinning.

**Parameters:**

- `date`(1) — year or cycle; blank = cycle 1.
- `species`(2) — 0, blank or `ALL` = every species.
- next record — six numbers separated by blanks: what is added to the cutting priority of trees with rating 1 to 6. The values remain in effect.

No effect in NE, SN, CS, LS and ON, which have no mistletoe model.

**Example:**
```text
MISTPREF        2010         0
0 0 100 200 300 400
```
```yaml
- keyword: "MISTPREF"
  params: ["2010", "0"]
- raw: "0 0 100 200 300 400"
```
*Thinnings from 2010 on remove the heavily infected trees first.*

#### THINMIST
**What it does:** A thinning that removes infected trees. It is a card of the main keyword file, not of the `MISTOE` block.

**Parameters:**

- `date`(1) — year or cycle; blank = cycle 1.
- (2) — rating to remove, 1 to 6; 0 = every infected tree (default).
- (3), (4) — smallest DBH, default 0, and largest DBH, default 999. If (4) is not above (3) the card is ignored.
- (5) — share of each such tree record that is cut. Default: the value of `CUTEFF`.

No effect in NE, SN, CS, LS and ON.

**Example:**
```text
THINMIST        2010         0       5.0     999.0       0.9
```
```yaml
- keyword: "THINMIST"
  params: ["2010", "0", "5.0", "999.0", "0.9"]
```
*In 2010, 90 percent of the infected trees of 5 inches and more are cut.*

### Growth, mortality and disabling mistletoe

| Keyword | Fields and effect |
|---|---|
| `MISTGMOD`, `MISTHMOD` | (1) date, (2) species, 0 = all. Next record: six values, the share of diameter growth, of height growth, that trees with rating 1 to 6 keep. |
| `MISTMORT` | (1) date, (2) species, (3) multiplier of mistletoe mortality, default 1. |
| `MISTABLE` | (1) date, (2) species: table by diameter class for that species in the text report. |
| `MISTOFF` | The stand is projected without mistletoe. Also required to disable the ratings derived from the damage codes of the tree data. |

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

These keywords require `NEWSPRED`. In the other variants they are not recognized in the block (FVS01).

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
| `DMBCI` | Definition of an agent of biological control: (1) agent 1 to 5, (2) host species. Next three records, four values each for the immature, latent, suppressed and active plants: mortality in percent, suppression in percent, half-life of the suppression in years. |
| `DMBCA` | Application of an agent: (1) date, (2) agent, default 1, (3) strength 0 to 20, default 1, (4) height in m, default 50; the effect falls off with the shade between this height and the plant. FVS refuses the card (FVS25). |
| `DMTABLE` | Accepted, but not used by FVS. |
