# Read the results

Every run gives a summary: one line per [cycle](GLOSSARY.md#cycle), usually ten years. All numbers are **per acre**.

FVS writes it without headings, for other programs to read:

```text
2025  45   250  77  158  92  71  7.5  1956  1384     0  6975     0     0     0     0     0  77  158  92  71  7.5      10  123    13    30.8 201 14
```

For the same table with headings, ask for `--output csv` and open it in a spreadsheet:

```bash
julia --project bin/fvsjl-run.jl mystands/grow.yaml --output csv -o mystands/grow_result.csv
```

## The columns

| Column | Name in the CSV | What it says |
|--:|---|---|
| 1 | `Year` | the year |
| 2 | `Age` | [age of the stand](GLOSSARY.md#stand-age) |
| 3 | `Tpa` | [trees per acre](GLOSSARY.md#trees-per-acre) |
| 4 | `BA` | [basal area](GLOSSARY.md#basal-area), square feet: how full the stand is |
| 5 | `SDI` | [stand density index](GLOSSARY.md#stand-density-index): crowding, comparable between young and old stands |
| 6 | `CCF` | [crown competition factor](GLOSSARY.md#crown-competition-factor) |
| 7 | `TopHt` | [top height](GLOSSARY.md#top-height), feet |
| 8 | `QMD` | [average diameter](GLOSSARY.md#quadratic-mean-diameter), inches |
| 9 to 12 | `TCuFt`, `MCuFt`, `SCuFt`, `BdFt` | wood: [total](GLOSSARY.md#total-volume), [merchantable](GLOSSARY.md#merchantable-volume) and sawlog volume in cubic feet, and [board feet](GLOSSARY.md#board-foot) |
| 13 to 17 | `RTpa`, `RTCuFt`, `RMCuFt`, `RSCuFt`, `RBdFt` | **what was cut** in that year: trees and the same four volumes |
| 18 to 22 | `ATBA`, `ATSDI`, `ATCCF`, `ATTopHt`, `ATQMD` | columns 4 to 8 again, **after the cut** |
| 23 | `PrdLen` | years to the next line |
| 24 | `Accret` | wood that grows, cubic feet a year |
| 25 | `Mort` | wood in trees that die, cubic feet a year |
| 26 | `MAI` | [mean annual increment](GLOSSARY.md#mean-annual-increment) |
| 27 | `ForType` | [forest type](GLOSSARY.md#forest-type), a code of the national inventory |
| 28 | `SizeCls` | size of most trees: 1 sawtimber, 2 pole size, 3 seedlings and saplings, 5 no stand |
| 29 | `StkCls` | [stocking](GLOSSARY.md#stocking): 1 too full, 2 full, 3 medium, 4 poor, 5 none. In the `.sum` file it stands right behind the size: `14` |

Columns 1 to 12 describe the stand **before** the cut of that year. So a thinning in 2035 shows in the "after" columns of 2035 and in the first columns of
2045.

## Four questions to ask

1. **Is it getting too full?** Look at `BA` or `SDI`. When they stop rising while trees still grow, the stand is at its limit and trees are dying.
2. **How much dies?** Compare `Mort` with `Accret`. When half of what grows dies again, a thinning would have used that wood.
3. **Are the trees getting thicker?** `QMD`. A thinning from below raises it at once.
4. **What did the cut bring?** `RBdFt` for sawn lumber, `RTCuFt` for all wood.

## More than one line per cycle

The summary has averages only. For single trees, dead wood, carbon or fire, write the results [to a database](tutorials/06-database.md), or ask for the full
text report with `--output mainout`. The report is FVS's own, with tables and notes on every keyword.
