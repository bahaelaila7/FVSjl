# landscape_tutorials.jl — the landscape runs of tutorials 11 to 14: their keyword and tree files, tables, maps and charts. Part of build_tutorials.jl.
#
# All files in docs/guide/tutorials/files/landscape come from here. Stands lie in three rows (A to C, north to south) and four columns (1 to 4).

const LAND = joinpath(FILES, "landscape")
# stand → size of its trees relative to the inventory of tutorial 1, basal area today
const FOREST = ["A1" => (1.0, 95), "A2" => (1.7, 165), "A3" => (2.0, 190), "A4" => (0.8, 60), "B1" => (1.5, 175), "B2" => (2.1, 170),
                "B3" => (1.2, 120), "B4" => (1.8, 205), "C1" => (0.9, 80), "C2" => (1.6, 140), "C3" => (2.2, 210), "C4" => (1.1, 130)]
const PINES = ["A1" => (1.35, 99), "A2" => (1.65, 143), "A3" => (1.8, 165), "A4" => (1.2, 77), "B1" => (1.8, 176), "B2" => (2.1, 209),
               "B3" => (1.65, 154), "B4" => (1.5, 121), "C1" => (1.2, 88), "C2" => (1.95, 187), "C3" => (1.8, 165), "C4" => (1.35, 110)]
land_age(d) = round(Int, 45 * d^1.1 / 5) * 5
card(k, f...) = rstrip(rpad(k, 10) * join(lpad(string(x), 10) for x in f)) * "\n"

"The tree lists of all stands, one after the other, each ended by -999."
function land_trees(stands; species = nothing)
    io = IOBuffer()
    for (_, (d, ba)) in stands
        keep = ba / (77.4 * d^2); left = 0.0                         # 77.4: basal area of the inventory
        for l in readlines(joinpath(FILES, TREES))[2:end]
            f = split(l, ','); left += keep * parse(Int, f[3]); n = floor(Int, left + 0.5); left -= n; n == 0 && continue
            @printf(io, "%4s%5s%4d%2s %-2s%5.1f%4.0f%3s\n", f[1], f[2], n, f[4], something(species, f[5]), parse(Float64, f[6]) * d, parse(Float64, f[8]) * d^0.7, f[11])
        end
        println(io, "-999")
    end
    return String(take!(io))
end
const LAND_FMT = "(I4,I5,F4.0,I2,1X,A2,F5.1,T40,F3.1,T24,F4.0,T40,F3.0,T40,F3.1,T28,I3,\nT40,6I2,2I1,5I2,F3.0)\n"
land_stand(id, d; info, cycles, title, body) = "ADDSTAND\nSTDIDENT\n" * rpad(id, 27) * title * "\nNOAUTOES\n" * card("DESIGN", "", 10, 999, 4) * card("STDINFO", info[1], info[2], land_age(d), info[3:end]...) *
    card("INVYEAR", 2025) * card("NUMCYCLE", cycles) * body * "TREEFMT\n" * LAND_FMT * card("TREEDATA", 2) * "PROCESS\n"
land_places(stands, step, acres) = "AREALOCS\n" * join(@sprintf("%-28s%10g%10g%10g\n", id, (id[2] - '1') * step, ('C' - id[1]) * step, acres) for (id, _) in stands) * "-999\n"
function land_borders(stands, feet)
    ids = first.(stands)
    "NEIGHBOR\n" * join(@sprintf("%-28s%-26s%10g\n", a, b, feet) for a in ids for b in ids if a < b && abs(a[1] - b[1]) + abs(a[2] - b[2]) == 1) * "-999\n"
end
land_key(stands, tre; cycles, master, info, title, body, last = "") = card("STARTYR", 2025) * card("MSTRINT", "", 10) * card("MSTRCYCS", cycles) * card("OPEN", 2) * tre * "\n" * master *
    join(land_stand(id, d; info, cycles, title, body) for (id, (d, _)) in stands) * last * "PROJECT\nCOPYSUM\nYIELDS\nSTOP\n"

land_if(cond, acts) = "IF\n$cond\nTHEN\n$(acts)ENDIF\n"
const REPLANT = card("THINDBH", "", 0, 999, 1) * "ESTAB\n" * card("PLANT", 1, "DF", 300, 90) * "END\n"
"file name → text"
function land_files()
    f = Dict("forest.tre" => land_trees(FOREST), "pines.tre" => land_trees(PINES; species = "LP"), "stand.tre" => land_trees(filter(x -> x[1] == "B2", FOREST)))
    forest(master, body) = land_key(FOREST, "forest.tre"; cycles = 10, master = land_places(FOREST, 933, 20) * master, info = (117, 520, 0, 15, 36), title = "Bear Creek", body)
    policy(target, credit) = "NOTEXACT\n" * card("MSPOLICY", 1, 1) * "MSPLABEL= ALL\nTARGET= $target\nPRIORITY= BBA\nCREDIT= $credit\nEND\n"
    label = "SPLABEL\nALL\n"; thin = card("THINBBA", "", 80)
    f["own_rule.key"] = forest("", land_if("BBA GT 150", thin))
    f["shared.key"] = forest(policy(700000, "(BBDFT-ABDFT)*STNDAREA"), label * land_if("SELECTED EQ 1", thin))
    acres = policy(60, "SELECTED*STNDAREA")
    f["clearcut.key"] = forest(acres, label * land_if("SELECTED EQ 1", REPLANT))
    f["clearcut_limit.key"] = forest(land_borders(FOREST, 933) * card("MXCLRCUT", 20) * acres, label * land_if("SELECTED EQ 1", REPLANT))
    f["options.key"] = land_key(filter(x -> x[1] == "B2", FOREST), "stand.tre"; cycles = 10, master = "", info = (117, 520, 0, 15, 36), title = "Bear Creek",
        body = "IF\nYEAR EQ 2035\nTHEN\nALSOTRY\nCOMMENT\nno treatment\nEND\nALSOTRY\n" * thin * "ALSOTRY\n" * REPLANT * "ENDIF\n")
    beetle(weather) = land_key(PINES, "pines.tre"; cycles = 1, info = (614, 12, 0, 15, 45), title = "Pine Ridge", body = "BMIN\n" * card("MAINOUT", 2025, 100, 1) * "END\n",
        master = land_places(PINES, 0.5, 160) * "BMPPIN\n" * card("BMPARM", 1, "", 7) * card("RANNSEED", 12345) * weather * card("DISPERSE", "", 10) * "END\n",
        last = "BMPPIN\nBMHIST\n" * @sprintf("%-30s%10d%10.1f\n", "B2", 5, 40) * "-999\nEND\n")
    f["beetle.key"] = beetle(""); f["beetle_drought.key"] = beetle(card("VARYRAIN", 1, 1, -2))
    return f
end

# --- runs -----------------------------------------------------------------------------------------------------------------------------------
struct LandRun; out::String; rows::Vector{Pair{String,Vector{Vector{String}}}}; beetle::Vector{Tuple{String,Vector{String}}}; end
const LANDRUNS = Dict{String,LandRun}()
"Run files/landscape/<name>.key in a folder of its own. `rows`: the summary of each stand (a part of a split stand is a stand); `beetle`: the lines of <name>.bmm."
function run_land(name)
    get!(LANDRUNS, name) do
        d = mktempdir(); foreach(f -> cp(joinpath(LAND, f), joinpath(d, f)), readdir(LAND))
        r = FVSjl.run_landscape(joinpath(d, "$name.key"); variant = FVSjl.variant_from_code(startswith(name, "beetle") ? "BM" : "IE"))
        rows = Pair{String,Vector{Vector{String}}}[]
        for l in split(r.sum, '\n')
            startswith(l, "-999") ? push!(rows, split(l)[3] => Vector{String}[]) : isempty(strip(l)) || push!(rows[end][2], String.(split(l)))
        end
        b = joinpath(d, "$name.bmm")
        LandRun(r.out, rows, isfile(b) ? [(String(strip(l[2:27])), String.(split(l[28:end]))) for l in readlines(b)[2:end] if !occursin("STAND ID", l)] : [])
    end
end
# fields of a summary row
const S_YEAR, S_TPA, S_BA, S_VOL, S_CUT, S_CUTBF, S_ATBA = 1, 3, 4, 9, 13, 17, 18
num(x) = parse(Float64, x)
years(r) = [x[S_YEAR] for x in r.rows[1][2]]
is_cut(x) = num(x[S_CUT]) > 0
"Board feet cut on the whole landscape, by period."
harvest(name, acres = 20) = (r = run_land(name); [sum(num(q[k][S_CUTBF]) for (_, q) in r.rows) * acres for k in 1:length(years(r))-1])
"Share of the basal area at the start that beetles have killed, stand => percent by year."
function losses(name)
    r = run_land(name)
    [id => (z = [num(x[2][5]) for x in r.beetle if x[1] == id]; [100 * (1 - v / z[1]) for v in z]) for id in unique(first.(r.beetle))]
end

# --- blocks of the pages --------------------------------------------------------------------------------------------------------------------
function land_block(kind, name, rest)
    if kind == "part"                                             # the lines of a file from one that starts with rest[1] to the next that starts with rest[2]
        l = readlines(joinpath(LAND, name)); a = findfirst(startswith(rest[1]), l); b = findnext(startswith(rest[2]), l, a + 1)
        return "```text\n" * join(rstrip.(l[a:b]), "\n") * "\n```"
    end
    r = run_land(name)
    if kind == "report"                                           # lines of the report: from the rest[1]th one that holds rest[2], rest[3] lines
        l = split(r.out, '\n'); a = findall(x -> occursin(rest[2], x), l)[parse(Int, rest[1])]
        return "```text\n" * join(rstrip.(l[a:a+parse(Int, rest[3])-1]), "\n") * "\n```"
    elseif kind == "cuts"                                         # rest: names of the runs to compare
        runs = [name; rest]; q = run_land.(runs); mark(r, k) = join([id for (id, x) in r.rows if is_cut(x[k])], ", ")
        return join([row(["Year"; ["Stands cut, `$n.key`" for n in runs]]); row(fill("---", length(runs) + 1)); [row([y; [mark(x, k) for x in q]]) for (k, y) in enumerate(years(r)[1:end-1])]], "\n")
    elseif kind == "flow"
        runs = [name; rest]; h = harvest.(runs); mbf(x) = comma(string(round(Int, x / 1000)))
        return join([row(["Year"; ["`$n.key`, thousand board feet" for n in runs]]); row(["---"; fill("--:", length(runs))]); [row([y; [mbf(x[k]) for x in h]]) for (k, y) in enumerate(years(r)[1:end-1])];
                     row(["**Total**"; ["**$(mbf(sum(x)))**" for x in h]])], "\n")
    elseif kind == "branches"
        what = rest; cut(q) = sum(num(x[S_CUTBF]) for x in q); at(q, y) = q[findfirst(x -> x[S_YEAR] == y, q)]
        return join([row(["Alternative", "Board feet cut in 2035", "Basal area 2045", "Basal area 2125", "Volume 2125, cu ft"]); row(["---"; fill("--:", 4)]);
                     [row([what[i], comma(string(round(Int, cut(q)))), at(q, "2045")[S_BA], at(q, "2125")[S_BA], comma(at(q, "2125")[S_VOL])]) for (i, (_, q)) in enumerate(r.rows)]], "\n")
    elseif kind == "losses"
        runs = [name; rest]; q = losses.(runs)
        return join([row(["Stand"; ["Basal area killed by the tenth year, `$n.key`" for n in runs]]); row(["---"; fill("--:", length(runs))]);
                     [row([q[1][i][1]; [string(round(Int, x[i][2][end]), " %") for x in q]]) for i in eachindex(q[1])]], "\n")
    end
    error("unknown block $kind")
end

# --- maps and charts ------------------------------------------------------------------------------------------------------------------------
svg_open(io, W, H, alt) = print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 $W $H\" width=\"$W\" height=\"$H\" role=\"img\" font-family=\"system-ui,Segoe UI,Helvetica,Arial,sans-serif\"><title>$(esc(alt))</title>",
    "<rect width=\"$W\" height=\"$H\" rx=\"10\" fill=\"#fbfcf8\"/>")
svg_text(io, x, y, t; size = 12, anchor = "start", fill = "#5b6b60", weight = 400) = @printf(io, "<text x=\"%.1f\" y=\"%.1f\" font-size=\"%g\" text-anchor=\"%s\" fill=\"%s\" font-weight=\"%d\">%s</text>", x, y, size, anchor, fill, weight, esc(t))
mix(a, b, t) = "#" * join(string(round(Int, x + (y - x) * clamp(t, 0, 1)); base = 16, pad = 2) for (x, y) in zip(a, b))
const GREENS, KILLED = ((238, 245, 230), (31, 107, 69)), ((243, 240, 228), (139, 45, 24))
"""
One small map for each time: `panels` = heading => (stand => value, marked). The colour and the number in a square show the value; a marked stand is
orange, so that a map can be read without telling green from red.
"""
function maps(title, unit, panels, colours, top, legend)
    S, G, L, T = 32, 1, 18, 62; cols = 5; pw = 4S + 14; ph = 3S + 34; W = L + cols * pw + 4; H = T + cld(length(panels), cols) * ph + 34; io = IOBuffer()
    svg_open(io, W, H, title * ", " * unit); svg_text(io, L, 28, title; size = 15, weight = 600, fill = "#24352b"); svg_text(io, L, 46, unit)
    for (i, (head, cells)) in enumerate(panels)
        x0 = L + mod(i - 1, cols) * pw; y0 = T + fld(i - 1, cols) * ph + 14; svg_text(io, x0, y0 - 5, head; weight = 600, fill = "#24352b")
        for (id, (v, marked)) in cells
            x, y = x0 + (id[2] - '1') * S, y0 + (id[1] - 'A') * S; t = v / top
            @printf(io, "<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" rx=\"2\" fill=\"%s\"%s><title>%s: %d</title></rect>", x, y, S - G, S - G, marked ? "#f2a33a" : mix(colours[1], colours[2], t),
                    marked ? " stroke=\"#8a4b00\" stroke-width=\"2\"" : "", id, round(Int, v))
            svg_text(io, x + (S - G) / 2, y + S / 2 + 4, string(round(Int, v)); size = 11, anchor = "middle", weight = marked ? 700 : 400, fill = marked || t < 0.55 ? "#24352b" : "#ffffff")
        end
    end
    svg_text(io, L, H - 14, legend); print(io, "</svg>\n"); return String(take!(io))
end
function cut_map(name, title)
    r = run_land(name); ps = [y => [id => (num(q[k][S_BA]), is_cut(q[k])) for (id, q) in r.rows] for (k, y) in enumerate(years(r)[1:end-1])]
    maps(title, "basal area before the cut, sq ft per acre", ps, GREENS, 230, "Orange: cut in this period. Rows A to C from north to south, columns 1 to 4 from west to east.")
end
function loss_map(name, title)
    q = losses(name); ps = [string(2024 + k) => [id => (v[k], false) for (id, v) in q] for k in 1:length(q[1][2])]
    maps(title, "percent of the basal area killed since 2025", ps, KILLED, 85, "Rows A to C from north to south, columns 1 to 4 from west to east. The outbreak starts in B2.")
end
"Two or more series side by side for each period, with a line at `goal`."
function bars(title, unit, labels, series, names; goal = nothing)
    W, H, L, R, T, B = 760, 340, 58, 20, 70, 34; ty = ticks(maximum(maximum, series)); Y(y) = H - B - y / last(ty) * (H - T - B); step = (W - L - R) / length(labels); w = (step - 14) / length(series); io = IOBuffer()
    svg_open(io, W, H, title * ", " * unit); svg_text(io, 18, 28, title; size = 15, weight = 600, fill = "#24352b"); svg_text(io, W - 18, 28, unit; anchor = "end")
    for y in ty
        @printf(io, "<path d=\"M%d %.1fH%d\" stroke=\"%s\"/>", L, Y(y), W - R, y == 0 ? "#8b9a8f" : "#e1e7dc"); svg_text(io, L - 8, Y(y) + 4, comma(string(round(Int, y))); anchor = "end")
    end
    for (k, l) in enumerate(labels)
        x = L + (k - 1) * step + 7; svg_text(io, x + (step - 14) / 2, H - 12, l; anchor = "middle")
        for (i, s) in enumerate(series)
            @printf(io, "<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" rx=\"2\" fill=\"%s\"><title>%s, %s: %s</title></rect>", x + (i - 1) * w, Y(s[k]), w - 2, Y(0) - Y(s[k]), INK[i], esc(names[i]), l, comma(string(round(Int, s[k]))))
        end
    end
    x = 18.0
    for (i, n) in enumerate(names); @printf(io, "<rect x=\"%.1f\" y=\"41\" width=\"12\" height=\"12\" rx=\"2\" fill=\"%s\"/>", x, INK[i]); svg_text(io, x + 18, 51, n; weight = 600, fill = "#24352b"); x += 40 + 7.2 * length(n); end
    goal === nothing || (@printf(io, "<path d=\"M%d %.1fH%d\" stroke=\"#24352b\" stroke-width=\"1.5\" stroke-dasharray=\"6 4\"/>", L, Y(goal[2]), W - R); svg_text(io, W - R, Y(goal[2]) - 6, goal[1]; anchor = "end", weight = 600, fill = "#24352b"))
    print(io, "</svg>\n"); return String(take!(io))
end
"name of the picture → its text"
function land_pictures()
    y = years(run_land("shared"))[1:end-1]; q = run_land("options").rows; line(k) = [(num(x[S_YEAR]), num(x[S_VOL])) for x in q[k][2]]
    cut(k) = (l = Tuple{Float64,Float64}[]; for x in q[k][2]; push!(l, (num(x[S_YEAR]), num(x[S_VOL]))); is_cut(x) && push!(l, (num(x[S_YEAR]), num(x[S_VOL]) - num(x[S_CUT+1]))); end; l)
    Dict("land_own" => cut_map("own_rule", "Every stand follows its own rule"), "land_shared" => cut_map("shared", "One target for the whole landscape"),
         "land_flow" => bars("Wood cut in each decade", "thousand board feet, 240 acres", y, [harvest("own_rule") ./ 1000, harvest("shared") ./ 1000], ["own rule", "shared target"]; goal = ("target", 700)),
         "land_clearcut" => cut_map("clearcut", "Clear cuts without a limit"), "land_limit" => cut_map("clearcut_limit", "No two neighbours in the same decade"),
         "land_options" => lines("Wood in stand B2", "cubic feet per acre", ["no treatment" => cut(1), "thinned" => cut(2), "cut and replanted" => cut(3)]),
         "land_beetle" => loss_map("beetle", "The outbreak in average weather"), "land_drought" => loss_map("beetle_drought", "The same outbreak in a drought"))
end
