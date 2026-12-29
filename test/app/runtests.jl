# Tests of the web app (server side). They start the app's worker and run the model, so they need the environment of the app:
#
#   julia --project=app test/app/runtests.jl
#
# The page itself is tested by test/app/browser.mjs.
using Test, FVSjlApp, HTTP, JSON, SQLite
const A = FVSjlApp
const APP_ROOT = mktempdir(); const app, server = A.open_app(; projects = APP_ROOT, port = 18425); const HOST = "127.0.0.1:$(app.port)"; const COOKIE = "fvsjl_key_$(app.port)=$(app.key)"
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
    u = up("book.xlsx", x); @test u["kind"] == "data"; r = api("POST", "$P/import"; body = Dict("kind" => "data", "token" => u["token"], "file" => u["file"])); @test r == Dict("stands" => 1, "skipped" => 0); @test api("GET", "$P/stand?id=FROM_XLSX")["look"]["live"] == 1
    @test fails("POST", "$P/upload?name=x.accdb"; raw = UInt8[1]) == 415; @test fails("POST", "$P/upload?name=x.csv"; raw = Vector{UInt8}("a,b\n1,2\n")) == 400; api("DELETE", "$P/stand?id=FROM_XLSX"); @test fails("GET", "$P/stand?id=FROM_XLSX") == 404
    c = up("clim.csv", "Stand,Scenario,Year,mat,map\nMINE,CGCM3_A2,1990,3.7,876\nMINE,CGCM3_A2,2030,4.9,860\n"); @test c["kind"] == "climate" && c["scenarios"] == ["CGCM3_A2"]; api("POST", "$P/import"; body = Dict("kind" => "climate", "token" => c["token"], "file" => c["file"])); @test api("GET", P)["climates"] == ["CGCM3_A2"]
    @test occursin("../../FVS_Climate.csv", api("POST", "$P/keywords"; body = plan(act("climate", Dict("scenario" => "CGCM3_A2"))))["text"])
    y = up("thin.yaml", read(joinpath(A.GUIDE, "tutorials", "files", "thin.yaml"), String)); @test y["kind"] == "keywords" && occursin("THIN", y["text"]) && isempty(y["unknown"])
    t = up("t.tre", read(joinpath(A.ROOT, "examples", "western_ie", "western_ie.tre"))); @test t["kind"] == "trees" && t["odd"]
    fmt = "(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,T52,I2,T66,5I1,T54,7I1,T75,F3.0)"; t = up("t.tre&format=" * HTTP.escapeuri(fmt), read(joinpath(A.ROOT, "examples", "western_ie", "western_ie.tre"))); @test !t["odd"] && "LP" in t["species"]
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
A.close!(app.jobs); close(server)
