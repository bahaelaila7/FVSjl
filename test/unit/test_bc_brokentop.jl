# test_bc_brokentop.jl — BC .tre record layout + broken-top (ITRUNC/NORMHT) volume, vs live FVSbc_clean.
#
# bc/blkdat.f TREFMT is the metric layout (F5.1 DBH, F4.1 DG, 2F5.1 HT/THT). jl used the SN default, which
# read HT as blank and the real height as the top-kill height, so every BC tree became top-killed at its own
# height. And bc/vols.f:137-138 volumes a top-killed tree at NORMHT truncated at ITRUNC.
# Fixture: 5 trees (3 broken tops, THT 60/70/50 m), cycle-0 total/merch cubic from FVS_TreeList_Metric.
using FVSjl, Test, SQLite, DBInterface

@testset "BC tree format + broken-top volume vs FVSbc_clean" begin
    src = joinpath(@__DIR__, "..", "fixtures", "bc_brokentop")
    dir = mktempdir()
    for f in ("bctop.key", "bctop.tre"); cp(joinpath(src, f), joinpath(dir, f)); end
    cd(dir) do
        FVSjl.run_keyfile("bctop.key"; variant = FVSjl.BritishColumbia(), output = :sum)
    end
    db = SQLite.DB(joinpath(dir, "bctop.db"))
    # BC links metric/dbsqlite ⇒ FVS_TreeList_Metric (TCuM/MCuM in m³, TruncHt = INT((ITRUNC+5)·.01·FTtoM) in m)
    rows = [(r.TreeId, r.TCuM, r.MCuM, r.TruncHt) for r in
            DBInterface.execute(db, "SELECT TreeId, TCuM, MCuM, TruncHt FROM FVS_TreeList_Metric WHERE Year = 1992 ORDER BY TreeId")]
    SQLite.close(db)
    live_tcum = Dict("1" => 0.4899158477783203, "2" => 0.6418090462684631, "3" => 1.223409652709961,
                     "4" => 0.21288253366947174, "5" => 0.31424522399902344)      # FVSbc_clean TCuM (m³)
    live_mcum = Dict("3" => 1.1557263135910034)
    live_trunc_m = Dict("1" => 0, "2" => 60, "3" => 70, "4" => 0, "5" => 50)
    @test length(rows) == 5
    for (id, tcf, mcf, trh) in rows
        id = strip(id)
        @test (id, tcf) == (id, live_tcum[id])            # exact (was rtol 5e-5: ITRUNC=INT(THT·100+.5) fix, intree.f:517)
        @test (id, mcf) == (id, get(live_mcum, id, 0.0))
        @test trh == live_trunc_m[id]                      # metric TruncHt (m) — only the THT trees are top-killed
    end
end
