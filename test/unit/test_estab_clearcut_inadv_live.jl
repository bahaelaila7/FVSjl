# test_estab_clearcut_inadv_live.jl — a cycle-1 clearcut followed by the automatic regeneration tallies (AUTOES), no root
# disease, vs FVSie_up: .sum + every FVS_TreeList TPA/DBH/Ht, Float32-exact.
#
# INADV=1 ("advance component of the inventory is invalid", estb ESTAB) is set ONLY by ESEZCR, which vbase/initre.f:280-289
# calls when fewer than 1 projectable tree record was READ (IREC1<1; the NOTREES keyword, :2753, likewise). jl latched it
# inside the cycle-1 tally on the POST-HARVEST record count (`icyc == 1 && itrn == 0`), so a THINDBH clearcut of an
# inventoried stand looked like a bare one: the disturbance tally skipped the ESB−ESB1 inventory calibration (estab.f:319,
# 511, 579 — live DEBUG ESTAB: ESB(ACT) −2.1972, ESB1 −0.6104, PROB1 0.6651; jl PROB1 = logistic(PN 2.2730) = 0.9066) and
# every regen record came out ×1.36: 2012 TPA 1318 vs live 971. The latch now sits at stand setup on the inventory count.
#
#   ie_cc        THINDBH 2002 0-999 (everything) on a 50-point inventory, AUTOES tallies 2011/2021 + later ingrowth
#   ie_cc_empty  the same with DESIGN 60 points: 10 inventory-empty points, whose PSLO/PASP esplt2.f resolves to the stand
#                slope/aspect (IPTKNT>0 is an inventory property — not the post-clearcut s.trees.n > 0)
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _ECI_FX = joinpath(@__DIR__, "..", "fixtures", "estab_clearcut_inadv")

@testset "cycle-1 clearcut + AUTOES tallies == FVS$(lowercase(v))_up: $k" for (k, v) in
        (("ie_cc", "IE"), ("ie_cc_empty", "IE"))
    live_sum_tl_check(_ECI_FX, k, variant_from_code(v))
end
