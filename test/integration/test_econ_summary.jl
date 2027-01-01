# ECON FVS_EconSummary / FVS_EconHarvestValue end-to-end vs live FVS (eccalc.f ECCALC → dbsecsum.f / dbsecharv.f).
# Golden rows were measured from the live oracles (FVSsn_g16 / FVSbm_g16 with main.f built WITHOUT -std=legacy — the
# legacy-runtime oracle zeroes the backward-T-tab TREEFMT fields these .tre fixtures carry; == FVS*_clean):
#   * econ_strtecon / econ_u5 (SN): STRTECON 5% + ANNUCST + HRVRVN log-graded board (unit 4) / cubic (unit 5).
#   * econ_bm_rich (BM bmt01 stand 3): STRTECON 4% + computed SEV, ANNUCST w/ '&' appreciation, ANNURVN, PCTSPEC/
#     PCTFXCST/PCTVRCST (the VAR_PCT-reads-varHrv quirk), HRVFXCST/HRVVRCST, whole-tree HRVRVN, SPECCST/SPECRVN.
#     Periods 1990–2010 (before the stand's own growth diverges): the 1990 THINPRSC removal is valued as a PCT.
#   * econ_bm_logs (BM bmt01 stand 3): HRVRVN unit-4 log grades on the R6 FW2 per-log ECVOL arrays; 1990 period.
# RE-BLESSED 2026-12-20 from the upstream-1220 oracles /workspace/.fvsup/oracles/FVS{sn,bm}_up. Changed values: SN board
# (NVEL R8 TRIM 0.3: strtecon 2000 BdFt 75, AB 43/$13, SK 6/$2; u5 AB/SK $24/$4) and BM merch tops no longer ×BARK
# (bm_logs 1990 MCuFt 1110, WL 427, LP 376). FVS{sn,bm}_ctl (old source) reproduce every previous row.
# 2026-12-30: the FVS_EconSummary rows come from the repaired reference (test/harness/sweep/reference): without PCTSPEC a harvest is valued too (D28), PCTVRCST counts (D29); FVS<v>_up gives the rows before.
# The FVS table-writer quirks are part of the contract: HarvestValue's prepared INSERT keeps the previous row's
# bindings for columns FVS does not re-bind (<0), and values are REAL→REAL*8 widened.
using Test, FVSjl
using SQLite, DBInterface

const _ECON_SCEN = joinpath(@__DIR__, "..", "harness", "scenarios")

function _econ_run(key::AbstractString, variant)
    tre = replace(key, r"\.key$" => ".tre")
    (isfile(key) && isfile(tre)) || return nothing
    d = mktempdir()
    cp(key, joinpath(d, basename(key))); cp(tre, joinpath(d, basename(tre)))
    cd(() -> FVSjl.run_keyfile(basename(key); variant = variant), d)
    return joinpath(d, "FVSOut.db")
end

_econ_rows(db, t, w = "") = [Tuple(r) for r in DBInterface.execute(SQLite.DB(db), "SELECT * FROM $t $w ORDER BY rowid")]

_eqv(a, b) = (ismissing(a) || ismissing(b)) ? (ismissing(a) && ismissing(b)) :
             (a isa AbstractFloat || b isa AbstractFloat) ? Float64(a) == Float64(b) :   # exact vs live (was rtol/atol 1e-6)
             a == b

function _check_rows(got, want, skip)
    @test length(got) == length(want)
    for (g, w) in zip(got, want)
        gs = g[skip+1:end]
        @test length(gs) == length(w)
        @test all(_eqv(x, y) for (x, y) in zip(gs, w))
    end
end

const M = missing
@testset "ECON FVS_EconSummary / HarvestValue vs live FVS" begin
    @testset "SN econ_strtecon (log-graded board)" begin
        db = _econ_run(joinpath(_ECON_SCEN, "econ_strtecon.key"), FVSjl.Southern())
        if db === nothing
            @test_skip "econ_strtecon fixture not available"
        else
            _check_rows(_econ_rows(db, "FVS_EconSummary"), [
                (1990, 5, "NO ", 15.0, 0.0, 13.637852668762207, 0.0, -13.637852668762207, M, 0.0, M, M, M, M, 0, 0, 5.0, M),
                (1995, 10, "NO ", 30.0, 0.0, 24.323471069335938, 0.0, -24.323471069335938, M, 0.0, M, M, M, M, 0, 0, 5.0, M),
                (2000, 15, "NO ", 45.0, 22.430042266845703, 32.6959342956543, 13.114388465881348, -19.581546783447266, -2.7018541004508734e-05, 0.4011014997959137, -1.2039542198181152, M, M, M, 0, 75, 5.0, M)], 2)
            _check_rows(_econ_rows(db, "FVS_EconHarvestValue"), [
                (2000, "SM", "ACSA3", "318", 10.0, 999.9000244140625, M, M, M, M, M, M, M, 16, 5, 5),
                (2000, "HI", "CARYA", "400", 10.0, 999.9000244140625, M, M, M, M, M, M, M, 9, 3, 3),
                (2000, "AB", "FAGR", "531", 10.0, 999.9000244140625, M, M, M, M, M, M, M, 43, 13, 13),
                (2000, "SK", "QUFA", "812", 10.0, 999.9000244140625, M, M, M, M, M, M, M, 6, 2, 2)], 1)
        end
    end
    @testset "SN econ_u5 (log-graded cubic, SCFV(IT))" begin
        db = _econ_run(joinpath(_ECON_SCEN, "econ_u5.key"), FVSjl.Southern())
        if db === nothing
            @test_skip "econ_u5 fixture not available"
        else
            _check_rows(_econ_rows(db, "FVS_EconSummary", "WHERE Year = 2000"), [
                (2000, 15, "NO ", 45.0, 43.37261962890625, 32.6959342956543, 25.359086990356445, -7.336847305297852, -2.7018541004508734e-05, 0.7756036520004272, 3.2361865043640137, M, M, M, 14, 0, 5.0, M)], 2)
            _check_rows(_econ_rows(db, "FVS_EconHarvestValue"), [
                (2000, "SM", "ACSA3", "318", 10.0, 999.9000244140625, M, M, M, M, M, 3, 10, M, M, 10),
                (2000, "HI", "CARYA", "400", 10.0, 999.9000244140625, M, M, M, M, M, 2, 5, M, M, 5),
                (2000, "AB", "FAGR", "531", 10.0, 999.9000244140625, M, M, M, M, M, 8, 24, M, M, 24),
                (2000, "SK", "QUFA", "812", 10.0, 999.9000244140625, M, M, M, M, M, 1, 4, M, M, 4)], 1)
        end
    end
    @testset "BM econ_bm_rich (PCT valuation, SEV, IRR/RRR, specials, appreciation)" begin
        db = _econ_run(joinpath(_ECON_SCEN, "econ_bm_rich.key"), FVSjl.BlueMountains())
        if db === nothing
            @test_skip "econ_bm_rich fixture not available"
        else
            _check_rows(_econ_rows(db, "FVS_EconSummary", "WHERE Year <= 2010"), [
                (1990, 10, "NO ", 5531.9404296875, 15.0, 5526.6240234375, 12.166346549987793, -5514.45751953125, -1.025473466143012e-05, 0.002201406517997384, -43.596858978271484, -16416.8125, M, M, 0, 0, 4.0, M),
                (2000, 20, "NO ", 5631.86572265625, 30.0, 5585.54296875, 20.385494232177734, -5565.15771484375, -1.025473466143012e-05, 0.0036496890243142843, -21.45001220703125, -9875.63671875, M, M, 0, 0, 4.0, M),
                (2010, 30, "NO ", 5728.89697265625, 45.0, 5622.8974609375, 25.938058853149414, -5596.95947265625, -1.025473466143012e-05, 0.004612934775650501, -13.070762634277344, -7787.03466796875, M, M, 0, 0, 4.0, M)], 2)
        end
    end
    @testset "BM econ_bm_logs (R6 FW2 per-log ECVOL grades)" begin
        db = _econ_run(joinpath(_ECON_SCEN, "econ_bm_logs.key"), FVSjl.BlueMountains())
        if db === nothing
            @test_skip "econ_bm_logs fixture not available"
        else
            _check_rows(_econ_rows(db, "FVS_EconSummary", "WHERE Year = 1990"), [
                (1990, 10, "NO ", 133.2608184814453, 31.444869995117188, 133.2608184814453, 31.444869995117188, -101.81594848632812, -0.009999999776482582, 0.23596486449241638, -13.446479797363281, M, M, M, 0, 1110, 0.0, M)], 2)
            _check_rows(_econ_rows(db, "FVS_EconHarvestValue", "WHERE Year = 1990"), [
                (1990, "WL", "LAOC", "073", 4.0, 10.0, M, M, M, M, M, M, M, 427, 9, 9),
                (1990, "DF", "PSME", "202", 6.0, 10.0, M, M, M, M, M, M, M, 308, 15, 15),
                (1990, "LP", "PICO", "108", 4.0, 10.0, M, M, M, M, M, M, M, 376, 8, 8)], 1)
        end
    end
end

# cuts.f:1669, 1671 pass the cubic volume of the tree at the position I of the removal order in place of the cut tree IT (docs/FVS_SOURCE_BUGS.md): FVS<v>_up gives 31354 and 112619.
@testset "ECON volume is the removed volume of the summary ($v $cn)" for (v, cn, col, y, vol) in (("ie", "11855985010690", "RMCuFt", 2016, 3351), ("sn", "238813815010854", "RSCuFt", 2005, 1457))
    d = mktempdir(); fx = joinpath(@__DIR__, "..", "fixtures", "tiered", v)
    cp(joinpath(fx, cn * "_econ.key"), joinpath(d, "s.key")); cp(joinpath(fx, "stands.db"), joinpath(d, "stands.db"))
    cd(() -> FVSjl.run_keyfile("s.key"; variant = v == "ie" ? FVSjl.InlandEmpire() : FVSjl.Southern()), d)
    e = Dict(r.Year => (r.Mrch_Cubic_Volume, r.Undiscounted_Revenue) for r in DBInterface.execute(SQLite.DB(joinpath(d, "out.db")), "SELECT * FROM FVS_EconSummary"))
    q = Dict(r[1] => r[2] for r in DBInterface.execute(SQLite.DB(joinpath(d, "out.db")), "SELECT Year, $col FROM FVS_Summary WHERE RTpa > 0"))
    @test collect(keys(q)) == [y]
    @test e[y][1] == q[y] == vol
    @test isapprox(e[y][2], 0.3 * vol; atol = 0.2)      # 30 dollars per 100 cubic feet
end
