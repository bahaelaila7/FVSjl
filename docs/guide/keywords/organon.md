# ORGANON

[All keywords](../KEYWORDS.md) · [How to read an entry](../KEYWORDS.md#how-to-read-an-entry)

## ORGANON (OC, OP)

In the variants **OC** and **OP** the equations of ORGANON grow the trees of the species it knows; FVS grows the others.
Elsewhere FVS does not know the block.

#### ORGANON
**What it does:** Opens the block; `END` closes it. The keywords in between:

| Keyword | Fields and effect |
|---|---|
| `ORGINFO` | (1) version: 1 southwest Oregon (OC), 2 northwest Oregon, 3 Stand Management Cooperative (OP); (2) 1 = even-aged, default; (3) 1 = mortality obeys the greatest density, default; calibrate (4) heights, (5) crown bases, (6) diameter growth, default 1 = yes. |
| `INPFILE` | Next record: an ORGANON input file (`.INP`) with the stand and the trees. |
| `ORGVOLS` | (1) 1 = volumes by the equations of Oregon State University. |
| `OSUCFVOL` | For these, cubic feet: (1) top diameter of softwoods, 0 in, (2) stump, 0 ft, (3) top diameter of hardwoods, 0 in. |
| `OSUBFVOL` | Board feet: (1) top diameter, 6 in, (2) trim, 8 in, (3) stump, 0 ft, (4) log length, 32 ft, (5) shortest log, 8 ft. |
| `ORGOFF` | FVS grows all trees. |

```text
ORGANON
ORGINFO            1         1         1
ORGVOLS            1
END
```
```yaml
- keyword: "ORGANON"
- keyword: "ORGINFO"
  params: ["1", "1", "1"]
- keyword: "ORGVOLS"
  params: ["1"]
- END: {}
```
*An even-aged stand in southwest Oregon, with ORGANON growth and Oregon State volumes.*
