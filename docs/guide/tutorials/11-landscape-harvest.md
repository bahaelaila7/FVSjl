# 11. Shared harvest target

**Objectives:** projecting several stands together and distributing one harvest target over them. **Time:** 15 minutes. **Prerequisites:** [Conditional rules](05-rules.md).

In the previous tutorials each stand is simulated on its own. A *landscape run* projects all stands together, one period at a time, so that they can share a target, take account of their
neighbors or exchange beetles. This function corresponds to the Parallel Processing Extension of FVS, which was part of FVS until 2014. Tutorials 11 to 14 present its main capabilities.

## The landscape

The example forest consists of twelve stands of 20 acres in three rows (A to C) and four columns (1 to 4). The stands differ in age and density. Two ways of managing them are compared:

- **Own rule:** each stand is thinned to a basal area of 80 as soon as it exceeds 150, as in [tutorial 5](05-rules.md).
- **Shared target:** about 700,000 board feet are cut in the whole forest in each decade, from the densest stands first.

![Wood cut in each decade: with separate rules most of it in the first decade and none in three others; with the shared target about 700 thousand board feet in nine of ten decades](img/land_flow.svg)

With separate rules, half of the forest is cut in the first decade, and in three later decades there is no harvest. The shared target distributes the harvest evenly.

## Running the example

Copy the example files, then run the landscape:

```bash
cp -r docs/guide/tutorials/files/landscape mylandscape
fvsjl run --landscape mylandscape/shared.key --variant IE
```

The report `shared.out` and the summary tables `shared.sum` appear next to the keyword file. Landscape runs require keyword files in the `.key` form; YAML files are not supported.

::: info Messages at the end of the report
FVS ends the report of every landscape run with the messages FVS06 and FVS02 and the exit status 20. FVSjl reproduces them. They do not indicate an error in the run.
:::

## The master keyword file

A landscape has one *master* keyword file. It begins with the schedule and the options for all stands:

<!-- part shared.key | STARTYR | AREALOCS -->
```text
STARTYR         2025
MSTRINT                     10
MSTRCYCS          10
OPEN               2
forest.tre
AREALOCS
```
<!-- end -->

| Line | Meaning |
|---|---|
| `STARTYR`, `MSTRINT`, `MSTRCYCS` | The run starts in 2025 and has ten periods of ten years. |
| `OPEN` | The file `forest.tre` holds the trees of all stands, one list after the other. |
| `AREALOCS` | Position and area of each stand. The records follow, up to `-999`. |

The harvest target is defined in a *policy*:

<!-- part shared.key | NOTEXACT | END -->
```text
NOTEXACT
MSPOLICY           1         1
MSPLABEL= ALL
TARGET= 700000
PRIORITY= BBA
CREDIT= (BBDFT-ABDFT)*STNDAREA
END
```
<!-- end -->

| Line | Meaning |
|---|---|
| `NOTEXACT` | Whole stands are cut. With `EXACT`, the last stand is divided so that the target is met exactly. |
| `MSPLABEL= ALL` | The policy applies to all stands with the label `ALL`. |
| `TARGET=` | The amount to be cut in each period: 700,000 board feet. |
| `PRIORITY= BBA` | Stands with the greatest basal area before cutting are considered first. |
| `CREDIT=` | The contribution of a stand: board feet before the cut minus board feet after it, per acre, multiplied by the area of the stand. |

Each stand follows between `ADDSTAND` and `PROCESS`, with the same keywords as in an ordinary run:

<!-- part shared.key | ADDSTAND | PROCESS -->
```text
ADDSTAND
STDIDENT
A1                         Bear Creek
NOAUTOES
DESIGN                      10       999         4
STDINFO          117       520        45         0        15        36
INVYEAR         2025
NUMCYCLE          10
SPLABEL
ALL
IF
SELECTED EQ 1
THEN
THINBBA                     80
ENDIF
TREEFMT
(I4,I5,F4.0,I2,1X,A2,F5.1,T40,F3.1,T24,F4.0,T40,F3.0,T40,F3.1,T28,I3,
T40,6I2,2I1,5I2,F3.0)
TREEDATA           2
PROCESS
```
<!-- end -->

`SPLABEL` assigns the label. `SELECTED EQ 1` is true in the periods in which the policy selects the stand; the activities after `THEN` are then carried out. The file ends with the keywords that start the
projection and print the tables:

<!-- part shared.key | PROJECT | STOP -->
```text
PROJECT
COPYSUM
YIELDS
STOP
```
<!-- end -->

## Results

**Own rule**

![Maps of the forest in each decade with separate rules: six of twelve stands are cut in 2025](img/land_own.svg)

**Shared target**

![Maps of the forest in each decade with the shared target: two stands are cut in most decades, more towards the end](img/land_shared.svg)

<!-- flow own_rule | shared -->
| Year | `own_rule.key`, thousand board feet | `shared.key`, thousand board feet |
| --- | --: | --: |
| 2025 | 2,084 | 896 |
| 2035 | 374 | 754 |
| 2045 | 431 | 845 |
| 2055 | 472 | 726 |
| 2065 | 0 | 753 |
| 2075 | 0 | 933 |
| 2085 | 0 | 694 |
| 2095 | 363 | 719 |
| 2105 | 353 | 705 |
| 2115 | 402 | 317 |
| **Total** | **4,478** | **7,342** |
<!-- end -->

The report lists the decision for each period. In 2025, stands C3 and B4 are sufficient to reach the target:

<!-- report shared | 1 | TARGETED RESOURCE | 12 -->
```text
 YEAR= 2025  MASTER CYCLE= 1  POLICY= 1  TARGETED RESOURCE=  0.7000000E+06  MSPLABEL= ALL
 ------------------------------------------------------------  ------------------------------------------------------------
 STDIDENT                   MGMT  PRIORITY    CREDIT   SELECT  STDIDENT                   MGMT  PRIORITY    CREDIT   SELECT
 -------------------------- ---- ---------- ---------- ------  -------------------------- ---- ---------- ---------- ------
 C3                              0.2102E+03 0.4992E+06   YES   B4                              0.2040E+03 0.3972E+06   YES
 A3                              0.1857E+03 0.0000E+00   NO    B1                              0.1733E+03 0.0000E+00   NO
 B2                              0.1721E+03 0.0000E+00   NO    A2                              0.1618E+03 0.0000E+00   NO
 C2                              0.1375E+03 0.0000E+00   NO    C4                              0.1280E+03 0.0000E+00   NO
 B3                              0.1203E+03 0.0000E+00   NO    A1                              0.9329E+02 0.0000E+00   NO
 C1                              0.8159E+02 0.0000E+00   NO    A4                              0.5902E+02 0.0000E+00   NO

 SELECTED RESOURCE= 0.8963821E+06  NON-SELECTED RESOURCE SUPPLY= 0.0000000E+00  TOTAL= 0.8963821E+06  PERCENT OF TARGET= 128.1
```
<!-- end -->

The maps also show the limits of the target. From 2085 the selected stands have been thinned before and yield less, so more stands must be cut each time. In 2105 all twelve are cut, and in 2115 the
remaining volume is not sufficient. A target of 700,000 board feet per decade cannot be sustained in this forest beyond 2105 with this treatment.

## Exercises

1. Reduce `TARGET=` to 500000 and determine whether the harvest can be sustained until 2115.
2. Replace `NOTEXACT` with `EXACT`. The report then shows which stand is divided, and what share of it is cut.
3. Replace `PRIORITY= BBA` with `PRIORITY= AGE`.

All keywords are described in [Landscape runs](../keywords/landscape.md).

**Next:** [Clear cuts and neighboring stands](12-landscape-neighbors.md)
