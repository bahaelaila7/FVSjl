# 2. Thin the stand

**You will learn:** how to cut trees, and how to compare two plans fairly. **Time:** 15 minutes. **Before:** [Your first stand](01-first-stand.md).

Bear Creek gets crowded. What if we cut some trees in 2035? There are two simple ways. Cut the **small** trees
([thinning from below](../GLOSSARY.md#thinning-from-below)), or cut the **big** ones ([thinning from above](../GLOSSARY.md#thinning-from-above)). Both
times we stop when a [basal area](../GLOSSARY.md#basal-area) of 80 is left.

<StandPlayer runs="thin:Small trees cut,thin_above:Big trees cut,grow:Not thinned" start="2">

| Small trees cut | Big trees cut |
|---|---|
| ![After cutting the small trees](img/thin/03.svg) | ![After cutting the big trees](img/thin_above/03.svg) |

</StandPlayer>

## One more line in the plan

Take `grow.yaml` and add the cut:

```yaml
  treatments:
    - thinbba: { year: 2035, ba: 80 }      # from below, down to 80 square feet per acre
```

`thinbba` is short for "thin from below to a basal area". For the big trees write `thinaba` ("above"). Both are in your folder, as `thin.yaml` and
`thin_above.yaml`:

```bash
julia --project bin/fvsjl-run.jl mystands/thin.yaml
julia --project bin/fvsjl-run.jl mystands/thin_above.yaml
```

## What the cut took

To reach the same basal area, **117 small trees** had to go, or only **25 big ones**. The 25 gave more than twice the lumber:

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

(The columns show the state before the cut, then the cut, then basal area and diameter after it.)

## What it did in the long run

![Basal area over a hundred years for the three plans](img/thin_ba.svg)

![Average diameter over a hundred years for the three plans](img/thin_qmd.svg)

Three things are worth seeing:

- **Cutting small trees gives thicker trees**: 24.8 inches on average in 2125, against 21.4 without a cut.
- **Cutting big trees leaves almost no trace** after a hundred years. The small ones took their place, and the income came early.
- **Thinning hardly makes more wood.** With what was cut added, cutting big trees gives 6 percent more than leaving the stand alone, and cutting small trees
  17 percent less. People thin for thicker trees, earlier income, healthier trees or less fire.

This is why you always run **the same stand without the treatment** as well. Without it, you would have believed the thinning made the trees grow.

## Try it

1. Thin harder: `ba: 50`. Does the stand ever catch up?
2. Thin twice: add a second line for 2075.
3. Keep the pines: add `species` to choose what is cut. `thindbh: { year: 2035, dmin: 0, dmax: 999, species: GF }` cuts the grand firs only.

All ways to cut are on the page [Thinning and harvest](../keywords/thinning.md).

**Next:** [Cut and plant](03-planting.md)
