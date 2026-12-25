# Shared row formatter for the ECON goldens and test_econ_logs.jl: every FVS_EconSummary and FVS_EconHarvestValue
# column except CaseID/StandID, one "S|…" / "H|…" line per row in table order.
using SQLite, DBInterface
const _ECON_GOLDEN_QS = (
    "S" => "select Year,Period,Pretend_Harvest,Undiscounted_Cost,Undiscounted_Revenue,Discounted_Cost,Discounted_Revenue,PNV,IRR,BC_Ratio,RRR,SEV,Value_of_Forest,Value_of_Trees,Mrch_Cubic_Volume,Mrch_BoardFoot_Volume,Discount_Rate,Given_SEV from FVS_EconSummary",
    "H" => "select Year,SpeciesFVS,SpeciesPLANTS,SpeciesFIA,Min_DIB,Max_DIB,Min_DBH,Max_DBH,TPA_Removed,TPA_Value,Tons_Per_Acre,Ft3_Removed,Ft3_Value,Board_Ft_Removed,Board_Ft_Value,Total_Value from FVS_EconHarvestValue")
# `dir`/`case`: the run directory; <case>.db is the DSNOUT target, FVSOut.db when an earlier ERRGRO opened the DBS case and
# DSNOUT was refused (FVS16; e.g. ie/ca505 — oracle and jl both fall back).
econ_golden_rows(dir::AbstractString, case::AbstractString) =
    econ_golden_rows(isfile(joinpath(dir, "$case.db")) ? joinpath(dir, "$case.db") : joinpath(dir, "FVSOut.db"))
function econ_golden_rows(dbpath::AbstractString)
    out = String[]
    isfile(dbpath) || return ["<no database>"]
    db = SQLite.DB(dbpath)
    try
        for (tag, q) in _ECON_GOLDEN_QS
            tbl = split(q)[end]
            isempty(DBInterface.execute(db, "select name from sqlite_master where type='table' and name='$tbl'") |> collect) && continue
            for r in DBInterface.execute(db, q)
                push!(out, tag * "|" * join(string.(values(r)), "|"))
            end
        end
    finally
        SQLite.close(db)
    end
    return out
end
