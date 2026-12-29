# FVSjl command-line tools & workflows

_Last checked against the code on 2026-12-29._

The command `fvsjl` runs a stand, converts its files between the old and the new form, draws its pictures, and
writes stands from an FIA (Forest Inventory and Analysis) database to files. [Install and first run](GETTING_STARTED.md) puts it on your path;
`fvsjl` alone lists what it can do. FVSjl reads both forms directly. Conversion is
only needed to give a stand to stock FVS or to make an old stand easier to read.

| command | what it does |
|------|--------------|
| [`fvsjl run`](#1-run-a-stand--fvsjl-run) | run a stand (`.key`/`.yaml` + `.tre`/`.csv`) and write its `.sum`/CSV summary |
| [`fvsjl convert`](#2-convert-between-forms--fvsjl-translate) | convert `.key ↔ .yaml` and `.tre ↔ .csv`, both ways |
| [`fvsjl export`](#4-export-fvs-ready-fia-plots-to-files--fvsjl-fia-export) | export FVS-ready **FIA plots (by CN)** to standalone stand files |
| `fvsjl pictures` | draw the `.svs` stand pictures of a run as `.svg` images |
| `fvsjl variants` | show or choose the variants whose compiled model is kept, so that runs start in seconds |

Two supporting references: **[FORMATS.md](FORMATS.md)** (the file formats — both YAML
flavors, the tree `.tre`/`.csv`, the `.sum`) and **[KEYWORDS.md](KEYWORDS.md)** (every
keyword). Runnable examples are under [`../examples/`](../../examples/) (see
[`examples/convert_and_run.sh`](../../examples/convert_and_run.sh) and
[`examples/fia/`](../../examples/fia/)).

The examples are run in the folder of the repository. Without the command, `fvsjl run` is `julia --project bin/fvsjl-run.jl`, and in the same way
`convert` is `bin/fvsjl-translate.jl`, `export` is `bin/fvsjl-fia-export.jl` and `pictures` is `bin/fvsjl-svs.jl`.

---

## The input files

A stand is **keywords** (what to run) plus **trees** (the inventory). Each comes in an old
fixed-column form and a new readable form:

| role | legacy | modern | who reads it |
|------|--------|--------|--------------|
| keywords | `stand.key` | `stand.yaml` | `run_keyfile`, `each_stand` (auto-detect by extension) |
| trees | `stand.tre` | `stand.csv` | found beside the keyword file by base name; `read_tree_records` auto-detects |

The tree file is located by **base name**: `run_keyfile("x.yaml")` reads `x.csv` (or `x.tre`)
sitting next to it. So a modern run is `x.yaml` + `x.csv`; a legacy run is `x.key` + `x.tre`;
mixing (`x.yaml` + `x.tre`) also works. If both tree files exist, the `.csv` is used.

> **Does the driver understand YAML/CSV directly?** **Yes.** `_keyword_reader` dispatches on
> the extension — `.yaml`/`.yml` → the YAML reader, else the `.key` lexer — and
> `read_tree_records` dispatches `.csv` → the CSV reader, else `.tre`. So
> `run_keyfile("stand.yaml")` and `fvsjl run stand.yaml` run a modern stand with **no
> conversion step**. The YAML also carries its own `variant:` / `output_format:`, so a
> `.yaml` is self-describing (a `.key` is not — it needs `--variant` at run time).

---

## 1. Run a stand — `fvsjl-run`

```bash
fvsjl run <stand.{key,yaml}> [--variant CODE] [--output sum|csv|out|mainout] [-o outfile]
```

The same script takes the arguments of FVS (`--keywordfile=`, `--stoppoint=`, `--restart=`): see [COMMAND_LINE.md](COMMAND_LINE.md).

`CODE` is any of the 24 variant codes ([PORT_STATUS.md](../status/PORT_STATUS.md#variants)); the default is `SN`. 

Runs the stand and writes its summary to stdout (or `-o` file). A `.key`/`.tre` carries
neither a variant nor an output preference, so those are flags; a `.yaml`'s `variant:`/
`output_format:` supply them when the flag is omitted (an explicit flag always wins).

```bash
# legacy .key (reads thinba.tre beside it), .sum to stdout — the defaults:
fvsjl run examples/thinba/thinba.key

# modern: YAML keywords + CSV trees, no conversion, modern CSV summary to a file:
fvsjl run examples/semantic/thinsdi.yaml --output csv -o thinsdi.sum.csv

# a .key run as Northeast:
fvsjl run net01.key --variant NE
```

`--output` choices:

| value | result |
|---|---|
| `sum` | the fixed-column summary of FVS (default) |
| `csv` | the same numbers with named columns ([FORMATS.md](FORMATS.md#4-the-sum-summary-output)) |
| `mainout` | the whole main text report of FVS (`.out`); the tree lists, snag list and other text files are written next to the keyword file |
| `out` | only the carbon, cover and root disease tables of that report. Empty if the run asks for none of them |

Every run also writes an SQLite file, as FVS does: the one named by `DSNOUT`, or `FVSOut.db` in the current directory. Even without a
`DATABASE` block it holds `FVS_Cases`, `FVS_InvReference` and `FVS_Error`.

In Julia the same is `run_keyfile(path; variant=…, output=…)`. A file with several stands gives one `.sum` block per stand.
`run_keyfile` can also return FVS's exit status through the keyword `status = Ref(0)`; the tool itself exits with 1 only when the
run stops with a Julia error.

---

## 2. Convert between forms — `fvsjl-translate`

```bash
fvsjl convert <src> <dst> [tree-format] [--flat]
```

Direction is inferred from the extensions. The round-trip is **lossless** (a re-converted
file simulates byte-identically):

```bash
# keywords: legacy .key  ->  order-aware hierarchical YAML   (and back)
fvsjl convert examples/thinba/thinba.key   thinba.yaml
fvsjl convert thinba.yaml                  thinba.key      # --flat for a flat list

# trees:    legacy .tre   ->  named-column CSV               (and back)
fvsjl convert examples/thinba/thinba.tre   thinba.csv
fvsjl convert thinba.csv                   thinba.tre

# the SEMANTIC YAML (format: fvs-stand/v1) unravels to a .key for stock FVS:
fvsjl convert examples/semantic/thinsdi.yaml  thinsdi.key
```

`tree-format` (3rd arg) overrides the `.tre` FORTRAN FORMAT for `.tre ↔ .csv` on a stand
whose `TREEFMT` is non-default. The default is the layout of all variants but BC and ON, so give it for those two
([FORMATS.md](FORMATS.md#the-treefmt-format-string)). The two YAML *flavors* — the
order-preserving *keyword-stream* form and the declarative *semantic* (`fvs-stand/v1`) form
— are both read directly and both convert to `.key`; see [FORMATS.md](FORMATS.md).

> **Does the conversion tool need to be run before a stand can be used?** **No.** The engine
> reads `.yaml`/`.csv` natively (§1). Use `fvsjl-translate` only to hand a modern stand to
> **stock FVS** (which needs `.key`/`.tre`), or to modernize a legacy stand for readability.

---

## 3. Run directly from FVS-ready FIA plots (CNs)

FVSjl's `DATABASE`/`DSNin` keyword block reads a stand + tree list straight out of an
FVS-ready FIA SQLite database at run time, without intermediate files. The FIA tests use this path. Point `DSNin` at the database and give the two
`StandSQL`/`TreeSQL` queries; `%StandID%` is filled from `STDIDENT`:

```text
STDIDENT
232388261010854
DATABASE
DSNin
/path/to/SQLITE_FIADB_ENTIRE.db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE  10
ECHOSUM
PROCESS
STOP
```

Run it like any other keyfile: `fvsjl run fromcn.key`. To run *many* CNs this way
without hand-writing a query per CN — or to get **portable files** that no longer need the
database — use the export tool below.

---

## 4. Export FVS-ready FIA plots to files — `fvsjl-fia-export`

```bash
fvsjl export <fia.db> <CN | @cnfile | CN1,CN2,…> [outdir] \
      [--variant CODE] [--format key|yaml] [--numcycle N] [--validate]
```

Given an FVS-ready FIA SQLite database and one or more stand **CNs**, it writes for **each
CN** a self-contained stand that runs with **no database**:

- `<outdir>/<CN>.key` + `<CN>.tre`  — legacy fixed-column (**default**)
- `<outdir>/<CN>.yaml` + `<CN>.csv` — modern readable (`--format yaml`)

The setup cards (`STDIDENT`/`STDINFO`/`LOCATE`/`DESIGN`/`SITECODE`/`INVYEAR`/`GROWTH`/`BAMAX`/`SDIMAX`/`NUMCYCLE`) are
materialized from the `FVS_STANDINIT_COND` columns — the same fields the native reader
consumes — and the tree records come straight from `FVS_TREEINIT_COND`. The output is
portable: run it with `fvsjl-run`, convert it with `fvsjl-translate`, share it, archive it.

```bash
# one CN → a standalone legacy stand you can run anywhere:
fvsjl export SQLITE_FIADB_ENTIRE.db 163384065010854 out/
fvsjl run out/163384065010854.key            # runs with no DB

# a list of CNs → modern yaml/csv, self-describing variant, with a fidelity check:
fvsjl export SQLITE_FIADB_ENTIRE.db @cns.txt out/ --format yaml --validate

# a comma-separated list, run as Central States, 20 cycles:
fvsjl export fia.db 100,101,102 out/ --variant CS --numcycle 20
```

**Performance.** The FVS-ready master (e.g. `SQLITE_FIADB_ENTIRE.db`, ~1.5 M rows) is **not
indexed on `STAND_CN`**, so the tool first builds a small **in-memory indexed working set**
of just the requested CNs (one scan of the master, then O(log n) lookups). The master is
opened **read-only** (`mode=ro&immutable=1`) and never modified.

**Check (`--validate`).** The tool also runs the same CN through the `DATABASE` reader (§3), compares the two `.sum` results line by line and shows the
first line that differs. The database run always uses 10 cycles, so use `--validate` with the default `--numcycle`. In a check of 106 stands in all 24 variants
all lines were the same, in FVSjl and in the Fortran program.

Some columns have no place in these files: surface fuels (`FUEL_…`, `PHOTO_…`), `CULL`, `DECAYCD`, `WDLND_STEMS`, and the forest and model type.
The tool names those that the stand has. They matter for fire, biomass and the volume of rotten trees; use the `DATABASE` reader then.

A worked, runnable demo is in [`examples/fia/export_and_run.sh`](../../examples/fia/export_and_run.sh).

---

## Cheat-sheet

```bash
# RUN
fvsjl run stand.key                          # legacy
fvsjl run stand.yaml                          # modern (self-describing)
fvsjl run stand.key --variant NE --output csv -o s.csv

# CONVERT (both ways)
fvsjl convert stand.key  stand.yaml         # keywords .key <-> .yaml
fvsjl convert stand.tre  stand.csv          # trees    .tre <-> .csv

# FROM FIA CNs
fvsjl export fia.db 163384065010854 out/                 # -> out/<CN>.key + .tre
fvsjl export fia.db @cns.txt out/ --format yaml --validate  # -> .yaml + .csv
fvsjl run out/163384065010854.key            # then run the exported stand
```

## Developer scripts

`tools/` holds scripts for working on FVSjl itself, not for running stands. `tools/gen_callgraph.js` makes the clickable
call graph ([call_graph.html](../design/call_graph.html)); most others extract coefficient tables from the Fortran source into `data/`.
The scripts that compare FVSjl with live FVS are in `test/harness/`.
