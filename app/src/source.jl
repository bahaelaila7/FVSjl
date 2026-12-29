# Databases of stands that the user brings, also very large ones (the FIA's have 1 to 70 GB). They are opened where they are and only for reading. Trees are
# never counted; the list of stands is read once and kept in memory in a short form, so that a choice is answered at once. The chosen stands and their trees go
# into a small database `chosen.db`, which `bring_data` then takes into the project.
#
# All this runs in a process of its own (reader.jl): it can be stopped at any time, and the page stays quick.

const SQLITE_FILES = (".db", ".sqlite", ".sqlite3", ".db3")
"The address of a database that is not ours: SQLite may write neither into it nor beside it."
function read_only(p)
    head = open(io -> read(io, 20), p); length(head) == 20 && startswith(String(head[1:16]), "SQLite format 3") || throw(Problem(400, "This is not an SQLite database."))
    u = "file:" * replace(p, "%" => "%25", "?" => "%3f", "#" => "%23") * "?mode=ro"
    head[19] == 0x02 || head[20] == 0x02 || return u                 # write-ahead log: to read it SQLite would make files beside it, unless it is told that nobody writes
    w = p * "-wal"; isfile(w) && filesize(w) > 0 && throw(Problem(409, "Another program uses this database, or did not close it: there is a file $(basename(w)) beside it. Close that program and try again."))
    return u * "&immutable=1"
end
function read_source(f, p)
    db = SQLite.DB(read_only(p)); try exec(db, "PRAGMA temp_store = MEMORY"); return f(db) catch e; e isa SQLite.SQLiteException ? throw(Problem(400, "The database says: " * e.msg)) : rethrow() finally close(db) end
end

"The last row number of a table; `nothing` for a view."
last_row(db, t, schema = "main") = try x = one(db, "SELECT max(rowid) FROM $schema.$(ident(t))"); x isa Integer ? Int(x) : x === nothing && is_table(db, t, schema) ? 0 : nothing catch; nothing end
is_table(db, t, schema) = one(db, "SELECT count(*) FROM $schema.sqlite_master WHERE type = 'table' AND name = ?", [t]) > 0
function indexed(db, t, column)
    any(i -> (c = query(db, "PRAGMA index_info($(ident(i[2])))")[2]; !isempty(c) && c[1][3] isa AbstractString && lowercase(c[1][3]) == lowercase(column)), query(db, "PRAGMA index_list($(ident(t)))")[2])
end
"The tables of stands in a database, with a number of stands that costs no time: exact up to 20,000, else after the row numbers."
function look_source(db)
    kinds = Dict{String,Any}[]
    for (st, tt, key, title) in STAND_TABLES
        has_table(db, st) || continue; t = db_table(db, st); any(c -> lowercase(c[1]) == lowercase(key), db_columns(db, t)) || continue
        n = one(db, "SELECT count(*) FROM (SELECT 1 FROM $(ident(t)) LIMIT 20001)"); n == 0 && continue; exact = n <= 20000; exact || (n = something(last_row(db, t), n))
        trees = has_table(db, tt) && any(c -> lowercase(c[1]) == lowercase(key), db_columns(db, db_table(db, tt)))
        push!(kinds, Dict("table" => st, "title" => title, "count" => n, "exact" => exact, "trees" => trees, "indexed" => trees && indexed(db, db_table(db, tt), key)))
    end
    isempty(kinds) && throw(Problem(400, "There are no stands (table FVS_StandInit) in this file. Tables: " * first(join(db_tables(db), ", "), 300) * "."))
    return kinds
end

"The stands of a table in short form."
struct Listing
    of::Tuple{String,String,Float64}; rows::Vector{Int64}; keys::Vector{UInt64}; names::Vector{UInt64}; variant::Vector{Int16}; state::Vector{Int32}; county::Vector{Int32}; groups::Vector{Int32}
    variants::Vector{String}; sets::Vector{Vector{String}}; has::Vector{String}
end
plain(x) = x === nothing || x === missing ? "" : x isa AbstractFloat && isinteger(x) && abs(x) < 1e15 ? string(Int(x)) : String(strip(string(x)))
whole_or(x, d) = (v = num(x === missing ? nothing : x); v !== nothing && isfinite(v) && abs(v) < 1e6 ? round(Int32, v) : Int32(d))
"Parts of a table by row number, so that the way done is known: `f(from, to)`. A view is taken in one part."
function in_parts(f, last_, size, tell, text)
    last_ === nothing && (tell(0.0, text); f(nothing, nothing); return)
    for a in 1:size:max(last_, 1); tell(min(1.0, (a - 1) / max(last_, 1)), text); f(a, a + size - 1) === :enough && return; end
end
function list_stands(db, path, table, tell)
    src = stand_source(table); t = db_table(db, src[1]); cols = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, t)); pick(c) = haskey(cols, lowercase(c)) ? ident(cols[lowercase(c)]) : "NULL"
    l = Listing((path, src[1], mtime(path)), Int64[], UInt64[], UInt64[], Int16[], Int32[], Int32[], Int32[], String[], Vector{String}[], [c for c in ("variant", "state", "county", "groups") if haskey(cols, c)])
    vs = Dict{String,Int16}(); gs = Dict{String,Int32}(); same = Dict{String,String}(); last_ = last_row(db, t); n = 0
    in_parts(last_, 20000, tell, "Reading the list of stands") do a, b
        rows = DBInterface.execute(db, "SELECT $(last_ === nothing ? "0" : "rowid"), $(ident(cols[lowercase(src[3])])), $(pick("Stand_ID")), $(pick("Variant")), $(pick("State")), $(pick("County")), $(pick("Groups")) FROM $(ident(t))" *
            (a === nothing ? "" : " WHERE rowid BETWEEN $a AND $b"))
        for r in rows
            n += 1; push!(l.rows, last_ === nothing ? n : r[1]); push!(l.keys, hash(plain(r[2]))); push!(l.names, hash(plain(r[3])))
            push!(l.variant, get!(() -> (push!(l.variants, uppercase(plain(r[4]))); Int16(length(l.variants))), vs, uppercase(plain(r[4])))); push!(l.state, whole_or(r[5], -1)); push!(l.county, whole_or(r[6], -1))
            g = plain(r[7]); push!(l.groups, get!(() -> (push!(l.sets, [get!(same, x, x) for x in groups_of(g)]); Int32(length(l.sets))), gs, g))
        end
    end
    return l
end
"What can be chosen: numbers of stands by region, state and county, and the groups."
function choices(l::Listing)
    p = Dict{Tuple{Int16,Int32,Int32},Int}(); s = zeros(Int, length(l.sets)); for i in eachindex(l.rows); k = (l.variant[i], l.state[i], l.county[i]); p[k] = get(p, k, 0) + 1; s[l.groups[i]] += 1; end
    g = Dict{String,Int}(); for (i, x) in enumerate(l.sets), n in x; g[n] = get(g, n, 0) + s[i]; end
    return Dict("total" => length(l.rows), "has" => l.has, "places" => [[l.variants[k[1]], k[2], k[3], n] for (k, n) in sort!(collect(p); by = first)], "groups" => [[k, n] for (k, n) in first(sort!(collect(g); by = x -> (-x[2], x[1])), 1000)])
end
"The stands that fit, in the order of the table; and how many of the names were found."
function fitting(l::Listing, f)
    w(k) = (x = get(f, k, nothing); x === nothing || x == "" ? nothing : x); v, s, c, g = w("variant"), w("state"), w("county"), w("group"); names = unique(plain.(something(w("names"), []))); filter!(!isempty, names)
    length(names) > MAX_STANDS && throw(Problem(400, "At most $MAX_STANDS names at once."))
    iv = v === nothing ? 0 : something(findfirst(==(uppercase(string(v))), l.variants), -1); is = s === nothing ? nothing : whole_or(s, -2); ic = c === nothing ? nothing : whole_or(c, -2); ing = g === nothing ? nothing : [string(g) in x for x in l.sets]
    want = Set(hash(n) for n in names); found = Set{UInt64}(); out = Int[]
    for i in eachindex(l.rows)
        (iv == 0 || l.variant[i] == iv) && (is === nothing || l.state[i] == is) && (ic === nothing || l.county[i] == ic) && (ing === nothing || ing[l.groups[i]]) || continue
        if !isempty(want); k = l.keys[i] in want; n = l.names[i] in want; k || n || continue; k && push!(found, l.keys[i]); n && push!(found, l.names[i]); end
        push!(out, i)
    end
    return out, length(names), length(found)
end

const MAX_STANDS = 5000
same_table(db, t, schema) = exec(db, "CREATE TABLE main.$(ident(t)) (" * join((ident(c[1]) * " " * c[2] for c in ((String(r[2]), String(something(r[3], ""))) for r in query(db, "PRAGMA $schema.table_info($(ident(t)))")[2])), ", ") * ")")
"Write chosen stands and their trees into the new database `out`. `f` = `nothing`: all stands of all tables."
function copy_stands(path, out, table, f, tell; listing = nothing)
    rm(out; force = true); tables, kinds = read_source(db -> (db_tables(db), look_source(db)), path); real(n) = (i = findfirst(x -> lowercase(x) == lowercase(n), tables); i === nothing ? nothing : tables[i]); db = SQLite.DB(out)
    try
        for q in ("PRAGMA main.journal_mode = OFF", "PRAGMA main.synchronous = OFF", "PRAGMA temp_store = MEMORY"); exec(db, q); end; exec(db, "ATTACH DATABASE ? AS src", [read_only(path)])
        notes = "FVS_GroupAddFilesAndKeywords"; (g = real(notes)) === nothing || (same_table(db, g, "src"); exec(db, "INSERT INTO main.$(ident(g)) SELECT * FROM src.$(ident(g)) LIMIT 10000"))
        count_(t) = one(db, "SELECT count(*) FROM main.$(ident(t))")
        if f === nothing
            n = trees = 0
            for t in unique(real(x) for s in STAND_TABLES for x in s[1:2] if real(x) !== nothing)
                same_table(db, t, "src"); in_parts((a, b) -> exec(db, "INSERT INTO main.$(ident(t)) SELECT * FROM src.$(ident(t))" * (a === nothing ? "" : " WHERE rowid BETWEEN $a AND $b")), last_row(db, t, "src"), 50000, tell, "Copying $t")
                any(s -> lowercase(s[1]) == lowercase(t), STAND_TABLES) ? (n += count_(t)) : (trees += count_(t))
            end
            return Dict("stands" => n, "trees" => trees, "bare" => 0)
        end
        src = stand_source(table); t = real(src[1]); kind = kinds[findfirst(k -> k["table"] == src[1], kinds)]; tt = kind["trees"] ? real(src[2]) : nothing
        col(x) = ident(first(String(r[2]) for r in query(db, "PRAGMA src.table_info($(ident(x)))")[2] if lowercase(r[2]) == lowercase(src[3]))); key = col(t); from = last_row(db, t, "src") === nothing ? "(SELECT row_number() OVER () AS row_, * FROM src.$(ident(t)))" : "(SELECT rowid AS row_, * FROM src.$(ident(t)))"
        l = listing; fit, named, _ = fitting(l, f); limit = clamp(something(whole_or(get(f, "limit", 100), 100), 100), 1, MAX_STANDS); with_trees = get(f, "with_trees", true) === true && named == 0 && tt !== nothing
        exec(db, "CREATE TEMP TABLE chosen (r INTEGER PRIMARY KEY, k)"); exec(db, "CREATE TEMP TABLE part (r INTEGER PRIMARY KEY)")
        take(rows, cond = "") = (exec(db, "DELETE FROM temp.part"); foreach(p -> exec(db, "INSERT OR IGNORE INTO temp.part VALUES " * join(("($(l.rows[i]))" for i in p), ",")), Iterators.partition(rows, 500)); exec(db, "INSERT OR IGNORE INTO temp.chosen SELECT s.row_, s.$key FROM $(from) s WHERE s.row_ IN (SELECT r FROM temp.part)$cond ORDER BY s.row_"))
        chosen() = one(db, "SELECT count(*) FROM temp.chosen"); trim() = exec(db, "DELETE FROM temp.chosen WHERE r NOT IN (SELECT r FROM temp.chosen ORDER BY r LIMIT $limit)")
        if with_trees && kind["indexed"]                              # ask the index until there are enough
            for p in Iterators.partition(first(fit, 200limit), 500); tell(min(0.99, chosen() / limit), "Choosing stands with trees"); take(p, " AND EXISTS (SELECT 1 FROM src.$(ident(tt)) x WHERE x.$(col(tt)) = s.$key)"); chosen() >= limit && break; end; trim()
        else take(first(fit, with_trees ? 10limit : limit)); end       # without an index: some more, because the trees are read only once
        chosen() == 0 && throw(Problem(400, isempty(fit) ? "No stand fits." : "None of the stands that fit has trees.")); exec(db, "CREATE INDEX temp.by_key ON chosen (k)")
        trees = 0
        if tt !== nothing
            same_table(db, tt, "src"); k = col(tt); into = "INSERT INTO main.$(ident(tt)) SELECT x.* FROM src.$(ident(tt)) x WHERE "
            if kind["indexed"]
                ks = [r[1] for r in query(db, "SELECT DISTINCT k FROM temp.chosen WHERE k IS NOT NULL ORDER BY r")[2]]; for (i, p) in enumerate(Iterators.partition(ks, 50)); tell(min(0.99, 50(i - 1) / length(ks)), "Copying the trees"); exec(db, into * "x.$k IN (" * join(fill("?", length(p)), ",") * ")", p); end
            else in_parts((a, b) -> exec(db, into * "x.$k IN (SELECT k FROM temp.chosen)" * (a === nothing ? "" : " AND x.rowid BETWEEN $a AND $b")), last_row(db, tt, "src"), 100_000, tell, "Looking through all trees"); end
            if with_trees && !kind["indexed"]
                exec(db, "DELETE FROM temp.chosen WHERE k IS NULL OR k NOT IN (SELECT $k FROM main.$(ident(tt)) WHERE $k IS NOT NULL)"); trim(); exec(db, "DELETE FROM main.$(ident(tt)) WHERE $k NOT IN (SELECT k FROM temp.chosen)")
                chosen() == 0 && throw(Problem(400, "None of the first $(10limit) stands that fit has trees. Choose more narrowly, or let stands without trees come too."))
            end
            trees = count_(tt)
        end
        same_table(db, t, "src"); names = join((ident(String(r[2])) for r in query(db, "PRAGMA src.table_info($(ident(t)))")[2]), ", "); exec(db, "INSERT INTO main.$(ident(t)) SELECT $names FROM $(from) WHERE row_ IN (SELECT r FROM temp.chosen) ORDER BY row_")
        bare = tt === nothing ? chosen() : one(db, "SELECT count(*) FROM temp.chosen WHERE k IS NULL OR k NOT IN (SELECT $(col(tt)) FROM main.$(ident(tt)) WHERE $(col(tt)) IS NOT NULL)")
        return Dict("stands" => count_(t), "trees" => trees, "bare" => bare)
    catch e
        e isa SQLite.SQLiteException ? throw(Problem(400, "The database says: " * e.msg)) : rethrow()
    finally close(db) end
end

const LISTED = Ref{Any}(nothing)
"One job of the reading process: look, list, fit or copy. Gives the answer as JSON."
function read_job(job, tell)
    path = job["path"]; op = job["op"]; op == "look" && return JSON.json(read_source(look_source, path)); op == "copy" && get(job, "all", "") == "yes" && return JSON.json(copy_stands(path, job["out"], "", nothing, tell))
    table = stand_source(job["table"])[1]; of = (path, table, mtime(path)); l = LISTED[]
    if l === nothing || l.of != of; LISTED[] = nothing; l = LISTED[] = read_source(db -> list_stands(db, path, table, tell), path); end
    op == "list" && return JSON.json(choices(l)); f = JSON.parse(job["filter"]; dicttype = Dict{String,Any})
    op == "copy" && return JSON.json(copy_stands(path, job["out"], table, f, tell; listing = l)); x, named, found = fitting(l, f); return JSON.json(Dict("fit" => length(x), "named" => named, "found" => found))
end
"The reading process: jobs come in line by line, as in worker.jl."
function read_jobs()
    out = stdout; say(; kw...) = (println(out, "\x1e", join((string(k, "=", escape_string(string(v))) for (k, v) in kw), "\t")); flush(out)); say(event = "ready"); last_ = Ref(0.0)
    tell(part, text) = time() - last_[] > 0.25 && (last_[] = time(); say(event = "progress", part = part, text = text))
    for l in eachline(stdin)
        job = Dict{String,String}(let x = split(p, '='; limit = 2); String(x[1]) => unescape_string(x[2]); end for p in split(l, '\t'))
        try say(event = "done", result = read_job(job, tell)) catch e; say(event = "failed", message = e isa Problem ? e.message : "The database cannot be read: " * first(sprint(showerror, e), 500)) end
    end
end

# ---- the server's side ----------------------------------------------------------------------------------------------------------------------------------------------
# The folder of `--files`: the app reads what is in it and never writes there. The page knows files only by their way below the folder.

const READABLE = (".csv", ".txt", ".tsv", ".tre", ".xlsx", ".xlsm", ".zip", ".key", ".kcp", ".yaml", ".yml", ".geojson", ".json", SQLITE_FILES...)
files_root(app::App) = app.files === nothing ? nothing : try p = realpath(app.files); isdir(p) ? p : nothing catch; nothing end
"The files of the folder that the app can read: five levels deep, at most 1000. Links that lead out of the folder are left out."
function folder_files(app::App)
    base = files_root(app); out = Dict{String,Any}[]; base === nothing && return out; todo = [("", 0)]; seen = 0
    while !isempty(todo) && seen < 20_000 && length(out) < 1000
        rel, depth = popfirst!(todo); names = try readdir(joinpath(base, rel)) catch; continue end
        for n in names
            (startswith(n, '.') || !isvalid(n)) && continue; (seen += 1) > 20_000 && break; way = isempty(rel) ? n : rel * "/" * n; p = joinpath(base, way)
            try
                if isdir(p); depth < 4 && !islink(p) && push!(todo, (way, depth + 1))
                elseif lowercase(splitext(n)[2]) in READABLE && length(out) < 1000
                    r = realpath(p); isfile(r) && startswith(r, joinpath(base, "")) || continue; s = stat(r); push!(out, Dict("path" => way, "size" => s.size, "changed" => Dates.format(unix2datetime(s.mtime), "yyyy-mm-dd"), "database" => lowercase(splitext(n)[2]) in SQLITE_FILES))
                end
            catch e; e isa Union{Base.IOError,SystemError} || rethrow() end
        end
    end
    return sort!(out; by = x -> lowercase(x["path"]))
end
function folder_file(app::App, way)
    base = files_root(app); base === nothing && throw(Problem(404, "The app was started without a folder of files.")); parts = split(String(way), '/')
    any(p -> isempty(p) || startswith(p, '.') || occursin('\\', p) || occursin('\0', p), parts) && throw(Problem(400, "This file is outside the folder.")); p = joinpath(base, parts...)
    r = try realpath(p) catch; throw(Problem(404, "The file “$(way)” is no longer there.")) end; startswith(r, joinpath(base, "")) || throw(Problem(400, "This file is outside the folder."))
    isfile(r) && lowercase(splitext(p)[2]) in READABLE || throw(Problem(404, "The app cannot read “$(way)”.")); return r
end
"Take a file of the folder: a database stays where it is, anything else is copied like an upload."
function take_from_folder(app::App, dir, way; token = nothing, format = "")
    p = folder_file(app, way); name = plain_file(basename(way))
    if lowercase(splitext(name)[2]) in SQLITE_FILES
        cancel_reading(app); token, d = new_upload(dir); kinds = JSON.parse(ask(app.reader, Dict("op" => "look", "path" => p))["result"]); put_json(joinpath(d, "source.json"), Dict("folder" => way))
        return Dict("kind" => "data", "token" => token, "name" => name, "place" => true, "kinds" => kinds, "all" => filesize(p) < 2_000_000_000 && sum(k["count"] for k in kinds) <= MAX_STANDS)
    end
    filesize(p) > MAX_UPLOAD && throw(Problem(413, "This file is too large.")); f = take_file(app, dir, name, read(p); token, format)
    if get(f, "kind", "") == "keywords"                                  # its trees lie beside it
        for e in (".tre", ".csv"); q = try folder_file(app, splitext(way)[1] * e) catch x; x isa Problem ? continue : rethrow() end; filesize(q) <= MAX_UPLOAD && (write(joinpath(upload_dir(dir, f["token"]), splitext(name)[1] * e), read(q)); f["trees_file"] = splitext(name)[1] * e); end
    end
    return merge(f, Dict("folder" => way))
end

function source_path(app::App, dir, token)
    d = upload_dir(dir, token); s = joinpath(d, "source.json"); isfile(s) || throw(Problem(404, "Send the file again.")); j = read_json(s)
    return d, haskey(j, "folder") ? folder_file(app, j["folder"]) : inside(d, plain_file(j["file"]))
end
"Start to read; a short job is answered at once. `o`: op (list, fit, copy), table, filter, all."
function read_stands(app::App, dir, token, o)
    d, p = source_path(app, dir, token); op = get(o, "op", ""); op in ("list", "fit", "copy") || throw(Problem(400, "The app does not know this request."))
    all_ = op == "copy" && get(o, "all", false) === true; what = Dict{String,Any}("op" => op, "path" => p, "out" => joinpath(d, "chosen.db"), "filter" => JSON.json(something(get(o, "filter", nothing), Dict())), "all" => all_ ? "yes" : "no", "table" => all_ ? "" : stand_source(get(o, "table", ""))[1])
    j = submit!(app.reader, "read:" * token, what); timedwait(() -> j.state in ("done", "failed", "cancelled"), 0.3; pollint = 0.01); return reading(app, token)
end
function reading(app::App, token)
    J = app.reader; j = lock(() -> get(J.all, "read:" * token, nothing), J.lock); j === nothing && throw(Problem(404, "Nothing is being read."))
    r = Dict{String,Any}("state" => j.state, "done" => get(j.info, "part", 0.0), "text" => get(j.info, "text", "Opening the database"), "message" => get(j.info, "message", ""), "seconds" => round(time() - j.started; digits = 1)); j.state == "done" && (r["result"] = JSON.parse(j.info["result"])); return r
end
"Stop what is being read and end the process: it holds the list of stands."
function cancel_reading(app::App)
    J = app.reader; for k in lock(() -> collect(keys(J.all)), J.lock); cancel!(J, k; quiet = true); end
    lock(J.lock) do; empty!(J.all); for w in J.workers; w.job === nothing && kill(w.process, Base.SIGKILL); end; filter!(w -> w.job !== nothing, J.workers); end
end
