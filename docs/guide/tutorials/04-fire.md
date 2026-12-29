# 4. Fire

**Objectives:** simulating a fire and evaluating the effect of a previous thinning. **Time:** 15 minutes. **Prerequisites:** [Thinning](02-thinning.md).

In this example a wildfire occurs in the Bear Creek stand in 2045, on a dry day with a wind speed of 20 miles per hour. The tutorial compares the stand without thinning and the stand thinned ten years earlier.

<StandPlayer runs="fire:Not thinned,fire_thin:Thinned in 2035" start="3">

![Trees per acre over the years, with and without thinning before the fire](img/fire_tpa.svg)

</StandPlayer>

Brown trees are [dead](../GLOSSARY.md#snag). They remain standing for several years before they fall.

## Run file

Fire is simulated by the [Fire and Fuels Extension](../GLOSSARY.md#ffe) of FVS. Its keywords are written between `FMIN`, which opens the block, and `END`, which
closes it:

```yaml
  raw_keywords:
    - FMIN: {}
    - SIMFIRE: { date: 2045, wind: 20, moisture_code: 1, temp: 85 }
    - END: {}
```

- `wind` in miles per hour, `temp` in degrees Fahrenheit
- `moisture_code` from 1 (very dry) to 4 (wet)

`fire_thin.yaml` also contains the thinning of the previous tutorial and `PILEBURN`, which burns the cut branches in piles one year later. Without this treatment the
branches remain on the ground and increase the intensity of the fire.

## Results

Not thinned:

<!-- table fire | Year | Tpa | BA | TopHt | QMD | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 | 13 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 | 20 |
| 2045 | 216 | 137 | 87 | 10.8 | 4,292 | 128 |
| 2055 | 133 | 122 | 94 | 12.9 | 4,136 | 28 |
| 2065 | 123 | 141 | 101 | 14.5 | 5,123 | 35 |
| 2075 | 113 | 157 | 107 | 16.0 | 6,085 | 44 |
| 2085 | 104 | 171 | 112 | 17.4 | 6,953 | 51 |
| 2095 | 96 | 183 | 116 | 18.7 | 7,778 | 58 |
| 2105 | 88 | 192 | 121 | 20.1 | 8,501 | 65 |
| 2115 | 80 | 200 | 125 | 21.4 | 9,150 | 67 |
| 2125 | 73 | 206 | 129 | 22.7 | 9,742 | 0 |
<!-- end -->

Thinned in 2035:

<!-- table fire_thin | Year | Tpa | BA | TopHt | QMD | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 | 13 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 | 13 |
| 2045 | 109 | 101 | 87 | 13.0 | 3,330 | 80 |
| 2055 | 79 | 97 | 95 | 15.0 | 3,436 | 20 |
| 2065 | 74 | 111 | 101 | 16.6 | 4,169 | 25 |
| 2075 | 68 | 124 | 108 | 18.2 | 4,915 | 30 |
| 2085 | 64 | 135 | 113 | 19.7 | 5,616 | 35 |
| 2095 | 59 | 145 | 118 | 21.2 | 6,251 | 39 |
| 2105 | 55 | 153 | 122 | 22.6 | 6,811 | 44 |
| 2115 | 50 | 160 | 127 | 24.1 | 7,346 | 45 |
| 2125 | 47 | 166 | 131 | 25.5 | 7,811 | 0 |
<!-- end -->

![Trees per acre over the years, with and without thinning before the fire](img/fire_tpa.svg)

Between 2045 and 2055 the unthinned stand loses 83 of its 216 trees; without a fire it would have lost 18. The thinned stand loses 30 of 109, a
smaller share. At the end it has fewer trees with larger diameters.

In this example the effect of the thinning is small. The fire killed mainly small trees, so the average diameter increases in both stands.
In more severe weather or with more fuel, the difference can be large. It should therefore be determined by simulation for each stand.

Two factors have a major influence on the survival of trees:

- **Bark thickness.** Thick bark protects the trunk. Large larches and ponderosa pines have thick bark; lodgepole pine and grand fir do not.
- **Ladder fuels.** Low branches and small trees carry flames from the ground into the crowns. A thinning from below removes them.

## Prescribed fire

A fire can also be a treatment. In moist conditions and light wind it consumes dead wood and kills mainly small trees. `fire_rx.yaml` contains such a fire in 2035, followed by the same wildfire in 2045:

```yaml
    - SIMFIRE: { date: 2035, wind: 6, moisture_code: 3, temp: 65 }     # prescribed fire: moist fuels, light wind
    - SIMFIRE: { date: 2045, wind: 20, moisture_code: 1, temp: 85 }
```

<!-- table fire_rx | Year | Tpa | BA | TopHt | QMD | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Mortality](../GLOSSARY.md#mortality), cu ft a year |
| --- | --: | --: | --: | --: | --: | --: |
| 2025 | 250 | 77 | 71 | 7.5 | 1,956 | 13 |
| 2035 | 233 | 107 | 79 | 9.2 | 3,056 | 107 |
| 2045 | 128 | 94 | 87 | 11.6 | 2,954 | 74 |
| 2055 | 85 | 90 | 94 | 13.9 | 3,096 | 16 |
| 2065 | 80 | 106 | 101 | 15.6 | 3,902 | 21 |
| 2075 | 75 | 121 | 107 | 17.2 | 4,711 | 27 |
| 2085 | 70 | 134 | 112 | 18.7 | 5,482 | 32 |
| 2095 | 66 | 146 | 117 | 20.2 | 6,214 | 38 |
| 2105 | 61 | 155 | 121 | 21.6 | 6,850 | 43 |
| 2115 | 57 | 163 | 125 | 23.0 | 7,437 | 45 |
| 2125 | 53 | 170 | 129 | 24.3 | 7,986 | 0 |
<!-- end -->

In this stand the prescribed fire itself kills many trees, because most of them are still thin-barked. The wildfire then kills 43 of the remaining 128, about the same share as without treatment.
The thinning was more effective here. In stands of older trees with thick bark, prescribed fire gives a different result.

## Exercises

1. Simulate milder conditions with `moisture_code: 3` and `wind: 5`, which are typical of a [prescribed fire](../GLOSSARY.md#prescribed-fire).
2. Remove `PILEBURN` and compare the mortality in the thinned stand.
3. Move the fire to 2085 and examine whether larger trees survive.

Fuel, moisture and the reports of the fire model are described in [Fire, fuels and snags](../keywords/fire.md).

**Next:** [Conditional rules](05-rules.md)
