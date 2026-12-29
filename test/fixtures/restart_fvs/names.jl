# names.jl <dir>...: for each folder a line with its name and the variables in which st.fvs and st_jl.fvs differ. For make_goldens.py.
include(joinpath(@__DIR__, "..", "..", "helpers", "restart_names.jl"))
for d in ARGS
    v = split(read(joinpath(d, "stop"), String))[1]
    println(basename(d), " ", join(rf_names(joinpath(d, "st.fvs"), joinpath(d, "st_jl.fvs"), v), ' '))
end
