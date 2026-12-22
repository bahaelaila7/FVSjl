# test_fmcmpr.jl — FMCMPR (fire/base/fmcmpr.f, called from base/comprs.f:682) and the ec/fmcfmd.f:171-176 slot-14 read.
#
# Kernel: _fmcmpr_class! — FMPROB-weighted REAL*4 means of OLDHT/OLDCRL/OLDCRW/CROWNW into the survivor IREC1 (mem[1]),
# FMPROB summed, GROW = INT(mean) (truncation toward zero), ΣFMPROB = 0 ⇒ all zero and GROW = 0; other members untouched.
#
# End to end: test/fixtures/fmcmpr/<v>/ (and escprs/ls/) — FIA stands projected with FFE reports + DBS tables and
#   * a COMPRESS (comcup.f → COMPRS → FMCMPR at cycle start, after FMSDIT/CUTS): cycle 2 (compress cycle still triples)
#     and cycle 3 (no tripling), SIMFIRE in the same or the next cycle — SN, LS, IE, EC;
#   * COMCUP order (grincr.f:401 → comcup.f): a cycle-2 SIMFIRE's outright kills reach cycle 3 with PROB 0 and are TREDELed at
#     CUTS entry (cuts.f:255-275) before COMCUP's COMPRESS classifies the list (instrumented FVSie: 846 → 819 records, then
#     COMPRS to 40) — <v>_fire2_cmp3; in SN the same case checks the FFE crown width: sn/fmcba.f:200 CWIDTH=CRWDTH(I)
#     reads the stored CRWDTH that COMPRS PROB-weighted (comprs.f:922) — instrumented FVSsn: FMCBA in 1982 walks the 25
#     merged records — so PERCOV/midflame wind/Flame_Len follow the merged width, not one rebuilt from the record's dims;
#   * ESCPRS (strp/escprs.f via esuckr.f:252-256, after FMMAIN): LS 21863944010661, whose fire-killed sprouters overflow
#     MAXTRE twice in the SIMFIRE cycle — FMCMPR weights with FMMAIN's post-fire FMPROB;
#   * EC with ITRN < 14 (COMPRESS to 10 records; NOTRIPLE + THINDBH): fmcfmd.f's QMD loop reads FMPROB(14)/DBH(14) past
#     ITRN — the slot's leftovers (FMSDIT's FMPROB, TREDEL's swapped DBH), not 0;
#   * <v>_fire1_only (SN, IE): a SIMFIRE in the first cycle, no COMPRESS. SN: fmburn.f:588-589's post-fire FMCBA(IYR,0)
#     re-enters sn/fmcba.f:254's first-year dead-fuel load, so the 1972 fire consumes a doubled load (every post-fire
#     down-wood pool was half the live one). IE: the first FMCBA's load is split by the species BA of FMMAIN's list
#     (post-TRIPLE/REGENT), the SMALL/LARGE FMCFMD weighs read after it (167 cells off by ULPs from CRBURN). The cross-variant
#     sweep of the second is test/unit/test_fire1.jl.
# Instrumented oracle builds confirmed each path (FMCMPR entered with LFMON=T in cycles 2/3 and twice in the ESCPRS cycle;
# fmcfmd.f QMD with ITRN 5-11 and FMPROB(14) > 0). Goldens: test/harness/fmcmpr/make_cases.jl (PROVENANCE.toml),
# every .sum field and every DBS cell, no tolerance.
module FmcmprTest
using Test, FVSjl
include(joinpath(@__DIR__, "..", "harness", "kwcov_ffe", "runner.jl"))

const _FMC_ROOT = normpath(joinpath(@__DIR__, "..", "fixtures", "fmcmpr"))

@testset "FMCMPR kernel (fmcmpr.f)" begin
    t = FVSjl.TreeList(20)
    # three-record class, survivor 2 (the DO 210 front), then 7, 5 in IND order
    for (r, p, oh, ol, g) in ((2, 3.0f0, 40f0, 12f0, 1), (7, 1.5f0, 30f0, 9f0, -1), (5, 0.25f0, 50f0, 20f0, 1))
        t.fm_prob[r] = p; t.fm_oldht[r] = oh; t.fm_oldcrl[r] = ol; t.ffe_grow[r] = Int32(g)
        for k in 1:5; t.ffe_oldcrw[k, r] = Float32(k) * p; end
        for k in 1:6; t.ffe_crownw[k, r] = Float32(10k) + oh; end
    end
    FVSjl._fmcmpr_class!(t, [2, 7, 5])
    txp = 3.0f0 + 1.5f0 + 0.25f0
    @test t.fm_prob[2] == txp
    @test t.fm_oldht[2] == ((40f0 * 3.0f0 + 30f0 * 1.5f0) + 50f0 * 0.25f0) / txp
    @test t.fm_oldcrl[2] == ((12f0 * 3.0f0 + 9f0 * 1.5f0) + 20f0 * 0.25f0) / txp
    @test t.ffe_oldcrw[3, 2] == ((9f0 * 3.0f0 + 4.5f0 * 1.5f0) + 0.75f0 * 0.25f0) / txp
    @test t.ffe_crownw[1, 2] == ((50f0 * 3.0f0 + 40f0 * 1.5f0) + 60f0 * 0.25f0) / txp
    @test t.ffe_grow[2] == 0                       # INT((3 − 1.5 + 0.25)/4.75) = INT(0.368) = 0
    @test t.fm_prob[7] == 1.5f0 && t.fm_oldht[7] == 30f0 && t.ffe_grow[7] == -1   # members untouched
    # GROW truncates toward zero: a scorched-dominated class keeps −1 only when every weight is scorched
    t2 = FVSjl.TreeList(10)
    t2.fm_prob[1] = 1f0; t2.ffe_grow[1] = Int32(-1); t2.fm_prob[3] = 3f0; t2.ffe_grow[3] = Int32(-1)
    FVSjl._fmcmpr_class!(t2, [1, 3]); @test t2.ffe_grow[1] == -1
    t2.fm_prob[4] = 1f0; t2.ffe_grow[4] = Int32(-1); t2.fm_prob[6] = 0.5f0; t2.ffe_grow[6] = Int32(1)
    FVSjl._fmcmpr_class!(t2, [4, 6]); @test t2.ffe_grow[4] == 0     # INT(−0.5/1.5) = 0, not −1
    # ΣFMPROB = 0 (e.g. RDMN1's cycle-0 COMPRS before any FMSDIT): everything zeroed, GROW = 0 (fmcmpr.f:99-107)
    t3 = FVSjl.TreeList(10)
    t3.fm_oldht[2] = 33f0; t3.ffe_crownw[4, 2] = 7f0; t3.ffe_oldcrw[2, 2] = 1f0
    FVSjl._fmcmpr_class!(t3, [2, 5])
    @test t3.fm_prob[2] == 0f0 && t3.fm_oldht[2] == 0f0 && t3.ffe_crownw[4, 2] == 0f0 && t3.ffe_oldcrw[2, 2] == 0f0
    @test t3.ffe_grow[2] == 0
end

@testset "FMCMPR + EC slot-14 vs live FVS<v>_up" begin
    for (root, v) in ((_FMC_ROOT, "sn"), (_FMC_ROOT, "ls"), (_FMC_ROOT, "ie"), (_FMC_ROOT, "ec"),
                      (joinpath(_FMC_ROOT, "escprs"), "ls"))
        stems = kcase_stems(root, v)
        @test !isempty(stems)
        for stem in stems
            @testset "$stem" begin
                ms, crashed, err = run_kcase(root, v, stem)
                isempty(ms) || foreach(m -> println("  MISMATCH ", key_str(m), " gold=", m.gold, " jl=", m.got), first(ms, 12))
                @test isempty(ms)
            end
        end
    end
end
end # module
