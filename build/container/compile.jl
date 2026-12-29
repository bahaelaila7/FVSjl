# compile.jl: compiles the packages of the active environment for the container image, each before those that use it, without line numbers. `Pkg.precompile`
# has no way to pass this option.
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
foreach(compile, sort!(collect(keys(DEPS))))
const PROJECT = TOML.parsefile(Base.active_project())
haskey(PROJECT, "uuid") && make(Base.PkgId(Base.UUID(PROJECT["uuid"]), PROJECT["name"]))
