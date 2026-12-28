# Places where FVS uses memory it never set, or writes outside an array, and FVSjl goes on with a defined value instead
# (docs/FVS_SOURCE_BUGS.md, "Undefined memory in the stand pictures and the landscape beetle model"). There is no FVS result to
# compare with; these tests fix what FVSjl does. SVIMAGES 1 has one (test_svs_engine.jl, kt/simfire_1), DMCAP too (test_bc_dmtune.jl).
using Test, FVSjl

function _um_stand()
    s = FVSjl.each_stand(joinpath(@__DIR__, "..", "fixtures", "svs", "kt0.key"); variant = FVSjl.Kootenai())[1]
    FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.svs_seed!(s.rng)
    sv = FVSjl.SVSState("um", s); s.svs = sv
    return s, sv
end

@testset "SVS: unset locals and rows outside the fire line" begin
    s, sv = _um_stand(); t = s.trees; mx = FVSjl._SV_MXDEAD
    # SVOBOL has no branch for an object that is neither tree nor snag: no overlap until a real test has set KODE
    fill!(sv.iobjtp, 0); sv.nsvobj = 1; sv.iobjtp[1] = 3; sv.is2f[1] = 1; sv.xsloc[1] = 5f0; sv.ysloc[1] = 5f0
    ipt = Int(t.plot_id[1])
    @test FVSjl._svs_overlaps(sv, s, 5f0, 5f0, 1f0, ipt, -1) == 0
    @test FVSjl._svs_overlaps(sv, s, 5f0, 5f0, 1f0, ipt, 1) == 1          # a KODE left by the object before is used, as in FVS
    # FMY2(II): 1-20 the line, 21-40 OFFSET (the same COMMON), farther out the nearest part of the line
    for k in 1:20; sv.fmy2[k] = k; sv.offset[k] = 100 + k; end
    @test [FVSjl._svs_fmy2(sv, i) for i in (-3, 0, 1, 20, 21, 40, 41, 500)] == Float32[1, 1, 1, 20, 101, 120, 20, 20]

    # SVSNAD without room: NDEAD says the list is full, but it holds two snags, one of them without an object
    fill!(sv.istatus, 0); sv.ndead = mx; sv.ilyear = 2000
    for (k, d) in ((1, 3f0), (2, 4f0))
        sv.istatus[k] = 1; sv.isnsp[k] = 2; sv.odia[k] = sv.sngdia[k] = d; sv.olen[k] = sv.snglen[k] = 20f0
        sv.crndia[k] = 5f0; sv.crnrto[k] = 40f0; sv.iyrcod[k] = 2000; sv.falldir[k] = -1f0; sv.oidtre[k] = 900 + k
    end
    fill!(sv.iobjtp, 0); sv.nsvobj = 3
    sv.iobjtp[1] = 2; sv.is2f[1] = 2                                       # the object of snag 2; snag 1 has none
    big = sortperm(t.dbh[1:t.n]; rev = true)[1:2]
    for (k, r) in zip(2:3, big); sv.iobjtp[k] = -1; sv.is2f[k] = r; end
    FVSjl._svsnad_noroom!(s, sv, 2000, [2, 3], 2, 0, 2000, 0, 10f0)
    @test sort(sv.is2f[2:3]) == [1, 2] && sv.iobjtp[2:3] == [2, 2]         # both trees took a slot of the two small snags
    @test sv.iobjtp[1] == 0                                                # and the one replaced object is gone
    @test sort(sv.odia[1:2]) == sort(t.dbh[big])
end

@testset "SVS: snag tables exist for every variant" begin
    for c in split("AK BC BM CA CI CR CS EC EM IE KT LS NC NE OC ON OP PN SN SO TT UT WC WS")
        s = FVSjl.StandState(FVSjl.variant_from_code(String(c)))
        n = FVSjl.nspecies(s.variant)
        @test all(sp -> FVSjl._svs_htx(s, sp) isa NTuple{4,Float32}, 1:n)
        @test FVSjl._snag_east_vol(s.variant) || FVSjl._ffe_west_vol(s.variant)
    end
end

@testset "Landscape beetles: cards that point outside the arrays" begin
    p = FVSjl.wwpb_ppe_init(FVSjl.InlandEmpire())
    h, b = copy(p.hspec), copy(p.bmini)
    for (i, j) in ((1, 0), (2, -5), (4, p.maxsp + 1), (1, 400)); FVSjl._wwpb_set_hspec!(p, i, j, 1); end
    @test p.hspec == h
    FVSjl._wwpb_set_hspec!(p, 4, p.maxsp, 7); @test p.ibadbb == 7          # one past the end is IBADBB, as in FVS
    FVSjl._wwpb_set_bmini!(p, FVSjl.WWPB_MXSTND, 4, 2, 5f0); @test p.bmini == b
    FVSjl._wwpb_set_bmini!(p, 1, 2, 2, 5f0); @test p.bmini != b
    # beetle type 4: the hosts of both types and of its own cards, the smaller size class, the mean of what differs
    p = FVSjl.wwpb_ppe_init(FVSjl.InlandEmpire()); p.pbspec = 4
    p.hspec[1, 7] = 1; p.hspec[2, 10] = 1; p.hspec[1, 4] = 1; p.iscmin[1:2] .= (4, 2); p.usera[1:2] .= (1f0, 3f0); p.selfa[1:2] .= 0.1f0
    FVSjl._wwpb_set_hspec!(p, 4, 3, 1); FVSjl._wwpb_set_hspec!(p, 4, p.maxsp, 1)
    FVSjl._wwpb_species!(p)
    @test findall(==(1), p.hspec[1, :]) == [3, 4, 7, 10, p.maxsp] && p.ibadbb == 0
    @test p.pbspec == 1 && p.iscmin[1] == 2 && p.usera[1] == 2f0 && p.selfa[1] == 0.1f0
end

@testset "Age flag of dead input trees" begin
    s, _ = _um_stand(); q, _ = _um_stand()
    m = length(s.trees.slot_lbirth)
    s.trees.slot_lbirth[m] = true; s.trees.slot_lbirth[m - 1] = false
    FVSjl.carry_intree_commons!(q, s)
    @test q.trees.slot_lbirth[m] && !q.trees.slot_lbirth[m - 1]
end

# INTREE has used slot ITRN+1 for a last record that is not kept: what it left there stays, the rest of the slots come from the stand before
# (carry_tree_slots!). No stand of the other tests has a reader that shows the difference.
@testset "the slot after a rejected last tree record" begin
    for own in (false, true)
        p = FVSjl.TreeList(20); t = FVSjl.TreeList(20); p.n = 6; t.n = 3
        p.height[1:6] .= 50f0; p.ht_growth[1:6] .= 2f0; p.dbh[1:6] .= 9f0; p.crown_pct[1:6] .= 40; p.cut_code[1:6] .= 1
        t.stale_ht[4] = 31f0; t.stale_htg[4] = 0.5f0; t.stale_dbh[4] = 4f0; t.stale_icr[4] = 25; t.stale_cut[4] = 0
        FVSjl.carry_tree_slots!(t, p; own_tail = own)
        slot(k) = (t.stale_ht[k], t.stale_htg[k], t.stale_dbh[k], Int(t.stale_icr[k]), Int(t.stale_cut[k]))
        @test slot(4) == (own ? (31f0, 0.5f0, 4f0, 25, 0) : (50f0, 2f0, 9f0, 40, 1))
        @test slot(5) == (50f0, 2f0, 9f0, 40, 1)
    end
end
