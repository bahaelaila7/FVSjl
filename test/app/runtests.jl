# Tests of the web app (server side). They start the app's worker and run the model, so they need the environment of the app:
#
#   julia --project=app test/app/runtests.jl
#
# The page itself is tested by test/app/browser.mjs.
using Test, FVSjlApp, HTTP, JSON, SQLite
const A = FVSjlApp
const APP_ROOT = mktempdir(); const FILES = mktempdir(); const app, server = A.open_app(; projects = APP_ROOT, port = 18425, files = FILES); const HOST = "127.0.0.1:$(app.port)"; const COOKIE = "fvsjl_key_$(app.port)=$(app.key)"
function ask(method, path; body = nothing, headers = ["Host" => HOST, "Cookie" => COOKIE, "X-FVSjl" => "app"], raw = nothing)
    r = A.handle(app, HTTP.Request(method, path, headers, raw !== nothing ? raw : body === nothing ? UInt8[] : Vector{UInt8}(JSON.json(body)))); t = HTTP.header(r, "Content-Type", "")
    return r.status, occursin("json", t) ? JSON.parse(String(copy(r.body)); dicttype = Dict{String,Any}) : r.body, r
end
api(method, path; kw...) = ((s, b, _) = ask(method, "/api" * path; kw...); s == 200 || error("$method $path: $s ", b isa Dict ? b : ""); b)
fails(method, path; kw...) = ask(method, "/api" * path; kw...)[1]
const P = "/p/" * api("GET", "/projects")[1]["id"]
function run_plan(plan; agreed = false)
    id = api("POST", "$P/plans"; body = plan)["id"]; r = api("POST", "$P/plans/$id/run"; body = Dict("agreed" => agreed)); t = time()
    while r["state"] in ("waiting", "running") && time() - t < 600; sleep(0.05); r = api("GET", "$P/plans/$id/run"); end
    return id, r, r["state"] == "done" ? api("GET", "$P/plans/$id/outcome") : nothing
end
plan(acts...; kw...) = merge(Dict{String,Any}("title" => "t", "variant" => "IE", "table" => "FVS_StandInit", "stands" => [Dict("id" => "BEAR_CREEK")], "time" => Dict("end" => 2065, "step" => 10), "seedlings" => false, "activities" => collect(acts)), Dict{String,Any}(string(k) => v for (k, v) in kw))
act(kind, values = Dict(); when = Dict("type" => "year", "year" => 2045), kw...) = merge(Dict{String,Any}("id" => kind, "kind" => kind, "values" => values, "when" => when), Dict{String,Any}(string(k) => v for (k, v) in kw))
rows(o, of = "plan") = o[of]["mean"]; before(o) = (r = rows(o); r[findfirst(x -> x["stage"] == 1, r)]); after(o) = (r = rows(o); r[findfirst(x -> x["stage"] == 2, r)])

@testset "web app" begin
@testset "the start command" begin                                              # app/run.jl, as `fvsjl app` starts it
    run_jl = joinpath(dirname(dirname(pathof(A))), "run.jl"); said = Channel{String}(Inf); d = mktempdir()
    p = open(addenv(`$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) $run_jl --no-browser --port 18427 --projects $d`, "FVSJLAPP_ENV" => "own"), "r")
    @async (for l in eachline(p.out); put!(said, l); end; close(said))
    timedwait(() -> !isopen(said) || any(l -> occursin("http://127", l), said.data), 240)
    line = findfirst(l -> occursin("http://127", l), said.data); @test line !== nothing
    if line !== nothing
        url = strip(said.data[line]); @test HTTP.get(url; status_exception = false).status == 200
        @test HTTP.get(first(split(url, '?')) * "api/projects"; status_exception = false, cookies = false).status == 401
    end
    sleep(3); kill(p, Base.SIGINT); @test timedwait(() -> process_exited(p), 60) == :ok; process_exited(p) || kill(p, Base.SIGKILL)      # Ctrl-C, with the connection of the requests still open
end
@testset "who may ask" begin
    @test ask("GET", "/api/projects"; headers = ["Host" => HOST])[1] == 401                                            # no key
    @test ask("GET", "/"; headers = ["Host" => HOST])[1] == 401
    @test ask("GET", "/api/projects"; headers = ["Host" => "evil.example:$(app.port)", "Cookie" => COOKIE])[1] == 403       # another name for this computer
    @test ask("POST", "/api/projects"; headers = ["Host" => HOST, "Cookie" => COOKIE], body = Dict("title" => "x"))[1] == 403  # a form of another page
    @test ask("POST", "/api/projects"; headers = ["Host" => HOST, "Cookie" => COOKIE, "X-FVSjl" => "app", "Origin" => "http://evil.example"], body = Dict("title" => "x"))[1] == 403
    s, _, r = ask("GET", "/?key=$(app.key)"; headers = ["Host" => HOST]); @test s == 303 && occursin("HttpOnly", HTTP.header(r, "Set-Cookie")) && occursin("SameSite=Strict", HTTP.header(r, "Set-Cookie"))
    s, _, r = ask("GET", "/"); @test s == 200 && occursin("script-src 'self'", HTTP.header(r, "Content-Security-Policy")) && HTTP.header(r, "X-Content-Type-Options") == "nosniff"
    @test occursin("127.0.0.1", string(HTTP.get("http://$HOST/"; status_exception = false, headers = ["Cookie" => COOKIE]).request.host * "127.0.0.1"))
end
@testset "nothing outside the project" begin
    for p in ("/../Project.toml", "/%2e%2e/Project.toml", "/js/..%2f..%2frun.jl"); @test ask("GET", p)[1] in (400, 403, 404); end
    id = api("GET", "$P/plans")[1]["id"]
    for n in ("../../../project.json", "/etc/passwd", "..%5C..%5Cx"); @test fails("GET", "$P/plans/$id/file?name=$(HTTP.escapeuri(n))") in (400, 403, 404); end
    @test fails("GET", "/p/..%2f..") in (400, 403, 404); @test fails("GET", "/guidepage?path=../../Project.toml") in (400, 403, 404)
    d = joinpath(APP_ROOT, P[4:end], "plans", id); symlink("/etc", joinpath(d, "out")); @test fails("GET", "$P/plans/$id/file?name=out/hostname") in (400, 403, 404); rm(joinpath(d, "out"))
    @test_throws A.Problem A.restore_project(app, A.zip_bytes(["a/project.json" => Vector{UInt8}("{\"title\":\"a\"}"), "a/../../x" => UInt8[1]]))
end
@testset "files" begin
    f = ["a/b.txt" => Vector{UInt8}("hello"^100), "c" => UInt8[]]; @test A.unzip(A.zip_bytes(f)) == f
    x = A.read_xlsx(A.xlsx_bytes(["Sheet" => (["a", "b"], [[1, "x<&>"], [2.5, nothing]])])); @test x[1][1] == "Sheet" && x[1][2][1:2] == [["a", "b"], [1, "x<&>"]] && x[1][2][3][1] == 2.5
    @test A.parse_csv("a;b\r\n1;\"x;\"\"y\"\"\"\r\n") == [["a", "b"], ["1", "x;\"y\""]]
end
@testset "words" begin
    g = api("GET", "/glossary"); @test length(g) > 60 && all(t -> !isempty(t["paragraphs"]), g); names = Set(lowercase(n) for t in g for n in [t["term"]; t["also"]]); c = api("GET", "/catalog")
    used = Set(filter(!isempty, [[get(f, "term", "") for a in c["activities"] for f in a["fields"]]; [get(o, "term", "") for o in c["outputs"]]; [f["term"] for f in c["stand_fields"]]])); missing_ = [t for t in used if !(lowercase(t) in names)]; @test isempty(missing_)
    k = api("GET", "/keywords"); @test length(k["keywords"]) > 600; @test count(x -> isempty(x["help"]), k["keywords"]) < 60
end
@testset "documentation" begin
    g = api("GET", "/guide"); paths = [x["path"] for x in g["pages"]]; @test g["site"] == A.has_site()
    for p in ("guide/GETTING_STARTED.md", "guide/keywords/fire.md", "variants/README.md", "status/CERTIFICATION_STATUS.md", "FVS_SOURCE_BUGS.md"); @test p in paths || !isfile(joinpath(A.DOCS, p)); end
    @test all(p -> fails("GET", "/guidepage?path=" * HTTP.escapeuri(p)) == 200, paths); @test !any(startswith("archive"), paths)
    site = mktempdir(); mkpath(joinpath(site, "guide")); write(joinpath(site, "index.html"), "<script>a()</script><script type=\"module\" src=\"/docs/x.js\"></script>"); write(joinpath(site, "guide", "A.html"), "A"); write(joinpath(site, "404.html"), "no"); write(joinpath(site, "x.js"), "1")
    get_(parts, slash = false) = (r = A.site_page(String.(parts), slash; site); (r.status, String(copy(r.body)), HTTP.header(r, "Content-Security-Policy", "")))
    s, b, c = get_([], true); @test s == 200 && occursin("'sha256-" * A.base64encode(A.sha256("a()")) * "'", c) && count("sha256-", c) == 1 && !occursin("script-src 'self' 'unsafe", c)
    @test get_([])[1] == 303 && get_(["guide", "A"])[1:2] == (200, "A") && get_(["x.js"])[1:2] == (200, "1") && get_(["none"])[1:2] == (404, "no"); @test_throws A.Problem get_(["..", "..", "etc", "passwd"])
    @test ask("GET", "/docs/"; headers = ["Host" => HOST])[1] == 401 && ask("GET", "/docs/")[1] == (A.has_site() ? 200 : 404)
end
@testset "bringing stands" begin
    up(name, text) = api("POST", "$P/upload?name=$name"; raw = text isa String ? Vector{UInt8}(text) : text)
    u = up("mine.csv", "plot,species,dbh,height\n1,DF,8.5,60\n1,PP,12,70\n2,DF,5,38\n"); @test u["kind"] == "trees" && u["count"] == 3 && u["plots"] == 2
    @test api("POST", "$P/import"; body = Dict("kind" => "trees", "token" => u["token"], "file" => u["file"], "stand" => Dict("Stand_ID" => "MINE", "Variant" => "IE", "Inv_Year" => 2020, "Inv_Plot_Size" => 10, "Basal_Area_Factor" => 0, "Brk_DBH" => 999)))["stands"] == ["MINE"]
    s = api("GET", "$P/stand?id=MINE"); @test s["look"]["live"] == 3 && s["look"]["tpa"] ≈ 15 && s["stand"]["Num_Plots"] == 2
    api("POST", "$P/stand"; body = Dict("id" => "MINE", "values" => Dict("Age" => "33"))); @test api("GET", "$P/stand?id=MINE")["stand"]["Age"] == 33
    @test fails("POST", "$P/stand"; body = Dict("id" => nothing, "values" => Dict("Stand_ID" => "MINE", "Variant" => "IE"))) == 400; @test fails("POST", "$P/stand"; body = Dict("id" => "MINE", "values" => Dict("Age" => "old"))) == 400
    api("POST", "$P/groups"; body = Dict("ids" => ["MINE"], "add" => ["New"])); @test [x["id"] for x in api("GET", "$P/stands?groups=New")["stands"]] == ["MINE"]
    @test api("GET", "$P/stands?q=" * HTTP.escapeuri("MINE, BEAR_CREEK,nobody"))["total"] == 2
    db = api("GET", "$P/data"); @test up("copy.db", db)["kind"] == "data"; x = A.xlsx_bytes(["FVS_StandInit" => (["Stand_ID", "Variant", "Inv_Year"], [["FROM_XLSX", "IE", 2020]]), "FVS_TreeInit" => (["Stand_ID", "Species", "DBH"], [["FROM_XLSX", "DF", 9.5]])])
    u = up("book.xlsx", x); @test u["kind"] == "data"; r = api("POST", "$P/import"; body = Dict("kind" => "data", "token" => u["token"], "file" => u["file"])); @test r["stands"] == 1 && r["skipped"] == 0; @test api("GET", "$P/stand?id=FROM_XLSX")["look"]["live"] == 1
    @test fails("POST", "$P/upload?name=x.accdb"; raw = UInt8[1]) == 415; @test fails("POST", "$P/upload?name=x.csv"; raw = Vector{UInt8}("a,b\n1,2\n")) == 400; api("DELETE", "$P/stand?id=FROM_XLSX"); @test fails("GET", "$P/stand?id=FROM_XLSX") == 404
    c = up("clim.csv", "Stand,Scenario,Year,mat,map\nMINE,CGCM3_A2,1990,3.7,876\nMINE,CGCM3_A2,2030,4.9,860\n"); @test c["kind"] == "climate" && c["scenarios"] == ["CGCM3_A2"]; api("POST", "$P/import"; body = Dict("kind" => "climate", "token" => c["token"], "file" => c["file"])); @test api("GET", P)["climates"] == ["CGCM3_A2"]
    @test occursin("../../FVS_Climate.csv", api("POST", "$P/keywords"; body = plan(act("climate", Dict("scenario" => "CGCM3_A2"))))["text"])
    y = up("thin.yaml", read(joinpath(A.GUIDE, "tutorials", "files", "thin.yaml"), String)); @test y["kind"] == "keywords" && occursin("THIN", y["text"]) && isempty(y["unknown"])
    t = up("t.tre", read(joinpath(A.ROOT, "examples", "western_ie", "western_ie.tre"))); @test t["kind"] == "trees" && t["odd"] && t["count"] == 0 && occursin("columns 31-34 is not a number", t["why"])
    fmt = "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)"; t = up("t.tre&format=" * HTTP.escapeuri(fmt), read(joinpath(A.ROOT, "examples", "western_ie", "western_ie.tre"))); @test !t["odd"] && "LP" in t["species"]
end
refuse_all() = fails("POST", "$P/take"; body = Dict("path" => "sub/mine.csv")) == 404
"A database like the FIA's: `n` stands, every second one with 3 trees."
function big_db(p, n; index = false, wal = false)
    db = SQLite.DB(p); wal && A.query(db, "PRAGMA journal_mode = WAL"); A.exec(db, "CREATE TABLE FVS_STANDINIT_COND (STAND_CN VARCHAR(40), STAND_ID VARCHAR(26), VARIANT VARCHAR(11), INV_YEAR FLOAT, GROUPS TEXT, STATE FLOAT, COUNTY FLOAT, INV_PLOT_SIZE FLOAT, BASAL_AREA_FACTOR FLOAT, BRK_DBH FLOAT, NUM_PLOTS FLOAT, LATITUDE FLOAT, LONGITUDE FLOAT, FOREST_TYPE_FIA FLOAT, AGE FLOAT)"); A.exec(db, "CREATE TABLE FVS_TREEINIT_COND (STAND_CN TEXT, PLOT_ID INTEGER, TREE_ID INTEGER, TREE_COUNT REAL, SPECIES TEXT, DIAMETER REAL)")
    A.exec(db, "WITH RECURSIVE i(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM i WHERE x < $n) INSERT INTO FVS_STANDINIT_COND SELECT 'cn' || x, 'S' || x, CASE x % 3 WHEN 0 THEN 'SN' ELSE 'IE' END, 2010 + x % 10, 'All_Conds Owner=' || (x % 4), CASE x % 3 WHEN 0 THEN 13 ELSE 16 END, x % 5, 1, 0, 999, 1, CASE WHEN x % 50 = 0 THEN NULL ELSE 30 + (x * 7919 % 1999) / 100.0 END, -120 + (x * 104729 % 3989) / 100.0, 200 + x % 3, x % 90 FROM i")
    A.exec(db, "INSERT INTO FVS_TREEINIT_COND SELECT s.STAND_CN, 1, t.x, 1, 'DF', 5 + t.x FROM FVS_STANDINIT_COND s, (SELECT 1 x UNION SELECT 2 UNION SELECT 3) t WHERE s.rowid % 2 = 0"); index && A.exec(db, "CREATE INDEX i ON FVS_TREEINIT_COND (STAND_CN)"); close(db); return p
end
function read_until(token, o); r = api("POST", "$P/source/$token"; body = o); while r["state"] in ("running", "waiting"); sleep(0.05); r = api("GET", "$P/source/$token"); end; return r; end
@testset "files of a folder, large databases" begin
    @test isempty(api("GET", "/files")) && api("GET", "/catalog")["files"] == ""                                                       # empty: nothing is shown
    mkpath(joinpath(FILES, "sub", "deep")); mkpath(joinpath(FILES, ".hidden")); big_db(joinpath(FILES, "plain.db"), 25_000); big_db(joinpath(FILES, "sub", "quick.db"), 3000; index = true); big_db(joinpath(FILES, "wal.db"), 40; wal = true)
    write(joinpath(FILES, "sub", "mine.csv"), "plot,species,dbh\n1,DF,8.5\n"); write(joinpath(FILES, ".hidden", "x.csv"), "a"); write(joinpath(FILES, "photo.jpg"), "x"); write(joinpath(FILES, "notes.db"), "no database")
    out = mktempdir(); write(joinpath(out, "secret.csv"), "species,dbh\nDF,5\n"); symlink(joinpath(out, "secret.csv"), joinpath(FILES, "link.csv")); symlink(out, joinpath(FILES, "way")); symlink(joinpath(FILES, "sub", "mine.csv"), joinpath(FILES, "inner.csv"))
    cp(joinpath(A.ROOT, "docs", "guide", "tutorials", "files", "grow.csv"), joinpath(FILES, "sub", "run.csv")); write(joinpath(FILES, "sub", "run.key"), "STDIDENT\nA\nTREEDATA\nPROCESS\nSTOP\n"); before = Dict(f => (filesize(f), mtime(f)) for (d, _, l) in walkdir(FILES) for f in joinpath.(d, l))
    foreach(d -> chmod(d, 0o555), (joinpath(FILES, "sub"), FILES))                                                                                                              # like a folder mounted read-only
    try
        names = [f["path"] for f in api("GET", "/files")]; @test names == ["inner.csv", "notes.db", "plain.db", "sub/mine.csv", "sub/quick.db", "sub/run.csv", "sub/run.key", "wal.db"]; @test api("GET", "/catalog")["files"] == FILES
        take(p) = api("POST", "$P/take"; body = Dict("path" => p)); refused(p) = fails("POST", "$P/take"; body = Dict("path" => p))
        for p in ("link.csv", "way/secret.csv", "../" * basename(out) * "/secret.csv", joinpath(out, "secret.csv"), "sub/../../x.csv", ".hidden/x.csv", "", "photo.jpg", "nothing.csv", "notes.db"); @test refused(p) in (400, 404); end
        t = take("sub/mine.csv"); @test t["kind"] == "trees" && t["count"] == 1 && t["folder"] == "sub/mine.csv"; k = take("sub/run.key"); @test k["kind"] == "keywords" && k["trees_file"] == "run.csv"
        # no index: about 25,000 stands, 10 are wanted
        f = take("plain.db"); @test f["place"] && !f["all"] && f["kinds"][1]["count"] == 25_000 && !f["kinds"][1]["exact"] && !f["kinds"][1]["indexed"]; tk = f["token"]; T = "FVS_StandInit_Cond"; @test readdir(joinpath(APP_ROOT, P[4:end], "uploads", tk)) == ["source.json"]          # no copy
        l = read_until(tk, Dict("op" => "list", "table" => T))["result"]; @test l["total"] == 25_000 && sum(x[4] for x in l["places"] if x[1] == "SN" && x[2] == 13) == 8333 && ["All_Conds", 25_000] in l["groups"]
        fit(q) = read_until(tk, Dict("op" => "fit", "table" => T, "filter" => q))["result"]; @test fit(Dict("variant" => "IE", "state" => "16", "county" => "1"))["fit"] == count(x -> x % 3 != 0 && x % 5 == 1, 1:25_000); @test fit(Dict("group" => "Owner=3"))["fit"] == 6250; @test fit(Dict("names" => ["S7", "cn8", "nobody"])) == Dict("fit" => 2, "named" => 3, "found" => 2, "placed" => 2)
        r = read_until(tk, Dict("op" => "copy", "table" => T, "filter" => Dict("variant" => "SN", "limit" => 10)))["result"]; @test r == Dict("stands" => 10, "trees" => 30, "bare" => 0)
        @test api("POST", "$P/import"; body = Dict("kind" => "data", "token" => tk, "file" => "chosen.db"))["stands"] == 10; s = api("GET", "$P/stands?table=$T"); @test [x["name"] for x in s["stands"]] == ["S$i" for i in 6:6:60] && all(x -> x["trees"] == 3 && x["variant"] == "SN", s["stands"])
        # the map: groups hold every stand in view once; the same stands by box, by line and by list; stands without a position are counted
        tk = take("sub/quick.db")["token"]; look(op, q = Dict(); kw...) = read_until(tk, merge(Dict("op" => op, "table" => T, "filter" => q), Dict(String(k) => v for (k, v) in kw)))["result"]; sums(m) = sum(g[3] for g in m["groups"]; init = 0)
        c = look("list"); @test c["placed"] == 2940 && [201, 1000] in c["types"] && first(c["years"]) == [2010, 300]; m = look("map"; box = [0, 0, 1, 1], cell = 0.01); @test sums(m) == m["view"] == 2940 && m["none"] == 60 && m["fit"] == 3000 && 1 < length(m["groups"]) < 200
        w, n, e, s = m["whole"]; mid = [w + (e - w) / 3, n + (s - n) / 3, w + (e - w) / 2, n + (s - n) / 2]; q = Dict("variant" => "IE", "type" => 202, "from" => 2012, "to" => 2016); near = look("map", q; box = mid, cell = 1e-3); @test 0 < near["view"] <= 300 && sums(near) == near["view"] && sums(look("map"; box = mid, cell = 1e-4)) == look("map"; box = mid, cell = 1)["view"]
        a = look("area", q; area = [[mid[1], mid[2]], [mid[3], mid[2]], [mid[3], mid[4]], [mid[1], mid[4]]], limit = 5000); l = look("page", q; box = mid, limit = 200); @test a["inside"] == l["total"] == near["view"] && [x["name"] for x in a["stands"]] == [x["name"] for x in l["stands"]] && all(x -> x["variant"] == "IE" && x["type"] == 202 && 2012 <= x["year"] <= 2016 && mid[1] <= x["x"] <= mid[3], l["stands"])
        w, n, e, s = (w, n, e, s) .+ (-1e-3, -1e-3, 1e-3, 1e-3); tri = look("area"; area = [[w, n], [e, n], [w, s]], limit = 5000)["inside"]; @test 0 < tri < 2940 && tri + look("area"; area = [[e, n], [e, s], [w, s]], limit = 5000)["inside"] == 2940; g = near["groups"][1]; @test look("page", q; box = g[5:8])["total"] == g[3]                                             # a point of the map
        few = look("area"; area = [[0, 0], [1, 0], [1, 1], [0, 1]], limit = 6, with_trees = true); @test few["sure"] && [x["name"] for x in few["stands"]] == ["S2", "S4", "S6", "S8", "S10", "S12"] && all(x -> x["trees"] == 3, few["stands"]); @test any(x -> x["name"] == "S50" && x["x"] === nothing, look("page"; offset = 40, limit = 20)["stands"])
        r = look("copy", Dict("variant" => "SN", "rows" => [4, 7, 50], "with_trees" => false)); @test r == Dict("stands" => 3, "trees" => 6, "bare" => 1); @test look("copy", Dict("rows" => [4, 7, 50]))["stands"] == 2; for bad in (Dict("box" => ["a"]), Dict("box" => [1, 2])); @test read_until(tk, merge(Dict("op" => "map", "table" => T, "filter" => Dict()), bad))["state"] == "failed"; end
        # the list of a large table is kept in a file of ours; a damaged or old one is not used
        db_ = joinpath(FILES, "sub", "quick.db"); of = (db_, T, 1.0, 2); l = A.read_source(db -> A.list_stands(db, of, T, (_, _) -> nothing), db_); f = joinpath(mktempdir(), "x.stands"); A.keep_list(f, l); k = A.kept_list(f, of); @test all(x -> isequal(getfield(k, x), getfield(l, x)), fieldnames(A.Listing)); @test A.kept_list(f, (db_, T, 2.0, 2)) === nothing; write(f, read(f)[1:end÷2]); @test A.kept_list(f, of) === nothing
        # the stands of the project, by the same questions
        r = read_until("project", Dict("op" => "map", "table" => T, "filter" => Dict("q" => "S1"), "box" => [0, 0, 1, 1], "cell" => 1)); @test r["result"]["fit"] == 2 && sums(r["result"]) == 2; @test fails("POST", "$P/source/project"; body = Dict("op" => "copy", "table" => T)) == 400; api("DELETE", "$P/source/project")
        # with an index; named stands come with or without trees; a wrong choice; what is there already stays
        tk = take("sub/quick.db")["token"]; r = read_until(tk, Dict("op" => "copy", "table" => T, "filter" => Dict("names" => ["S1", "S2", "S6"])))["result"]; @test r == Dict("stands" => 3, "trees" => 6, "bare" => 1); @test api("POST", "$P/import"; body = Dict("kind" => "data", "token" => tk, "file" => "chosen.db")) == Dict("stands" => 2, "skipped" => 1, "nameless" => 0, "doubled" => 0)
        tk = take("sub/quick.db")["token"]; @test read_until(tk, Dict("op" => "copy", "table" => T, "filter" => Dict("variant" => "IE", "limit" => 7)))["result"]["trees"] == 21; r = read_until(tk, Dict("op" => "copy", "table" => T, "filter" => Dict("variant" => "XX"))); @test r["state"] == "failed" && r["message"] == "No stand fits."
        @test fails("POST", "$P/source/$tk"; body = Dict("op" => "copy", "table" => "sqlite_master", "filter" => Dict())) == 400; @test fails("POST", "$P/source/../x"; body = Dict("op" => "list")) in (400, 404)
        api("DELETE", "$P/source/$tk"); @test fails("GET", "$P/source/$tk") == 404 && isempty(app.reader.workers) && !isdir(joinpath(APP_ROOT, P[4:end], "uploads", tk))                                                                              # stopped, nothing left
        # a database in write-ahead mode, all of it; nothing appeared or changed in the folder
        w = take("wal.db"); @test w["all"]; @test read_until(w["token"], Dict("op" => "copy", "all" => true))["result"] == Dict("stands" => 40, "trees" => 60, "bare" => 0); api("DELETE", "$P/source/$(w["token"])")
        @test Dict(f => (filesize(f), mtime(f)) for (d, _, l) in walkdir(FILES) for f in joinpath.(d, l)) == before
    finally foreach(d -> chmod(d, 0o755), (FILES, joinpath(FILES, "sub"))) end
    u = api("POST", "$P/upload?name=quick.db"; raw = read(joinpath(FILES, "sub", "quick.db"))); @test u["all"] && !haskey(u, "place") && read_until(u["token"], Dict("op" => "fit", "table" => "FVS_StandInit_Cond", "filter" => Dict("state" => 13)))["result"]["fit"] == 1000           # the same choice for an upload
    mv(joinpath(FILES, "wal.db"), joinpath(FILES, "busy.db")); write(joinpath(FILES, "busy.db-wal"), "x"); @test fails("POST", "$P/take"; body = Dict("path" => "busy.db")) in (400, 409)
    # stands of a second table: found by number in the order asked for, taken out one by one or together, with their trees; the other table stays
    F = "FVS_StandInit_Cond"; l = api("GET", "$P/stands?table=$F")["stands"]; own = api("GET", "$P/stands")["total"]; ids = [x["id"] for x in l]; @test length(ids) >= 12
    named(ids) = [x["id"] for x in api("POST", "$P/stands/named"; body = Dict("table" => F, "ids" => ids))["stands"]]; @test named([ids[5], "nobody", ids[2]]) == ids[[5, 2]] && isempty(named([]))
    api("DELETE", "$P/stand?id=$(ids[1])&table=$F"); @test named(ids) == ids[2:end]; @test api("POST", "$P/stands/delete"; body = Dict("table" => F, "ids" => ids))["deleted"] == length(ids) - 1; @test api("GET", "$P/stands?table=$F")["total"] == 0 && api("GET", "$P/table?name=FVS_TreeInit_Cond")["total"] == 0 && api("GET", "$P/stands")["total"] == own
    old = app.files; app.files = joinpath(FILES, "gone"); @test isempty(api("GET", "/files")) && api("GET", "/catalog")["files"] == "" && refuse_all(); app.files = nothing; @test isempty(api("GET", "/files")) && refuse_all(); app.files = old
end
@testset "plans become keyword files" begin
    c = api("GET", "/catalog")["activities"]; odd = String[]
    for a in c
        a["id"] in ("keyword", "text") && continue; v = Dict{String,Any}(); for f in a["fields"]; get(f, "required", false) && isempty(something(get(f, "default", nothing), "")) && (v[f["name"]] = f["type"] == "species" ? ["DF"] : f["type"] == "formula" ? "BBA" : "X"); end
        k = api("POST", "$P/keywords"; body = plan(act(a["id"], v))); isempty(k["unknown"]) && isempty(k["reaches"]) && haskey(k["spans"], a["id"]) || push!(odd, a["id"])
    end
    @test isempty(odd); @test fails("POST", "$P/keywords"; body = plan(act("plant"))) == 400; @test fails("POST", "$P/keywords"; body = plan(act("thin_below", Dict("measure" => "ba", "ba" => "x\nSTOP")))) == 400
    k = api("POST", "$P/keywords"; body = plan(act("thin_below", Dict("measure" => "ba", "ba" => 80, "species" => ["DF", "GF"]))))["text"]; @test occursin("SPGROUP", k)
end
@testset "runs" begin
    id, r, o = run_plan(plan(act("thin_below", Dict("measure" => "ba", "ba" => 80)))); @test r["state"] == "done"; @test before(o)["ba"] > 100; @test after(o)["ba"] ≈ 80 atol = 0.1; @test last(rows(o, "untreated"))["tpa"] > last(rows(o))["tpa"]; @test all(x -> x["stage"] == 0, rows(o, "untreated"))
    @test length(o["plan"]["pictures"]) == 6 && length(o["untreated"]["pictures"]) == 5; f = o["plan"]["pictures"][3]["file"]; @test startswith(String(copy(ask("GET", "/api$P/plans/$id/picture.svg?file=$f")[2])), "<svg"); @test !isempty(api("GET", "$P/plans/$id/scene?file=$f")["objects"])
    @test "FVS_Summary2" in [t["name"] for t in api("GET", "$P/plans/$id/tables")]; x = api("POST", "$P/rows"; body = Dict("sources" => [Dict("label" => "A", "plan" => id), Dict("label" => "B", "plan" => id, "of" => "untreated")], "table" => "FVS_Summary2", "filters" => Dict("Year" => ["2065"]))); @test [r[1] for r in x["rows"]] == ["A", "B"]
    z = api("GET", "$P/plans/$id/sizes?width=2"); last_ = filter(q -> q["what"] == "standing" && q["year"] == 2055, z); @test sum(q["tpa"] for q in last_) ≈ only(q for q in rows(o) if q["year"] == 2055)["tpa"] rtol = 0.01
    @test occursin("FOREST VEGETATION SIMULATOR", api("GET", "$P/plans/$id/report")["text"]); @test startswith(String(api("GET", "$P/plans/$id/yaml")[1:20]), "#") || !isempty(api("GET", "$P/plans/$id/yaml"))
    _, _, o = run_plan(plan(act("thin_above", Dict("measure" => "share", "share" => 40)))); @test after(o)["ba"] ≈ 0.6 * before(o)["ba"] rtol = 0.01                                      # a share is worked out by FVS in the year of the cut
    _, _, o = run_plan(plan(act("thin_below", Dict("measure" => "ba", "ba" => 60); when = Dict("type" => "repeat", "year" => 2035, "every" => 10, "until" => 2055)))); @test [r["year"] for r in rows(o) if r["stage"] == 1] == [2035, 2045, 2055]
    _, _, o = run_plan(plan(act("thin_below", Dict("measure" => "ba", "ba" => 60); when = Dict("type" => "condition", "condition" => "formula", "values" => Dict("text" => "BBA GT 130"))))); y = [r for r in rows(o) if r["stage"] == 1]; @test length(y) == 1 && y[1]["ba"] > 130
    _, _, o = run_plan(plan(act("wildfire"))); @test last(rows(o))["tpa"] < last(rows(o, "untreated"))["tpa"]; @test any(p -> p["stage"] == "fire", o["plan"]["pictures"])
    _, _, o = run_plan(plan(act("money"), act("clearcut"))); @test maximum(something(get(r, "income", nothing), 0) for r in rows(o)) > 0
    _, _, o = run_plan(plan(act("thin_below", Dict("measure" => "ba", "ba" => 60); to = "stand:MOOSE_RIDGE"); stands = [Dict("id" => "BEAR_CREEK"), Dict("id" => "MOOSE_RIDGE", "copies" => 2)])); c = o["plan"]["cases"]; @test length(c) == 3; @test [any(r -> r["stage"] == 1, q["rows"]) for q in c] == [false, true, true]
    # measured in different years: they begin together in the latest one, so that there is a mean
    api("POST", "$P/stand"; body = Dict("id" => nothing, "values" => Dict("Stand_ID" => "LATER", "Variant" => "IE", "Inv_Year" => 2031, "Num_Plots" => 1, "Basal_Area_Factor" => 0, "Inv_Plot_Size" => 1, "Brk_DBH" => 999))); api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "add" => [Dict("Stand_ID" => "LATER", "Plot_ID" => 1, "Tree_Count" => 200, "Species" => "DF", "DBH" => 9)]))
    two = [Dict("id" => "BEAR_CREEK"), Dict("id" => "LATER")]; id, _, o = run_plan(plan(; stands = two, time = Dict("end" => 2071, "step" => 10))); @test [r["year"] for r in rows(o)] == [2031, 2041, 2051, 2061, 2071]; c = o["plan"]["cases"]; acres = sum(q["weight"] for q in c); @test rows(o)[1]["ba"] ≈ sum(q["weight"] * only(r for r in q["rows"] if r["year"] == 2031)["ba"] for q in c) / acres
    # trees by size: the mean of the runs of a stand, and the weights for the mean of the stands
    z = [r for r in api("GET", "$P/plans/$id/sizes?width=2") if r["what"] == "standing" && r["year"] == 2041]; @test sum(r["tpa"] * r["weight"] for r in z) / acres ≈ rows(o)[2]["tpa"] rtol = 0.01
    id, _, o = run_plan(plan(; stands = [Dict("id" => "LATER", "copies" => 3)])); z = [r for r in api("GET", "$P/plans/$id/sizes?width=2") if r["what"] == "standing" && r["year"] == 2041]; @test length(o["plan"]["cases"]) == 3 && all(r -> r["weight"] == 3, z); @test sum(r["tpa"] for r in z) ≈ only(r for r in rows(o) if r["year"] == 2041)["tpa"] rtol = 0.01
    # species written as FIA number or PLANTS symbol
    @test [A.code_of(A.species_codes("IE"), x) for x in ("202", "0202", " psme", "DF", "999")] == ["DF", "DF", "DF", "DF", "999"]
    _, _, o = run_plan(plan(; stands = two, time = Dict("end" => 2071, "step" => 10, "start" => 2041))); @test [r["year"] for r in rows(o)] == [2041, 2051, 2061, 2071]; api("DELETE", "$P/stand?id=LATER")
end
@testset "results of changed data are old" begin
    api("POST", "$P/stand"; body = Dict("id" => nothing, "values" => Dict("Stand_ID" => "EDITED", "Variant" => "IE", "Inv_Year" => 2025, "Num_Plots" => 1, "Basal_Area_Factor" => 0, "Inv_Plot_Size" => 10, "Brk_DBH" => 999)))
    api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "add" => [Dict("Stand_ID" => "EDITED", "Plot_ID" => 1, "Tree_ID" => 1, "Tree_Count" => 20, "Species" => "DF", "DBH" => 9)]))
    id, r, o = run_plan(plan(; stands = [Dict("id" => "EDITED")])); old() = api("GET", "$P/plans/$id")["state"]["stale"]; @test r["state"] == "done" && !old()
    api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "add" => [Dict("Stand_ID" => "CEDAR_HOLLOW", "Plot_ID" => 1, "Tree_ID" => 9999, "Tree_Count" => 1, "Species" => "DF", "DBH" => 9)])); @test !old()       # another stand
    row = api("GET", "$P/stand?id=EDITED")["trees"]["rows"][1][1]; api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "set" => [Dict("row" => row, "column" => "DBH", "value" => 20)])); @test old()
    r = api("POST", "$P/plans/$id/run"; body = Dict()); while r["state"] in ("waiting", "running"); sleep(0.05); r = api("GET", "$P/plans/$id/run"); end; @test !old(); q = api("GET", "$P/plans/$id/outcome"); @test rows(q)[1]["qmd"] > rows(o)[1]["qmd"] + 5
    f = joinpath(A.plan_dir(joinpath(APP_ROOT, basename(P)), id), "status.json"); j = JSON.parsefile(f); delete!(j, "data"); write(f, JSON.json(j)); @test !old()                                 # results of release 0.4.2
    api("DELETE", "$P/stand?id=EDITED")
end
@testset "keyword files by hand" begin
    k = api("POST", "$P/keywords"; body = plan())["text"]; bad = replace(k, "PROCESS" => "DATABASE\nSQLOUT\nDROP TABLE FVS_Cases\nENDSQL\nEND\nPROCESS"; count = 1); id = api("POST", "$P/plans"; body = Dict("title" => "h", "mode" => "keywords", "keywords" => bad, "variant" => "IE", "stands" => []))["id"]
    s, b, _ = ask("POST", "/api$P/plans/$id/run"; body = Dict()); @test s == 409 && b["reaches"][1]["keyword"] == "SQLOUT"                                          # asks first
    _, r, o = run_plan(Dict("title" => "h", "mode" => "keywords", "keywords" => k, "variant" => "IE", "stands" => [])); @test r["state"] == "done" && length(rows(o)) == 5
end
@testset "stop, delete, bring back, save" begin
    id = api("POST", "$P/plans"; body = plan(; stands = [Dict("id" => "MOOSE_RIDGE", "copies" => 60)]))["id"]; api("POST", "$P/plans/$id/run"; body = Dict()); sleep(1); @test api("DELETE", "$P/plans/$id/run")["cancelled"]; @test api("GET", "$P/plans/$id/run")["state"] == "cancelled"
    t = api("DELETE", "$P/plans/$id"); @test fails("GET", "$P/plans/$id") == 404; back = api("POST", "$P/undelete"; body = t)["id"]; @test api("GET", "$P/plans/$back")["title"] == "t"
    z = api("GET", "$P/backup?results=0"); n = api("POST", "/projects/restore"; raw = z)["id"]; @test length(api("GET", "/p/$n/plans")) == length(api("GET", "$P/plans")); t = api("DELETE", "/p/$n"); @test fails("GET", "/p/$n") == 404; api("POST", "/projects/undelete"; body = t); @test fails("GET", "/p/$n") == 200
    _, r, _ = run_plan(plan()); @test r["state"] == "done"                                                                                # the model runs again after a stop
end
end
A.close!(app.jobs); A.close!(app.converter); A.close!(app.reader); close(server)
