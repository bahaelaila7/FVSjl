# test_besttree_immunity_live.jl — ESFLTR "best" trees are immune to mortality in OP and BC (vs FVSop_up / FVSbc_up).
#
# A TALLYONE scheduled within 20 years of the inventory makes ESFLTR flag up to four best small trees per plot with
# IESTAT = disturbance date + 20 (strp/esfltr.f); op/morts.f:464-471 and canada/bc/morts.f:649-655 then scale their rate by
# X·(1−XCHECK), XCHECK = clamp((IESTAT−IY(ICYC))/FINT, 0, 1) (besttree_mort_x!, shared with ie/em/kt/ci/tt/ak/wc). jl's OP
# and BC mortality had X=1 — the BC MORTMULT window was missing as well (morts.f:642-643). Without the immunity: OP
# 15072502010497 90 FVS_Summary cells off, OP 374608587489998 93, BC Fir.20 79 FVS_Summary_Metric cells.
#
# Stands are the tiered FIA sub-DBs (test/fixtures/tiered/{op,bc}/stands.db), regime "none" + ESTAB <inv>/TALLYONE <inv+5> <inv>.

using Test, FVSjl, SQLite, DBInterface
const _BT_FX = joinpath(@__DIR__, "..", "fixtures", "besttree_immunity")
const _BT_TI = joinpath(@__DIR__, "..", "fixtures", "tiered")

@testset "ESFLTR best-tree mortality immunity == live: $stem" for (stem, v, variant, tab, tpa) in (
        ("op_15072502010497", "op", FVSjl.Olympic(), "FVS_TreeList", "TPA"),
        ("op_374608587489998", "op", FVSjl.Olympic(), "FVS_TreeList", "TPA"),
        ("bc_Fir20", "bc", FVSjl.BritishColumbia(), "FVS_TreeList_Metric", "TPH"))
    dir = mktempdir()
    cp(joinpath(_BT_FX, stem * ".key"), joinpath(dir, "k.key"))
    cp(joinpath(_BT_TI, v, "stands.db"), joinpath(dir, "stands.db"))
    txt = cd(() -> FVSjl.run_keyfile("k.key"; variant = variant, output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_BT_FX, stem * ".live.sum")))
    db = SQLite.DB(joinpath(dir, "out.db"))
    try
        tl = Dict((Int(r[1]), Int(r[2])) => (Float64(r[3]), Float64(r[4]), Float64(r[5])) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,$tpa,DBH,Ht FROM $tab"))
        n = 0; bad = 0
        for ln in eachline(joinpath(_BT_FX, stem * "_tl_live.csv"))
            startswith(ln, "#") && continue
            f = split(ln, ','); n += 1
            get(tl, (parse(Int, f[1]), parse(Int, f[2])), nothing) ==
                (parse(Float64, f[3]), parse(Float64, f[4]), parse(Float64, f[5])) || (bad += 1)
        end
        @test length(tl) == n
        @test bad == 0
    finally
        DBInterface.close!(db)
    end
end
