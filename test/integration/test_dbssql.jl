# DBS user SQL — SQLIN / SQLOUT (dbsqlite/dbsin.f options 16 / 3, DBSIN_GETCMD, DBSEXECSQL, DBSPRSSQL, dbsevm.f activities
# 101 / 102) vs the strict FVSsn_up oracle. Goldens: test/fixtures/dbssql/make_goldens.py (cases documented there).
using Test, FVSjl, SQLite, SHA

const _DS_DIR = joinpath(@__DIR__, "..", "fixtures", "dbssql")
const _DS_TABLES = [("FVS_Compute", "Year"), ("UserT", "S"), ("FVS_Summary", "Year")]

_ds_field(x) = x === missing ? "N" : x isa AbstractFloat ? bytes2hex(reinterpret(UInt8, [hton(Float64(x))])) : string(x)
function _ds_hash(db, tbl, order)
    cl = [String(r.name) for r in SQLite.DBInterface.execute(db, "pragma table_info($tbl)") if r.name != "CaseID"]
    isempty(cl) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(db, "select $(join(cl, ',')) from $tbl order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_ds_field(getproperty(r, Symbol(c))) for c in cl), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _DS_GOLD = Dict{Tuple{String,String},String}()
const _DS_CASES = String[]
for l in eachline(joinpath(_DS_DIR, "tables.sha256"))
    c, t, h = split(l)
    _DS_GOLD[(String(c), String(t))] = String(h)
    String(c) in _DS_CASES || push!(_DS_CASES, String(c))
end

@testset "DBS SQLIN/SQLOUT vs FVSsn_up" begin
    @test length(_DS_CASES) == 2
    for c in _DS_CASES
        d = mktempdir()
        cp(joinpath(_DS_DIR, "..", "tiered", "sn", "stands.db"), joinpath(d, "stands.db"))
        out = joinpath(d, "$c.out.db"); key = joinpath(d, "$c.key")
        write(key, replace(read(joinpath(_DS_DIR, "$c.key.in"), String), "@DB@" => "stands.db", "@OUT@" => out))
        cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.Southern()), d)
        db = SQLite.DB(out)
        for (t, o) in _DS_TABLES
            @test (c, t, _ds_hash(db, t, o)) == (c, t, _DS_GOLD[(c, t)])
        end
    end
end
