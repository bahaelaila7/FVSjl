# test_event_fire.jl — a fire, or the burning of piles, is the same whether a card orders it, an event that is true before the cutting of the cycle, or an event that looks at what the cutting has left
# (ATPA: EVMON(2), after CUTS): one summary and the same rows in every table. In FVS it is so (fmburn.f and fmtret.f fetch the activity behind both passes). A fire whose PARMS( ) list cannot be computed
# is the run without it. No values of FVS are needed.
using Test, FVSjl, SQLite, DBInterface

@testset "a fire ordered by an event" begin
    dir = joinpath(@__DIR__, "..", "fixtures", "tiered")
    tables(p) = (c = SQLite.DB(p); q(s) = [Tuple(r) for r in DBInterface.execute(c, s)];
                 r = Dict(t => q("select * from $t order by rowid") for (t,) in q("select name from sqlite_master where type = 'table' and name not in ('FVS_Cases', 'FVS_InvReference', 'FVS_Error')")); DBInterface.close!(c); r)
    card(f...) = rstrip(rpad(f[1], 10) * join(lpad.(f[2:end], 10)))
    function run(v, cn, y, order)
        key = """STDIDENT\n$cn\nDATABASE\nDSNOUT\nout.db\nDSNIN\nstands.db\nSTANDSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\nTREESQL
            SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nENDSQL\n$(join(split("SUMMARY TREELIDB CUTLIDB FUELSOUT FUELREDB MORTREDB BURNREDB POTFIRDB SNAGSUDB SNAGOUDB CARBREDB DWDVLDB DWDCVDB"), '\n'))
            END\nNUMCYCLE         3.0\nNOAUTOES\nTREELIST         0.0\nCUTLIST          0.0\nCOMPUTE   $(lpad(y + 90, 10))\nZZ = 1\nEND\n$order
            $(card("THINBBA", y, 70, 1, 0, 999, 0, 999))\nFMIN\n$(join(split("FUELOUT FUELREPT MORTREPT BURNREPT POTFIRE SNAGSUM SNAGOUT CARBREPT CARBCUT DWDVLOUT DWDCVOUT CANFPROF"), '\n'))\nEND\nECHOSUM\nPROCESS\nSTOP\n"""
        mktempdir() do d
            write(joinpath(d, "s.key"), replace(key, r"\n {12}" => "\n")); cp(joinpath(dir, lowercase(v), "stands.db"), joinpath(d, "stands.db"))
            cd(() -> redirect_stdio(() -> FVSjl.fvs_main(["--keywordfile=s.key"]; variant = FVSjl.variant_from_code(v)), stdout = devnull), d)
            return (filter(!startswith("-999"), readlines(joinpath(d, "s.sum"))), tables(joinpath(d, "out.db")))
        end
    end
    for (v, cn, y) in (("SN", "200267456010854", 2002), ("IE", "3027007010690", 1996)), (kw, f) in (("SIMFIRE", (20, 1, 70, 1, 100, 1)), ("PILEBURN", (1, 70, 10, 80, 30)))
        list(x, f = f) = "$(card(kw, x))  PARMS($(join(f, ',')))"; fmin(x) = "FMIN\n$x\nEND"; event(c, x) = "IF\nYEAR EQ $y$c\nTHEN\n$(fmin(x))\nENDIF"; after = " AND ATPA GT 0"
        same(a, b) = a[1] == b[1] && sort!(collect(keys(a[2]))) == sort!(collect(keys(b[2]))) && [t for t in keys(a[2]) if !isequal(a[2][t], b[2][t])] == []
        A = run(v, cn, y, fmin(card(kw, y, f...))); none = run(v, cn, y, "FMIN\nEND")
        @testset "$v $kw" begin
            @test length(A[2]) >= 12 && !same(A, none)
            for x in (fmin(list(y)), event("", card(kw, 0, f...)), event("", list(0)), event(after, card(kw, 0, f...)), event(after, list(0))); @test same(run(v, cn, y, x), A); end
            undefined = (f[1:end-1]..., "ZZ")
            for x in (fmin(list(y, undefined)), event("", list(0, undefined)), event(after, list(0, undefined))); @test same(run(v, cn, y, x), none); end
        end
    end
end
