# test_thinprsc_kutnow.jl — THINPRSC with and without the cut-code field (KUTNOW) vs FVSie_up.
#
#   initre.f:1194-1208 (option 28): PRMS(1) = EFF|field 2; a non-blank field 3 makes NPS = 2 with PRMS(2) = KUTNOW.
#   cuts.f:1108-1121 (label 750): NPS = 1 selects KUTKOD ≥ 2; NPS = 2 selects KUTKOD = KUTNOW (KUTNOW = 0 ⇒ the UNMARKED
#   records). The selected records go through the shared DO 1100 trial (PREM = WK4·CUTEFF, cuts.f:1191-1399 — TCUT, yarding
#   loss, WK4) and DO 1700 (.0005 / 1E-5 rules, WK3 for the event monitor's removal variables, ESTUMP). jl's _thinprsc! had
#   only the NPS = 1 form and booked neither TCUT nor WK3 (MEASURED pre-fix: p3/p0/p24 diverge from the cut on, p24's
#   COMPUTE RTPA/RTCUFT wrong; p1 already exact).
#
# Fixture: test/fixtures/thinprsc_kutnow/stands.db = tiered IE stand 11855985010690 with PRESCRIPTION = row mod 5 (codes 0-4).
#   p1   THINPRSC 2010 0.6          (NPS 1: codes 2-4)
#   p3   THINPRSC 2010 1.0 3        (code 3 only)
#   p0   THINPRSC 2010 0.5 0        (unmarked records)
#   p24  THINPRSC 2010 0.5 2 + THINPRSC 2010 1.0 4 + COMPUTE XREMT = RTPA, XREMC = RTCUFT (two methods in one CUTS call)
# Goldens (make_goldens.py, FVSie_up 2026-12-23): <case>.sum.save + SHA-256 over FVS_TreeList / FVS_CutList / FVS_Compute.
using Test, FVSjl, SQLite, SHA

const _TPK_DIR = joinpath(@__DIR__, "..", "fixtures", "thinprsc_kutnow")
const _TPK_TABLES = ["FVS_TreeList" => "Year,TreeIndex", "FVS_CutList" => "Year,TreeIndex", "FVS_Compute" => "Year"]
_tpk_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_tpk_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_tpk_field(v::Integer) = string(v)
_tpk_field(v::AbstractString) = String(v)
_tpk_field(::Missing) = "N"

function _tpk_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_tpk_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _TPK_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_TPK_DIR, "tables.sha256"))
    isempty(strip(l)) && continue
    c, t, h = split(l)
    _TPK_GOLD[(String(c), String(t))] = String(h)
end

@testset "THINPRSC cut-code selection vs FVSie_up: $c" for c in ("p1", "p3", "p0", "p24")
    d = mktempdir()
    cp(joinpath(_TPK_DIR, "stands.db"), joinpath(d, "stands.db"))
    key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
    write(key, replace(read(joinpath(_TPK_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
    sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.InlandEmpire())
    gold = _tpk_rows(read(joinpath(_TPK_DIR, "$c.sum.save"), String))
    @test length(gold) == 6
    @test _tpk_rows(sum_jl) == gold
    dbo = SQLite.DB(out)
    for (t, order) in _TPK_TABLES
        @test (t, _tpk_hash(dbo, t, order)) == (t, _TPK_GOLD[(c, t)])
    end
    # non-vacuity: each case cuts something (p1 is the pre-existing NPS = 1 form; p3/p0/p24 failed before the port)
    ncut = [Int(r.n) for r in SQLite.DBInterface.execute(dbo, "select count(*) n from FVS_CutList")][1]
    @test ncut > 0
    SQLite.close(dbo)
end
