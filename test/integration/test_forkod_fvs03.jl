# test_forkod_fvs03.jl — FORKOD's FVS03 (every variant's forkod.f `CALL ERRGRO(.TRUE.,3)`) and the DBS case/DSNOUT
# semantics an ERRGRO drives, vs the strict oracles (fixtures/forkod_fvs03, make_goldens.py).
#
#   probe_<v>  one NOTREES stand per forest code (accepted, rejected, blank; ascending — AK's SAVEd FORFOUND stops
#              FVS03 after the run's first JFOR match): FVS_Error + FVS_Cases + per-stand table row counts.
#   dsn_after_warn  OP STDINFO with an unknown forest before DATABASE ⇒ DBSERROR forces the case into FVSOut.db, the
#              later DSNOUT is refused (FVS16) and every table lands in FVSOut.db (the named DSNOUT is never created).
#   two_stand  OP: DSNOUT stays open across stands; stand 2 (no DATABASE block) adds only its forced case + FVS14 row.

using Test, FVSjl, SQLite

const _FK_DIR = joinpath(@__DIR__, "..", "fixtures", "forkod_fvs03")
const _FK_VAR = Dict("ak" => FVSjl.SoutheastAlaska(), "bm" => FVSjl.BlueMountains(), "ca" => FVSjl.CentralCalifornia(),
    "ci" => FVSjl.CentralIdaho(), "cr" => FVSjl.CentralRockies(), "cs" => FVSjl.CentralStates(), "ec" => FVSjl.EastCascades(),
    "em" => FVSjl.EasternMontana(), "ie" => FVSjl.InlandEmpire(), "kt" => FVSjl.Kootenai(), "ls" => FVSjl.LakeStates(),
    "nc" => FVSjl.Klamath(), "ne" => FVSjl.Northeast(), "oc" => FVSjl.OregonCoast(), "on" => FVSjl.Ontario(),
    "op" => FVSjl.Olympic(), "pn" => FVSjl.PacificNorthwest(), "sn" => FVSjl.Southern(), "so" => FVSjl.SouthCentralOregon(),
    "tt" => FVSjl.Teton(), "ut" => FVSjl.Utah(), "wc" => FVSjl.WestCascades(), "ws" => FVSjl.WestSierra())

function _fk_rows(db)
    d = SQLite.DB(db); out = String[]
    tabs = Set(String(r.name) for r in SQLite.DBInterface.execute(d, "select name from sqlite_master where type='table'"))
    "FVS_Error" in tabs && append!(out, ["FVS_Error|$(strip(r.StandID))|$(rstrip(r.Message))"
                                         for r in SQLite.DBInterface.execute(d, "select StandID, Message from FVS_Error")])
    "FVS_Cases" in tabs && append!(out, ["FVS_Cases|$(strip(r.StandID))" for r in SQLite.DBInterface.execute(d, "select StandID from FVS_Cases")])
    for t in ("FVS_Summary", "FVS_TreeList", "FVS_CutList")
        t in tabs && append!(out, ["$t|$(strip(r.StandID))|$(r.n)"
                                   for r in SQLite.DBInterface.execute(d, "select StandID, count(*) as n from $t group by StandID")])
    end
    SQLite.close(d)
    return sort(out)
end

function _fk_run(case, v, outname)
    dir = mktempdir()
    write(joinpath(dir, "c.key"), replace(read(joinpath(_FK_DIR, "$case.key.in"), String), "@OUT@" => outname))
    tre = joinpath(_FK_DIR, "$case.tre"); isfile(tre) && cp(tre, joinpath(dir, "c.tre"))
    cd(() -> FVSjl.run_keyfile("c.key"; variant = v), dir)   # FVSOut.db / DSNOUT are relative to the cwd, as in FVS
    dbs = sort([f for f in readdir(dir) if endswith(f, ".db")])
    lines = ["#files " * join(dbs, " ")]
    for f in dbs
        push!(lines, "#db $f"); append!(lines, _fk_rows(joinpath(dir, f)))
    end
    return lines
end
_fk_gold(case) = [l for l in eachline(joinpath(_FK_DIR, "$case.rows")) if !isempty(l)]

@testset "FORKOD FVS03 + DBSERROR case/DSNOUT vs FVS{v}_up" begin
    for v in sort(collect(keys(_FK_VAR)))
        gold = _fk_gold("probe_$v")
        @test count(startswith("FVS_Error|"), gold) >= 2            # non-vacuous: the probe does raise errors
        @test (v, _fk_run("probe_$v", _FK_VAR[v], "out.db")) == (v, gold)
    end
    for case in ("dsn_after_warn", "two_stand")
        gold = _fk_gold(case)
        @test (case, _fk_run(case, FVSjl.Olympic(), "named.db")) == (case, gold)
    end
    @test _fk_gold("dsn_after_warn")[1] == "#files FVSOut.db"         # the refused DSNOUT is never created
    @test any(startswith("FVS_Cases|S2"), _fk_gold("two_stand"))      # stand 2's forced case in the carried DSNOUT
end
