# Functions

Everything a program normally needs. The [library guide](LIBRARY.md) explains how it fits together, also from Python and R.
This page is written by `tools/gen_api_page.jl` from the documentation in the source; in Julia, `?run_keyfile` shows the same.

## Run stands

Start here: `run_keyfile` does a whole run.

```julia
using FVSjl
print(run_keyfile("grow.yaml"; output = :csv))
```

### run_keyfile

`run_keyfile(keypath; variant = nothing, output = nothing, status = nothing, ...) -> String`

Run every stand of a keyword file (`.key` or `.yaml`) and return the results as text. The tree file has the same name and lies beside it.

- `variant`: for example `InlandEmpire()`. Without it the `variant:` line of the `.yaml` file counts, else Southern.
- `output`: what is returned
  - `:sum`: FVS's summary, one line per cycle (the default)
  - `:csv`: the same as a table with headings
  - `:mainout`: FVS's main report (`.out`). The text files of TREELIST, CUTLIST, ATRTLIST (`.trl`), FVSSTAND (`.fst`) and SNAGOUT (`.sng`) are written next
    to the keyword file
  - `:out`: only the carbon, cover and bark beetle tables of the report
- `status`: a `Ref(0)` that receives FVS's exit code: 0, 10 after a warning, 20 after an error, 30 after a severe one
- `report`: a stream that receives the text of `:out` as well
- `date`, `time`: the stamp in the header, for runs that must give the same text again

Database tables, pictures and other files are written where the keywords say. Stands share nothing, so several calls can run at the same time in
different threads.

### run_landscape

`run_landscape(keypath; variant, faithful = true, date, time, pause_file, system = true) -> NamedTuple`

Run a PPE master keyword file (ADDSTAND … PROJECT … YIELDS), from the folder it is in. Returns

  * `out` — the main report; `sum` — the summary file (unit 4: COPYSUM, COPYCOMP); `units` — every other unit written to; `bml`, `bmc` — the pine beetle's
    landscape tables, also written next to the keyword file;
  * `notes` — the progress notes FVS shows on the terminal; `status` — the program's exit status; `run` — the `PpeRun` itself.

A unit the keyword file opened with OPEN is also written to that file. `pause_file` takes the place of FVS's direct access file: PAUSE
writes it, RESTORE reads it. SYSTEM cards and external stand selection run programs, as FVS does; `system = false` leaves them out.

### run_landscape_files

`run_landscape_files(keypath; kwargs...) -> exit status`

`run_landscape`, with its texts written next to the keyword file as the FVS program does: `<stem>.out`, `<stem>.sum`, and `<stem>.fort.<unit>` for a unit
that no OPEN card named. The progress notes go to the terminal.

### each_stand

`each_stand(keypath; variant=Southern(), faithful=true) -> Vector{StandState}`

Every stand of the keyword file, read at once and not projected (`run_keyfile` takes them one by one from a `StandReader`).

### fvs_main

`fvs_main(args; variant, ask) -> exit status`

The program FVS (base/main.f90) with the arguments `args`. The exit status is ten times ICCODE, as with FVS, which also says `STOP 20` and the like.

## Convert files

Between FVS's own files and the readable ones. [File formats](FORMATS.md) describes them.

### translate_io

`translate_io(src, dst; tree_fmt=nothing) -> dst`

Translate one input file between the legacy and modern forms, picking the direction from
the source/destination extensions: `.key`↔`.yaml` for keywords, `.tre`↔`.csv` for trees.
The engine reads either form directly; this is the user-facing converter (`bin/
fvsjl-translate.jl`) for moving a stand to the readable format or back for legacy FVS.

### convert_key_to_yaml

`convert_key_to_yaml(key, yaml) -> yaml`

Translate a legacy `.key` file into the readable, order-preserving YAML form.

### convert_yaml_to_key

`convert_yaml_to_key(yaml, key) -> key`

Translate a modern `.yaml` keyword file back into a legacy fixed-column `.key` file
(for feeding the original Fortran FVS). Semantic round-trip — see `write_keyfile`. A stand whose inventory is a `.csv` companion
gets the TREEFMT of the layout `convert_csv_to_tre` writes for it.

### convert_tre_to_csv

`convert_tre_to_csv(tre, csv; fmt=DEFAULT_TREE_FORMAT) -> csv`

Translate a legacy `.tre` file into the readable CSV form (lossless w.r.t. the
parsed tree records).

### convert_csv_to_tre

`convert_csv_to_tre(csv, tre; fmt=nothing) -> tre`

Translate a modern `.csv` tree file back into a legacy fixed-column `.tre` file using
FORMAT `fmt` (for feeding the original Fortran FVS). Without `fmt` the layout is FVS's usual one if that keeps every value, else
`WIDE_TREE_FORMAT` (`tree_format_for`); the keyword file made by `convert_yaml_to_key` names the same one.

### read_keyword_records

`read_keyword_records(path) -> Vector{KeywordRecord}`

Load keyword records from a legacy `.key` file or a modern `.yaml` file.

### read_tree_records

`read_tree_records(path; fmt=DEFAULT_TREE_FORMAT) -> Vector{TreeRecord}`

Load tree records from `.tre` (fixed-column, using `fmt`) or `.csv` (named header).

### read_tree_file

Parse every line of a `.tre` file using `fmt` (defaults to the SN layout).

### write_tree_file

`write_tree_file(records, path; fmt=DEFAULT_TREE_FORMAT) -> path`

Write tree records back to a legacy fixed-column `.tre` file using FORMAT `fmt`. Each
field is placed at its FORMAT column span; floats use Fortran implied decimals so
`read_tree_file` recovers the same value. Strings are left-justified at the field start;
numbers are right-justified to the field end — except where fields share a start column
(the SN `I4,T1,I7` plot/id overlap), where the value is anchored to the *narrowest*
overlapping field's end (the column convention FVS uses: a small id sits in the plot's
columns, a full-width id fills the I7). Narrower fields are written last so their value
wins the shared columns. A *semantic* round-trip, like the CSV form; useful for feeding a
CSV-edited stand back to legacy FVS.

### read_trees_csv

`read_trees_csv(path) -> Vector{TreeRecord}`

Read tree records from a CSV produced by `write_trees_csv` (header required).

### write_trees_csv

`write_trees_csv(records, path)`

Write tree records to a CSV file with a named header.

### read_keywords_yaml

`read_keywords_yaml(path; variant) -> Vector{KeywordRecord}`

Read keyword records from a YAML keyword file. Accepts the ORDER-AWARE hierarchical
form (`stand:` → ordered section blocks) AND the flat form (`keywords:` list); within
either, each entry may be the **structured** `{KEYWORD: {named params}}` map, the
positional `keyword:`/`params:` map, or a verbatim `raw:` line. The list order is the
keyword order in every case, so reading is a lossless inverse of the writer. `variant` (without it the file's own `variant:`) tells which
card the names of `_KW_METRIC_NAMES` stand for.

### write_keywords_yaml

`write_keywords_yaml(records, path; flat=false)`

Write keyword records as an ORDER-AWARE, HIERARCHICAL YAML document. The default
`stand:` form groups the (still fully ordered) keyword stream into named sections;
`flat=true` emits the legacy single `keywords:` list. Both round-trip losslessly.

### read_keyfile_records

`read_keyfile_records(path) -> Vector{KeywordRecord}`

Read every record of a legacy `.key` file via the KEYRDR lexer, up to EOF or STOP
(STOP is included as a terminating record).

### write_keyfile

`write_keyfile(records, path)`: writes keyword records as a keyword file with FVS's fixed columns.

## Step through a run

A session stops where you say and can be asked and changed there. [Tutorial 18](tutorials/18-step-through.md) shows how. The names are those of FVS's own interface.

### FvsSession

`FvsSession(; variant, faithful = true, screen = true)`

The state of one FVS program: what the command line asked for, the return, stop and restart codes, and the run (`run::KeyRun`, whose `s` is the
current StandState and `reader` the keyword reader). `screen` lets the SCREEN keyword write its table to the terminal.

### fvs_step!

`fvs_step!(ses) -> return code`

`CALL FVS(rtnCode)`: reads the next stand, or goes on with the stopped one, and runs until the next stop point, the end of the stand or the end of
the input. See the top of this file.

### fvs_stand

The current stand, or `nothing`.

### fvsSetCmdLine

`fvsSetCmdLine(ses, line) -> return code`

FVSSETCMDLINE: starts the session anew and reads the command line, `--keywordfile=`, `--stoppoint=code,year[,file]` and `--restart=file`, the
way cmdline.f does: the first "--", the first "=" after it, the value up to the next blank; what is between them and is none of the three names is
passed over. Then it opens the files (`FILOPN`); without a name it asks for them.

### fvsSetStoppointCodes

Stop, without storing, at stop point `code` (-1 = every one, 0 = none) of the cycle that holds `year` (0 or less = every cycle).

### fvsGetStoppointCodes

The codes set with `fvsSetStoppointCodes`, not those of `--stoppoint`.

### fvsStopPoint

`fvsStopPoint(ses, code) -> Bool`

FVSSTOPPOINT: whether the run stops at stop point `code` of the current cycle. The codes of `--stoppoint` come first and store the stand when a
file was named; then those of `fvsSetStoppointCodes`. -1 marks the end of the stand.

### fvsGetRestartCode

The stop point the run stands at, 100 at the end of a stand, 0 after an error or when it is not stopped.

### fvsRestart

`fvsRestart(ses) -> code`

What the next `fvs_step!` does (it calls this itself): 0 = read the next stand, 1 to 7 = go on from there, negative = a stand has just been read
back from the restart file and FVS returns to its caller first.

### fvsRestartLastStand

Read the stand that is running once more from the restart file. Returns the return code: 1 when it did not come from one.

### fvsGetRtnCode

The return code: -1 before the start, 0 while the run goes on, 1 after an error, 2 when all stands are done.

### fvsSetRtnCode

A code other than 0 also closes the files (FILCLOSE).

### fvsGetICCode

ICCODE, the severity of the worst message so far (errgro.f, rcdset.f).

### fvsGetKeywordFileName

The keyword file's name, at most `mxch` characters.

## Ask and change the stand

Use these while a session stands still.

### fvsStandID

`fvsStandID(x) -> (; stand_id, stand_cn, mgmt_id, case_id)`

`case_id` is the key of the stand in the output database, "" as long as it has no case there.

### fvsDimSizes

`fvsDimSizes(x) -> (; ntrees, ncycles, nplots, maxtrees, maxspecies, maxplots, maxcycles)`

### fvsSummary

`fvsSummary(x, icycle) -> (rtn, summary, ncycles, maxrow, maxcol)`

`summary` is IOSUM(1:22,icycle): year, age, trees, total, merchantable and board foot volume, the removals (trees, total,
merchantable, board feet), basal area, CCF and top height after treatment, period, accretion, mortality, sample weight, forest
type, size and stocking class, sawlog volume and its removal. Per acre, in imperial units, whatever the variant. `rtn` 1: no
such cycle (`summary` empty).

### fvsTreeAttr

`fvsTreeAttr(x, name, action, attr; nch = length(name)) -> rtn`

Get into, or set from, `attr::Vector{Float64}` a tree attribute (`API_TREE_NAMES`). 0: done; 1: no such name; 2: `attr` is
longer than maxtrees; 3: `attr` has another length than the tree list. With 1, 2 and 3 `attr` is set to 0, for "set" too. Any
other action than "get" and "set" does nothing and returns 0.

### fvsAddTrees

`fvsAddTrees(x, dbh, species, ht, cratio, plot, tpa) -> rtn`

Append tree records (base/apisubs.f:868-971). 1: none given, or no room for them. The new records get a crown width, age 5, an
id of 10000000 + 10000·cycle + record number and no volume, damage or growth.

### fvsSpeciesAttr

`fvsSpeciesAttr(x, name, action, attr; nch = length(name)) -> rtn`

Get into, or set from, `attr` (one value per species, `maxspecies` long) a species attribute (`API_SPECIES_NAMES`). 1: no such
name (`attr` is set to 0); 2: a cubic volume specification cannot be set under FIAVBC; 3: `mcmeth` or `bfmeth` cannot change to
or from 10; 4: `nch` is 0 or more than 10.

### fvsSpeciesCode

`fvsSpeciesCode(x, indx) -> (rtn, fvs_code, fia_code, plant_code)`

1: `indx` is 0 or larger than the number of species.

### fvsEvmonAttr

`fvsEvmonAttr(x, name, action, value = 0.0; nch = length(name)) -> (rtn, value)`

Get or set an event monitor variable: one of the monitor's own by its lower-case name, "shrubwt" and "herbwt" (FFE's live
fuels), or any other name for a user variable (COMPUTE), in either case. 1: "get" of a variable that is not defined, or no room
for a new one.

### fvsAddActivity

`fvsAddActivity(x, idt, iactk, prms) -> rtn`

Schedule activity `iactk` (base/oplist.f; e.g. 228 is THINDBH) in year `idt` with the parameters `prms` (at most 20). 1: `idt` is
not positive; 2: `idt` is before this cycle or not before the end of the projection; 3: no stand in progress; 4: `iactk` is not
an activity code, or is COMPUTE's. Give all values of the activity: one that is missing at the end is 0, not that of the keyword's
blank field.

### fvsFFEAttrs

`fvsFFEAttrs(x, name, action, attr; nch = length(name)) -> rtn`

Get into, or set from, `attr` (one value per species) the years within which the dead foliage ("fallyrs0") or branches of size 1
to 5 fall (FFE's TFALL). 1: no such name; 3: `attr` is not `maxspecies` long; 4: `nch` is 0 or more than 10.

### fvsSVSDimSizes

`fvsSVSDimSizes(x) -> (; nsvsobjs, ndeadobjs, ncwdobjs, mxsvsobjs, mxdeadobjs, mxcwdobjs)`

### fvsSVSObjData

`fvsSVSObjData(x, name, action, attr; nch = length(name)) -> rtn`

Get into, or set from, `attr` one attribute (`API_SVS_NAMES`) of the objects, snags or down logs of the Stand Visualization
System. 1: no such name; 2: `attr` is longer than the largest number; 3: `attr` has another length than there are; 4: `nch` is
0 or more than 10. With 1, 2 and 3 `attr` is set to 0.

### fvsCutTrees

`fvsCutTrees(x, p_to_cut) -> rtn`

Not written in FVS (base/apisubs.f:1057-1077): it sets `p_to_cut` to 0, says so on standard output, and returns 1.

### fvsUnitConversion

`fvsUnitConversion(name; nch = length(name)) -> (rtn, value)`

One of FVS's unit conversion constants (METRIC.F77), e.g. "CMtoIN". 1: no such name (`value` is `nothing`).

## Tables in memory

The output tables without a database file.

### fvsSetMemoryTables

`fvsSetMemoryTables(on) -> 0`

Memory mode on or off, for the whole process. Call it before the run. Switching it off discards the tables.

### fvsTableList

`fvsTableList() -> (rtn, names)`

### fvsTableDims

`fvsTableDims(name) -> (; rtn, nrow, nnum, ntxt)`

The number of rows, of numeric columns and of text columns.

### fvsTableColumns

`fvsTableColumns(name) -> (; rtn, cols, types, istxt)`

The columns in table order, their declared types in upper case, and which of them are text (CHAR, CLOB or TEXT in the type).

### fvsTableNum

`fvsTableNum(name; row0 = 1, nrows = typemax(Int32)) -> (rtn, values)`

The numeric columns, `values[column, row]`, of at most `nrows` rows from row `row0` on; NULL is NaN.

### fvsTableTxt

`fvsTableTxt(name; row0 = 1, nrows = typemax(Int32)) -> (rtn, text)`

The text columns, `text[column, row]`; NULL is "".

### fvsClearTable

`fvsClearTable(name) -> rtn`

Drop the table; what is written to it later makes it anew.

## Variants

Give one of these as `variant`, for example `run_keyfile("a.key"; variant = Southern())`, or find it by its two letters.

### variant_from_code

`variant_from_code(code) -> AbstractVariant`

Resolve an FVS variant designator to its singleton — the inverse of `variant_code`.
Accepts the 2-letter code or the full name (case-insensitive): `SN`/`Southern`,
`NE`/`Northeast`. This is what a YAML stand file's `variant:` field maps through, so a
config selects its own model. (`Southern`/`Northeast` are defined later in the load order;
this resolves them at call time.)

### variant_code

Two-letter FVS variant code (e.g. "SN"). Each variant must define this.

## Measure a stand

For a stand state, as `fvs_stand` returns it.

### stand_tpa

`stand_tpa(state)   -> total trees per acre        (TPROB)`
    stand_ba(state)    -> basal area ft²/acre         (BA)
    stand_qmd(state)   -> quadratic mean diameter, in (RMSQD)

Weighted reductions over the live trees. Pure (no mutation).

### stand_ba

`stand_ba(state)`: basal area, square feet per acre.

### stand_qmd

`stand_qmd(state)`: quadratic mean diameter, inches.

### stand_sdi

`stand_sdi(state)`: stand density index, by the method of the variant.

### stand_ccf

`stand_ccf(state)`

Crown competition factor (RELDEN): Σ over trees of the open-grown crown area
(CCFCAL/ccfcal.f): `0.001803·crownwidth²·tpa` (or `0.001·tpa` for DBH ≤ 0.1).

### stand_top_height

`stand_top_height(state; cratet_ind = false)`

Average height of the 40 thickest trees per acre, feet (avht40.f). FVS walks its index IND in the order of the last sort: CRATET's in the first cycle (`cratet_ind`; cratet.f sorts
twice, RDPSRT(.TRUE.) and then RDPSRT(.FALSE.) on the result, and the sort is not stable), a fresh RDPSRT(DBH,IND,.TRUE.) afterwards (gradd.f:186, cuts.f:302, :1840, esnutr.f:129, :325).
BC and ON take the 100 thickest per hectare (metric/so/avht40.f: TARG = 100.0/HAtoACR).
