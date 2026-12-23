# test_ocop_do220.jl — OC/OP cycle-1 CUTS sees the DG(I) CRATET's LSTART DO 220 left (oc/op dgdriv.f:1055-1081): a record
# with a blank DG and HT > 4.5 carries the DGF dub SQRT(D²+EXP(WK2+OLDRN)·SCALE)−D (capped at D, DGBND), and FVS_CutList
# reports it (dbscuts.f:207 DGI = DG(I)). jl reported 0.
#
#   oc1 / op1  oct01 stand S248112 (OC location 711 / OP 609), THINDBH 1990 0–4" proportion 1: the 1.2"/1.9" DFs with blank
#              DG and HTG 4.2/4.7 report DG 0.854885/0.893382 (FVSoc_up) and 0.753136/0.682109 (FVSop_up).
# Goldens (make_goldens.py, FVSoc_up/FVSop_up 2026-12-23): <case>.sum.save + SHA-256 over the tables in tables.sha256
# (every column but CaseID, full Float64 bits).

using Test, FVSjl, SQLite, SHA

const _D220_DIR = joinpath(@__DIR__, "..", "fixtures", "ocop_do220")
const _D220_ORDER = Dict("FVS_CutList" => "StandID,Year,TreeId,TreeIndex", "FVS_TreeList" => "StandID,Year,TreeId,TreeIndex",
                         "FVS_Summary" => "StandID,Year")
_d220_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_d220_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_d220_field(v::Integer) = string(v)
_d220_field(v::AbstractString) = String(v)
_d220_field(::Missing) = "N"

function _d220_hash(d, table)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $(_D220_ORDER[table])")
        SHA.update!(ctx, Vector{UInt8}(join((_d220_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _D220_GOLD = [Tuple(String.(split(l))) for l in eachline(joinpath(_D220_DIR, "tables.sha256")) if !isempty(strip(l))]

@testset "OC/OP cycle-1 CutList DG = CRATET DO 220 dub vs FVSoc_up/FVSop_up" begin
    for (c, v) in (("oc1", FVSjl.OregonCoast()), ("op1", FVSjl.Olympic()))
        d = mktempdir()
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        cp(joinpath(_D220_DIR, "$c.tre"), joinpath(d, "$c.tre"))
        write(key, replace(read(joinpath(_D220_DIR, "$c.key.in"), String), "@OUT@" => out))
        sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = v), d)
        gold = _d220_rows(read(joinpath(_D220_DIR, "$c.sum.save"), String))
        @test length(gold) >= 10
        @test (c, _d220_rows(sum_jl)) == (c, gold)
        db = SQLite.DB(out)
        for (gc, t, h) in _D220_GOLD
            gc == c && @test (c, t, _d220_hash(db, t)) == (c, t, h)
        end
        # non-vacuity: the dubbed (blank-input) DG of the two small DFs is what the 1990 CutList carries
        dgs = [r.DG for r in SQLite.DBInterface.execute(db, "select DG from FVS_CutList where Year = 1990 and TreeId in ('12','13') order by TreeId")]
        @test length(dgs) == 2 && all(>(0.5), dgs)
        SQLite.close(db)
    end
end
