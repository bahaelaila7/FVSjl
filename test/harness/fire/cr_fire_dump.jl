# cr_fire_dump.jl — the FFE fire tables of an FVSOut.db as text lines (shared by make_cr_simfire1.jl and
# test_cr_simfire1.jl so the golden and the jl side are rendered by one function). CaseID is dropped (a per-run UUID).
using SQLite, DBInterface

const CR_FIRE_TABLES = ("FVS_BurnReport", "FVS_Mortality", "FVS_Fuels", "FVS_PotFire")
# Emitted only when present (a case that asks for TREELIDB): per-record volumes incl. the merch-top heights Ht2TDCF/BF.
const CR_OPTIONAL_TABLES = ("FVS_TreeList",)

function cr_fire_dump(dbpath::AbstractString)::Vector{String}
    db = SQLite.DB(dbpath)
    out = String[]
    try
        have = Set(String(r.name) for r in DBInterface.execute(db, "SELECT name FROM sqlite_master WHERE type='table'"))
        for t in (CR_FIRE_TABLES..., CR_OPTIONAL_TABLES...)
            t in have || (t in CR_OPTIONAL_TABLES || push!(out, "$t\tABSENT"); continue)
            for r in DBInterface.execute(db, "SELECT * FROM $t ORDER BY rowid")
                vals = String[]
                for (k, v) in pairs(r)
                    k === :CaseID && continue
                    push!(vals, v === missing ? "NULL" : v isa AbstractFloat ? repr(Float64(v)) : string(v))
                end
                push!(out, t * "\t" * join(vals, "\t"))
            end
        end
    finally
        close(db)
    end
    return out
end
