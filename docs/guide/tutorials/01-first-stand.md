# 1. First stand

**Objectives:** the input data of a stand, running the simulation, and interpreting the results. **Time:** 15 minutes.
**Prerequisites:** [install FVSjl](../GETTING_STARTED.md) and copy the example files into `mystands`.

The example stand, Bear Creek, is fictitious. It is located in the mountains of northern Idaho, is 45 years old and consists of Douglas-fir, grand fir, lodgepole pine, western larch and
ponderosa pine. This tutorial simulates its development over one hundred years without management.

<StandPlayer runs="grow:No treatment">

| 2025 | 2075 | 2125 |
|---|---|---|
| ![2025: many slim trees](img/grow/01.svg) | ![2075](img/grow/06.svg) | ![2125: fewer, taller trees](img/grow/11.svg) |

</StandPlayer>

## Input files

**Tree file**, `grow.csv`. A run reads the tree file that has the same name and is located in the same folder. The file can be opened in any spreadsheet. Each row is a measured tree:

| plot | id | tpa | history | species | dbh | height | crown_pct |
|---|---|---|---|---|---|---|---|
| 1 | 1001 | 3 | 1 | DF | 4.7 | 41 | 53 |
| 1 | 1002 | 1 | 1 | DF | 8.7 | 58 | 52 |

- `plot`: the [sample plot](../GLOSSARY.md#sample-plot) of the tree. There are four plots of one tenth of an acre each.
- `id`: the number of the tree. By convention in FVS, it is the plot number times 1000 plus a count.
- `tpa`: the number of such trees counted on the plot. The first row represents three similar trees.
- `history`: 1 means a living tree.
- `species`: a [code](../GLOSSARY.md#species-code). DF is Douglas-fir. Each variant has its own list; this example uses the list of the [Inland Empire](../../variants/IE.md).
- `dbh`: [diameter at breast height](../GLOSSARY.md#dbh) in inches, `height` in feet, `crown_pct` the [crown ratio](../GLOSSARY.md#crown-ratio).

The file contains further columns, for example for damage and measured growth. Enter 0 where values are unknown, but keep all columns.

**Run file**, `grow.yaml`. It describes the location of the stand and the simulation:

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
| `variant` | the region whose equations are used |
| `invyr` | the year in which the trees were measured |
| `numcycle` | the number of [cycles](../GLOSSARY.md#cycle), here of ten years each |
| `noautoes` | disables the automatic addition of seedlings; the stand contains only the trees of the tree file |
| `design` | the sample plots: 4 plots of 1/10 acre each (`fixed_plot: 10`) |
| `stdinfo` | the site: national forest 117 (Nez Perce), [habitat type](../GLOSSARY.md#habitat-type) 520, age 45, facing north, 15 percent [slope](../GLOSSARY.md#slope), elevation 3,600 feet |
| `SVS` | writes pictures of the stand |
| `treelist` | reads the trees from the file with the same name |

## Running the simulation

```bash
fvsjl run mystands/grow.yaml
```

The main columns of the result are:

<!-- table grow | Year | Tpa | BA | TopHt | QMD | TCuFt | Accret | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Accretion](../GLOSSARY.md#accretion), cu ft a year | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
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

The columns show the development of the stand:

- **Trees per acre** decrease from 250 to 95. No trees were cut; the decrease is mortality caused by competition for space.
- **Basal area** increases rapidly at first, by 30 in ten years, and by only 6 at the end, as the stand approaches the maximum density of the site.
- **Average diameter** nearly triples, partly because the trees grow and partly because the small trees have died.
- **Mortality** approaches **accretion**. In 2025 mortality is a tenth of the growth, in 2115 well over half.

## Exercises

Change one setting at a time, run the simulation again, and compare the results:

1. Set `numcycle: 20` and examine the development after 2125.
2. Set `stdinfo … aspect: 180` to place the same stand on a south-facing slope.
3. Delete all rows with `GF` in the tree file. Grand fir is the most shade-tolerant species of the stand; determine which species replaces it.

::: tip Error messages
The message names the line or the word that was not recognized. The most common causes are described in [Troubleshooting](../TROUBLESHOOTING.md).
:::

<details><summary>The same run as an FVS keyword file</summary>

FVS reads keyword files with fixed columns. The command `fvsjl convert mystands/grow.yaml mystands/grow.key` writes the following file:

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

**Next:** [Thinning](02-thinning.md)
