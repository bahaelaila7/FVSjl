# What came out of a run: read from FVSOut.db, the pictures and the text report in the folder of the plan.

"The folder of a result: the plan itself, or the same stands left alone."
result_dir(dir, id, which) = (p = plan_dir(dir, id); which == "untreated" ? inside(p, "untreated") : p)
_first(cols, names...) = (for n in names; i = findfirst(c -> lowercase(c) == lowercase(n), cols); i === nothing || return i; end; nothing)
"The table of the output with this name, or its form for the East or in metric units."
function out_table(db, name)
    t = db_tables(db); for s in ("", "_East", "_Metric", "_East_Metric"); i = findfirst(x -> lowercase(x) == lowercase(name * s), t); i === nothing || return t[i]; end; return nothing
end

# ON: MCuM is the total volume (GTV), SCuM the merchantable (GMV), NCuM the net one (metric/vdbsqlite/dbssumry.f)
const _SUMMARY = [("tpa", "Tpa", "Tph"), ("ba", "BA"), ("sdi", "SDI"), ("sdimax", "SDIMax"), ("ccf", "CCF"), ("topht", "TopHt"), ("qmd", "QMD"), ("volume", "TCuFt", "TCuM", "MCuM"), ("merch", "MCuFt", "SCuM", "MCuM"), ("board", "BdFt", "NABdM", "NCuM"),
    ("cut_tpa", "RTpa", "RTph"), ("cut_volume", "RTCuFt", "RTCuM", "RMCuM"), ("cut_merch", "RMCuFt", "RSCuM", "RMCuM"), ("cut_board", "RBdFt", "RNABdM", "RNCuM"), ("growth", "Acc"), ("mortality", "Mort"), ("mai", "MAI")]

"""
The course of each stand and of their mean: one row for each period, two in a year with a cut (`stage` 1 before, 2 after it).
"""
function course(rd)
    f = joinpath(rd, "FVSOut.db"); cases = Dict{String,Any}[]; notes = String[]
    isfile(f) && open_db(f) do db
        t = out_table(db, "FVS_Summary2"); t === nothing && return
        cols, rows = query(db, "SELECT * FROM $(ident(t)) ORDER BY rowid"); ix = [(k[1], _first(cols, k[2:end]...)) for k in _SUMMARY]; y = _first(cols, "Year"); a = _first(cols, "Age"); r = _first(cols, "RmvCode"); id = _first(cols, "CaseID")
        _, cs = query(db, "SELECT CaseID, StandID, MgmtID, SamplingWt, Variant, RunTitle, Groups FROM FVS_Cases ORDER BY rowid")
        extra = Dict{Tuple{Any,Any},Dict{String,Any}}(); add(name, pairs...) = begin
            q = out_table(db, name); q === nothing && return; c, rs = query(db, "SELECT * FROM $(ident(q))"); ci = _first(c, "CaseID"); yi = _first(c, "Year"); (ci === nothing || yi === nothing) && return
            for row in rs, (k, n) in pairs; i = _first(c, n); i === nothing || (get!(() -> Dict{String,Any}(), extra, (row[ci], row[yi]))[k] = row[i]); end
        end
        add("FVS_Carbon", "carbon" => "Total_Stand_Carbon"); add("FVS_Hrv_Carbon", "stored" => "Merch_Carbon_Stored"); add("FVS_PotFire", "flame" => "Tot_Flame_Sev", "torch" => "Torch_Index", "fire_deaths" => "Mortality_BA_Sev"); add("FVS_PotFire", "flame" => "Flame_Len_Sev")
        add("FVS_EconSummary", "pnv" => "PNV", "cost" => "Undiscounted_Cost", "income" => "Undiscounted_Revenue")
        by_case = Dict{Any,Vector{Any}}(); for x in rows; push!(get!(() -> Any[], by_case, x[id]), x); end
        for c in cs
            mine = [merge(Dict{String,Any}("year" => x[y], "age" => a === nothing ? nothing : x[a], "stage" => x[r]), Dict{String,Any}(k => i === nothing ? nothing : x[i] for (k, i) in ix), get(extra, (c[1], x[y]), Dict{String,Any}())) for x in get(by_case, c[1], Any[])]
            push!(cases, Dict("case" => c[1], "stand" => strip(string(c[2])), "mgmt" => c[3], "weight" => something(num(c[4]), 1.0), "variant" => c[5], "rows" => mine))
        end
        if has_table(db, "FVS_Error"); append!(notes, unique(strip(string(x[1])) for x in query(db, "SELECT Message FROM FVS_Error")[2])); end
    end
    isempty(cases) && append!(cases, sum_file(joinpath(rd, "run.sum")))
    return Dict("cases" => cases, "mean" => mean_course(cases), "notes" => notes)
end
"The summary file as it is written without a database."
function sum_file(p)
    out = Dict{String,Any}[]; isfile(p) || return out
    for l in eachline(p)
        if startswith(l, "-999")
            m = match(r"^-999\s+\d+\s(.{26})\s(.{4})\s+(\S+)", l); push!(out, Dict{String,Any}("case" => string(length(out) + 1), "stand" => m === nothing ? "" : strip(m[1]), "mgmt" => m === nothing ? "" : strip(m[2]), "weight" => m === nothing ? 1.0 : something(tryparse(Float64, m[3]), 1.0), "rows" => Dict{String,Any}[]))
        elseif !isempty(out)
            v = tryparse.(Float64, split(l)); length(v) == 26 && (v = [v[1:10]; 0.0; v[11:14]; 0.0; v[15:end]])      # BC and ON have no sawlog columns
            (length(v) < 28 || any(isnothing, v[1:28])) && continue
            row = Dict{String,Any}(zip(("year", "age", "tpa", "ba", "sdi", "ccf", "topht", "qmd", "volume", "merch", "saw", "board", "cut_tpa", "cut_volume", "cut_merch", "cut_saw", "cut_board"), v[1:17])); merge!(row, Dict("growth" => v[24], "mortality" => v[25], "mai" => v[26]))
            cut = v[13] > 0; row["stage"] = cut ? 1 : 0; push!(out[end]["rows"], row)
            cut && push!(out[end]["rows"], merge(row, Dict("stage" => 2, "tpa" => v[3] - v[13], "ba" => v[18], "sdi" => v[19], "ccf" => v[20], "topht" => v[21], "qmd" => v[22], "volume" => v[9] - v[14], "merch" => v[10] - v[15], "board" => v[12] - v[17], "cut_tpa" => 0.0, "cut_volume" => 0.0, "cut_merch" => 0.0, "cut_board" => 0.0)))
        end
    end
    return out
end
"A weight of 0 leaves a stand out of the mean, unless no stand has a weight."
weights(w) = (w = max.(Float64.(w), 0.0); any(>(0), w) ? w : fill(1.0, length(w)))
"The mean of the stands, weighted, for the years all of them have. The mean diameter follows from the mean trees and basal area."
function mean_course(cases)
    isempty(cases) && return []; length(cases) == 1 && return cases[1]["rows"]
    years = sort!(collect(intersect((Set(r["year"] for r in c["rows"]) for c in cases)...))); out = Dict{String,Any}[]; w = weights([c["weight"] for c in cases])
    for y in years
        cut = any(c -> any(r -> r["year"] == y && r["stage"] == 2, c["rows"]), cases)
        for stage in (cut ? (1, 2) : (0,))
            pick = [(v = [r for r in c["rows"] if r["year"] == y]; stage == 2 ? v[end] : v[1]) for c in cases]; row = Dict{String,Any}("year" => y, "stage" => stage)
            for k in keys(pick[1])
                k in ("year", "stage") && continue; v = [num(get(p, k, nothing)) for p in pick]; any(isnothing, v) && continue; row[k] = sum(v .* w) / sum(w)
            end
            t, b = get(row, "tpa", 0.0), get(row, "ba", 0.0); metric = get(cases[1], "variant", "") in METRIC; k = metric ? 0.00007854 : 0.005454154
            haskey(row, "qmd") && t !== nothing && t > 0 && (row["qmd"] = sqrt(b / t / k)); push!(out, row)
        end
    end
    return out
end

"The pictures of a run: stand, year, what they show, file."
function pictures(rd)
    f = joinpath(rd, "run_index.svs"); isfile(f) || return []; out = Dict{String,Any}[]; bits = split(read(f, String), '"')
    for i in 2:4:length(bits)-2
        t = strip(replace(bits[i], r"\s+" => " ")); m = match(r"Stand=(.*?) Year=0*(\d+) ?(.*)$", t); file = basename(strip(bits[i+2])); isfile(joinpath(rd, file)) || continue
        s = m === nothing ? t : m[3]; low = lowercase(s)
        push!(out, Dict("n" => length(out) + 1, "file" => file, "stand" => m === nothing ? "" : strip(m[1]), "year" => m === nothing ? nothing : parse(Int, m[2]), "text" => s,
            "stage" => occursin("post cut", low) ? "after" : occursin("inventory", low) ? "start" : occursin("fire", low) ? "fire" : "period"))
    end
    return out
end
picture_path(rd, file) = (occursin(r"^[A-Za-z0-9_.-]+\.svs$", file) || throw(Problem(400, "This is no picture.")); p = inside(rd, file); isfile(p) || throw(Problem(404, "There is no such picture.")); p)
function species_names(app::App, variant)
    lock(app.lock) do; get!(() -> Svs.species_table(isempty(variant) ? nothing : variant), app.cache, "svs:" * variant); end
end
draw(app::App, p, variant; kw...) = Svs.draw(p, species_names(app, variant); kw...)
"The objects of a picture, for the view that can be turned: trees, logs, stumps, flames."
function scene(app::App, p::Svs.Picture, variant)
    names = species_names(app, variant); look = Dict{String,Any}()
    for o in p.objs; haskey(look, o.sp) || (n = get(names, o.sp, (0, o.sp)); l = Svs.look(n[1]); look[o.sp] = Dict("name" => n[2], "form" => l[1], "colors" => l[2:4])); end
    r(x) = round(x; digits = 1)
    return Dict("title" => p.title, "size" => p.size, "round" => p.round, "metric" => p.metric, "species" => look, "objects" => [[o.sp, o.class, o.status, r(o.x), r(o.y), r(o.z), r(o.dbh), r(o.ht), r(o.r), round(o.cr; digits = 2), r(o.dir), r(o.width)] for o in p.objs])
end
"A sketch of the stand as measured, before the first run: each tree record as many times as it stands on an acre, at places drawn by lot."
function sketch(look; title = "")
    rng = Xoshiro(7); S = 208.71; objs = Svs.Obj[]
    for t in look["trees"]
        k = floor(Int, t["n"] + rand(rng)); d = t["d"]; h = something(t["h"], 4.5 + 130 * (1 - exp(-0.045d))); h <= 0 && (h = 4.5 + 130 * (1 - exp(-0.045d)))
        for _ in 1:min(k, 400); length(objs) > 4000 && break; push!(objs, Svs.Obj(t["sp"], length(objs) + 1, 0, 1, d, h, 0.0, 1.5 + 0.45d, 0.5, S * rand(rng), S * rand(rng), 0.0, 0.0)); end
    end
    return Svs.Picture(title, (S, S), false, false, objs)
end

"Names and sizes of the output tables."
function result_tables(rd)
    f = joinpath(rd, "FVSOut.db"); isfile(f) || return []
    open_db(f) do db; [Dict("name" => t, "rows" => one(db, "SELECT count(*) FROM $(ident(t))"), "columns" => [c[1] for c in db_columns(db, t)]) for t in db_tables(db)]; end
end
"Rows of a table of several results, with the name of the plan in front."
function result_rows(sources, table; columns = String[], filters = Dict{String,Any}(), limit = 20000)
    cols = nothing; rows = Vector{Any}[]; more = false
    for (label, rd) in sources
        f = joinpath(rd, "FVSOut.db"); isfile(f) || continue
        open_db(f) do db
            has_table(db, table) || return; t = db_table(db, table); have = [c[1] for c in db_columns(db, t)]; mine = isempty(columns) ? have : [db_column(db, t, c) for c in columns]
            cols === nothing && (cols = mine); mine = [c in have ? ident(c) : "NULL" for c in cols]; cond = String[]; args = Any[]
            for (k, v) in filters; (v isa AbstractVector && !isempty(v) && any(c -> lowercase(c) == lowercase(k), have)) || continue; push!(cond, "trim(CAST($(ident(db_column(db, t, k))) AS TEXT)) IN (" * join(fill("?", length(v)), ',') * ")"); append!(args, string.(v)); end
            _, r = query(db, "SELECT $(join(mine, ", ")) FROM $(ident(t))" * (isempty(cond) ? "" : " WHERE " * join(cond, " AND ")) * " ORDER BY rowid LIMIT ?", [args; limit - length(rows) + 1])
            for x in r; length(rows) >= limit ? (more = true) : push!(rows, Any[label; x]); end
        end
    end
    cols === nothing && throw(Problem(404, "None of these results has the table $table."))
    return Dict("columns" => ["Plan"; cols], "rows" => rows, "cut_off" => more)
end
"Trees, basal area and volume per acre by species and diameter class, from the list of all trees: standing, cut, dead. For a stand that runs several times it is the mean of its runs; `weight` is its weight in the mean of the stands."
function by_size(rd; width = 2.0, largest = 0.0, metric = false)
    f = joinpath(rd, "FVSOut.db"); isfile(f) || return []; out = Dict{String,Any}[]; 0.1 <= width <= 50 || throw(Problem(400, "The width of a class must lie between 0.1 and 50."))
    open_db(f) do db
        runs = Dict{String,Tuple{Int,Float64}}(); cs = query(db, "SELECT StandID, SamplingWt FROM FVS_Cases")[2]; for (c, w) in zip(cs, weights([something(num(c[2]), 1.0) for c in cs])); s = strip(string(c[1])); k = get(runs, s, (0, 0.0)); runs[s] = (k[1] + 1, k[2] + w); end
        for (what, name) in (("standing", "FVS_TreeList"), ("cut", "FVS_CutList"))
            t = out_table(db, name); t === nothing && continue; have = [c[1] for c in db_columns(db, t)]; col(ns...) = (i = _first(have, ns...); i === nothing ? "0" : ident(have[i]))
            sp, n, d, dead = col("SpeciesFVS", "Species"), col("TPA", "TPH"), col("DBH"), col("MortPA", "MortPH"); cls = "CAST(($d + 0.0001) / ? AS INTEGER) * ?"; largest > 0 && (cls = "min($cls, $largest)"); k = metric ? 0.00007854 : 0.005454154
            _, rows = query(db, "SELECT StandID, Year, trim($sp), $cls, sum($n), sum($n * $d * $d * $k), sum($n * $(col("TCuFt", "TCuM"))), sum($n * $(col("MCuFt", "MCuM"))), sum($n * $(col("BdFt", "NABdM", "CCum"))), sum($dead) FROM $(ident(t)) GROUP BY 1, 2, 3, 4", [width, width])
            for r in rows; k = get(runs, strip(string(r[1])), (1, 1.0)); push!(out, Dict(zip(("what", "stand", "year", "species", "class", "tpa", "ba", "volume", "merch", "board", "deaths", "weight"), Any[what; r[1:4]; [x === nothing ? 0.0 : x / k[1] for x in r[5:10]]; k[2]]))); end
        end
    end
    return out
end
"The files of a result."
function result_files(rd)
    out = Dict{String,Any}[]
    for (r, dirs, files) in walkdir(rd), n in sort(files)
        rel = replace(relpath(joinpath(r, n), rd), '\\' => '/'); (startswith(rel, "files/") || n in ("status.json", "done")) && continue; push!(out, Dict("name" => rel, "size" => filesize(joinpath(r, n))))
    end
    return out
end
"The text report, with the lines that hold warnings and errors."
function report(rd)
    f = joinpath(rd, "run.out"); isfile(f) || throw(Problem(404, "There is no text report yet.")); b = read(f); cut = length(b) > 6_000_000; t = String(cut ? b[1:6_000_000] : b); isvalid(t) || (t = String(Char.(codeunits(t))))
    return Dict("text" => t, "cut_off" => cut, "marks" => [Dict("line" => i, "text" => strip(l)) for (i, l) in enumerate(split(t, '\n')) if occursin(r"\b(WARNING|ERROR)\b", l)])
end
csv_text(cols, rows) = (q(x) = x === nothing ? "" : (s = string(x); occursin(r"[\",\r\n]", s) ? "\"" * replace(s, "\"" => "\"\"") * "\"" : s); join((join(q.(r), ",") for r in Iterators.flatten(((cols,), rows))), "\r\n") * "\r\n")
