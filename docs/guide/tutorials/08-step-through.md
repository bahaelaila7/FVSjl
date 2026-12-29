# 8. Step through a run

**You will learn:** how to stop FVS every ten years, look at the trees, and decide what to do next. **Time:** 15 minutes. **Before:** some Julia.

Keywords and rules cover most plans. Sometimes you need more: prices from a file, a neighbor's stand, an optimizer. Then let your program hold the reins.

## The program

`decide.jl` stops in every cycle, looks at the stand, and thins it when it is too full:

<!-- file decide.jl -->
```julia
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
```
<!-- end -->

It reads a keyword file, so write one first:

```bash
cd mystands
julia --project=.. ../bin/fvsjl-translate.jl grow.yaml grow.key
julia --project=.. ../bin/fvsjl-translate.jl grow.csv grow.tre
julia --project=.. decide.jl
```

<!-- out decide.jl -->
```text
2025: basal area 77, thickest tree 13.0 inches
2035: basal area 107, thickest tree 16.8 inches
2045: basal area 137, thickest tree 20.5 inches
2055: basal area 162, thickest tree 22.2 inches
      thinned to 100
2065: basal area 115, thickest tree 24.2 inches
2075: basal area 128, thickest tree 26.0 inches
2085: basal area 141, thickest tree 27.6 inches
2095: basal area 151, thickest tree 28.9 inches
      thinned to 100
2105: basal area 108, thickest tree 30.4 inches
2115: basal area 116, thickest tree 31.9 inches
```
<!-- end -->

It cuts in the same years as the rule in [tutorial 5](05-rules.md), because it asks the same question.

## How it works

| Step | Function |
|---|---|
| start a run | `FvsSession`, `fvsSetCmdLine` |
| say where to stop | `fvsSetStoppointCodes(ses, 2, -1)`: point 2, just before the cuts, in every cycle |
| go on to the next stop | `fvs_step!`, 0 until all is done |
| read a value of the stand | `fvsEvmonAttr`, with the names of the [event monitor](../keywords/events.md) |
| read or change every tree | `fvsTreeAttr` |
| order a treatment | `fvsAddActivity`, with FVS's number for the keyword |

The functions have the names of FVS's own programming interface, so programs written for rFVS need few changes. The
[library guide](../LIBRARY.md) lists the stopping points, and shows how to do all this from Python or R.

**You are through.** The [recipes](../RECIPES.md) have short answers to common tasks, and the [keywords](../KEYWORDS.md) have everything else.
