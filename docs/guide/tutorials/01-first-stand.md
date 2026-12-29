# 1. Your first stand

**You will learn:** what FVS needs to know about a stand, how to run it, and how to read what comes out. **Time:** 15 minutes.
**Before:** [install FVSjl](../GETTING_STARTED.md) and copy the example files into `mystands`.

Bear Creek is a made-up stand in the mountains of northern Idaho: 45 years old, a mix of Douglas-fir, grand fir, lodgepole pine, western larch and
ponderosa pine. What will it look like in a hundred years if nobody touches it?

<StandPlayer runs="grow:Left alone">

| 2025 | 2075 | 2125 |
|---|---|---|
| ![2025: many slim trees](img/grow/01.svg) | ![2075](img/grow/06.svg) | ![2125: fewer, taller trees](img/grow/11.svg) |

</StandPlayer>

## Two files make a run

**The trees**, `grow.csv`. A run reads the tree file that has its own name and lies beside it. It opens in any spreadsheet. Each row is a measured tree:

| plot | id | tpa | history | species | dbh | height | crown_pct |
|---|---|---|---|---|---|---|---|
| 1 | 1001 | 3 | 1 | DF | 4.7 | 41 | 53 |
| 1 | 1002 | 1 | 1 | DF | 8.7 | 58 | 52 |

- `plot`: the [sample plot](../GLOSSARY.md#sample-plot) it stands on. There are four, each a tenth of an acre.
- `id`: a number for the tree. Plot number times 1000 plus a count is the custom in FVS.
- `tpa`: how many such trees were counted on the plot. The first row stands for three alike.
- `history`: 1 means a living tree.
- `species`: a [code](../GLOSSARY.md#species-code). DF is Douglas-fir. Each variant has its own list; this is the one of the [Inland Empire](../../variants/IE.md).
- `dbh`: [thickness](../GLOSSARY.md#dbh) in inches, `height` in feet, `crown_pct` the [crown ratio](../GLOSSARY.md#crown-ratio).

The file has more columns, for damage, measured growth and so on. Leave them at 0 if you do not know them, but keep them all.

**The plan**, `grow.yaml`. It says where the stand is and what to do:

<!-- file grow.yaml -->
```yaml
format: fvs-stand/v1
variant: IE                      # Inland Empire: northern Idaho, eastern Washington, western Montana
stand:
  stdident: "BEAR_CREEK grow"
  invyr: 2025                    # the year the trees were measured
  numcycle: 10                   # ten cycles of ten years
  noautoes: true                 # no automatic seedlings
  design: { fixed_plot: 10, break_dbh: 999, plots: 4 }        # four plots of 1/10 acre
  stdinfo: { forest: 117, habitat: 520, age: 45, aspect: 0, slope: 15, elev: 36 }
  echosum: true
  raw_keywords:
    - SVS: {}                    # pictures of the stand
  treelist: {}
```
<!-- end -->

| Line | Meaning |
|---|---|
| `variant` | which region's formulas to use |
| `invyr` | the year in which the trees were measured |
| `numcycle` | how many [cycles](../GLOSSARY.md#cycle) to run. One is ten years here |
| `noautoes` | do not let FVS add seedlings by itself; the stand has only the trees you see |
| `design` | the sample plots: 4 of them, each 1/10 acre (`fixed_plot: 10`) |
| `stdinfo` | the place: national forest 117 (Nez Perce), [habitat type](../GLOSSARY.md#habitat-type) 520, age 45, facing north, 15 percent [slope](../GLOSSARY.md#slope), 3,600 feet high |
| `SVS` | write pictures |
| `treelist` | read the trees from the file with the same name |

## Run it

```bash
julia --project bin/fvsjl-run.jl mystands/grow.yaml
```

These are the main columns:

<!-- table grow | Year | Tpa | BA | TopHt | QMD | TCuFt | Accret | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Growing](../GLOSSARY.md#accretion), cu ft a year | [Dying](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 | 123 | 13 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 | 143 | 20 |
| 2045 | 216 | 137 | 87 | 10.8 | 4,292 | 151 | 32 |
| 2055 | 198 | 162 | 94 | 12.2 | 5,484 | 158 | 45 |
| 2065 | 180 | 182 | 101 | 13.6 | 6,609 | 161 | 59 |
| 2075 | 162 | 198 | 106 | 15.0 | 7,633 | 157 | 70 |
| 2085 | 146 | 210 | 112 | 16.3 | 8,506 | 159 | 78 |
| 2095 | 131 | 219 | 116 | 17.5 | 9,311 | 152 | 84 |
| 2105 | 117 | 226 | 120 | 18.8 | 9,996 | 155 | 91 |
| 2115 | 106 | 232 | 125 | 20.1 | 10,637 | 155 | 91 |
| 2125 | 95 | 238 | 129 | 21.4 | 11,278 | 0 | 0 |
<!-- end -->

Read down the columns, and the story of the stand appears:

- **Trees per acre** fall from 250 to 95. Nobody cut them. They died, because there was no room for all.
- **Basal area** rises fast at first, by 30 in ten years, and by only 6 at the end. The stand gets as full as this ground allows.
- **Average diameter** nearly triples. Partly the trees grow, partly the small ones are gone.
- **Dying** gets closer to **growing**. In 2025 a tenth of the new wood is lost again, in 2115 well over half.

## Try it

Change one thing at a time, run again, and compare:

1. Set `numcycle: 20`. What happens after 2125?
2. Set `stdinfo … aspect: 180`: the same stand on a slope that faces south.
3. Delete all rows with `GF` in the tree file. Grand fir bears shade best; who takes its place?

::: tip If it stops with an error
The message names the line or the word it does not know. The most common causes are in [When something goes wrong](../TROUBLESHOOTING.md).
:::

<details><summary>The same run as an FVS keyword file</summary>

FVS itself reads cards with fixed columns. `julia --project bin/fvsjl-translate.jl mystands/grow.yaml mystands/grow.key` writes this one:

<!-- key grow -->
```text
STDIDENT
BEAR_CREEK grow
NOAUTOES
DESIGN              10        999       4
STDINFO   117       520       45        0         15        36
INVYEAR   2025
NUMCYCLE  10
ECHOSUM
SVS
TREEFMT
(I6,I9,F13.0,I2,1X,A8,5F11.0,I4,6I6,I3,I3,5I6,F8.0)

TREEDATA
PROCESS
STOP
```
<!-- end -->

</details>

**Next:** [Thin the stand](02-thinning.md)
