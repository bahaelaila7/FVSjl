# julia mkgold.jl <oracle.db> <out.csv> — FVS_TreeList + FVS_CutList volume golden from an ORACLE database only.
# Columns: Table,Case (1-based stand order in FVS_Cases),Year,TreeId,TreeIndex,Ht,TCuFt,BdFt. Under ORGVOLS the oracle
# has MCuFt == TCuFt, SCuFt == 0 and Ht2TDCF == Ht2TDBF == 0 on every record: asserted here, re-asserted by the test.
# REAL values are written as the shortest Float32 text (the DB holds a REAL*4 widened to double, so this is exact).
using SQLite, DBInterface
db = SQLite.DB(ARGS[1])
tabs = Set(r.name for r in DBInterface.execute(db, "select name from sqlite_master where type='table'"))
cases = [String(r.CaseID) for r in DBInterface.execute(db, "select CaseID from FVS_Cases order by rowid")]
cidx = Dict(c => k for (k, c) in enumerate(cases))
f32(x) = x === missing ? "" : string(Float32(x))
open(ARGS[2], "w") do io
    println(io, "Table,Case,Year,TreeId,TreeIndex,Ht,TCuFt,BdFt")
    for tb in ("FVS_TreeList", "FVS_CutList")
        tb in tabs || continue
        rows = [NamedTuple(r) for r in DBInterface.execute(db, "select CaseID,Year,TreeId,TreeIndex,Ht,TCuFt,MCuFt,SCuFt,BdFt,Ht2TDCF,Ht2TDBF from $tb")]
        sort!(rows, by = r -> (cidx[String(r.CaseID)], r.Year, r.TreeIndex))
        for r in rows
            @assert r.MCuFt == r.TCuFt && r.SCuFt == 0 && r.Ht2TDCF == 0 && r.Ht2TDBF == 0
            println(io, join((tb == "FVS_TreeList" ? "T" : "C", cidx[String(r.CaseID)], r.Year, r.TreeId, r.TreeIndex,
                              f32(r.Ht), f32(r.TCuFt), f32(r.BdFt)), ","))
        end
    end
end
