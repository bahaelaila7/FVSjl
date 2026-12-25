# test_dbsql.jl — the database input commands StandSQL / TreeSQL (dbsqlite/dbsin.f options 11, 12) vs the strict FVS<v>_up: %token%
# substitution and its 1000-character limit (dbsprs.f), unknown tokens, queries without rows, %Stand_CN% after the stand row, and the
# GRINIT slope/aspect/elevation of a stand that has no stand row. Every FVS_* table (FVS_Cases: Stand_CN), cell for cell, and the
# exit status. Cases and generator: test/fixtures/dbsql/make_goldens.py. DBSQL_ONLY=<regex> picks cases.
using Test, FVSjl, SQLite, SHA

const _DQ_DIR = joinpath(@__DIR__, "..", "fixtures", "dbsql")
_dq_field(v) = v === missing ? "N" : v isa Float64 ? string(reinterpret(UInt64, v); base = 16, pad = 16) : string(v)
function _dq_hashes(path)
    out = Dict{String,String}()
    isfile(path) || return out
    d = SQLite.DB(path)
    for t in [String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table' and name like 'FVS_%'")]
        cols = t == "FVS_Cases" ? ["Stand_CN"] :
               [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
        io = IOBuffer()
        for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by rowid")
            println(io, join((_dq_field(getproperty(r, Symbol(c))) for c in cols), '|'))
        end
        out[t] = bytes2hex(sha256(take!(io)))
    end
    close(d)
    return out
end

@testset "StandSQL / TreeSQL vs FVS<v>_up" begin
    gold = Dict{String,Dict{String,String}}()
    for l in eachline(joinpath(_DQ_DIR, "tables.sha256"))
        c, t, h = String.(split(l)); get!(gold, c, Dict{String,String}())[t] = h
    end
    @test length(gold) == 65
    for c in sort(collect(keys(gold)))
        occursin(Regex(get(ENV, "DBSQL_ONLY", ".")), c) || continue
        v = String(split(c, '_')[2])
        mktempdir() do td
            cp(joinpath(_DQ_DIR, "$c.key"), joinpath(td, "s.key")); cp(joinpath(_DQ_DIR, "..", "tiered", v, "stands.db"), joinpath(td, "stands.db"))
            st = Ref(-1)
            cd(() -> FVSjl.run_keyfile("s.key"; variant = FVSjl.variant_from_code(uppercase(v)), status = st), td)
            got = _dq_hashes(joinpath(td, "out.db")); got["rc"] = string(st[])
            for t in sort(collect(union(keys(got), keys(gold[c]))))
                @test (c, t, get(got, t, "absent")) == (c, t, get(gold[c], t, "absent"))
            end
        end
    end
end
