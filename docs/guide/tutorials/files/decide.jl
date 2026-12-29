# Steps through a run and thins when the stand gets too full.
using FVSjl

ses = FvsSession(variant = InlandEmpire())
fvsSetCmdLine(ses, "--keywordfile=grow.key")
fvsSetStoppointCodes(ses, 2, -1)    # stop in every cycle, when the values of the stand are known

while fvs_step!(ses) == 0
    fvsGetRestartCode(ses) == 100 && continue           # the stand is finished
    year = Int(fvsEvmonAttr(ses, "year", "get")[2])
    ba = fvsEvmonAttr(ses, "bba", "get")[2]
    n = fvsDimSizes(ses).ntrees
    dbh = zeros(n); fvsTreeAttr(ses, "dbh", "get", dbh)
    println(year, ": basal area ", round(Int, ba), ", thickest tree ", round(maximum(dbh); digits = 1), " inches")
    if ba > 150
        fvsAddActivity(ses, year, 225, [100, 1, 0, 999, 0, 999])     # 225 is THINBBA: from below to 100
        println("      thinned to 100")
    end
end
