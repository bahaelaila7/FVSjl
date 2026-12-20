# Shared by test_kwgap.jl and the golden generator: a text dump of every table of an FVS output DB, minus the
# run-identity columns (UUID CaseID, timestamps, keyword-file name, version strings). Values are written with `repr`
# so REALs keep every bit; rows keep the DB's own order.
const KWGAP_SKIP_COLS = Set(["CaseID", "RunDateTime", "KeywordFile", "RunTitle", "MgmtID", "SamplingWt", "Version", "RV"])

function kwgap_dump_tables(db::AbstractString)
    d = SQLite.DB(db)
    io = IOBuffer()
    try
        tabs = sort([String(r[1]) for r in DBInterface.execute(d, "SELECT name FROM sqlite_master WHERE type='table'")])
        for t in tabs
            cur = DBInterface.execute(d, "SELECT * FROM \"$t\"")
            names = [String(n) for n in cur.names]
            keep = [i for (i, n) in enumerate(names) if !(n in KWGAP_SKIP_COLS)]
            println(io, "## ", t)
            println(io, join(names[keep], '\t'))
            for r in cur
                println(io, join((repr(r[i]) for i in keep), '\t'))
            end
        end
    finally
        SQLite.close(d)
    end
    return String(take!(io))
end
