#!/usr/bin/env julia
# fvsjl-svs.jl — draw the pictures of the Stand Visualization System (SVS) as SVG images.
#
#   julia bin/fvsjl-svs.jl stand_index.svs                  every picture of a run → stand_001.svg, stand_002.svg, ...
#   julia bin/fvsjl-svs.jl stand_001.svs stand_005.svs      these pictures
#
# The keyword SVS makes FVS and FVSjl write `<stand>_index.svs` and one `<stand>_NNN.svs` for each picture. This program needs no
# other package and no SVS. It draws the one-acre (or one-hectare) plot from a corner, each tree at its place with its height, crown
# width and crown length. Shapes and colors are simple: needle trees are pointed, broadleaved trees round.
#
# Options: --variant IE   the variant of the run, for species names (a code can mean different trees in different variants)
#          -o DIR         folder for the images (default: beside the index or .svs file)
#          --angle 30     direction to look from, in degrees
#          --top 150      height in feet that must fit in the picture (default: the tallest tree); the same for all makes them comparable
#          --title TEXT   title instead of the one in the file
#          --plain        no title and no legend
using Printf

struct Obj
    sp::String; id::Int; class::Int; status::Int
    dbh::Float64; ht::Float64; dir::Float64; r::Float64; cr::Float64      # inches, feet, degrees, feet, share of the height
    x::Float64; y::Float64; z::Float64; width::Float64                    # width: of a flame
end

struct Picture; title::String; size::NTuple{2,Float64}; metric::Bool; round::Bool; objs::Vector{Obj}; end

# --- reading --------------------------------------------------------------------------------------------------------------------------------
"The objects of one `.svs` file (format 2; svout.f). Metric files are converted to feet and inches."
function read_svs(path)
    title = ""; sz = (208.71, 208.71); metric = false; round_ = false; objs = Obj[]
    for l in eachline(path)
        if startswith(l, "#TITLE"); title = strip(l[7:end])
        elseif startswith(l, "#PLOTSIZE"); sz = Tuple(parse.(Float64, split(l)[2:3]))
        elseif startswith(l, "#UNITS"); metric = occursin("METRIC", l)
        elseif startswith(l, "#CIRCLE"); round_ = true
        elseif isempty(strip(l)) || l[1] in ('#', ';'); continue
        else
            f = split(l); length(f) >= 22 || continue
            n = tryparse.(Float64, f[2:end]); any(isnothing, n[1:21]) && continue
            a, h = metric ? (3.28084, 1 / 2.54) : (1.0, 1.0)
            push!(objs, Obj(f[1], Int(n[1]), Int(n[2]), Int(n[4]), n[5] * h, n[6] * a, n[8], n[10] * a, n[11], n[end-2] * a, n[end-1] * a, n[end] * a, n[10] * a))
        end
    end
    k = metric ? 3.28084 : 1.0
    Picture(title, sz .* k, metric, round_, objs)
end

"The pictures an index file lists, or the file itself. FVS writes the index beside the keyword file and the pictures into the folder it was started in: both are looked at."
function picture_files(path)
    endswith(path, "_index.svs") || return [path]
    out = String[]
    for l in eachline(path)
        m = match(r"\"([^\"]*\.svs)\"\s*$", l)
        m === nothing && continue
        k = findfirst(isfile, [joinpath(dirname(path), basename(m[1])), basename(m[1])])
        k === nothing || push!(out, k == 1 ? joinpath(dirname(path), basename(m[1])) : basename(m[1]))
    end
    isempty(out) && error("the pictures of $path are neither beside it nor in this folder")
    unique(out)
end

# --- species --------------------------------------------------------------------------------------------------------------------------------
const DATA = joinpath(@__DIR__, "..", "data")
const FOLDER = Dict("SN" => "southern", "NE" => "northeast", "CS" => "centralstates", "LS" => "lakestates", "CR" => "centralrockies", "KT" => "kootenai",
    "IE" => "inlandempire", "EM" => "easternmontana", "TT" => "teton", "UT" => "utah", "BM" => "bluemountains", "CI" => "centralidaho",
    "BC" => "britishcolumbia", "NC" => "klamath", "OC" => "oregoncoast", "OP" => "olympic", "AK" => "southeastalaska", "WC" => "westcascades",
    "PN" => "pacificnorthwest", "EC" => "eastcascades", "SO" => "southcentraloregon", "CA" => "centralcalifornia", "WS" => "westsierra", "ON" => "ontario")

function csv_columns(path, names...)
    ls = readlines(path); h = split(ls[1], ','); k = [findfirst(==(n), h) for n in names]
    any(isnothing, k) && return Vector{Vector{String}}()
    [String.(strip.(split(l, ',')[k])) for l in ls[2:end] if !startswith(l, "#")]
end

"Species code → (FIA number, common name). Without a variant the meaning the code has in most variants."
function species_table(variant)
    nm = Dict(parse(Int, a) => b for (a, b) in csv_columns(joinpath(DATA, "species_common_names.csv"), "code_fia", "name"))
    votes = Dict{String,Dict{Int,Int}}()
    for (v, d) in FOLDER
        variant === nothing || v == variant || continue
        p = joinpath(DATA, d, "species_coefficients.csv"); isfile(p) || continue
        for (a, f) in csv_columns(p, "code_alpha", "code_fia")
            n = tryparse(Int, f); n === nothing && continue
            q = get!(votes, a, Dict{Int,Int}()); q[n] = get(q, n, 0) + 1
        end
    end
    Dict(a => (n = first(sort!(collect(q); by = x -> (-x[2], x[1])))[1]; (n, get(nm, n, a))) for (a, q) in votes)
end

# form and colors (light, middle, dark) by FIA number
function look(fia)
    fia in 70:73        && return (:fir, "#d3cf62", "#b5b044", "#8a8630")          # larch
    fia in 200:209      && return (:fir, "#6a9f55", "#457a3a", "#2e592a")          # Douglas-fir
    fia in 90:99        && return (:spire, "#8ba6b4", "#64828f", "#455f6b")        # spruce
    fia in 10:29        && return (:spire, "#74aa9b", "#4a8777", "#2f6256")        # true fir
    fia in 260:269      && return (:fir, "#7fa56b", "#5c844d", "#416238")          # hemlock
    (fia in 40:69 || fia in 210:259) && return (:fir, "#8ba85a", "#69873f", "#4b642c")   # cedar, juniper, redwood
    fia in (108, 105, 119, 129) && return (:pine, "#93b06a", "#71914c", "#516d35")   # lodgepole, jack and white pine
    fia in (116, 122, 121, 131) && return (:pine, "#b5ad5c", "#938a3e", "#6c652b")   # ponderosa, Jeffrey, longleaf and loblolly pine
    fia in 100:139      && return (:pine, "#8fae5e", "#6b8d44", "#4c692f")         # pine
    fia < 300           && return (:fir, "#7a9f6a", "#587d4c", "#3f5d37")
    fia in 740:749      && return (:round, "#c3cf6f", "#a3b14d", "#7e8b38")        # aspen, cottonwood
    fia in 800:849      && return (:round, "#9fb35a", "#7d9240", "#5c6e2d")        # oak
    fia in 310:329      && return (:round, "#8fc069", "#6c9f4b", "#4f7a36")        # maple
    return (:round, "#a5bf73", "#829d53", "#61793b")
end
const DEAD = Dict(90 => ("#a9a75c", "#8b8a44", "#69682f"), 91 => ("#c06a3e", "#9d4f2b", "#74381d"), 92 => ("#b59468", "#94754d", "#6d5537"),
                  98 => ("#b8693f", "#97502d", "#6f3a20"), 97 => ("#6b6460", "#4d4744", "#33302e"))

# --- shapes in a unit box: x from -1 to 1 is the crown width, y from 0 (crown base) to -1 (tip) ----------------------------------------------
poly(pts) = "M" * join((@sprintf("%.3g %.3g", x, y) for (x, y) in pts), "L") * "Z"
wob(k) = (h = sin(12.9898k) * 43758.5453; h - floor(h))                            # 0 to 1, always the same
function crown(form, light, mid, dark, v)
    form === :round && return round_crown(light, mid, dark, v)
    n, p, q = form === :spire ? (9, 0.95, 0.62) : form === :pine ? (5, 0.55, 0.72) : (7, 0.8, 0.58)
    r(i) = (i / n)^p * (0.9 + 0.16 * wob(31v + i)); y(i) = -1 + i / n
    side(s) = (P = [(0.0, -1.0)]; for i in 1:n; e = r(i); push!(P, (s * e, y(i) + 0.012)); i < n && push!(P, (s * e * q, y(i) - 0.01)); end; P)
    R, L = side(1), side(-1)
    io = IOBuffer(); print(io, "<path fill=\"", mid, "\" d=\"", poly(vcat(R, [(0.0, 0.05)], reverse(L)[1:end-1])), "\"/>")
    inner = [((i % 2 == 0 ? 0.12 : -0.1) * r(max(i, 1)), y(i)) for i in n:-1:1]                      # the shaded side
    print(io, "<path fill=\"", dark, "\" d=\"", poly(vcat(R, [(0.0, 0.05)], inner)), "\"/>")
    hl = join((poly([(-0.94r(i), y(i) + 0.005), (-0.3r(i), y(i) - 0.55 / n), (-0.2r(i), y(i) - 0.12 / n)]) for i in 2:n))
    print(io, "<path fill=\"", light, "\" d=\"", hl, "\"/>"); String(take!(io))
end
function blob(cx, cy, rx, ry, v; n = 14)
    [(cx + rx * (0.9 + 0.17 * wob(7v + k)) * cos(2pi * k / n), cy + ry * (0.9 + 0.17 * wob(7v + k)) * sin(2pi * k / n)) for k in 0:n-1]
end
round_crown(light, mid, dark, v) = string("<path fill=\"", dark, "\" d=\"", poly(blob(0.08, -0.47, 0.95, 0.5, v; n = 18)), "\"/><path fill=\"", mid, "\" d=\"",
    poly(blob(-0.12, -0.55, 0.78, 0.4, v + 1)), poly(blob(0.4, -0.4, 0.4, 0.2, v + 2; n = 10)), "\"/><path fill=\"", light, "\" d=\"",
    poly(blob(-0.35, -0.68, 0.36, 0.18, v + 3; n = 10)), poly(blob(0.15, -0.8, 0.25, 0.1, v + 4; n = 9)), poly(blob(-0.5, -0.38, 0.22, 0.1, v + 5; n = 8)), "\"/>")
const STUBS = join((poly([(0.0, y), (s * w, y - 0.05), (0.0, y - 0.022)]) for (s, y, w) in ((1, -0.1, 0.5), (-1, -0.25, 0.55), (1, -0.42, 0.42), (-1, -0.55, 0.36), (1, -0.7, 0.28), (-1, -0.82, 0.18))))
const FLAME = ("M-1 0L-.8-.45L-.55-.2L-.3-.85L-.05-.4L.15-1L.45-.35L.65-.62L1 0Z", "M-.6 0L-.45-.28L-.25-.12L-.05-.55L.2-.2L.4-.4L.6 0Z")

# --- the picture ----------------------------------------------------------------------------------------------------------------------------
esc(s) = replace(s, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;")
function draw(p::Picture, species; angle = 30.0, top = nothing, title = nothing, plain = false, W = 960)
    S = maximum(p.size); az = deg2rad(angle); el = deg2rad(17); D = 2.15S; f = 1.36W                  # camera: D from the middle, 17 degrees up
    fw = (sin(az) * cos(el), cos(az) * cos(el), -sin(el)); rt = (cos(az), -sin(az), 0.0); up = (sin(az) * sin(el), cos(az) * sin(el), cos(el))
    c = (p.size[1] / 2, p.size[2] / 2, 0.0) .- D .* fw
    cam(x, y, z) = (d = (x, y, z) .- c; (sum(d .* rt), sum(d .* up), sum(d .* fw)))
    tall = something(top, maximum((o.ht for o in p.objs if o.status == 1 && o.sp != "@flame.eob"); init = 20.0))
    raw(x, y, z) = ((a, b, d) = cam(x, y, z); (f * a / d, -f * b / d, d))
    far, near = raw(p.size[1], p.size[2], 0)[2], raw(0, 0, 0)[2]
    y0 = min(raw(p.size[1] / 2, p.size[2] / 2, tall)[2], raw(p.size[1], p.size[2], tall)[2], far - 60) - (plain ? 14 : 44)
    yb = near + 22; H = round(Int, yb - y0 + (plain ? 0 : 34))
    P(x, y, z = 0.0) = ((a, b, d) = raw(x, y, z); (W / 2 + a, b - y0, d))
    pt(q) = @sprintf("%.1f %.1f", q[1], q[2])
    io = IOBuffer(); tt = esc(something(title, replace(p.title, r"^Stand=(\S+) +Year=0*(\d+) *" => s"\1, \2: ")))
    print(io, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 $W $H\" width=\"$W\" height=\"$H\" font-family=\"system-ui,Segoe UI,Helvetica,Arial,sans-serif\"><title>$tt</title><defs>",
          "<linearGradient id=\"sky\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"><stop offset=\"0\" stop-color=\"#b9d6e8\"/><stop offset=\"1\" stop-color=\"#eef4f1\"/></linearGradient>",
          "<linearGradient id=\"gr\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"><stop offset=\"0\" stop-color=\"#cdd6b4\"/><stop offset=\"1\" stop-color=\"#a9b685\"/></linearGradient>",
          "<path id=\"t\" d=\"M-1 0L-.25-1L.25-1L1 0Z\" fill=\"#6b5443\"/><path id=\"s\" d=\"M-1 0L-.35-1L.35-1L1 0Z\" fill=\"#8f8a83\"/><path id=\"b\" d=\"$STUBS\" fill=\"#8f8a83\"/><path id=\"bk\" d=\"$STUBS\" fill=\"#45403d\"/>",
          "<path id=\"tk\" d=\"M-1 0L-.25-1L.25-1L1 0Z\" fill=\"#3b3633\"/><g id=\"fl\"><path d=\"$(FLAME[1])\" fill=\"#ee7a1e\"/><path d=\"$(FLAME[2])\" fill=\"#ffd447\"/></g>")
    live = [o for o in p.objs if o.sp != "@flame.eob" && !(o.sp in ("RANGEPOLE", "SNAG2")) && o.class == 0 && o.status == 1]
    fia(o) = get(species, o.sp, (0, o.sp))[1]
    defs = Dict{Any,String}()
    function crownid(o, v)
        k = haskey(DEAD, o.class) ? (look(fia(o))[1], o.class, v) : (o.sp, 0, v)
        get!(defs, k) do
            id = "c$(length(defs))"; L = look(fia(o)); col = haskey(DEAD, o.class) ? DEAD[o.class] : L[2:4]
            print(io, "<g id=\"$id\">", crown(L[1], col..., v), "</g>"); id
        end
    end
    trees = sort!([o for o in p.objs if o.status == 1 && o.sp != "RANGEPOLE"]; by = o -> -P(o.x, o.y, o.z)[3])
    for o in trees; o.sp == "@flame.eob" || o.class in (94, 96) || crownid(o, o.id % 3); end
    hor = max(P(p.size[1], p.size[2])[2] - 30, 0)
    @printf(io, "</defs><rect width=\"%d\" height=\"%d\" fill=\"url(#sky)\"/><rect y=\"%.0f\" width=\"%d\" height=\"%.0f\" fill=\"#e3e8d6\"/>", W, H, hor, W, H - hor)
    ring = p.round ? [P(p.size[1] / 2 * (1 + cos(t)), p.size[2] / 2 * (1 + sin(t))) for t in range(0, 2pi; length = 61)[1:60]] :
                     [P(0, 0), P(p.size[1], 0), P(p.size[1], p.size[2]), P(0, p.size[2])]
    print(io, "<path fill=\"url(#gr)\" stroke=\"#8c9a6c\" d=\"M", join(pt.(ring), "L"), "Z\"/><clipPath id=\"p\"><path d=\"M", join(pt.(ring), "L"), "Z\"/></clipPath><g clip-path=\"url(#p)\">")
    for o in p.objs                                                                      # logs and felled trees lie on the ground
        (o.status == 0 || o.status == 3) && o.sp != "RANGEPOLE" || continue
        a = deg2rad(o.dir); e = (sin(a), cos(a)); n = (e[2], -e[1]); w = max(o.dbh / 24, 0.35)
        q(l, s) = pt(P(o.x + e[1] * l + n[1] * s, o.y + e[2] * l + n[2] * s))
        if o.status == 0 && o.cr > 0 && !(o.class in (94, 96))
            L = look(fia(o)); col = haskey(DEAD, o.class) ? DEAD[o.class][2] : L[3]; b = o.ht * (1 - o.cr)
            print(io, "<path fill=\"$col\" opacity=\".85\" d=\"M", q(b, -o.r), "L", q(b + 0.5 * o.ht * o.cr, -0.62o.r), "L", q(o.ht, 0), "L", q(b + 0.5 * o.ht * o.cr, 0.62o.r), "L", q(b, o.r), "Z\"/>")
        end
        print(io, "<path fill=\"", o.class in (96, 97) ? "#4d4744" : "#7c6a59", "\" d=\"M", q(0, -w), "L", q(o.ht, -0.35w), "L", q(o.ht, 0.35w), "L", q(0, w), "Z\"/>")
    end
    print(io, "</g><g fill=\"#3f4a2c\" opacity=\".22\">")
    for o in trees
        o.sp == "@flame.eob" && continue
        x, y, d = P(o.x + 0.35o.r, o.y - 0.2o.r); r = f * max(o.r, 0.5) / d
        @printf(io, "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"%.1f\" ry=\"%.1f\"/>", x, y, r, 0.33r)
    end
    print(io, "</g>")
    for o in p.objs                                                                      # stumps
        o.status == 2 || continue
        x, y, d = P(o.x, o.y); @printf(io, "<ellipse cx=\"%.1f\" cy=\"%.1f\" rx=\"%.1f\" ry=\"%.1f\" fill=\"#a58a68\"/>", x, y, f * o.dbh / 24 / d, f * o.dbh / 60 / d)
    end
    haze = isempty(trees) ? Int[] : [round(Int, length(trees) * k / 5) for k in 1:4]     # air between the trees behind and those in front
    for (i, o) in enumerate(trees)
        x, y, d = P(o.x, o.y, o.z); k = f / d; h = k * o.ht * cos(el)
        if o.sp == "@flame.eob"
            @printf(io, "<use href=\"#fl\" transform=\"translate(%.1f %.1f)scale(%.2f %.2f)\" opacity=\".9\"/>", x, y, k * max(o.width, 1.5) / 2, h)
        else
            t = max(k * o.dbh / 24, 0.5); snag = o.class in (94, 96); burnt = o.class == 97
            @printf(io, "<use href=\"#%s\" transform=\"translate(%.1f %.1f)scale(%.2f %.2f)\"/>", snag ? "s" : burnt ? "tk" : "t", x, y, t, h)
            cl = h * o.cr; r = k * o.r
            if snag || burnt
                cl > 0 && @printf(io, "<use href=\"#%s\" transform=\"translate(%.1f %.1f)scale(%.2f %.2f)\"/>", burnt ? "bk" : "b", x, y - h + cl, r, cl)
            elseif cl > 0
                @printf(io, "<use href=\"#%s\" transform=\"translate(%.1f %.1f)scale(%.2f %.2f)\"/>", crownid(o, o.id % 3), x, y - h + cl, r, cl)
            end
        end
        i in haze && @printf(io, "<rect y=\"%.0f\" width=\"%d\" height=\"%.0f\" fill=\"#e6eeec\" opacity=\".13\"/>", 0, W, H)
    end
    x, y, d = P(-6, 6); k = f / d                                                        # a person for scale, 6 feet
    @printf(io, "<g fill=\"#c2410c\" transform=\"translate(%.1f %.1f)scale(%.2f)\"><circle cx=\"0\" cy=\"-5.3\" r=\".55\"/><path d=\"M-.75-4.6L.75-4.6L.55-2.4L.45 0L.08 0L0-2.2L-.08 0L-.45 0L-.55-2.4Z\"/></g>", x, y, k * cos(el))
    if !plain
        print(io, "<text x=\"16\" y=\"27\" font-size=\"18\" font-weight=\"600\" fill=\"#24352b\">", tt, "</text>")
        n = Dict{String,Int}(); for o in live; n[o.sp] = get(n, o.sp, 0) + 1; end
        X = 16.0; Y = H - 13; print(io, "<rect y=\"$(H - 34)\" width=\"$W\" height=\"34\" fill=\"#ffffff\" opacity=\".82\"/>")
        for (i, (sp, m)) in enumerate(sort!(collect(n); by = x -> (-x[2], x[1])))
            s = string(get(species, sp, (0, sp))[2], " ", m); w = 7.1 * length(s) + 34
            X + w > W - 190 && (print(io, "<text x=\"$(round(X; digits = 1))\" y=\"$Y\" font-size=\"13\" fill=\"#24352b\">and $(length(n) - i + 1) more</text>"); break)
            print(io, "<circle cx=\"$(round(X + 6; digits = 1))\" cy=\"$(Y - 4.5)\" r=\"6\" fill=\"$(look(get(species, sp, (0, sp))[1])[3])\"/><text x=\"$(round(X + 17; digits = 1))\" y=\"$Y\" font-size=\"13\" fill=\"#24352b\">", esc(s), "</text>")
            X += w
        end
        print(io, "<text x=\"$(W - 14)\" y=\"$Y\" font-size=\"13\" text-anchor=\"end\" fill=\"#5b6b60\">", p.metric ? "one hectare" : "one acre", ", person 6 ft</text>")
    end
    print(io, "</svg>\n"); String(take!(io))
end

function main(args)
    files = String[]; o = Dict{String,Any}(); i = 1
    while i <= length(args)
        a = args[i]
        if a == "--plain"; o[a] = true
        elseif a in ("--variant", "-o", "--angle", "--top", "--title"); i += 1; i <= length(args) || error("$a needs a value"); o[a] = args[i]
        elseif startswith(a, "-"); error("unknown option $a")
        else push!(files, a) end
        i += 1
    end
    isempty(files) && (print(join((l[3:end] * "\n" for l in Iterators.takewhile(startswith("#"), Iterators.drop(eachline(@__FILE__), 1)) if length(l) > 2))); return 1)
    v = haskey(o, "--variant") ? uppercase(o["--variant"]) : nothing
    v === nothing || haskey(FOLDER, v) || error("unknown variant $v")
    sp = species_table(v); num(k) = haskey(o, k) ? parse(Float64, o[k]) : nothing
    for f in files, p in picture_files(f)
        out = joinpath(get(o, "-o", dirname(f)), replace(basename(p), r"\.svs(\.oracle)?$" => "") * ".svg")
        write(out, draw(read_svs(p), sp; angle = something(num("--angle"), 30.0), top = num("--top"), title = get(o, "--title", nothing), plain = haskey(o, "--plain")))
        println(out)
    end
    return 0
end

abspath(PROGRAM_FILE) == @__FILE__() && exit(main(ARGS))
