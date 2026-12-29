# 7. Multiple stands

**Objectives:** running a folder of stands on all processor cores. **Time:** 10 minutes. **Prerequisites:** [First stand](01-first-stand.md) and basic knowledge of Julia.

A forest can consist of thousands of stands. Because the stands do not influence each other, several of them can be simulated at the same time. Stands that share a harvest target or influence
each other are simulated in a [landscape run](09-landscape-harvest.md).

## Script

The script `many.jl` in the example folder runs every `.yaml` file in a folder and combines all summaries in one table:

<!-- file many.jl -->
```julia
# Runs every .yaml file of a folder on all threads and writes one table.
using FVSjl

folder = length(ARGS) > 0 ? ARGS[1] : "."
files = filter(endswith(".yaml"), readdir(folder; join = true))
tables = Vector{String}(undef, length(files))

Threads.@threads for i in eachindex(files)
    tables[i] = run_keyfile(files[i]; output = :csv)
end

open("all.csv", "w") do io
    for (i, t) in enumerate(tables)
        lines = split(strip(t), '\n')
        i == 1 && println(io, "file,", lines[1])             # the headings once
        for l in lines[2:end]
            println(io, basename(files[i]), ",", l)
        end
    end
end
println(length(files), " stands on ", Threads.nthreads(), " threads: see all.csv")
```
<!-- end -->

```bash
julia --project -t auto mystands/many.jl mystands
```

`-t auto` uses all cores. The results are identical to those of sequential runs, to the last digit; this is verified by the test suite of FVSjl.

::: warning Database output of simultaneous runs
Runs that write `FVSOut.db` must not share a folder when they run at the same time. Omit the `DATABASE` block, or specify a separate file for each run with `DSNOUT`.
:::

## Stands of the national forest inventory

The national forest inventory (FIA) of the US Forest Service measures plots throughout the country and [publishes them](https://research.fs.usda.gov/products/dataandtools/fia-datamart)
in a format that FVS can read. After the SQLite file of a state has been downloaded, FVSjl can export any of its stands to files:

```bash
fvsjl export SQLITE_FIADB_ID.db @stands.txt mystands --format yaml
```

`stands.txt` contains one stand number (`STAND_CN`) per line. The exported files have the same form as those of the tutorials and can be modified and run in the same way.
The export is described in detail in [Tools](../TOOLS.md).

**Next:** [Stepwise simulation](08-step-through.md)
