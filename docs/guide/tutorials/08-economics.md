# 8. Economics

**Objectives:** calculating costs, income and present value, and comparing management plans. **Time:** 20 minutes. **Prerequisites:** [Thinning](02-thinning.md), [Planting](03-planting.md).

A landowner in Alabama plants 500 loblolly pines per acre. When should the trees be harvested, and is it worthwhile to thin them first?

The prices and costs in this tutorial are examples. Replace them with those of your region.

## Defining costs and prices

The file `pine_thinned.yaml` describes the plantation, two thinnings, the final harvest and the economic data:

<!-- file pine_thinned.yaml -->
```yaml
format: fvs-stand/v1
variant: SN                      # Southern
stand:
  stdident: "PINE pine_thinned"
  invyr: 2025
  numcycle: 9
  timeint: [ { timeint: { cycle: 0, length: 5 } } ]           # cycles of five years
  noautoes: true
  design: { fixed_plot: 1, break_dbh: 999, plots: 1 }
  stdinfo: { forest: 80103, age: 0, aspect: 0, slope: 5, elev: 5 }     # Talladega National Forest, Alabama
  sitecode: { species: LP, index: 80 }                        # loblolly pine reaches 80 feet in 50 years
  raw_keywords:
    - NOTREES: {}                # bare ground, no tree file
    - DATABASE: {}
    - ECONRPTS: {}               # write the economic tables to FVSOut.db
    - END: {}
    - ECON: {}
    - raw: "STRTECON        2025         4                   1"     # start, interest rate in percent, 1 = also compute SEV
    - raw: "PLANTCST         180         6"                         # planting, dollars per acre
    - raw: "ANNUCST            5"                                   # tax and administration, dollars per acre and year
    - raw: "HRVRVN           0.8         1         5       ALL"     # dollars per tree from 5 inches
    - raw: "HRVRVN           2.5         1         8       ALL"     # dollars per tree from 8 inches
    - raw: "HRVRVN             0         1        10       ALL"     # from 10 inches the wood is sold by volume:
    - raw: "HRVRVN            65         3        10       ALL"     # dollars per 100 cubic feet from 10 inches
    - raw: "HRVRVN            90         3        13       ALL"     # dollars per 100 cubic feet from 13 inches
    - END: {}
  treatments:
    - thinbba: { year: 2040, ba: 60 }
    - thinbba: { year: 2050, ba: 70 }
    - thindbh: { year: 2065, dmin: 0, dmax: 999, eff: 1 }     # final harvest
  estab: 2025
  regeneration:
    - plant: { year: 2025, species: LP, tpa: 500, survival: 90 }
```
<!-- end -->

The economic keywords are written between `ECON` and `END`:

| Keyword | Meaning |
|---|---|
| `STRTECON` | The calculation starts in 2025, with an interest rate of 4 percent. The 1 requests the soil expectation value. |
| `PLANTCST`, `ANNUCST` | Cost of planting per acre; yearly cost per acre. |
| `HRVRVN` | Price, unit and smallest diameter. Unit 1 is dollars per tree, unit 3 dollars per 100 cubic feet. |

::: warning Two rules that are easily overlooked
- **Every harvest is a sale, unless `PCTSPEC` says otherwise.** That card sets the smallest volume and the smallest mean diameter of a sale. In the eastern variants its cubic volume is that of sawtimber. With the card, a thinning that
  takes only smaller trees is therefore not a sale, even if they are priced per tree. FVS counts no harvest at all without the card; FVSjl has corrected this since version 0.4.4 ([Faults found in the FVS source](../../FVS_SOURCE_BUGS.md)).
- **In the eastern variants, prices per cubic foot apply to sawtimber only.** Smaller trees are therefore priced per tree here.
:::

## Results

```bash
fvsjl run mystands/pine_thinned.yaml
```

The results are in the table `FVS_EconSummary` of `FVSOut.db`. For four plans, in dollars per acre:

<!-- econ pine30 = Harvest at 30 years | pine40 = Harvest at 40 years | pine50 = Harvest at 50 years | pine_thinned = Thinned at 15 and 25, harvest at 40 years -->
| Plan | Costs | Income | PNV | IRR | SEV |
| --- | --: | --: | --: | --: | --: |
| Harvest at 30 years | 355 | 811 | −37 | 3.4 % | −35 |
| Harvest at 40 years | 405 | 1,973 | 107 | 4.9 % | 143 |
| Harvest at 50 years | 455 | 3,316 | 154 | 5.0 % | 187 |
| Thinned at 15 and 25, harvest at 40 years | 405 | 2,132 | 175 | 5.5 % | 224 |
<!-- end -->

| Column | Meaning |
|---|---|
| **PNV** | [Present net value](../GLOSSARY.md#present-net-value): income minus costs, both converted to their value in 2025. A negative value means that the investment earns less than 4 percent. |
| **IRR** | [Internal rate of return](../GLOSSARY.md#internal-rate-of-return): the interest rate that the plantation earns. |
| **SEV** | [Soil expectation value](../GLOSSARY.md#soil-expectation-value): the value of the bare land if the same plan is repeated indefinitely. |

- **Thirty years is too early.** Most trees are still below 10 inches and are sold at the low price per tree.
- **Without thinning, fifty years is the best of the three.** The harvest is larger, but the land is occupied ten years longer than with forty. SEV takes this into account and is therefore the appropriate measure for plans of
  different length.
- **Thinning pays.** The two thinnings earn 46 and 124 dollars per acre. The final harvest still earns about as much as without thinning, 1,962 instead of 1,973 dollars, because the remaining trees grow faster and more of them reach the
  diameters with the high prices:

![Average diameter of the pines with and without thinning](img/pine_qmd.svg)

The table `FVS_EconHarvestValue` shows the income by diameter class:

<!-- sql pine_thinned | SELECT Year AS year, Min_DBH AS from_inches, Total_Value AS dollars_per_acre FROM FVS_EconHarvestValue WHERE Total_Value > 0 ORDER BY Year, Min_DBH -->
| year | from_inches | dollars_per_acre |
| --- | --- | --- |
| 2040 | 5 | 46 |
| 2050 | 5 | 124 |
| 2065 | 8 | 47 |
| 2065 | 10 | 1216 |
| 2065 | 13 | 699 |
<!-- end -->

## Exercises

1. Change the interest rate in `STRTECON` to 6. Which plans still have a positive PNV?
2. Add a fixed cost for each harvest: `- raw: "HRVFXCST          50"`.
3. Plant 300 trees per acre instead of 500.

All keywords are described in [Economics](../keywords/economics.md).

**Next:** [Climate change](09-climate.md)
