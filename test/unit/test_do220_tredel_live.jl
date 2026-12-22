# test_do220_tredel_live.jl — the LSTART DO-220 DG follows its record through an inventory-year TREDEL.
#
# dgdriv.f DO 220 (ie/dgdriv.f:755-795; kt/tt/ci/bc/on/em the same) leaves DG(I) on every inventory record; cycle 1's
# DGDRIV copies it into WK1 (dgdriv.f DO 5 WK1(I)=DG(I)), read by the Hamilton MORTS vigor G and the WRD RDPR
# Live_Merch_CuFt. DG is a tree attribute TREMOV moves, so a thin in the inventory year (CUTS → TREDEL swap-from-end,
# before cycle 1's DGDRIV) keeps each survivor's DO-220 DG. jl derives that DG per record from the calibration stash
# (calib.dub_wk2/dub_wk3), which now follows its record through TREDEL/COMCUP (_record_move_hook/_dub_stash_trim!);
# before, the compacted list no longer matched the stash length, the cycle-1 loads were skipped and WK1 fell to 0
# (MEASURED: this IE fixture's 2012 row BA 152 / TCuFt 1224 / BdFt 5129 jl vs 151 / 1223 / 5127 FVSie_up; FVStt_up
# rootdis TTSP1 RD_Sum 2012 Live_Merch_CuFt 11.813 live vs 0 jl).
#
#   ie_thin_wk1   synthetic IE stand (tally_dsdat/ie_tallyone_dsd.tre), THINDBH 2002 0 999 1.0 WL (all WL removed at
#                 the inventory year), AUTOES on. Expectation = the FVSie_up .sum rows of the inventory row and cycle 1.
#                 Later rows are NOT asserted: a separate residual on record 10 (a 1.3" missing-height PP) drifts
#                 1e-6..5e-5 after the thin in IE and TT alike, with or without this fix (open, port-escprs-followups).

using Test, FVSjl
const _DT_FX = joinpath(@__DIR__, "..", "fixtures", "do220_tredel")

@testset "DO-220 DG follows its record through an inventory-year TREDEL (.sum vs FVSie_up)" begin
    stem = "ie_thin_wk1"
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_DT_FX, stem * ext), joinpath(dir, stem * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(stem * ".key"; variant = FVSjl.InlandEmpire(), output = :sum), dir)
    jl = String.(filter(!isempty, split(txt, '\n'))[2:end])
    live = filter(!isempty, readlines(joinpath(_DT_FX, stem * ".live.sum")))
    @test length(jl) == length(live)
    for k in 1:2                                     # 2002 inventory row + the cycle-1 (2012) row
        @test jl[k] == live[k]
    end
end

# The record-following itself (the oracle rows above only see the records whose WK1 bites): run the real inventory
# setup + the cycle-1 CUTS (THINDBH → TREDEL swap-from-end) and check every survivor still carries ITS OWN DO-220
# stash entry (keyed by IDTREE), the stash trimmed to the survivors.
@testset "DO-220 stash follows TREMOV through the inventory-year thin" begin
    stem = "ie_thin_wk1"
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_DT_FX, stem * ext), joinpath(dir, stem * ext)); end
    cd(dir) do
        for s in FVSjl.each_stand(stem * ".key"; variant = FVSjl.InlandEmpire())
            FVSjl.notre!(s); FVSjl.setup_growth!(s); FVSjl.compute_volumes!(s)
            t, c = s.trees, s.calib
            n0 = t.n
            @test length(c.dub_wk2) == n0 && length(c.dub_wk3) == n0
            before = Dict(t.tree_id[i] => (c.dub_wk2[i], c.dub_wk3[i]) for i in 1:n0)
            FVSjl.cuts_entry_tredel!(s)
            FVSjl.cuts!(s; fint = s.control.growth_fint)
            @test t.n < n0                                         # the WL thin removed records
            @test length(c.dub_wk2) == t.n && length(c.dub_wk3) == t.n
            @test all(i -> before[t.tree_id[i]] == (c.dub_wk2[i], c.dub_wk3[i]), 1:t.n)
        end
    end
end
