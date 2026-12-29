# 12. Pine beetle outbreak

**Objectives:** simulating the spread of an insect outbreak between stands. **Time:** 15 minutes. **Prerequisites:** [Shared harvest target](09-landscape-harvest.md).

The Westwide Pine Beetle model simulates an outbreak of mountain pine beetle, western pine beetle or *Ips* year by year. Beetles that emerge from killed trees fly to other stands. Their choice depends on the distance
and on the condition of the trees there.

The example has twelve stands of lodgepole pine with 160 acres each, in the Blue Mountains variant (BM). The outbreak starts in stand B2.

![Maps of the losses in each year of a drought: the outbreak begins in B2 and covers the whole landscape within five years](img/land_drought.svg)

## Defining the outbreak

A block `BMPPIN` … `END` before the first stand describes the beetles and the weather:

<!-- part beetle_drought.key | BMPPIN | END -->
```text
BMPPIN
BMPARM             1                   7
RANNSEED       12345
VARYRAIN           1         1        -2
DISPERSE                    10
END
```
<!-- end -->

| Line | Meaning |
|---|---|
| `BMPARM` | Mountain pine beetle (1); its host is species 7, lodgepole pine. |
| `RANNSEED` | Start of the random numbers, so that the run can be repeated. |
| `VARYRAIN` | A constant drought. Without this line, the weather has no influence. |
| `DISPERSE` | Starts the outbreak, for at most ten years. |

::: warning Position of `DISPERSE`
`DISPERSE` must be placed before the first `ADDSTAND` and after all other keywords of the block that have a date. The outbreak includes the stands that follow it. In any other position it includes none and does not take place.
:::

The model also requires the positions and areas of the stands (`AREALOCS`), in miles and acres. A second block after the last stand specifies the trees that have already been attacked, because the stands
must be known at that point:

<!-- part beetle_drought.key | BMHIST | -999 -->
```text
BMHIST
B2                                     5      40.0
-999
```
<!-- end -->

In stand B2, 40 trees per acre of size class 5 (12 to 15 inches in diameter) are infested. In each stand, `BMIN` requests a yearly table:

<!-- part beetle_drought.key | BMIN | END -->
```text
BMIN
MAINOUT         2025       100         1
END
```
<!-- end -->

```bash
fvsjl run --landscape mylandscape/beetle.key --variant BM
fvsjl run --landscape mylandscape/beetle_drought.key --variant BM
```

## Results

The yearly table is written to `beetle.bmm`; the losses of the whole landscape can be obtained with `BMOUT`. In average weather, the outbreak remains almost entirely in the stand in which it started:

![Maps of the losses in each year in average weather: up to 21 percent in B2, a few percent in the adjacent stands](img/land_beetle.svg)

<!-- losses beetle | beetle_drought -->
| Stand | Basal area killed by the tenth year, `beetle.key` | Basal area killed by the tenth year, `beetle_drought.key` |
| --- | --: | --: |
| A1 | 0 % | 62 % |
| A2 | 2 % | 74 % |
| A3 | 2 % | 74 % |
| A4 | 0 % | 44 % |
| B1 | 4 % | 78 % |
| B2 | 21 % | 82 % |
| B3 | 2 % | 74 % |
| B4 | 1 % | 69 % |
| C1 | 0 % | 55 % |
| C2 | 6 % | 80 % |
| C3 | 2 % | 74 % |
| C4 | 0 % | 65 % |
<!-- end -->

Drought weakens the trees. The beetles reproduce more successfully, reach the adjacent stands in the first two years and the most distant ones by the sixth.

## Countermeasures

The block after the stands can also contain treatments for selected stands and years:

| Keyword | Treatment |
|---|---|
| `SANITIZE` | Removal of infested trees |
| `SALVAGE` | Removal of trees that have been killed |
| `SPRAY` | Protection of trees with an insecticide |
| `RPHERO`, `APHERO` | Repelling or attracting pheromones |

They are described with all other options in [Westwide pine beetle](../keywords/pine-beetle.md).

## Exercises

1. Move the start of the outbreak from B2 to A4, where the trees are small.
2. Thin all stands before the outbreak and compare the losses. A thinning from below leaves the large trees, which beetles prefer.

## Further capabilities of landscape runs

- **Interrupting a run:** `PAUSE` saves the landscape after a given period, and `RESTORE` continues it.
- **Templates:** `TEMPLATE` applies the options of one stand to all following stands.
- **Grouped output:** `BYMGMID` and `BYSPLAB` print one combined table for each group of stands.
- **External programs:** the selection of stands can be made by a separate program.

All keywords are described in [Landscape runs](../keywords/landscape.md).

This is the last tutorial. The [recipes](../RECIPES.md) provide short examples for common tasks, and all keywords are described in the [keyword reference](../KEYWORDS.md).
