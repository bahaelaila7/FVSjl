# write_stops.jl <dir>...: in each folder FVSjl stops the run of s.key as `stop` says ("variant code year") and writes st_jl.fvs in the format of FVS.
# For make_goldens.py.
using FVSjl
for d in ARGS
    (v, code, year) = split(read(joinpath(d, "stop"), String))
    cd(d) do
        redirect_stdio(stdout = devnull) do
            fvs_main(["--keywordfile=s.key", "--stopformat=fvs", "--stoppoint=$code,$year,st_jl.fvs"]; variant = variant_from_code(uppercase(v)))
        end
    end
end
