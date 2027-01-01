# 17. Stands of the national forest inventory

**Objectives:** simulating real stands from the FIA database. **Time:** 20 minutes. **Prerequisites:** [Multiple stands](16-many-stands.md).

The Forest Inventory and Analysis program (FIA) of the US Forest Service measures permanent plots throughout the country and publishes the data free of charge. With them, the development of a county, a
forest type or a state can be projected without your own field work.

## The database

The [FIA DataMart](https://research.fs.usda.gov/products/dataandtools/fia-datamart) offers one SQLite file per state, for example `SQLite_FIADB_ID.db` for Idaho. The files contain the tables that FVS reads,
`FVS_STANDINIT_COND` for the stands and `FVS_TREEINIT_COND` for the trees.

For this tutorial, the example folder contains a small extract: `fia_sample.db`, with 40 stands of Shoshone County, Idaho, measured between 2014 and 2024. The published coordinates are not exact, in order to
protect the plots.

::: tip Without programming
The [web app](06-web-app.md) opens these databases directly and shows the stands on a map. The [container guide](../DOCKER.md) describes how a folder with databases is made available to the container.
:::

## Selecting stands

Stands are selected with a database query. `STAND_CN` is the number of a stand, `VARIANT` the variant that applies to it:

```sql
SELECT STAND_CN, INV_YEAR, FOREST_TYPE_FIA, AGE
FROM FVS_STANDINIT_COND
WHERE STATE = 16 AND COUNTY = 79 AND INV_YEAR >= 2014
```

The following command lists all stands of the example database in the file `stands.txt`; it can also be written by hand, one number per line:

```bash
sqlite3 mystands/fia_sample.db "SELECT STAND_CN FROM FVS_STANDINIT_COND" > stands.txt
```

## Exporting and running

```bash
fvsjl export mystands/fia_sample.db @stands.txt county --format yaml
julia --project=FVSjl -t auto mystands/county.jl mystands/fia_sample.db county
```

`fvsjl export` writes two files for each stand, as in the first tutorial, and uses the variant given in the database. `FVSjl` in the second command is the folder of the repository. The script runs the stands
on all processor cores and calculates averages by forest type:

<!-- file county.jl -->
```julia
# Runs the exported stands of a county on all threads and prints averages per acre.
#   julia -t auto --project=<folder of FVSjl> county.jl <database> <folder of stands>
using FVSjl, SQLite, DBInterface

database, folder = ARGS
const TYPES = Dict(201 => "Douglas-fir", 266 => "Spruce and fir", 267 => "Grand fir", 268 => "Spruce and fir", 270 => "Mountain hemlock",
                   281 => "Lodgepole pine", 301 => "Hemlock and cedar", 304 => "Hemlock and cedar", 241 => "White pine", 321 => "Larch")
foresttype = Dict(string(r.STAND_CN) => get(TYPES, Int(r.FOREST_TYPE_FIA), "Other") for r in
                  DBInterface.execute(SQLite.DB(database), "SELECT STAND_CN, FOREST_TYPE_FIA FROM FVS_STANDINIT_COND"))

files = filter(endswith(".yaml"), readdir(folder; join = true))
volume = Vector{Vector{Float64}}(undef, length(files))      # of each stand, one value for each decade
Threads.@threads for i in eachindex(files)
    lines = split(strip(run_keyfile(files[i]; output = :csv)), '\n')
    column = findfirst(==("TCuFt"), split(lines[1], ','))
    volume[i] = [parse(Float64, split(l, ',')[column]) for l in lines[2:end]]
end

average(x) = round(Int, sum(x) / length(x))
types = [foresttype[splitext(basename(f))[1]] for f in files]
println(rpad("Forest type", 20), lpad("Stands", 8), lpad("Today", 8), lpad("+50", 8), lpad("+100", 8), "   cubic feet per acre")
for t in [sort(unique(types); by = t -> -count(==(t), types)); "All"]
    own = [v for (v, x) in zip(volume, types) if t in (x, "All")]
    println(rpad(t, 20), lpad(length(own), 8), [lpad(average(v[k] for v in own), 8) for k in (1, 6, 11)]...)
end
```
<!-- end -->

## Results

<!-- county county.jl -->
```text
Forest type           Stands   Today     +50    +100   cubic feet per acre
Douglas-fir               10    3545    8124   11757
Spruce and fir             7    3861    8055   11076
Grand fir                  6    4954   10107   14134
Mountain hemlock           6    4964    7221    9695
Lodgepole pine             5    4443    7058    9324
Hemlock and cedar          4    3841    9309   13526
Larch                      1     546    5789   11855
White pine                 1     415    5541   10564
All                       40    4013    8136   11530
```
<!-- end -->

The volume increases in all forest types if nothing is cut and no fires occur. The averages of types with only a few stands are uncertain.

::: warning Averages
Every stand counts equally here. For totals of a county or a state, each plot must be weighted by the area that it represents (the expansion factors in the tables `POP_STRATUM` and
`POP_PLOT_STRATUM_ASSGN` of the FIA database).
:::

## Exercises

1. Export only the Douglas-fir stands (`FOREST_TYPE_FIA = 201`).
2. Add a thinning to all exported files, for example with a rule from [tutorial 5](05-rules.md), and compare the averages.
3. Download the database of your own state and select a county.

FVS can also read stands directly from a database, without exported files; see [File formats](../FORMATS.md) and [Tools](../TOOLS.md).

**Next:** [Stepwise simulation](18-step-through.md)
