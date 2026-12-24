# test_fmshrub.jl — the California-variant shrub-delay model (FMSHRUB, ws/fmshrub.f; FVSnc/ws/ca/oc) and FMCFMD's
# FMCBA-time FMTBA vs the strict FVSws_up, on WS FIA stands found with a private probe build (FVSws_shrub):
#   ws_shrub_thin    THINBBA 40 in cycle 2: CCCHNG 56%, FM8/9 -> 5/26 ⇒ FM89YR 2022, PotFire weights shifted 2022-2042
#   ws_shrub_thinlo  THINBTA 60 in cycle 2: trigger 2027, the FM5 -> 8/9 delay still active in 2037
#   ws_shrub_tick    the same without a PotFire report (FMSHRUB still runs at every FMBURN FMCFMD3), SIMFIRE in cycle 3
#   ws_fmtba_fire    post-burn FMCFMD3 classifies the PRE-fire FMTBA (Fuel_Mod2 8 live; 9 from the survivors)
# Each case: the .sum rows, SHA-256 of every output table and run_keyfile's exit status (main.f90 STOP 10*ICCODE) against
# test/fixtures/fmshrub/make_goldens.py (FVSws_up 2026-12-24).

using Test, FVSjl, SQLite, SHA

const _SHR_DIR = joinpath(@__DIR__, "..", "fixtures", "fmshrub")
const _SHR_CASES = sort([f[1:end-7] for f in readdir(_SHR_DIR) if endswith(f, ".key.in")])
_shr_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_shr_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_shr_field(v::Integer) = string(v)
_shr_field(v::AbstractString) = String(v)
_shr_field(::Missing) = "N"

function _shr_table_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    order = table == "FVS_Error" ? "rowid" : join(cols, ',')
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_shr_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _SHR_GOLD = Dict{String,Vector{Pair{String,String}}}()
for l in eachline(joinpath(_SHR_DIR, "tables.sha256"))
    c, t, h = split(l)
    push!(get!(_SHR_GOLD, String(c), Pair{String,String}[]), String(t) => String(h))
end
const _SHR_RC = Dict(String(a) => parse(Int, b) for (a, b) in (split(l) for l in eachline(joinpath(_SHR_DIR, "rc.txt"))))

@testset "FMSHRUB shrub delay + FMCBA FMTBA vs FVSws_up" begin
    @test length(_SHR_CASES) == length(_SHR_GOLD) == length(_SHR_RC) == 4
    d = mktempdir()
    cp(joinpath(_SHR_DIR, "stands.db"), joinpath(d, "stands.db"); force = true)
    for c in _SHR_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_SHR_DIR, "$c.key.in"), String), "@OUT@" => out))
        st = Ref(-1)
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code("WS"), status = st), d)
        @test (c, _shr_rows(sum_jl)) == (c, _shr_rows(read(joinpath(_SHR_DIR, "$c.sum.save"), String)))
        @test (c, st[]) == (c, _SHR_RC[c])
        db = SQLite.DB(out)
        for (t, h) in _SHR_GOLD[c]
            @test (c, t, _shr_table_hash(db, t)) == (c, t, h)
        end
        SQLite.close(db)
    end
    rm(d; recursive = true, force = true)
end
