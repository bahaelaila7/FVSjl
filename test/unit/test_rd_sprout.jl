# test_rd_sprout.jl — stump sprouts enter the root disease model as established trees do (docs/patches/esuckr_root_disease.patch).
#
# FVS calls RDESTB for the trees of ESTAB, not for the sprouts of ESUCKR. A sprout then has the root disease of the tree that had its
# record before, or stands outside all disease centers. Corrected: uninfected, inside and outside the centers by their areas
# (docs/FVS_SOURCE_BUGS.md; Frankel 1998, PSW-GTR-165, section 4.3).
#
#   ttsp  synthetic TT stand; every aspen record is cut in 2002 ⇒ every aspen record alive after cycle 1 is a sprout, in a new place.
#   A sprout in the place of an infected tree: NC-21-6 in test_sweep_trial.jl.

using Test, FVSjl, SQLite, DBInterface
const _RS_FX = joinpath(@__DIR__, "..", "fixtures", "rd_sprout")

@testset "sprouts in the root disease model" begin
    dir = mktempdir(); cp(joinpath(_RS_FX, "ttsp.tre"), joinpath(dir, "ttsp.tre"))
    key = replace(read(joinpath(_RS_FX, "ttsp.key"), String), "PROCESS" => "DATABASE\nDSNOUT\nout.db\nSUMMARY\nRDSUM\nEND\nPROCESS"; count = 1)
    write(joinpath(dir, "ttsp.key"), key)
    cd(() -> FVSjl.run_keyfile("ttsp.key"; variant = FVSjl.Teton()), dir)
    db = SQLite.DB(joinpath(dir, "out.db"))
    col(c) = [Float32(r[1]) for r in DBInterface.execute(db, "SELECT $c FROM FVS_RD_Sum ORDER BY Year")]
    # FVStt with the correction; without it UnInf_TPA is 30.2, 60.8 and 83.2 after the cut, of 353, 343 and 334 trees per acre
    @test col("UnInf_TPA") == Float32[62.900421142578125, 324.6235046386719, 309.1972961425781, 298.5983581542969]
    @test col("Inf_TPA") == Float32[31.450225830078125, 14.482281684875488, 7.645346641540527, 4.641517639160156]
    @test col("RD_Area") == Float32[10.026666641235352, 10.880000114440918, 11.84000015258789, 13.315555572509766]
end
