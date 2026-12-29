# 3. Cut and plant

**You will learn:** how to clear a stand, plant a new one and see how long it takes to catch up. **Time:** 10 minutes.
**Before:** [Thin the stand](02-thinning.md).

Now the opposite of a light hand: cut every tree in 2035 and plant western larch and Douglas-fir the year after.

<StandPlayer runs="replant:Cut and replanted,grow:Left alone" start="2">

| 2035, after the cut | 2065 | 2125 |
|---|---|---|
| ![Bare ground with felled trees](img/replant/03.svg) | ![Young trees](img/replant/06.svg) | ![A tall forest again](img/replant/12.svg) |

</StandPlayer>

## The plan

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

- `thindbh` cuts by thickness. From 0 to 999 inches with [efficiency](../GLOSSARY.md#cutting-efficiency) 1 means: everything.
- `estab: 2035` tells FVS that the ground was cleared in 2035.
- Each `plant` line has a species, the seedlings per acre, and the percentage that survives. 200 larches with 90 percent make 180.

## What comes out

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

![Wood in the stand over a hundred years, cut and replanted or left alone](img/replant_volume.svg)

The planted stand has 315 trees per acre in 2045, about as thick as a thumb. It takes until about 2085 to hold as much wood as the old stand had
when it was cut. After that it grows faster than the old one: young trees on open ground use the light better.

Which plan makes more wood? Add the 3,056 cubic feet cut in 2035 to what stands there in 2125, and the new stand is ahead: 12,265 against 11,278. In
board feet it is the other way round, because lumber comes from thick trees, and the old stand has those.

## Try it

1. Plant only larch. Which stand is taller in 2065?
2. Plant 600 trees per acre instead of 350. How many are left in 2125?
3. Start from [bare ground](../GLOSSARY.md#bare-ground): remove `treatments` and `treelist`, add `- NOTREES: {}` under `raw_keywords`, and plant in 2026.

More on seedlings, sprouts and preparing the ground: [Planting and regeneration](../keywords/regeneration.md).

**Next:** [Fire](04-fire.md)
