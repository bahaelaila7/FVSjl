# test_kt_match.jl — KT (estb/estab.f) MATCH tally and the intree COMMON carried across the stands of one run, vs FVSkt_up.
#
#   tb3    FIA stand 196396140020004 (inventory 2012), THINBTA 2032 436 on 10-yr cycles: XTPA 0.35 ≥ THRES2 ⇒ TALLY 1 at KDT
#          2041, and KDT+1−IY(1) = 30 > 20 ⇒ MATCH=1 (estab.f:236-237). Each point's existing sub-REGNBK trees (PLPROB) become
#          NSTORE (:588-591), so point 3 (PLPROB 8.616) books 0 new trees per plot at ESPROB 0.0001 and the rest of the
#          plots PROB1·NEWTPP/ITPP (:950). FVSjl booked a fresh cohort there: 2042 TPA 627 vs 547.
#   tb2    the same thin in 2022: KDT+1−IY(1) = 20 ⇒ MATCH=0 (the boundary) — the calibrated tally-1 path.
#   multi  all 10 stands of stands.db in one keyfile, each thinned at inventory+20 (MATCH tallies; three bare stands
#          whose regen reaches MATCH, record-level divergent before), and the COMMON FVS never resets between stands:
#          IPVEC past the points a stand reads (FVS_TreeList ActPt = IPVEC(ITRE): the bare 22404917010497 reports the
#          previous stand's IPVEC(1) = 2) and LBIRTH of the slots above ITRN (TreeAge of the ES records that fill them).
# Goldens (make_goldens.py, FVSkt_up 2026-12-23): each .sum + SHA-256 over FVS_TreeList / FVS_Summary / FVS_Error (every
# column but CaseID, full Float64 bits).

using Test, FVSjl, SQLite, SHA

const _KTM_DIR = joinpath(@__DIR__, "..", "fixtures", "kt_match")
const _KTM_CASES = ["tb3", "tb2", "multi"]
const _KTM_TABLES = ["FVS_TreeList" => "StandID,Year,TreeId,TreeIndex", "FVS_Summary" => "StandID,Year", "FVS_Error" => "rowid"]
_ktm_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_ktm_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_ktm_field(v::Integer) = string(v)
_ktm_field(v::AbstractString) = String(v)
_ktm_field(::Missing) = "N"

function _ktm_table_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_ktm_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _KTM_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_KTM_DIR, "tables.sha256"))
    c, t, h = split(l)
    _KTM_GOLD[(String(c), String(t))] = String(h)
end

_ktm_q(d, sql) = first(SQLite.DBInterface.execute(d, sql))[1]

@testset "KT estab MATCH tally + intree COMMON carried across stands vs FVSkt_up" begin
    d = mktempdir()
    cp(joinpath(_KTM_DIR, "stands.db"), joinpath(d, "stands.db"))
    for c in _KTM_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_KTM_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, "stands.db"), "@OUT@" => out))
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.Kootenai())
        gold = _ktm_rows(read(joinpath(_KTM_DIR, "$c.sum.save"), String))
        @test length(gold) >= 4
        @test (c, _ktm_rows(sum_jl)) == (c, gold)
        db_out = SQLite.DB(out)
        for (t, order) in _KTM_TABLES
            @test (c, t, _ktm_table_hash(db_out, t, order)) == (c, t, _KTM_GOLD[(c, t)])
        end
        # non-vacuity: the mechanisms under test are visible in the output that matched
        if c == "tb3"       # MATCH ⇒ redundant regen booked at ESPROB 0.0001 (TPA 0.0001·300/52)
            @test _ktm_q(db_out, "select count(*) from FVS_TreeList where Year = 2042 and TPA < 0.002") >= 3
        elseif c == "multi" # carried IPVEC(1) = 2 and carried LBIRTH ages on the bare stand that follows 196396140020004
            @test _ktm_q(db_out, "select count(*) from FVS_TreeList where StandID = '22404917010497' and ActPt = 2") > 0
            @test _ktm_q(db_out, "select count(*) from FVS_TreeList where StandID = '22404917010497' and TreeAge > 0") > 0
        end
        SQLite.close(db_out)
    end
    @test length(unique(_KTM_GOLD[(c, "FVS_TreeList")] for c in _KTM_CASES)) == 3
end
