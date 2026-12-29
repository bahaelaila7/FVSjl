# Command-line tools

_Last checked against the code on 2026-12-29._

The command `fvsjl` runs a stand, converts its files between the legacy and the modern form, draws its pictures, and
writes stands from an FIA (Forest Inventory and Analysis) database to files. Its installation is described in [Installation and first run](GETTING_STARTED.md);
`fvsjl` without arguments lists all commands. FVSjl reads both forms directly. Conversion is
only needed to use a stand with stock FVS or to make a legacy file easier to read.

| command | description |
|------|--------------|
| [`fvsjl run`](#1-run-a-stand--fvsjl-run) | run a stand (`.key`/`.yaml` + `.tre`/`.csv`) and write its `.sum`/CSV summary |
| [`fvsjl convert`](#2-convert-between-forms--fvsjl-translate) | convert `.key ↔ .yaml` and `.tre ↔ .csv`, both ways |
| [`fvsjl export`](#4-export-fvs-ready-fia-plots-to-files--fvsjl-fia-export) | export FVS-ready **FIA plots (by CN)** to standalone stand files |
| `fvsjl pictures` | draw the `.svs` stand pictures of a run as `.svg` images |
| `fvsjl variants` | show or choose the variants whose compiled model is kept, so that runs start in seconds |

See also **[FORMATS.md](FORMATS.md)** (the file formats: both YAML
forms, the tree files `.tre`/`.csv` and the `.sum`) and **[KEYWORDS.md](KEYWORDS.md)** (all
keywords). Runnable examples are available in [`../examples/`](../../examples/) (see
[`examples/convert_and_run.sh`](../../examples/convert_and_run.sh) and
[`examples/fia/`](../../examples/fia/)).

The examples are run in the folder of the repository. If the `fvsjl` command is not installed, use `julia --project bin/fvsjl-run.jl` in place of `fvsjl run`; correspondingly,
`convert` is `bin/fvsjl-translate.jl`, `export` is `bin/fvsjl-fia-export.jl` and `pictures` is `bin/fvsjl-svs.jl`.

---

## The input files

A stand consists of **keywords** (the instructions for the run) and **trees** (the inventory). Each is available in a legacy
fixed-column form and a modern form:

| role | legacy | modern | read by |
|------|--------|--------|--------------|
| keywords | `stand.key` | `stand.yaml` | `run_keyfile`, `each_stand` (auto-detect by extension) |
| trees | `stand.tre` | `stand.csv` | found beside the keyword file by base name; `read_tree_records` auto-detects |

The tree file is located by **base name**: `run_keyfile("x.yaml")` reads `x.csv` (or `x.tre`)
in the same folder. A modern run is therefore `x.yaml` + `x.csv`; a legacy run is `x.key` + `x.tre`;
mixing (`x.yaml` + `x.tre`) also works. If both tree files exist, the `.csv` is used.

> **YAML and CSV files are read directly.** `_keyword_reader` selects the reader by
> the extension — `.yaml`/`.yml` → the YAML reader, else the `.key` lexer — and
> `read_tree_records` selects the CSV reader for `.csv`, otherwise the `.tre` reader. Therefore
> `run_keyfile("stand.yaml")` and `fvsjl run stand.yaml` run a modern stand **without
> conversion**. The YAML also carries its own `variant:` / `output_format:`, so a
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
`output_format:` supply them when the flag is omitted (an explicit flag always takes precedence).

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
| `mainout` | the complete main text report of FVS (`.out`); the tree lists, snag list and other text files are written next to the keyword file |
| `out` | only the carbon, cover and root disease tables of that report. Empty if the run asks for none of them |

Every run also writes an SQLite file, as FVS does: the one named by `DSNOUT`, or `FVSOut.db` in the current directory. Even without a
`DATABASE` block it holds `FVS_Cases`, `FVS_InvReference` and `FVS_Error`.

The equivalent Julia function is `run_keyfile(path; variant=…, output=…)`. A file with several stands gives one `.sum` block per stand.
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
whose `TREEFMT` is non-default. The default is the layout of all variants but BC and ON, so it must be specified for these two
([FORMATS.md](FORMATS.md#the-treefmt-format-string)). The two YAML *forms* — the
order-preserving *keyword-stream* form and the declarative *semantic* (`fvs-stand/v1`)
form — are both read directly and can both be converted to `.key`; see [FORMATS.md](FORMATS.md).

> **Conversion is not required before a run.** The engine
> reads `.yaml`/`.csv` directly (§1). Use `fvsjl-translate` only to use a modern stand with
> **stock FVS** (which needs `.key`/`.tre`), or to convert a legacy stand for better readability.

---

## 3. Run directly from FVS-ready FIA plots (CNs)

FVSjl's `DATABASE`/`DSNin` keyword block reads a stand and its tree list directly from an
FVS-ready FIA SQLite database at run time, without intermediate files. The FIA tests use this path. Set `DSNin` to the database and specify the two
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

Run it like any other keyword file: `fvsjl run fromcn.key`. To run many CNs
without writing a query for each, or to obtain **portable files** that no longer require the
database, use the export tool described below.

---

## 4. Export FVS-ready FIA plots to files — `fvsjl-fia-export`

```bash
fvsjl export <fia.db> <CN | @cnfile | CN1,CN2,…> [outdir] \
      [--variant CODE] [--format key|yaml] [--numcycle N] [--validate]
```

`--variant` is needed only if the database does not give the variant of the stands (column `VARIANT`) or another one is to be used.

Given an FVS-ready FIA SQLite database and one or more stand **CNs**, it writes for **each
CN** a self-contained stand that runs with **no database**:

- `<outdir>/<CN>.key` + `<CN>.tre`  — legacy fixed-column (**default**)
- `<outdir>/<CN>.yaml` + `<CN>.csv` — modern (`--format yaml`)

The setup cards (`STDIDENT`/`STDINFO`/`LOCATE`/`DESIGN`/`SITECODE`/`INVYEAR`/`GROWTH`/`BAMAX`/`SDIMAX`/`NUMCYCLE`) are
created from the `FVS_STANDINIT_COND` columns, the same fields that the native reader
uses, and the tree records are taken from `FVS_TREEINIT_COND`. The output is
portable: it can be run with `fvsjl-run`, converted with `fvsjl-translate`, shared and archived.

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
all lines were the same, in FVSjl and in the Fortran program. In a later check of 40 stands in Idaho, 35 were the same; the other five differ because of the period of measured height growth (see below).

Some columns cannot be represented in these files: surface fuels (`FUEL_…`, `PHOTO_…`), `CULL`, `DECAYCD`, `WDLND_STEMS`, the forest and model type,
and the period of measured height growth of small trees (`HTG_MEASURE`), for which FVS assumes 5 years in a keyword file.
The tool lists those that the stands contain. They affect fire, biomass, the volume of rotten trees and the growth in the first cycles; in these cases use the `DATABASE` reader.

A complete example is available in [`examples/fia/export_and_run.sh`](../../examples/fia/export_and_run.sh).

---

## Command summary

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

`tools/` contains scripts for the development of FVSjl, not for running stands. `tools/gen_callgraph.js` generates the interactive
call graph ([call_graph.html](../design/call_graph.html)); most others extract coefficient tables from the Fortran source into `data/`.
The scripts that compare FVSjl with live FVS are in `test/harness/`.
