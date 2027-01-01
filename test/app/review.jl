# Tests of the web app, part 2: faults found by the review of 2026-12-30. Starts its own server; can run beside runtests.jl.   julia --project=app test/app/review.jl
using Test, FVSjlApp, HTTP, JSON, SQLite
const A = FVSjlApp
const APP_ROOT = mktempdir(); const app, server = A.open_app(; projects = APP_ROOT, port = 18525); const HOST = "127.0.0.1:$(app.port)"; const COOKIE = "fvsjl_key_$(app.port)=$(app.key)"
function ask(method, path; body = nothing, raw = nothing, head = [])
    r = HTTP.request(method, "http://$HOST$path", [["Cookie" => COOKIE, "X-FVSjl" => "app"]; head], raw === nothing ? (body === nothing ? UInt8[] : JSON.json(body)) : raw; status_exception = false); return r.status, r
end
api(m, p; kw...) = ((s, r) = ask(m, "/api$p"; kw...); s == 200 || error("$m $p: $s $(String(r.body))"); JSON.parse(String(r.body)))
code(m, p; kw...) = ask(m, "/api$p"; kw...)[1]
const P = "/p/" * api("GET", "/projects")[1]["id"]; const DIR = joinpath(APP_ROOT, basename(P))
wait_run(id) = (r = api("GET", "$P/plans/$id/run"); while r["state"] in ("waiting", "running"); sleep(0.05); r = api("GET", "$P/plans/$id/run"); end; r)
run_again(id) = (api("POST", "$P/plans/$id/run"; body = Dict()); wait_run(id); api("GET", "$P/plans/$id/outcome"))
plan(acts...; kw...) = merge(Dict{String,Any}("title" => "t", "variant" => "IE", "table" => "FVS_StandInit", "stands" => [Dict("id" => "BEAR_CREEK")], "time" => Dict("end" => 2065, "step" => 10), "seedlings" => false, "activities" => collect(acts)), Dict{String,Any}(string(k) => v for (k, v) in kw))
act(kind, values = Dict(); when = Dict("type" => "year", "year" => 2045), kw...) = merge(Dict{String,Any}("id" => kind, "kind" => kind, "values" => values, "when" => when), Dict{String,Any}(string(k) => v for (k, v) in kw))
new(p) = api("POST", "$P/plans"; body = p)["id"]
text(p) = api("POST", "$P/keywords"; body = p)["text"]
up(name, bytes) = api("POST", "$P/upload?name=" * HTTP.escapeuri(name); raw = Vector{UInt8}(bytes))
bring(u; kw...) = api("POST", "$P/import"; body = merge(Dict("kind" => u["kind"], "token" => u["token"], "file" => u["file"]), Dict(string(k) => v for (k, v) in kw)))
db(f) = (d = SQLite.DB(joinpath(DIR, "FVS_Data.db")); try f(d) finally close(d) end); count_(t, w = "1") = db(d -> A.one(d, "SELECT count(*) FROM $t WHERE $w"))
"A database file from tables: name => (columns, rows)."
function file_db(tables...)
    p = tempname() * ".db"; d = SQLite.DB(p); for (n, (c, rows)) in tables; A.exec(d, "CREATE TABLE $n (" * join(c, ", ") * ")"); for r in rows; A.exec(d, "INSERT INTO $n VALUES (" * join(fill("?", length(r)), ",") * ")", collect(Any, r)); end; end; close(d); return read(p)
end
stand(id; kw...) = api("POST", "$P/stand"; body = Dict("id" => nothing, "values" => merge(Dict{String,Any}("Stand_ID" => id, "Variant" => "IE", "Inv_Year" => 2025, "Num_Plots" => 1, "Basal_Area_Factor" => 0, "Inv_Plot_Size" => 1, "Brk_DBH" => 999), Dict{String,Any}(string(k) => v for (k, v) in kw))))
tree(id, n, d; kw...) = api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "add" => [merge(Dict{String,Any}("Stand_ID" => id, "Plot_ID" => 1, "Tree_ID" => 1, "Tree_Count" => n, "Species" => "DF", "DBH" => d), Dict{String,Any}(string(k) => v for (k, v) in kw))]))

@testset "web app, review" begin
@testset "cuts" begin
    # a formula longer than the 80 columns of a card
    for (k, v) in (("thin_even", Dict("measure" => "ba", "ba" => 20, "species" => ["DF"])), ("thin_even", Dict("measure" => "tpa", "tpa" => 60, "dmin" => 5)), ("thin_below", Dict("measure" => "share", "share" => 30, "dmin" => 5.5, "dmax" => 20.5)))
        p = plan(act(k, v)); @test all(l -> length(l) <= 80, split(text(p), '\n')); id = new(p); m = run_again(id)["plan"]["mean"]; @test any(r -> r["stage"] == 2, m)
    end
    id = new(plan(act("thin_even", Dict("measure" => "ba", "ba" => 20, "species" => ["DF"])))); run_again(id); z = [r for r in api("GET", "$P/plans/$id/sizes?width=2") if r["what"] == "cut"]; @test !isempty(z) && all(r -> r["species"] == "DF", z)
    # the metric regions: diameters in centimetres in PARMS( ) too, densities per acre
    stand("M"; Variant = "BC"); tree("M", 500, 20); m(v, k = "thin_below") = text(plan(act(k, v); variant = "BC", stands = [Dict("id" => "M")]))
    @test occursin(r"THINSDI +2045 +200\b", m(Dict("measure" => "sdi", "sdi" => 494.2))) && occursin(r"THINRDEN +2045 +35(\.0+\d*)?\b|THINRDEN +2045 +34\.99", m(Dict("measure" => "rd", "rd" => 35 * A._RD_METRIC)))
    t = replace(m(Dict("measure" => "share", "share" => 30, "dmin" => 25.4, "dmax" => 50.8, "hmin" => 3.048)), "&\n" => " "); @test occursin("PARMS(SPMCDBH(2,ALL,0,25.4,50.8)*0.7, 1, 25.4, 50.8, 3.048, 999)", t)
    @test occursin(r"PARMS\(BSDIMAX\*[\d.]+, 1, ALL, 25\.4, 50\.8, 1\)", replace(m(Dict("measure" => "maxsdi", "maxsdi" => 35, "dmin" => 25.4, "dmax" => 50.8)), "&\n" => " "))
    @test occursin(r"THINRDEN +2045 +27\.7", m(Dict("measure" => "rd", "rd" => 4))) && occursin(r"THINPT +2045 +20\b", text(plan(act("thin_points", Dict("metric" => "2", "leave" => 20)); variant = "BC", stands = [Dict("id" => "M")])))
    @test occursin("BBA/SQRT(BADBH) GT 5", text(plan(act("clearcut"; when = Dict("type" => "condition", "condition" => "rd", "values" => Dict("rd" => 5))); variant = "BC", stands = [Dict("id" => "M")])))
    @test !("BC" in only(a for a in api("GET", "/catalog")["activities"] if a["id"] == "money")["variants"])
    # what the plan asks for is what is left, in the metric units of the results (a share had no effect up to 0.4.3)
    for v in ("BC", "ON")
        sp = v == "BC" ? "FD" : "PR"; id = "C" * v; stand(id; Variant = v); for (n, d) in ((400, 12), (300, 20), (150, 30)); tree(id, n, d; Species = sp); end; stand(id * "A"; Variant = v, Age = 10); tree(id * "A", 400, 20; Species = sp); stand(id * "B"; Variant = v); tree(id * "B", 200, 40; Species = sp); tree(id * "B", 100, 50; Species = sp)
        cut(a, on = id) = (k = new(plan(a; variant = v, stands = [Dict("id" => on)])); [r for r in run_again(k)["plan"]["mean"] if r["stage"] in (1, 2)])
        left(k, v...) = (y = cut(act(k, Dict{String,Any}(v...))); length(y) == 2 ? (y[1], y[2]) : (error("$k $v: no cut"); nothing))
        for k in ("thin_below", "thin_above", "thin_even")
            b, a = left(k, "measure" => "share", "share" => 30); @test isapprox(a["ba"], 0.7b["ba"]; rtol = 0.01)
            b, a = left(k, "measure" => "ba", "ba" => 10); @test isapprox(a["ba"], 10; rtol = 0.01)
            b, a = left(k, "measure" => "tpa", "tpa" => 200); @test isapprox(a["tpa"], 200; rtol = 0.01)
            b, a = left(k, "measure" => "sdi", "sdi" => 300); @test isapprox(a["sdi"], 300; rtol = 0.02)
        end
        q = [left("thin_below", "measure" => "maxsdi", "maxsdi" => x)[2]["sdi"] for x in (10, 20)]; @test isapprox(q[1] / q[2], 0.5; rtol = 0.02) && q[2] > 100
        # only trees of 10 to 25 cm at the time of the cut: a share of these
        b, a = left("thin_below", "measure" => "share", "share" => 50, "dmin" => 10, "dmax" => 25); @test 0.5b["ba"] < a["ba"] < 0.98b["ba"]
        clear(t) = cut(act("clearcut"; when = Dict("type" => "condition", "condition" => "formula", "values" => Dict("text" => t))))
        y = clear("BBA GT 1"); @test length(y) >= 2 && y[2]["tpa"] < 0.1 * y[1]["tpa"]; @test isempty(clear("BBA GT 9999"))
        # the ready conditions, in the units of the results: the year of the first cut with a limit just below and just above the value of the stand
        k = new(plan(; variant = v, stands = [Dict("id" => id)])); z = [r for r in run_again(k)["plan"]["mean"] if r["stage"] == 0]; r1 = z[1]
        since(c, x...; on = id) = (y = cut(act("clearcut"; when = Dict("type" => "condition", "condition" => c, "values" => Dict{String,Any}(x...))), on); isempty(y) ? 0 : y[1]["year"])
        normal = 100 * r1["tpa"] / (25000 * 2.471 * (r1["qmd"] / 2.54 + 1)^-1.588)
        for (c, key, x, more) in (("crowded", "ba", r1["ba"], ()), ("sdi", "sdi", r1["sdi"], ("kind" => "BSDI",)), ("sdi", "sdi", r1["sdi"], ("kind" => "BSDI2",)), ("big", "d", r1["qmd"], ()), ("stocked", "share", normal, ("dir" => "GT",)), ("rd", "rd", r1["ba"] / sqrt(r1["qmd"]), ()))
            @test since(c, key => 0.85x, more...) == r1["year"]; @test since(c, key => 1.15x, more...) != r1["year"]
        end
        # "growth has passed its peak": the growth of the period before is below this share of the mean annual increment
        k = new(plan(; variant = v, stands = [Dict("id" => id * "A")])); z = [r for r in run_again(k)["plan"]["mean"] if r["stage"] == 0]; ratio = [(z[j-1]["growth"] - z[j-1]["mortality"]) / z[j]["mai"] for j in 2:length(z)-1]
        for s in (50, 75, 100, 125, 150, 200); j = findfirst(<(s / 100), ratio); @test since("mai", "share" => s; on = id * "A") == (j === nothing ? 0 : z[j+1]["year"]); end; @test minimum(ratio) < 2
        # a cut that brings less than the smallest worth doing is left out
        few = act("thin_below", Dict{String,Any}("measure" => "share", "share" => 30)); z = cut(few, id * "B"); got = Dict("ba" => z[1]["ba"] - z[2]["ba"], "total" => z[1]["cut_volume"], "merch" => z[1]["cut_merch"])
        worth(f, x) = (k = new(plan(act("cut_rules", Dict{String,Any}(f => x); when = Dict("type" => "year", "year" => 2025)), few; variant = v, stands = [Dict("id" => id * "B")])); any(r["stage"] == 1 for r in run_again(k)["plan"]["mean"]))
        for (f, x) in got; @test x > 0 && worth(f, 0.9x) && !worth(f, 1.1x); end
        @test occursin(r"MINHARV +2025 +7 +142\.9\d+ +5 +9\b", text(plan(act("cut_rules", Dict("ba" => 5, "total" => 9, "merch" => 7, "net" => 10); when = Dict("type" => "year", "year" => 2025)); variant = v, stands = [Dict("id" => id)])))      # net volume: cubic feet per acre
    end
    l = api("GET", "$P/stand?id=M")["look"]; @test l["ba"] ≈ 500 * 0.00007854 * 400 rtol = 0.001; @test l["step"] == 5 && l["classes"][1]["from"] == 20
    @test count("MISTPREF", text(plan(act("mistletoe_first", Dict("species" => ["DF", "WL"]))))) == 2 && count("SPROUT ", text(plan(act("sprouts", Dict("species" => ["AS", "PB"]))))) == 2
end
# the summary file of ON and BC, which has no sawlog columns, for runs without a database
let f = tempname(); write(f, "-999  1 TEST                       NONE  0.1E+01\n" * "2053  30    42   1   32  11  15 21.9     9     8     3     4     3     2     1   0   32  11  15 21.9      10    5     1     0.3 999 55\n")
    r = A.sum_file(f)[1]["rows"]; @test length(r) == 2 && [r[1][k] for k in ("volume", "merch", "saw", "board", "cut_tpa", "cut_volume", "cut_merch", "cut_board", "growth", "mortality", "mai")] == [9, 8, 0, 3, 4, 3, 2, 1, 5, 1, 0.3]
end
@testset "weights, data of a run" begin
    stand("W1"; Sam_Wt = 5); tree("W1", 20, 9); stand("W2"; Sam_Wt = 5); tree("W2", 200, 9)
    o = run_again(new(plan(; stands = [Dict("id" => "W1", "weight" => 2), Dict("id" => "W2", "weight" => 6)]))); @test [c["weight"] for c in o["plan"]["cases"]] == [2, 6]; @test o["plan"]["mean"][1]["tpa"] ≈ (2 * 20 + 6 * 200) / 8 rtol = 0.01; @test code("POST", "$P/keywords"; body = plan(; stands = [Dict("id" => "W1", "weight" => 0)])) == 400
    # trees that come while the plan runs
    id = new(plan(; stands = [Dict("id" => "W1", "copies" => 40)])); api("POST", "$P/plans/$id/run"; body = Dict()); sleep(0.2); tree("W1", 500, 9; Tree_ID = 2); wait_run(id); o = run_again(id); @test o["plan"]["mean"][1]["tpa"] ≈ o["untreated"]["mean"][1]["tpa"]
end
@testset "tables from files" begin
    s(ids...) = (["Stand_CN TEXT", "Stand_ID TEXT", "Variant TEXT", "Inv_Year INTEGER"], [(i, "N$i", "IE", 2020) for i in ids]); t(rows...) = (["Stand_CN TEXT", "StandPlot_CN TEXT", "Species TEXT", "Diameter REAL"], collect(rows))
    # a deleted row leaves trees behind; they must not be doubled
    f = file_db("FVS_StandInit_Cond" => s("7"), "FVS_TreeInit_Cond" => (["Stand_CN TEXT", "Species TEXT", "Diameter REAL"], [("7", "202", 9.0), ("7", "202", 8.0)])); u = up("c.db", f); @test bring(u)["stands"] == 1
    api("POST", "$P/table"; body = Dict("table" => "FVS_StandInit_Cond", "delete" => [1])); bring(up("c.db", f)); @test count_("FVS_TreeInit_Cond") == 2; @test bring(up("c.db", f))["skipped"] == 1 && count_("FVS_TreeInit_Cond") == 2
    # plots and their subplots
    plot = "FVS_StandInit_Plot" => s("100"); sub = "FVS_PlotInit_Plot" => (["Stand_CN TEXT", "StandPlot_CN TEXT", "StandPlot_ID TEXT", "Stand_ID TEXT", "Variant TEXT", "Inv_Year INTEGER"], [("100", "100_1", "A1", "A", "IE", 2020), ("100", "100_2", "A2", "A", "IE", 2020), ("200", "200_1", "B1", "B", "IE", 2020)])
    tt = "FVS_TreeInit_Plot" => t(("100", "100_1", "202", 9.0), ("100", "100_2", "202", 8.0), ("200", "200_1", "202", 7.0)); @test bring(up("p.db", file_db(plot, sub, tt)))["stands"] == 4; @test count_("FVS_TreeInit_Plot") == 3
    @test sort([x["name"] for x in api("GET", "$P/stands?table=FVS_PlotInit_Plot")["stands"]]) == ["A1", "A2", "B1"]                          # not the name of the plot, which its subplots share
    del(table, ids...) = api("POST", "$P/stands/delete"; body = Dict("table" => table, "ids" => collect(ids))); del("FVS_PlotInit_Plot", "100_1"); @test count_("FVS_TreeInit_Plot") == 3
    del("FVS_PlotInit_Plot", "200_1"); @test count_("FVS_TreeInit_Plot") == 2; del("FVS_StandInit_Plot", "100"); @test count_("FVS_TreeInit_Plot") == 1
    # single plots without the table of their stands
    @test bring(up("q.db", file_db("FVS_PlotInit" => (["StandPlot_ID TEXT", "Stand_ID TEXT", "Variant TEXT", "Inv_Year INTEGER"], [("Q_1", "Q", "IE", 2020)]), "FVS_TreeInit" => (["Stand_ID TEXT", "StandPlot_ID TEXT", "Species TEXT", "DBH REAL"], [("Q", "Q_1", "DF", 9.0)]))))["stands"] == 1; @test api("GET", "$P/stand?id=Q_1&table=FVS_PlotInit")["look"]["live"] == 1
    # rows without a name, names that occur twice
    r = bring(up("n.csv", "Stand_ID,Variant,Inv_Year\nZ,IE,2005\n,IE,2010\nZ,IE,2015\n")); @test (r["nameless"], r["doubled"]) == (1, 1); api("GET", "$P/stands?table=FVS_StandInit"); api("POST", "$P/stand"; body = Dict("id" => "Z", "values" => Dict("Slope" => 30)))
    @test db(d -> [x[1] for x in A.query(d, "SELECT Inv_Year FROM FVS_StandInit WHERE Stand_ID = 'Z' ORDER BY rowid")[2]]) == [2005, 2015]
    api("POST", "$P/table"; body = Dict("table" => "FVS_StandInit", "add" => [Dict("Variant" => "IE")])); @test !any(x -> x["name"] == "", api("GET", "$P/stands?table=FVS_StandInit")["stands"])
    # numbers of the FIA in Excel, other case of the columns, a year that is none
    x = A.xlsx_bytes(["FVS_StandInit_Cond" => (["STAND_CN", "STAND_ID", "VARIANT", "INV_YEAR"], [[232388261010854, "X1", "IE", 2020]]), "FVS_TreeInit_Cond" => (["STAND_CN", "SPECIES", "DIAMETER"], [[232388261010854, 202, 9.5]])]); @test bring(up("b.xlsx", x))["stands"] == 1
    @test api("GET", "$P/stand?id=232388261010854&table=FVS_StandInit_Cond")["look"]["live"] == 1; @test api("POST", "$P/stand"; body = Dict("id" => nothing, "values" => Dict("STAND_ID" => "UPPER", "VARIANT" => "IE", "INV_YEAR" => 2020)))["id"] == "UPPER"
    api("POST", "$P/table"; body = Dict("table" => "FVS_TreeInit", "add" => [Dict("STAND_ID" => "UPPER", "TREE_COUNT" => 1, "SPECIES" => "DF", "dbh" => 5)])); @test api("GET", "$P/stand?id=UPPER")["look"]["live"] == 1
    db(d -> A.exec(d, "UPDATE FVS_StandInit SET Inv_Year = 2010.5 WHERE Stand_ID = 'UPPER'")); @test code("POST", "$P/keywords"; body = plan(; stands = [Dict("id" => "UPPER")])) == 400
    # a file of several stands: all or none; text of Excel; a zip with a plan and its trees; two maps of one name
    n = count_("FVS_StandInit"); u = up("m.csv", "stand,species,dbh\nA1,DF,9\nO'Brien,DF,8\n"); @test code("POST", "$P/import"; body = Dict("kind" => "trees", "token" => u["token"], "file" => u["file"], "stand" => Dict("Variant" => "IE", "Inv_Year" => 2020))) == 400; @test count_("FVS_StandInit") == n
    w = reinterpret(UInt8, transcode(UInt16, "\ufeffspecies\tdbh\nDF\t9\n")); @test up("u.txt", w)["count"] == 1; @test code("POST", "$P/upload?name=x.csv"; raw = UInt8[1, 0, 2, 0]) == 415; @test code("POST", "$P/upload?name=x.geojson"; raw = Vector{UInt8}("{")) == 400
    z = up("z.zip", A.zip_bytes(["run.key" => Vector{UInt8}("STDIDENT\nA\nTREEDATA\nPROCESS\nSTOP\n"), "run.tre" => rand(UInt8('0'):UInt8('9'), 5000)])); @test z["kind"] == "keywords" && z["trees_file"] == "run.tre"
    g = """{"type":"FeatureCollection","features":[]}"""; for _ in 1:2; u = up("a.geojson", g); api("POST", "$P/import"; body = Dict("kind" => "map", "token" => u["token"], "name" => u["name"], "field" => "")); end; @test length(readdir(joinpath(DIR, "map"))) == 2
end
@testset "another name" begin
    stand("OLD"); tree("OLD", 20, 9); id = new(plan(act("clearcut"; to = "stand:OLD"); stands = [Dict("id" => "OLD")])); api("POST", "$P/stand"; body = Dict("id" => "OLD", "values" => Dict("Stand_ID" => "NEW"))); j = api("GET", "$P/plans/$id"); @test j["stands"][1]["id"] == "NEW" && j["activities"][1]["to"] == "stand:NEW"
end
@testset "what reaches out" begin
    r(t) = [x["keyword"] for x in A.inspect(t)["reaches"]]; @test r("COMMENT\nIf this stand is dense\nEND\nADDTREES\ntouch x\n") == ["ADDTREES"] && r("TREEFMT\n(A)\nIF\nADDTREES\ntouch x\n") == ["ADDTREES"] && r(" MGMTID\nADDTREES\nx\n") == ["ADDTREES"]
    @test isempty(r("STDIDENT\nOPEN forest\nDSNIN\n../../FVS_Data.db\nSTANDSQL\nSELECT 1\nENDSQL\n")) && r("IF\nDSNIN\n/etc/x\n") == ["DSNIN"] && r("COMMENT\nSTANDSQL\nATTACH 'x'\nENDSQL\nEND\n") == ["STANDSQL"]
    k = "ADDTREES\ntouch x\n" * text(plan()); id = new(Dict("title" => "a", "mode" => "keywords", "keywords" => k, "variant" => "IE", "stands" => [])); f = joinpath(DIR, "plans", id, "plan.json"); j = JSON.parsefile(f); j["agreed"] = string(hash(k); base = 16); write(f, JSON.json(j))
    q = A.restore_project(app, A.save_project(DIR)); @test !haskey(JSON.parsefile(joinpath(APP_ROOT, q, "plans", id, "plan.json")), "agreed"); @test code("POST", "/p/$q/plans/$id/run"; body = Dict()) == 409; rm(joinpath(DIR, "plans", id); recursive = true)
end
@testset "the app goes on" begin
    # a damaged project, two pages with two projects, a file while a long run goes on
    mkpath(joinpath(APP_ROOT, "bad")); write(joinpath(APP_ROOT, "bad", "project.json"), ""); mkpath(joinpath(APP_ROOT, "bad2")); write(joinpath(APP_ROOT, "bad2", "project.json"), "{}"); write(joinpath(APP_ROOT, "bad2", "FVS_Data.db"), "no database, only text that is long enough to be read as one" ^ 20); l = api("GET", "/projects"); @test count(x -> get(x, "broken", false), l) == 2 && length(l) >= 3
    @test A.reading_id("/a", "project") != A.reading_id("/b", "project"); @test code("GET", "/projects") == 200 && ask("GET", "/api/projects"; head = ["Host" => "127.0.0.1:9000"])[1] == 200 && ask("GET", "/api/projects"; head = ["Host" => "evil.example:18525"])[1] == 403 && ask("GET", "/api/projects"; head = ["Origin" => "http://127.0.0.1:3000"])[1] == 403
    id = new(plan(; stands = [Dict("id" => "BEAR_CREEK", "copies" => 100)], time = Dict("end" => 2325, "step" => 10))); api("POST", "$P/plans/$id/run"; body = Dict()); sleep(0.3); f = Threads.@spawn up("t.tre", read(joinpath(A.ROOT, "examples", "western_ie", "western_ie.tre"))); sleep(0.5); t = @elapsed api("GET", "/species/WC"); d = @elapsed api("DELETE", "$P/plans/$id/run"); @test t < 5 && d < 5; @test fetch(f)["kind"] == "trees"
end
@testset "replace all" begin
    r = bring(up("r.db", file_db("FVS_StandInit_Cond" => (["Stand_CN TEXT", "Stand_ID TEXT", "Variant TEXT", "Inv_Year INTEGER"], [("1", "ONLY", "IE", 2020)]))); replace = true); @test r["stands"] == 1 && count_("FVS_StandInit") == 0 && count_("FVS_TreeInit") == 0 && [x["name"] for x in api("GET", "$P/stands")["stands"]] == ["ONLY"]
end
end
A.close!(app.jobs); A.close!(app.converter); A.close!(app.reader); close(server)
