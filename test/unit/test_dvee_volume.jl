# R9 Gevorkiantz '90xDVEE' kernels (volume/NVEL r9vol.f R9VOL, r9init.f R9_MHTS, voleqdef.f R9_EQN). End-to-end coverage vs the
# strict oracles is test/integration/test_dvee.jl; these pin the kernels' own branches.
@testset "DVEE (R9 Gevorkiantz) kernels" begin
    # R9_EQN binary search (voleqdef.f:2250-2310): identity, surrogate (CS 057→068, NE 998→004), and a code missing from
    # the table ⇒ ERRFLAG + the LAST entry (CS 999, LS 999, NE 999).
    @test FVSjl.r9_dvee_volspp("CS", 110) == 110
    @test FVSjl.r9_dvee_volspp("CS", 57) == 68
    @test FVSjl.r9_dvee_volspp("NE", 998) == 4
    @test FVSjl.r9_dvee_volspp("LS", 760) == 766
    @test FVSjl.r9_dvee_volspp("CS", 1) == 999
    @test FVSjl.r9_dvee_volspp("NE", 5000) == 4            # NE table ends FIA 998 → volume species 004
    # R9_MHTS: below its own DBHMIN ⇒ 0/0; PROD '02' ⇒ HT1PRD 0; a species without R9INIT coefficients ⇒ 0/0.
    @test FVSjl._r9_mhts(110, 5, 3.9f0, 30f0, false, 4f0) == (0f0, 0f0)
    @test FVSjl._r9_mhts(110, 5, 12f0, 60f0, false, 7.6f0)[1] == 0f0
    @test FVSjl._r9_mhts(110, 5, 12f0, 60f0, true, 7.6f0)[1] > 0f0
    @test FVSjl._r9_mhts(999, 5, 12f0, 60f0, true, 7.6f0) == (0f0, 0f0)
    # board table selection: VOLEQ(1:3) first, then IFORST (r9vol.f:91-279)
    @test FVSjl._dvee_bf_table(901, 4, 110) == 1
    @test FVSjl._dvee_bf_table(900, 4, 110) == 2
    @test FVSjl._dvee_bf_table(900, 19, 110) == 3
    @test FVSjl._dvee_bf_table(900, 22, 110) == 4
    @test FVSjl._dvee_bf_table(900, 21, 316) == 5
    @test FVSjl._dvee_bf_table(900, 21, 12) == 6
    @test FVSjl._dvee_bf_table(900, 1, 12) == 0
    # TABLE A never sets VOL(10); B-F copy VOL(2) (r9vol.f:143/183/218/253/279)
    a = FVSjl.r9vol_dvee(125, 901, 9, 14f0, 70f0, true, 7.6f0; bfpflg = true, spflg = false)
    b = FVSjl.r9vol_dvee(125, 902, 4, 14f0, 70f0, true, 7.6f0; bfpflg = true, spflg = false)
    @test a[2] > 0f0 && a[5] == 0f0
    @test b[2] > 0f0 && b[5] == b[2]
    @test a[2] == round(a[2]) && b[2] == round(b[2])      # DVEST ANINT
    # the board CF carries into the sawlog cubic when the cubic CF chain has no branch for the species (CF set once)
    s110 = FVSjl.r9vol_dvee(110, 900, 5, 14f0, 70f0, true, 7.6f0; bfpflg = true, spflg = true)
    n110 = FVSjl.r9vol_dvee(110, 900, 5, 14f0, 70f0, true, 7.6f0; bfpflg = false, spflg = true)
    @test s110[3] != n110[3] && isapprox(s110[3], 0.95f0 * n110[3]; rtol = 1f-6)   # 110 @14" (cubic chain: no branch) ⇒ TABLE B CF 0.95
end

@testset "deprecated VOLUME/BFVOLUME methods ⇒ 6 (FVS48/FVS47) except BC/ON; TWIGCF clamps" begin
    kw(n, m) = FVSjl._decode_keyword(rpad(n, 10) * lpad("0", 10) * lpad("ALL", 10) * " "^40 * lpad(string(m), 10))
    for (v, remap) in ((FVSjl.CentralStates(), true), (FVSjl.InlandEmpire(), true), (FVSjl.BritishColumbia(), false),
                       (FVSjl.Ontario(), false))
        s = FVSjl.StandState(v)
        FVSjl.kw_volume!(s, kw("VOLUME", 8)); FVSjl.kw_bfvolume!(s, kw("BFVOLUME", 7))
        @test s.control.sp_methc[1] == (remap ? 6 : 8)
        @test s.control.sp_methb[1] == (remap ? 6 : 7)
        s2 = FVSjl.StandState(v)
        FVSjl.kw_volume!(s2, kw("VOLUME", 5)); FVSjl.kw_bfvolume!(s2, kw("BFVOLUME", 9))
        @test (s2.control.sp_methc[1], s2.control.sp_methb[1]) == (5, 9)
    end
    # NE: BH ≤ 0 (D ≤ TOPD) ⇒ VN = VM = 0; CS/LS: VM only for IMC ≤ 1 and D ≥ BFMIND; LS IMC 2 ⇒ ×LSC1
    @test FVSjl.twigcf(FVSjl.Northeast(), 1, 40f0, 3f0, 1, 60f0, 9f0, 4f0, 7.6f0) == (0f0, 0f0)
    a = FVSjl.twigcf(FVSjl.CentralStates(), 1, 60f0, 12f0, 1, 65f0, 9f0, 4f0, 7.6f0)
    c = FVSjl.twigcf(FVSjl.CentralStates(), 1, 60f0, 12f0, 2, 65f0, 9f0, 4f0, 7.6f0)
    @test a[2] > 0f0 && c[2] == 0f0 && a[1] != c[1]
    l1 = FVSjl.twigcf(FVSjl.LakeStates(), 1, 60f0, 12f0, 0, 60f0, 9f0, 4f0, 7.6f0)
    l2 = FVSjl.twigcf(FVSjl.LakeStates(), 1, 60f0, 12f0, 2, 60f0, 9f0, 4f0, 7.6f0)
    @test l2[1] == FVSjl._TWIGCF_LS[1][9] * l1[1] && l2[2] == 0f0 && l1[2] > 0f0
end
