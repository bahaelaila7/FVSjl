# FVSjl file formats

_Last checked against the code on 2026-12-27._

FVSjl reads a stand from **keyword** input (what to run) plus **tree** input (the
inventory). Each comes in a legacy fixed-column Fortran form and a modern readable
form. The engine works on the parsed records, not on the file, so the forms can be exchanged.

| Role     | Legacy (stock FVS)        | Modern readable                                  |
|----------|---------------------------|--------------------------------------------------|
| Keywords | `.key` fixed-column cards | `.yaml` — **two** flavors (see below)            |
| Trees    | `.tre` fixed-column       | `.csv` named-header columns                      |

Convert any of these with the CLI (direction inferred from the extensions):

```
julia --project bin/fvsjl-translate.jl  <src>  <dst>  [tree-format]  [--flat]
#   .key  ↔ .yaml          .tre ↔ .csv
```

There are **two YAML keyword flavors**, distinguished by the top-level `format:` key:

1. **Keyword-stream YAML** (no `format:`, or `stand:`/`keywords:` as an ordered list) —
   an order-preserving image of the `.key` keyword stream, grouped into sections. It
   round-trips a `.key` **losslessly**. Documented in [KEYWORDS.md](KEYWORDS.md).
2. **Semantic stand YAML** (`format: fvs-stand/v1`) — a declarative description of a
   stand by *intent* (`invyr`, `numcycle`, `treatments`, `treelist`…). The converter
   **unravels** it into keyword records in the canonical FVS order. Documented here.

Both are read by the same entry points (`read_keyword_records`, `each_stand`,
`run_keyfile`); the discriminator picks the reader automatically.

## Contents

- [1. Semantic stand YAML (`fvs-stand/v1`)](#1-semantic-stand-yaml--format-fvs-standv1)
  - [Shape](#shape) · [Worked example](#worked-example) · [Emission order](#emission-order-how-the-stand-is-unraveled)
  - [Field → FVS-keyword reference](#field--fvs-keyword-reference) · [`raw_keywords:` escape hatch](#the-raw_keywords-escape-hatch) · [`treelist:` block](#the-treelist-block)
- [2. Tree input — `.tre` and `.csv`](#2-tree-input--tre-and-csv)
  - [Tree CSV schema](#tree-csv-schema) · [The TREEFMT FORMAT string](#the-treefmt-format-string)
- [3. Species codes](#3-species-codes)
- [4. The `.sum` summary output](#4-the-sum-summary-output)
- [Running & converting — commands](#running--converting--commands)

For the **keywords** themselves (every keyword + every parameter), see
[KEYWORDS.md](KEYWORDS.md). Runnable examples are in [`../examples/`](../../examples/).

---

## 1. Semantic stand YAML — `format: fvs-stand/v1`

The keyword-stream form still mirrors `.key` ordering. The **semantic** form does not:
a stand is a self-contained map of named settings, and the tool emits the keywords in
the right order for you. Keys mirror **FVS keyword/parameter names** (so an FVS user
maps them at a glance).

### Shape

```yaml
format: fvs-stand/v1     # REQUIRED discriminator (anything starting `fvs-stand`)
variant: SN              # which FVS model: any of the 24 codes (SN, NE, CS, LS, IE, …). Default SN.
output_format: sum       # summary format — sum (legacy fixed-column) or csv. Default sum.

stand:                   # ONE stand …
  invyr: 1990
  ...

# — or —

stands:                  # … or MANY (each map is one self-contained stand)
  - { invyr: 1990, ... }
  - { invyr: 1995, ... }
```

A single `STOP` is appended after the last stand; each stand gets its own `PROCESS`.

**`variant:`** names the FVS geographic model: any of the 24 two-letter codes (table in
[PORT_STATUS.md](../status/PORT_STATUS.md#variants)), or the long name for most of them (`Southern`, `Lake States`,
`Inland California`, …; the full list is `variant_from_code` in `src/variants/variant.jl`). In stock FVS the
variant is the program you run, not a keyword, so it is **not** written into a converted `.key`.
An explicit `run_keyfile(...; variant=…)` argument wins; then the file's `variant:`; then `SN`. The
keyword-stream YAML accepts the same top-level `variant:` key. The base keywords are the same in all variants.
Some extension keywords are rejected in variants whose FVS program does not contain the extension; see
[PORT_STATUS.md](../status/PORT_STATUS.md#extensions).

**`output_format:`** selects the summary format — `sum` (the legacy fixed-column `.sum`, the
default) or `csv` (named columns, see [§4](#4-the-sum-summary-output)). Same
explicit-argument > file > default precedence as `variant`, via `run_keyfile(...; output=:csv)`.
Both are run-level (not per-stand) keys, like `variant:`.

### Worked example

```yaml
format: fvs-stand/v1
variant: SN
stand:
  stdident: "SN THINSDI — thin to residual SDI 200 in 2010"
  noautoes: true
  design:   { plots: 11, nsc: 1 }
  stdinfo:  { forest: 80106, habitat: "231Dd", age: 60, aspect: 315, slope: 30, elev: 7 }
  sitecode: { species: 63, index: 60.0 }
  invyr:    1990
  numcycle: 6
  echosum:  true
  treatments:
    - thinsdi: { year: 2010, sdi: 200 }
  treelist:
    format: "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,...)"
```

unravels (`fvsjl-translate stand.yaml stand.key`) to exactly:

```
STDIDENT
SN THINSDI — thin to residual SDI 200 in 2010
NOAUTOES
DESIGN                                  11        1
STDINFO   80106     231Dd     60        315       30        7
SITECODE  63        60.0
INVYEAR   1990
NUMCYCLE  6
ECHOSUM
THINSDI   2010      200
TREEFMT
(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,...)
TREEDATA
PROCESS
STOP
```

The numeric field **text** is the natural value (`11`, not `11.0`); FVS parses both to
the same number, so the simulation is byte-identical. The semantic form is *semantic*,
not a byte-image of a particular `.key`.

### Emission order (how the stand is "unraveled")

Keys may appear in any order in the YAML (it is a map); the converter emits the
keywords in this fixed canonical order, which satisfies every hard FVS ordering
constraint (STDIDENT first; species groups before the treatments that reference them;
COMPUTE before IF; tree list and PROCESS last):

```
stdident → control flags → design → stdinfo → sitecode/setsite → invyr →
numcycle/timeint/cycleat → density (sdimax/bamax/sdicalc) → spgroup →
growth modifiers → echosum/summary → raw_keywords → treatments →
regeneration → event_monitor → treelist (TREEFMT/TREEDATA) → PROCESS
```

`treatments` is emitted in the **author order of the list** — same-year cut activities
run in input order in FVS, so the list order is preserved verbatim.

### Field → FVS-keyword reference

**Scalars** — `key: value` → the keyword with `value` in the noted field:

| YAML key   | FVS keyword | field | YAML key    | FVS keyword | field |
|------------|-------------|-------|-------------|-------------|-------|
| `invyr`    | `INVYEAR`   | 1     | `managed`   | `MANAGED`   | 1     |
| `numcycle` | `NUMCYCLE`  | 1     | `numtrip`   | `NUMTRIP`   | 1     |
| `bamax`    | `BAMAX`     | 1     | `rannseed`  | `RANNSEED`  | 1     |
| `sdicalc`  | `SDICALC`   | 1     | `tfixarea`  | `TFIXAREA`  | 1     |

**Flags** — `key: true` emits the bare card; `false`/absent emits nothing:

| YAML key   | FVS keyword | YAML key   | FVS keyword |
|------------|-------------|------------|-------------|
| `noautoes` | `NOAUTOES`  | `notriple` | `NOTRIPLE`  |
| `screen`   | `SCREEN`    | `echosum`  | `ECHOSUM`   |
| `summary`  | `SUMMARY`   | `sprout`   | `SPROUT`    |

> `summary` writes `DATABASE`, `SUMMARY`, `END`. `estab` (the disturbance date), `regeneration` and `sprout` write one block:
> `ESTAB`, the `PLANT` and `NATURAL` cards, `SPROUT`, `END`.

**Maps** — `key: { param: value, … }` → one card; params map to FVS field positions:

| YAML key   | FVS keyword | params (→ field #)                                                        |
|------------|-------------|---------------------------------------------------------------------------|
| `design`   | `DESIGN`    | `baf`1 `fixed_plot`2 `break_dbh`3 `plots`4 `nsc`5 `sample_weight`6 `stockable`7 |
| `stdinfo`  | `STDINFO`   | `forest`1 `habitat`2 `age`3 `aspect`4 `slope`5 `elev`6 `origin`9          |
| `sitecode` | `SITECODE`  | `species`1 `index`2                                                       |
| `estab`    | `ESTAB`     | scalar or `{ date }` → field 1                                            |

**`stdident:`** `"<text>"` → `STDIDENT` followed by the id text on its own line.

**List-valued keys** — each list entry is a card of the named keyword:

| YAML key       | entries are `{<tag>: {params}}` for tags …                                        |
|----------------|-----------------------------------------------------------------------------------|
| `treatments`   | `thinbba thinaba thinbta thinata thinsdi thincc thinrden thindbh thinht thinauto` |
| `regeneration` | `plant natural`                                                                   |
| `growth`       | `baimult htgmult mortmult fixmort fixdg`                                           |
| `sdimax`       | `sdimax: { species, sdimax, pct_lo, pct_hi }` → `SDIMAX` (fields 1,2,5,6)          |
| `setsite`      | `setsite: { year, habitat, bamax, species, index, flag, sdimax }` → `SETSITE` (1–7) |
| `timeint`      | `timeint: { cycle, length }` → `TIMEINT` (1,2)                                     |
| `cycleat`      | `[year, …]` → one `CYCLEAT` per year                                               |
| `spgroup`      | `{ name, species: [codes…] }` → `SPGROUP <name>` + a member line                  |

The entries of `sdimax`, `setsite` and `timeint` repeat the name as their tag, for example
`sdimax: [ { sdimax: { species: LP, sdimax: 400 } } ]`. An entry with an unknown tag stops with an error.

**Treatment params** (FVS-term keys; `year` is field 1, blank ⇒ cycle 1):

| tag(s)                          | params (→ field #)                                              |
|---------------------------------|----------------------------------------------------------------|
| `thinbba` `thinaba`             | `ba`2 `eff`3 `dmin`4 `dmax`5 `hmin`6 `hmax`7                    |
| `thinbta` `thinata`             | `tpa`2 `eff`3 `dmin`4 `dmax`5 `hmin`6 `hmax`7                   |
| `thinsdi`                       | `sdi`2 `eff`3 `species`4 `dmin`5 `dmax`6 `direction`7           |
| `thincc`                        | `ccf`2 `eff`3 `species`4 `dmin`5 `dmax`6 `direction`7           |
| `thinrden`                      | `rsdi`2 `eff`3 `species`4 `dmin`5 `dmax`6 `direction`7          |
| `thindbh`                       | `dmin`2 `dmax`3 `eff`4 `species`5 `tpa`6 `ba`7                  |
| `thinht`                        | `hmin`2 `hmax`3 `eff`4 `species`5 `tpa`6 `ba`7                  |
| `thinauto`                      | `autmin`2 `autmax`3 `eff`4                                      |
| `plant` `natural`               | `species`2 `tpa`3 `survival`4 `age`5 `height`6 `shade`7         |
| `baimult` `htgmult` `mortmult`  | `species`2 `mult`3 `dmin`4 `dmax`5                              |
| `fixmort`                       | `species`2 `rate`3 `dmin`4 `dmax`5 `option`6                    |
| `fixdg`                         | `species`2 `value`3 `dmin`4 `dmax`5                             |

A name that is not in the table stops the run with an error. Until 2026-12-28 such names were ignored, and several names of
the thinning cards stood for the wrong field (`species` and `plot` of `thinbba`, `dmin`, `dmax` and `species` of `thinsdi`,
`species` of `thindbh`, …); the same was true of the keyword-stream form. Check YAML files written by hand before that date.

Any `species` field above accepts the same codes as the keywords do: an **alpha/FIA/PLANTS
code**, `0`/`ALL` for every species, or **`−N`** to mean "every member of the *N*-th
[species group](keywords/run-setup.md#species-groups)" (first `spgroup:` = `−1`, second = `−2`, …).

### Species groups (`spgroup:`) — define once, thin as a set

`spgroup:` (a single group `{name, species:[…]}`, or a **list** of them) defines named
groups you can then aim a treatment at with the negative code `−N`. The converter emits
each group as a `SPGROUP` card + a member line, **before** the treatments — satisfying
FVS's rule that a group must be declared before the card that references it. Groups are
numbered in the order they appear.

```yaml
format: fvs-stand/v1
variant: SN
stand:
  invyr: 1990
  numcycle: 5
  spgroup:
    - { name: OAKHIC, species: [WO, RO, BO, HI] }   # group −1 : oaks + hickory
    - { name: SOFTWD, species: [LP, SP, VP] }        # group −2 : southern pines
  treatments:
    - thindbh: { year: 2010, dmin: 0, dmax: 99, eff: 1.0, species: -1 }  # thin the oak/hickory group
    - thindbh: { year: 2015, dmin: 0, dmax: 99, species: -2, ba: 80 }    # thin the pine group to 80 ft²/ac
```

unravels to (groups first, in definition order, then the treatments that name them):

```
SPGROUP   OAKHIC
WO RO BO HI
SPGROUP   SOFTWD
LP SP VP
...
THINDBH   2010      0         99        1.0       -1
THINDBH   2015      0         99                  -2                  80
```

`−1` in the first `THINDBH` selects every member of `OAKHIC`; `−2` in the second
selects `SOFTWD`. (In the order-preserving keyword-stream YAML the same thing is written
as an explicit `species_groups:` section — see [KEYWORDS.md](keywords/run-setup.md#species-groups).)

### The `raw_keywords:` escape hatch

The schema above models the common keywords. **Anything else** — the full keyword
space (FFE/`FMIN`, `ECON`, the event monitor, any control card) — rides along in a
`raw_keywords:` list, written in the **keyword-stream entry form** (named `{KW: {…}}`,
positional `{keyword:, params:}`, or verbatim `{raw:}`):

```yaml
stand:
  invyr: 1990
  treatments:
    - thinsdi: { year: 2010, sdi: 200 }             # modeled
  raw_keywords:                                      # not (yet) modeled → verbatim
    - FMIN: {}
    - SIMFIRE: { date: 2005 }
    - END: {}
    - ECON: {}
    - STRTECON: { start: 0, discount_rate: 4 }
    - END: {}
```

`raw_keywords` are emitted **after** the setup and growth cards and **before** the treatments — the right place for extension blocks (`ECON`, FFE/`FMIN`) and the
event monitor, which need only to precede `PROCESS`. (A keyword with a same-stand
ordering dependency on the modeled treatments, e.g. an `SPGROUP` a later `THIN` names,
should use the modeled `spgroup:` key or the keyword-stream YAML form instead.)

### The `treelist:` block

```yaml
treelist:
  format: "(I4,T1,I7,F6.0,...)"   # optional: → TREEFMT + the FORMAT line(s), for a .tre companion
# treelist: {}                    # just emit TREEDATA (inherit the format / use a .csv companion)
```

`format:` is **optional** — it's the `.tre` column *layout*, not something to hand-write.
Omit it (`treelist: {}`) and the stand reads a `.csv` companion, which describes itself, or a `.tre` file in the variant's own
default layout. When a stand with a `.csv` companion is converted to a `.key`, the tool puts a `TREEFMT`
before the first `TREEDATA`, with the layout that the `.csv`→`.tre` conversion writes.
Give `format:` when the `.tre` has another layout (see [§2](#2-tree-input--tre-and-csv)). `treelist:` always emits `TREEDATA`;
the inventory itself is **not** inline — it comes from the companion file resolved by the
keyfile's base name (covered next), so `treelist.format` never selects the *file*. (There is
no `data:`/`file:` key — every stand reads the one companion, which is what makes a
multi-scenario run work.)

### Multi-scenario runs (several stands, one inventory)

A `stands:` list describes **N scenarios of the same stand** — each entry is the same
inventory under a different treatment. They all read the **one** companion tree file
(`<keyfile>.csv`/`.tre`, by base name). Stock FVS reads that file sequentially, so on its
own only the first scenario would get trees; the converter therefore emits a **`REWIND 2`**
before every scenario after the first (this rewinds the tree-data unit so the next stand
re-reads it — exactly the pattern in FVS's own `snt01.key`). FVSjl re-reads the file for
every stand, so `REWIND` has no effect there and the stream is correct for both. An example is
`examples/multiscenario/`: all scenarios start from the same 536 trees per acre. To give scenarios *different* inventories you'd use separate
keyfiles, each with its own companion.

---

## 2. Tree input — `.tre` and `.csv`

`TREEDATA` tells FVS to load the inventory. The records come from a file **resolved by
the keyword file's base name** (input path minus extension):

* `<base>.csv` — used if present (a **self-describing** named-header CSV; no `TREEFMT`
  needed), else
* `<base>.tre` — the fixed-column Fortran file, sliced by the current `TREEFMT`
  (default: the layout of the variant, see [below](#the-treefmt-format-string)).

FVSjl reads trees from other places too, as FVS does: from a file opened with an `OPEN` card, from records written
in the keyword file itself, and from an SQLite database with a `DATABASE` block (see [TOOLS.md](TOOLS.md)).

So `thinsdi.yaml` (or `.key`) loads `thinsdi.csv` if it exists, otherwise `thinsdi.tre`.
This is the only coupling between the keyword file and the tree file — **the tree form
is chosen independently of the keyword form.** Any combination works:

| keyword file   | tree companion   | notes                                           |
|----------------|------------------|-------------------------------------------------|
| `.key`         | `.tre`           | stock-FVS layout                                |
| `.yaml` (either)| `.csv`          | fully modern; `TREEFMT` is ignored for CSV      |
| `.yaml`        | `.tre`           | needs `treelist.format` / a `TREEFMT` keyword   |

### Tree CSV schema

A header row (required, must match exactly) then one row per tree. 25 columns, in this
order — each maps to a fixed-column field of the `.tre` record (`intree.f`):

| CSV column    | FVS var  | type  | meaning                          |
|---------------|----------|-------|----------------------------------|
| `plot`        | ITREI    | int   | point/plot number                |
| `id`          | IDTREE   | int   | tree id                          |
| `tpa`         | PROB     | float | trees per acre represented       |
| `history`     | ITH      | int   | history/status code              |
| `species`     | CSPI     | code  | species (FIA/PLANTS/alpha code)  |
| `dbh`         | DBH      | float | diameter at breast height        |
| `diam_growth` | DG       | float | measured diameter growth         |
| `height`      | HT       | float | total height                     |
| `top_height`  | THT      | float | height to a broken/dead top      |
| `ht_growth`   | HTG      | float | measured height growth           |
| `crown_pct`   | ICR      | int   | crown ratio (percent)            |
| `damage1..6`  | IDAMCD   | int×6 | 3 (agent, severity) damage pairs |
| `mort_code`   | IMC1     | int   | mortality code                   |
| `cut_code`    | KUTKOD   | int   | cut/removal code                 |
| `pest1..5`    | IPVARS   | int×5 | plot data, despite the name: slope, aspect, habitat, topographic position, site preparation (`intree.f:113`) |
| `birth_age`   | ABIRTH   | float | age at birth, if supplied        |

The CSV is a **lossless** image of the parsed `TreeRecord` (numbers compact but exact;
the species code stored stripped). `.tre ↔ .csv` round-trips through
`read_tree_records` / `write_trees_csv` reproduce the same records, so the engine yields
identical results from either.

```
# trees.csv
plot,id,tpa,history,species,dbh,diam_growth,height,top_height,ht_growth,crown_pct,damage1,damage2,damage3,damage4,damage5,damage6,mort_code,cut_code,pest1,pest2,pest3,pest4,pest5,birth_age
1,1,5,1,131,9.1,0,46,0,0,40,0,0,0,0,0,0,0,0,0,0,0,0,0,0
```

The `.tre` FORMAT (the column layout) is **only** needed for fixed-column `.tre` files;
a `.csv` carries its own column meaning in the header, so `TREEFMT` / `treelist.format`
is irrelevant when a CSV companion is used.

When a `.csv` is converted to a `.tre`, the tool uses the usual layout if every value survives in it. That layout has one column for the
crown (a class, not percent) and one decimal for the diameter, so many files need more room. Those get a wider layout
(`WIDE_TREE_FORMAT` in `src/io/treedata.jl`), and the tool says so: the keyword file then needs the `TREEFMT` card with that layout, which the
conversion of the keyword file writes too. A layout of your own goes into the `[tree-format]` argument; the tool warns if values are lost in it.

### The TREEFMT FORMAT string

A `.tre` file is fixed-column: each tree is one line, and a tree's fields sit in
specific **column ranges**. A Fortran **FORMAT string** says where. It is the same
string FVS uses on a `TREEFMT` card (the `treelist.format` value in the semantic YAML),
and it is parsed by `src/io/treedata.jl`. The default layout of every variant except BC and ON is:

```
(I4,T1,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,F4.1,I1,3(I2,I2),2I1,I2,2I3,2I1,F3.0)
```

BC and ON read metric trees (cm and m) with one decimal, so their default has wider fields:

```
(I4,T1,I7,F6.0,I1,A3,F5.1,F4.1,2F5.1,F5.1,I1,3(I2,I2),2I1,I2,2I3,2I1,F3.0)
```

The descriptors used:

| descriptor | meaning |
|------------|---------|
| `Iw`       | integer in the next `w` columns |
| `Fw.d`     | real in the next `w` columns; if the text has no `.`, `d` implied decimals (e.g. `F4.1` reads `"  91"` as `9.1`) |
| `Aw`       | character string in the next `w` columns (the species code) |
| `Tn`       | **tab**: jump to absolute column `n` (no field read) |
| `nX`       | skip `n` columns |
| `n(...)`   | repeat the group `n` times — e.g. `3(I2,I2)` = the 6 damage fields |
| `nFw.d`    | repeat a descriptor `n` times — e.g. `2F3.0` = two `F3.0` floats |

The descriptors are consumed **left to right**, advancing a column cursor, and produce
the 25 fields in the [Tree CSV schema](#tree-csv-schema) order (`plot, id, tpa, …`). So
the default reads `plot` from cols 1–4 (`I4`), then `T1` jumps **back to column 1** and
`id` is read from cols 1–7 (`I7`) — the layout **overlaps** the 4-col
plot and the 7-col id (a small id sits inside the plot's columns; a wide id fills the
full 7). `tpa` is then `F6.0` from cols 8–13, and so on. To author a `.tre` by hand,
match each value to its descriptor's columns; or just use the `.csv` form, which needs
no FORMAT at all.

---

## 3. Species codes

The `species` field (`.tre`/`.csv` column 5) accepts any of three codes: the FVS two-letter code, the
FIA number, or the USDA PLANTS symbol. FVSjl turns them all into the variant's own species number. A species
that the variant does not have is mapped to a similar one, as in FVS. Keywords that take a `species` accept the FVS code, a species
number, `0` or `ALL` for every species, or the name or negative number of a
[species group](keywords/run-setup.md#species-groups).

**Every variant has its own list**, from 11 species (KT) to 108 (NE). The lists are in
`data/<variant>/species_coefficients.csv`. As an example, the 90 species of the Southern variant (SN):

| # | FVS | common name | FIA | PLANTS |
|---|-----|-------------|-----|--------|
| 1 | FR | fir | 010 | ABIES |
| 2 | JU | eastern redcedar | 057 | JUNIP |
| 3 | PI | spruce | 090 | PICEA |
| 4 | PU | sand pine | 107 | PICL |
| 5 | SP | shortleaf pine | 110 | PIEC2 |
| 6 | SA | slash pine | 111 | PIEL |
| 7 | SR | spruce pine | 115 | PIGL2 |
| 8 | LL | longleaf pine | 121 | PIPA2 |
| 9 | TM | Table Mountain pine | 123 | PIPU5 |
| 10 | PP | pitch pine | 126 | PIRI |
| 11 | PD | pond pine | 128 | PISE |
| 12 | WP | eastern white pine | 129 | PIST |
| 13 | LP | loblolly pine | 131 | PITA |
| 14 | VP | Virginia pine | 132 | PIVI2 |
| 15 | BY | baldcypress | 221 | TADI2 |
| 16 | PC | pondcypress | 222 | TAAS |
| 17 | HM | eastern hemlock | 260 | TSUGA |
| 18 | FM | Florida maple | 311 | ACBA3 |
| 19 | BE | boxelder | 313 | ACNE2 |
| 20 | RM | red maple | 316 | ACRU |
| 21 | SV | silver maple | 317 | ACSA2 |
| 22 | SM | sugar maple | 318 | ACSA3 |
| 23 | BU | buckeye | 330 | AESCU |
| 24 | BB | birch | 370 | BETUL |
| 25 | SB | sweet birch | 372 | BELE |
| 26 | AH | American hornbeam | 391 | CACA18 |
| 27 | HI | hickory | 400 | CARYA |
| 28 | CA | catalpa | 450 | CATAL |
| 29 | HB | hackberry | 460 | CELTI |
| 30 | RD | eastern redbud | 471 | CECA4 |
| 31 | DW | flowering dogwood | 491 | COFL2 |
| 32 | PS | common persimmon | 521 | DIVI5 |
| 33 | AB | American beech | 531 | FAGR |
| 34 | AS | ash | 540 | FRAXI |
| 35 | WA | white ash | 541 | FRAM2 |
| 36 | BA | black ash | 543 | FRNI |
| 37 | GA | green ash | 544 | FRPE |
| 38 | HL | honeylocust | 552 | GLTR |
| 39 | LB | loblolly-bay | 555 | GOLA |
| 40 | HA | silverbell | 580 | HALES |
| 41 | HY | American holly | 591 | ILOP |
| 42 | BN | butternut | 601 | JUCI |
| 43 | WN | black walnut | 602 | JUNI |
| 44 | SU | sweetgum | 611 | LIST2 |
| 45 | YP | yellow-poplar | 621 | LITU |
| 46 | MG | magnolia | 650 | MAGNO |
| 47 | CT | cucumbertree | 651 | MAAC |
| 48 | MS | southern magnolia | 652 | MAGR4 |
| 49 | MV | sweetbay | 653 | MAVI2 |
| 50 | ML | bigleaf magnolia | 654 | MAMA2 |
| 51 | AP | apple | 660 | MALUS |
| 52 | MB | mulberry | 680 | MORUS |
| 53 | WT | water tupelo | 691 | NYAQ2 |
| 54 | BG | blackgum | 693 | NYSY |
| 55 | TS | swamp tupelo | 694 | NYBI |
| 56 | HH | eastern hophornbeam | 701 | OSVI |
| 57 | SD | sourwood | 711 | OXAR |
| 58 | RA | redbay | 721 | PEBO |
| 59 | SY | sycamore | 731 | PLOC |
| 60 | CW | cottonwood | 740 | POPUL |
| 61 | BT | bigtooth aspen | 743 | POGR4 |
| 62 | BC | black cherry | 762 | PRSE2 |
| 63 | WO | white oak | 802 | QUAL |
| 64 | SO | scarlet oak | 806 | QUCO2 |
| 65 | SK | southern red oak | 812 | QUFA |
| 66 | CB | cherrybark oak | 813 | QUPA5 |
| 67 | TO | turkey oak | 819 | QULA2 |
| 68 | LK | laurel oak | 820 | QULA3 |
| 69 | OV | overcup oak | 822 | QULY |
| 70 | BJ | blackjack oak | 824 | QUMA3 |
| 71 | SN | swamp chestnut oak | 825 | QUMI |
| 72 | CK | chinkapin oak | 826 | QUMU |
| 73 | WK | water oak | 827 | QUNI |
| 74 | CO | chestnut oak | 832 | QUPR2 |
| 75 | RO | northern red oak | 833 | QURU |
| 76 | QS | Shumard oak | 834 | QUSH |
| 77 | PO | post oak | 835 | QUST |
| 78 | BO | black oak | 837 | QUVE |
| 79 | LO | live oak | 838 | QUVI |
| 80 | BK | black locust | 901 | ROPS |
| 81 | WI | willow | 920 | SALIX |
| 82 | SS | sassafras | 931 | SAAL5 |
| 83 | BD | basswood | 950 | TILIA |
| 84 | EL | elm | 970 | ULMUS |
| 85 | WE | winged elm | 971 | ULAL |
| 86 | AE | American elm | 972 | ULAM |
| 87 | RL | slippery elm | 975 | ULRU |
| 88 | OS | other softwood | 299 | 2TN |
| 89 | OH | other hardwood | 998 | 2TB |
| 90 | OT | other tree | 999 | 2TREE |

The **FIA** column is the standard USDA-FS Forest Inventory & Analysis species code; the
**PLANTS** column is the USDA PLANTS symbol (the scientific-name identifier). The common
names are a convenience gloss — the codes are authoritative. (Common-name spelling is not
parsed; only the FVS/FIA/PLANTS codes are accepted in the `species` field.)

---

## 4. The `.sum` summary output

Running a stand gives the **`.sum`** summary: one block per stand, each a `-999` header line followed by **one row
per cycle**. FVSjl writes the same layout as live FVS. Most example folders contain two versions:

| file | produced by |
|------|-------------|
| `<name>.fvsjl.sum` | FVSjl, from the `.yaml` + `.csv` |
| `<name>.fvssn.sum` | live FVS (SN), from the equivalent `.key` + `.tre` |

These example files are from the summer of 2026 or earlier. Some volumes in them differ by 1 cubic foot; the comparison of the
current code with live FVS is in [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md). The time in the `-999` header differs per
run, so compare the data rows.

**Header line** — `-999  <#periods>  <StandID>  <MgmtID>  <SampleWt>  <Variant>  <Date>  <Time>  …  <#plots>`
(`SampleWt` in Fortran `E15.7`, e.g. `0.1100000E+02` = 11.0).

**Data row** — one per cycle, 29 fields in five groups (a field is `0` when not applicable,
e.g. the removal columns outside a thinning cycle):

| # | field | meaning |
|---|-------|---------|
| | | **Identity + start-of-period stand** (live, *before* any thinning this cycle) |
| 1 | Year | calendar year of the cycle boundary |
| 2 | Age | stand age (yrs) |
| 3 | Tpa | live trees per acre |
| 4 | BA | basal area (ft²/ac) |
| 5 | SDI | stand density index |
| 6 | CCF | crown competition factor |
| 7 | TopHt | top height (ft) |
| 8 | QMD | quadratic mean diameter (in) |
| 9 | TCuFt | total cubic-foot volume / ac |
| 10 | MCuFt | merchantable cubic ft / ac |
| 11 | SCuFt | sawtimber cubic ft / ac |
| 12 | BdFt | board feet / ac (Scribner) |
| | | **Removed by treatment this period** (0 if no cut) |
| 13 | RTpa | removed trees / acre |
| 14 | RTCuFt | removed total cubic ft |
| 15 | RMCuFt | removed merch cubic ft |
| 16 | RSCuFt | removed sawtimber cubic ft |
| 17 | RBdFt | removed board feet |
| | | **After-treatment stand** (= the start columns when no cut occurred) |
| 18 | ATBA | basal area after treatment |
| 19 | ATSDI | SDI after treatment |
| 20 | ATCCF | CCF after treatment |
| 21 | ATTopHt | top height after treatment |
| 22 | ATQMD | QMD after treatment |
| | | **Growth (this period) + classification** |
| 23 | PrdLen | period length (yrs) |
| 24 | Accret | periodic annual accretion (cuft/ac/yr) |
| 25 | Mort | periodic annual mortality (cuft/ac/yr) |
| 26 | MAI | mean annual increment (cuft/ac/yr) |
| 27 | ForType | forest-type code |
| 28 | SizeCls | size class |
| 29 | StkCls | stocking class |

**BC and ON** print metric values per hectare (cm, m, m³) and leave out the two sawtimber cubic columns `SCuFt` and
`RSCuFt`, so their rows have 27 fields, as in live FVS.

For a multi-scenario file the blocks appear in scenario order; e.g.
`examples/multiscenario/stand.fvsjl.sum` has four blocks, all starting from the identical
inventory (row 1 of each), then diverging by treatment.

### The modern CSV summary (`output_format: csv`)

The same data can be written as a **CSV with named columns**: one header row, then one row per stand and cycle. The
first three columns are `StandID`, `MgmtID` and `Title`, so several stands fit in one table:

```
StandID,MgmtID,Title,Year,Age,Tpa,BA,SDI,CCF,TopHt,QMD,TCuFt,MCuFt,SCuFt,BdFt,RTpa,RTCuFt,RMCuFt,RSCuFt,RBdFt,ATBA,ATSDI,ATCCF,ATTopHt,ATQMD,PrdLen,Accret,Mort,MAI,ForType,SizeCls,StkCls
SCENARIO1,NONE,control - no action,1990,60,536,77,160,218,63,5.1,1368,1149,68,285,0,0,0,0,0,77,160,218,63,5.1,5,112,9,19.1,520,2,2
```

The other columns are the 29 above. Select it with the YAML's `output_format: csv`, the `run_keyfile(...; output=:csv)`
argument, or the CLI's `--output csv`. Example: `examples/multiscenario/stand.fvsjl.sum.csv`.

### Running a stand from the command line

A `.key`/`.tre` carries neither a variant nor an output preference, so the run CLI takes
both as flags (a YAML's `variant:`/`output_format:` are used when the flag is omitted; a flag
overrides):

```bash
julia --project bin/fvsjl-run.jl <key.{key,yaml}> [--variant CODE] [--output sum|csv|out] [-o out]

# legacy .key run as Southern, .sum to stdout (the defaults):
julia --project bin/fvsjl-run.jl examples/multistand/multistand.key
# same stand, modern CSV to a file:
julia --project bin/fvsjl-run.jl examples/multistand/multistand.key --output csv -o out.csv
# a .key run as Northeast (any of the 24 codes):
julia --project bin/fvsjl-run.jl net01.key --variant NE
```

`--output mainout` prints FVS's whole main text report (`.out`); `--output out` prints only its carbon, cover and root disease tables.

---

## Running & converting — commands

The engine reads a `.key` **or** a `.yaml` (either flavor) directly; the tree companion
(`.tre`/`.csv`) is found by base name. A runnable script that exercises all of the below
is [`../examples/convert_and_run.sh`](../../examples/convert_and_run.sh).

**Run a stand** (prints the `.sum`):

```bash
# legacy .key (+ thinba.tre)             |  semantic YAML (+ thinsdi.csv)
julia --project=. -e 'using FVSjl; print(run_keyfile("examples/thinba/thinba.key"))'
julia --project=. -e 'using FVSjl; print(run_keyfile("examples/semantic/thinsdi.yaml"))'
# save it instead of printing:
julia --project=. -e 'using FVSjl; write("out.sum", run_keyfile("examples/semantic/multistand.yaml"))'
```

**Convert** (direction inferred from the extensions; `bin/fvsjl-translate.jl <src> <dst>`):

```bash
JL='julia --project=.'

# keywords: .key  ->  .yaml   (and back).  Works for BOTH yaml flavors on the way back.
$JL bin/fvsjl-translate.jl examples/thinba/thinba.key      thinba.yaml      # keyword-stream YAML
$JL bin/fvsjl-translate.jl examples/thinba/thinba.key      thinba.yaml --flat   # legacy flat list
$JL bin/fvsjl-translate.jl thinba.yaml                     thinba.key       # YAML -> .key (stock FVS)
$JL bin/fvsjl-translate.jl examples/semantic/thinsdi.yaml  thinsdi.key      # SEMANTIC YAML -> .key

# trees: .tre  ->  .csv   (and back).  Pass the FORMAT for a non-default .tre layout:
FMT='(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)'
$JL bin/fvsjl-translate.jl examples/thinba/thinba.tre      thinba.csv "$FMT"
$JL bin/fvsjl-translate.jl thinba.csv                      thinba.tre "$FMT"
```

> A semantic-YAML → `.key` conversion **unravels** the declarative stand into keyword
> cards in the canonical order; `.key` → YAML emits the order-preserving keyword-stream
> form (there is no `.key` → *semantic* direction — the semantic form is for authoring).
