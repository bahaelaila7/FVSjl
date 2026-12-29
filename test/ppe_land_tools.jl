# Tools of the landscape tests: run a case of test/fixtures/ppe/land, and compare its report with the reference.
using FVSjl
const PPE_LAND = (fix = joinpath(@__DIR__, "fixtures", "ppe", "land"), root = mktempdir(), dir = Dict{String,String}())
const PPE_P5_LINES = 6

"What 2014 FVS and today's print differently for reasons that have nothing to do with PPE."
function ppe_norm(text::AbstractString)
    out = String[]; skip = 0; tab = false
    for l0 in split(replace(text, '\r' => ""), '\n')
        l = rstrip(l0)
        occursin("FOREST VEGETATION SIMULATOR     VERSION", l) && (push!(out, "<HEADER>"); continue)
        (startswith(l, "KEYWORD FILE NAME") || occursin("CUBIC SAW", l) || occursin(r"INITIAL STAND STOCKING|UPPER LIMIT IS BASED|SDI MAXIMUM RESET", l)) && continue
        # KEYDMP: 7F14.7 and columns 11-80 then, 12F14.12 and columns 11-130 now
        occursin(r"^ +PARAMETERS ARE:", l) && (push!(out, "PARAMETERS ARE"); continue)
        m = match(r"^ +COL 11 TO \d+ ='(.*)'$", l); m === nothing || (push!(out, "COLS " * rstrip(m[1])); continue)
        # composite table: volumes out
        m = match(r"^ {1,4}(\d{1,4}) +(\d+) +(\d+) +(\d+ +\d+ +\d+) +(\d+) +(\d+ +\d+ +\d+) +(\d+ +\d+ +\d+) +(\d+ +\d+ +\d+) +(\d+) +([\d.]+) (.*)$", l)
        m === nothing || (push!(out, join(("CMP", m[1], m[2], m[3], m[5], m[7], m[9], m[10], m[11]), ' ')); continue)
        l = rstrip(replace(l, r"; ECOREGION= *" => "", r"; STAND ORIGIN= *\d+" => "", "  REFERENCE CODE" => " REFERENCE CODE"))
        startswith(l, "SDI MAX") && (l = rstrip(replace(replace(l, "." => ""), r" +" => " ")))
        occursin(r"^(SPECIES CUBIC|SPECIES  CUBIC|------- -----)", l) && continue
        occursin(r"^  [A-Z0-9]{2} +\w{10} +\w{10}( +[A-Z0-9]{2} +\w{10} +\w{10})*$", l) && continue
        occursin("SUMMARY STATISTICS (PER ACRE", l) && (tab = true; skip = 6; push!(out, "<SUMMARY>"); continue)
        skip > 0 && (skip -= 1; continue)
        if tab && occursin(r"^ {0,3}\d{1,4} +\d+ +\d+ ", l)                        # summary: 26 numbers then, 28 now; volumes out
            endswith(l, " -1") && (push!(out, "SOIL HEAT " * l); continue)       # a report that the fire model of 2014 did not have
            f = split(replace(l, r" 0(\d{6}) " => s" 0 \1 "))
            k = length(f) == 26 ? [f[1:8]; f[12]; f[16:21]] : length(f) == 28 ? [f[1:8]; f[13]; f[18:23]] : f
            push!(out, "ROW " * join(k, ' ')); continue
        end
        m = match(r"^ {15}([A-Z]{4}) +([A-Z0-9_]+) +(\d{1,4})(.*)$", l)       # activity summary: number formats
        if m !== nothing
            g(t) = (x = occursin('.', t) ? tryparse(Float64, t) : nothing; x === nothing ? t : string(round(x; digits = 2)))
            l = "ACT " * join([m[1], m[2], m[3], g.(split(m[4]))...], ' ')
        end
        (isempty(strip(l)) && !isempty(out) && out[end] == "") && continue
        push!(out, l)
    end
    return out
end

"Run a case in a directory of its own (q8b continues the run that q8 paused) and return both reports, normalised."
function ppe_land_pair(c::String; variant = EastCascades(), key = joinpath(PPE_LAND.fix, c * ".key"), tre = joinpath(PPE_LAND.fix, "ecpp.tre"))
    d = mktempdir(PPE_LAND.root); PPE_LAND.dir[c] = d
    k = joinpath(d, "e.key"); cp(key, k); cp(isabspath(tre) ? tre : joinpath(PPE_LAND.fix, tre), joinpath(d, "e.tre"))
    for f in readdir(PPE_LAND.fix); startswith(f, c * "@") && cp(joinpath(PPE_LAND.fix, f), joinpath(d, split(f, '@')[2])); end      # <case>@<file>
    c == "q8b" && cp(joinpath(PPE_LAND.dir["q8"], "e.ppe"), joinpath(d, "e.ppe"))
    r = withenv("PATH" => joinpath(PPE_LAND.fix, "tools") * (c == "q7" ? ":" * joinpath(PPE_LAND.fix, "tools2") : "") * ":" * ENV["PATH"]) do
        FVSjl.run_landscape(k; variant = variant, date = "12-27-2026", time = "00:00:00")
    end
    for (u, x) in r.units; write(joinpath(d, "f$u"), x); end
    return ppe_norm(read(joinpath(PPE_LAND.fix, c * ".ref"), String)), ppe_norm(r.out)
end
ppe_land_diff(a, b) = [(i, a[i], b[i]) for i in 1:min(length(a), length(b)) if a[i] != b[i]]
ppe_words(l) = [m.match for m in eachmatch(r"[A-Za-z]{2,}", l)]

"""
Read a beetle case's master keyword file up to PROJECT, stands included, in a directory of its own with its tree files.
`wwpb`: the beetle's options; `stand_ids`, `locs`: the stands and the AREALOCS records; `dumps`: the options after each BMPPIN block (bmpdmp.f's format).
"""
function ppe_beetle_keys(key::AbstractString)
    d = mktempdir(); fix = joinpath(@__DIR__, "fixtures", "wwpb_ppin"); dumps = String[]
    for q in (fix, joinpath(fix, "drv")), f in readdir(q); endswith(f, ".tre") && cp(joinpath(q, f), joinpath(d, f); force = true); end
    k = joinpath(d, basename(key)); cp(key, k)
    P = FVSjl.ppe_open(k; variant = BlueMountains()); bmppin = FVSjl._PPIN["BMPPIN"]
    FVSjl._PPIN["BMPPIN"] = (P, r, w) -> (x = bmppin(P, r, w); push!(dumps, sprint(io -> FVSjl.wwpb_ppin_dump(io, P.wwpb, length(dumps) + 1))); x)
    try
        cd(d) do; while FVSjl.ppin!(P) === :stand; FVSjl.ppe_instnd!(P); end; end
    finally
        FVSjl._PPIN["BMPPIN"] = bmppin; rm(d; recursive = true, force = true)
    end
    return (; wwpb = P.wwpb, stand_ids = [t.stdid for t in P.st], locs = P.sp.las, dumps)
end
