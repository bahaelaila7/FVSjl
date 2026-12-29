# 7. Your own inventory

**Objectives:** entering your own field data, choosing the variant, and adjusting the model to measured growth. **Time:** 25 minutes. **Prerequisites:** [First stand](01-first-stand.md).

The example is a fictitious hardwood stand in Vermont, Sugar Hill. It was measured at five points. At each point, trees of 5 inches and more were selected with a prism of factor 10, and smaller trees were
counted on a plot of 1/300 acre.

## Minimum data

| Required | Recommended |
|---|---|
| Species and diameter of each tree | Height and crown ratio of some trees of each species |
| Size of the plots or prism factor, number of plots | Diameter growth of the last ten years, from increment cores |
| Location of the stand | Slope, aspect, elevation, site index, stand age |

Missing heights and crown ratios are estimated by the model.

## Step 1: choose the variant

The variant contains the equations of a region. The [list of variants](../VARIANTS.md) gives the area of each. Vermont belongs to the Northeast variant, `NE`. Its page also lists the
[species codes](../../variants/NE.md), for example `SM` for sugar maple.

## Step 2: enter the trees

Each row of `mine.csv` is a measured tree, or several equal small trees of one plot:

| plot | id | tpa | history | species | dbh | diam_growth | height | crown_pct |
|---|---|---|---|---|---|---|---|---|
| 1 | 1001 | 1 | 1 | SM | 14.0 | 1.1 | 70 | 37 |
| 1 | 1002 | 1 | 1 | SM | 17.1 | 1.1 | 0 | 0 |

- `tpa` is the number of trees **counted**, not a number per acre. FVSjl converts it with the plot size.
- `diam_growth` is the diameter growth of the last ten years in inches, 0 if it was not measured.
- A height or crown ratio of 0 means "not measured". Do not leave out columns.

The table can be prepared in a spreadsheet and saved as CSV. The [web app](06-web-app.md) also accepts Excel files and tables with other column names.

## Step 3: describe the stand

<!-- file mine.yaml -->
```yaml
format: fvs-stand/v1
variant: NE                      # Northeast
stand:
  stdident: "SUGAR_HILL measured"
  invyr: 2025
  numcycle: 5
  noautoes: true
  # trees of 5 inches and more: prism with factor 10; smaller trees: plots of 1/300 acre; five points
  design: { baf: 10, fixed_plot: 300, break_dbh: 5, plots: 5 }
  stdinfo: { forest: 920, age: 80, aspect: 90, slope: 20, elev: 14 }      # Green Mountain
  sitecode: { species: SM, index: 60 }
  echosum: true
  raw_keywords:
    - GROWTH: { idg: 0, dg_period: 10 }        # diam_growth: growth of the last ten years
    - CALBSTAT: {}
    - DATABASE: {}
    - CALBSTDB: {}
    - INVSTATS: {}
    - END: {}
  treelist: {}
```
<!-- end -->

| Line | Meaning |
|---|---|
| `design` | `baf`: prism factor; `fixed_plot: 300`: plots of 1/300 acre for trees below `break_dbh`; `plots`: number of points |
| `stdinfo` | `forest: 920` is the Green Mountain National Forest. For private land, use the nearest national forest. `elev` is in hundreds of feet |
| `sitecode` | site index: sugar maple reaches 60 feet in 50 years |
| `GROWTH` | the measured diameter growth covers ten years |
| `CALBSTAT`, `CALBSTDB` | write the result of the calibration to the database |

::: warning Check the plot data first
An incorrect `design` line is the most common cause of implausible results. Compare the first row of the summary, trees per acre and basal area in the year of the inventory, with your own calculation.
:::

With a prism of factor 10, each selected tree represents 10 square feet of basal area per acre. In this inventory 52 trees were selected at five points, which corresponds to 104 square feet; the
small trees add the rest:

<!-- table mine | Year | Tpa | BA | TopHt | QMD | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 1,273 | 135 | 71 | 4.4 | 3,055 | 10 |
| 2035 | 1,078 | 167 | 75 | 5.3 | 3,905 | 38 |
| 2045 | 736 | 178 | 78 | 6.6 | 4,510 | 44 |
| 2055 | 532 | 185 | 81 | 8.0 | 5,038 | 56 |
| 2065 | 374 | 185 | 84 | 9.5 | 5,397 | 54 |
| 2075 | 282 | 186 | 87 | 11.0 | 5,721 | 0 |
<!-- end -->

## Step 4: compare with measured growth

The equations describe the average of a region. If at least five trees of a species have a measured growth, FVSjl compares it with the prediction and adjusts the equation of this species. This is called
calibration. The scale factors are in the table `FVS_CalibStats`:

<!-- sql mine | SELECT SpeciesFVS AS species, NumTrees AS measured_trees, ScaleFactor AS scale_factor FROM FVS_CalibStats -->
| species | measured_trees | scale_factor |
| --- | --- | --- |
| SM | 22 | 1.2 |
| RM | 9 | 1.2 |
<!-- end -->

Both maples grew about 20 percent faster than the regional average. The following table shows the effect after fifty years:

<!-- runs 2075 | mine_plain = Without calibration | mine = With calibration -->
| In 2075 | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft |
| --- | --: | --: | --: | --: |
| Without calibration | 322 | 186 | 10.3 | 5,680 |
| With calibration | 282 | 186 | 11.0 | 5,721 |
<!-- end -->

With calibration the trees are larger, and more of the small ones have died. The adjustment decreases over time, because recent growth says little about the distant future. A scale factor below 0.5 or above
2 usually indicates an error, for example a growth entered in millimeters or as a radius instead of a diameter.

## Exercises

1. Replace `baf: 10` with `baf: 20` and examine the first row.
2. Set the heights of all sugar maples to 0. How much does the volume change?
3. Enter ten trees of your own.

**Next:** [Economics](08-economics.md)
