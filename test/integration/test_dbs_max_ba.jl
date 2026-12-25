# test_dbs_max_ba.jl — FVS_STANDINIT MAX_BA / MAX_SDI (dbsstandin.f:790-799) vs the strict oracle.
#
# MAX_BA ⇒ BAMAX and, when > 0, LBAMAX: SDICAL then keeps the user BAMAX and returns XMAX = BAMAX/(0.5454154·PMSDIU)
# (sdical.f:203-209). MAX_SDI ⇒ SDIDEF of every species (SITSET fills only SDIDEF ≤ 0). jl read neither column until
# 2026-12-23. Fixture: test/fixtures/dbmax_cr (2 CR FIA stands; see PROVENANCE.toml). The limits are set to binding
# values (live .sum changes in 5 of 6 rows vs the same stands without them), and every .sum row must equal the oracle's.

using Test, FVSjl, SQLite, DBInterface

const _DBMAX_DIR = joinpath(@__DIR__, "..", "fixtures", "dbmax_cr")
_dbmax_rows(t) = [split(strip(l)) for l in split(t, "\n") if occursin(r"^(19|20)\d\d ", strip(l))]

@testset "FVS_STANDINIT MAX_BA / MAX_SDI vs strict oracle (CR)" begin
    base = joinpath(_DBMAX_DIR, "cr2.db")
    if !isfile(base)
        @test_skip "dbmax_cr fixture not available"
    else
        for (tag, mb, ms) in (("ba", 60.0, missing), ("sdi", missing, 150.0), ("both", 70.0, 160.0))
            dir = mktempdir(); db = joinpath(dir, "$tag.db"); cp(base, db)
            d = SQLite.DB(db)
            DBInterface.execute(d, "UPDATE FVS_STANDINIT_COND SET MAX_BA = ?, MAX_SDI = ?", (mb, ms))
            SQLite.close(d)
            for cn in ("77916881020004", "86134784010661")
                key = joinpath(dir, "$cn.key")
                write(key, """
STDIDENT
$cn
DATABASE
DSNin
$db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
NUMCYCLE         5.0

ECHOSUM
PROCESS
STOP
""")
                @testset "$tag $cn" begin
                    jl = _dbmax_rows(FVSjl.run_keyfile(key; variant = FVSjl.CentralRockies()))
                    ft = _dbmax_rows(read(joinpath(_DBMAX_DIR, "$(tag)_$cn.sum.save"), String))
                    @test length(jl) == length(ft) > 0
                    @test all(jl[k] == ft[k] for k in 1:min(length(jl), length(ft)))
                end
            end
        end
    end
end
