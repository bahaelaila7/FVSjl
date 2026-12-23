# test_oc_firemort.jl — OC multi-stand run (oct01 stands: control, THINDBH, shelterwood, an FFE stand with SIMFIRE 2003 +
# SALVAGE, and a PLANT stand) vs FVSoc_up, every record of FVS_TreeList and FVS_Summary.
#
#   FFE stand: OC never TRIPLEs, so the SIMFIRE cycle reports FMKILL(1)'s WK2 = MAX(MORTS, FIRKIL) (fmkill.f:86) as the
#   2008 MortPA (dbstrls.f:158 DP = WK2/GROSPC). FVSjl recomputed it as PROB − survivor, which rounds FIRKIL:
#   MortPA 1.4498478 live vs 1.4498476 on 6 records.
#   PLANT stand: ActPt = IPVEC(ITRE) with IPVEC carried from the previous stand (intree.f:346 writes only the points read).
# Goldens (make_goldens.py, FVSoc_up 2026-12-23): multi.sum.save + SHA-256 over FVS_TreeList / FVS_Summary (every column but
# CaseID, full Float64 bits). FVS_CutList is not hashed: its cycle-0 DG (dbscuts.f:207 DGI = DG(I)) is an open item.

using Test, FVSjl, SQLite, SHA

const _OCF_DIR = joinpath(@__DIR__, "..", "fixtures", "oc_firemort")
const _OCF_TABLES = ["FVS_TreeList" => "StandID,Year,TreeId,TreeIndex", "FVS_Summary" => "StandID,Year"]
_ocf_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_ocf_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ocf_field(v::Integer) = string(v)
_ocf_field(v::AbstractString) = String(v)
_ocf_field(::Missing) = "N"

function _ocf_table_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_ocf_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _OCF_GOLD = Dict{String,String}()
for l in eachline(joinpath(_OCF_DIR, "tables.sha256"))
    _, t, h = split(l)
    _OCF_GOLD[String(t)] = String(h)
end

_ocf_q(d, sql) = first(SQLite.DBInterface.execute(d, sql))[1]

@testset "OC multi-stand fire-cycle MortPA + carried IPVEC vs FVSoc_up" begin
    d = mktempdir()
    key = joinpath(d, "multi.key"); out = joinpath(d, "multi.out.db")
    cp(joinpath(_OCF_DIR, "multi.tre"), joinpath(d, "multi.tre"))
    write(key, replace(read(joinpath(_OCF_DIR, "multi.key.in"), String), "@OUT@" => out))
    sum_jl = cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.OregonCoast()), d)
    gold = _ocf_rows(read(joinpath(_OCF_DIR, "multi.sum.save"), String))
    @test length(gold) >= 20
    @test _ocf_rows(sum_jl) == gold
    db_out = SQLite.DB(out)
    for (t, order) in _OCF_TABLES
        @test (t, _ocf_table_hash(db_out, t, order)) == (t, _OCF_GOLD[t])
    end
    # non-vacuity: the fire cycle's MortPA rows exist (SIMFIRE 2003 ⇒ reported on the 2008 rows) and exceed the
    # background MORTS kill on the burned records
    @test _ocf_q(db_out, "select count(*) from FVS_TreeList where StandID = 'FFE' and Year = 2008 and MortPA > 1.4") >= 6
    SQLite.close(db_out)
end
