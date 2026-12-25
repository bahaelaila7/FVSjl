# test_ci_stocktally_live.jl — CI establishment STOCKED TALLY (STOCKADJ > 0 on an IFORCD forest) vs FVSci_up.
#
# ci/esinit.f defaults STOADJ=0 / LAUTAL=LINGRW=.FALSE.; a STOCKADJ > 0 on a forest listed in ci/blkdat.f IFORCD (KODFOR
# 117/402/412 here) runs the estb stocked tally (estb/estab.f + ci/espadv, espsub, espxcs, esadvh, esdlay, esxcsh,
# essubh). jl took CI's no-stocking branch for every STOADJ ⇒ d117 2000 TPA 711 vs live 1820. The port shares the IE-family
# tally (ie_autoes_establish!) with CI's OCURNF table and the estb pieces CI links (ESFLTR BAAINV, ESGENT SPESRT, the
# ESNUTR removal XTES, FMCONS 427, AGEPL cross-index, XSTORE, the no-stock fresh-tally ESB, REGENT(LESTB) WK4, PTBAL).
#   d117 e402 f412 g117 h402 i412 (stand.tre) · j117 k402 l412 n117 p117 (stand95.tre) — forests 117/402/412
#   u413 (stand.tre), v414 (stand95.tre) — controls on forests outside IFORCD (STOADJ zeroed, estab.f:212-218)
# Goldens: test/fixtures/ci_stocktally/make_goldens.py (FVSci_up), SHA-256 over FVS_TreeList / FVS_Summary rows.

using Test, FVSjl, SQLite, SHA

const _CIST_DIR = joinpath(@__DIR__, "..", "fixtures", "ci_stocktally")
const _CIST_TABLES = [("FVS_TreeList", "StandID,Year,TreeId,TreeIndex"), ("FVS_Summary", "StandID,Year")]
const _CIST_STAND95 = Set(["j117", "k402", "l412", "n117", "p117", "v414", "x117"])
_cist_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_cist_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_cist_field(v::Integer) = string(v)
_cist_field(v::AbstractString) = String(v)
_cist_field(::Missing) = "N"

function _cist_hash(d, tbl, order)
    cl = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($tbl)") if r.name != "CaseID"]
    isempty(cl) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cl, ',')) from $tbl order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_cist_field(getproperty(r, Symbol(c))) for c in cl), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _CIST_GOLD = Dict{Tuple{String,String},String}()
const _CIST_CASES = String[]
for l in eachline(joinpath(_CIST_DIR, "tables.sha256"))
    c, t, h = split(l)
    _CIST_GOLD[(String(c), String(t))] = String(h)
    String(c) in _CIST_CASES || push!(_CIST_CASES, String(c))
end

@testset "CI stocked tally (STOCKADJ on IFORCD forests 117/402/412) vs FVSci_up" begin
    @test length(_CIST_CASES) >= 8
    d = mktempdir()
    for c in _CIST_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        cp(joinpath(_CIST_DIR, c == "y412" ? "stand2.tre" : c in _CIST_STAND95 ? "stand95.tre" : "stand.tre"), joinpath(d, "$c.tre"); force = true)
        write(key, replace(read(joinpath(_CIST_DIR, "$c.key.in"), String), "@OUT@" => out))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.CentralIdaho()), d)
        gold = _cist_rows(read(joinpath(_CIST_DIR, "$c.sum.save"), String))
        @test length(gold) >= 5
        @test (c, _cist_rows(sum_jl)) == (c, gold)
        db = SQLite.DB(out)
        for (t, order) in _CIST_TABLES
            @test (c, t, _cist_hash(db, t, order)) == (c, t, _CIST_GOLD[(c, t)])
        end
    end
end
