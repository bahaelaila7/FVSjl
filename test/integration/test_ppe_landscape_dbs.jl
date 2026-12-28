# DATABASE tables of landscape runs. The program of 2014 had none, so the reference is FVSjl's ordinary run of the same stand
# (itself compared with FVS in the test_dbs_* files): a landscape of one stand must give the same rows. A stand that an event splits writes the
# rows of both branches under its one case.
using Test, FVSjl, SQLite, DBInterface

@testset "DATABASE tables of a landscape run" begin
    fmt = "TREEFMT\n(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,\nT52,I2,T66,5I1,T54,7I1,T75,F3.0)\nTREEDATA\nECHOSUM\nPROCESS\n"
    stand(db, extra = "") = """
        STDIDENT
        STAND1                     case
        NOAUTOES
        DESIGN                                                  11.0       1.0
        STDINFO        606.0    CWS222      60.0     315.0      30.0      34.0
        INVYEAR         1990
        NUMCYCLE           4
        THINBBA         2000      60.0
        TREELIST           0
        CUTLIST            0
        ATRTLIST           0
        COMPUTE            0
        XBA = BBA
        END
        FMIN
        SIMFIRE         1990       10.                  70.
        BURNREPT
        MORTREPT
        FUELOUT
        POTFIRE
        CARBREPT
        END
        DATABASE
        DSNOUT
        $db
        SUMMARY
        COMPUTDB
        TREELIDB
        CUTLIDB
        ATRTLIDB
        FUELSOUT
        POTFIRDB
        BURNREDB
        MORTREDB
        CARBREDB
        END
        """ * extra * fmt
    land(x) = "STARTYR         1990\nMSTRINT                     10\nMSTRCYCS           4\nADDSTAND\n" * x * "PROJECT\nYIELDS\nSTOP\n"
    split2 = "IF\nYEAR EQ 2010\nTHEN\nTHINBBA           10      50.0\nALSOTRY\nTHINATA           10     100.0\nENDIF\n"
    # an SQL statement in every cycle: the part made by the event goes through its cycle again, but not to the database
    sql = "DATABASE\nSQLOUT             0\nINSERT INTO FVS_Mine VALUES (1, 2)\nEndSQL\nEND\n"
    make = "DATABASE\nSQLOUT\nCREATE TABLE FVS_Mine (Y INT, B REAL)\nEndSQL\nEND\n"
    mktempdir() do d
        for (k, x) in ("s" => stand("s.db") * "STOP\n", "l" => land(stand("l.db")), "m" => land(stand("m.db", split2)), "q" => land(stand("q.db", make * sql * split2)))
            write(joinpath(d, k * ".key"), x); cp(joinpath(@__DIR__, "..", "fixtures", "ppe", "land", "ecpp.tre"), joinpath(d, k * ".tre"))
        end
        cd(d) do
            run_keyfile("s.key"; variant = EastCascades(), output = :out)
            FVSjl.run_landscape("l.key"; variant = EastCascades()); FVSjl.run_landscape("m.key"; variant = EastCascades())
            FVSjl.run_landscape("q.key"; variant = EastCascades())
        end
        function tab(f)
            q = SQLite.DB(joinpath(d, f))
            r = Dict(t => [Tuple(x)[2:end] for x in DBInterface.execute(q, "SELECT * FROM $t")]          # without the case number
                     for t in [String(x.name) for x in DBInterface.execute(q, "SELECT name FROM sqlite_master WHERE type='table'")])
            SQLite.close(q); return r
        end
        s, l, m = tab("s.db"), tab("l.db"), tab("m.db")
        @test sort(collect(keys(s))) == sort(collect(keys(l))) && length(s) >= 14
        for t in keys(s)
            t == "FVS_Cases" && continue                                                                 # holds the name of the key file and the time
            @test isequal(s[t], l[t])
        end
        @test length(s["FVS_Cases"]) == length(l["FVS_Cases"]) == length(m["FVS_Cases"]) == 1
        @test length(s["FVS_Summary"]) == 5 && length(m["FVS_Summary"]) == 10
        @test m["FVS_Summary"][1:2] == s["FVS_Summary"][1:2]
        q = SQLite.DB(joinpath(d, "q.db")); mine = [Tuple(x) for x in DBInterface.execute(q, "SELECT * FROM FVS_Mine")]; SQLite.close(q)
        @test length(mine) == 5                                          # 1990, 2000, 2010 (before the split), 2020 twice
    end
end
