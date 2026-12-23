# test_ci_stoadj_live.jl — CI STOCKADJ on a forest outside IFORCD vs FVSci_up.
#
# estb/estab.f:212-218: KODFOR (post-FORKOD) not in IFORCD ⇒ IFO=4 and STOADJ=0.0, on every ESTAB call. CI's
# ci/forkod.f:42 JFOR 406/413/414 are not in ci/blkdat.f:127 IFORCD, so a STOCKADJ > 0 there is zeroed before the
# stocked branch (estab.f:504) and ESTAB runs the no-stocking plot chain. jl kept STOADJ ⇒ a406 2010 TPA 659 vs 660,
# b413 2020 TCuFt 4238 vs 4239.
#   a406  STOCKADJ 1.0 + PLANT DF (catch-all ESTAB)     b413  STOCKADJ 1.0 + AUTALLY + PLANT PP
#   c414  STOCKADJ 0.8 in 2000 + AUTALLY + INGROW
# Goldens: test/fixtures/ci_stoadj/make_goldens.py (FVSci_up 2026-12-23), SHA-256 over FVS_TreeList / FVS_Summary rows.

using Test, FVSjl, SQLite, SHA

const _CISA_DIR = joinpath(@__DIR__, "..", "fixtures", "ci_stoadj")
const _CISA_TABLES = [("FVS_TreeList", "Year,TreeId,TreeIndex"), ("FVS_Summary", "Year")]
_cisa_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_cisa_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_cisa_field(v::Integer) = string(v)
_cisa_field(v::AbstractString) = String(v)
_cisa_field(::Missing) = "N"

function _cisa_hash(d, tbl, order)
    cl = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($tbl)") if r.name != "CaseID"]
    isempty(cl) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cl, ',')) from $tbl order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_cisa_field(getproperty(r, Symbol(c))) for c in cl), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _CISA_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_CISA_DIR, "tables.sha256"))
    c, t, h = split(l)
    _CISA_GOLD[(String(c), String(t))] = String(h)
end

@testset "CI STOCKADJ on forests outside IFORCD (estab.f:217) vs FVSci_up" begin
    d = mktempdir()
    for c in ("a406", "b413", "c414")
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        cp(joinpath(_CISA_DIR, "stand.tre"), joinpath(d, "$c.tre"); force = true)
        write(key, replace(read(joinpath(_CISA_DIR, "$c.key.in"), String), "@OUT@" => out))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.CentralIdaho()), d)
        gold = _cisa_rows(read(joinpath(_CISA_DIR, "$c.sum.save"), String))
        @test length(gold) == 5
        @test (c, _cisa_rows(sum_jl)) == (c, gold)
        db = SQLite.DB(out)
        for (t, order) in _CISA_TABLES
            @test (c, t, _cisa_hash(db, t, order)) == (c, t, _CISA_GOLD[(c, t)])
        end
    end
end
