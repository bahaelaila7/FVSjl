# =============================================================================
# test_r8_intl_board.jl — R8 International ¼" board feet for specific National Forests (D11) vs live FVSsn.
#
# The R8-CLK volume path reports INTERNATIONAL ¼" board feet (FVS volinit2.f:269-272 `VOL(2)=VOL(10)`)
# for GW/JF (IFORST 8), Ouachita (9), Ozark-St Francis (10), and Francis Marion & Sumter (12) except the
# Andrew Pickens district (IDIST 2); every other R8 forest keeps Scribner. jl previously always used
# Scribner (`_r8_scribner_bf`), so a stand on one of those forests under-reported board feet.
#
# Diagnosis (9-layer live debug-stamp trace): the SM tree (DBH 12.7, eq 831CLKE318) on forest 808 has live
# board 85 bd but jl's Scribner = 69; the 85 = International (`_r9_intl_log`: saw logs 30+30+15+10 = 85),
# selected by the IFORST=8 branch. Fix: `_r8_intlqtr_bf` + the IFORST/IDIST gate in compute_volumes!.
#
# Golden = live FVSsn_up (upstream-1220): s07_forest_808 (IFORST 8) and s22_forest_809 (IFORST 9) Bdft@1990 = 372 (old
# oracle 351); the homogeneous all_GA/PC/BY (IFORST 1) stay Scribner (174/894/1417; old oracle 174/861/1362).
# =============================================================================

using Test
using FVSjl

@testset "R8 International ¼\" board (D11) vs live FVSsn" begin
    sdir = joinpath(@__DIR__, "..", "harness", "scenarios")
    _bd(scn) = begin
        txt = FVSjl.run_keyfile(joinpath(sdir, scn * ".key"); variant = FVSjl.Southern(), output = :sum)
        row = nothing
        for ln in split(txt, '\n')
            t = split(strip(ln)); length(t) >= 12 && t[1] == "1990" && (row = t; break)
        end
        row === nothing ? nothing : parse(Int, row[12])
    end
    # International forests (IFORST 8 / 9) — the fix: International, not Scribner.
    # RE-BLESSED 2026-12-20 from /workspace/.fvsup/oracles/FVSsn_up (upstream-1220: NVEL R8 MRULES TRIM 0.3): 372, 1990 row of
    # s07_forest_808 / s22_forest_809; FVSsn_ctl (old source) reproduces the previous 351.
    for scn in ("s07_forest_808", "s22_forest_809")
        if isfile(joinpath(sdir, scn * ".key"))
            @test _bd(scn) == 372
        else
            @test_skip "$scn not available"
        end
    end
    # Scribner forests (IFORST 1) — unchanged, must stay bit-exact.
    for (scn, bd) in (("all_GA", 174), ("all_PC", 894), ("all_BY", 1417))   # FVSsn_up (was 174 / 861 / 1362)
        if isfile(joinpath(sdir, scn * ".key"))
            @test _bd(scn) == bd
        else
            @test_skip "$scn not available"
        end
    end
end
