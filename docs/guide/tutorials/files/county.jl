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
