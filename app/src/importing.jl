# Files the user brings. A file is first kept in the folder `uploads` of the project and looked at; the page then asks what is missing.

const MAX_UPLOAD = 1_000_000_000
upload_dir(dir, token) = (occursin(r"^[a-z0-9]{12}$", string(token)) || throw(Problem(400, "Send the file again.")); d = inside(dir, "uploads", token); isdir(d) || throw(Problem(404, "Send the file again.")); d)
plain_file(name) = (n = replace(basename(replace(String(name), '\\' => '/')), r"[^A-Za-z0-9._ -]" => "_"); n = lstrip(n, ['.', ' ', '-']); isempty(n) ? "file" : String(last(n, 100)))

new_upload(dir) = (token = randstring(vcat('a':'z', '0':'9'), 12); d = joinpath(dir, "uploads", token); mkpath(d); (token, d))
"Text of a file: UTF-8, UTF-16 with its mark (as Excel writes it) or Latin-1."
function as_text(b)
    length(b) > 1 && (b[1], b[2]) in ((0xff, 0xfe), (0xfe, 0xff)) && (le = b[1] == 0xff; u = [le ? UInt16(b[i]) | UInt16(b[i+1]) << 8 : UInt16(b[i+1]) | UInt16(b[i]) << 8 for i in 3:2:length(b)-1]; return transcode(String, u))
    0x00 in b && throw(Problem(415, "This file is not a text.")); s = String(copy(b)); return isvalid(s) ? s : String(Char.(b))
end
"Keep a file and say what it is."
function take_file(app::App, dir, name, bytes; token = nothing, format = "")
    isempty(bytes) && throw(Problem(400, "The file is empty."))
    up = joinpath(dir, "uploads"); mkpath(up)
    for f in readdir(up; join = true); time() - mtime(f) > 86400 && rm(f; recursive = true); end        # what nobody finished
    token === nothing && ((token, _) = new_upload(dir)); d = upload_dir(dir, token)
    name = plain_file(name); write(joinpath(d, name), bytes)
    return merge(Dict{String,Any}("token" => token, "name" => name), look_at(app, dir, d, name; format))
end

function look_at(app, dir, d, name; format = "")
    p = joinpath(d, name); ext = lowercase(splitext(name)[2])
    if ext == ".tre"
        try convert_file(app, Dict("op" => "convert", "dir" => d, "from" => name, "to" => "from_tre.csv", "format" => replace(first(strip(format), 1000), r"\s+" => "")))
        catch e                                                             # text where a number belongs: the page asks for the columns
            e isa Problem && occursin("TREEFMT", e.message) || rethrow()
            return Dict{String,Any}("kind" => "trees", "count" => 0, "columns" => true, "odd" => true, "why" => e.message)
        end
        t = trees_found(read(joinpath(d, "from_tre.csv"), String), "from_tre.csv"); t["columns"] = true; t["odd"] = !any(s -> occursin(r"^[A-Za-z]", s) || length(s) == 3, t["species"]); return t      # FVS reads such a file by columns (keyword TREEFMT)
    elseif ext in (".csv", ".txt", ".tsv"); return trees_found(as_text(read(p)), name)
    elseif ext in (".db", ".sqlite", ".sqlite3", ".db3"); return data_found(p)
    elseif ext in (".xlsx", ".xlsm"); new = joinpath(d, "from_sheets.db"); rm(new; force = true); sheets_to_db(read_xlsx(read(p)), new); return data_found(new)
    elseif ext in (".key", ".kcp", ".yaml", ".yml")
        text = as_text(read(p)); found = Dict{String,Any}("kind" => ext == ".kcp" ? "lines" : "keywords", "variant" => "")
        if ext in (".yaml", ".yml")
            yml = splitext(name)[1] * ".yaml"; yml == name || cp(p, joinpath(d, yml); force = true); r = convert_file(app, Dict("op" => "convert", "dir" => d, "from" => yml, "to" => "from_yaml.key")); text = read(joinpath(d, "from_yaml.key"), String); found["variant"] = get(r, "variant", "")
        end
        found["text"] = text; merge!(found, inspect(text)); found["stands"] = count(l -> occursin(r"^\s*PROCESS"i, l), split(text, '\n')); found["needs_trees"] = occursin(r"^\s*TREEDATA"im, text); return found
    elseif ext == ".zip"
        z = unzip(read(p)); any(f -> f[1] == "project.json" || endswith(f[1], "/project.json"), z) && return Dict("kind" => "project", "files" => length(z))
        ok = [f for f in z if lowercase(splitext(f[1])[2]) in (".db", ".sqlite", ".xlsx", ".csv", ".tre", ".key", ".yaml")]; isempty(ok) && throw(Problem(400, "The zip file has nothing this app can read."))
        keys_ = [f for f in ok if lowercase(splitext(f[1])[2]) in (".key", ".yaml")]; best = argmax(f -> length(f[2]), isempty(keys_) ? ok : keys_); n = plain_file(best[1]); write(joinpath(d, n), best[2]); more = Dict{String,Any}("name" => n)
        if !isempty(keys_)                                                  # its trees: the file of the same name, or the only one
            t = [f for f in ok if lowercase(splitext(f[1])[2]) in (".tre", ".csv")]; i = something(findfirst(f -> lowercase(splitext(basename(f[1]))[1]) == lowercase(splitext(basename(best[1]))[1]), t), length(t) == 1 ? 1 : 0); i > 0 && (q = plain_file(t[i][1]); write(joinpath(d, q), t[i][2]); more["trees_file"] = q)
        end
        return merge(look_at(app, dir, d, n), more)
    elseif ext in (".json", ".geojson"); return Dict("kind" => "map", "fields" => map_fields(try read_json(p) catch; throw(Problem(400, "This is not a map in the format GeoJSON.")) end))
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
    kinds = read_source(look_source, p); put_json(joinpath(dirname(p), "source.json"), Dict("file" => basename(p)))
    return Dict("kind" => "data", "file" => basename(p), "kinds" => kinds, "all" => true)
end
function sheets_to_db(sheets, p)
    db = SQLite.DB(p)
    try
        kinds = merge(Dict(lowercase(f[1]) => f[2] for f in [STAND_FIELDS; [(x..., "") for x in TREE_FIELDS]]), Dict(k => "TEXT" for k in ("stand_id", "stand_cn", "standplot_id", "standplot_cn", "plot_cn", "tree_cn", "cond_cn")))        # long numbers that are names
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

"""
Copy the tables of stands and trees of a database into the project. A stand that is here already stays as it is, with its trees. `replace_`: the
project's own stands and trees go away first. All stand tables come before the trees, because two kinds of stands can share a table of trees
(a plot and its subplots); each tree is copied once.
"""
function bring_data(dir, file; replace_ = false)
    trees = unique(s[2] for s in STAND_TABLES); names = [s[1] for s in STAND_TABLES]; n = skipped = nameless = doubled = 0
    src = open_db(file) do db; [(t, db_columns(db, t)) for t in db_tables(db)]; end; theirs(want) = findfirst(x -> lowercase(x[1]) == lowercase(want), src)
    txt(c) = "CAST($(ident(c)) AS TEXT)"
    open_db(data_db(dir); write = true) do db
        exec(db, "ATTACH DATABASE ? AS theirs", [file]); exec(db, "CREATE TEMP TABLE brought (s TEXT, k TEXT)"); exec(db, "CREATE TEMP TABLE here (s TEXT, k TEXT)")
        transaction(db) do
            if replace_; for want in [names; trees]; has_table(db, want) || continue; theirs(want) === nothing ? exec(db, "DELETE FROM main.$(ident(db_table(db, want)))") : exec(db, "DROP TABLE main.$(ident(db_table(db, want)))"); end
            else for s in STAND_TABLES; has_table(db, s[1]) || continue; m = db_table(db, s[1]); k = column_or(db, m, s[3]); k === nothing || exec(db, "INSERT INTO here SELECT '$(s[1])', $(txt(k)) FROM main.$(ident(m)) WHERE $(ident(k)) IS NOT NULL"); end; end
            for want in [names; trees; "FVS_GroupAddFilesAndKeywords"]
                i = theirs(want); i === nothing && continue; t, cols = src[i]
                replace_ && want == "FVS_GroupAddFilesAndKeywords" && has_table(db, want) && exec(db, "DROP TABLE main.$(ident(db_table(db, want)))")
                has_table(db, want) || exec(db, "CREATE TABLE main.$(ident(want)) (" * join((ident(c[1]) * " " * c[2] for c in cols), ", ") * ")")
                m = db_table(db, want); have = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, m)); their = Dict(lowercase(c[1]) => c[1] for c in cols)
                for c in cols; haskey(have, lowercase(c[1])) || (exec(db, "ALTER TABLE main.$(ident(m)) ADD COLUMN $(ident(c[1])) $(c[2])"); have[lowercase(c[1])] = c[1]); end
                into = join((ident(have[lowercase(c[1])]) for c in cols), ", "); from = join((ident(c[1]) for c in cols), ", "); where_ = ""
                s = findfirst(==(want), names)
                if s !== nothing
                    key = STAND_TABLES[s][3]; k = get(their, lowercase(key), nothing); k === nothing && throw(Problem(400, "The table $t has no column $key."))
                    one_(w) = one(db, "SELECT count(*) FROM theirs.$(ident(t)) WHERE $w"); named = "$(ident(k)) IS NOT NULL AND trim($(ident(k))) <> ''"; new = named * " AND $(txt(k)) NOT IN (SELECT k FROM here WHERE s = '$want')"
                    where_ = " WHERE $new"; nameless += one_("NOT ($named)"); skipped += one_(named) - one_(new); n += one_(new)
                    doubled += one(db, "SELECT count(*) FROM (SELECT 1 FROM theirs.$(ident(t))$where_ GROUP BY $(txt(k)) HAVING count(*) > 1)")
                    exec(db, "INSERT INTO brought SELECT '$want', $(txt(k)) FROM theirs.$(ident(t))$where_"); keys_ = [key]
                elseif want in trees
                    kinds = [x for x in STAND_TABLES if x[2] == want]; keys_ = [x[3] for x in kinds if haskey(have, lowercase(x[3]))]
                    of(cs, list) = join(("$(txt(cs[lowercase(x[3])])) IN (SELECT k FROM $list WHERE s = '$(x[1])' AND k IS NOT NULL)" for x in kinds if haskey(cs, lowercase(x[3]))), " OR ")
                    in_ = of(their, "brought"); isempty(in_) && continue
                    no(cs) = " AND NOT coalesce(($(of(cs, "here"))), 0)"; where_ = " WHERE ($in_)" * no(their)
                    exec(db, "DELETE FROM main.$(ident(m)) WHERE ($(of(have, "brought")))" * no(have))                  # trees left over from a stand that is gone
                else keys_ = String[]; end
                exec(db, "INSERT INTO main.$(ident(m)) ($into) SELECT $from FROM theirs.$(ident(t))$where_")
                for key in keys_; exec(db, "CREATE INDEX IF NOT EXISTS main.$(ident("app_" * lowercase(m) * "_" * lowercase(key))) ON $(ident(m)) ($(ident(have[lowercase(key)])))"); end
            end
        end
        exec(db, "DROP TABLE brought"); exec(db, "DROP TABLE here"); exec(db, "DETACH DATABASE theirs")
    end
    return Dict("stands" => n, "skipped" => skipped, "nameless" => nameless, "doubled" => doubled)
end

"Finish what `take_file` began."
function finish_import(app::App, dir, id, o)
    d = upload_dir(dir, get(o, "token", "")); file(n) = (p = inside(d, plain_file(n)); isfile(p) || throw(Problem(404, "Send the file again.")); p); kind = get(o, "kind", "")
    if kind == "trees"
        t = tree_rows(parse_csv(as_text(read(file(o["file"]))))); many = unique(string(r["Stand_ID"]) for r in t if haskey(r, "Stand_ID"))
        stand = Dict{String,Any}(something(get(o, "stand", nothing), Dict())); into = get(o, "into", nothing)
        plots(r) = length(unique(get(x, "Plot_ID", 1) for x in r)); done = String[]
        if into !== nothing; add_trees(dir, into, t; replace_ = get(o, "replace", false) === true); push!(done, into)
        else
            try; for s in (length(many) > 1 ? many : [string(get(stand, "Stand_ID", ""))])
                own = length(many) > 1 ? filter(r -> string(get(r, "Stand_ID", "")) == s, t) : t; v = merge(stand, Dict("Stand_ID" => s))
                num(get(v, "Num_Plots", nothing)) === nothing && (v["Num_Plots"] = plots(own)); n = save_stand(dir, nothing, v); push!(done, n); add_trees(dir, n, own)
            end; catch; isempty(done) || delete_stands(dir, "FVS_StandInit", done); rethrow() end                                   # all stands of the file or none
        end
        r = Dict("stands" => done)
    elseif kind == "data"; cancel_reading(app, dir); r = bring_data(dir, file(o["file"]); replace_ = get(o, "replace", false) === true)
    elseif kind == "stand_table"
        rows = parse_csv(as_text(read(file(o["file"])))); tmp = joinpath(d, "from_csv.db"); rm(tmp; force = true); sheets_to_db(["FVS_StandInit" => [Vector{Any}(x) for x in rows]], tmp); r = bring_data(dir, tmp)
    elseif kind in ("keywords", "lines")
        text = String(get(o, "text", "")); pid = new_plan(dir, Dict("title" => get(o, "title", splitext(plain_file(o["name"]))[1]), "mode" => "keywords", "keywords" => text, "variant" => get(o, "variant", ""), "stands" => []))
        f = joinpath(dir, "plans", pid, "files"); keep = [n for n in readdir(d) if !(lowercase(splitext(n)[2]) in (".key", ".yaml", ".yml", ".kcp"))]
        isempty(keep) || mkpath(f); for n in keep; e = lowercase(splitext(n)[2]); cp(joinpath(d, n), joinpath(f, e in (".tre", ".csv") ? "run" * e : n); force = true); end
        r = Dict("plan" => pid)
    elseif kind == "climate"; cp(file(o["file"]), climate_file(dir); force = true); r = Dict("scenarios" => climate_scenarios(parse_csv(read(climate_file(dir), String))))
    elseif kind == "map"; j = read_json(file(o["name"])); n = new_name(joinpath(dir, "map"), splitext(o["name"])[1], "map"; ext = ".geojson"); j["app_id_field"] = get(o, "field", ""); put_json(joinpath(dir, "map", n * ".geojson"), j); r = Dict("map" => n)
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
        for n in (isdir(joinpath(d, "plans")) ? readdir(joinpath(d, "plans"); join = true) : String[])                     # the consent to run a program is of the person who gave it
            f = joinpath(n, "plan.json"); isfile(f) || continue; p = try read_json(f) catch; continue end; haskey(p, "agreed") && (delete!(p, "agreed"); put_json(f, p))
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
