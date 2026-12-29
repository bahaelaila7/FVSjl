#!/usr/bin/env julia
# The web app of FVSjl. Start it with
#
#   fvsjl app          (or, in the folder of the repository:  julia --project=app app/run.jl)
#
# Options:  --projects DIR   folder that holds the projects (default: FVSjl-projects in your home folder, or FVSJL_PROJECTS)
#           --files DIR      a folder of yours that the app may read (and never changes), or FVSJL_FILES: its files can be chosen in the app without
#                            sending them through the browser. Databases are read where they are, also very large ones.
#           --port N         port (default 8425; the next free one if it is taken)
#           --workers N      runs that may be computed at the same time (default 1; each needs about 1 to 2 GB of memory)
#           --no-browser     only print the address
#           --listen ADDR    network address to answer on (default 127.0.0.1, this computer only). 0.0.0.0 is for a container, whose port you then publish
#                            for your own computer only:  -p 127.0.0.1:8425:8425
#           --regions A,B    store the compiled model for these regions (variants of FVS, for example IE,SN) and start. It takes about 3 minutes for the first
#                            region and 2 for each other, and is done once. Other regions work too, but are compiled at their first run after each start.

function options(args)
    o = Dict{Symbol,Any}(); i = 1
    value(name) = (i += 1; i <= length(args) ? args[i] : (println(stderr, name, " needs a value"); exit(2)))
    number(name) = (v = tryparse(Int, value(name)); v === nothing ? (println(stderr, name, " needs a number"); exit(2)) : v)
    while i <= length(args)
        a = args[i]
        if a == "--projects"; o[:projects] = value(a)
        elseif a == "--files"; o[:files] = value(a); isdir(expanduser(o[:files])) || println(stderr, "There is no folder ", o[:files], "; the app starts without it.")
        elseif a == "--port"; o[:port] = number(a)
        elseif a == "--listen"; o[:listen] = value(a)
        elseif a == "--workers"; o[:workers] = number(a)
        elseif a == "--regions"; o[:regions] = value(a)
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
"Which regions are compiled in advance (FVSjl.prepare_variant). At the first start it is the region of the example."
function regions(wish)
    list = wish === nothing ? ["IE"] : unique(uppercase.(strip.(split(wish, ','; keepempty = false))))
    known = "AK BC BM CA CI CR CS EC EM IE KT LS NC NE OC ON OP PN SN SO TT UT WC WS"; bad = filter(!in(split(known)), list)
    isempty(bad) || (println(stderr, "Unknown region: ", join(bad, ", "), ". Known are ", known); exit(2))
    return list
end

const OPTIONS = options(ARGS)
const REGIONS = String[]
if get(ENV, "FVSJLAPP_ENV", "") != "own"                       # "own": the packages come from another environment (for work on the app)
    append!(REGIONS, regions(pop!(OPTIONS, :regions, nothing))); Base.set_active_project(joinpath(@__DIR__, "Project.toml"))
    fetched = isfile(joinpath(@__DIR__, "Manifest.toml"))
    fetched || println("First start: fetching the packages the app needs and storing the compiled model. This happens once and takes some minutes.")
    if !fetched || !Base.isprecompiled(Base.identify_package("FVSjlApp"))      # else the package manager is not needed, and not loaded
        @eval using Pkg; fetched || @eval Pkg.instantiate(); @eval Pkg.precompile()
    end
end
using FVSjlApp
let new = filter(r -> !isdir(joinpath(@__DIR__, "..", "variants", "FVSjl$r")), REGIONS)
    isempty(new) || println("Compiling the model for ", join(new, ", "), ". This takes some minutes and is done once.")
    for r in new                                               # in a process of its own: this one only answers the browser
        success(pipeline(`$(Base.julia_cmd()) --startup-file=no --project=$(@__DIR__) -e "using FVSjl; prepare_variant(ARGS[1]) || exit(1)" $r`; stdout, stderr)) ||
            println(stderr, "The region $r could not be prepared.")
    end
end
FVSjlApp.main(; OPTIONS...)
