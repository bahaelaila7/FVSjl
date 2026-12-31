# julia --project=<FVSjl> landscape.jl <folder>: FVSjl's landscape runs of the cases of landscape.py, compared with the reference programs. One line for each case in <folder>/results.txt.
using FVSjl
isdefined(@__MODULE__, :PPE_LAND) || include(joinpath(@__DIR__, "..", "..", "ppe_land_tools.jl"))

const LAND_VARIANT = Dict("ec" => EastCascades(), "bm" => BlueMountains(), "ie" => InlandEmpire(), "kt" => FVSjl.variant_from_code("KT"), "so" => FVSjl.variant_from_code("SO"), "beetle" => BlueMountains())
land_file(d, x) = isfile(joinpath(d, x)) ? read(joinpath(d, x), String) : ""
"A summary of the landscape without volumes (26 numbers a line in 2014, 28 now), and lines with a year in the columns `col`, before 2010: the third cycle starts from stands whose mortality is computed otherwise since 2014."
land_rows(t, ix) = [split(l)[ix] for l in split(t, '\n') if !isempty(strip(l)) && !startswith(l, "-999") && parse(Int, split(l)[1]) < 2010]
land_upto(t, col) = [l for l in split(t, '\n') if (y = tryparse(Int, strip(rpad(l, col.stop)[col]))) === nothing || y < 2010]

"""
What has changed since 2014 without being part of the landscape, shown stand by stand with landscape_alone.py: volumes (in IE and KT
merchantable cubic feet and board feet, in EC, BM and SO the total too), the density index of the summary (Reineke's then) (STNDTABS also takes the labels of the sample trees from the volumes, GETPRT; the mistletoe table has them, their shares and the
basal area of the mortality, STBAM = BA / STVOL * STVOLM),
and the code of a species of IE.
"""
function land_mask(l)
    occursin(r"(CUFT|BDFT)(/YR)? +\d+\.% ", l) && return "VOLUME"
    f = split(l)
    (startswith(l, "ROW ") && length(f) == 18) && return join(f[[1:5; 7:8; 10; 13; 15; 17:18]], ' ')
    (startswith(l, "ROW ") && length(f) == 16) && return join(f[[1:5; 7:11; 13:16]], ' ')
    l = replace(l, r"\bPM(?= *(=|  | [A-Z]{2}\b))" => "PI")
    return replace(l, r"^( {8,9}\d{1,3} {5})\S{2,3} +(?=\d+\.\d\d +\d+\.\d\d )" => s"\1")
end
"The same text, and numbers that differ in the last place only (the old program is compiled without the settings of the strict oracles)."
function land_alike(a, b)
    a == b && return true
    x = split(a); y = split(b); length(x) == length(y) || return false
    near(p, q) = (u = tryparse(Float64, p); v = tryparse(Float64, q); u !== nothing && v !== nothing && occursin('.', p) && abs(u - v) <= max(2e-5 * abs(u), startswith(a, "ACT ") ? 0.0101 : 0.0))
    return all(((p, q),) -> p == q || near(p, q), zip(x, y))
end
"Lines that differ by one unit in the last of the four digits printed: the density index of 2014 (BSDI) is summed otherwise; FVSjl has the one of today bit for bit (landscape_alone.py)."
function land_digit(a, b)
    x = split(a); y = split(b); length(x) == length(y) || return false
    unit(p) = (m = match(r"^-?0\.\d{4}E([+-]\d\d)$", p); m === nothing ? 0.0 : 1.01e-4 * 10.0^parse(Int, m[1]))
    return all(((p, q),) -> p == q || (unit(p) > 0 && unit(q) > 0 && abs(parse(Float64, p) - parse(Float64, q)) <= unit(p)), zip(x, y))
end
land_report(t) = land_mask.(ppe_norm(t))
land_unlike(a, b) = [x for x in ppe_land_diff(a, b) if !land_alike(x[2], x[3])]

function land_case(d)
    v = first(split(basename(d), '-')); ref = joinpath(d, "ref"); fvs = split(land_file(ref, "status") * " ", ' ')[1]; ended = fvs in ("0", "10", "20", "30")
    r = try; FVSjl.run_landscape(joinpath(d, "e.key"); variant = LAND_VARIANT[v], date = "12-27-2026", time = "00:00:00")
    catch e; return ended ? "FVSjl stops: $(first(sprint(showerror, e), 200))" : "both stop ($fvs)"; end
    ended || return "FVS stops ($fvs)"
    if v == "beetle"
        bad = String[]
        land_upto(r.bml, 2:5) == land_upto(land_file(ref, "e.bml"), 2:5) || push!(bad, "bml"); land_upto(r.bmc, 7:10) == land_upto(land_file(ref, "e.bmc"), 7:10) || push!(bad, "bmc")
        land_rows(r.sum, [1:9; 13; 14; 18:25; 27:28]) == land_rows(land_file(ref, "e.sum"), [1:9; 12; 13; 16:23; 25:26]) || push!(bad, "sum")
        return isempty(bad) ? (isempty(r.bml) ? "equal, no beetle" : "equal") : "different: " * join(bad, ' ')
    end
    a = land_report(land_file(ref, "e.out")); b = land_report(r.out); x = land_unlike(a, b)
    length(a) == length(b) && isempty(x) && return "equal"
    if isfile(joinpath(d, "repaired", "e.out"))
        a = land_report(land_file(joinpath(d, "repaired"), "e.out")); x = land_unlike(a, b)
        length(a) == length(b) && isempty(x) && return "repaired"
    end
    length(a) == length(b) && all(((_, p, q),) -> land_digit(p, q), x) && return "equal but for the last digit: $(length(x)) lines"
    return "different: $(length(a)) $(length(b)) lines, $(length(x)) unlike; " * (isempty(x) ? "" : "$(x[1][1]): $(first(strip(x[1][2]), 90)) | $(first(strip(x[1][3]), 90))")
end

function land_all(folder)
    out = [(basename(d), land_case(d)) for d in sort(filter(isdir, readdir(folder; join = true)))]; kind(x) = first(split(x[2], r"[:(,]"))
    write(joinpath(folder, "results.txt"), join(("$(rpad(a, 16)) $b" for (a, b) in out), '\n') * "\n")
    foreach(k -> println(k, " ", count(x -> kind(x) == k, out)), unique(kind.(out)))
end
isempty(ARGS) || land_all(abspath(ARGS[1]))
