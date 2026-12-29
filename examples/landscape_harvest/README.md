# One harvest target for several stands

An ordinary run treats each stand by itself. A landscape run projects many stands together, so that they can share one goal:
"thin about this much per decade, and take the fullest stands first". The model then picks the stands.

```bash
fvsjl run --landscape examples/landscape_harvest/landscape.key --variant EC
```

`landscape.key` holds three made-up stands, NORTH, RIVER and RIDGE; `landscape.tre` holds their trees, one list after the other.
The report `landscape.out` appears next to them.

## The rule

```text
NOTEXACT
MSPOLICY           1         1
MSPLABEL= ALL
TARGET= 40
PRIORITY= BBA
CREDIT= BBA-ABA
END
```

| Line | Meaning |
|---|---|
| `TARGET= 40` | Remove about 40 square feet of basal area per acre in each ten-year cycle, added up over the stands. |
| `PRIORITY= BBA` | The stand with the most basal area before cutting comes first. |
| `CREDIT= BBA-ABA` | What a stand adds to the target: basal area before cutting minus basal area after it. |
| `NOTEXACT` | Take whole stands. Without this line the last stand is split to meet the target exactly. |

Each stand says what happens if it is picked: thin from below to 60 square feet per acre.

```text
IF
SELECTED EQ 1
THEN
THINBBA                   60.0
ENDIF
```

## The result

| Year | NORTH | RIVER | RIDGE | Removed, share of the target |
|---|---|---|---|---:|
| 1990 | **thinned** | | **thinned** | 51 % |
| 2000 | | **thinned** | **thinned** | 122 % |
| 2010 | **thinned** | | | 95 % |
| 2020 | | **thinned** | | 140 % |

In 1990 there is not enough to cut: RIVER is below 60 already. Later the thinning moves from stand to stand, always to the fullest one.
The report also has a table of the three stands together (`YIELDS`).

A larger example with maps: [tutorial 11](../../docs/guide/tutorials/11-landscape-harvest.md). All keywords for such runs: [Landscape runs](../../docs/guide/keywords/landscape.md).
