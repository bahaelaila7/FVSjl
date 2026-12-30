# Compile what the first visit needs, so that the page answers at once. Only when Julia builds the package.
function first_visit(root)
    app = App(realpath(root), ReentrantLock(), Jobs(1), 0, "k"^32, Dict{String,Any}(), Jobs(1; least = 0), Jobs(1; script = "reader.jl", least = 0), root); id = sample_project(app); app.port = 1; answers = Int[]
    ask_(method, target, body = nothing) = begin
        h = ["Host" => "127.0.0.1:1", "Cookie" => "fvsjl_key_1=" * app.key, "X-FVSjl" => "app", "Content-Type" => "application/json"]
        r = handle(app, HTTP.Request(method, target, h, body === nothing ? UInt8[] : Vector{UInt8}(JSON.json(body)))); push!(answers, r.status); r
    end
    p = "/api/p/$id"; plan = first(plan_list(joinpath(app.root, id)))["id"]; pd = joinpath(app.root, id, "plans", plan)
    for t in ("/", "/style.css", "/api/catalog", "/api/glossary", "/api/keywords", "/api/projects", "/api/species/IE", "/api/guide", "/api/guidepage?path=GLOSSARY.md", p, "$p/plans", "$p/plans/$plan", "$p/stands?limit=60", "$p/stand?id=BEAR_CREEK",
        "$p/stand/sketch.svg?id=BEAR_CREEK", "$p/tables", "$p/table?name=FVS_StandInit&q=a", "$p/maps", "$p/library/charts", "$p/backup"); ask_("GET", t); end
    j = load_plan(joinpath(app.root, id), plan); ask_("PUT", "$p/plans/$plan", j); ask_("POST", "$p/keywords", j); ask_("POST", "$p/plans", Dict("title" => "x", "stands" => [])); ask_("POST", "$p/stand", Dict("id" => "BEAR_CREEK", "values" => Dict("Age" => "46")))
    ask_("POST", "$p/table", Dict("table" => "FVS_TreeInit", "set" => [Dict("row" => 1, "column" => "DBH", "value" => "5")])); ask_("POST", "$p/upload?name=t.csv", "x"); r = ask_("POST", "/api/xlsx", Dict("name" => "x", "sheets" => [Dict("name" => "a", "columns" => ["b"], "rows" => [[1.5]])])); read_xlsx(r.body)
    try take_file(app, joinpath(app.root, id), "t.csv", Vector{UInt8}("species,dbh\nDF,5\n")) catch e; e isa Problem || rethrow() end
    let d = joinpath(app.root, id), q = Dict("path" => data_db(d), "table" => "FVS_StandInit", "out" => joinpath(d, "chosen.db"), "filter" => "{\"variant\":\"IE\",\"names\":[],\"limit\":2}", "ask" => "{\"box\":[0,0,1,1],\"cell\":0.01,\"area\":[[0,0],[1,0],[1,1],[0,1]]}"), tell = (_, _) -> nothing
        for op in ("look", "list", "fit", "page", "map", "area", "copy"); read_job(merge(q, Dict("op" => op)), tell); end; read_job(merge(q, Dict("op" => "copy", "all" => "yes")), tell); bring_data(d, q["out"]); LISTED[] = nothing; ask_("GET", "/api/files")
    end
    db = SQLite.DB(joinpath(pd, "FVSOut.db"))                                  # results as a run leaves them
    for q in ("CREATE TABLE FVS_Cases (CaseID, StandID, MgmtID, SamplingWt, Variant, RunTitle, Groups)", "INSERT INTO FVS_Cases VALUES ('c', 'BEAR_CREEK', 'A', 1.0, 'IE', 't', '')", "CREATE TABLE FVS_Summary2 (CaseID, StandID, Year INTEGER, RmvCode INTEGER, Age INTEGER, Tpa REAL, BA REAL, SDI REAL, TCuFt REAL)",
        "INSERT INTO FVS_Summary2 VALUES ('c', 'BEAR_CREEK', 2025, 0, 45, 250.0, 77.0, 158.0, 1956.0)", "CREATE TABLE FVS_Carbon (CaseID, Year INTEGER, Total_Stand_Carbon REAL)", "INSERT INTO FVS_Carbon VALUES ('c', 2025, 30.0)",
        "CREATE TABLE FVS_TreeList (CaseID, StandID, Year INTEGER, SpeciesFVS, TPA REAL, MortPA REAL, DBH REAL, TCuFt REAL, MCuFt REAL, BdFt REAL)", "INSERT INTO FVS_TreeList VALUES ('c', 'BEAR_CREEK', 2025, 'DF', 5.0, 0.1, 8.0, 10.0, 9.0, 40.0)"); exec(db, q); end
    close(db); cp(joinpath(APP, "samples", "picture.svs"), joinpath(pd, "run_001.svs")); write(joinpath(pd, "run_index.svs"), "\"Stand=BEAR_CREEK Year=2025 Inventory conditions\" \"run_001.svs\"\n"); write(joinpath(pd, "run.out"), "report\n"); put_json(joinpath(pd, "status.json"), Dict("state" => "done"))
    for t in ("outcome", "picture.svg?file=run_001.svs&plain=1&top=80", "scene?file=run_001.svs", "tables", "sizes?width=2", "report", "files", "zip", "run"); ask_("GET", "$p/plans/$plan/$t"); end
    ask_("POST", "$p/rows", Dict("sources" => [Dict("label" => "a", "plan" => plan)], "table" => "FVS_Summary2", "filters" => Dict("Year" => ["2025"]))); return answers
end
PrecompileTools.@compile_workload begin
    try mktempdir(first_visit) catch e; @debug "the app is not compiled in advance" exception = e end
end
