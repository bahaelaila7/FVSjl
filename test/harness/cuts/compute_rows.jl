# compute_rows.jl — rows of an FVSOut.db table as text (CaseID dropped; floats as repr(Float64)), shared by the cuts
# fixture generators (make_cycle1_yardloss.jl, make_thinauto.jl) and their tests, so golden and jl side are rendered by
# one function.
using SQLite, DBInterface

function db_rows(dbpath::AbstractString, table::AbstractString)::Vector{String}
    db = SQLite.DB(dbpath)
    out = String[]
    try
        for r in DBInterface.execute(db, "SELECT * FROM $table ORDER BY rowid")
            push!(out, join((v === missing ? "NULL" : v isa AbstractFloat ? repr(Float64(v)) : string(v)
                             for (k, v) in pairs(r) if k !== :CaseID), "\t"))
        end
    finally
        close(db)
    end
    return out
end

compute_rows(dbpath::AbstractString) = db_rows(dbpath, "FVS_Compute")
