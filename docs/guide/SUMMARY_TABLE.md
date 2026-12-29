# The summary table

Every run produces a summary with one line per [cycle](GLOSSARY.md#cycle), usually ten years. All values are **per acre**.

FVS writes the summary without column headings, for processing by other programs:

```text
2025  45   250  77  158  92  71  7.5  1956  1384     0  6975     0     0     0     0     0  77  158  92  71  7.5      10  123    13    30.8 201 14
```

The option `--output csv` writes the same table with headings, for use in a spreadsheet:

```bash
fvsjl run mystands/grow.yaml --output csv -o mystands/grow_result.csv
```

## Columns

| Column | Name in the CSV | Description |
|--:|---|---|
| 1 | `Year` | calendar year |
| 2 | `Age` | [age of the stand](GLOSSARY.md#stand-age) |
| 3 | `Tpa` | [trees per acre](GLOSSARY.md#trees-per-acre) |
| 4 | `BA` | [basal area](GLOSSARY.md#basal-area) in square feet, a measure of density |
| 5 | `SDI` | [stand density index](GLOSSARY.md#stand-density-index), a measure of density that is comparable between young and old stands |
| 6 | `CCF` | [crown competition factor](GLOSSARY.md#crown-competition-factor) |
| 7 | `TopHt` | [top height](GLOSSARY.md#top-height), feet |
| 8 | `QMD` | [average diameter](GLOSSARY.md#quadratic-mean-diameter), inches |
| 9 to 12 | `TCuFt`, `MCuFt`, `SCuFt`, `BdFt` | volume: [total](GLOSSARY.md#total-volume), [merchantable](GLOSSARY.md#merchantable-volume) and sawlog volume in cubic feet, and [board feet](GLOSSARY.md#board-foot) |
| 13 to 17 | `RTpa`, `RTCuFt`, `RMCuFt`, `RSCuFt`, `RBdFt` | **removals** in that year: trees and the same four volumes |
| 18 to 22 | `ATBA`, `ATSDI`, `ATCCF`, `ATTopHt`, `ATQMD` | columns 4 to 8 **after the cut** |
| 23 | `PrdLen` | years until the next line |
| 24 | `Accret` | volume growth, cubic feet per year |
| 25 | `Mort` | volume of trees that die, cubic feet per year |
| 26 | `MAI` | [mean annual increment](GLOSSARY.md#mean-annual-increment) |
| 27 | `ForType` | [forest type](GLOSSARY.md#forest-type), a code of the national inventory |
| 28 | `SizeCls` | size of most trees: 1 sawtimber, 2 pole size, 3 seedlings and saplings, 5 no stand |
| 29 | `StkCls` | [stocking](GLOSSARY.md#stocking): 1 overstocked, 2 full, 3 medium, 4 poor, 5 none. In the `.sum` file it directly follows the size class: `14` |

Columns 1 to 12 describe the stand **before** the cut of that year. A thinning in 2035 therefore appears in the "after" columns of 2035 and in the first columns of
2045.

## Interpreting the results

1. **Density.** `BA` and `SDI` show the density of the stand. When they no longer increase while the trees still grow, the stand has reached its limit and trees are dying.
2. **Mortality.** Compare `Mort` with `Accret`. When mortality reaches half of the growth, a thinning would have used that wood.
3. **Tree size.** `QMD` shows the average diameter. A thinning from below increases it immediately.
4. **Harvest.** `RBdFt` gives the sawn lumber and `RTCuFt` the total wood volume removed.

## More detailed output

The summary contains averages only. For individual trees, dead wood, carbon or fire, write the results [to a database](tutorials/15-database.md), or request the full
text report with `--output mainout`. This is the main report of FVS, with tables and notes on every keyword.
