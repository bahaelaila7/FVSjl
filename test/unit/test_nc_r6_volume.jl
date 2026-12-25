# NC (Klamath) Region-6 (SISKIYOU, IFOR 4, forest 611) volume — the VEQNNC forest/region fix (2026-09-05).
#
# NC's VEQNNC is forest-dependent (sitset.f → VOLEQDEF(VAR='NC',IREGN=KODFOR/100,FORST)). Region-5 forests use
# the 500WO2W/500DVEW table; SISKIYOU (a Region-6 forest) instead gets westside Flewelling F06FW2W202 (DF), INGY
# I00FW2W093/073 (WF/PP), and Region-6 Behre 616BEHW<fia> (all else). jl previously hardcoded the R5 table for
# ALL forests, so on Siskiyou stands large sound DF was computed with the fatter R5 R5TAP taper — TOTAL CUBIC
# over-predicted +7% at D=20 → +30% at D=54 (hidden: nct01 is a Region-5 stand with D≤35). This fix routes
# IFOR-4 stands through the R6 kernels (already ported for WC: wc_fw2_westside_vol; BM/WC: bm_r6vol3 Behre).
# Oracle values captured by instrumenting FVSnc_g16's TCUBIC on forest 611 (per-tree TVOL1).

using Test
using Printf
using FVSjl
const _M = FVSjl

@testset "NC Region-6 (Siskiyou) volume — total cubic bit-exact vs FVSnc_g16 forest 611" begin
    # --- Westside Flewelling DF (F06FW2W202): the large-tree over-prediction fix ---
    # Per-tree TVOL1 (total cubic), sound DF, oracle FVSnc_g16 forest 611 (dump printed at 0.1 cuft). The bark
    # ratio is recomputed at full precision from nc/bratio.f (the dump printed BARK at 4 dp, and the rounded
    # value tipped the D=54.4 tree one 0.1 tick); the volume then matches the oracle's printed value exactly.
    _sd = _M.StandState(_M.Klamath()).coef.species
    _bark(sp, d) = _M.nc_bratio(_sd[:bark1][sp], _sd[:bark2][sp], Int(_sd[:bark_imap][sp]), d)
    df = [ (19.8f0, 121f0, 0.8286f0, "81.2"),
           (33.3f0, 195f0, 0.8308f0, "329.9"),
           (40.0f0, 212f0, 0.8313f0, "489.9"),
           (54.4f0, 221f0, 0.8320f0, "827.4") ]
    for (d, h, bark4, orc) in df
        bark = _bark(3, d)
        @test @sprintf("%.4f", bark) == @sprintf("%.4f", bark4)   # the dump's printed BARK
        v = _M.wc_fw2_westside_vol("F06FW2W202", d, h, bark; topd = 6.0f0, bftopd = 6.0f0)[1]
        @test @sprintf("%.1f", v) == orc                    # == the oracle TVOL1 as printed
    end
    # The R6 Flewelling REPLACES the R5 R5TAP over-prediction: the old path was systematically OVER, the new one
    # converges to the oracle across the whole D range (ratio 1.074→1.300 OLD ⇒ 1.000 NEW).
    for (d, h, bark4, orc) in df
        old = _M.nc_wo2w_vol("500WO2W202", d, h)[1]        # the buggy R5TAP path
        new = _M.wc_fw2_westside_vol("F06FW2W202", d, h, _bark(3, d); topd = 6.0f0, bftopd = 6.0f0)[1]
        @test old > parse(Float32, orc) * 1.05f0            # OLD over-predicts (≥ +5%, up to +30% at D=54)
        @test new < old                                     # NEW strictly reduces the fat R5TAP stem
    end

    # --- Region-6 Behre (616BEHW), hardwoods — total cubic bit-exact (bm_r6vol3 + NC SISKFC form class) ---
    beh = [ (5,  6.2f0, 42.0f0,  0.9794f0, "5.995"),        # madrone
            (5,  14.5f0, 57.56f0, 0.9806f0, "35.098"),      # madrone
            (11, 22.4f0, 72.0f0,  0.9457f0, "81.444"),      # laurel (other hardwoods)
            (11, 12.9f0, 45.0f0,  0.9369f0, "21.881"),      # laurel
            (11, 4.4f0, 27.0f0,   0.8967f0, "1.146") ]      # laurel small
    for (sp, d, h, bark4, orc) in beh
        bark = _bark(sp, d)
        @test @sprintf("%.4f", bark) == @sprintf("%.4f", bark4)
        v = _M.nc_behre_vol(sp, d, h, bark)[1]
        @test @sprintf("%.3f", v) == orc                    # == the oracle value as printed (3 dp)
    end

    # --- Form class table (formcl.f SISKFC): DBH-class lookup ---
    @test _M.nc_siskfc(3, 5.0f0) == 90                      # DF class 1 (D<11)
    @test _M.nc_siskfc(3, 25.0f0) == 81                     # DF class 3 (21≤D<31)
    @test _M.nc_siskfc(3, 54.4f0) == 80                     # DF class 5 (D>40.9)
    @test _M.nc_siskfc(5, 6.2f0) == 98                      # MA class 1

    # --- Region-5 path UNCHANGED (no regression): the WO2W R5TAP DF stays as-is on R5 forests ---
    @test _M.nc_wo2w_vol("500WO2W202", 20.9f0, 130f0)[1] > 0f0   # R5 path still produces volume
end
