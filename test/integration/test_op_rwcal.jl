# test_op_rwcal.jl — OP (Olympic) redwood establishment + the LSTART small-tree HTG calibration vs the strict oracle FVSop_up.
#
#   cal      op_rw stand 30194263010497 with 10 small RW records carrying a measured HTG: CORNEW 0.07 is outside
#            [0.0821, 12.1825] ⇒ ERRGRO 27 (FVS27 in FVS_Error), CORNEW=1, and the FVS_CalibStats 'SM' row
#            (RW, 10 records, ScaleFactor 1, StdErrRatio/WeightToInput NULL, ReadCorMult = ScaleFactor).
#   calg     cal with an absurd measured DG (6.0") on the large DF/RW records: LG calibration RW CORTEM 0.04 ⇒ FVS27 from
#            dgdriv.f too (two FVS27 rows), LG rows with ReadCorMult = EXP(LOG(CORTEM)/WC) in REAL*8, and the inventory
#            TreeList DG of a DF whose DG exceeds the inside-bark DBH reset to DBH·BRATIO (dgdriv.f DO 220).
#   cal2     cal with the RW HTG ×15 (H=HT−HTG kept) + 6 small DF records: RW CORNEW 1.0586812 (vwc/smhgdg.f RW
#            site curve, two 5-yr calls) and DF 0.8702196 (the op_smhgdg logistic on the CRATET PTBAA/PTBALT) — the
#            RW HCOR reaches growth (CON=exp(HCOR), attenuated). Rows in IREF (first-appearance) order: RW before DF.
#   cal3     cal2 with CALBSTAT 0 3 7 (initre.f opt 83): NCALHT=7 leaves DF (6 records) uncalibrated, but NUMCAL 6 ≥
#            FNMIN 3 still writes its row with ScaleFactor 1.
#   cal4     cal2 with CALBSTAT 0 7 7: FNMIN 7 > NUMCAL 6 and CORTEM 1 ⇒ no DF row (vbase/initre.f opt 83, dbscalib.f).
#   rwest    ESTAB 2008 PLANT RW 300 (4 ft) + PLANT 2013 RW 200 (2 ft), FINT 5: a planted RW past 4.5 ft takes the
#            op/regent.f LESTB redwood DBH = max(HTDBH⁻¹(HK), DIAM) + 0.001·HK (jl had DBH = DIAM 0.2).
#   rwest10  rwest on 10-yr cycles: FINT>5 ⇒ the LESTB height is the RW site curve ·SCALE·CON·WK4.
# Goldens (make_goldens.py, FVSop_up 2026-12-22): each .sum + SHA-256 over FVS_TreeList / FVS_StrClass / FVS_CalibStats /
# FVS_Error (every column but CaseID, full Float64 bits; CalibStats/Error in written order).

using Test, FVSjl, SQLite, SHA

const _OPR_DIR = joinpath(@__DIR__, "..", "fixtures", "op_rwcal")
const _OPR_CASES = ["cal" => "cal.db", "calg" => "calg.db", "cal2" => "cal2.db", "cal3" => "cal2.db", "cal4" => "cal2.db", "rwest" => "rw.db", "rwest10" => "rw.db"]
const _OPR_TABLES = ["FVS_TreeList" => "Year,TreeId,TreeIndex", "FVS_StrClass" => "Year", "FVS_CalibStats" => "rowid",
                     "FVS_Error" => "rowid"]
_opr_rows(t) = [l for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", l)]
_opr_field(v::Float64) = string(reinterpret(UInt64, v); base = 16, pad = 16)
_opr_field(v::Integer) = string(v)
_opr_field(v::AbstractString) = String(v)
_opr_field(::Missing) = "N"

function _opr_table_hash(d, table, order)
    cols = [String(r.name) for r in SQLite.DBInterface.execute(d, "pragma table_info($table)") if r.name != "CaseID"]
    isempty(cols) && return "absent"
    ctx = SHA.SHA256_CTX()
    for r in SQLite.DBInterface.execute(d, "select $(join(cols, ',')) from $table order by $order")
        SHA.update!(ctx, Vector{UInt8}(join((_opr_field(getproperty(r, Symbol(c))) for c in cols), '|') * "\n"))
    end
    return bytes2hex(SHA.digest!(ctx))
end

const _OPR_GOLD = Dict{Tuple{String,String},String}()
for l in eachline(joinpath(_OPR_DIR, "tables.sha256"))
    c, t, h = split(l)
    _OPR_GOLD[(String(c), String(t))] = String(h)
end

@testset "OP RW establishment + small-tree HTG calibration (FVS27, CalibStats SM, CALBSTAT) vs FVSop_up" begin
    d = mktempdir()
    for db in unique(last.(_OPR_CASES)); cp(joinpath(_OPR_DIR, db), joinpath(d, db)); end
    for (c, db) in _OPR_CASES
        key = joinpath(d, "$c.key"); out = joinpath(d, "$c.out.db")
        write(key, replace(read(joinpath(_OPR_DIR, "$c.key.in"), String), "@DB@" => joinpath(d, db), "@OUT@" => out))
        sum_jl = FVSjl.run_keyfile(key; variant = FVSjl.Olympic())
        gold = _opr_rows(read(joinpath(_OPR_DIR, "$c.sum.save"), String))
        @test length(gold) >= 5
        @test (c, _opr_rows(sum_jl)) == (c, gold)
        db_out = SQLite.DB(out)
        for (t, order) in _OPR_TABLES
            @test (c, t, _opr_table_hash(db_out, t, order)) == (c, t, _OPR_GOLD[(c, t)])
        end
        SQLite.close(db_out)
    end
    # non-vacuity: the calibration cases differ in their CalibStats; FVS_Error carries 0 (cal2), 1 (cal), 2 (calg) FVS27
    @test length(unique(_OPR_GOLD[(c, "FVS_CalibStats")] for c in ("cal", "calg", "cal2", "cal3", "cal4"))) == 5
    @test length(unique(_OPR_GOLD[(c, "FVS_Error")] for c in ("cal", "calg", "cal2"))) == 3
end
