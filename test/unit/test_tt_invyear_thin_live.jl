# test_tt_invyear_thin_live.jl — TT thinned in the inventory year (cycle 1) vs FVStt_up: .sum + every FVS_TreeList
# TPA/DBH/Ht, Float32-exact.
#
# Two seams the first-cycle thin reaches:
#  * IND: cycle 1 reads CRATET's IND (bm_cratet_ind!) only until CUTS re-sorts it — cuts.f:301-302 / :1839-1840
#    `RDPSRT(ITRN,DBH,IND,.TRUE.)` after a TREDEL that deleted records. The post-thin DENSE (grincr.f:305-312) and the
#    cycle's DGF therefore build PCT over the FRESH sort; jl kept CRATET's IND for its first grow-cycle DENSE, so tied
#    DBHs took other percentiles (MEASURED dense.f:274 PCT(2) 0x429C8931 live, 0x4299D328 jl ⇒ DF DG).
#  * MORCON: the PP (CI-variant) Hamilton mortality's REIN/GMULT are REAL*4 expressions (tt/morts.f:1192-1197), not the
#    rounded decimals jl carried (REIN(2) 0.98042 vs 0.98047686 = 0x3F7B0088; REIN(1) 63 ULP; GMULT(2) 1 ULP). After an ES
#    thin RZ < 0, so RIPP = RIP no longer hid the difference (MEASURED ttmrt.f TOKILL 0x3FCF3F73 live, 0x3FCF3E81 jl).
#
#   tt_ivthin_as  THINDBH 2002 of all AS     tt_ivthin_es  THINDBH 2002 of all ES (PP RZ < 0)
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _TIT_FX = joinpath(@__DIR__, "..", "fixtures", "tt_invyear_thin")

@testset "TT inventory-year thin == FVStt_up: $k" for k in ("tt_ivthin_as", "tt_ivthin_es")
    live_sum_tl_check(_TIT_FX, k, FVSjl.Teton())
end
