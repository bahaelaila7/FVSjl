# 3. Planting

**Objectives:** clearcutting a stand, planting a new one and comparing its volume with the untreated stand. **Time:** 10 minutes.
**Prerequisites:** [Thinning](02-thinning.md).

In this example all trees are cut in 2035, and western larch and Douglas-fir are planted in the following year.

<StandPlayer runs="replant:Cut and replanted,grow:No treatment" start="2">

| 2035, after the cut | 2065 | 2125 |
|---|---|---|
| ![Bare ground with felled trees](img/replant/03.svg) | ![Young trees](img/replant/06.svg) | ![A tall forest](img/replant/12.svg) |

</StandPlayer>

## Run file

<!-- file replant.yaml -->
```yaml
format: fvs-stand/v1
variant: IE                      # Inland Empire: northern Idaho, eastern Washington, western Montana
stand:
  stdident: "BEAR_CREEK replant"
  invyr: 2025                    # the year the trees were measured
  numcycle: 10                   # ten cycles of ten years
  noautoes: true                 # no automatic seedlings
  design: { fixed_plot: 10, break_dbh: 999, plots: 4 }        # four plots of 1/10 acre
  stdinfo: { forest: 117, habitat: 520, age: 45, aspect: 0, slope: 15, elev: 36 }
  echosum: true
  raw_keywords:
    - SVS: {}                    # pictures of the stand
  treatments:
    - thindbh: { year: 2035, dmin: 0, dmax: 999, eff: 1 }     # cut every tree
  estab: 2035
  regeneration:
    - plant: { year: 2036, species: WL, tpa: 200, survival: 90 }   # western larch
    - plant: { year: 2036, species: DF, tpa: 150, survival: 90 }   # Douglas-fir
  treelist: {}
```
<!-- end -->

- `thindbh` cuts by diameter. A range from 0 to 999 inches with an [efficiency](../GLOSSARY.md#cutting-efficiency) of 1 removes all trees.
- `estab: 2035` specifies that the ground was cleared in 2035.
- Each `plant` line specifies a species, the number of seedlings per acre and the survival in percent. 200 larches with 90 percent survival give 180.

## Results

<!-- table replant | Year | Tpa | BA | TopHt | QMD | TCuFt | RTCuFt -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | Volume cut, cu ft |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 | 0 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 | 3,056 |
| 2045 | 315 | 1 | 12 | 0.9 | 0 | 0 |
| 2055 | 277 | 15 | 35 | 3.1 | 178 | 0 |
| 2065 | 257 | 53 | 57 | 6.1 | 991 | 0 |
| 2075 | 246 | 106 | 70 | 8.9 | 2,462 | 0 |
| 2085 | 232 | 158 | 81 | 11.2 | 4,190 | 0 |
| 2095 | 213 | 197 | 90 | 13.0 | 5,774 | 0 |
| 2105 | 190 | 226 | 97 | 14.8 | 7,189 | 0 |
| 2115 | 166 | 245 | 103 | 16.4 | 8,305 | 0 |
| 2125 | 144 | 258 | 108 | 18.1 | 9,209 | 0 |
<!-- end -->

![Wood in the stand over a hundred years, cut and replanted or without treatment](img/replant_volume.svg)

The planted stand has 315 trees per acre in 2045, with an average diameter of about one inch. By about 2085 its volume exceeds that of the old stand at the time of
the cut. From then on it grows faster than the old stand, because young trees on open ground use the available light more efficiently.

Including the 3,056 cubic feet cut in 2035, the replanted stand produces more volume by 2125: 12,265 cubic feet, compared with 11,278 without treatment. In
board feet the untreated stand produces more, because lumber is sawn from large trees.

## Natural regeneration

In the Inland Empire variant, FVSjl can also add the seedlings that establish themselves after a disturbance. This function is active unless `noautoes: true` disables it. In `natural.yaml` the stand is cut in
2035 and nothing is planted:

<!-- table natural | Year | Tpa | BA | TopHt | QMD | TCuFt -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft |
| --- | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 |
| 2045 | 389 | 0 | 8 | 0.5 | 0 |
| 2055 | 735 | 16 | 37 | 2.0 | 261 |
| 2065 | 569 | 53 | 63 | 4.1 | 1,124 |
| 2075 | 628 | 114 | 78 | 5.8 | 2,854 |
| 2085 | 513 | 177 | 90 | 8.0 | 4,988 |
| 2095 | 509 | 227 | 97 | 9.0 | 7,042 |
| 2105 | 386 | 264 | 103 | 11.2 | 8,895 |
| 2115 | 369 | 286 | 109 | 11.9 | 10,320 |
| 2125 | 277 | 302 | 113 | 14.1 | 11,537 |
<!-- end -->

Many more trees grow than after planting, and of several species, but they are smaller. Automatic regeneration is available in the
variants AK, CI, EM, IE and KT. In the others, seedlings are specified with `NATURAL`. Stumps of species that sprout, such as oaks and maples, produce new shoots without a keyword.

## Exercises

1. Plant only larch and compare the top heights in 2065.
2. Plant 600 trees per acre instead of 350 and determine how many remain in 2125.
3. Start from [bare ground](../GLOSSARY.md#bare-ground): remove `treatments` and `treelist`, add `- NOTREES: {}` under `raw_keywords`, and plant in 2026.

Seedlings, sprouts and site preparation are described in [Planting and regeneration](../keywords/regeneration.md).

**Next:** [Fire](04-fire.md)
