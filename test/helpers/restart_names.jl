# The variables that differ in two restart files of the format of FVS (test_restart_fvs.jl and fixtures/restart_fvs/names.jl).
using FVSjl

function rf_stands(f, v)
    io = open(f); FVSjl.read_header(io); r = FVSjl.FvsCommon[]
    while !eof(io); c = FVSjl.read_common(io, v); c === nothing && break; push!(r, c); end
    close(io); return r
end
"Names of the variables with another value in `b` than in `a`; the case number is the date and time of the run."
function rf_names(a::AbstractString, b::AbstractString, v::AbstractString)
    x = rf_stands(a, v); y = rf_stands(b, v); length(x) == length(y) > 0 || error("$(length(x)) and $(length(y)) stands")
    return sort!([String(k) for k in keys(x[1].v) if k !== :CASEID && any(i -> !isequal(x[i][k], y[i][k]), eachindex(x))])
end
