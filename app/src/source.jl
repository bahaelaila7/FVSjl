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

"The stands of a table in short form. `x`, `y`: the place on a map of the world (Mercator), 0 to 1; NaN without a position. 0 or -1: not given."
struct Listing
    of::Any; rows::Vector{Int64}; keys::Vector{UInt64}; names::Vector{UInt64}; variant::Vector{Int16}; state::Vector{Int32}; county::Vector{Int32}; groups::Vector{Int32}
    year::Vector{Int16}; age::Vector{Int16}; type::Vector{Int16}; x::Vector{Float32}; y::Vector{Float32}; variants::Vector{String}; sets::Vector{Vector{String}}; has::Vector{String}
end
Listing(of) = Listing(of, Int64[], UInt64[], UInt64[], Int16[], Int32[], Int32[], Int32[], Int16[], Int16[], Int16[], Float32[], Float32[], String[], Vector{String}[], String[])
function on_map(lat, lon)
    a, o = num(lat === missing ? nothing : lat), num(lon === missing ? nothing : lon)
    (a === nothing || o === nothing || !(abs(a) <= 85) || !(abs(o) <= 180) || (a == 0 && o == 0)) && return NaN32, NaN32
    return Float32((o + 180) / 360), Float32((1 - asinh(tand(a)) / pi) / 2)
end
plain(x) = x === nothing || x === missing ? "" : x isa AbstractFloat && isinteger(x) && abs(x) < 1e15 ? string(Int(x)) : String(strip(string(x)))
short(x) = Int16(clamp(whole_or(x, -1), -1, 32000))
whole_or(x, d) = (v = num(x === missing ? nothing : x); v !== nothing && isfinite(v) && abs(v) < 1e6 ? round(Int32, v) : Int32(d))
"Parts of a table by row number, so that the way done is known: `f(from, to)`. A view is taken in one part."
function in_parts(f, last_, size, tell, text)
    last_ === nothing && (tell(0.0, text); f(nothing, nothing); return)
    for a in 1:size:max(last_, 1); tell(min(1.0, (a - 1) / max(last_, 1)), text); f(a, a + size - 1) === :enough && return; end
end
function list_stands(db, of, table, tell)
    src = stand_source(table); t = db_table(db, src[1]); cols = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, t)); pick(c) = haskey(cols, lowercase(c)) ? ident(cols[lowercase(c)]) : "NULL"; type = haskey(cols, "forest_type_fia") ? "Forest_Type_FIA" : "Forest_Type"
    l = Listing(of); append!(l.has, c for c in ("variant", "state", "county", "groups", "inv_year", "latitude", lowercase(type)) if haskey(cols, c)); haskey(cols, lowercase(type)) && push!(l.has, "type")
    vs = Dict{String,Int16}(); gs = Dict{String,Int32}(); same = Dict{String,String}(); last_ = last_row(db, t); n = 0
    in_parts(last_, 20000, tell, "Reading the list of stands") do a, b
        rows = DBInterface.execute(db, "SELECT $(last_ === nothing ? "0" : "rowid"), $(ident(cols[lowercase(src[3])])), " * join(pick.(("Stand_ID", "Variant", "State", "County", "Groups", "Inv_Year", "Age", type, "Latitude", "Longitude")), ", ") * " FROM $(ident(t))" *
            (a === nothing ? "" : " WHERE rowid BETWEEN $a AND $b"))
        for r in rows
            n += 1; push!(l.rows, last_ === nothing ? n : r[1]); push!(l.keys, hash(plain(r[2]))); push!(l.names, hash(plain(r[3]))); v = uppercase(plain(r[4]))
            push!(l.variant, get!(() -> (push!(l.variants, v); Int16(length(l.variants))), vs, v)); push!(l.state, whole_or(r[5], -1)); push!(l.county, whole_or(r[6], -1))
            g = plain(r[7]); push!(l.groups, get!(() -> (push!(l.sets, [get!(same, x, x) for x in groups_of(g)]); Int32(length(l.sets))), gs, g))
            push!(l.year, short(r[8])); push!(l.age, short(r[9])); push!(l.type, short(r[10])); x, y = on_map(r[11], r[12]); push!(l.x, x); push!(l.y, y)
        end
    end
    return l
end

# The list of a large table is kept in a file of ours, so that it is read only once. It lies in the folder of the projects, never beside the user's database.
const KEPT = "FVSjl stands 1 Julia $VERSION\n"
const LISTS = (:rows, :keys, :names, :variant, :state, :county, :groups, :year, :age, :type, :x, :y)
function keep_list(file, l::Listing)
    tmp = file * ".part"
    try
        open(tmp, "w") do f; z = ZlibCompressorStream(f; level = 1); write(z, KEPT); h = JSON.json(Dict("of" => string(l.of), "n" => length(l.rows), "variants" => l.variants, "sets" => l.sets, "has" => l.has)); write(z, Int64(ncodeunits(h)), h); for n in LISTS; write(z, getfield(l, n)); end; close(z); end
        mv(tmp, file; force = true)
        old = sort!([joinpath(dirname(file), f) for f in readdir(dirname(file)) if endswith(f, ".stands")]; by = mtime, rev = true); foreach(f -> rm(f; force = true), old[6:end])        # the last five databases
    catch e; e isa Union{Base.IOError,SystemError} || rethrow(); rm(tmp; force = true) end                                                                                                   # no room: the list is read again next time
end
function kept_list(file, of)
    isfile(file) || return nothing
    try
        open(file) do f
            z = ZlibDecompressorStream(f); String(read(z, ncodeunits(KEPT))) == KEPT || return nothing; h = JSON.parse(String(read(z, read(z, Int64)))); h["of"] == string(of) || return nothing
            l = Listing(of); append!(l.variants, h["variants"]); append!(l.sets, (String.(x) for x in h["sets"])); append!(l.has, h["has"]); n = Int(h["n"]); for k in LISTS; read!(z, resize!(getfield(l, k), n)); end; touch(file); return l
        end
    catch; nothing end
end

"What can be chosen: numbers of stands by region, state and county, the groups, forest types and years."
function choices(l::Listing)
    p = Dict{Tuple{Int16,Int32,Int32},Int}(); s = zeros(Int, length(l.sets)); for i in eachindex(l.rows); k = (l.variant[i], l.state[i], l.county[i]); p[k] = get(p, k, 0) + 1; s[l.groups[i]] += 1; end
    g = Dict{String,Int}(); for (i, x) in enumerate(l.sets), n in x; g[n] = get(g, n, 0) + s[i]; end
    numbers(v) = (d = Dict{Int,Int}(); for x in v; x > 0 && (d[x] = get(d, x, 0) + 1); end; [[k, n] for (k, n) in sort!(collect(d); by = first)])
    return Dict("total" => length(l.rows), "has" => l.has, "places" => [[l.variants[k[1]], k[2], k[3], n] for (k, n) in sort!(collect(p); by = first)], "groups" => [[k, n] for (k, n) in first(sort!(collect(g); by = x -> (-x[2], x[1])), 1000)],
        "types" => numbers(l.type), "years" => numbers(l.year), "placed" => count(!isnan, l.x))
end
"The stands that fit, in the order of the table; and how many of the names were found."
function fitting(l::Listing, f)
    w(k) = (x = get(f, k, nothing); x === nothing || x == "" ? nothing : x); v, s, c, g = w("variant"), w("state"), w("county"), w("group"); names = unique(plain.(something(w("names"), []))); filter!(!isempty, names)
    length(names) > MAX_STANDS && throw(Problem(400, "At most $MAX_STANDS names at once."))
    iv = v === nothing ? 0 : something(findfirst(==(uppercase(string(v))), l.variants), -1); is = s === nothing ? nothing : whole_or(s, -2); ic = c === nothing ? nothing : whole_or(c, -2); ing = g === nothing ? nothing : [string(g) in x for x in l.sets]
    it = w("type") === nothing ? nothing : whole_or(w("type"), -2); y0, y1 = whole_or(w("from"), 0), whole_or(w("to"), 0); q = w("q"); like_ = q === nothing ? nothing : Set{Int64}(rows_like(l, string(q)))
    want = Set(hash(n) for n in names); found = Set{UInt64}(); out = Int[]
    for i in eachindex(l.rows)
        (iv == 0 || l.variant[i] == iv) && (is === nothing || l.state[i] == is) && (ic === nothing || l.county[i] == ic) && (ing === nothing || ing[l.groups[i]]) && (it === nothing || l.type[i] == it) && (y0 <= 0 || l.year[i] >= y0) && (y1 <= 0 || 0 <= l.year[i] <= y1) &&
            (like_ === nothing || l.rows[i] in like_) || continue
        if !isempty(want); k = l.keys[i] in want; n = l.names[i] in want; k || n || continue; k && push!(found, l.keys[i]); n && push!(found, l.names[i]); end
        push!(out, i)
    end
    return out, length(names), length(found)
end
"Rows whose name holds a text (for the stands of a project, which are not many)."
rows_like(l::Listing, q) = read_source(l.of[1]) do db
    s = stand_source(l.of[2]); t = db_table(db, s[1]); n = column_or(db, t, "Stand_ID"); c = ident(db_column(db, t, s[3])); a = "%$(like(q))%"
    return Int64[r[1] for r in query(db, "SELECT rowid FROM $(ident(t)) WHERE $c LIKE ? ESCAPE '\\'" * (n === nothing ? "" : " OR $(ident(n)) LIKE ? ESCAPE '\\'"), n === nothing ? [a] : [a, a])[2]]
end

# the map
"The part of the map that is seen: west, north, east, south, from 0 to 1."
part(o) = (b = Float64[something(num(x), NaN) for x in o]; length(b) == 4 && all(isfinite, b) || throw(Problem(400, "This part of the map is not known.")); b)
"""
Stands in a part of the map as groups of neighbours: `[x, y, number, row, west, north, east, south]`; `row` is given for a single stand. `cell`: the size of a group. The cells
belong to the world, not to the part in view, so that groups stay when the map is moved. When few are in view, only stands at the same place are one group.
"""
function map_groups(l::Listing, fit, box, cell)
    w, n, e, s = part(box); cell = clamp(something(num(cell), 0.01), 1e-9, 1.0); inside_ = Int[]; none = 0
    for i in fit; x = l.x[i]; isnan(x) ? (none += 1) : w <= x <= e && n <= l.y[i] <= s && push!(inside_, i); end
    few = length(inside_) <= 300; at = Dict{Tuple{Int64,Int64},Int}(); g = Vector{Float64}[]
    for i in inside_
        x, y = Float64(l.x[i]), Float64(l.y[i]); k = few ? (Int64(reinterpret(UInt32, l.x[i])), Int64(reinterpret(UInt32, l.y[i]))) : (floor(Int64, x / cell), floor(Int64, y / cell)); j = get(at, k, 0)
        if j == 0; push!(g, [x, y, 1, l.rows[i], x, y, x, y]); at[k] = length(g)
        else q = g[j]; q[1] += x; q[2] += y; q[3] += 1; q[4] = 0; q[5] = min(q[5], x); q[6] = min(q[6], y); q[7] = max(q[7], x); q[8] = max(q[8], y); end
    end
    c = Dict{Tuple{Int32,Int32},Int}(); for i in inside_; k = (l.state[i], l.county[i]); c[k] = get(c, k, 0) + 1; end; where_ = first(sort!(collect(c); by = last, rev = true), 60)
    all_ = isempty(fit) ? nothing : (v = filter(!isnan, l.x[fit]); u = filter(!isnan, l.y[fit]); isempty(v) ? nothing : [minimum(v), minimum(u), maximum(v), maximum(u)])
    return Dict("view" => length(inside_), "fit" => length(fit), "none" => none, "whole" => all_, "places" => [[k[1], k[2], n] for (k, n) in where_], "groups" => [Any[q[1] / q[3], q[2] / q[3], Int(q[3]), Int(q[4]), q[5], q[6], q[7], q[8]] for q in g])
end
"Is a point inside a line drawn on the map?"
function encloses(line, x, y)
    in_ = false; j = length(line)
    for i in eachindex(line); a, b = line[i], line[j]; (a[2] > y) != (b[2] > y) && x < (b[1] - a[1]) * (y - a[2]) / (b[2] - a[2]) + a[1] && (in_ = !in_); j = i; end
    return in_
end
in_box(l::Listing, fit, box) = ((w, n, e, s) = part(box); [i for i in fit if w <= l.x[i] <= e && n <= l.y[i] <= s])
with_place(l::Listing, fit) = count(i -> !isnan(l.x[i]), fit)
function in_area(l::Listing, fit, area)
    line = [(p = Float64[something(num(v), NaN) for v in q]; length(p) == 2 && all(isfinite, p) || throw(Problem(400, "This line is not known.")); (p[1], p[2])) for q in first(area, 2000)]; length(line) < 3 && return Int[]
    w, e = extrema(first, line); n, s = extrema(last, line); return [i for i in fit if w <= l.x[i] <= e && n <= l.y[i] <= s && encloses(line, l.x[i], l.y[i])]
end
"Stands with their names and trees, for the list and for a point of the map. `trees` is `nothing` where counting them would need a look through all."
function described(l::Listing, at)
    isempty(at) && return []
    read_source(l.of[1]) do db
        src = stand_source(l.of[2]); t = db_table(db, src[1]); key = ident(db_column(db, t, src[3])); n = column_or(db, t, "Stand_ID"); n = n === nothing ? key : ident(n); tt = has_table(db, src[2]) ? db_table(db, src[2]) : nothing; quick = false
        tt === nothing || (k = column_or(db, tt, src[3]); quick = k !== nothing && (indexed(db, tt, src[3]) || something(last_row(db, tt), 10^9) < 200_000)); from = last_row(db, t) === nothing ? "(SELECT row_number() OVER () AS row_, * FROM $(ident(t)))" : "(SELECT rowid AS row_, * FROM $(ident(t)))"
        q = Dict{Int64,Any}(); for p in Iterators.partition(at, 500), r in query(db, "SELECT row_, $key, $n FROM $from WHERE row_ IN (" * join((l.rows[i] for i in p), ",") * ")")[2]; q[r[1]] = (r[2], r[3]); end
        number(k) = !quick || k === nothing ? nothing : one(db, "SELECT count(*) FROM $(ident(tt)) WHERE $(ident(db_column(db, tt, src[3]))) = ?", [k]); given(x) = x < 0 ? nothing : Int(x)
        return [(k = get(q, l.rows[i], (nothing, nothing)); Dict("row" => l.rows[i], "id" => plain(k[1]), "name" => plain(something(k[2], k[1], "")), "trees" => number(k[1]), "variant" => l.variants[l.variant[i]], "year" => given(l.year[i]), "age" => given(l.age[i]), "type" => given(l.type[i]),
            "state" => given(l.state[i]), "county" => given(l.county[i]), "x" => isnan(l.x[i]) ? nothing : Float64(l.x[i]), "y" => isnan(l.y[i]) ? nothing : Float64(l.y[i]))) for i in at]
    end
end
"Of these stands the first `n` that have trees, where an index tells it quickly; else the first `n`."
function with_trees_first(l::Listing, at, n)
    read_source(l.of[1]) do db
        src = stand_source(l.of[2]); tt = has_table(db, src[2]) ? db_table(db, src[2]) : nothing; tt === nothing || !indexed(db, tt, src[3]) && return first(at, n), false
        last_row(db, db_table(db, src[1])) === nothing && return first(at, n), false; t = ident(db_table(db, src[1])); k = ident(db_column(db, tt, src[3])); key = ident(db_column(db, db_table(db, src[1]), src[3])); out = Int[]; row = Dict(l.rows[i] => i for i in at)
        for p in Iterators.partition(first(at, 100_000), 500); append!(out, sort!([row[r[1]] for r in query(db, "SELECT rowid FROM $t s WHERE rowid IN (" * join((l.rows[i] for i in p), ",") * ") AND EXISTS (SELECT 1 FROM $(ident(tt)) x WHERE x.$k = s.$key)")[2]])); length(out) >= n && break; end
        return first(out, n), true
    end
end

const MAX_STANDS = 5000
whole_row(r) = r isa Integer ? Int64(r) : throw(Problem(400, "This stand is not known."))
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
        l = listing; fit, named, _ = fitting(l, f); rows = get(f, "rows", nothing)
        if rows isa AbstractVector && !isempty(rows); length(rows) > MAX_STANDS && throw(Problem(400, "At most $MAX_STANDS stands at once.")); want = Set{Int64}(whole_row(r) for r in rows); fit = findall(in(want), l.rows); named = 0; f = merge(f, Dict("limit" => length(rows))); end
        limit = clamp(something(whole_or(get(f, "limit", 100), 100), 100), 1, MAX_STANDS); with_trees = get(f, "with_trees", true) === true && named == 0 && tt !== nothing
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

const LISTED = Ref{Any}(nothing); const FITS = Ref{Any}(nothing)
"One job of the reading process, as JSON: look (what is in the file), list (what can be chosen), fit (how many fit), page (some of them), map (groups for the map), area (those inside a line), copy."
function read_job(job, tell)
    path = job["path"]; op = job["op"]; op == "look" && return JSON.json(read_source(look_source, path)); op == "copy" && get(job, "all", "") == "yes" && return JSON.json(copy_stands(path, job["out"], "", nothing, tell))
    table = stand_source(job["table"])[1]; of = (path, table, mtime(path), filesize(path)); l = LISTED[]
    if l === nothing || l.of != of
        LISTED[] = FITS[] = nothing; keep = get(job, "keep", ""); file = isempty(keep) ? "" : joinpath(keep, string(hash((path, table)); base = 36) * ".stands"); l = isempty(file) ? nothing : kept_list(file, of)
        if l === nothing; l = read_source(db -> list_stands(db, of, table, tell), path); isempty(file) || length(l.rows) < 100_000 || (mkpath(keep); keep_list(file, l)); end; LISTED[] = l
    end
    op == "list" && return JSON.json(choices(l)); f = JSON.parse(job["filter"]; dicttype = Dict{String,Any}); op == "copy" && return JSON.json(copy_stands(path, job["out"], table, f, tell; listing = l))
    key = JSON.json(sort!([k => v for (k, v) in f if !(k in ("limit", "with_trees", "rows"))]; by = first)); FITS[] === nothing || FITS[][1] == key || (FITS[] = nothing); FITS[] === nothing && (FITS[] = (key, fitting(l, f))); fit, named, found = FITS[][2]
    o = JSON.parse(get(job, "ask", "{}"); dicttype = Dict{String,Any}); few(k, d, most) = clamp(whole_or(get(o, k, d), d), 0, most)
    op == "map" && return JSON.json(map_groups(l, fit, get(o, "box", []), get(o, "cell", nothing)))
    if op == "page"; b = get(o, "box", nothing); b === nothing || (fit = in_box(l, fit, b)); a = few("offset", 0, typemax(Int32)); return JSON.json(Dict("total" => length(fit), "stands" => described(l, fit[min(a + 1, end + 1):min(a + few("limit", 50, 200), end)]))); end
    if op == "area"; at = in_area(l, fit, get(o, "area", [])); n = few("limit", 100, MAX_STANDS); got, sure = get(o, "with_trees", false) === true ? with_trees_first(l, at, n) : (first(at, n), false); return JSON.json(Dict("inside" => length(at), "sure" => sure, "stands" => described(l, got))); end
    return JSON.json(Dict("fit" => length(fit), "named" => named, "found" => found, "placed" => with_place(l, fit)))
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
        cancel_reading(app, dir); token, d = new_upload(dir); kinds = JSON.parse(ask(app.reader, Dict("op" => "look", "path" => p))["result"]); put_json(joinpath(d, "source.json"), Dict("folder" => way))
        return Dict("kind" => "data", "token" => token, "name" => name, "place" => true, "kinds" => kinds, "all" => filesize(p) < 2_000_000_000 && sum(k["count"] for k in kinds) <= MAX_STANDS)
    end
    filesize(p) > MAX_UPLOAD && throw(Problem(413, "This file is too large.")); f = take_file(app, dir, name, read(p); token, format)
    if get(f, "kind", "") == "keywords"                                  # its trees lie beside it
        for e in (".tre", ".csv"); q = try folder_file(app, splitext(way)[1] * e) catch x; x isa Problem ? continue : rethrow() end; filesize(q) <= MAX_UPLOAD && (write(joinpath(upload_dir(dir, f["token"]), splitext(name)[1] * e), read(q)); f["trees_file"] = splitext(name)[1] * e); end
    end
    return merge(f, Dict("folder" => way))
end

"The token `project` stands for the stands that are in the project."
function source_path(app::App, dir, token)
    token == "project" && return dir, data_db(dir)
    d = upload_dir(dir, token); s = joinpath(d, "source.json"); isfile(s) || throw(Problem(404, "Send the file again.")); j = read_json(s)
    return d, haskey(j, "folder") ? folder_file(app, j["folder"]) : inside(d, plain_file(j["file"]))
end
"Start to read; a short job is answered at once. `o`: op (list, fit, copy), table, filter, all."
function read_stands(app::App, dir, token, o)
    d, p = source_path(app, dir, token); op = get(o, "op", ""); op in ("list", "fit", "page", "map", "area") || op == "copy" && token != "project" || throw(Problem(400, "The app does not know this request."))
    all_ = op == "copy" && get(o, "all", false) === true; what = Dict{String,Any}("op" => op, "path" => p, "out" => joinpath(d, "chosen.db"), "filter" => JSON.json(something(get(o, "filter", nothing), Dict())), "all" => all_ ? "yes" : "no", "ask" => JSON.json(Dict(k => o[k] for k in ("box", "cell", "area", "offset", "limit", "with_trees") if haskey(o, k))), "keep" => token == "project" ? "" : joinpath(app.root, ".lists"), "table" => all_ ? "" : stand_source(get(o, "table", ""))[1])
    j = submit!(app.reader, reading_id(dir, token), what); timedwait(() -> j.state in ("done", "failed", "cancelled"), 0.3; pollint = 0.01); return reading(app, dir, token)
end
"Two pages can read for two projects at once."
reading_id(dir, token) = "read:" * dir * ":" * token
function reading(app::App, dir, token)
    J = app.reader; j = lock(() -> get(J.all, reading_id(dir, token), nothing), J.lock); j === nothing && throw(Problem(404, "Nothing is being read."))
    r = Dict{String,Any}("state" => j.state, "done" => get(j.info, "part", 0.0), "text" => get(j.info, "text", "Opening the database"), "message" => get(j.info, "message", ""), "seconds" => round(time() - j.started; digits = 1)); j.state == "done" && (r["result"] = JSON.parse(j.info["result"])); return r
end
"Stop what is being read and end the process: it holds the list of stands."
function cancel_reading(app::App, dir)
    J = app.reader; mine = lock(() -> filter(startswith(reading_id(dir, "")), collect(keys(J.all))), J.lock); for k in mine; cancel!(J, k; quiet = true); end
    lock(J.lock) do; foreach(k -> delete!(J.all, k), mine); for w in J.workers; w.job === nothing && kill(w.process, Base.SIGKILL); end; filter!(w -> w.job !== nothing, J.workers); end
end
