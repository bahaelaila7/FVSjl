# The stands and trees of a project: an SQLite database with the tables FVS reads.

ident(s) = "\"" * replace(String(s), "\"" => "\"\"") * "\""
function open_db(f, p; write = false)
    isfile(p) || throw(Problem(404, "The database $(basename(p)) does not exist."))
    db = SQLite.DB(write ? p : "file:" * replace(p, "%" => "%25", "?" => "%3f", "#" => "%23") * "?mode=ro")
    try
        SQLite.busy_timeout(db, 5000); return f(db)
    catch e
        e isa SQLite.SQLiteException ? throw(Problem(400, "The database says: " * e.msg)) : rethrow()
    finally
        close(db)
    end
end
val(x) = x === missing ? nothing : x isa Vector{UInt8} ? "(binary)" : x isa AbstractFloat && !isfinite(x) ? nothing : x
"The answer of a query: column names and rows."
function query(db, sql, args = ())
    r = DBInterface.execute(db, sql, collect(Any, args)); cols = String.(r.names); rows = Vector{Any}[]
    for x in r; push!(rows, Any[val(x[i]) for i in eachindex(cols)]); end
    return cols, rows
end
exec(db, sql, args = ()) = (DBInterface.execute(db, sql, collect(Any, args)); nothing)
one(db, sql, args = ()) = query(db, sql, args)[2][1][1]
db_tables(db) = [String(r[1]) for r in query(db, "SELECT name FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY name")[2]]
db_columns(db, t) = [(String(r[2]), String(something(r[3], ""))) for r in query(db, "PRAGMA table_info($(ident(t)))")[2]]
"The table as it is written in the database, whatever the case of `name`; an error if there is none."
function db_table(db, name)
    t = db_tables(db); i = findfirst(x -> lowercase(x) == lowercase(String(name)), t); i === nothing && throw(Problem(404, "There is no table $name.")); return t[i]
end
has_table(db, name) = any(x -> lowercase(x) == lowercase(name), db_tables(db))
function db_column(db, t, name)
    c = db_columns(db, t); i = findfirst(x -> lowercase(x[1]) == lowercase(String(name)), c); i === nothing && throw(Problem(404, "The table $t has no column $name.")); return c[i][1]
end
column_or(db, t, name) = (c = db_columns(db, t); i = findfirst(x -> lowercase(x[1]) == lowercase(String(name)), c); i === nothing ? nothing : c[i][1])
function transaction(f, db)
    exec(db, "BEGIN IMMEDIATE")
    try r = f(); exec(db, "COMMIT"); return r catch; exec(db, "ROLLBACK"); rethrow() end
end
like(q) = replace(q, r"([%_\\])" => s"\\\1")

# name, type, label, unit, term of the glossary, help, how often it is needed (1 always, 2 often, 3 rarely)
const STAND_FIELDS = [
    ("Stand_ID", "TEXT", "Name of the stand", "", "Stand", "Up to 26 characters. Every stand needs its own name.", 1),
    ("Variant", "TEXT", "Region", "", "Variant", "FVS has a set of equations for each region, called a variant. Choose the one your stand lies in.", 1),
    ("Inv_Year", "INTEGER", "Year the trees were measured", "", "Inventory", "The story starts in this year.", 1),
    ("Age", "REAL", "Age of the stand", "years", "Stand age", "", 1),
    ("Num_Plots", "INTEGER", "Number of plots", "", "Sample plot", "All plots that were visited, also those without trees.", 1),
    ("Inv_Plot_Size", "REAL", "Plot size: one over", "acre", "Sample plot", "10 means plots of 1/10 acre. It counts for trees thinner than the break diameter.", 1),
    ("Location", "INTEGER", "Forest code", "", "", "Region, forest and sometimes district as one number, for example 117 for the Nez Perce National Forest. It sets growth and volume rules. Without it a default is taken.", 2),
    ("PV_Code", "TEXT", "Habitat type or plant association", "", "Habitat type", "The code of the plant community. It says how productive the ground is. Without it a default is taken.", 2),
    ("Site_Species", "TEXT", "Site species", "", "Site index", "The species the site index is meant for.", 2),
    ("Site_Index", "REAL", "Site index", "", "Site index", "Height that dominant trees reach at a reference age. The higher, the better the ground.", 2),
    ("Slope", "REAL", "Slope", "%", "Slope", "", 2), ("Aspect", "REAL", "Aspect", "degrees", "Aspect", "The direction the slope faces: 360 north, 90 east, 180 south, 270 west.", 2),
    ("ElevFt", "REAL", "Elevation", "ft", "Elevation", "", 2),
    ("Basal_Area_Factor", "REAL", "Basal area factor (prism)", "sq ft/acre", "Basal area factor", "For plots measured with a prism. Empty for plots of a fixed size.", 2),
    ("Brk_DBH", "REAL", "Break diameter", "in", "DBH", "Thinner trees are counted on the fixed plot, thicker ones with the prism. 999 = all on the fixed plot.", 2),
    ("Groups", "TEXT", "Groups", "", "", "Names separated by blanks. An activity can be given to all stands of a group.", 2),
    ("Latitude", "REAL", "Latitude", "degrees", "", "For the map.", 2), ("Longitude", "REAL", "Longitude", "degrees", "", "For the map. West is negative.", 2),
    ("Sam_Wt", "REAL", "Weight of the stand", "", "", "Used when several stands are averaged, usually its acres.", 2),
    ("NonStk_Plots", "INTEGER", "Plots where trees cannot grow", "", "Stocking", "For example rock or road.", 3),
    ("Stk_Pcnt", "REAL", "Share of the ground that can carry trees", "%", "Stocking", "", 3),
    ("Region", "INTEGER", "Forest Service region", "", "", "Instead of the forest code.", 3), ("Forest", "INTEGER", "National forest", "", "", "Instead of the forest code.", 3),
    ("District", "INTEGER", "District", "", "", "", 3), ("Compartment", "INTEGER", "Compartment", "", "", "", 3), ("Ecoregion", "TEXT", "Ecoregion", "", "", "Used in the Southern variant.", 3),
    ("PV_Ref_Code", "INTEGER", "Reference of the habitat code", "", "", "", 3), ("State", "INTEGER", "State (FIA number)", "", "FIA", "", 3), ("County", "INTEGER", "County (FIA number)", "", "FIA", "", 3),
    ("DG_Trans", "INTEGER", "How diameter growth was measured", "", "Calibration", "0 or 1: growth in the past period, 2: earlier diameter, 3: later diameter is given.", 3),
    ("DG_Measure", "INTEGER", "Years of the diameter growth measurement", "years", "Calibration", "", 3),
    ("HTG_Trans", "INTEGER", "How height growth was measured", "", "Calibration", "", 3), ("HTG_Measure", "INTEGER", "Years of the height growth measurement", "years", "Calibration", "", 3),
    ("Mort_Measure", "INTEGER", "Years of the mortality measurement", "years", "Mortality", "", 3),
    ("Max_BA", "REAL", "Largest possible basal area", "sq ft/acre", "Basal area", "", 3), ("Max_SDI", "REAL", "Maximum stand density index", "", "Maximum stand density index", "", 3),
    ("Model_Type", "INTEGER", "Model type (Central Rockies)", "", "", "", 3), ("Physio_Region", "INTEGER", "Physiographic region", "", "", "", 3), ("Forest_Type", "INTEGER", "Forest type (FIA number)", "", "Forest type", "", 3),
    ("Fuel_Model", "INTEGER", "Fuel model", "", "Fuel model", "", 3),
    ("Fuel_0_25_H", "REAL", "Sound dead wood under ¼ in", "tons/acre", "Fuel", "", 3), ("Fuel_25_1_H", "REAL", "Sound dead wood ¼–1 in", "tons/acre", "Fuel", "", 3),
    ("Fuel_1_3_H", "REAL", "Sound dead wood 1–3 in", "tons/acre", "Fuel", "", 3), ("Fuel_3_6_H", "REAL", "Sound dead wood 3–6 in", "tons/acre", "Fuel", "", 3),
    ("Fuel_6_12_H", "REAL", "Sound dead wood 6–12 in", "tons/acre", "Fuel", "", 3), ("Fuel_12_20_H", "REAL", "Sound dead wood 12–20 in", "tons/acre", "Fuel", "", 3),
    ("Fuel_Litter", "REAL", "Litter", "tons/acre", "Fuel", "", 3), ("Fuel_Duff", "REAL", "Duff", "tons/acre", "Fuel", "", 3), ("Photo_Ref", "INTEGER", "Fuel photo series", "", "Fuel", "", 3), ("Photo_Code", "TEXT", "Fuel photo", "", "Fuel", "", 3)]
const TREE_FIELDS = [
    ("Stand_ID", "TEXT"), ("Plot_ID", "INTEGER"), ("Tree_ID", "INTEGER"), ("Tree_Count", "REAL"), ("History", "INTEGER"), ("Species", "TEXT"), ("DBH", "REAL"), ("DG", "REAL"), ("Ht", "REAL"), ("HtTopK", "REAL"),
    ("HTG", "REAL"), ("CrRatio", "REAL"), ("Damage1", "INTEGER"), ("Severity1", "INTEGER"), ("Damage2", "INTEGER"), ("Severity2", "INTEGER"), ("Damage3", "INTEGER"), ("Severity3", "INTEGER"),
    ("TreeValue", "INTEGER"), ("Prescription", "INTEGER"), ("Age", "REAL"), ("Slope", "INTEGER"), ("Aspect", "INTEGER"), ("PV_Code", "INTEGER"), ("TopoCode", "INTEGER"), ("SitePrep", "INTEGER")]

"An empty database for stands and trees."
function new_data(p)
    db = SQLite.DB(p)
    try
        for (t, f) in (("FVS_StandInit", STAND_FIELDS), ("FVS_TreeInit", TREE_FIELDS)); exec(db, "CREATE TABLE $t (" * join((ident(x[1]) * " " * x[2] for x in f), ", ") * ")"); end
        exec(db, "CREATE INDEX tree_stand ON FVS_TreeInit (Stand_ID)"); exec(db, "CREATE INDEX stand_id ON FVS_StandInit (Stand_ID)")
    finally
        close(db)
    end
    return p
end

"Tables that can hold stands, with the table of their trees and the column that joins them."
const STAND_TABLES = [("FVS_StandInit", "FVS_TreeInit", "Stand_ID", "Stands"), ("FVS_PlotInit", "FVS_TreeInit", "StandPlot_ID", "Single plots"),
    ("FVS_StandInit_Cond", "FVS_TreeInit_Cond", "Stand_CN", "FIA conditions"), ("FVS_StandInit_Plot", "FVS_TreeInit_Plot", "Stand_CN", "FIA plots"),
    ("FVS_PlotInit_Plot", "FVS_TreeInit_Plot", "StandPlot_CN", "FIA subplots")]
function stand_source(name)
    i = findfirst(x -> lowercase(x[1]) == lowercase(String(name)), STAND_TABLES); i === nothing && throw(Problem(400, "$name is not a table of stands.")); return STAND_TABLES[i]
end

stand_count(dir) = open_db(data_db(dir)) do db
    sum((one(db, "SELECT count(*) FROM $(ident(db_table(db, t[1])))") for t in STAND_TABLES if has_table(db, t[1])); init = 0)
end
groups_of(s) = s === nothing ? String[] : unique(String.(filter(!isempty, split(string(s), r"[\s,;]+"))))

"Stands of the project: one page of the list, and which variants and groups there are."
function stand_list(dir; table = "", q = "", variant = "", groups = String[], all_groups = false, limit = 200, offset = 0, ids = nothing)
    open_db(data_db(dir)) do db
        have = [Dict("table" => t[1], "title" => t[4], "count" => one(db, "SELECT count(*) FROM $(ident(db_table(db, t[1])))")) for t in STAND_TABLES if has_table(db, t[1])]
        none = Dict("table" => table, "tables" => have, "stands" => [], "total" => 0, "variants" => [], "groups" => [])
        if isempty(table); i = findfirst(x -> x["count"] > 0, have); table = i === nothing ? "FVS_StandInit" : have[i]["table"]; end
        src = stand_source(table); has_table(db, src[1]) || return none
        t = db_table(db, src[1]); cols = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, t)); key = get(cols, lowercase(src[3]), nothing); key === nothing && return none
        pick(c) = haskey(cols, lowercase(c)) ? ident(cols[lowercase(c)]) : "NULL"
        cond = String["$(ident(key)) IS NOT NULL AND $(ident(key)) <> ''"]; args = Any[]                # a row without a name is no stand
        if occursin(',', q)                                        # a list of names
            names = unique(filter(!isempty, strip.(split(q, ',')))); length(names) > 5000 && throw(Problem(400, "At most 5000 names at once.")); marks = join(fill("?", length(names)), ",")
            push!(cond, "($(ident(key)) IN ($marks) OR $(pick("Stand_ID")) IN ($marks))"); append!(args, String.(names)); append!(args, String.(names)); q = ""
        end
        isempty(q) || (push!(cond, "($(ident(key)) LIKE ? ESCAPE '\\' OR $(pick("Stand_ID")) LIKE ? ESCAPE '\\')"); push!(args, "%$(like(q))%", "%$(like(q))%"))
        isempty(variant) || (push!(cond, "upper(trim($(pick("Variant")))) = ?"); push!(args, variant))
        if !isempty(groups)
            c = "(' ' || replace(replace($(pick("Groups")), ',', ' '), ';', ' ') || ' ') LIKE ? ESCAPE '\\'"
            push!(cond, "(" * join(fill(c, length(groups)), all_groups ? " AND " : " OR ") * ")"); append!(args, ("% " * like(g) * " %" for g in groups))
        end
        ids === nothing || (push!(cond, "$(ident(key)) IN (" * join(fill("?", length(ids)), ',') * ")"); append!(args, ids))
        filter_ = isempty(cond) ? "" : " WHERE " * join(cond, " AND ")
        total = one(db, "SELECT count(*) FROM $(ident(t))$filter_", args)
        tt = has_table(db, src[2]) ? db_table(db, src[2]) : nothing
        joined = tt !== nothing && any(c -> lowercase(c[1]) == lowercase(src[3]), db_columns(db, tt))
        trees = joined ? "(SELECT count(*) FROM $(ident(tt)) x WHERE x.$(ident(src[3])) = s.$(ident(key)))" : "NULL"
        _, rows = query(db, "SELECT $(ident(key)), $(startswith(src[3], "StandPlot") ? "coalesce($(pick("StandPlot_ID")), $(pick("Stand_ID")))" : pick("Stand_ID")), upper(trim($(pick("Variant")))), $(pick("Inv_Year")), $(pick("Groups")), $(pick("Age")), $(pick("Latitude")), $(pick("Longitude")), $(pick("Sam_Wt")), $trees FROM $(ident(t)) s$filter_ ORDER BY rowid LIMIT ? OFFSET ?", [args; limit; offset])
        gs = Dict{String,Int}()
        haskey(cols, "groups") && for r in query(db, "SELECT $(ident(cols["groups"])), count(*) FROM $(ident(t)) GROUP BY 1")[2], g in groups_of(r[1]); gs[g] = get(gs, g, 0) + r[2]; end
        vs = haskey(cols, "variant") ? query(db, "SELECT upper(trim($(ident(cols["variant"])))), count(*) FROM $(ident(t)) GROUP BY 1 ORDER BY 1")[2] : []
        return Dict("table" => src[1], "tables" => have, "total" => total, "variants" => [Dict("code" => something(v[1], ""), "count" => v[2]) for v in vs],
            "groups" => [Dict("name" => g, "count" => gs[g]) for g in sort!(collect(keys(gs)))],
            "stands" => [Dict("id" => string(r[1]), "name" => string(something(r[2], r[1], "")), "variant" => something(r[3], ""), "year" => r[4], "groups" => groups_of(r[5]), "age" => r[6], "lat" => r[7], "lon" => r[8],
                "weight" => r[9], "trees" => r[10], "table" => src[1]) for r in rows])
    end
end

"One stand with its trees and a first look at them: trees and basal area per acre by species and diameter class."
function stand_detail(dir, id; table = "FVS_StandInit")
    src = stand_source(table)
    open_db(data_db(dir)) do db
        t = db_table(db, src[1]); key = db_column(db, t, src[3])
        cols, rows = query(db, "SELECT * FROM $(ident(t)) WHERE $(ident(key)) = ?", [id]); isempty(rows) && throw(Problem(404, "There is no stand “$(id)”."))
        stand = Dict{String,Any}(zip(cols, rows[1])); tc, tr = String[], Vector{Any}[]
        if has_table(db, src[2])
            tt = db_table(db, src[2]); k = db_column(db, tt, src[3]); tc, tr = query(db, "SELECT rowid AS rowid_, * FROM $(ident(tt)) WHERE $(ident(k)) = ? ORDER BY rowid LIMIT 5000", [id])
        end
        return Dict("id" => id, "stand" => stand, "table" => t, "trees" => Dict("table" => src[2], "columns" => tc, "rows" => tr), "look" => first_look(stand, tc, tr))
    end
end
"The code of the region for a species that is written as code, FIA number or PLANTS symbol; an unknown one stays as it is."
const _CODES = Dict{String,Dict{String,String}}(); const _CODES_LOCK = ReentrantLock()
function species_codes(variant)
    known_variant(variant) || return Dict{String,String}()
    lock(_CODES_LOCK) do; get!(_CODES, variant) do
        d = Dict{String,String}(); l = species(variant)
        for k in ("plants", "fia", "code"), s in l; d[uppercase(string(s[k]))] = s["code"]; end        # the code last: it counts most
        d
    end; end
end
code_of(codes, x) = (s = uppercase(strip(string(x))); n = tryparse(Int, s); get(codes, s, n === nothing ? s : get(codes, string(n), s)))
num(x) = x isa Real ? Float64(x) : x isa AbstractString ? tryparse(Float64, strip(x)) : nothing
function first_look(stand, tc, tr)
    s = Dict(lowercase(k) => v for (k, v) in stand); ix = Dict(lowercase(c) => i for (i, c) in enumerate(tc)); g(r, n) = haskey(ix, n) ? r[ix[n]] : nothing
    sv(k, default) = something(num(get(s, k, nothing)), default)
    v_ = uppercase(strip(string(something(get(s, "variant", nothing), "")))); metric = v_ in METRIC; kb = metric ? 0.00007854 : 0.005454154; step = metric ? 5 : 2        # cm, m²/ha
    baf, size, brk = sv.(("basal_area_factor", "inv_plot_size", "brk_dbh"), metric ? (40 * 0.2296, 300 * 2.471, 5 * 2.54) : (40.0, 300.0, 5.0)); plots = max(sv("num_plots", Float64(length(unique(g(r, "plot_id") for r in tr)))), 1.0)
    codes = species_codes(v_)
    classes = Dict{Tuple{Int,String},Vector{Float64}}(); tpa = ba = 0.0; live = 0; dead = 0; trees = Dict{String,Any}[]
    for r in tr
        d = something(num(haskey(ix, "diameter") ? g(r, "diameter") : g(r, "dbh")), 0.0); n = something(num(g(r, "tree_count")), 1.0); n <= 0 && (n = 1.0)
        something(num(g(r, "history")), 1.0) >= 6 && (dead += 1; continue)
        live += 1; sp = code_of(codes, something(g(r, "species"), "?"))
        e = d < brk || baf == 0 ? n * size / plots : baf < 0 ? n * -baf / plots : n * baf / (kb * d^2) / plots
        a = kb * d^2 * e; tpa += e; ba += a
        v = get!(() -> [0.0, 0.0], classes, (d <= 0 ? 0 : floor(Int, d / step) * step, sp)); v[1] += e; v[2] += a
        push!(trees, Dict("sp" => sp, "d" => d, "h" => num(g(r, "ht")), "n" => e))
    end
    return Dict("tpa" => tpa, "ba" => ba, "qmd" => tpa > 0 ? sqrt(ba / tpa / kb) : 0.0, "step" => step, "live" => live, "dead" => dead, "trees" => first(trees, 2000),
        "classes" => [Dict("from" => k[1], "species" => k[2], "tpa" => v[1], "ba" => v[2]) for (k, v) in sort!(collect(classes); by = first)])
end

"Text of a form or of a CSV file as the value of a column of type `kind`."
function typed(kind, v)
    v isa Bool && return Int(v)
    (v === nothing || (v isa AbstractString && isempty(strip(v)))) && return missing
    v isa Union{Real,AbstractString} || throw(Problem(400, "A value must be a number or a text."))
    if occursin(r"INT|REAL|FLOA|DOUB|NUM"i, kind) && v isa AbstractString
        x = tryparse(Float64, strip(v)); x === nothing && return String(strip(v)); v = x
    end
    v isa AbstractFloat && occursin(r"INT"i, kind) && isinteger(v) && return Int(v)
    v isa Real && occursin(r"TEXT|CHAR"i, kind) && return v isa AbstractFloat && isinteger(v) ? string(Int(v)) : string(v)
    return v
end

"Save the form of a stand. `id`: its present name, `nothing` for a new one."
function save_stand(dir, id, values)
    known_ = Dict(lowercase(f[1]) => f[1] for f in STAND_FIELDS); v = Dict{String,Any}(get(known_, lowercase(k), k) => x for (k, x) in values)      # an imported table may write them otherwise
    if id !== nothing                                                # only what changed was sent: the rest stays
        old = Dict(lowercase(k) => x for (k, x) in stand_detail(dir, id)["stand"])
        for k in ("Stand_ID", "Variant", "Inv_Year", "Groups"); haskey(v, k) || (v[k] = get(old, lowercase(k), nothing)); end
    end
    text(k) = strip(string(something(get(v, k, nothing), ""))); name = String(text("Stand_ID"))
    occursin(r"^[^\s'\"%][^'\"%\r\n]{0,25}$", name) || throw(Problem(400, "The stand needs a name of 1 to 26 characters, without quotes and percent signs."; field = "Stand_ID"))
    variant = uppercase(text("Variant")); known_variant(variant) || throw(Problem(400, "Choose the region of the stand."; field = "Variant"))
    y = num(get(v, "Inv_Year", nothing)); y !== nothing && isinteger(y) && 1800 <= y <= 2200 || throw(Problem(400, "Give the year in which the trees were measured."; field = "Inv_Year"))
    v["Stand_ID"] = name; v["Variant"] = variant; haskey(v, "Groups") || (v["Groups"] = "All_Stands")
    kinds = Dict(f[1] => f[2] for f in STAND_FIELDS)
    for (k, x) in v
        occursin(r"INT|REAL", get(kinds, k, "")) && typed(kinds[k], x) isa AbstractString && throw(Problem(400, "“$(x)” is not a number."; field = k))
    end
    open_db(data_db(dir); write = true) do db
        t = db_table(db, "FVS_StandInit"); known = Dict(lowercase(c[1]) => c for c in db_columns(db, t))
        (id === nothing || id != name) && one(db, "SELECT count(*) FROM $(ident(t)) WHERE Stand_ID = ?", [name]) > 0 && throw(Problem(409, "There is already a stand “$(name)”."; field = "Stand_ID"))
        id === nothing || one(db, "SELECT count(*) FROM $(ident(t)) WHERE Stand_ID = ?", [id]) > 0 || throw(Problem(404, "There is no stand “$(id)”."))
        transaction(db) do
            for k in keys(v)                                        # a column that an imported table lacks
                haskey(known, lowercase(k)) && continue
                haskey(kinds, k) || throw(Problem(400, "There is no stand field $k."))
                exec(db, "ALTER TABLE $(ident(t)) ADD COLUMN $(ident(k)) $(kinds[k])"); known[lowercase(k)] = (k, kinds[k])
            end
            ks = collect(keys(v)); vals = Any[typed(known[lowercase(k)][2], v[k]) for k in ks]; names = [ident(known[lowercase(k)][1]) for k in ks]
            if id === nothing
                exec(db, "INSERT INTO $(ident(t)) (" * join(names, ", ") * ") VALUES (" * join(fill("?", length(ks)), ", ") * ")", vals)
            else
                exec(db, "UPDATE $(ident(t)) SET " * join((n * " = ?" for n in names), ", ") * " WHERE rowid = (SELECT min(rowid) FROM $(ident(t)) WHERE Stand_ID = ?)", [vals; id])      # of several rows with one name the page shows the first
                n_ = one(db, "SELECT count(*) FROM $(ident(t)) WHERE Stand_ID = ?", [id]); id != name && n_ == 0 && has_table(db, "FVS_TreeInit") && exec(db, "UPDATE FVS_TreeInit SET Stand_ID = ? WHERE Stand_ID = ?", [name, id])
            end
        end
    end
    id === nothing || id == name || rename_in_plans(dir, id, name); return name
end
"Plans name their stands: they follow when a stand gets another name."
function rename_in_plans(dir, old, new)
    r = joinpath(dir, "plans"); isdir(r) || return
    for n in readdir(r)
        f = joinpath(r, n, "plan.json"); isfile(f) || continue; j = try read_json(f) catch; continue end; lowercase(string(something(get(j, "table", nothing), "FVS_StandInit"))) == "fvs_standinit" || continue; hit = false
        for s in something(get(j, "stands", nothing), []); s isa AbstractDict && string(get(s, "id", "")) == old && (s["id"] = new; hit = true); end
        for a in something(get(j, "activities", nothing), []); a isa AbstractDict && get(a, "to", "") == "stand:" * old && (a["to"] = "stand:" * new; hit = true); end
        hit && put_json(f, j)
    end
end
"Take stands of one table and their trees out of the project; gives how many stands that were."
function delete_stands(dir, table, ids)
    src = stand_source(table)
    open_db(data_db(dir); write = true) do db
        has_table(db, src[1]) || throw(Problem(404, "The project has no table $(src[1]).")); t = db_table(db, src[1]); key = db_column(db, t, src[3]); n = one(db, "SELECT count(*) FROM $(ident(t))")
        tt = has_table(db, src[2]) ? db_table(db, src[2]) : nothing; tk = tt === nothing ? nothing : findfirst(c -> lowercase(c[1]) == lowercase(src[3]), db_columns(db, tt)); from = [(tt, tk === nothing ? "" : db_columns(db, tt)[tk][1]), (t, key)]; tk === nothing && popfirst!(from)
        spare = tk === nothing ? "" : join((" AND NOT (" * ident(k2) * " IS NOT NULL AND " * ident(k2) * " IN (SELECT " * ident(db_column(db, db_table(db, o[1]), o[3])) * " FROM " * ident(db_table(db, o[1])) * "))" for o in STAND_TABLES if o[2] == src[2] && o[1] != src[1] && has_table(db, o[1]) for k2 in [column_or(db, tt, o[3])] if k2 !== nothing && column_or(db, db_table(db, o[1]), o[3]) !== nothing))      # plots and their subplots have the same trees
        transaction(db) do
            for (a, k) in from, part in Iterators.partition(ids, 500); exec(db, "DELETE FROM $(ident(a)) WHERE $(ident(k)) IN (" * join(fill("?", length(part)), ",") * ")" * (a == t ? "" : spare), collect(Any, part)); end
        end
        return n - one(db, "SELECT count(*) FROM $(ident(t))")
    end
end

"Put stands into groups or take them out."
function change_groups(dir, table, ids, add, remove)
    for g in [add; remove]; occursin(r"^[A-Za-z0-9_.=-]{1,60}$", g) || throw(Problem(400, "A group name has letters, digits, “_”, “-” and “.”, and no blanks.")); end
    src = stand_source(table)
    open_db(data_db(dir); write = true) do db
        t = db_table(db, src[1]); key = db_column(db, t, src[3]); gc = db_column(db, t, "Groups"); n = 0
        transaction(db) do
            for id in ids
                r = query(db, "SELECT $(ident(gc)) FROM $(ident(t)) WHERE $(ident(key)) = ?", [id])[2]; isempty(r) && continue
                exec(db, "UPDATE $(ident(t)) SET $(ident(gc)) = ? WHERE $(ident(key)) = ?", [join(union(setdiff(groups_of(r[1][1]), remove), add), " "), id]); n += 1
            end
        end
        return n
    end
end

# ---- the trees of a stand from a file ------------------------------------------------------------------------------------------------------------
"Fields of a CSV file; quotes may enclose a field."
function parse_csv(text)
    text = replace(chopprefix(text, "\ufeff"), "\r\n" => "\n", "\r" => "\n"); head = split(text, '\n'; limit = 2)[1]
    sep = argmax(c -> count(==(c), head), [',', ';', '\t']); rows = Vector{String}[]; row = String[]; b = IOBuffer(); quoted = false; i = firstindex(text)
    cell!() = push!(row, String(strip(String(take!(b))))); line!() = (cell!(); all(isempty, row) || push!(rows, row); row = String[])
    while i <= lastindex(text)
        c = text[i]
        if quoted
            if c == '"'; n = nextind(text, i); n <= lastindex(text) && text[n] == '"' ? (print(b, '"'); i = n) : (quoted = false)
            else print(b, c); end
        elseif c == '"'; quoted = true
        elseif c == sep; cell!()
        elseif c == '\n'; line!()
        else print(b, c); end
        i = nextind(text, i)
    end
    line!()
    isempty(rows) && throw(Problem(400, "The file is empty."))
    return rows
end

const _TREE_ALIAS = Dict("plot" => "Plot_ID", "plotid" => "Plot_ID", "point" => "Plot_ID", "id" => "Tree_ID", "tree" => "Tree_ID", "treeid" => "Tree_ID", "treeno" => "Tree_ID", "tpa" => "Tree_Count", "count" => "Tree_Count",
    "treecount" => "Tree_Count", "trees" => "Tree_Count", "history" => "History", "species" => "Species", "sp" => "Species", "spp" => "Species", "dbh" => "DBH", "diameter" => "DBH", "dia" => "DBH", "diamgrowth" => "DG", "dg" => "DG",
    "height" => "Ht", "ht" => "Ht", "topheight" => "HtTopK", "httopk" => "HtTopK", "htgrowth" => "HTG", "htg" => "HTG", "crownpct" => "CrRatio", "crratio" => "CrRatio", "crownratio" => "CrRatio", "cr" => "CrRatio", "crown" => "CrRatio",
    "damage1" => "Damage1", "severity1" => "Severity1", "damage2" => "Damage2", "severity2" => "Severity2", "damage3" => "Damage3", "severity3" => "Severity3", "treevalue" => "TreeValue", "prescription" => "Prescription",
    "age" => "Age", "birthage" => "Age", "slope" => "Slope", "aspect" => "Aspect", "pvcode" => "PV_Code", "topocode" => "TopoCode", "siteprep" => "SitePrep", "standid" => "Stand_ID", "stand" => "Stand_ID")
# the tree file of FVSjl (docs/guide/FORMATS.md) numbers these columns otherwise
const _FVSJL_ALIAS = Dict("damage1" => "Damage1", "damage2" => "Severity1", "damage3" => "Damage2", "damage4" => "Severity2", "damage5" => "Damage3", "damage6" => "Severity3", "mortcode" => "TreeValue", "cutcode" => "Prescription",
    "pest1" => "Slope", "pest2" => "Aspect", "pest3" => "PV_Code", "pest4" => "TopoCode", "pest5" => "SitePrep")

"Rows of a tree file as columns of FVS_TreeInit. Only species and diameter are needed."
function tree_rows(csv)
    plain = [replace(lowercase(h), r"[^a-z0-9]" => "") for h in csv[1]]; own = "damage4" in plain
    names = [own && haskey(_FVSJL_ALIAS, h) ? _FVSJL_ALIAS[h] : get(_TREE_ALIAS, h, nothing) for h in plain]
    "Species" in names && "DBH" in names || throw(Problem(400, "The file needs a first line with column names, among them “species” and “dbh”. Found: " * join(csv[1], ", ") * "."))
    kinds = Dict(TREE_FIELDS); keep = ("Stand_ID", "Plot_ID", "Tree_ID", "Tree_Count", "History", "Species", "DBH"); out = Dict{String,Any}[]
    for (i, r) in enumerate(csv[2:end])
        d = Dict{String,Any}()
        for (j, n) in enumerate(names)
            (n === nothing || j > length(r) || haskey(d, n)) && continue
            v = typed(kinds[n], r[j]); v === missing && continue
            v isa AbstractString && kinds[n] != "TEXT" && throw(Problem(400, "Line $(i + 1): “$(r[j])” in column “$(csv[1][j])” is not a number."))
            v == 0 && !(n in keep) && continue                       # 0 = not measured
            d[n] = v
        end
        isempty(d) && continue
        haskey(d, "Tree_ID") || (d["Tree_ID"] = i); push!(out, d)
    end
    isempty(out) && throw(Problem(400, "The file has no trees."))
    return out
end
function add_trees(dir, id, trees; replace_ = false)
    open_db(data_db(dir); write = true) do db
        cols = Dict(lowercase(c[1]) => c[1] for c in db_columns(db, db_table(db, "FVS_TreeInit")))
        transaction(db) do
            replace_ && exec(db, "DELETE FROM FVS_TreeInit WHERE Stand_ID = ?", [id])
            for d in trees
                d = merge(d, Dict("Stand_ID" => id)); ks = [k for k in keys(d) if haskey(cols, lowercase(k))]
                exec(db, "INSERT INTO FVS_TreeInit (" * join((ident(cols[lowercase(k)]) for k in ks), ", ") * ") VALUES (" * join(fill("?", length(ks)), ", ") * ")", [d[k] for k in ks])
            end
        end
    end
    return length(trees)
end

# ---- the tables as they are ------------------------------------------------------------------------------------------------------------------------
data_tables(dir) = open_db(data_db(dir)) do db
    [Dict("name" => t, "rows" => one(db, "SELECT count(*) FROM $(ident(t))"), "columns" => [Dict("name" => c[1], "type" => c[2]) for c in db_columns(db, t)]) for t in db_tables(db)]
end
function table_page(dir, table; q = "", offset = 0, limit = 50)
    open_db(data_db(dir)) do db
        t = db_table(db, table); cond = ""; args = Any[]
        if !isempty(q)
            cs = [c[1] for c in db_columns(db, t)]; cond = " WHERE " * join(("CAST($(ident(c)) AS TEXT) LIKE ? ESCAPE '\\'" for c in cs), " OR "); args = Any["%$(like(q))%" for _ in cs]
        end
        cols, rows = query(db, "SELECT rowid AS rowid_, * FROM $(ident(t))$cond ORDER BY rowid LIMIT ? OFFSET ?", [args; limit; offset])
        return Dict("columns" => cols, "rows" => rows, "total" => one(db, "SELECT count(*) FROM $(ident(t))$cond", args), "offset" => offset)
    end
end
"Changes of a table: `set` (row, column, value), `add` (rows), `delete` (rowids), all or nothing."
function change_table(dir, table, set, add, del)
    open_db(data_db(dir); write = true) do db
        t = db_table(db, table); kinds = Dict(db_columns(db, t)); col(c) = (x = column_or(db, t, c); x === nothing ? throw(Problem(400, "The table $t has no column $c.")) : x)
        transaction(db) do
            for s in set; exec(db, "UPDATE $(ident(t)) SET $(ident(col(s["column"]))) = ? WHERE rowid = ?", [typed(kinds[col(s["column"])], s["value"]), Int(s["row"])]); end
            for r in add
                ks = [col(k) for k in keys(r)]; isempty(ks) && continue
                exec(db, "INSERT INTO $(ident(t)) (" * join(ident.(ks), ", ") * ") VALUES (" * join(fill("?", length(ks)), ", ") * ")", [typed(kinds[col(k)], r[k]) for k in keys(r)])
            end
            for i in del; exec(db, "DELETE FROM $(ident(t)) WHERE rowid = ?", [Int(i)]); end
        end
    end
    return nothing
end
