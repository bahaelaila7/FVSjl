#!/usr/bin/env julia
# =============================================================================
# fvsjl-run.jl — run an FVS stand and write its summary.
#
#   julia --project bin/fvsjl-run.jl <key.{key,yaml}> [--variant XX] [--output sum|csv|out|mainout] [-o out]
#   julia --project bin/fvsjl-run.jl --landscape <master.key> --variant XX
#
# `--landscape` runs a master keyword file (many stands together: ADDSTAND, PROJECT, YIELDS; docs/guide/KEYWORDS.md, "Landscape runs") and
# writes <stem>.out, <stem>.sum and the other files the keywords ask for next to it.
#
# Output goes to stdout (or a file with -o). Two run-level choices, because a legacy
# `.key`/`.tre` carries neither:
#   --variant XX      the two-letter variant code. A YAML's `variant:` is used when omitted; a
#                     `.key` defaults to SN. (flag overrides)
#   --output  sum|csv the summary format. `.sum` (legacy fixed-column) is the default; `csv`
#                     is the modern named-column form. A YAML's `output_format:` is used when
#                     omitted; an explicit --output overrides it. Default sum. `out` returns the report text FVS
#                     writes to the `.out` (FFE Stand Carbon Report, COVER canopy statistics) — never in the .sum; `mainout` the whole report.
#
# The command line of FVS works too (docs/guide/COMMAND_LINE.md): --keywordfile=, --stoppoint=, --restart=, --version, --build-info, and the questions for
# the file names when there is no --keywordfile. The run then writes the files FVS writes (.out, .sum, .trl, ...) and ends with FVS's exit status.
# The variant comes from --variant or, as with FVS, from the program's name: make a link named FVSie, FVSsn, ... to bin/FVS.
#
# The companion tree file (`<stem>.csv`/`.tre`) is found by base name (see docs/guide/FORMATS.md).
# =============================================================================
using FVSjl
Base.Experimental.@compiler_options compile=min optimize=0 infer=false      # this script is only read once: it need not be compiled (3 s)

"The variant in the name the program was started by (bin/FVS passes it on), or `nothing`."
function program_variant(name = get(ENV, "FVSJL_PROGRAM", PROGRAM_FILE))
    m = match(r"^FVS(?!jl)([a-z]{2})(?![a-z])"i, basename(name))
    m === nothing && return nothing
    try return variant_from_code(uppercase(m[1])) catch; error("$(basename(name)): FVSjl has no variant $(uppercase(m[1]))") end
end

# A run with FVS's own arguments; `rest` is `args` without --variant.
function fvs_program(rest, variant)
    if variant === nothing                                                  # a YAML names its own
        k = findlast(startswith("--keywordfile="), rest)
        f = k === nothing ? "" : split(rest[k], "="; limit = 2)[2]
        variant = isfile(f) ? FVSjl._resolve_variant(f, nothing) : Southern()
    end
    load_variant(variant)
    try
        return Base.invokelatest(fvs_main, rest; variant = variant)
    catch e
        flush(stdout); println(stderr, "error: ", sprint(showerror, e)); return 2       # what gfortran's run-time errors end with
    end
end

function main(args)
    named = program_variant()
    rest = String[]; given = named; i = 1
    while i <= length(args)
        if args[i] in ("--variant", "-v") && i < length(args)
            given = variant_from_code(args[i+1]); i += 2
        elseif startswith(args[i], "--variant=")
            given = variant_from_code(split(args[i], "=", limit = 2)[2]); i += 1
        else
            push!(rest, args[i]); i += 1
        end
    end
    if named !== nothing && !any(a -> a in ("-o", "-f", "--output", "--landscape") || startswith(a, "--output=") || !startswith(a, "-"), rest) ||
       isempty(rest) && !isempty(args) || any(a -> a in ("--version", "--build-info") || any(p -> startswith(a, p), ("--keywordfile=", "--stoppoint=", "--restart=")), rest)
        return fvs_program(rest, given)
    end
    return summary_run(args, named)
end

function summary_run(args, named)
    pos = String[]; variant = named; output = nothing; outfile = nothing; land = false
    i = 1
    while i <= length(args)
        a = args[i]
        if a in ("--variant", "-v")
            variant = variant_from_code(args[i+1]); i += 2
        elseif a in ("--output", "-f")
            output = Symbol(lowercase(args[i+1])); i += 2
        elseif a == "--landscape"
            land = true; i += 1
        elseif a == "-o"
            outfile = args[i+1]; i += 2
        elseif startswith(a, "--variant=")
            variant = variant_from_code(split(a, "=", limit = 2)[2]); i += 1
        elseif startswith(a, "--output=")
            output = Symbol(lowercase(split(a, "=", limit = 2)[2])); i += 1
        else
            push!(pos, a); i += 1
        end
    end
    if isempty(pos)
        println(stderr, "usage: fvsjl-run <key.{key,yaml}> [--variant XX] [--output sum|csv|out|mainout] [-o outfile]")
        println(stderr, "       fvsjl-run [--variant XX] --keywordfile=<key> [--stoppoint=code,year[,file]] | --restart=<file> | --version | --build-info")
        return 1
    end
    key = pos[1]
    isfile(key) || (println(stderr, "error: no such file: $key"); return 1)
    try load_variant(FVSjl._resolve_variant(key, variant)) catch end          # an unknown variant is reported by the run
    if land
        try
            return Base.invokelatest(run_landscape_files, key; variant = variant)
        catch e
            println(stderr, "error: ", sprint(showerror, e)); return 1
        end
    end
    local txt
    try
        txt = Base.invokelatest(run_keyfile, key; variant = variant, output = output)
    catch e
        println(stderr, "error: ", sprint(showerror, e)); return 1
    end
    if outfile === nothing
        print(txt)
    else
        write(outfile, txt); println("wrote ", outfile)
    end
    return 0
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main(ARGS))
end
