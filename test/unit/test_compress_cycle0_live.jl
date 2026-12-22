# test_compress_cycle0_live.jl — COMPRESS at the inventory year (the cycle-1 COMCUP compression) vs FVSie_up.
#
# COMPRS classifies on DG(I) (comprs.f:187/197) and PROB-weights it into the class record (comprs.f:800-929). At the
# first cycle DG still holds the LSTART dgdriv.f DO-220 DG (the measured increment, 0 at HT<=4.5, else the calibration
# dub); jl keeps that lazily in the calibration stash, so COMPRS read jl's input increments (0 here) — MEASURED by an
# instrumented comprs.f: live DG 1.0125/1.2331/0.3577… on records 1-3, jl 0 ⇒ different classes ⇒ cycle-1 Acc 24 vs 25,
# Mort 16 vs 15, 2012 TCuFt 1867 vs 1875. The merged DG is then cycle 1's WK1 (dgdriv.f WK1(I)=DG(I)).
#
#   ie_compress_inv  IE3 synthetic stand (2870 records, no DG measured), COMPRESS 2002 to 100 records, no keywords else.

using Test, FVSjl, SQLite, DBInterface
const _C0_FX = joinpath(@__DIR__, "..", "fixtures", "compress_cycle0")

@testset "COMPRESS at the inventory year classifies on the DO-220 DG (FVSie_up)" begin
    k = "ie_compress_inv"; dir = mktempdir()
    for ext in (".key", ".tre"); cp(joinpath(_C0_FX, k * ext), joinpath(dir, k * ext)); end
    txt = cd(() -> FVSjl.run_keyfile(k * ".key"; variant = FVSjl.InlandEmpire(), output = :sum), dir)
    @test String.(filter(!isempty, split(txt, '\n'))[2:end]) == filter(!isempty, readlines(joinpath(_C0_FX, k * ".live.sum")))
    db = SQLite.DB(joinpath(dir, k * ".db"))
    try
        tl = Dict((Int(r.Year), Int(r.TreeIndex)) => (Float64(r.TPA), Float64(r.DBH), Float64(r.Ht)) for r in
                  DBInterface.execute(db, "SELECT Year,TreeIndex,TPA,DBH,Ht FROM FVS_TreeList"))
        n = 0; bad = 0
        for ln in eachline(joinpath(_C0_FX, k * "_tl_live.csv"))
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
