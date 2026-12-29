# FVSjl in the browser

Choose a piece of forest, say what happens to it, and see what comes of it, next to the same forest left alone. You need no
knowledge of forestry: words with a dotted line below them are explained when you point at them, and the whole
[user guide](../docs/guide/GETTING_STARTED.md) is in the app under “Help”.

## Start

[Install FVSjl](../docs/guide/GETTING_STARTED.md), then:

```bash
fvsjl app
```

The browser opens with an example, so you can try things at once. The app runs on your computer only; nothing is sent to the internet.

It needs Julia 1.11 or newer. **The first start takes some minutes**: Julia fetches the packages and compiles the model for the region of the example (Inland Empire, `IE`).
Later starts take a few seconds.

FVS has regional versions, called variants, and all 24 work in the app. A region that is not prepared is compiled at its first run after each start, which takes
minutes. Name the regions you use, and this is done once:

```bash
fvsjl variants IE SN
```

[Which variant is mine?](../docs/guide/VARIANTS.md) tells you the letters. Options of `fvsjl app`:

| Option | Meaning |
|---|---|
| `--projects DIR` | folder for the projects; else `FVSjl-projects` in your home folder |
| `--files DIR` | a folder of yours whose files you can choose in the app; it is only read. Else the folder in `FVSJL_FILES`, if set |
| `--port N` | port; else 8425, or the next free one |
| `--workers N` | runs worked out at the same time; else 1. Each needs 1 to 2 GB of memory |
| `--no-browser` | only print the address |

Stop the app with Ctrl-C.

## Use

- **Plans.** Add what happens (“Take out the small trees”, “Plant trees”, “Wildfire on a hot, windy day”), in a year, again and again, or when the
  stand needs it. Pictures, numbers and charts follow each change. Drag a pin on the time line to move it to another year.
- **Stands.** Bring your own trees: a table (`.csv`, `.xlsx`) with species and diameter is enough. FVS databases (`.db`), tree files (`.tre`), keyword
  files (`.key`, `.yaml`) and maps (`.geojson`) work too. Drop the file on the page.
- **Large databases**, such as those of the FIA: start the app with `--files DIR` and take the database from the list below the drop area. It is
  read where it is, without a copy. You choose the stands by region, state, county, forest type, year, group or name, and pick them on a map or in a list; what you mark in
  one is marked in the other. Only these come into the project, with their trees (at most 5000 at a time). “Choose another stand” in a plan has the same map.
- **All results** (below the charts): every table, your own charts, trees by size, the text report of FVS and all files.
- **Keyword file**: the plan in the language of FVS. You can go on writing it by hand; the plan you started from stays.
- **Search** (Ctrl-K) finds activities, words, keywords, stands and pages.

## Your files

A project is a folder of plain files; the page “Projects” says where. In a container this is the folder or volume that you gave with `-v …:/data`. You can open them without the app:

| File | What it is |
|---|---|
| `FVS_Data.db` | stands and trees, in the tables FVS reads (SQLite) |
| `plans/<name>/plan.json` | the plan |
| `plans/<name>/run.key` | the keyword file that ran, with `run.out` and the results in `FVSOut.db` |
| `plans/<name>/untreated/` | the same for the stand left alone |

The first look at a large database reads its list of stands, which takes up to half a minute for two million. The app keeps this list, for the last five databases, in
the folder `.lists` beside your projects. You may delete it at any time.

“Save as a file” on the page of projects makes one zip file of a project, for a backup or for someone else.

## Safety

- The app listens on `127.0.0.1` only. Its address holds a key, so other pages and other users of the computer cannot use it. Do not pass the address on.
- Of the folder given with `--files` the app shows only files it can read, five levels deep, no hidden ones and no links that lead out of it. It never writes there.
- Some lines of a keyword file reach further than the plan: `ADDTREES` runs a command, `SQLOUT` changes a database, `OPEN` reads other files. The app
  shows you such lines and asks before it runs the file. Agree only if you trust where the file came from.

## The map

The outlines of states, counties and provinces come with the app (`www/map.json`), so no map service learns where you look. They are made from
[cartographic boundary files](https://www.census.gov/geographies/mapping-files/time-series/geo/cartographic-boundary.html) of the US Census Bureau (2021) and, for Canada, from
[Natural Earth](https://www.naturalearthdata.com/); the names of counties and forest types are from the FIA database of the USDA Forest Service. All are in the public domain.
`tools/outlines.py` makes the file again. For the FIA's plots on Pacific islands other than Guam, American Samoa, the Northern Marianas and Hawaii there are no outlines, only points.

Points of the FIA are not the true places: it [moves most plots within half a mile and the others up to a mile, and exchanges some private ones with similar
plots of the same county](https://research.fs.usda.gov/programs/fia/sds), to protect the owners.

## If something goes wrong

- *“Preparing the model” takes minutes*: the region is being compiled. `fvsjl variants` keeps it.
- *A stand gives an error*: the message says what FVS reported. [When something goes wrong](../docs/guide/TROUBLESHOOTING.md) has more.
- *Access files (`.accdb`, `.mdb`)* cannot be read. Export the tables `FVS_StandInit` and `FVS_TreeInit` to Excel and bring that file.

## For developers

`src/server.jl` answers the page, `src/worker.jl` is a second process that runs the model, so that a run can be stopped. `src/reader.jl` is a
third one, which reads large databases (`src/source.jl`) and ends when the stands are taken. `src/catalog.jl` holds all
activities, conditions and outputs. The page in `www/` has no build step. Tests:

```bash
julia --project=app test/app/runtests.jl                      # the server side, with real runs
node test/app/browser.mjs "<address with key>" <folder> <files>  # clicks through the page; needs playwright-core and a Chrome (CHROME=path); <files> is the folder of --files
```

What a user must be able to do, and where it is: [FVSOL_CONTROLS.md](FVSOL_CONTROLS.md).
