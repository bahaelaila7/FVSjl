# FVSjl web app

The web app lets users select a stand, define its management and compare the projection with the same stand left untreated. No knowledge of
forestry is required: terms with a dotted underline are explained when the pointer is placed on them, and the complete
[user guide](../docs/guide/GETTING_STARTED.md) and all other documentation are available in the app under “Help”. The container
image also contains it as a searchable website at `/docs/`; in an installation from source, `cd docs && npm ci && npm run app` adds it (Node.js required).

## Starting the app

[Install FVSjl](../docs/guide/GETTING_STARTED.md), then enter:

```bash
fvsjl app
```

The browser opens with an example project. The app runs on the local computer only; no data are sent to the internet.

The app requires Julia 1.11 or later. **The first start takes several minutes**, because Julia installs the packages and compiles the model for the region of the example (Inland Empire, `IE`).
Subsequent starts take a few seconds.

FVS has regional versions, called variants, and all 24 are available in the app. A variant that has not been prepared is compiled at its first run after each start, which takes
several minutes. To prepare variants permanently, name them once:

```bash
fvsjl variants IE SN
```

The codes are listed in [Variant selection](../docs/guide/VARIANTS.md). Options of `fvsjl app`:

| Option | Meaning |
|---|---|
| `--projects DIR` | folder for the projects; default `FVSjl-projects` in the home folder |
| `--files DIR` | folder whose files can be selected in the app; it is only read. Default: the folder in `FVSJL_FILES`, if set |
| `--port N` | port; default 8425, or the next free one |
| `--workers N` | number of simultaneous runs; default 1. Each requires 1 to 2 GB of memory |
| `--no-browser` | only print the address |

Ctrl-C stops the app.

## Using the app

- **Plans.** Add activities (“Take out the small trees”, “Plant trees”, “Wildfire on a hot, windy day”) in a given year, repeatedly, or when the
  stand meets a condition. Pictures, values and charts are updated after each change. To move an activity to another year, drag its pin on the time line.
- **Stands.** Users can import their own trees: a table (`.csv`, `.xlsx`) with species and diameter is sufficient. FVS databases (`.db`), tree files (`.tre`), keyword
  files (`.key`, `.yaml`) and maps (`.geojson`) are also supported. Drop the file on the page.
- **Large databases**, such as those of the FIA: start the app with `--files DIR` and select the database from the list below the drop area. It is
  read in place, without a copy. Stands can be filtered by region, state, county, forest type, year, group or name, and selected on a map or in a list; a selection in
  one is also shown in the other. Only the selected stands and their trees are added to the project (at most 5000 at a time). “Choose another stand” in a plan offers the same map.
- **Several tables of stands.** FIA stands are kept in a table of their own (`FVS_StandInit_Cond` or `FVS_StandInit_Plot`), beside stands entered by hand (`FVS_StandInit`). **Table** above the list selects one. The map shows the stands of the list.
- **Plans for several stands** show the mean of the stands, weighted by their sampling weight. Stands measured in different years first grow to the latest of these years. Results are calculated again when the plan or the data of its stands change. A weight entered in the plan replaces the one of the stand (`Sam_Wt`).
- **All results** (below the charts): all tables, user-defined charts, trees by size, the text report of FVS and all files.
- **Keyword file**: the plan as FVS keywords. It can be edited further by hand; the original plan is retained.
- **Search** (Ctrl-K) finds activities, terms, keywords, stands and pages.

## Project files

A project is a folder of ordinary files; its location is shown on the page “Projects”. In a container this is the folder or volume specified with `-v …:/data`. The files can be opened without the app:

| File | Contents |
|---|---|
| `FVS_Data.db` | stands and trees, in the tables that FVS reads (SQLite) |
| `plans/<name>/plan.json` | the plan |
| `plans/<name>/run.key` | the keyword file of the run, with `run.out` and the results in `FVSOut.db` |
| `plans/<name>/untreated/` | the same files for the stand without treatment |

When a large database is opened for the first time, the app reads its list of stands, which takes up to half a minute for two million stands. The lists of the last five databases are stored in
the folder `.lists` beside the projects. This folder may be deleted at any time.

“Save as a file” on the page of projects creates a single zip file of a project, for backup or for sharing.

## Security

- The app listens on `127.0.0.1` only. Its address contains a key, so other pages and other users of the computer cannot access it. Do not share the address.
- In the folder given with `--files` the app shows only files that it can read, up to five levels deep. Hidden files and links that lead out of the folder are not shown. The app never writes to this folder.
- Some keywords have effects beyond the simulation: `ADDTREES` runs a command, `SQLOUT` changes a database, and `OPEN` reads other files. The app
  shows such lines and requests confirmation before it runs the file. Confirm only if the source of the file is trusted.

## Map data

The outlines of states, counties and provinces are included in the app (`www/map.json`), so no requests are sent to a map service. They are derived from
[cartographic boundary files](https://www.census.gov/geographies/mapping-files/time-series/geo/cartographic-boundary.html) of the US Census Bureau (2021) and, for Canada, from
[Natural Earth](https://www.naturalearthdata.com/); the names of counties and forest types are from the FIA database of the USDA Forest Service. All are in the public domain.
`tools/outlines.py` regenerates the file. For the FIA plots on Pacific islands other than Guam, American Samoa, the Northern Marianas and Hawaii no outlines are available, only points.

The published coordinates of FIA plots are not exact: to protect the owners, the FIA [moves most plots within half a mile and the others up to a mile, and exchanges some private ones with similar
plots of the same county](https://research.fs.usda.gov/programs/fia/sds).

## Troubleshooting

- *“Preparing the model” takes several minutes*: the variant is being compiled. `fvsjl variants` stores the result permanently.
- *A stand gives an error*: the message contains the text reported by FVS. See [Troubleshooting](../docs/guide/TROUBLESHOOTING.md).
- *Access files (`.accdb`, `.mdb`)* are not supported. Export the tables `FVS_StandInit` and `FVS_TreeInit` to Excel and import that file.

## Development

`src/server.jl` handles the requests of the page. `src/worker.jl` is a second process that runs the model, so that a run can be stopped. `src/reader.jl` is a
third process that reads large databases (`src/source.jl`) and ends when the stands have been imported. `src/catalog.jl` contains all
activities, conditions and outputs. The page in `www/` has no build step. Tests:

```bash
julia --project=app test/app/runtests.jl                      # the server side, with real runs
julia --project=app test/app/review.jl                        # the server side, second part; can run at the same time
node test/app/browser.mjs "<address with key>" <folder> <files>  # clicks through the page; needs playwright-core and a Chrome (CHROME=path); <files> is the folder of --files
```

The functions available to users, and their location in the app, are listed in [FVSOL_CONTROLS.md](FVSOL_CONTROLS.md).
