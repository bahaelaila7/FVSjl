# landscape_alone.jl — the runs of landscape_alone.py: FVSjl's landscape of one stand against FVS of today (every column of the summary), and what
# the landscape program of 2014 has otherwise. Call: alone_all("<out>")
include(joinpath(@__DIR__, "landscape.jl"))
alone_rows(t) = [split(l) for l in split(t, '\n') if occursin(r"^ *\d{4} ", l)]
const ALONE_2014 = [1:26;]                                               # the columns of 2014: 9 to 11 and 13 to 15 are volumes …
const ALONE_SAME = [1:10; 12:15; 17:28]                                  # … and their places today (11 and 16, saw logs, are new)
const ALONE_VOL = Set([9:12; 14:17])
function alone_case(d)
    v = first(split(basename(d), '-')); live = alone_rows(land_file(joinpath(d, "live"), "s.sum")); old = alone_rows(land_file(joinpath(d, "ref"), "e.sum"))
    r = FVSjl.run_landscape(joinpath(d, "e.key"); variant = LAND_VARIANT[v], date = "12-27-2026", time = "00:00:00")
    new = alone_rows(r.sum)
    isempty(live) && return (; name = basename(d), today = "no table", places = Int[], dmax = 0.0)
    today = new == live ? "equal" : "different: " * join(("$(a[1]) $j:$(a[j])|$(b[j])" for (a, b) in zip(live, new) for j in 1:min(length(a), length(b)) if a[j] != b[j]), ' ')
    places = Int[]; dmax = 0.0
    if length(old) == length(live)
        for (a, b) in zip(old, live), (i, j) in zip(ALONE_2014, ALONE_SAME)
            (i <= length(a) && j <= length(b)) || continue
            a[i] == b[j] && continue
            push!(places, j); x, y = parse(Float64, replace(a[i], '*' => '9')), parse(Float64, replace(b[j], '*' => '9')); j in ALONE_VOL || (dmax = max(dmax, abs(x - y)))
        end
    end
    return (; name = basename(d), today, places = sort(unique(places)), dmax)
end
function alone_all(folder)
    out = [alone_case(d) for d in sort(filter(isdir, readdir(folder; join = true)))]
    for v in unique(first(split(o.name, '-')) for o in out)
        x = filter(o -> startswith(o.name, v * "-"), out)
        n = Dict{Int,Int}(); for o in x, j in o.places; n[j] = get(n, j, 0) + 1; end
        println(v, ": ", length(x), " stands, FVSjl equal to today's FVS ", count(o -> o.today == "equal", x), "; 2014 unlike today in column: ", sort(collect(n)),
                "; largest difference outside the volumes ", maximum(o.dmax for o in x))
    end
    foreach(o -> o.today == "equal" || println(o.name, " ", first(o.today, 300)), out)
    return out
end
