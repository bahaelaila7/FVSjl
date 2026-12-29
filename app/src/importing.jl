# Files the user brings. A file is first kept in the folder `uploads` of the project and looked at; the page then asks what is missing.

const MAX_UPLOAD = 1_000_000_000
upload_dir(dir, token) = (occursin(r"^[a-z0-9]{12}$", string(token)) || throw(Problem(400, "Send the file again.")); d = inside(dir, "uploads", token); isdir(d) || throw(Problem(404, "Send the file again.")); d)
plain_file(name) = (n = replace(basename(replace(String(name), '\\' => '/')), r"[^A-Za-z0-9._ -]" => "_"); n = lstrip(n, ['.', ' ', '-']); isempty(n) ? "file" : String(last(n, 100)))

"Keep a file and say what it is."
function take_file(app::App, dir, name, bytes; token = nothing, format = "")
    isempty(bytes) && throw(Problem(400, "The file is empty."))
    up = joinpath(dir, "uploads"); mkpath(up)
    for f in readdir(up; join = true); time() - mtime(f) > 86400 && rm(f; recursive = true); end        # what nobody finished
    token === nothing && (token = randstring(vcat('a':'z', '0':'9'), 12); mkpath(joinpath(up, token))); d = upload_dir(dir, token)
    name = plain_file(name); write(joinpath(d, name), bytes)
    return merge(Dict{String,Any}("token" => token, "name" => name), look_at(app, dir, d, name; format))
end

function look_at(app, dir, d, name; format = "")
    p = joinpath(d, name); ext = lowercase(splitext(name)[2])
    if ext == ".tre"
        ask(app.jobs, Dict("op" => "convert", "dir" => d, "from" => name, "to" => "from_tre.csv", "format" => replace(first(strip(format), 1000), r"\s+" => "")))
        t = trees_found(read(joinpath(d, "from_tre.csv"), String), "from_tre.csv"); t["columns"] = true; t["odd"] = !any(s -> occursin(r"^[A-Za-z]", s) || length(s) == 3, t["species"]); return t      # FVS reads such a file by columns (keyword TREEFMT)
    elseif ext in (".csv", ".txt", ".tsv"); return trees_found(read(p, String), name)
    elseif ext in (".db", ".sqlite", ".sqlite3", ".db3"); return data_found(p)
    elseif ext in (".xlsx", ".xlsm"); new = joinpath(d, "from_sheets.db"); rm(new; force = true); sheets_to_db(read_xlsx(read(p)), new); return data_found(new)
    elseif ext in (".key", ".kcp", ".yaml", ".yml")
        text = read(p, String); isvalid(text) || (text = String(Char.(read(p)))); found = Dict{String,Any}("kind" => ext == ".kcp" ? "lines" : "keywords", "variant" => "")
        if ext in (".yaml", ".yml")
            yml = splitext(name)[1] * ".yaml"; yml == name || cp(p, joinpath(d, yml); force = true); r = ask(app.jobs, Dict("op" => "convert", "dir" => d, "from" => yml, "to" => "from_yaml.key")); text = read(joinpath(d, "from_yaml.key"), String); found["variant"] = get(r, "variant", "")
        end
        found["text"] = text; merge!(found, inspect(text)); found["stands"] = count(l -> occursin(r"^\s*PROCESS"i, l), split(text, '\n')); found["needs_trees"] = occursin(r"^\s*TREEDATA"im, text); return found
    elseif ext == ".zip"
        z = unzip(read(p)); any(f -> f[1] == "project.json" || endswith(f[1], "/project.json"), z) && return Dict("kind" => "project", "files" => length(z))
        ok = [f for f in z if lowercase(splitext(f[1])[2]) in (".db", ".sqlite", ".xlsx", ".csv", ".tre", ".key", ".yaml")]; isempty(ok) && throw(Problem(400, "The zip file has nothing this app can read."))
        best = argmax(f -> length(f[2]), ok); n = plain_file(best[1]); write(joinpath(d, n), best[2]); return merge(look_at(app, dir, d, n), Dict("name" => n))
    elseif ext in (".json", ".geojson"); return Dict("kind" => "map", "fields" => map_fields(read_json(p)))
    elseif ext in (".accdb", ".mdb"); throw(Problem(415, "Microsoft Access files cannot be read here. Open the file in Access and export the tables FVS_StandInit and FVS_TreeInit to Excel (.xlsx), then bring that file."))
    end
    throw(Problem(415, "The app does not know files of the kind “$(ext)”. It reads .csv, .tre, .key, .yaml, .db, .xlsx, .zip and .geojson."))
end

"The climates in a table for Climate-FVS: stand, scenario, year, then the attributes."
climate_scenarios(csv) = unique(String(strip(r[2])) for r in csv[2:end] if length(r) > 3 && occursin(r"^[A-Za-z][\w.+-]{0,39}$", strip(r[2])))
climate_file(dir) = joinpath(dir, "FVS_Climate.csv")
function trees_found(text, file)
    csv = parse_csv(text); head = [replace(lowercase(h), r"[^a-z0-9]" => "") for h in csv[1]]
    if "variant" in head && "standid" in head && !("dbh" in head || "diameter" in head)
        return Dict("kind" => "stand_table", "file" => file, "count" => length(csv) - 1)
    end
    if "scenario" in head && "year" in head && length(head) > 4
        s = climate_scenarios(csv); isempty(s) || return Dict("kind" => "climate", "file" => file, "count" => length(csv) - 1, "scenarios" => s, "stands" => length(unique(r[1] for r in csv[2:end])))
    end
    t = tree_rows(csv); sp = Dict{String,Int}(); for r in t; k = string(get(r, "Species", "?")); sp[k] = get(sp, k, 0) + 1; end
    names = unique(string(r["Stand_ID"]) for r in t if haskey(r, "Stand_ID"))
    return Dict("kind" => "trees", "file" => file, "count" => length(t), "plots" => length(unique(get(r, "Plot_ID", 1) for r in t)), "species" => sort!(collect(keys(sp)); by = k -> -sp[k]), "stands" => names,
        "sample" => [[get(r, c, nothing) for c in ("Plot_ID", "Tree_Count", "Species", "DBH", "Ht", "CrRatio")] for r in first(t, 8)])
end
function data_found(p)
    head = open(io -> read(io, 16), p); startswith(String(head), "SQLite format 3") || throw(Problem(400, "This is not an SQLite database."))
    open_db(p) do db
        t = [Dict("name" => t, "rows" => one(db, "SELECT count(*) FROM $(ident(t))")) for t in db_tables(db)]; low = lowercase.(getindex.(t, "name"))
        any(s -> lowercase(s[1]) in low, STAND_TABLES) || throw(Problem(400, "There is no table of stands (FVS_StandInit) in this file. Tables: " * join((x["name"] for x in t), ", ") * "."))
        Dict("kind" => "data", "file" => basename(p), "tables" => t)
    end
end
function sheets_to_db(sheets, p)
    db = SQLite.DB(p)
    try
        kinds = Dict(lowercase(f[1]) => f[2] for f in [STAND_FIELDS; [(x..., "") for x in TREE_FIELDS]])
        transaction(db) do
            for (name, rows) in sheets
                isempty(rows) && continue; cols = String[]; keep = Int[]
                for (i, h) in enumerate(rows[1]); h = h === nothing ? "" : strip(string(h)); (isempty(h) || lowercase(h) in lowercase.(cols)) && continue; push!(cols, h); push!(keep, i); end
                isempty(cols) && continue
                exec(db, "CREATE TABLE $(ident(name)) (" * join((ident(c) * " " * get(kinds, lowercase(c), "") for c in cols), ", ") * ")")
                q = "INSERT INTO $(ident(name)) VALUES (" * join(fill("?", length(cols)), ", ") * ")"
                for r in rows[2:end]
                    v = Any[typed(get(kinds, lowercase(cols[j]), ""), i <= length(r) ? r[i] : nothing) for (j, i) in enumerate(keep)]; all(ismissing, v) || exec(db, q, v)
                end
            end
        end
    finally
        close(db)
    end
end

"Copy the tables of stands and trees of a database into the project. `replace_`: the project's own tables go away first."
function bring_data(dir, file; replace_ = false)
    names = unique(Iterators.flatten((s[1], s[2]) for s in STAND_TABLES)); n = 0; skipped = 0
    src = open_db(file) do db; [(t, db_columns(db, t)) for t in db_tables(db)]; end
    open_db(data_db(dir); write = true) do db
        exec(db, "ATTACH DATABASE ? AS theirs", [file])
        transaction(db) do
            for want in [names; "FVS_GroupAddFilesAndKeywords"]
                i = findfirst(x -> lowercase(x[1]) == lowercase(want), src); i === nothing && continue; t, cols = src[i]
                replace_ && has_table(db, want) && exec(db, "DROP TABLE main.$(ident(db_table(db, want)))")
                has_table(db, want) || exec(db, "CREATE TABLE main.$(ident(want)) (" * join((ident(c[1]) * " " * c[2] for c in cols), ", ") * ")")
                m = db_table(db, want); have = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, m))
                for c in cols; haskey(have, lowercase(c[1])) || (exec(db, "ALTER TABLE main.$(ident(m)) ADD COLUMN $(ident(c[1])) $(c[2])"); have[lowercase(c[1])] = c[1]); end
                s = findfirst(x -> x[1] == want, STAND_TABLES); isstand = s !== nothing; key = isstand ? STAND_TABLES[s][3] : begin k = findfirst(x -> x[2] == want, STAND_TABLES); k === nothing ? nothing : STAND_TABLES[k][3] end
                into = join((ident(have[lowercase(c[1])]) for c in cols), ", "); from = join((ident(c[1]) for c in cols), ", "); where_ = ""
                if !replace_ && isstand && haskey(have, lowercase(key)) && any(c -> lowercase(c[1]) == lowercase(key), cols)      # a stand that is here already stays as it is
                    where_ = " WHERE $(ident(key)) NOT IN (SELECT $(ident(have[lowercase(key)])) FROM main.$(ident(m)) WHERE $(ident(have[lowercase(key)])) IS NOT NULL)"
                    skipped += one(db, "SELECT count(*) FROM theirs.$(ident(t))") - one(db, "SELECT count(*) FROM theirs.$(ident(t))$where_")
                    exec(db, "CREATE TEMP TABLE IF NOT EXISTS brought (t TEXT, k)"); exec(db, "INSERT INTO brought SELECT ?, $(ident(key)) FROM theirs.$(ident(t))$where_", [STAND_TABLES[s][2]])
                elseif !replace_ && key !== nothing && any(c -> lowercase(c[1]) == lowercase(key), cols)
                    where_ = " WHERE $(ident(key)) IN (SELECT k FROM brought WHERE t = '$want')"
                end
                isstand && (n += one(db, "SELECT count(*) FROM theirs.$(ident(t))$where_"))
                exec(db, "INSERT INTO main.$(ident(m)) ($into) SELECT $from FROM theirs.$(ident(t))$where_")
                key === nothing || exec(db, "CREATE INDEX IF NOT EXISTS main.$(ident("app_" * lowercase(m) * "_" * lowercase(key))) ON $(ident(m)) ($(ident(have[lowercase(key)])))")
            end
        end
        exec(db, "DETACH DATABASE theirs")
    end
    return Dict("stands" => n, "skipped" => skipped)
end

"Finish what `take_file` began."
function finish_import(app::App, dir, id, o)
    d = upload_dir(dir, get(o, "token", "")); file(n) = (p = inside(d, plain_file(n)); isfile(p) || throw(Problem(404, "Send the file again.")); p); kind = get(o, "kind", "")
    if kind == "trees"
        t = tree_rows(parse_csv(read(file(o["file"]), String))); many = unique(string(r["Stand_ID"]) for r in t if haskey(r, "Stand_ID"))
        stand = Dict{String,Any}(something(get(o, "stand", nothing), Dict())); into = get(o, "into", nothing)
        plots(r) = length(unique(get(x, "Plot_ID", 1) for x in r)); done = String[]
        if into !== nothing; add_trees(dir, into, t; replace_ = get(o, "replace", false) === true); push!(done, into)
        else
            for s in (length(many) > 1 ? many : [string(get(stand, "Stand_ID", ""))])
                own = length(many) > 1 ? filter(r -> string(get(r, "Stand_ID", "")) == s, t) : t; v = merge(stand, Dict("Stand_ID" => s))
                num(get(v, "Num_Plots", nothing)) === nothing && (v["Num_Plots"] = plots(own)); n = save_stand(dir, nothing, v)
                try add_trees(dir, n, own) catch; delete_stand(dir, n); rethrow() end; push!(done, n)
            end
        end
        r = Dict("stands" => done)
    elseif kind == "data"; r = bring_data(dir, file(o["file"]); replace_ = get(o, "replace", false) === true)
    elseif kind == "stand_table"
        rows = parse_csv(read(file(o["file"]), String)); tmp = joinpath(d, "from_csv.db"); rm(tmp; force = true); sheets_to_db(["FVS_StandInit" => [Vector{Any}(x) for x in rows]], tmp); r = bring_data(dir, tmp)
    elseif kind in ("keywords", "lines")
        text = String(get(o, "text", "")); pid = new_plan(dir, Dict("title" => get(o, "title", splitext(plain_file(o["name"]))[1]), "mode" => "keywords", "keywords" => text, "variant" => get(o, "variant", ""), "stands" => []))
        f = joinpath(dir, "plans", pid, "files"); keep = [n for n in readdir(d) if !(lowercase(splitext(n)[2]) in (".key", ".yaml", ".yml", ".kcp"))]
        isempty(keep) || mkpath(f); for n in keep; e = lowercase(splitext(n)[2]); cp(joinpath(d, n), joinpath(f, e in (".tre", ".csv") ? "run" * e : n); force = true); end
        r = Dict("plan" => pid)
    elseif kind == "climate"; cp(file(o["file"]), climate_file(dir); force = true); r = Dict("scenarios" => climate_scenarios(parse_csv(read(climate_file(dir), String))))
    elseif kind == "map"; j = read_json(file(o["name"])); n = new_name(joinpath(dir, "map"), splitext(o["name"])[1], "map"); j["app_id_field"] = get(o, "field", ""); put_json(joinpath(dir, "map", n * ".geojson"), j); r = Dict("map" => n)
    else throw(Problem(400, "Send the file again.")); end
    rm(d; recursive = true, force = true); return r
end

"A copy of a project from a zip file made by the app."
function restore_project(app::App, bytes)
    z = unzip(bytes); i = findfirst(f -> basename(f[1]) == "project.json", z); i === nothing && throw(Problem(400, "This is not a saved project."))
    pre = z[i][1][1:end-length("project.json")]; j = JSON.parse(String(copy(z[i][2])); dicttype = Dict{String,Any}); id = new_name(app.root, get(j, "title", "project"), "project"); d = joinpath(app.root, id); mkpath(d)
    try
        for (n, b) in z
            startswith(n, pre) || continue; n = replace(n[length(pre)+1:end], '\\' => '/'); (isempty(n) || startswith(n, "/") || occursin(':', n) || ".." in split(n, '/')) && throw(Problem(400, "The zip file has a file with a forbidden name."))
            p = inside(d, split(n, '/')...); mkpath(dirname(p)); write(p, b)
        end
        isfile(data_db(d)) || new_data(data_db(d)); foreach(x -> mkpath(joinpath(d, x)), ("plans", "library", "map"))
    catch; rm(d; recursive = true); rethrow() end
    return id
end
"A project as a zip file; `results = false` leaves out what can be computed again."
function save_project(dir; results = true)
    f = Pair{String,Vector{UInt8}}[]
    for (r, dirs, files) in walkdir(dir; follow_symlinks = false)
        rel = relpath(r, dir); rel == "." && filter!(x -> !(x in ("trash", "uploads")), dirs); top = splitpath(rel); rel != "." && top[1] in ("trash", "uploads") && continue
        for n in files
            p = joinpath(r, n); islink(p) && continue; q = rel == "." ? n : joinpath(rel, n)
            !results && length(top) >= 2 && top[1] == "plans" && !(length(top) == 2 && n == "plan.json") && !(length(top) >= 3 && top[3] == "files") && continue
            push!(f, replace(joinpath(basename(dir), q), '\\' => '/') => read(p))
        end
    end
    return zip_bytes(f)
end

function map_fields(j)
    get(j, "type", "") == "FeatureCollection" || throw(Problem(400, "The map must be a GeoJSON file with a FeatureCollection. Most map programs can save one."))
    s = Dict{String,Any}(); for f in first(get(j, "features", []), 50), (k, v) in something(get(f, "properties", nothing), Dict()); haskey(s, k) || (s[k] = v); end
    return [Dict("name" => k, "example" => string(s[k])) for k in sort!(collect(keys(s)))]
end
