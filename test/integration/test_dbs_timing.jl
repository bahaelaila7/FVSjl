# DBS per-table write timing vs the strict live oracles (FVSsn_up, FVSie_up). FVS appends each DSNOUT row when its DBS
# routine is CALLed, so a dated SQLOUT sees exactly the rows written before its EVTSTV pass (phase 1 grincr.f:270, phase 2
# grincr.f:367, FMMAIN's EVTSTV(IYR) fmmain.f:220); FVSjl writes each table at the same call point (dbs_write!,
# io/dbs_output.jl). Goldens: test/fixtures/dbs_timing/make_goldens.py (cases and snapshot scheme documented there).
using Test, FVSjl, SQLite

const _DT_DIR = joinpath(@__DIR__, "..", "fixtures", "dbs_timing")
const _DT_CASES = [("sn_timing", "sn", FVSjl.Southern()), ("ie_timing", "ie", FVSjl.InlandEmpire()), ("sn_pct", "sn", FVSjl.Southern())]

# make_goldens.py `dump`: every z_* snapshot table, its rows '|'-joined (NULL as "NULL"), sorted, ' ; '-joined
function _dt_dump(path)
    db = SQLite.DB(path)
    out = String[]
    try
        names = [String(r.name) for r in SQLite.DBInterface.execute(db,
                 "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'z\\_%' ESCAPE '\\' ORDER BY name")]
        for n in names
            rows = String[]
            for r in SQLite.DBInterface.execute(db, "SELECT * FROM $n")
                push!(rows, join((x === missing ? "NULL" : string(x) for x in r), '|'))
            end
            push!(out, n * "\t" * join(sort!(rows), " ; "))
        end
    finally
        close(db)
    end
    return out
end

@testset "DBS write timing (dated SQLOUT snapshots) vs FVS*_up" begin
    for (case, v, variant) in _DT_CASES
        gold = readlines(joinpath(_DT_DIR, "$case.snap"))
        d = mktempdir()
        cp(joinpath(_DT_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
        key = joinpath(d, "$case.key")
        write(key, replace(read(joinpath(_DT_DIR, "$case.key.in"), String), "@DB@" => "stands.db", "@OUT@" => "out.db"))
        FVSjl._PRSSQL_RVAL[] = 12345f0      # a previous run's stale RVAL: run_keyfile starts a fresh FVS process (RVAL 0)
        cd(() -> FVSjl.run_keyfile(key; variant = variant), d)
        got = _dt_dump(joinpath(d, "out.db"))
        @test length(got) == length(gold)
        gd = Dict(split(l, '\t'; limit = 2)[1] => l for l in gold)
        jd = Dict(split(l, '\t'; limit = 2)[1] => l for l in got)
        for n in sort!(collect(union(keys(gd), keys(jd))))
            @test (case, get(jd, n, "$n\t<absent>")) == (case, get(gd, n, "$n\t<absent>"))
        end
        rm(d; recursive = true, force = true)
    end
end
