# Projects are folders with plain files:
#
#   project.json     title and settings
#   FVS_Data.db      stands and trees (tables FVS_StandInit and FVS_TreeInit, as FVS reads them)
#   plans/<id>/      plan.json (what the user chose), run.key (the keyword file FVSjl read) and everything the run wrote;
#                    untreated/ has the same for the same stands left alone
#   library/         saved activities
#   map/             boundaries (GeoJSON)
#   trash/           deleted plans, until the trash is emptied

"What the server works with."
mutable struct App
    root::String                       # folder of the projects
    lock::ReentrantLock
    jobs::Any
    port::Int
    key::String                        # known only to the user who started the app, see server.jl
    cache::Dict{String,Any}
    converter::Any                     # converts files while the jobs run, see jobs.jl
    reader::Any                        # reads large databases, see source.jl
    files::Union{Nothing,String}       # folder of the user that the app may read
end

const _NAME = r"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$"
"A name that is safe as a file name: letters, digits, `-` and `_`."
function safe_name(s)
    s isa AbstractString && occursin(_NAME, s) && !occursin(r"^(con|prn|aux|nul|com\d|lpt\d)$"i, s) || throw(Problem(400, "This name cannot be used."))
    return String(s)
end
"A folder name made from a title, not used in `dir` yet."
function new_name(dir, title, default; ext = "")
    plain = replace(Base.Unicode.normalize(String(title); stripmark = true), r"[^A-Za-z0-9]+" => "-")
    b = lowercase(String(strip(first(plain, 40), '-'))); (occursin(_NAME, b) && !occursin(r"^(con|prn|aux|nul|com\d|lpt\d)$", b)) || (b = default)
    n = b; k = 2
    while ispath(joinpath(dir, n * ext)); n = "$b-$k"; k += 1; end
    return n
end

"`dir/parts...`, refused when it leads out of `dir`, by `..` or by a link."
function inside(dir, parts...)
    base = realpath(dir); p = normpath(joinpath(base, parts...))
    within(x) = x == base || startswith(x, joinpath(base, ""))
    within(p) || throw(Problem(400, "This file is outside the project."))
    q = p
    while !ispath(q) && !islink(q); q = dirname(q); end
    ispath(q) && within(realpath(q)) || throw(Problem(400, "This file is outside the project."))
    return p
end

read_json(p) = JSON.parse(read(p, String); dicttype = Dict{String,Any})
"Write a file in one step, so that a reader never sees half of it."
put_file(p, content) = (t = p * ".new"; write(t, content); mv(t, p; force = true); p)
put_json(p, d) = put_file(p, JSON.json(d; pretty = 2))
stamp() = Dates.format(now(), "yyyy-mm-ddTHH:MM:SS")

function project_dir(app::App, id)
    d = inside(app.root, safe_name(id))
    isfile(joinpath(d, "project.json")) || throw(Problem(404, "There is no project “$(id)”."))
    return d
end
data_db(dir) = joinpath(dir, "FVS_Data.db")

function project_info(app::App, id)
    d = project_dir(app, id); j = read_json(joinpath(d, "project.json")); plans = plan_list(d)
    t = [p["changed"] for p in plans]
    return Dict("id" => id, "title" => get(j, "title", id), "note" => get(j, "note", ""), "stands" => isfile(data_db(d)) ? stand_count(d) : 0, "plans" => length(plans),
        "changed" => isempty(t) ? get(j, "created", "") : maximum(t), "folder" => d, "climates" => isfile(climate_file(d)) ? climate_scenarios(parse_csv(read(climate_file(d), String))) : String[])
end
"A project that is damaged is listed too; it must not keep the user from the others."
listed(app, n) = try project_info(app, n) catch e; @warn "The project $n cannot be read" exception = e; Dict("id" => n, "title" => n, "note" => "", "stands" => 0, "plans" => 0, "changed" => "", "folder" => joinpath(app.root, n), "climates" => String[], "broken" => true) end
project_list(app::App) = sort!([listed(app, n) for n in readdir(app.root) if occursin(_NAME, n) && isfile(joinpath(app.root, n, "project.json"))]; by = x -> x["changed"], rev = true)

function create_project(app::App, title; note = "")
    title = String(strip(String(title))); isempty(title) && throw(Problem(400, "Give the project a name."))
    id = new_name(app.root, title, "project"); d = joinpath(app.root, id)
    foreach(x -> mkpath(joinpath(d, x)), ("plans", "library", "map"))
    new_data(data_db(d)); put_json(joinpath(d, "project.json"), Dict("title" => title, "note" => note, "created" => stamp()))
    return id
end

"The example: stands and plans to look at and to change."
function sample_project(app::App)
    id = create_project(app, "Bear Creek"; note = "Made-up stands to try things out."); d = project_dir(app, id)
    s = read_json(joinpath(APP, "samples", "bear_creek.json"))
    for st in s["stands"]
        csv = st["trees"] == "tutorial" ? joinpath(GUIDE, "tutorials", "files", "grow.csv") : joinpath(APP, "samples", st["trees"])
        save_stand(d, nothing, st["stand"]); add_trees(d, st["stand"]["Stand_ID"], tree_rows(parse_csv(read(csv, String))))
    end
    for p in s["plans"]; new_plan(d, p); end
    return id
end

"Move a file or folder of the project to its trash; returns the name it has there."
function to_trash(dir, p)
    t = joinpath(dir, "trash"); mkpath(t)
    n = basename(p) * "." * Dates.format(now(), "yyyymmddHHMMSS") * randstring("abcdefghijkmnpqrstuvwxyz", 4)
    mv(p, joinpath(t, n)); return n
end

# ---- plans -------------------------------------------------------------------------------------------------------------------------------------
function plan_dir(dir, id)
    p = inside(dir, "plans", safe_name(id)); isfile(joinpath(p, "plan.json")) || throw(Problem(404, "There is no plan “$(id)”.")); return p
end
function plan_list(dir)
    out = Dict{String,Any}[]; r = joinpath(dir, "plans"); isdir(r) || return out
    for n in readdir(r)
        f = joinpath(r, n, "plan.json"); (occursin(_NAME, n) && isfile(f)) || continue
        j = try read_json(f) catch; continue end
        push!(out, Dict("id" => n, "title" => get(j, "title", n), "variant" => get(j, "variant", ""), "mode" => get(j, "mode", "plan"), "stands" => get(j, "stands", []),
            "activities" => length(get(j, "activities", [])), "created" => get(j, "created", ""), "changed" => get(j, "changed", ""), "state" => plan_state(joinpath(r, n), j)))
    end
    return sort!(out; by = x -> x["created"])
end
"What is known about the results: `never`, `done`, `failed`, `cancelled`; `stale` when the plan or the data of its stands were changed afterwards."
function plan_state(pd, j = read_json(joinpath(pd, "plan.json")))
    f = joinpath(pd, "status.json"); s = isfile(f) ? (try read_json(f) catch; Dict{String,Any}("state" => "never") end) : Dict{String,Any}("state" => "never")
    s["stale"] = get(s, "of", "") != fingerprint(j) || (haskey(s, "data") && s["data"] != data_print(dirname(dirname(pd)), j))        # results of an older release do not say on which data they rest
    return s
end
"Changes when anything changes that the results depend on."
fingerprint(j) = string(hash(JSON.json([k => j[k] for k in sort!(collect(keys(j))) if !(k in ("changed", "created", "title", "note", "id", "state"))])); base = 16)

"Changes when the stands of the plan or their trees change. A keyword file by hand may read any stand: there it is the time of the last change."
const _PRINTS = Dict{Tuple{String,UInt64},Tuple{Float64,Int,String}}(); const _PRINTS_LOCK = ReentrantLock()
function data_print(dir, j)
    f = data_db(dir); isfile(f) || return ""; t, n = mtime(f), filesize(f); get(j, "mode", "plan") == "keywords" && return string(t)
    table = something(get(j, "table", nothing), "FVS_StandInit"); ids = sort!(unique!(String[string(s["id"]) for s in get(j, "stands", [])])); k = (String(f), hash(ids, hash(string(table))))
    old = lock(() -> get(_PRINTS, k, nothing), _PRINTS_LOCK); old !== nothing && old[1] == t && old[2] == n && return old[3]
    p = open_db(f) do db
        h = UInt64(0); src = stand_source(table); wanted = JSON.json(ids)
        for name in src[1:2]
            has_table(db, name) || continue; q = db_table(db, name); c = findfirst(x -> lowercase(x[1]) == lowercase(src[3]), db_columns(db, q)); c === nothing && continue; key = ident(db_columns(db, q)[c][1])
            cols, rows = query(db, "SELECT * FROM $(ident(q)) WHERE CAST($key AS TEXT) IN (SELECT value FROM json_each(?)) ORDER BY rowid", [wanted]); h = hash(cols, h)
            for r in rows, x in r; h = x === nothing || x === missing ? hash(0x7f, h) : hash(x, h); end
        end
        string(h; base = 16)
    end
    lock(() -> (length(_PRINTS) > 500 && empty!(_PRINTS); _PRINTS[k] = (t, n, p)), _PRINTS_LOCK); return p
end

function new_plan(dir, j)
    mkpath(joinpath(dir, "plans")); id = new_name(joinpath(dir, "plans"), get(j, "title", "Plan"), "plan"); mkpath(joinpath(dir, "plans", id))
    save_plan(dir, id, merge(Dict{String,Any}(j), Dict("created" => stamp() * string(length(readdir(joinpath(dir, "plans"))); pad = 4)))); return id
end
function save_plan(dir, id, j)
    p = inside(dir, "plans", safe_name(id)); isdir(p) || throw(Problem(404, "There is no plan “$(id)”."))
    j = Dict{String,Any}(j); delete!(j, "id"); delete!(j, "state"); j["changed"] = stamp()
    f = joinpath(p, "plan.json"); haskey(j, "created") || (j["created"] = isfile(f) ? get(read_json(f), "created", stamp()) : stamp())
    put_json(f, j)
    return load_plan(dir, id)
end
function load_plan(dir, id)
    p = plan_dir(dir, id); j = read_json(joinpath(p, "plan.json")); j["state"] = plan_state(p, j); j["id"] = id; return j
end
