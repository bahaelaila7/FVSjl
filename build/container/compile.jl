# compile.jl: compiles the packages of the active environment for the container image, each before those that use it, without line numbers. `Pkg.precompile`
# has no way to pass this option.
#   julia --project=<environment> compile.jl          compiles them
#   julia --project=<environment> compile.jl clean    at the end: removes the code of packages that are dependencies but never loaded, such as the package manager (44 MB)
using TOML
const DEPS = Dict{String,Any}(n => only(e) for (n, e) in TOML.parsefile(joinpath(dirname(Base.active_project()), "Manifest.toml"))["deps"])
names_of(d) = d isa AbstractDict ? collect(keys(d)) : d
const DONE = Set{String}()
function compile(name)
    name in DONE && return; push!(DONE, name)
    e = DEPS[name]; foreach(compile, names_of(get(e, "deps", String[])))
    make(Base.PkgId(Base.UUID(e["uuid"]), name))
end
function make(id)
    (haskey(Base.loaded_modules, id) || Base.isprecompiled(id)) && return
    f = Base.locate_package(id); f === nothing && return
    r = Base.compilecache(id, f; flags = `--strip-metadata`)
    r isa Exception ? println("not compiled: ", id.name, "  ", sprint(showerror, r)) : println(rpad(id.name, 32), round(filesize(r[2]) / 1e6; digits = 1), " MB")
end
const PROJECT = TOML.parsefile(Base.active_project())
if get(ARGS, 1, "") != "clean"
    foreach(compile, sort!(collect(keys(DEPS))))
    haskey(PROJECT, "uuid") && make(Base.PkgId(Base.UUID(PROJECT["uuid"]), PROJECT["name"]))
else
    top = PROJECT["name"]
    used = split(read(`$(Base.julia_cmd()) --startup-file=no -g0 -e "using $top; print(join((k.name for k in keys(Base.loaded_modules)), ' '))"`, String))
    for d in readdir(first(filter(isdir, joinpath.(DEPOT_PATH, "compiled", "v$(VERSION.major).$(VERSION.minor)"))); join = true)
        basename(d) in used || startswith(basename(d), "FVSjl") || (println("never loaded: ", basename(d)); rm(d; recursive = true))
    end
end
