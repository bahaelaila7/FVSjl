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
