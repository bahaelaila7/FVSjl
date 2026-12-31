# julia --project=<FVSjl> interface.jl <folder>: the scripts of interface.py in FVSjl, compared with what the shared library of FVS returned and wrote. One line for each script in <folder>/results.txt.
using FVSjl
isdefined(@__MODULE__, :api_trace) || include(joinpath(@__DIR__, "..", "..", "helpers", "api_script.jl"))

iface_plain(t) = [rstrip(replace(l, r"\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON \()?[0-9a-f]{8}" => "#")) for l in split(t, '\n')]
iface_lines(p) = filter(l -> l != " Not yet implemented" && !isempty(l), iface_plain(String(Char.(read(p)))))

"What the calls returned, without the table that a SCREEN card prints, and without bapctile at stop point 7, where FVS still has the percentiles of the stand before (FVSjl: 0)."
function iface_calls(p)
    at7 = false; out = String[]
    for l in iface_lines(p)
        occursin(r"^[>a-z]", l) || continue
        startswith(l, "fvs ") && (at7 = split(l)[5] == "7")
        at7 && startswith(l, "tree bapctile") || push!(out, l)
    end
    return out
end

function iface_case(d)
    ref = joinpath(d, "ref"); st = read(joinpath(ref, "status"), String); v = read(joinpath(d, "variant"), String)
    got = try; cd(() -> api_trace(FVSjl.variant_from_code(v), readlines("script.txt")), d)
    catch e; return st == "0" ? "FVSjl stops: $(first(sprint(showerror, e), 200))" : "both stop ($st)"; end
    write(joinpath(d, "trace.txt"), join(got, '\n') * "\n"); a = iface_calls(joinpath(ref, "trace.txt")); b = iface_calls(joinpath(d, "trace.txt")); n = min(length(a), length(b)); i = findfirst(k -> a[k] != b[k], 1:n)
    st == "0" || return "FVS stops ($st), " * (i === nothing || i >= n ? "equal up to there" : "different before it: line $i $(first(a[i], 60))")
    if i !== nothing || length(a) != length(b)
        j = something(i, n); k = something(findlast(l -> startswith(l, ">"), a[1:j]), 1)
        return "different: $(length(a)) $(length(b)) lines; after '$(a[k])' line $j: $(first(a[j], 110)) | $(first(b[j], 110))"
    end
    for f in sort(filter(f -> splitext(f)[2] in (".sum", ".out", ".trl"), readdir(ref)))
        isfile(joinpath(d, f)) || return "different: no $f"
        x, y = iface_lines(joinpath(ref, f)), iface_lines(joinpath(d, f)); m = min(length(x), length(y)); q = findfirst(k -> x[k] != y[k], 1:m)
        (q === nothing && length(x) == length(y)) || return "different: $f $(length(x)) $(length(y)) lines, line $(something(q, m)): $(first(strip(x[something(q, m)]), 100)) | $(first(strip(y[something(q, m)]), 100))"
    end
    return "equal"
end

function iface_all(folder)
    FVSjl._CASE_UUID[] = true; out = try [(basename(d), iface_case(d)) for d in sort(filter(isdir, readdir(folder; join = true)))] finally FVSjl._CASE_UUID[] = false end; kind(x) = first(split(x[2], r"[:(,]"))
    write(joinpath(folder, "results.txt"), join(("$(rpad(a, 12)) $b" for (a, b) in out), '\n') * "\n"); foreach(k -> println(k, " ", count(x -> kind(x) == k, out)), unique(kind.(out)))
end
isempty(ARGS) || iface_all(abspath(ARGS[1]))
