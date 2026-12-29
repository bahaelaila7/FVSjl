# 2. Thinning

**Objectives:** scheduling a thinning and comparing alternative plans. **Time:** 15 minutes. **Prerequisites:** [First stand](01-first-stand.md).

The density of the Bear Creek stand increases over time. This tutorial compares two thinnings in 2035: one removes the **small** trees
([thinning from below](../GLOSSARY.md#thinning-from-below)), the other the **large** trees ([thinning from above](../GLOSSARY.md#thinning-from-above)). Both
reduce the stand to a [basal area](../GLOSSARY.md#basal-area) of 80.

<StandPlayer runs="thin:Small trees cut,thin_above:Large trees cut,grow:Not thinned" start="2">

| Small trees cut | Large trees cut |
|---|---|
| ![After cutting the small trees](img/thin/03.svg) | ![After cutting the large trees](img/thin_above/03.svg) |

</StandPlayer>

## Adding a treatment

Add the thinning to `grow.yaml`:

```yaml
  treatments:
    - thinbba: { year: 2035, ba: 80 }      # from below, down to 80 square feet per acre
```

`thinbba` stands for "thin from below to a basal area"; `thinaba` thins from above. Both plans are included in the example files as `thin.yaml` and
`thin_above.yaml`:

```bash
fvsjl run mystands/thin.yaml
fvsjl run mystands/thin_above.yaml
```

## Removals

The same basal area is reached by removing **117 small trees** or **25 large trees**. The 25 large trees yield more than twice the lumber:

<!-- table thin | Year | Tpa | RTpa | RTCuFt | RBdFt | ATBA | ATQMD -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | Trees cut | Volume cut, cu ft | Board feet cut | ATBA | ATQMD |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 0 | 0 | 0 | 77 | 7.5 |
| 2035 | 233 | 117 | 649 | 1,570 | 80 | 11.3 |
| 2045 | 109 | 0 | 0 | 0 | 101 | 13.0 |
| 2055 | 101 | 0 | 0 | 0 | 119 | 14.7 |
| 2065 | 94 | 0 | 0 | 0 | 134 | 16.2 |
| 2075 | 86 | 0 | 0 | 0 | 148 | 17.7 |
| 2085 | 79 | 0 | 0 | 0 | 159 | 19.2 |
| 2095 | 72 | 0 | 0 | 0 | 168 | 20.6 |
| 2105 | 66 | 0 | 0 | 0 | 175 | 22.0 |
| 2115 | 60 | 0 | 0 | 0 | 180 | 23.4 |
| 2125 | 55 | 0 | 0 | 0 | 185 | 24.8 |
<!-- end -->

<!-- table thin_above | Year | Tpa | RTpa | RTCuFt | RBdFt | ATBA | ATQMD -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | Trees cut | Volume cut, cu ft | Board feet cut | ATBA | ATQMD |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 0 | 0 | 0 | 77 | 7.5 |
| 2035 | 233 | 25 | 815 | 3,758 | 80 | 8.4 |
| 2045 | 194 | 0 | 0 | 0 | 108 | 10.1 |
| 2055 | 181 | 0 | 0 | 0 | 136 | 11.8 |
| 2065 | 166 | 0 | 0 | 0 | 160 | 13.3 |
| 2075 | 152 | 0 | 0 | 0 | 181 | 14.8 |
| 2085 | 138 | 0 | 0 | 0 | 196 | 16.2 |
| 2095 | 124 | 0 | 0 | 0 | 209 | 17.5 |
| 2105 | 113 | 0 | 0 | 0 | 218 | 18.8 |
| 2115 | 102 | 0 | 0 | 0 | 225 | 20.1 |
| 2125 | 92 | 0 | 0 | 0 | 231 | 21.5 |
<!-- end -->

The columns show the stand before the cut, the removals, and the basal area (ATBA) and average diameter (ATQMD) after the cut.

## Long-term effects

![Basal area over a hundred years for the three plans](img/thin_ba.svg)

![Average diameter over a hundred years for the three plans](img/thin_qmd.svg)

The results show the following:

- **Cutting small trees results in larger diameters**: 24.8 inches on average in 2125, compared with 21.4 without a thinning.
- **Cutting large trees has almost no lasting effect** on the stand after a hundred years. The smaller trees take their place, and the income is obtained early.
- **Thinning does not substantially increase total wood production.** Including the removals, cutting large trees gives 6 percent more volume than the untreated stand, and cutting small trees
  17 percent less. Common reasons for thinning are larger trees, earlier income, healthier trees and a lower fire hazard.

For this reason, always simulate **the same stand without the treatment** as a reference. Without this comparison, the growth of the stand could be attributed to the thinning.

## Exercises

1. Thin more heavily with `ba: 50` and compare the basal area with that of the untreated stand.
2. Thin twice by adding a second line for 2075.
3. Retain the pines by selecting the species to cut: `thindbh: { year: 2035, dmin: 0, dmax: 999, species: GF }` cuts only grand fir.

All harvest keywords are described in [Thinning and harvest](../keywords/thinning.md).

**Next:** [Planting](03-planting.md)
