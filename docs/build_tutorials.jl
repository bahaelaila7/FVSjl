# build_tutorials.jl — runs the stands of docs/guide/tutorials/files and writes what the tutorial pages show of them: pictures, charts, tables.
#
#   julia --project docs/build_tutorials.jl            writes everything
#   julia --project docs/build_tutorials.jl 08 17      only these pages, no pictures
#   julia --project docs/build_tutorials.jl --check    changes nothing; status 1 if a table or listing in a page is out of date
#
# In a page the text between `<!-- table grow: ... -->` and `<!-- end -->` (also `file`, `key`, `sql`, `out`) is replaced:
#   <!-- table grow | Year | TPA -->     columns of the summary table        <!-- file grow.yaml -->   the file
#   <!-- key grow -->                    the same run as a keyword file      <!-- sql carbon | SELECT ... -->  rows of the output database
#   <!-- out decide.jl -->               what the script prints
# landscape_tutorials.jl: the landscape runs, with the kinds `part`, `report`, `cuts`, `flow`, `branches` and `losses`.
# question_tutorials.jl: `econ`, `runs` and `county`.
module Tutorials
using FVSjl, SQLite, DBInterface, Printf
include(joinpath(@__DIR__, "..", "bin", "fvsjl-svs.jl"))

const HERE = joinpath(@__DIR__, "guide", "tutorials")
const FILES, IMG = joinpath(HERE, "files"), joinpath(HERE, "img")
const TREES = "grow.csv"                    # every run has a copy of it under its own name, as FVS wants
# column of the summary → heading in a page (linked to the glossary) and how it is printed
const COLS = Dict("Year" => "Year", "Tpa" => "[Trees per acre](../GLOSSARY.md#trees-per-acre)", "BA" => "[Basal area](../GLOSSARY.md#basal-area), sq ft",
    "SDI" => "[SDI](../GLOSSARY.md#stand-density-index)", "TopHt" => "[Top height](../GLOSSARY.md#top-height), ft",
    "QMD" => "[Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in", "TCuFt" => "[Volume](../GLOSSARY.md#total-volume), cu ft",
    "BdFt" => "[Board feet](../GLOSSARY.md#board-foot)", "RTpa" => "Trees cut", "RTCuFt" => "Volume cut, cu ft", "RBdFt" => "Board feet cut",
    "Mort" => "[Mortality](../GLOSSARY.md#mortality), cu ft a year", "Accret" => "[Accretion](../GLOSSARY.md#accretion), cu ft a year")

struct Run; name::String; dir::String; rows::Vector{Dict{String,String}}; end
const RUNS = Dict{String,Run}()

"Run `files/<name>.yaml` in a folder of its own."
function run_stand(name)
    get!(RUNS, name) do
        d = mktempdir(); cp(joinpath(FILES, "$name.yaml"), joinpath(d, "$name.yaml"))
        foreach(f -> isfile(joinpath(FILES, f)) && cp(joinpath(FILES, f), joinpath(d, f)), ("$name.csv", "climate_table.csv"))   # bare ground has no trees
        csv = split(strip(cd(() -> FVSjl.run_keyfile("$name.yaml"; output = :csv), d)), '\n'); h = split(csv[1], ',')
        Run(name, d, [Dict(String.(h) .=> String.(split(l, ','))) for l in csv[2:end]])
    end
end

comma(s) = (n = tryparse(Int, s); n === nothing ? s : replace(string(n), r"(?<=[0-9])(?=(?:[0-9]{3})+$)" => ","))
row(v) = "| " * join(v, " | ") * " |"
function table(name, cols)
    r = run_stand(name).rows
    join([row(get(COLS, c, c) for c in cols); row(i == 1 ? "---" : "--:" for i in eachindex(cols)); [row(c == "Year" ? x[c] : comma(x[c]) for c in cols) for x in r]], "\n")
end
function sql(name, q)
    db = SQLite.DB(joinpath(run_stand(name).dir, "FVSOut.db")); res = DBInterface.execute(db, q)
    names = String.(collect(propertynames(first(res)))); res = DBInterface.execute(db, q)
    f(v) = v isa AbstractFloat ? (isinteger(v) ? string(Int(v)) : @sprintf("%.1f", v)) : string(v)
    out = join([row(names); row("---" for _ in names); [row(f(x) for x in values(NamedTuple(r))) for r in res]], "\n"); SQLite.close(db); out
end
function block(kind, name, rest)
    kind == "table" && return table(name, rest)
    kind == "sql" && return sql(name, join(rest, " | "))
    kind == "file" && return "```" * (endswith(name, ".yaml") ? "yaml" : endswith(name, ".jl") ? "julia" : endswith(name, ".py") ? "python" : "text") * "\n" * strip(read(joinpath(FILES, name), String)) * "\n```"
    kind == "out" && return script(name)
    kind == "key" && (o = joinpath(mktempdir(), "o.key"); FVSjl.convert_yaml_to_key(joinpath(FILES, "$name.yaml"), o); return "```text\n" * strip(read(o, String)) * "\n```")
    return question_block(kind, name, rest)
end
"What a script of the tutorials prints, in a folder with the first stand as `grow.key` and `grow.tre`."
function script(name)
    d = mktempdir(); out = joinpath(d, "printed")
    FVSjl.convert_yaml_to_key(joinpath(FILES, "grow.yaml"), joinpath(d, "grow.key")); FVSjl.convert_csv_to_tre(joinpath(FILES, TREES), joinpath(d, "grow.tre"))
    cd(() -> open(io -> redirect_stdout(() -> Base.include(Module(), joinpath(FILES, name)), io), out, "w"), d)
    "```text\n" * strip(read(out, String)) * "\n```"
end
"The page with its blocks filled."
function filled(text)
    new = replace(text, r"(<!-- (table|file|key|sql|out|part|report|cuts|flow|branches|losses|econ|runs|county) ([^|>]*?) *(?:\| *((?:(?!-->).)*?) *)?-->)\n.*?<!-- end -->"s => function (m)
        h = match(r"<!-- (table|file|key|sql|out|part|report|cuts|flow|branches|losses|econ|runs|county) ([^|]*?) *(?:\| *(.*?) *)?-->", m)
        rest = h[3] === nothing ? String[] : String.(strip.(split(h[3], '|')))
        h.match * "\n" * block(h[1], h[2], rest) * "\n<!-- end -->"
    end)
    m = match(r"<!-- (\w+ [^\n]*)-->\n<!-- end -->", new); m === nothing || error("a block without contents: ", m[1])
    return new
end

# --- charts ---------------------------------------------------------------------------------------------------------------------------------
const INK = ("#1f7a4d", "#b45309", "#3b6fb6", "#8b3a62")                                # told apart also by people who do not see red or green well
function ticks(hi)
    s = 10.0^floor(log10(hi)); k = hi / s; st = k <= 1.5 ? s / 4 : k <= 3 ? s / 2 : k <= 7 ? s : 2s; 0:st:(ceil(hi / st) * st)
end
"The lines of a column of the summary, one for each run. A cut shows as a vertical drop."
function chart(title, unit, col, runs; after = nothing)
    data = map(runs) do (n, label)
        pts = Tuple{Float64,Float64}[]
        for x in run_stand(n).rows
            push!(pts, (parse(Float64, x["Year"]), parse(Float64, x[col])))
            after === nothing || parse(Float64, x["RTpa"]) == 0 || push!(pts, (parse(Float64, x["Year"]), parse(Float64, x[after])))
        end
        (label, pts)
    end
    return lines(title, unit, data)
end
"Lines over the years; they carry their names. `data`: name => points."
function lines(title, unit, data)
    W, H, L, R, T, B = 760, 340, 58, 176, 48, 34
    xs = [p[1] for (_, q) in data for p in q]; ty = ticks(maximum(p[2] for (_, q) in data for p in q)); x0, x1 = extrema(xs)
    X(x) = L + (x - x0) / (x1 - x0) * (W - L - R); Y(y) = H - B - y / last(ty) * (H - T - B)
    io = IOBuffer(); alt = "$title, $unit: " * join((@sprintf("%s from %s to %s", l, comma(string(round(Int, q[1][2]))), comma(string(round(Int, q[end][2])))) for (l, q) in data), "; ")
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 $W $H\" width=\"$W\" height=\"$H\" role=\"img\" font-family=\"system-ui,Segoe UI,Helvetica,Arial,sans-serif\"><title>$(esc(alt))</title>",
          "<rect width=\"$W\" height=\"$H\" rx=\"10\" fill=\"#fbfcf8\"/><text x=\"18\" y=\"28\" font-size=\"15\" font-weight=\"600\" fill=\"#24352b\">$(esc(title))</text><text x=\"$(W - 18)\" y=\"28\" font-size=\"12\" text-anchor=\"end\" fill=\"#5b6b60\">$(esc(unit))</text>")
    for y in ty
        @printf(io, "<path d=\"M%d %.1fH%d\" stroke=\"%s\"/><text x=\"%d\" y=\"%.1f\" font-size=\"12\" text-anchor=\"end\" fill=\"#5b6b60\">%s</text>", L, Y(y), W - R, y == 0 ? "#8b9a8f" : "#e1e7dc", L - 8, Y(y) + 4, comma(string(isinteger(y) ? Int(y) : y)))
    end
    for x in x0:20:x1; @printf(io, "<text x=\"%.1f\" y=\"%d\" font-size=\"12\" text-anchor=\"middle\" fill=\"#5b6b60\">%d</text>", X(x), H - 12, x); end
    ly = sort([(Y(q[end][2]), i) for (i, (_, q)) in enumerate(data)]); at = Dict{Int,Float64}(); prev = -Inf          # names must not overlap
    for (y, i) in ly; prev = max(y, prev + 17); at[i] = prev; end
    for (i, (l, q)) in enumerate(data)
        print(io, "<path fill=\"none\" stroke=\"$(INK[i])\" stroke-width=\"2.5\" stroke-linejoin=\"round\"", i == 1 ? "" : i == 2 ? " stroke-dasharray=\"8 4\"" : i == 3 ? " stroke-dasharray=\"2 4\" stroke-linecap=\"round\"" : " stroke-dasharray=\"12 4 2 4\"", " d=\"M",
              join((@sprintf("%.1f %.1f", X(a), Y(b)) for (a, b) in q), "L"), "\"/>")
        @printf(io, "<text x=\"%.1f\" y=\"%.1f\" font-size=\"13\" font-weight=\"600\" fill=\"%s\">%s</text>", W - R + 10, at[i] + 4, INK[i], esc(l))
    end
    print(io, "</svg>\n"); String(take!(io))
end
const CHARTS = [
    ("thin_ba", "How full the stand is", "basal area, sq ft per acre", "BA", ["grow" => "not thinned", "thin" => "small trees cut", "thin_above" => "big trees cut"], "ATBA"),
    ("thin_qmd", "How thick the average tree is", "inches at breast height", "QMD", ["grow" => "not thinned", "thin" => "small trees cut", "thin_above" => "big trees cut"], "ATQMD"),
    ("replant_volume", "Wood in the stand", "cubic feet per acre", "TCuFt", ["grow" => "no treatment", "replant" => "cut and replanted"], nothing),
    ("fire_tpa", "Living trees", "per acre", "Tpa", ["fire" => "fire", "fire_thin" => "thinned, then fire", "grow" => "no fire"], nothing),
    ("rule_ba", "Basal area", "sq ft per acre", "BA", ["grow" => "no treatment", "rule" => "thinned by the rule"], "ATBA")]

# --- pictures -------------------------------------------------------------------------------------------------------------------------------
const PICTURED = ["grow", "thin", "thin_above", "replant", "fire", "fire_thin", "rule"]
const SAY = Dict("Inventory conditions" => "today", "Beginning of cycle" => "", "Post cutting" => "after the cut", "End of projection" => "",
    "Beginning of fire (01/03)" => "the fire starts", "During the fire (02/03)" => "the fire", "After the fire (03/03)" => "after the fire")
function pictures()
    sp = species_table("IE"); json = String[]
    for n in PICTURED
        r = run_stand(n); byyear = Dict(x["Year"] => x for x in r.rows); mkpath(joinpath(IMG, n)); foreach(f -> rm(joinpath(IMG, n, f)), readdir(joinpath(IMG, n))); items = String[]
        for (i, f) in enumerate(picture_files(joinpath(r.dir, "$(n)_index.svs")))
            p = read_svs(f); m = match(r"Year=(\d+) (.*)", p.title); y, what = m[1], get(SAY, m[2], m[2]); x = get(byyear, y, Dict{String,String}())
            cut = what == "after the cut"; g(a, b) = get(x, cut ? b : a, "0")
            title = y * (isempty(what) ? "" : ", $what"); out = @sprintf("%02d.svg", i)
            write(joinpath(IMG, n, out), draw(p, sp; top = 140.0, title = title))
            alive = count(o -> o.status == 1 && o.class == 0 && o.sp != "@flame.eob" && o.sp != "SNAG2", p.objs)
            push!(items, "{\"file\":\"$n/$out\",\"year\":$y,\"what\":\"$what\",\"trees\":$alive,\"ba\":$(g("BA", "ATBA")),\"height\":$(g("TopHt", "ATTopHt")),\"diameter\":$(g("QMD", "ATQMD"))}")
        end
        push!(json, "\"$n\":[" * join(items, ",\n  ") * "]")
    end
    write(joinpath(IMG, "pictures.json"), "{" * join(json, ",\n ") * "}\n")
end

include("landscape_tutorials.jl")
include("question_tutorials.jl")

function main(args)
    check = "--check" in args; bad = String[]; only = filter(!startswith("-"), args); wanted(f) = isempty(only) || any(o -> startswith(f, o), only)
    for (f, t) in land_files()                                     # before the pages, which run them
        p = joinpath(LAND, f); isfile(p) && read(p, String) == t || (check ? push!(bad, f) : (mkpath(LAND); write(p, t)))
    end
    for f in filter(f -> endswith(f, ".md") && wanted(f), readdir(HERE))
        p = joinpath(HERE, f); s = read(p, String); t = filled(s)
        t == s || (check ? push!(bad, f) : write(p, t))
    end
    foreach(n -> read(joinpath(FILES, n * ".csv")) == read(joinpath(FILES, TREES)) || push!(bad, n * ".csv"), [PICTURED; "database"; "climate"; "climate_plant"; "disease"; "disease_fir"; "disease_larch"; "healthy_fir"; "healthy_larch"; "fire_rx"; "natural"])
    isempty(only) || check || return 0
    check && (isempty(bad) || println("out of date: ", join(bad, ", ")); return isempty(bad) ? 0 : 1)
    mkpath(IMG); foreach(c -> write(joinpath(IMG, c[1] * ".svg"), chart(c[2], c[3], c[4], c[5]; after = c[6])), [CHARTS; QUESTION_CHARTS]); foreach(((n, t),) -> write(joinpath(IMG, n * ".svg"), t), land_pictures()); pictures()
    println("tutorials written"); return 0
end
end
abspath(PROGRAM_FILE) == @__FILE__() && exit(Tutorials.main(ARGS))
