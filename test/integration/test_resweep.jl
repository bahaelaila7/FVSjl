# test_resweep.jl — the stands that still differed from live, or that live cannot finish, when every problem stand of the
# earlier FIA sweeps was rerun on 2026-12-25, plus GROWTH/TIMEINT periods other than the model's own. Every output table and
# the .sum are compared cell for cell. Cases, reasons and generator: test/fixtures/resweep/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _RS_DIR = joinpath(@__DIR__, "..", "fixtures", "resweep")
_rs_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_rs_field(v) = v === missing ? "N" : string(v)
_rs_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
function _rs_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX(); n = 0
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by rowid")
        SHA.update!(ctx, Vector{UInt8}(join((_rs_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n")); n += 1
    end
    return "$n $(bytes2hex(SHA.digest!(ctx)))"
end

const _RS_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_RS_DIR, "tables.sha256"))
    c, t, n, h = split(l)
    push!(get!(_RS_GOLD, String(c), Pair{String,String}[]), String(t) => "$n $h")
end
@test length(_RS_GOLD) == 25
@testset "problem stands vs live: $c" for c in sort(collect(keys(_RS_GOLD)))
    v = String(split(c, '_')[1]); d = mktempdir(); key = joinpath(d, "c.key"); out = joinpath(d, "out.db")
    txt = read(joinpath(_RS_DIR, "$c.key.in"), String); cn = split(txt, "\n")[2]
    own = SQLite.DB(joinpath(_RS_DIR, "stands.db"))
    has = !isempty([1 for _ in SQLite.DBInterface.execute(own, "select 1 from FVS_STANDINIT_COND where STAND_CN='$cn'")]); SQLite.close(own)
    cp(has ? joinpath(_RS_DIR, "stands.db") : joinpath(_RS_DIR, "..", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    write(key, replace(txt, "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code(uppercase(v)))
    @test _rs_rows(sum_jl) == _rs_rows(read(joinpath(_RS_DIR, "$c.sum.save"), String))
    dbo = SQLite.DB(out)
    for (t, h) in _RS_GOLD[c]
        @test (t, _rs_hash(dbo, t)) == (t, h)
    end
    SQLite.close(dbo)
end
