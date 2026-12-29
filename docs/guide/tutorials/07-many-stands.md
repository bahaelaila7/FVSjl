# 7. Many stands at once

**You will learn:** how to run a folder of stands on all processor cores. **Time:** 10 minutes. **Before:** [Your first stand](01-first-stand.md) and a little Julia.

A forest has thousands of stands. They do not influence each other, so the computer can work on several at a time.

## The program

This is `many.jl` in your folder. It runs every `.yaml` file it finds and puts all summaries in one table:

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

`-t auto` uses all cores. The results are the same as one after the other, to the last digit; a test of FVSjl checks this.

::: warning One database for all?
Runs that write `FVSOut.db` must not share a folder when they run at the same time. Leave the `DATABASE` block out, or give each its own file with `DSNOUT`.
:::

## Stands of the national inventory

The US Forest Service measures plots all over the country and [publishes them](https://research.fs.usda.gov/products/dataandtools/fia-datamart)
ready for FVS (FIA). Download the SQLite file of a state, and FVSjl writes any of its stands as files:

```bash
julia --project bin/fvsjl-fia-export.jl SQLITE_FIADB_ID.db @stands.txt mystands --format yaml
```

`stands.txt` has one stand number (`STAND_CN`) per line. The files are like those of the tutorials, so you can add a thinning to each and run them all.
More about this: [Tools](../TOOLS.md).

**Next:** [Step through a run](08-step-through.md)
