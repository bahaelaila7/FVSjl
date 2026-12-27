#!/usr/bin/env julia
# =============================================================================
# fvsjl-run.jl — run an FVS stand and write its summary.
#
#   julia --project bin/fvsjl-run.jl <key.{key,yaml}> [--variant XX] [--output sum|csv|out] [-o out]
#   julia --project bin/fvsjl-run.jl --landscape <master.key> --variant XX
#
# `--landscape` runs a master keyword file (many stands together: ADDSTAND, PROJECT, YIELDS; docs/KEYWORDS.md, "Landscape runs") and
# writes <stem>.out, <stem>.sum and the other files the keywords ask for next to it.
#
# Output goes to stdout (or a file with -o). Two run-level choices, because a legacy
# `.key`/`.tre` carries neither:
#   --variant XX      the two-letter variant code. A YAML's `variant:` is used when omitted; a
#                     `.key` defaults to SN. (flag overrides)
#   --output  sum|csv the summary format. `.sum` (legacy fixed-column) is the default; `csv`
#                     is the modern named-column form. A YAML's `output_format:` is used when
#                     omitted; an explicit --output overrides it. Default sum. `out` returns the report text FVS
#                     writes to the `.out` (FFE Stand Carbon Report, COVER canopy statistics) — never in the .sum.
#
# The companion tree file (`<stem>.csv`/`.tre`) is found by base name (see docs/FORMATS.md).
# =============================================================================
using FVSjl

function main(args)
    pos = String[]; variant = nothing; output = nothing; outfile = nothing; land = false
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
        println(stderr, "usage: fvsjl-run <key.{key,yaml}> [--variant XX] [--output sum|csv|out] [-o outfile]")
        return 1
    end
    key = pos[1]
    isfile(key) || (println(stderr, "error: no such file: $key"); return 1)
    if land
        try
            return run_landscape_files(key; variant = variant)
        catch e
            println(stderr, "error: ", sprint(showerror, e)); return 1
        end
    end
    local txt
    try
        txt = run_keyfile(key; variant = variant, output = output)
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

exit(main(ARGS))
