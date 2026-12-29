#!/usr/bin/env julia
# The web app of FVSjl. Start it with
#
#   julia --project=app app/run.jl
#
# Options:  --projects DIR   folder that holds the projects (default: FVSjl-projects in your home folder, or FVSJL_PROJECTS)
#           --port N         port (default 8425; the next free one if it is taken)
#           --workers N      runs that may be computed at the same time (default 1; each needs about 1 to 2 GB of memory)
#           --no-browser     only print the address
using Pkg
if any(p -> Base.find_package(p) === nothing, ("HTTP", "JSON", "SQLite", "CodecZlib", "FVSjl"))
    println("First start: fetching the packages the app needs. This happens once.")
    Pkg.instantiate()
end
include(joinpath(@__DIR__, "src", "FVSjlApp.jl"))

function options(args)
    o = Dict{Symbol,Any}(); i = 1
    value(name) = (i += 1; i <= length(args) ? args[i] : (println(stderr, name, " needs a value"); exit(2)))
    number(name) = (v = tryparse(Int, value(name)); v === nothing ? (println(stderr, name, " needs a number"); exit(2)) : v)
    while i <= length(args)
        a = args[i]
        if a == "--projects"; o[:projects] = value(a)
        elseif a == "--port"; o[:port] = number(a)
        elseif a == "--workers"; o[:workers] = number(a)
        elseif a == "--no-browser"; o[:browser] = false
        elseif a in ("-h", "--help")
            for l in eachline(@__FILE__); startswith(l, "#!") && continue; startswith(l, "#") || break; println(chopprefix(chopprefix(l, "#"), " ")); end
            exit(0)
        else
            println(stderr, "Unknown option ", a, ". Try --help."); exit(2)
        end
        i += 1
    end
    return o
end
FVSjlApp.main(; options(ARGS)...)
