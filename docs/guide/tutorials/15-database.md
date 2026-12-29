# 15. Database output

**Objectives:** obtaining results for individual trees and for the carbon in the stand. **Time:** 15 minutes. **Prerequisites:** [Thinning](02-thinning.md).

The summary contains one line per cycle. More detailed results can be written to a database, the file `FVSOut.db`, which can be opened with Python, R, Excel and free programs such as
[DB Browser for SQLite](https://sqlitebrowser.org).

## Selecting the output tables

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
    - CARBCUT: {}                # and the carbon in harvested wood
    - END: {}
  treatments:
    - thinbba: { year: 2035, ba: 80 }
  treelist: {}
```
<!-- end -->

The block from `DATABASE` to `END` lists the tables. Two of them also require a keyword outside the block: `TREELIST` lists the trees, and `CARBREPT` computes
the carbon.

```bash
fvsjl run mystands/database.yaml
```

The file `FVSOut.db` is created in the folder in which the command was started. A second run adds its results to the existing file; delete the file to start with an empty database.

## Querying the database

Databases are queried in SQL. The following query lists the species in 2025 and one hundred years later:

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

`TPA` is the number of trees per acre that a record represents. The number of trees is therefore the sum of `TPA`, not the number of rows.

The following table shows the [carbon](../GLOSSARY.md#carbon) in the stand:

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

The values are in tons per acre. The carbon in living trees increases by only 3 tons between 2025 and 2035, compared with 7 tons per decade later, because the thinning of 2035
removed part of it with the wood. The carbon in dead trees and in wood on the ground increases continuously as a result of mortality.

The keyword `CARBCUT` adds the carbon in the harvested wood, in the table `FVS_Hrv_Carbon`. After the thinning of 2035:

<!-- sql database | SELECT Year, Products AS in_products, Landfill AS in_landfills, Energy AS burned_for_energy, Emissions AS emitted, Merch_Carbon_Stored AS still_stored FROM FVS_Hrv_Carbon WHERE Year BETWEEN 2035 AND 2085 -->
| Year | in_products | in_landfills | burned_for_energy | emitted | still_stored |
| --- | --- | --- | --- | --- | --- |
| 2035 | 1.3 | 0 | 0.4 | 0.2 | 1.3 |
| 2045 | 0.8 | 0.2 | 0.5 | 0.3 | 1.0 |
| 2055 | 0.6 | 0.3 | 0.6 | 0.3 | 0.9 |
| 2065 | 0.5 | 0.4 | 0.6 | 0.3 | 0.9 |
| 2075 | 0.4 | 0.4 | 0.7 | 0.4 | 0.8 |
| 2085 | 0.4 | 0.4 | 0.7 | 0.4 | 0.8 |
<!-- end -->

`burned_for_energy` and `emitted` are sums since the harvest. Part of the carbon remains in products and landfills for decades. The total of a stand and its products is the sum of `Total_Stand_Carbon` and `Merch_Carbon_Stored`.

## Access from Python

```python
import sqlite3
db = sqlite3.connect("FVSOut.db")
for year, carbon in db.execute("SELECT Year, Total_Stand_Carbon FROM FVS_Carbon"):
    print(year, carbon)
```

All tables and the keywords they require are described in [Output and database](../keywords/output.md).

**Next:** [Multiple stands](16-many-stands.md)
