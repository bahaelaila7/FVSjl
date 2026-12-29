# 8. Stepwise simulation

**Objectives:** stopping the simulation in every cycle, reading the state of the stand and scheduling treatments from a program. **Time:** 15 minutes. **Prerequisites:** basic knowledge of Julia.

Keywords and rules are sufficient for most plans. Some applications require additional information or methods, such as prices from a file, the state of a neighboring stand or an optimization algorithm. In these
cases a program can control the simulation.

## Script

`decide.jl` stops in every cycle, reads the basal area of the stand, and schedules a thinning when it exceeds 150:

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

The script reads a keyword file, which must be created first:

```bash
cd mystands
fvsjl convert grow.yaml grow.key
fvsjl convert grow.csv grow.tre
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

The stand is thinned in the same years as in [tutorial 5](05-rules.md), because the same condition is used.

## Functions used

| Step | Function |
|---|---|
| starting a run | `FvsSession`, `fvsSetCmdLine` |
| defining the stop points | `fvsSetStoppointCodes(ses, 2, -1)`: point 2, just before the cuts, in every cycle |
| continuing to the next stop | `fvs_step!`, which returns 0 until the run is complete |
| reading a value of the stand | `fvsEvmonAttr`, with the variable names of the [event monitor](../keywords/events.md) |
| reading or changing every tree | `fvsTreeAttr` |
| scheduling a treatment | `fvsAddActivity`, with the FVS activity number of the keyword |

The functions have the same names as those of the FVS programming interface, so programs written for rFVS require few changes. The
[library guide](../LIBRARY.md) lists the stop points and describes access from Python and R.

This is the last tutorial. The [recipes](../RECIPES.md) provide short examples for common tasks, and all keywords are described in the [keyword reference](../KEYWORDS.md).
