# Volume and merchandising

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

FVSjl reports four stem volumes per tree, and these keywords control how each is
computed. **Total cubic** is the whole-stem cubic-foot wood volume. **Merch(antable)
cubic** and **sawtimber cubic** are the cubic-foot volumes of the *merchantable* portion
of the stem — the part above the **stump** and below a given
**top diameter inside bark** (DIB), and only if the tree is at least a **minimum DBH**.
Those three numbers (stump height, top DIB, min DBH) are the *cubic merchandising
standards*. **Board feet** is a lumber-yield measure (Scribner or International ¼″ log
rule) computed on the sawtimber-sized part of the stem — the minimums are always larger than for
cubic volume. A **volume equation number** selects the taper/volume model (an NVEL string such
as a Clark equation) that computes the cubic profile from DBH and height. A **defect curve**
deducts a percentage of the *gross* volume as cull/rot, given as a fraction at each
5″ DBH class (interpolated between classes); cubic defect (`MCDEFECT`) reduces the
pulpwood/topwood part, while board defect (`BFDEFECT`) reduces board feet *and* sawtimber
cubic. The **log-linear form model** (`MCFDLN`/`BFFDLN`) is an alternative defect source:
a two-parameter correction `VOLCOR = exp(B0 + B1·ln V)` whose implied reduction is compared
with the DBH curve and the per-tree input defect; the largest value applies.

#### VOLUME
**What it does:** Overrides the **cubic** merchandising standards — for the merch-cubic
product and, separately, the sawtimber-cubic product — for one species, a species group,
or all species (`volkey.f`, activity 217). It resets, per species, the minimum DBH a tree
must reach to yield merch cubic, the top diameter inside bark the merchantable bole is
cut back to, and the stump height, plus the three sawtimber-cubic counterparts. These
standards are used in the Clark taper integration (and the broken-top `CFTOPK` re-fit), so
lowering the top DIB or min DBH makes more of each stem merchantable and raises reported
`Mcuft`/`Scuft`. Field 7 (`method`) selects the cubic model — 6 = Clark (the default and
the only model SN/NE use), 5 = the Central-States Gevorkiantz/DVEE model (CS variant
only). Undated cards take effect immediately; a dated card is scheduled to its cycle.

**Parameters:**

- `year`(1) — schedule year (1 to 40 = cycle number, else calendar year); blank ⇒ cycle 1.
- `species`(2) — `0`/`ALL` = every species, a positive alpha/FIA/PLANTS code = one species, `−N` = [SPGROUP](run-setup.md#species-groups) *N*. Default `0`.
- `dbh_min`(3) — DBHMIN, minimum DBH (in) for a tree to yield **merch cubic**. SN default ≈ 4″ (softwoods) / 4–6″ (some hardwoods); higher on North-Carolina forests.
- `top_diam`(4) — TOPD, **merch-cubic** top diameter inside bark (in). Default 4.0″.
- `stump`(5) — STMP, **merch-cubic** stump height (ft). Default 0.5.
- `form_class`(6) — FRMCLS, Girard form class. Not read by the Clark taper path (without effect in SN/NE/CS/LS).
- `method`(7) — METHC, cubic-volume method: 6 = Clark (default), 5 = CS Gevorkiantz/DVEE (Central-States only; ignored elsewhere).
- `scf_min_dbh`(8) — SCFMIND, minimum DBH (in) to be **sawtimber**. SN default ≈ 10″ (softwood) / 12″ (hardwood).
- `scf_top_dib`(9) — SCFTOPD, **sawtimber-cubic** top diameter inside bark (in). Default ≈ 7″ (softwood) / 9″ (hardwood).
- `scf_stump`(10) — SCFSTMP, **sawtimber-cubic** stump height (ft). Default 1.0.

**Example:**
```text
VOLUME      2010.0       0.0       5.0       4.0       0.5                          11.0       8.0       1.0
```
```yaml
- VOLUME:
    year: 2010
    species: 0            # 0 = all species
    dbh_min: 5.0          # merch-cubic min DBH (in)
    top_diam: 4.0         # merch-cubic top DIB (in)
    stump: 0.5            # merch-cubic stump height (ft)
    scf_min_dbh: 11.0     # sawtimber-cubic min DBH (in)
    scf_top_dib: 8.0      # sawtimber-cubic top DIB (in)
    scf_stump: 1.0        # sawtimber-cubic stump height (ft)
```
*From 2010 on, every species must reach 5″ DBH for merch cubic and 11″ DBH for sawtimber, with sawtimber cut back to an 8″ top — a larger-log utilization standard (`form_class`/`method` fields 6–7 left blank keep their defaults).*

#### BFVOLUME
**What it does:** Overrides the **board-foot** merchantability standards — the minimum
DBH, top diameter inside bark, and stump height used for the Scribner/International board
computation — for a species, group, or all species (`volkey.f`, activity 218). Board
minimums are normally set equal to the sawtimber-cubic minimums ("bf-equal") in the
eastern variants, so `BFVOLUME` is used to specify a board rule that *differs* from the
sawtimber-cubic rule. When the board standards (or the board equation via `VOLEQNUM`)
diverge from the sawtimber ones, FVS recomputes board feet from a separate board taper
call instead of using the sawtimber call. The FVSjl SN Clark path uses only the
three standards; the `form_class`/`method` fields are read but unused by that taper.

**Parameters:**

- `year`(1) — schedule year; blank ⇒ cycle 1.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `bf_min_dbh`(3) — BFMIND, minimum DBH (in) for board feet. Default = the sawtimber-cubic min (≈ 10″ softwood / 12″ hardwood).
- `bf_top_dib`(4) — BFTOPD, board-foot top diameter inside bark (in). Default ≈ 7″.
- `bf_stump`(5) — BFSTMP, board-foot stump height (ft). Default 1.0.
- `form_class`(6) — FRMCLS, form class; read but not used by the Clark taper path.
- `method`(7) — METHB, board-volume method; read but not used by the Clark taper path.

**Example:**
```text
BFVOLUME    2010.0       0.0      12.0       8.0       1.0
```
```yaml
- BFVOLUME:
    year: 2010
    species: 0
    bf_min_dbh: 12.0      # board min DBH (in)
    bf_top_dib: 8.0       # board top DIB (in)
    bf_stump: 1.0         # board stump height (ft)
```
*Requires a 12″ DBH and cuts boards back to an 8″ top for every species from 2010 — a stricter board rule than the sawtimber-cubic standard, so board feet are recomputed from their own taper call.*

#### VOLEQNUM
**What it does:** Overrides the NVEL cubic volume-equation identifier for a species, so
that species' cubic profile is built from a different taper/volume model than the one
`VOLEQDEF`/the location default assigned (`initre.f:5061`). The equation id is the 10-character
NVEL string (a Clark equation such as `841CLKE318`, where the digits encode
species/region/model). The override is stored and applied **after** the defaults are set,
so it takes precedence. Because board feet are derived from the sawtimber cubic call by default, changing the
cubic equation also changes board feet unless a separate board equation or standard is
specified (see `BFVOLUME`). This keyword has **no date field** — field 1 is the species.

**Parameters:**

- `species`(1) — the species to override: alpha/FIA/PLANTS code, or `−N` for SPGROUP *N* (applies the id to every member).
- `equation`(2) — the NVEL volume-equation id, a text token up to 10 characters (e.g. `841CLKE318`); a bare number is accepted too. Blank ⇒ the card is ignored.

**Example:**
```text
VOLEQNUM         131841CLKE318
```
```yaml
- VOLEQNUM: { species: 131, equation: "841CLKE318" }   # 131 = loblolly pine (FIA); NVEL Clark cubic eqn
```
*Assigns NVEL Clark equation `841CLKE318` to loblolly pine in place of its location default, changing that species' cubic (and, by default, board) volumes.*

#### MCDEFECT
**What it does:** Sets a per-species **cubic** defect curve (`CFDEFT`, `sdefet.f`,
activity 215): the fraction of *gross* cubic volume treated as cull/rot at DBH classes
5, 10, 15, 20 and 25″, interpolated linearly between classes and held flat above 25″
(out to 30/35/40″) and anchored at 0% at DBH 0. In the volume path (`vols.f`) the curve
value is converted to an integer percent `ICDF` and reduces the **pulpwood/topwood** cubic
(the merch-cubic-minus-sawtimber part, `MCFV − SCFV`); the sawtimber part is treated in the
board step. `ICDF` is the **largest** of three sources: this DBH curve, the per-tree
input defect, and the `MCFDLN` log-linear form model — so `MCDEFECT` can only increase the cull,
not decrease it. Blank fields are ALGSLP-filled (clamped/interpolated from the supplied
points), **not** taken as 0. An undated card applies now; a dated card is scheduled to
its cycle.

**Parameters:**

- `year`(1) — schedule year; blank/undated ⇒ apply immediately.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `defect_5`(3) — cull **fraction** (0.0–1.0) at DBH 5″.
- `defect_10`(4) — cull fraction at DBH 10″.
- `defect_15`(5) — cull fraction at DBH 15″.
- `defect_20`(6) — cull fraction at DBH 20″.
- `defect_25`(7) — cull fraction at DBH 25″ (extended flat to 30/35/40″). Default curve is all 0 (no defect).

**Example:**
```text
MCDEFECT    2010.0       0.0      0.02      0.05      0.10      0.15      0.20
```
```yaml
- MCDEFECT: { year: 2010, species: 0, defect_5: 0.02, defect_10: 0.05, defect_15: 0.10, defect_20: 0.15, defect_25: 0.20 }
```
*Deducts 2%–20% of gross topwood/pulpwood cubic across the 5″→25″ DBH classes (rising with tree size) for all species from 2010.*

#### BFDEFECT
**What it does:** Sets a per-species **board-foot** defect curve (`BFDEFT`, `sdefet.f`,
activity 216) with the same 5/10/15/20/25″ layout, interpolation, and flat extension as
`MCDEFECT`. It differs in the volumes it reduces: the resulting percent `IBDF` reduces **both
board feet and sawtimber cubic** (`vols.f`), and because reported merch cubic includes
the surviving sawtimber, a board defect also lowers merch cubic. An input board-defect is
applied to sawtimber cubic even for trees too small to yield board feet, while the
curve/form contributions only update where board feet exist. `IBDF` is again the max of
the DBH curve, the per-tree input defect, and the `BFFDLN` form model. Board defect
fractions are typically higher than cubic ones because sawtimber grading is stricter.

**Parameters:**

- `year`(1) — schedule year; blank/undated ⇒ apply immediately.
- `species`(2) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*. Default `0`.
- `defect_5`(3) — cull **fraction** (0.0–1.0) at DBH 5″.
- `defect_10`(4) — cull fraction at DBH 10″.
- `defect_15`(5) — cull fraction at DBH 15″.
- `defect_20`(6) — cull fraction at DBH 20″.
- `defect_25`(7) — cull fraction at DBH 25″ (extended flat to 30/35/40″). Default curve is all 0.

**Example:**
```text
BFDEFECT    2010.0      -2.0      0.05      0.10      0.15      0.20      0.25
```
```yaml
- BFDEFECT: { year: 2010, species: -2, defect_5: 0.05, defect_10: 0.10, defect_15: 0.15, defect_20: 0.20, defect_25: 0.25 }
```
*Culls 5%–25% of board feet (and sawtimber cubic) with DBH for the species in group 2 from 2010 — a steeper defect than the cubic curve, reflecting stricter sawlog grading.*

#### MCFDLN
**What it does:** Sets the two **cubic** log-linear form-model coefficients B0/B1
(`CFLA0`/`CFLA1`, `sdefln.f`, option 39), activating an alternate cubic defect source.
For each tree the model computes a corrected volume `VOLCOR = exp(B0 + B1·ln(V))` from the
topwood cubic `V = MCFV − SCFV`, and the implied reduction `(V − VOLCOR)/V` (as a percent)
is compared with the `MCDEFECT` DBH curve and the per-tree input defect; the maximum is used for
`ICDF`. The defaults B0 = 0, B1 = 1 give `VOLCOR = V`, i.e. no correction, so the model is
without effect until it is set. This keyword has **no date field** — field 1 is the species — and
only the specified fields are written (a blank B0 or B1 keeps its default).

**Parameters:**

- `species`(1) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*.
- `b0`(2) — B0, intercept of the log-linear form model. Default 0.
- `b1`(3) — B1, slope on `ln(V)`. Default 1.

**Example:**
```text
MCFDLN           0.0  -0.10536       1.0
```
```yaml
- keyword: "MCFDLN"
  params: ["0.0", "-0.10536", "1.0"]   # species=0, B0=-0.10536, B1=1.0
```
*With B1 = 1 and B0 = −0.10536, `VOLCOR = V·e^-0.10536 ≈ 0.90 V`, i.e. a ~10% topwood-cubic reduction for all species — applied only where it exceeds the tree's other defect sources.*

#### BFFDLN
**What it does:** Sets the two **board-foot** log-linear form-model coefficients B0/B1
(`BFLA0`/`BFLA1`, `sdefln.f`, option 40) — the board-side analogue of `MCFDLN`. It
computes `VOLCOR = exp(B0 + B1·ln(BFV))` from the tree's board feet, and the implied
percent reduction is compared with the `BFDEFECT` DBH curve and the per-tree input
defect; the maximum is used for `IBDF`, which reduces board feet and sawtimber cubic. Defaults B0 = 0,
B1 = 1 have no effect. No date field — field 1 is the species; only supplied fields are
written.

**Parameters:**

- `species`(1) — `0`/`ALL`, alpha/FIA code, or `−N` for SPGROUP *N*.
- `b0`(2) — B0, intercept of the board log-linear form model. Default 0.
- `b1`(3) — B1, slope on `ln(BFV)`. Default 1.

**Example:**
```text
BFFDLN          -1.0  -0.22314       1.0
```
```yaml
- keyword: "BFFDLN"
  params: ["-1.0", "-0.22314", "1.0"]   # SPGROUP 1, B0=-0.22314, B1=1.0
```
*Applies `VOLCOR = BFV·e^-0.22314 ≈ 0.80 BFV`, a ~20% board-foot (and sawtimber-cubic) reduction for every species in group 1, applied whenever it exceeds that species' other board-defect sources.*

### Defect by diameter, FIA volumes and user-defined equations

| Keyword | Fields and effect |
|---|---|
| `DEFECT` | (1) 0 or blank both volumes, 1 cubic feet (east: pulpwood), 2 board feet (east: sawtimber); (2) species; (3) above 0 = ignore the defects in the tree data. Next record, eight fields of 10 columns: share of defect at 5, 10, 15, 20, 25, 30, 35 and 40 inches. |
| `FIAVBC` | Cubic volumes, biomass and carbon by the FIA's national equations. (1) merchantability limits: 0 those of FIA (default), 1 those of the National Forest System; (3) species for the following limits: (4) smallest DBH, (5) top diameter, (6) stump height, and for sawlogs (7), (8), (9). Other keywords that change cubic volume or defect are then ignored. Field 2 is not used. |
| `CFVOLEQU`, `BFVOLEQU` | BC and ON: (1) species, (2) size at which the equation changes and (3) its code; two more records of 14 coefficients of a cubic or board foot equation. Elsewhere FVS no longer uses them: it gives a warning (FVS46, FVS45) and continues. |

```text
DEFECT             1        PP
      0.00      0.00      0.02      0.05      0.08      0.10      0.12      0.15
```
```yaml
- keyword: "DEFECT"
  params: ["1", "PP"]
- raw: "      0.00      0.00      0.02      0.05      0.08      0.10      0.12      0.15"
```
*Cubic volume of ponderosa pine: no defect up to 10 inches, rising to 15 percent at 40 inches.*
