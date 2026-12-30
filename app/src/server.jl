# The server. It answers only on 127.0.0.1, only to the page it has sent itself, and only to the user who started it:
#
# - the address printed at the start has a key; the page gets it once and the browser keeps it in a cookie for this address (HttpOnly, SameSite=Strict)
# - the headers Host, Origin and Sec-Fetch-Site must name this server, so that no other web page can use it (also not by DNS rebinding)
# - the page may load nothing from elsewhere (Content-Security-Policy)

const _TYPES = Dict(".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8", ".svg" => "image/svg+xml", ".json" => "application/json", ".csv" => "text/csv; charset=utf-8",
    ".db" => "application/vnd.sqlite3", ".zip" => "application/zip", ".xlsx" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".woff2" => "font/woff2", ".jpg" => "image/jpeg", ".png" => "image/png", ".md" => "text/plain; charset=utf-8")
const _SAFE = ["Content-Security-Policy" => "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options" => "nosniff", "Referrer-Policy" => "no-referrer", "Cross-Origin-Resource-Policy" => "same-origin", "Cache-Control" => "no-store"]
reply(status, type, body; more = []) = HTTP.Response(status, [["Content-Type" => type]; _SAFE; more], body isa AbstractString ? Vector{UInt8}(codeunits(body)) : body)
as_json(x; status = 200) = reply(status, "application/json", JSON.json(x; allownan = true, nan = "null", inf = "null", ninf = "null"))
download(name, bytes) = reply(200, get(_TYPES, lowercase(splitext(name)[2]), "application/octet-stream"), bytes; more = ["Content-Disposition" => "attachment; filename=\"$(plain_file(name))\""])

const ROUTES = Tuple{String,Vector{String},Function,Bool}[]
"`route(f, \"GET\", \"/api/p/:project\")`: `f(app, r)` with `r.at` (parts of the path), `r.q` (after the `?`), `r.body()` (JSON) and `r.bytes`.
Requests that change something are answered one after the other; `alone = false`: this one only writes a folder of its own, and may take long."
route(f, method, path; alone = true) = push!(ROUTES, (method, split(path, '/'; keepempty = false), f, alone && method != "GET"))
struct Ask; at::Dict{String,String}; q::Dict{String,String}; bytes::Vector{UInt8}; end
body(r::Ask) = (d = try JSON.parse(String(copy(r.bytes)); dicttype = Dict{String,Any}) catch; throw(Problem(400, "The request cannot be read.")) end; d isa Dict ? d : throw(Problem(400, "The request cannot be read.")))
int(r::Ask, k, default) = (v = get(r.q, k, ""); isempty(v) ? default : something(tryparse(Int, v), default))
dir(app, r) = project_dir(app, r.at["project"])
ok(; kw...) = as_json(Dict(String(k) => v for (k, v) in kw))
list(x) = x isa AbstractVector ? String.(string.(x)) : String[]

"Names of this computer. The port may differ: a container can be published on another one."
is_host(h) = occursin(r"^(127\.0\.0\.1|localhost)(:\d{1,5})?$", h)
function guard(app::App, req)
    h(n) = something(HTTP.header(req, n, ""), ""); host = isempty(h("Host")) ? something(req.host, "") : h("Host")
    is_host(host) || throw(Problem(403, "This address does not belong to the app.")); o = h("Origin")
    isempty(o) || o == "http://" * host || throw(Problem(403, "Another web page may not use the app."))
    h("Sec-Fetch-Site") in ("", "same-origin", "none") || throw(Problem(403, "Another web page may not use the app."))
    req.method in ("GET", "HEAD") || h("X-FVSjl") == "app" || throw(Problem(403, "Requests that change something must come from the page of the app."))
end
same(a, b) = (x = codeunits(String(a)); y = codeunits(String(b)); length(x) == length(y) && reduce(|, (i ⊻ j for (i, j) in zip(x, y)); init = 0x00) == 0x00)
cookie(req, port) = (m = match(Regex("(?:^|; *)fvsjl_key_$port=([a-z0-9]+)"), something(HTTP.header(req, "Cookie", ""), "")); m === nothing ? "" : m[1])

"The bytes sent with a request, at most `MAX_UPLOAD`."
function bytes_of(b)
    b isa Vector{UInt8} && return b
    out = UInt8[]; b isa HTTP.EmptyBody && return out; part = Vector{UInt8}(undef, 1 << 16)
    while (n = HTTP.body_read!(b, part)) > 0; length(out) + n > MAX_UPLOAD && throw(Problem(413, "This file is too large.")); append!(out, view(part, 1:n)); end
    return out
end
"A page or file of the documentation website. Its pages have small scripts in their text; the policy names each by its hash."
function site_page(parts, slash::Bool; site = SITE)
    isfile(joinpath(site, "index.html")) || throw(Problem(404, "This copy of FVSjl has no documentation website. The same pages are under Help."))
    isempty(parts) && !slash && return HTTP.Response(303, ["Location" => "/docs/"; _SAFE], UInt8[])
    f = inside(site, isempty(parts) ? "index.html" : joinpath(parts...)); isdir(f) && (f = joinpath(f, "index.html"))
    found = isfile(f) || isfile(f *= ".html"); found || (f = joinpath(site, "404.html")); ext = lowercase(splitext(f)[2])
    b = read(f); ext == ".html" || return reply(200, get(_TYPES, ext, "application/octet-stream"), b)
    own = ["'sha256-" * base64encode(sha256(m[1])) * "'" for m in eachmatch(r"<script(?![^>]*\ssrc=)[^>]*>(.*?)</script>"s, String(copy(b)))]
    safe = [k => k == "Content-Security-Policy" ? replace(v, "script-src 'self'" => "script-src 'self' " * join(own, ' ')) : v for (k, v) in _SAFE]
    return HTTP.Response(found ? 200 : 404, [["Content-Type" => _TYPES[".html"]]; safe], b)
end
function handle(app::App, req)
    try
        guard(app, req)
        path, _, qs = let p = split(req.target, '?'; limit = 2); (p[1], "", length(p) == 2 ? p[2] : ""); end
        q = Dict{String,String}(); for kv in split(qs, '&'; keepempty = false); k, v = let x = split(kv, '='; limit = 2); (x[1], length(x) == 2 ? x[2] : ""); end; q[HTTP.unescapeuri(replace(k, '+' => ' '))] = HTTP.unescapeuri(replace(v, '+' => ' ')); end
        if path == "/" && haskey(q, "key") && same(q["key"], app.key)            # the first visit: keep the key, take it out of the address
            return HTTP.Response(303, ["Location" => "/"; "Set-Cookie" => "fvsjl_key_$(app.port)=$(app.key); Path=/; HttpOnly; SameSite=Strict; Max-Age=31536000"; _SAFE], UInt8[])
        end
        if !same(cookie(req, app.port), app.key)
            startswith(path, "/api/") && throw(Problem(401, "Open the app with the address that was printed when it started."))
            return reply(401, _TYPES[".html"], read(joinpath(APP, "www", "key.html")))
        end
        parts = String[HTTP.unescapeuri(p) for p in split(path, '/'; keepempty = false)]
        if !isempty(parts) && parts[1] == "docs"
            req.method in ("GET", "HEAD") || throw(Problem(405, "This cannot be done here.")); return site_page(parts[2:end], endswith(path, "/"))
        end
        if isempty(parts) || parts[1] != "api"
            req.method in ("GET", "HEAD") || throw(Problem(405, "This cannot be done here."))
            f = inside(joinpath(APP, "www"), isempty(parts) ? "index.html" : joinpath(parts...)); isfile(f) || throw(Problem(404, "There is no such page.")); return reply(200, get(_TYPES, lowercase(splitext(f)[2]), "application/octet-stream"), read(f))
        end
        other = false
        for (method, pattern, f, alone) in ROUTES
            length(pattern) == length(parts) && all(i -> startswith(pattern[i], ":") || pattern[i] == parts[i], eachindex(parts)) || continue
            method == req.method || (other = true; continue)
            at = Dict{String,String}(pattern[i][2:end] => parts[i] for i in eachindex(parts) if startswith(pattern[i], ":")); b = bytes_of(req.body)
            r = Ask(at, q, b); return !alone ? Base.invokelatest(f, app, r) : lock(() -> Base.invokelatest(f, app, r), app.lock)
        end
        throw(Problem(other ? 405 : 404, "The app does not know this request."))
    catch e
        e isa Problem && return as_json(merge(e.more, Dict("error" => e.message)); status = e.status)
        @error "request failed" req.method req.target exception = (e, catch_backtrace()); flush(stderr)
        return as_json(Dict("error" => "Something went wrong inside the app. The window where it was started has the details."); status = 500)
    end
end

cached(f, app::App, k) = lock(() -> get!(f, app.cache, k), app.lock)
route((app, r) -> as_json(merge(Dict("version" => fvsjl_version(), "projects_folder" => app.root, "files" => isempty(folder_files(app)) ? "" : app.files, "container" => in_container()), catalog_json())), "GET", "/api/catalog")
route((app, r) -> as_json(cached(glossary, app, "glossary")), "GET", "/api/glossary")
route((app, r) -> as_json(cached(keyword_help, app, "keywords")), "GET", "/api/keywords")
route((app, r) -> as_json(cached(() -> species(r.at["variant"]), app, "species:" * r.at["variant"])), "GET", "/api/species/:variant")
route((app, r) -> as_json(Dict("pages" => guide_pages(), "site" => has_site())), "GET", "/api/guide")
route("GET", "/api/guidepage") do app, r
    p = inside(DOCS, get(r.q, "path", "")); isfile(p) && lowercase(splitext(p)[2]) in (".md", ".svg", ".png", ".jpg", ".yaml", ".csv", ".key", ".py", ".jl") || throw(Problem(404, "There is no such page of the guide.")); reply(200, get(_TYPES, splitext(p)[2], "text/plain; charset=utf-8"), read(p))
end
route("POST", "/api/xlsx") do app, r
    b = body(r); download(get(b, "name", "table") * ".xlsx", xlsx_bytes([string(s["name"]) => (s["columns"], s["rows"]) for s in b["sheets"]]))
end

route((app, r) -> as_json(folder_files(app)), "GET", "/api/files")
"In a container the folders have other names than on the computer."
in_container() = isfile("/.dockerenv") || isfile("/run/.containerenv")

# projects
route((app, r) -> ok(id = restore_project(app, read(folder_file(app, get(body(r), "path", ""))))), "POST", "/api/projects/restore/folder")
route((app, r) -> as_json(project_list(app)), "GET", "/api/projects")
route((app, r) -> ok(id = get(body(r), "sample", false) === true ? sample_project(app) : create_project(app, get(body(r), "title", ""))), "POST", "/api/projects")
route((app, r) -> ok(id = restore_project(app, r.bytes)), "POST", "/api/projects/restore")
route((app, r) -> as_json(project_info(app, r.at["project"])), "GET", "/api/p/:project")
route("PUT", "/api/p/:project") do app, r
    d = dir(app, r); j = read_json(joinpath(d, "project.json")); b = body(r); for k in ("title", "note"); haskey(b, k) && (j[k] = String(b[k])); end; isempty(strip(j["title"])) && throw(Problem(400, "Give the project a name.")); put_json(joinpath(d, "project.json"), j); as_json(project_info(app, r.at["project"]))
end
route("DELETE", "/api/p/:project") do app, r
    d = dir(app, r); stop_runs(app, d); t = joinpath(app.root, ".trash"); mkpath(t); n = basename(d) * "." * Dates.format(now(), "yyyymmddHHMMSS"); mv(d, joinpath(t, n)); ok(trash = n)
end
route("POST", "/api/projects/undelete") do app, r
    n = get(body(r), "trash", ""); occursin(r"^[A-Za-z0-9_-]+\.\d{14}$", n) || throw(Problem(400, "This is not in the trash.")); p = inside(app.root, ".trash", n); isdir(p) || throw(Problem(404, "This is no longer in the trash.")); id = new_name(app.root, first(split(n, '.')), "project"); mv(p, joinpath(app.root, id)); ok(id = id)
end
route((app, r) -> (d = dir(app, r); download(basename(d) * ".zip", save_project(d; results = get(r.q, "results", "1") == "1"))), "GET", "/api/p/:project/backup")
route("POST", "/api/p/:project/duplicate") do app, r
    d = dir(app, r); j = read_json(joinpath(d, "project.json")); j["title"] *= " (copy)"; id = new_name(app.root, j["title"], "project"); n = joinpath(app.root, id); mkpath(n); for f in readdir(d); f in ("trash", "uploads") || cp(joinpath(d, f), joinpath(n, f)); end; put_json(joinpath(n, "project.json"), j); ok(id = id)
end
function stop_runs(app, d)
    for k in lock(() -> collect(keys(app.jobs.all)), app.jobs.lock); startswith(k, "run:" * joinpath(d, "")) && cancel!(app.jobs, k; quiet = true); end
end
route("POST", "/api/p/:project/clear") do app, r                                      # results that can be computed again, and the trash
    d = dir(app, r); stop_runs(app, d); b = body(r)
    if get(b, "results", false) === true; for p in plan_list(d); pd = joinpath(d, "plans", p["id"]); clean(pd); rm(joinpath(pd, "status.json"); force = true); end; end
    get(b, "trash", false) === true && rm(joinpath(d, "trash"); recursive = true, force = true); ok(done = true)
end

# stands
route("POST", "/api/p/:project/stands/named") do app, r        # the stands of a plan, in the order of the plan
    b = body(r); ids = unique(string.(b["ids"])); length(ids) > 5000 && throw(Problem(400, "At most 5000 stands at once.")); isempty(ids) && return as_json(Dict("stands" => []))
    l = stand_list(dir(app, r); table = string(get(b, "table", "")), ids, limit = 5000)["stands"]; have = Dict(s["id"] => s for s in l); as_json(Dict("stands" => [have[i] for i in ids if haskey(have, i)]))
end
route("GET", "/api/p/:project/stands") do app, r
    as_json(stand_list(dir(app, r); table = get(r.q, "table", ""), q = get(r.q, "q", ""), variant = get(r.q, "variant", ""), groups = filter(!isempty, String.(split(get(r.q, "groups", ""), ','))), all_groups = get(r.q, "all", "") == "1", limit = clamp(int(r, "limit", 200), 1, 5000), offset = int(r, "offset", 0)))
end
route((app, r) -> as_json(stand_detail(dir(app, r), get(r.q, "id", ""); table = get(r.q, "table", "FVS_StandInit"))), "GET", "/api/p/:project/stand")
route("GET", "/api/p/:project/stand/sketch.svg") do app, r
    s = stand_detail(dir(app, r), get(r.q, "id", ""); table = get(r.q, "table", "FVS_StandInit")); v = uppercase(strip(string(something(get(s["stand"], "Variant", nothing), get(s["stand"], "VARIANT", nothing), "")))); reply(200, "image/svg+xml", draw(app, sketch(s["look"]), known_variant(v) ? v : ""; plain = true))
end
route((app, r) -> (b = body(r); ok(id = save_stand(dir(app, r), get(b, "id", nothing), b["values"]))), "POST", "/api/p/:project/stand")
route((app, r) -> (delete_stands(dir(app, r), get(r.q, "table", "FVS_StandInit"), [get(r.q, "id", "")]); ok(done = true)), "DELETE", "/api/p/:project/stand")
route((app, r) -> (b = body(r); ok(deleted = delete_stands(dir(app, r), get(b, "table", "FVS_StandInit"), string.(b["ids"])))), "POST", "/api/p/:project/stands/delete")
route((app, r) -> (b = body(r); ok(changed = change_groups(dir(app, r), get(b, "table", "FVS_StandInit"), list(b["ids"]), list(get(b, "add", [])), list(get(b, "remove", []))))), "POST", "/api/p/:project/groups")
route((app, r) -> as_json(data_tables(dir(app, r))), "GET", "/api/p/:project/tables")
route((app, r) -> as_json(table_page(dir(app, r), get(r.q, "name", ""); q = get(r.q, "q", ""), offset = int(r, "offset", 0), limit = clamp(int(r, "limit", 50), 1, 1000))), "GET", "/api/p/:project/table")
route((app, r) -> (b = body(r); change_table(dir(app, r), b["table"], get(b, "set", []), get(b, "add", []), get(b, "delete", [])); ok(done = true)), "POST", "/api/p/:project/table")
route((app, r) -> (d = dir(app, r); download("FVS_Data.db", read(data_db(d)))), "GET", "/api/p/:project/data")
route((app, r) -> as_json(take_file(app, dir(app, r), get(r.q, "name", "file"), r.bytes; token = get(r.q, "token", nothing), format = get(r.q, "format", ""))), "POST", "/api/p/:project/upload"; alone = false)
route((app, r) -> (b = body(r); as_json(take_from_folder(app, dir(app, r), get(b, "path", ""); token = get(b, "token", nothing), format = get(b, "format", "")))), "POST", "/api/p/:project/take"; alone = false)
route((app, r) -> as_json(read_stands(app, dir(app, r), r.at["token"], body(r))), "POST", "/api/p/:project/source/:token")
route((app, r) -> as_json(reading(app, dir(app, r), r.at["token"])), "GET", "/api/p/:project/source/:token")
route((app, r) -> (cancel_reading(app, dir(app, r)); r.at["token"] == "project" || rm(upload_dir(dir(app, r), r.at["token"]); recursive = true, force = true); ok(done = true)), "DELETE", "/api/p/:project/source/:token")
route((app, r) -> as_json(finish_import(app, dir(app, r), r.at["project"], body(r))), "POST", "/api/p/:project/import")
route("GET", "/api/p/:project/maps") do app, r
    d = joinpath(dir(app, r), "map"); isdir(d) || return as_json([]); as_json([Dict("id" => f[1:end-8], "data" => read_json(joinpath(d, f))) for f in readdir(d) if endswith(f, ".geojson")])
end
route((app, r) -> (rm(inside(dir(app, r), "map", safe_name(r.at["map"]) * ".geojson"); force = true); ok(done = true)), "DELETE", "/api/p/:project/maps/:map")

# plans
route((app, r) -> as_json(plan_list(dir(app, r))), "GET", "/api/p/:project/plans")
route((app, r) -> (d = dir(app, r); as_json(load_plan(d, new_plan(d, body(r))))), "POST", "/api/p/:project/plans")
route((app, r) -> as_json(load_plan(dir(app, r), r.at["plan"])), "GET", "/api/p/:project/plans/:plan")
route((app, r) -> (d = dir(app, r); plan_dir(d, r.at["plan"]); as_json(save_plan(d, r.at["plan"], body(r)))), "PUT", "/api/p/:project/plans/:plan")
route("DELETE", "/api/p/:project/plans/:plan") do app, r
    d = dir(app, r); p = plan_dir(d, r.at["plan"]); cancel!(app.jobs, "run:" * p; quiet = true); ok(trash = to_trash(d, p))
end
route("POST", "/api/p/:project/undelete") do app, r
    d = dir(app, r); n = get(body(r), "trash", ""); occursin(r"^[A-Za-z0-9_-]+\.[a-z0-9]{18}$", n) || throw(Problem(400, "This is not in the trash.")); p = inside(d, "trash", n); isdir(p) || throw(Problem(404, "This is no longer in the trash.")); id = new_name(joinpath(d, "plans"), first(split(n, '.')), "plan"); mv(p, joinpath(d, "plans", id)); ok(id = id)
end
route("POST", "/api/p/:project/keywords") do app, r                                   # the keyword file of a plan that need not be saved
    b = body(r); if get(b, "mode", "plan") == "keywords"; return as_json(merge(Dict("text" => get(b, "keywords", ""), "spans" => Dict()), inspect(get(b, "keywords", "")))); end
    t, s = keyword_text(dir(app, r), b); as_json(merge(Dict("text" => t, "spans" => s), inspect(t)))
end
route((app, r) -> as_json(start_run(app, dir(app, r), r.at["plan"]; agreed = get(body(r), "agreed", false) === true)), "POST", "/api/p/:project/plans/:plan/run")
route((app, r) -> as_json(job_state(app, dir(app, r), r.at["plan"])), "GET", "/api/p/:project/plans/:plan/run")
route((app, r) -> ok(cancelled = cancel!(app.jobs, "run:" * plan_dir(dir(app, r), r.at["plan"]))), "DELETE", "/api/p/:project/plans/:plan/run")

# results
which(r) = get(r.q, "of", "plan")
rdir(app, r) = result_dir(dir(app, r), r.at["plan"], which(r))
route("GET", "/api/p/:project/plans/:plan/outcome") do app, r
    d = dir(app, r); out = Dict{String,Any}("state" => job_state(app, d, r.at["plan"]))
    for w in ("plan", "untreated"); rd = joinpath(plan_dir(d, r.at["plan"]), w == "plan" ? "" : w); isdir(rd) && (out[w] = merge(course(rd), Dict("pictures" => pictures(rd)))); end; as_json(out)
end
route("GET", "/api/p/:project/plans/:plan/picture.svg") do app, r
    p = Svs.read_svs(picture_path(rdir(app, r), get(r.q, "file", ""))); top = tryparse(Float64, get(r.q, "top", "")); plain = get(r.q, "plain", "") == "1"; variant = get(load_plan(dir(app, r), r.at["plan"]), "variant", "")
    s = draw(app, p, variant; angle = Float64(int(r, "angle", 30)), top = top === nothing ? nothing : clamp(top, 10.0, 400.0), plain); haskey(r.q, "download") ? download(first(splitext(r.q["file"])) * ".svg", s) : reply(200, "image/svg+xml", s)
end
route("GET", "/api/p/:project/plans/:plan/scene") do app, r
    as_json(scene(app, Svs.read_svs(picture_path(rdir(app, r), get(r.q, "file", ""))), get(load_plan(dir(app, r), r.at["plan"]), "variant", "")))
end
route((app, r) -> as_json(result_tables(rdir(app, r))), "GET", "/api/p/:project/plans/:plan/tables")
route((app, r) -> as_json(by_size(rdir(app, r); width = something(tryparse(Float64, get(r.q, "width", "2")), 2.0), largest = something(tryparse(Float64, get(r.q, "largest", "0")), 0.0), metric = get(load_plan(dir(app, r), r.at["plan"]), "variant", "") in METRIC)), "GET", "/api/p/:project/plans/:plan/sizes")
route((app, r) -> as_json(report(rdir(app, r))), "GET", "/api/p/:project/plans/:plan/report")
route((app, r) -> as_json(result_files(rdir(app, r))), "GET", "/api/p/:project/plans/:plan/files")
route("GET", "/api/p/:project/plans/:plan/file") do app, r
    rd = rdir(app, r); n = get(r.q, "name", ""); p = inside(rd, split(n, '/'; keepempty = false)...); isfile(p) || throw(Problem(404, "There is no such file.")); download(basename(p), read(p))
end
route("GET", "/api/p/:project/plans/:plan/zip") do app, r
    rd = plan_dir(dir(app, r), r.at["plan"]); download(r.at["plan"] * ".zip", zip_bytes([r.at["plan"] * "/" * f["name"] => read(joinpath(rd, f["name"])) for f in result_files(rd)]))
end
route("GET", "/api/p/:project/plans/:plan/yaml") do app, r
    d = dir(app, r); t, _ = plan_keywords(d, load_plan(d, r.at["plan"])); tmp = mktempdir(d; prefix = "jl_"); try write(joinpath(tmp, "run.key"), t); convert_file(app, Dict("op" => "convert", "dir" => tmp, "from" => "run.key", "to" => "run.yaml")); return download(r.at["plan"] * ".yaml", read(joinpath(tmp, "run.yaml"))) finally rm(tmp; recursive = true, force = true) end
end
route("POST", "/api/p/:project/rows") do app, r
    b = body(r); d = dir(app, r); src = [string(s["label"]) => result_dir(d, s["plan"], get(s, "of", "plan")) for s in b["sources"]]
    x = result_rows(src, b["table"]; columns = list(get(b, "columns", [])), filters = get(b, "filters", Dict{String,Any}()), limit = clamp(Int(get(b, "limit", 20000)), 1, 200000)); get(b, "as", "") == "csv" ? download(b["table"] * ".csv", csv_text(x["columns"], x["rows"])) : as_json(x)
end

# saved activities, and settings of charts
shelf(app, r) = joinpath(dir(app, r), "library", r.at["shelf"] in ("activities", "charts") ? r.at["shelf"] * ".json" : throw(Problem(404, "There is no such shelf.")))
route((app, r) -> (f = shelf(app, r); as_json(isfile(f) ? read_json(f)["items"] : [])), "GET", "/api/p/:project/library/:shelf")
route((app, r) -> (f = shelf(app, r); mkpath(dirname(f)); put_json(f, Dict("items" => body(r)["items"])); ok(done = true)), "PUT", "/api/p/:project/library/:shelf")

fvsjl_version() = (m = match(r"^version = \"(.*?)\""m, read(joinpath(ROOT, "Project.toml"), String)); m === nothing ? "" : m[1])

"The key of this user: kept in a file only they can read, so that a bookmark goes on working."
function user_key(root)
    f = joinpath(root, ".key"); isfile(f) && (k = strip(read(f, String)); occursin(r"^[a-z0-9]{32}$", k) && return String(k))
    k = randstring(RandomDevice(), vcat('a':'z', '0':'9'), 32); touch(f); chmod(f, 0o600); write(f, k); return k
end
function open_app(; projects = get(ENV, "FVSJL_PROJECTS", joinpath(homedir(), "FVSjl-projects")), port = 8425, workers = 1, listen = "127.0.0.1", files = get(ENV, "FVSJL_FILES", nothing))
    root = abspath(expanduser(projects)); mkpath(root); app = App(realpath(root), ReentrantLock(), Jobs(clamp(workers, 1, 16)), 0, user_key(root), Dict{String,Any}(), Jobs(1; least = 0), Jobs(1; script = "reader.jl", least = 0), files === nothing || isempty(files) ? nothing : abspath(expanduser(files)))
    isempty(project_list(app)) && sample_project(app)
    server = nothing
    for p in port:port+20
        try server = HTTP.serve!(q -> handle(app, q), listen, p; max_body_bytes = MAX_UPLOAD, verbose = false); app.port = HTTP.port(server); break
        catch e; (e isa Problem || p == port + 20) && rethrow() end
    end
    lock(() -> start_worker!(app.jobs), app.jobs.lock)
    return app, server
end
address(app::App) = "http://127.0.0.1:$(app.port)/?key=$(app.key)"
function show_browser(url)
    try
        Sys.isapple() ? run(`open $url`; wait = false) : Sys.iswindows() ? run(`rundll32 url.dll,FileProtocolHandler $url`; wait = false) : run(pipeline(`xdg-open $url`; stdout = devnull, stderr = devnull); wait = false)
    catch; end
end
function main(; browser = true, kw...)
    # Julia hands Ctrl-C to the task that runs on the first thread, when that thread is awake. So only this task is there (a connection's would swallow
    # it), and it wakes several times a second.
    app, server = fetch(Threads.@spawn :default open_app(; kw...)); url = address(app)
    println("\n  FVSjl is ready. Open this address in your browser:\n\n    ", url, "\n\n  Projects are in ", app.root, "\n  Press Ctrl-C to stop.\n"); flush(stdout)
    browser && show_browser(url); Base.exit_on_sigint(false)
    try while isopen(server); sleep(0.25); end catch e; e isa InterruptException || rethrow() finally close!(app.jobs); close!(app.converter); close!(app.reader); HTTP.forceclose(server) end       # an open page keeps its connection: close(server) would wait for it
end
