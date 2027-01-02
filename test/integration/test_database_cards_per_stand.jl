# The cards of the DATABASE keyword that ask for output tables are valid for their own stand (dbsqlite/dbsinit.f). Two stands with the same reports; only the first has the cards for the tables. The second writes
# the tables that it writes alone. FVS leaves CALBSTDB and ECONRPTS on for it (docs/FVS_SOURCE_BUGS.md, docs/patches/dbsinit_calibration_economics.patch); the corrected FVS gives the same tables as FVSjl.
using Test, FVSjl, SQLite, DBInterface

const _DCS_TABLES = "SUMMARY COMPUTDB TREELIDB CUTLIDB ATRTLIDB CARBREDB FUELREDB FUELSOUT BURNREDB MORTREDB SNAGSUDB SNAGOUDB STRCLSDB POTFIRDB DWDVLDB DWDCVDB CALBSTDB INVSTATS REGREPTS CLIMREDB MISRPTS ECONRPTS RDSUM RDDETAIL RDBBMORT"

function _dcs_stand(cn, year, cards)
    """STDIDENT\n$cn\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL
    END\nNUMCYCLE         3.0\nCALBSTAT\nSTATS\nTREELIST         0.0\nCUTLIST          0.0\nATRTLIST         0.0\nSTRCLASS         1.0\nCOMPUTE            0\nMYBA = BBA\nEND\nTHINDBH   $(lpad(year, 10))         0       999        .5
    ECON\nANNUCST            3\nHRVRVN           150         4        10       ALL\nEND\nFMIN\nSIMFIRE   $(lpad(year + 5, 10))\nPOTFIRE\nFUELOUT\nFUELREPT\nCARBREPT\nCARBCUT\nSNAGSUM\nSNAGOUT\nMORTREPT\nBURNREPT\nDWDVLOUT\nDWDCVOUT\nCANFPROF\nEND
    $(isempty(cards) ? "" : "DATABASE\n$(join(split(cards), '\n'))\nEND\n")PROCESS\n"""
end

# {number of the stand: {table: rows}}
function _dcs_run(variant, db, key)
    mktempdir() do d
        cd(d) do
            cp(db, "stands.db"); write("s.key", key * "STOP\n"); FVSjl.run_keyfile("s.key"; variant)
            c = SQLite.DB("out.db"); q(s) = [Tuple(r) for r in DBInterface.execute(c, s)]; out = Dict{Int,Dict{String,Int}}()
            for (k, (id,)) in enumerate(q("select CaseID from FVS_Cases order by rowid"))
                out[k] = Dict(t => n for (t,) in q("select name from sqlite_master where type = 'table' and name <> 'FVS_Error'") for (n,) in q("select count(*) from $t where CaseID = '$id'") if n > 0)
            end
            DBInterface.close!(c); out
        end
    end
end

@testset "table cards are valid for their own stand" begin
    for v in ("sn", "ie")
        db = joinpath(@__DIR__, "..", "fixtures", "tiered", v, "stands.db"); c = SQLite.DB(db)
        S = [Tuple(r) for r in DBInterface.execute(c, "select s.STAND_CN, s.INV_YEAR from FVS_STANDINIT_COND s where (select count(*) from FVS_TREEINIT_COND t where t.STAND_CN = s.STAND_CN) > 15 order by 1 limit 2")]; DBInterface.close!(c)
        stand(k, cards) = _dcs_stand(S[k][1], S[k][2] + 10, cards); variant = FVSjl.variant_from_code(uppercase(v))
        run = _dcs_run(variant, db, stand(1, _DCS_TABLES) * stand(2, "")); alone = _dcs_run(variant, db, stand(2, "")); full = _dcs_run(variant, db, stand(2, _DCS_TABLES))
        @test length(run) == 2 && run[2] == alone[1]
        @test issubset(("FVS_EconSummary", "FVS_EconHarvestValue", "FVS_Summary", "FVS_Carbon", "FVS_TreeList"), keys(run[1]))
        @test isempty(intersect(("FVS_EconSummary", "FVS_EconHarvestValue", "FVS_CalibStats"), keys(run[2]))) && haskey(full[1], "FVS_EconSummary")      # the second stand could have written them
    end
end
