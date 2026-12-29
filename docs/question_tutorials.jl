# question_tutorials.jl — tables and charts of the tutorials on economics, climate, root disease, own inventories and FIA stands. Part of build_tutorials.jl.
module ExportTool; include(joinpath(@__DIR__, "..", "bin", "fvsjl-fia-export.jl")); end

const FIA = "fia_sample.db"                                        # 40 stands of Shoshone County, Idaho, from the public FIA database
named(rest) = [(p = split(x, '='; limit = 2); String(strip(p[1])) => String(strip(p[2]))) for x in rest]
dollars(x) = x === missing ? "" : replace(comma(string(round(Int, x))), "-" => "−")
function question_block(kind, name, rest)
    if kind == "econ"                                              # one line for each run: the last line of its FVS_EconSummary
        r = map(named([name; rest])) do (n, label)
            db = SQLite.DB(joinpath(run_stand(n).dir, "FVSOut.db"))
            e = NamedTuple(first(DBInterface.execute(db, "SELECT * FROM FVS_EconSummary ORDER BY Year DESC LIMIT 1"))); SQLite.close(db)
            row([label, dollars(e.Undiscounted_Cost), dollars(e.Undiscounted_Revenue), dollars(e.PNV), @sprintf("%.1f %%", e.IRR), dollars(e.SEV)])
        end
        return join([row(["Plan", "Costs", "Income", "PNV", "IRR", "SEV"]); row(["---"; fill("--:", 5)]); r], "\n")
    elseif kind == "runs"                                          # name: the year; rest: run = label
        cols = ["Tpa", "BA", "QMD", "TCuFt"]
        r = [(x = only(filter(x -> x["Year"] == name, run_stand(n).rows)); row([label; [comma(x[c]) for c in cols]])) for (n, label) in named(rest)]
        return join([row(["In $name"; [COLS[c] for c in cols]]); row(["---"; fill("--:", 4)]); r], "\n")
    elseif kind == "county"
        d = mktempdir(); ids = String[]; db = SQLite.DB(joinpath(FILES, FIA)); foreach(r -> push!(ids, string(r.STAND_CN)), DBInterface.execute(db, "SELECT STAND_CN FROM FVS_STANDINIT_COND")); SQLite.close(db)
        redirect_stdio(() -> ExportTool.main([joinpath(FILES, FIA), join(ids, ","), d, "--format", "yaml"]); stdout = devnull, stderr = devnull)
        m = Module(); Core.eval(m, :(const ARGS = $([joinpath(FILES, FIA), d]))); out = joinpath(d, "printed")
        open(io -> redirect_stdout(() -> Base.include(m, joinpath(FILES, name)), io), out, "w")
        return "```text\n" * strip(read(out, String)) * "\n```"
    end
    return land_block(kind, name, rest)
end
const QUESTION_CHARTS = [
    ("pine_qmd", "Average diameter of the pines", "inches at breast height", "QMD", ["pine50" => "not thinned", "pine_thinned" => "thinned twice"], "ATQMD"),
    ("climate_volume", "Wood in the stand", "cubic feet per acre", "TCuFt", ["grow" => "climate unchanged", "climate" => "climate changes", "climate_plant" => "changes, replanted"], nothing),
    ("disease_volume", "Wood after replanting in 2036", "cubic feet per acre", "TCuFt", ["healthy_fir" => "fir, healthy site", "disease_fir" => "fir, infected site", "disease_larch" => "larch, infected site"], nothing)]
