# test_dunn_live.jl — the Dunning site class (SITECODE field 2 ≤ 7, initre.f:9636-9648; DB SITE_INDEX ≤ 7,
# dbsstandin.f:763-772 → CALL DUNN) vs the live oracles: .sum, every FVS_TreeList TPA/DBH/Ht, and FVS_InvReference
# SiteIndex per species, exact.
#
# Only CA/OC (ca/dunn.f), NC (nc/dunn.f), SO (so/dunn.f), WS (ws/dunn.f) and ON (canada/on/dunn.f) link a real DUNN
# (bin/FVS<v>_sourceList.txt); the rest link the ie/dunn.f dummy. jl ignored the code, so SITSET defaulted every site
# index (MEASURED FVSca_up `SITECODE DF 3`: DF 56 = DUNN50(4)·1.00, jl the default 0 ⇒ SITSET's ecoclass value). WS also
# re-fanned EVERY non-site species from the site-species curve; ws/sitset.f DO 30 fills only SITEAR = 0.
#
#   ca_dunn   cat01 stand, `SITECODE DF 3`   (one species: ISISP = DF, then DUNN fills all 50)
#   nc_dunn   nct01 stand, `SITECODE ALL 2`  (all species: SITEAR untouched (≤ 5), then DUNN)
#   so_dunn   sot01 stand, `SITECODE DF 4`   (I99 DUNN99 species, the SITEAR(24) blend, SITEAR(5)/3.28083333)
#   ws_dunn   wst01 stand, `SITECODE PP 1`   (GB 21 / MC 41 special cases; the SITSET DO 30 fill-only-zero)
#   oc_dunn   ocgro stand, `SITECODE DF 3`   (OC links ca/dunn.f)
#   on_dunn   ont01 stand, `SITECODE SW 2.0` (metric: 2 m ×MtoFT = 6.56 ft ≤ 7 ⇒ canada/on/dunn.f SITEAR(ISISP) = 6.56)
#   so_dunn_db  SO FIA stand 722687117290487 with SITE_INDEX 3 (the DB path)
#   on_dunn0  ont01 stand, `SITECODE 0 2.0` (all species: canada/on/dunn.f runs with ISISP = 0 and writes SITEAR(0), the
#             /PLOT/ word before SITEAR = SDIMAX; SDICAL zeroes it before every read, so FVSon_up == an IF(ISISP.LE.0)
#             RETURN build (measured .sum/.out/TreeList identical) and jl skips the write)
# Goldens: test/fixtures/dunn/make_goldens.py.
using Test, FVSjl, SQLite, DBInterface
include(joinpath(@__DIR__, "live_sum_tl.jl"))
const _DN_FX = joinpath(@__DIR__, "..", "fixtures", "dunn")

function _dn_si_check(dir::String, k::String)
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        got = [(Int(r.SpeciesNum), Float32(r.SiteIndex)) for r in
               DBInterface.execute(db, "SELECT SpeciesNum,SiteIndex FROM FVS_InvReference ORDER BY SpeciesNum")]
        want = [(parse(Int, f[1]), Float32(parse(Float64, f[2]))) for f in split.(readlines(joinpath(_DN_FX, k * ".siteindex.tsv")), '\t')]
        @test got == want
    finally
        DBInterface.close!(db)
    end
end

@testset "DUNN Dunning site class (SITECODE ≤ 7) == FVS<v>_up: $k" for (k, v) in
        (("ca_dunn", FVSjl.CentralCalifornia()), ("nc_dunn", FVSjl.Klamath()), ("so_dunn", FVSjl.SouthCentralOregon()),
         ("ws_dunn", FVSjl.WestSierra()), ("oc_dunn", FVSjl.OregonCoast()))
    dir = live_sum_tl_check(_DN_FX, k, v)
    _dn_si_check(dir, k)
end

# ON: metric report tables (FVS_TreeList_East_Metric TPH/DBH/Ht).
@testset "DUNN Ontario (canada/on/dunn.f SITEAR(ISISP) = SS) == FVSon_up: $k" for k in ("on_dunn", "on_dunn0")
    dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_DN_FX, k * ext), joinpath(dir, k * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = FVSjl.Ontario(), output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_DN_FX, k * ".live.sum")))
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        tl = Dict((Int(r.Year), Int(r.TreeIndex)) => (Float64(r.TPH), Float64(r.DBH), Float64(r.Ht)) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,TPH,DBH,Ht FROM FVS_TreeList_East_Metric"))
        want = [(parse(Int, f[1]), parse(Int, f[2])) => (parse(Float64, f[3]), parse(Float64, f[4]), parse(Float64, f[5]))
                for f in split.(filter(l -> !startswith(l, "#"), readlines(joinpath(_DN_FX, k * "_tl_live.csv"))), ',')]
        @test length(tl) == length(want)
        @test all(get(tl, a, nothing) == b for (a, b) in want)
    finally
        DBInterface.close!(db)
    end
    _dn_si_check(dir, k)
end

# The DB path: FVS_STANDINIT SITE_INDEX ≤ 7 ⇒ CALL DUNN(SITE_INDEX) (dbsstandin.f:763-772).
@testset "DUNN via FVS_STANDINIT SITE_INDEX ≤ 7 == FVSso_up" begin
    k = "so_dunn_db"; dir = mktempdir()
    for ext in (".key", ".db"); cp(joinpath(_DN_FX, k * ext), joinpath(dir, k * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = FVSjl.SouthCentralOregon(), output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_DN_FX, k * ".live.sum")))
    db = SQLite.DB(joinpath(dir, "FVSOut.db"))
    try
        tl = Dict((Int(r.Year), Int(r.TreeIndex)) => (Float64(r.TPA), Float64(r.DBH), Float64(r.Ht)) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,TPA,DBH,Ht FROM FVS_TreeList"))
        want = [(parse(Int, f[1]), parse(Int, f[2])) => (parse(Float64, f[3]), parse(Float64, f[4]), parse(Float64, f[5]))
                for f in split.(filter(l -> !startswith(l, "#"), readlines(joinpath(_DN_FX, k * "_tl_live.csv"))), ',')]
        @test length(tl) == length(want)
        @test all(get(tl, a, nothing) == b for (a, b) in want)
    finally
        DBInterface.close!(db)
    end
    _dn_si_check(dir, k)
end
