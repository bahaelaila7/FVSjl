# 13. Alternative treatments

**Objectives:** comparing several treatments of a stand in one run. **Time:** 10 minutes. **Prerequisites:** [Shared harvest target](11-landscape-harvest.md).

In a landscape run, a stand can be divided into parts that are treated differently from a given moment. Each part continues as a stand of its own. This allows alternatives to be compared from the same starting
point without separate files.

![Wood in stand B2 for one hundred years: without treatment, after a thinning, and after a clear cut with planting](img/land_options.svg)

## Defining the alternatives

`ALSOTRY` begins a further set of activities for the same event. In 2035, stand B2 receives three:

<!-- part options.key | IF | ENDIF -->
```text
IF
YEAR EQ 2035
THEN
ALSOTRY
COMMENT
no treatment
END
ALSOTRY
THINBBA                     80
ALSOTRY
THINDBH                      0       999         1
ESTAB
PLANT              1        DF       300        90
END
ENDIF
```
<!-- end -->

| Part | Treatment |
|---|---|
| First `ALSOTRY` | None; the comment takes the place of an activity. |
| Second `ALSOTRY` | Thinning from below to a basal area of 80. |
| Third `ALSOTRY` | Clear cut and planting of 300 Douglas-fir per acre. |

```bash
fvsjl run --landscape mylandscape/options.key --variant IE
```

## Results

The summary file contains one table for each part:

<!-- branches options | No treatment | Thinning | Clear cut and planting -->
| Alternative | Board feet cut in 2035 | Basal area 2045 | Basal area 2125 | Volume 2125, cu ft |
| --- | --: | --: | --: | --: |
| No treatment | 0 | 188 | 215 | 11,201 |
| Thinning | 19,521 | 84 | 103 | 5,319 |
| Clear cut and planting | 38,464 | 1 | 300 | 10,535 |
<!-- end -->

The planted stand reaches the volume of the thinned stand after about fifty years. After ninety years its volume is close to that of the untreated stand, and it has the greatest basal area of the three.

The report also contains a table of all parts together, weighted by their share of the stand:

<!-- report options | 1 | COMPOSITE YIELD STATISTICS | 12 -->
```text
                                       COMPOSITE YIELD STATISTICS
 ------------------------------------------------------------------------------------------------------
                VOLUME PER ACRE   REMOVALS/TREATED ACRE            AVE   GROWTH
                ----------------- -----------------------  BA/     DOM ----------- TOTAL  FRACTION
          TREES TOTAL MERCH MERCH TREES TOTAL MERCH MERCH ACRE     HT  PRD ACC MOR SAMPLE OF AREA  MGMT
 YEAR AGE /ACRE CU FT CU FT BD FT /ACRE CU FT CU FT BD FT SQFT CCF FT  YRS CUFT/YR WEIGHT TREATED  ID
 ---- --- ----- ----- ----- ----- ----- ----- ----- ----- ---- --- --- --- --- --- ------ -------- ----
 2025 100   125  6692  6111 34675     0     0     0     0  172 157 112  10 121  63     12 0.000000 NONE
 2035 110   113  7275  6658 38464   101  5596  5103 28993   87  74  79  10  57  28     12 0.666667 NONE
 2045 120   132  3834  3537 21303     0     0     0     0   91  77  84  10  60  30     12 0.000000 NONE
 2055 130   119  4140  3792 23272     0     0     0     0   97  85  94  10  86  30     12 0.000000 NONE
 2065 140   111  4694  4221 26112     0     0     0     0  114 103 104  10 112  33     12 0.000000 NONE
```
<!-- end -->

By default all parts have the same weight. The first field of `ALSOTRY` changes it: with `ALSOTRY   0.7` a part represents 70 percent of the area.

## Combining alternatives with a harvest target

Alternatives can depend on a policy. With the condition `SELECTED EQ 1`, only the stands selected in a period are divided. A policy with `EXACT` uses the same mechanism: it divides the last
selected stand into a part that is cut and a part that is not.

**Next:** [Pine beetle outbreak](14-landscape-beetles.md)
