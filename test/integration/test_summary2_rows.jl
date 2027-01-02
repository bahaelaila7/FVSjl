# test_summary2_rows.jl — FVS_Summary2 within FVSjl: a row belongs to its year. No values of FVS: those of the corrected FVS are the cases S2-* of test/fixtures/sweep_trial.
#  - the last row of a run = the row of the same year of a run with one cycle more (fvs_last_row_sdimax.patch, metric_summary2_last_row.patch);
#  - forest type, size and stocking class = those of FVS_Summary (summary2_size_stocking_class.patch).

using Test, FVSjl, SQLite

const _S2_DIR = joinpath(@__DIR__, "..", "fixtures", "sweep_trial")
"The rows of `table` (several names: the first there is) of a run of `key`, by year and removal code."
function _s2_rows(v, key, table)
    mktempdir() do d
        write(joinpath(d, "stands.db"), read(`gzip -dc $(joinpath(_S2_DIR, "stands.db.gz"))`)); write(joinpath(d, "s.key"), key)
        cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(v)); stdout = devnull), d)
        db = SQLite.DB(joinpath(d, "out.db")); names = [r[1] for r in SQLite.DBInterface.execute(db, "select name from sqlite_master where type='table'")]
        t = only(filter(x -> occursin(table, x), names)); out = Dict{Tuple{Int,Int},Dict{Symbol,Any}}()
        for r in SQLite.DBInterface.execute(db, "select * from $t")
            x = Dict{Symbol,Any}(k => r[k] for k in propertynames(r) if k ∉ (:CaseID, :StandID)); out[(x[:Year], get(x, :RmvCode, 0))] = x
        end
        close(db); return out
    end
end

@testset "the rows of FVS_Summary2 belong to their years" begin
    for c in ("S2-IE-1", "S2-IE-2", "S2-SN-1", "S2-BC-1", "S2-ON-1")
        v = String(split(c, '-')[2]); key = read(joinpath(_S2_DIR, "$c.key.in"), String)
        n = parse(Int, match(r"^NUMCYCLE +(\d+)"m, key)[1]); cycles(k) = replace(key, r"^NUMCYCLE.*$"m => "NUMCYCLE  " * lpad("$k.0", 10))
        a = _s2_rows(v, key, r"^FVS_Summary2"); b = _s2_rows(v, cycles(n + 1), r"^FVS_Summary2"); last = maximum(first, keys(a))
        for k in keys(a[(last, 0)]); k in (:PrdLen, :Acc, :Mort) || @test a[(last, 0)][k] == b[(last, 0)][k]; end
        @test a[(last, 0)][:Acc] == 0 && a[(last, 0)][:Mort] == 0
        one = _s2_rows(v, replace(key, r"^SUMMARY +2"m => "SUMMARY            1"), r"^FVS_Summary(_East|_Metric|_East_Metric)?$")
        for ((y, _), r) in b, k in (:ForTyp, :SizeCls, :StkCls); haskey(one, (y, 0)) && @test r[k] == one[(y, 0)][k]; end
    end
end
