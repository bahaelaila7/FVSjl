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
#   ie_cc_empty  the same with DESIGN 60 points (10 inventory-empty points; TREEDATA carries no point slope, so the
#                esplt2.f empty-point resolution has nothing to resolve here — ie_cc_fia covers it)
#   ie_cc_noauto ie_cc + ESTAB NOAUTALY/NOINGROW: a clearcut stand is not bare, and with the automatic tallies off live
#                runs no tally at all. (The removed `_bare` cycle-1 `trees.n == 0` catch is an equivalent mutant here and
#                passes too — past that gate every ie_autoes_schedule! rule keys on LAUTAL/LINGRW — so this case pins the
#                behaviour, not that line.)
#   ie_cc_fia    DATABASE input (ie_cc_fia.db = tiered IE FIA stand 51032748020004 with point 3's tree rows removed: 4
#                inventory points, 3 with trees, stand slope 25%): THINDBH 2011 clearcut. esplt2.f:216-227 resolves the
#                empty point's PSLO/PASP to the stand XXSLP/XXASP whenever IPTKNT>0 — an inventory property, NOT the
#                post-clearcut s.trees.n > 0 (the reader's 0 would un-suppress ESTPP's −2.76·PSLO term on that point)
#   kt_cc        KT, STDINFO location 11406001, THINDBH 1990 (inventory-year) clearcut, NTALLY=1 disturbance tally (FVSkt_up).
#                estab.f:212-218 matches the KODFOR FORKOD left (kt/forkod.f:170 KODFOR=JFOR(IFOR) = 114 ⇒ IFORCD ⇒ IFO 14);
#                jl fed the raw 11406001 ⇒ IFO 4 ⇒ every ESPADV/ESPSUB/ESPXCS forest term wrong (2000 TPA 933 vs 897)
#   em_cc        EM, the same clearcut stand (aspen sprouts + the disturbance tally, FVSem_up). Two mechanisms:
#                (a) HCOR: the LSTART calibration's raw small-tree HCOR (DF 1.37) stays in effect for a species absent at
#                    the cycle-1 DGDRIV (dgdriv.f:188-189 skips it), so ESGENT's REGENT(LESTB) grows the new DF with it;
#                    jl's attenuated copy started at 0 (regen HTG 0.1 vs live 0.1368)
#                (b) ESPREP (estab.f:370) reads /PLOT/ BA of the gradd.f:192 DENSE — 0 after the clearcut; jl summed the
#                    fresh ESUCKR aspen sprouts (9.54) ⇒ wrong PNONE/PMECH/PBURN ⇒ wrong per-plot IPREP
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _ECI_FX = joinpath(@__DIR__, "..", "fixtures", "estab_clearcut_inadv")

@testset "cycle-1 clearcut + AUTOES tallies == FVS$(lowercase(v))_up: $k" for (k, v) in
        (("ie_cc", "IE"), ("ie_cc_empty", "IE"), ("ie_cc_noauto", "IE"), ("ie_cc_fia", "IE"),
         ("kt_cc", "KT"), ("em_cc", "EM"))
    live_sum_tl_check(_ECI_FX, k, variant_from_code(v))
end
