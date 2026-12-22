# test_tt_regent_rdnext_live.jl — TT REGENT subcycle density feedback RDNEXT(J+1) (tt/regent.f:581-586) vs FVStt_up.
#
# CCFCAL returns CCFT·P (tt/ccfcal.f:166), so FVS forms KY·(C1·P−C2·P)… with P applied to each CCF before the difference;
# jl applied P after it, (C2−C1)/10·P. Instrumented regent.f (ttrb, cycle 2): RDJ(2) live 0x422875D6, jl 0x422875D5 ⇒
# PPCCF 0x3F909F85/84 ⇒ subcycle-2 TPCCF 1-2 ULP ⇒ SMHTGF HTG 1-16 ULP on 13 small trees ⇒ 118 TreeList cells
# (2022/2032, ≤3e-6 rel).
#
#   tt_regent_rdnext  the WRD ttrb stand (ESTAB PLANT LP 2005, RDIN Armillaria) with TREELIDB: .sum + every TreeList
#                     TPA/DBH/Ht bit-exact.

using Test, FVSjl
include(joinpath(@__DIR__, "live_sum_tl.jl"))

@testset "TT REGENT RDNEXT small-tree feedback carries CCFCAL's ·P (FVStt_up)" begin
    live_sum_tl_check(joinpath(@__DIR__, "..", "fixtures", "tt_regent_rdnext"), "tt_regent_rdnext", FVSjl.Teton())
end
