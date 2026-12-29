# 9. Climate change

**Objectives:** simulating a stand in a changing climate. **Time:** 15 minutes. **Prerequisites:** [First stand](01-first-stand.md).

The equations of FVS were derived from past growth and assume that the climate remains the same. The extension Climate-FVS changes growth, mortality and the maximum density according to a projected climate.

![Wood in the stand with an unchanged climate, a changing climate, and a changing climate after replanting](img/climate_volume.svg)

## The climate table

Climate-FVS requires a table with the climate of the stand in several years. `climate_table.csv` contains one row per year, with climate values such as `mat`, the mean annual temperature in degrees
Celsius, and the suitability of the climate for each tree species, from 0 to 1:

| Stand_ID | Scenario | Year | mat | PSME | ABGR | PIEN |
|---|---|---|---|---|---|---|
| BEAR_CREEK | CGCM3_A2 | 1990 | 3.7 | 0.95 | 0.875 | 0.912 |
| BEAR_CREEK | CGCM3_A2 | 2090 | 8.6 | 0.73 | 0.711 | 0.154 |

`PSME` is Douglas-fir, `ABGR` grand fir and `PIEN` Engelmann spruce. The table comes from the test data of FVS and applies to a site in northern Idaho. The scenario, `CGCM3_A2`, assumes high emissions and
a warming of almost five degrees within one hundred years.

**For your own stands**, the [climate data service](https://charcoal2.cnre.vt.edu/climate/customData/fvs_data.php) for Climate-FVS computes such tables from the coordinates and the elevation. It covers the
western United States without Alaska. The [Climate-FVS user's guide](https://www.fs.usda.gov/fmsc/ftp/fvs/docs/climateFVS/ClimateFVS_UsersGuide.pdf) describes the procedure.

## Run file

```yaml
  raw_keywords:
    - CLIMATE: {}
    - CLIMDATA: { scenario: CGCM3_A2, source: climate_table.csv }
    - CLIMREPT: {}
    - END: {}
```

`CLIMDATA` gives the scenario and the file. `Stand_ID` in the file must be the first word of `stdident`. A file can contain several stands and scenarios.

```bash
fvsjl run mystands/climate.yaml
```

## Results

<!-- table climate | Year | Tpa | BA | TopHt | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Volume](../GLOSSARY.md#total-volume), cu ft | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 1,956 | 14 |
| 2035 | 233 | 106 | 79 | 3,001 | 20 |
| 2045 | 216 | 136 | 87 | 4,251 | 34 |
| 2055 | 198 | 164 | 94 | 5,548 | 50 |
| 2065 | 179 | 188 | 101 | 6,781 | 178 |
| 2075 | 132 | 167 | 106 | 6,376 | 390 |
| 2085 | 51 | 77 | 104 | 3,113 | 259 |
| 2095 | 9 | 16 | 107 | 669 | 56 |
| 2105 | 1 | 3 | 113 | 142 | 12 |
| 2115 | 0 | 1 | 119 | 29 | 2 |
| 2125 | 0 | 0 | 125 | 6 | 0 |
<!-- end -->

Until about 2065 the stand develops as in an unchanged climate. Then most trees die within thirty years. The table `FVS_Climate` shows the reason, here for Douglas-fir:

<!-- sql climate | SELECT Year, Viability AS suitability, ViabMort AS mortality_from_suitability, dClimMort AS mortality_from_change FROM FVS_Climate WHERE SpeciesFVS = 'DF' -->
| Year | suitability | mortality_from_suitability | mortality_from_change |
| --- | --- | --- | --- |
| 2025 | 0.8 | 0 | 0 |
| 2035 | 0.8 | 0 | 0 |
| 2045 | 0.8 | 0 | 0 |
| 2055 | 0.8 | 0 | 0.0 |
| 2065 | 0.7 | 0 | 0.3 |
| 2075 | 0.7 | 0 | 0.6 |
| 2085 | 0.7 | 0 | 0.8 |
| 2095 | 0.7 | 0 | 0.8 |
| 2105 | 0.7 | 0 | 0.8 |
| 2115 | 0.7 | 0 | 0.8 |
<!-- end -->

The climate remains suitable for the species. However, the model assumes that trees are adapted to the climate in which they grew up. The further the climate departs from it, the more of them die.

In `climate_plant.yaml` the stand is cut in 2045, and western white pine and western redcedar are planted, two species for which the climate remains suitable:

<!-- runs 2095 | grow = Climate unchanged | climate = Climate changes | climate_plant = Climate changes, replanted in 2045 -->
| In 2095 | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft |
| --- | --: | --: | --: | --: |
| Climate unchanged | 131 | 219 | 17.5 | 9,311 |
| Climate changes | 9 | 16 | 18.5 | 669 |
| Climate changes, replanted in 2045 | 129 | 69 | 9.9 | 2,390 |
<!-- end -->

Replanting delays the losses but does not prevent them in this scenario.

::: warning Interpretation
The result depends strongly on the scenario and on the assumption about adaptation, which is uncertain. It is not a forecast. Compare several scenarios, and use the differences between treatments
rather than single values. `MORTMULT` and `GROWMULT` in the `CLIMATE` block change the strength of the effects.
:::

## Exercises

1. Add `- raw: "MORTMULT           1       All         1         0"` before the last `END`. The 0 switches off the mortality from the change of the climate. Compare the volume in 2095: how much of the result
   depends on this assumption?
2. Replant in 2065 instead of 2045.

All keywords are described in [Climate](../keywords/climate.md).

**Next:** [Root disease](10-root-disease.md)
