# 4. Fire

**You will learn:** how to burn a stand, and how to test whether a thinning helps. **Time:** 15 minutes. **Before:** [Thin the stand](02-thinning.md).

A wildfire reaches Bear Creek in 2045, on a dry day with 20 miles per hour of wind. Does it matter whether somebody thinned ten years earlier?

<StandPlayer runs="fire:Not thinned,fire_thin:Thinned in 2035" start="3">

![Trees per acre over the years, with and without thinning before the fire](img/fire_tpa.svg)

</StandPlayer>

Brown trees are [dead](../GLOSSARY.md#snag). They stay standing for years, then fall.

## The plan

The fire has its own part of FVS, the [Fire and Fuels Extension](../GLOSSARY.md#ffe). `FMIN` opens it, `END` closes it, and what is
between them is about fire:

```yaml
  raw_keywords:
    - FMIN: {}
    - SIMFIRE: { date: 2045, wind: 20, moisture_code: 1, temp: 85 }
    - END: {}
```

- `wind` in miles per hour, `temp` in degrees Fahrenheit
- `moisture_code` from 1, very dry, to 4, wet

`fire_thin.yaml` has the thinning of the last tutorial as well, and `PILEBURN`, which burns the cut branches in piles a year after. Without that, the
branches lie on the ground and feed the fire.

## What happened

Not thinned:

<!-- table fire | Year | Tpa | BA | TopHt | QMD | TCuFt | Mort -->
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Dying](../GLOSSARY.md#mortality), cu ft a year |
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
| Year | [Trees per acre](../GLOSSARY.md#trees-per-acre) | [Basal area](../GLOSSARY.md#basal-area), sq ft | [Top height](../GLOSSARY.md#top-height), ft | [Average diameter](../GLOSSARY.md#quadratic-mean-diameter), in | [Volume](../GLOSSARY.md#total-volume), cu ft | [Dying](../GLOSSARY.md#mortality), cu ft a year |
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

Between 2045 and 2055 the crowded stand loses 83 of its 216 trees. Without a fire it would have lost 18. The thinned stand loses 30 of 109, a
smaller share. It has fewer trees at the end, but thicker ones.

So the thinning helped a little. This fire killed the small trees first: the average diameter goes up in both stands.
In worse weather or with more to burn, the difference can be large. That is what you use FVS for: to find out for *your* stand.

Two things decide how many trees live:

- **Bark.** Thick bark protects the trunk. Large larches and ponderosa pines have it, lodgepole pine and grand fir do not.
- **The way up.** Low branches and small trees carry flames from the ground into the crowns. A thinning from below takes this ladder away.

## Try it

1. Make the day milder: `moisture_code: 3` and `wind: 5`. This is what a [prescribed fire](../GLOSSARY.md#prescribed-fire) looks like.
2. Remove `PILEBURN`. Does the thinning still help?
3. Move the fire to 2085. Do thicker trees come through?

Fuel, moisture and the reports of the fire model: [Fire and fuels](../keywords/fire.md).

**Next:** [Let the stand decide](05-rules.md)
