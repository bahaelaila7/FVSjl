# test_fm140.jl — the Van Wagner scorch-height singularity SCH = 63/(140−T)·… (fire/vbase/fmburn.f:471/579,
# canada/fire/bc/fmburn.f:490/599, fire/vbase/fmpofl.f:162/190, metric/fire/vbase/fmpofl.f:198/233) and the FMKILL
# sprout age it exposed (fmkill.f:60-64), end to end vs live FVS on one IE and one BC tiered stand.
#
# Stock FVS divides by zero at T = 140 °F (SIGFPE on the strict build): SIMFIRE truncates the temperature
# (ATEMP = INT(PRMS(3))), so 140.x °F — BC 60.0 / 60.1 °C — trap; POTFTEMP is not truncated, so only exactly 140.0 does.
# Those cases are golden from the private guarded FVS{ie,bc}_fm140 (a zero denominator becomes 1, the 139 °F value;
# docs/patches/livecrash_fmburn_scorch140.patch, docs/FVS_SOURCE_BUGS.md); every neighbour (139, 141, 59.9 °C, the
# near-singular POTFTEMP 60.1 °C = 140.18 °F) is golden from stock FVS{ie,bc}_up and must stay stock.
#
# The neighbours exposed two jl bugs, fixed with this test: (1) a fire whose SCH ≤ PBSCOR (T > 140 ⇒ SCH < 0, or a high
# SNAGPBN PBSCOR) does not set BURNYR, so FMKILL ages the fire-killed sprouts IY(ICYC+1) − PBURNYR (−1 without a
# PILEBURN) — jl always used the cycle length; (2) BC never metric-converted the FMIN keywords of metric fmin.f
# (POTFTEMP °C, SNAGPBN m, …) — only ON did. Fixtures + generator: test/fixtures/fm140/make_goldens.py.
using Test, FVSjl, SQLite, SHA

const _FM_DIR = joinpath(@__DIR__, "..", "fixtures", "fm140")
_fm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_fm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_fm_field(v::Integer) = string(v)
_fm_field(v::AbstractString) = String(v)
_fm_field(::Missing) = "N"

function _fm_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by rowid")
        SHA.update!(ctx, Vector{UInt8}(join((_fm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _FM_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_FM_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    push!(get!(_FM_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end
const _FM_VARIANT = Dict("ie" => FVSjl.InlandEmpire(), "bc" => FVSjl.BritishColumbia())

@test length(_FM_GOLD) == 16
@testset "scorch 140 F / FMKILL sprout age vs live: $c" for c in sort(collect(keys(_FM_GOLD)))
    v = c[1:2]
    d = mktempdir()
    cp(joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_FM_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = _FM_VARIANT[v])
    gold = _fm_rows(read(joinpath(_FM_DIR, "$c.sum.save"), String))
    @test length(gold) == 4
    @test _fm_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, h) in _FM_GOLD[c]
        @test (t, _fm_hash(dbo, t)) == (t, h)
    end
    SQLite.close(dbo)
end

# The guard itself: every T ≠ 140 °F is the stock denominator (incl. T > 140 ⇒ negative); 140 alone becomes the 139 value.
@testset "scorch denominator guard" begin
    for t in (70f0, 139f0, 139.5f0, 139.99f0, 140.18f0, 141f0, 150f0)
        @test FVSjl._sch_den(t) === 140f0 - t
    end
    @test FVSjl._sch_den(140f0) === 1f0
    @test isfinite(FVSjl._scorch_finten(100f0, 140f0, 5f0))
    @test FVSjl._scorch_finten(100f0, 140f0, 5f0) === FVSjl._scorch_finten(100f0, 139f0, 5f0)
end
