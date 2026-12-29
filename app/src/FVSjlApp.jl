"""
The web app of FVSjl: a small server on this computer (127.0.0.1) and a page in the browser.

    server.jl     addresses, checks of each request, files of the page
    project.jl    projects and plans: folders with plain files
    data.jl       the stands and trees of a project (SQLite, tables FVS_StandInit and FVS_TreeInit)
    importing.jl  files the user brings: .csv .tre .key .yaml .db .xlsx .zip
    source.jl     large databases and the folder of --files: read where they are, chosen stands are copied (reader.jl)
    catalog.jl    what can happen to a stand, in plain words, and the keywords behind it
    keyfile.jl    writes the keyword file of a plan; looks for keywords that reach outside the project
    jobs.jl       runs FVSjl in processes of their own (worker.jl): queue, progress, cancel
    results.jl    reads the results database, pictures and reports
    texts.jl      glossary and keyword help from docs/guide
    zip.jl        zip and xlsx files
    precompile.jl compiles the answers to the usual requests when the package is built
"""
module FVSjlApp
using HTTP, JSON, SQLite, CodecZlib, PrecompileTools
using SQLite: DBInterface
using Base64, Dates, Printf, Random
using SHA: sha256

const APP = normpath(joinpath(realpath(@__DIR__), ".."))
const ROOT = normpath(joinpath(APP, ".."))

"A mistake of the user or of the page, with the HTTP status to answer with."
struct Problem <: Exception
    status::Int; message::String; more::Dict{String,Any}
end
Problem(status, message; more...) = Problem(status, message, Dict{String,Any}(String(k) => v for (k, v) in more))
Base.showerror(io::IO, e::Problem) = print(io, e.message)

module Svs; include(joinpath(realpath(@__DIR__), "..", "..", "bin", "fvsjl-svs.jl")); end

include("zip.jl")
include("texts.jl")
include("project.jl")
include("data.jl")
include("catalog.jl")
include("keyfile.jl")
include("jobs.jl")
include("importing.jl")
include("source.jl")
include("results.jl")
include("server.jl")
include("precompile.jl")
end
