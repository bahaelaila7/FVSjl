# FVS_TreeList TreeId (dbstrls.f:166-174).
# 1. .tre input: intree.f:185 `READ (RECORD,TREFMT)` is an internal READ with BLANK='NULL' — blanks inside a numeric
#    field are ignored. The default TREEFMT reads IDTREE as `T1,I7` across the plot and tree columns, so "   1  3"
#    is IDTREE 13. jl's strict parse returned 0 for every such record (TreeId '0'). Expected ids = live FVSem_up
#    FVS_TreeList of test/fixtures/thinmist/em_ctl at 1990.
# 2. ES/CM ids: WRITE(TID,'(''ES'',I6.6)') IDTREE-IDCMP1 overflows to 'ES******' past 999999 (live FVSem_up FIA
#    1807152569290487, 2024).
using Test
using FVSjl
using SQLite, DBInterface

@testset "TreeId: BLANK=NULL .tre ids + I6.6 overflow" begin
    flds = FVSjl.parse_tree_format("(I4,T1,I7,F6.0,I1,A3,F4.1,F3.1,2F3.0,F4.1,I1,3(I2,I2),2I1,I2,2I3,2I1,F3.0)")
    r = FVSjl.parse_tree_record(flds, "   1  3     20DF 13.1    56       433 1")
    @test r.plot == 1 && r.id == 13 && r.dbh == 13.1f0
    @test FVSjl._fvs_tree_id(16918002) == "ES******"
    @test FVSjl._fvs_tree_id(10000386) == "ES000386"
    @test FVSjl._fvs_tree_id(20000012) == "CM000012"
    @test FVSjl._fvs_tree_id(110) == "110"

    fix = joinpath(@__DIR__, "..", "fixtures", "thinmist")
    dir = mktempdir()
    cp(joinpath(fix, "em_ctl.tre"), joinpath(dir, "em_ctl.tre"))
    key = joinpath(dir, "em_ctl.key")
    # DSNOUT must precede STDINFO: forest 303 raises FVS03 in EM, and ERRGRO → DBSERROR → DBSCASE(1) opens the case, after
    # which DSNOUT is refused (FVS16) — MEASURED FVSem_up writes FVSOut.db for the DSNOUT-after-STDINFO form of this key.
    txt = "DATABASE\nDSNOut\n$(joinpath(dir, "out.db"))\nTREELIDB         2.0\nEND\n" *
          replace(read(joinpath(fix, "em_ctl.key"), String), "ECHOSUM" => "TREELIST         0.0\nECHOSUM")
    write(key, txt)
    cd(() -> FVSjl.run_keyfile(key; variant = FVSjl.EasternMontana()), dir)
    db = SQLite.DB(joinpath(dir, "out.db"))
    ids = [String(r.TreeId) for r in DBInterface.execute(db,
           "SELECT TreeId FROM FVS_TreeList WHERE Year = 1990 ORDER BY TreeIndex")]
    @test ids == [string(p, k) for p in 1:3 for k in 1:10]   # live: '11','12',…,'110','21',…,'310'
end
