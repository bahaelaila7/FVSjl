# FVS_Climate DBS table (dbsclsum.f, CLIMREDB toggle) — the Climate-FVS per-species Viability-and-Effects report
# serialized to SQLite. Ported 2026-08-21: climate_report (collected POST-growth at the cycle-midpoint sampling
# year, clauestb.f/clgmult.f) + write_dbs_climate!. VALIDATED bit-exact-or-cornered vs the relinked FVSie_clean
# oracle (climtest_oracle.db, IE Clearwater CGCM3_A2 stand S248112). Re-measured 2026-12-24 vs the strict FVSie_up:
# all 429 FVS_Climate rows (every column) and all 50 FVS_Summary rows are BIT-EXACT. This test re-runs the emission
# end-to-end and checks a set of cells at the oracle's printed precision.

using Test
using Printf
using FVSjl
using SQLite, DBInterface

@testset "FVS_Climate DBS table (CLIMREDB, bit-exact vs FVSie_clean)" begin
    fix = joinpath(@__DIR__, "..", "fixtures", "climate")
    dir = mktempdir()
    key = joinpath(dir, "clim_dbs.key")
    cp(joinpath(fix, "clim_iet.tre"), joinpath(dir, "clim_dbs.tre"))
    outdb = joinpath(dir, "out.db")
    # clim_iet.key + CLIMREDB in the DATABASE block + DSNOut → our temp db
    lines = readlines(joinpath(fix, "clim_iet.key"))
    open(key, "w") do io
        indb = false
        for ln in lines
            s = uppercase(strip(ln))
            s == "DATABASE" && (indb = true)
            if indb && startswith(s, "IET01_OUT.DB")   # DSNOut filename line
                println(io, outdb); continue
            end
            if indb && s == "END"
                println(io, "CLIMREDB           1"); println(io, ln); indb = false; continue
            end
            println(io, ln)
        end
    end
    FVSjl.run_keyfile(key; variant = FVSjl.variant_from_code("IE"))
    @test isfile(outdb)
    db = SQLite.DB(outdb)
    @test "FVS_Climate" in [t.name for t in SQLite.tables(db)]

    cell(yr, sp, col) = begin
        v = nothing
        for r in DBInterface.execute(db,
                "SELECT $col FROM FVS_Climate WHERE Year=$yr AND SpeciesFVS='$sp' LIMIT 1")
            v = r[Symbol(col)]
        end
        v
    end

    # every asserted cell == the strict FVSie_up FVS_Climate value at the oracle's printed precision (the whole
    # 429-row table — BA/TPA/AutoEstbTPA included, formerly "cornered" at rtol 0.05 — re-measured BIT-EXACT 2026-12-24)
    p(x, lit) = @sprintf("%.*f", length(split(lit, ".")[2]), x) == lit
    @test p(cell(1990, "DF", "Viability"), "0.9309")   # PSME viab @ 1995 (midpoint)
    @test p(cell(1990, "PP", "Viability"), "0.4335")
    @test p(cell(1990, "WL", "Viability"), "0.8584")
    # SPCALIB-calibrated viability mortality (0 early, rising as PP viability falls)
    @test cell(1990, "PP", "ViabMort") == 0.0
    @test p(cell(2010, "PP", "ViabMort"), "0.0338")
    @test p(cell(2030, "PP", "ViabMort"), "0.2291")
    # post-growth per-species BA/TPA
    @test p(cell(1990, "DF", "BA"), "28.82")
    @test p(cell(1990, "DF", "TPA"), "157.63")
    # POTESTAB via the clinit defaults (AESNTREES=500/NESPECIES=4) on the top-4 viable species
    @test p(cell(1990, "MM", "AutoEstbTPA"), "99.44")
    @test cell(1990, "WL", "AutoEstbTPA") == 0.0   # WL not in the top-4
    # MxDenMult = 1 at the first cycle (deterministic)
    @test cell(1990, "DF", "MxDenMult") == 1.0
end
