# test_east_ulp.jl — eastern REAL*4 evaluation-order / libm 1-ULP cases vs FVS{cs,ne}_up, every output table hashed + .sum.
#  * vstrp/essprt.f `PREM = PREM * 1. / (1. + EXP(...))` (CS ISSP 52 :205, NE ISSP 81 :472) is (PREM*1.)/(1.+EXP) left to
#    right; jl had PREM*(1/(1+EXP)) — stump-sprout PROB (esuckr.f:284). cs_bj52_fire (FFE kills blackjack oak),
#    ne_mg81_thin (THINDBH magnolia; stand copied from the FIA DB).
#  * cs/regent.f:366, ne/regent.f:365 `SQRT((D*BARK)**2.0+DDS)`: a REAL exponent at -O0 is a powf call, jl had (D*BARK)^2
#    = D*D — the small-tree DGSM blend. cs_regent_powf, ne_regent_powf (FIA DB copy, 10 cycles).
#  * tt/regent.f:1046 (UTVAR/CIVAR small-tree DG) the same powf — tt_regent_powf (planted PM/PP/BI/MM/NC/OH, 8 cycles;
#    the (D*BARK)*(D*BARK) form was 5 TreeList cells off).
# Fixtures + generator: test/fixtures/eastulp/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _EA_DIR = joinpath(@__DIR__, "..", "fixtures", "eastulp")
const _EA_VAR = Dict("cs" => FVSjl.CentralStates(), "ne" => FVSjl.Northeast(), "tt" => FVSjl.Teton())
_ea_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20|21)\d\d[ -]", l)]
_ea_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ea_field(v::Integer) = string(v)
_ea_field(v::AbstractString) = String(v)
_ea_field(::Missing) = "N"
function _ea_hash(d, t)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($t)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $t order by $(join(cols, ','))")
        SHA.update!(ctx, Vector{UInt8}(join((_ea_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end
const _EA_GOLD = [Tuple(String.(split(l))) for l in eachline(joinpath(_EA_DIR, "tables.sha256")) if !isempty(strip(l))]
const _EA_DB = Dict(String(a) => String(b) for (a, b) in (split(l) for l in eachline(joinpath(_EA_DIR, "dbsrc.txt")) if !isempty(strip(l))))

@test length(_EA_DB) == 5
@testset "eastern 1-ULP vs live: $c" for c in sort(collect(keys(_EA_DB)))
    v = String(split(c, '_')[1])
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", _EA_DB[c]), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_EA_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _EA_VAR[v])
    gold = _ea_rows(read(joinpath(_EA_DIR, "$c.sum.save"), String))
    ncyc = parse(Float64, match(r"NUMCYCLE\s+(\S+)", read(joinpath(_EA_DIR, "$c.key.in"), String))[1])
    @test length(gold) == Int(ncyc) + 1
    @test _ea_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (cc, t, h) in _EA_GOLD
        cc == c || continue
        @test (t, _ea_hash(dbo, t)) == (t, h)
    end
    SQLite.close(dbo)
end
