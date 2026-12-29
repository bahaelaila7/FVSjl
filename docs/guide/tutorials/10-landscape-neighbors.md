# 10. Clear cuts and neighboring stands

**Objectives:** limiting the size of contiguous clear cuts. **Time:** 10 minutes. **Prerequisites:** [Shared harvest target](09-landscape-harvest.md).

Forest regulations often limit the size of a clear cut. Two adjacent stands that are cut at the same time count as one opening. A landscape run can take this into account because it knows which
stands share a border.

## The policy

In this example the target is an area: 60 acres, or three stands, are clear cut and planted with Douglas-fir in each decade.

<!-- part clearcut.key | NOTEXACT | END -->
```text
NOTEXACT
MSPOLICY           1         1
MSPLABEL= ALL
TARGET= 60
PRIORITY= BBA
CREDIT= SELECTED*STNDAREA
END
```
<!-- end -->

`SELECTED` is 1 for a selected stand and 0 otherwise, so the credit of a stand is its area if it is cut. The treatment in each stand:

<!-- part clearcut.key | IF | ENDIF -->
```text
IF
SELECTED EQ 1
THEN
THINDBH                      0       999         1
ESTAB
PLANT              1        DF       300        90
END
ENDIF
```
<!-- end -->

`THINDBH` removes all trees, and `PLANT` establishes 300 seedlings per acre one year later.

## Adding the limit

The file `clearcut_limit.key` also contains the borders between the stands and the largest permitted clear cut:

<!-- part clearcut_limit.key | NEIGHBOR | MXCLRCUT -->
```text
NEIGHBOR
A1                          A2                               933
A1                          B1                               933
A2                          A3                               933
A2                          B2                               933
A3                          A4                               933
A3                          B3                               933
A4                          B4                               933
B1                          B2                               933
B1                          C1                               933
B2                          B3                               933
B2                          C2                               933
B3                          B4                               933
B3                          C3                               933
B4                          C4                               933
C1                          C2                               933
C2                          C3                               933
C3                          C4                               933
-999
MXCLRCUT          20
```
<!-- end -->

| Line | Meaning |
|---|---|
| `NEIGHBOR` | Pairs of adjacent stands and the length of their common border, here in feet. |
| `MXCLRCUT` | Contiguous clear cuts cover at most 20 acres, the area of one stand. |

```bash
fvsjl run --landscape mylandscape/clearcut.key --variant IE
fvsjl run --landscape mylandscape/clearcut_limit.key --variant IE
```

## Results

![Maps of the forest in each decade without the limit: in 2035 the adjacent stands A2, B1 and B2 are cut together](img/land_clearcut.svg)

![Maps of the forest in each decade with the limit: no two adjacent stands are cut in the same decade](img/land_limit.svg)

<!-- cuts clearcut | clearcut_limit -->
| Year | Stands cut, `clearcut.key` | Stands cut, `clearcut_limit.key` |
| --- | --- | --- |
| 2025 | A3, B4, C3 | A3, B4, C3 |
| 2035 | A2, B1, B2 | A2, B1, C4 |
| 2045 | B3, C2, C4 | A1, B2, C1 |
| 2055 | A1, A4, C1 | A4, B3, C2 |
| 2065 | A3, B4, C3 | A3, B4, C3 |
| 2075 | A2, B1, B2 | A2, B1, C4 |
| 2085 | B3, C2, C4 | A1, B2, C1 |
| 2095 | A1, A4, C1 | A4, B3, C2 |
| 2105 | A3, B4, C3 | A3, B4, C3 |
| 2115 | A2, B1, B2 | A2, B1, C4 |
<!-- end -->

Without the limit, stands A2, B1 and B2 are cut together in 2035 and form an opening of 60 acres. With the limit, B2 is postponed to 2045 and C4 is cut in its place. The target of 60 acres is reached in every
decade in both runs.

The limit applies to stands that are cut in the same period. A stand next to a clear cut of the previous period can be selected. By default a stand counts as clear cut if, after the treatment, its
top height is below 10 feet and it has fewer than 60 trees per acre; `DEFCCUT` changes these values.

## Further uses of neighbors and locations

- `NBDENEFF`: the density of adjacent stands influences the growth of a stand (variants KT, IE, SO, CI and BM).
- `RDACCESS`: the distance of each stand to a road is available in expressions, for example `PRIORITY= 10-RDACCESS`.
- `CMUNIT`: stands with the same management identification are treated together.

**Next:** [Alternative treatments](11-landscape-alternatives.md)
