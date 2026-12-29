# 6. Results in a database

**You will learn:** how to get at every single tree, and at the carbon in the stand. **Time:** 15 minutes. **Before:** [Thin the stand](02-thinning.md).

The summary has one line per cycle. A database holds the rest. It is one file, `FVSOut.db`, that Python, R, Excel and free programs such as
[DB Browser for SQLite](https://sqlitebrowser.org) can open.

## Say what you want to keep

<!-- file database.yaml -->
```yaml
format: fvs-stand/v1
variant: IE                      # Inland Empire: northern Idaho, eastern Washington, western Montana
stand:
  stdident: "BEAR_CREEK database"
  invyr: 2025                    # the year the trees were measured
  numcycle: 10                   # ten cycles of ten years
  noautoes: true                 # no automatic seedlings
  design: { fixed_plot: 10, break_dbh: 999, plots: 4 }        # four plots of 1/10 acre
  stdinfo: { forest: 117, habitat: 520, age: 45, aspect: 0, slope: 15, elev: 36 }
  raw_keywords:
    - DATABASE: {}               # which tables to write
    - SUMMARY: {}
    - TREELIDB: {}
    - CARBREDB: {}
    - END: {}
    - TREELIST: { date: 0 }      # list the trees in every cycle
    - FMIN: {}
    - CARBREPT: {}               # work out the carbon
    - END: {}
  treatments:
    - thinbba: { year: 2035, ba: 80 }
  treelist: {}
```
<!-- end -->

The block from `DATABASE` to `END` lists the tables. Two of them also need a request outside: `TREELIST` lists the trees, and `CARBREPT` works out
the carbon.

```bash
julia --project bin/fvsjl-run.jl mystands/database.yaml
```

Now there is a `FVSOut.db` in the folder where you ran the command. A second run adds to it, so delete the file when you want to start fresh.

## Ask it questions

You ask a database in SQL. Which species were there in 2025, and which are there a hundred years later?

```sql
SELECT Year, SpeciesFVS, round(sum(TPA)) AS trees, round(sum(TPA * DBH * DBH * 0.005454)) AS basal_area
FROM FVS_TreeList WHERE Year IN (2025, 2125) GROUP BY Year, SpeciesFVS ORDER BY Year, basal_area DESC
```

<!-- sql database | SELECT Year, SpeciesFVS, round(sum(TPA)) AS trees, round(sum(TPA * DBH * DBH * 0.005454)) AS basal_area FROM FVS_TreeList WHERE Year IN (2025, 2125) GROUP BY Year, SpeciesFVS ORDER BY Year, basal_area DESC -->
| Year | SpeciesFVS | trees | basal_area |
| --- | --- | --- | --- |
| 2025 | DF | 83 | 27 |
| 2025 | GF | 90 | 16 |
| 2025 | LP | 48 | 15 |
| 2025 | WL | 20 | 12 |
| 2025 | PP | 10 | 6 |
| 2125 | DF | 28 | 101 |
| 2125 | GF | 11 | 41 |
| 2125 | PP | 6 | 22 |
| 2125 | LP | 6 | 11 |
| 2125 | WL | 4 | 9 |
<!-- end -->

`TPA` says how many trees per acre a record stands for, so you always add up `TPA` and never count rows.

How much [carbon](../GLOSSARY.md#carbon) is in the stand?

<!-- sql database | SELECT Year, Aboveground_Total_Live AS live_trees, Standing_Dead AS dead_trees, Forest_Down_Dead_Wood AS wood_on_ground, Forest_Floor AS litter, Total_Stand_Carbon AS total FROM FVS_Carbon -->
| Year | live_trees | dead_trees | wood_on_ground | litter | total |
| --- | --- | --- | --- | --- | --- |
| 2025 | 16.8 | 0 | 4.6 | 3.5 | 29.2 |
| 2035 | 19.9 | 1.1 | 4.2 | 4.4 | 36.3 |
| 2045 | 26.8 | 1.5 | 3.5 | 3.8 | 43.5 |
| 2055 | 33.9 | 2.1 | 3.6 | 3.9 | 52.8 |
| 2065 | 40.2 | 3.0 | 4.2 | 3.9 | 62.0 |
| 2075 | 46.2 | 4.0 | 5.1 | 4.0 | 71.6 |
| 2085 | 51.5 | 5.1 | 6.2 | 4.0 | 80.7 |
| 2095 | 56.2 | 6.0 | 7.6 | 4.1 | 89.1 |
| 2105 | 60.2 | 7.0 | 9.1 | 4.1 | 96.8 |
| 2115 | 63.6 | 7.9 | 10.6 | 4.1 | 103.9 |
<!-- end -->

The numbers are tons per acre. Between 2025 and 2035 the living trees gain only 3 tons, and later 7 tons in ten years: the thinning of 2035 took some
away with the wood. Dead trees and wood on the ground hold more and more, because trees keep dying.

## From Python

```python
import sqlite3
db = sqlite3.connect("FVSOut.db")
for year, carbon in db.execute("SELECT Year, Total_Stand_Carbon FROM FVS_Carbon"):
    print(year, carbon)
```

All tables and what they need: [Output and database](../keywords/output.md).

**Next:** [Many stands at once](07-many-stands.md)
