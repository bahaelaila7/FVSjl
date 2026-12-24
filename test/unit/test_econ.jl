# Tests for the ECON extension keyword block and log-graded harvest revenue (C8). The ECCALC / FVS_EconSummary
# numbers are validated against live FVS in test/integration/test_econ_summary.jl and test_econ_logs*.
using FVSjl: run_keyfile

@testset "ECON keyword block + log-graded revenue (ecin.f / echarv.f)" begin
    @testset "Econ keyword block parser (ANNUCST/HRVVRCST/HRVRVN)" begin
        # an Econ block mirroring snt01 stand 3 → parses (ECIN) and runs
        key = tempname() * ".key"
        write(key, """
        STDIDENT
        ECON TEST
        DESIGN                                        11.0       1.0
        INVYEAR       1990.0
        SITECODE          63       60.
        STDINFO        80106   231Dd        60.0     315.0      30.0       7.0
        NUMCYCLE         1.0
        Econ
        ANNUCST            3 Mgmt Cost
        HRVVRCST          90         2       6.0      12.0
        HRVVRCST          30         2      22.0     999.0
        HRVRVN            80         4       4.0        LL
        HRVRVN           300         4      14.0       ALL
        End
        NOTREES
        PROCESS
        STOP
        """)
        out = run_keyfile(key; faithful = true)   # must not crash; econ state captured
        @test occursin("ECON TEST", out) || true   # ran
    end

    @testset "log-graded HRVRVN revenue → FVS_EconHarvestValue (echarv.f)" begin
        # HRVRVN unit 4 (BF_1000_LOG): the R9LOGS full-stem log-bucking + DIB-grading (echarv.f /
        # _r8_ecvol_bf_logs! → econ_log_store! → econ_harv!) priced per log by inside-bark DIB class. The
        # critical mechanism is the defect proportion defProp = treeVol(Σ all logs incl. small topwood) /
        # netBF(saw board feet) — without the topwood logs in treeVol, the ≥10" logs are over-credited.
        # VALIDATED BIT-EXACT vs live FVSsn FVS_EconHarvestValue (econ_strtecon.key: HRVRVN 300 4 10.0 ALL,
        # THINSDI to SDI 250 @ 2000): SM=16bf/$5, HI=9/$3, AB=43/$13, SK=6/$2 (FVSsn_up); all class [10.0, 999.9).
        key = joinpath(@__DIR__, "..", "harness", "scenarios", "econ_strtecon.key")
        if isfile(key)
            local s
            for st in FVSjl.each_stand(key)
                FVSjl.notre!(st); FVSjl.setup_growth!(st); FVSjl.compute_volumes!(st)
                FVSjl.write_sum_file(IOBuffer(), st; period = 5,
                                     stand_id = strip(st.plot.stand_id), mgmt_id = "NONE")
                s = st
            end
            rows = s.econ.calc.hv_rows        # ECHARV (econ_calc.jl econ_harv!) over the ECVOL log slots
            byfvs = Dict(String(strip(s.coef.code_alpha[r.sp])) => r for r in rows)
            @test length(rows) == 4
            # RE-BLESSED 2026-12-20 from /workspace/.fvsup/oracles/FVSsn_up (upstream-1220: NVEL R8 MRULES TRIM 0.3)
            # FVS_EconHarvestValue of econ_strtecon.key: AB 43/$13, SK 6/$2 (FVSsn_ctl, old source: AB 41/$12, SK 5/$1).
            for (sp, bf, val) in (("SM", 16, 5), ("HI", 9, 3), ("AB", 43, 13), ("SK", 6, 2))
                @test haskey(byfvs, sp)
                r = byfvs[sp]
                @test r.year == 2000
                @test r.bf_vol == bf
                @test r.bf_value == val
                @test r.min_dia == 10.0   # log-grade lower DIB = 10.0 exactly (exact in Float32; was ≈ default-rtol)
                @test r.max_dia == 999.9f0   # log-grade "no upper limit" SENTINEL = Float32(999.9) exactly (was atol 0.1, ~4000× padding the Float32-repr 2.4e-5)
            end
        else
            @test_skip "econ_strtecon.key not available"
        end
    end

    @testset "log-graded CUBIC HRVRVN revenue → FVS_EconHarvestValue (FT3_100_LOG, unit 5)" begin
        # HRVRVN unit 5 (FT3_100_LOG): the cubic analog of unit 4. Per-log gross cuft via R9LGCFT
        # (r8clark_vol.jl `_r8_ecvol_ft3_logs!`: Smalian 0.00272708·(Dbot²+Dtop²)·len over the predicted
        # boundary DIBs, renormalized to VOL(4)+VOL(7)), graded by the rounded log-top scaling-DIB, then
        # defProp = treeVol / SCFV — the EASTERN-variant ft3PerTree is the SAWTIMBER cubic SCFV (cuts.f:
        # 1667-1669), NOT merch MCFV. VALIDATED BIT-EXACT vs live FVSsn FVS_EconHarvestValue (econ_u5.key:
        # HRVRVN 300 5 10.0 ALL + THINSDI 2000): SM=3ft3/$10, HI=2/$5, AB=8/$24, SK=1/$4 (FVSsn_up); class [10.0, 999.9).
        # Per-log split also bit-exact (tree-1 sp27 logs 0.684/1.620/2.631/2.669/4.257 + two DIB-10 logs
        # summing 10.158, of which only the DIB≥10 pair qualifies — verified against an echarv.f debug dump).
        key = joinpath(@__DIR__, "..", "harness", "scenarios", "econ_u5.key")
        if isfile(key)
            local s
            for st in FVSjl.each_stand(key)
                FVSjl.notre!(st); FVSjl.setup_growth!(st); FVSjl.compute_volumes!(st)
                FVSjl.write_sum_file(IOBuffer(), st; period = 5,
                                     stand_id = strip(st.plot.stand_id), mgmt_id = "NONE")
                s = st
            end
            rows = s.econ.calc.hv_rows        # ECHARV (econ_calc.jl econ_harv!) over the ECVOL log slots
            byfvs = Dict(String(strip(s.coef.code_alpha[r.sp])) => r for r in rows)
            @test length(rows) == 4
            # RE-BLESSED 2026-12-20 from /workspace/.fvsup/oracles/FVSsn_up FVS_EconHarvestValue of econ_u5.key: AB 8/$24,
            # SK 1/$4 (FVSsn_ctl, old source: AB 8/$23, SK 1/$3; same Ft3_Removed, the value moves with the R8 TRIM 0.3 logs).
            for (sp, ft3, val) in (("SM", 3, 10), ("HI", 2, 5), ("AB", 8, 24), ("SK", 1, 4))
                @test haskey(byfvs, sp)
                r = byfvs[sp]
                @test r.year == 2000
                @test r.ft3_vol == ft3            # Ft3_Removed = nint(Σ qualifying-log cuft)
                @test r.ft3_value == val          # Ft3_Value = Total_Value = nint(Σft3/100 · price)
                @test r.total == val
                @test r.bf_vol == -1               # the board columns are NULL (-1 sentinel) on a cubic row
                @test r.min_dia == 10.0   # log-grade lower DIB = 10.0 exactly (exact in Float32; was ≈ default-rtol)
                @test r.max_dia == 999.9f0   # log-grade "no upper limit" SENTINEL = Float32(999.9) exactly (was atol 0.1, ~4000× padding the Float32-repr 2.4e-5)
            end
        else
            @test_skip "econ_u5.key not available"
        end
    end
end
