# White pine blister rust

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

The blister rust model simulates the cankers on white and sugar pine: new infections from nearby *Ribes* bushes, growth of the cankers
along branch and stem, topkill and tree mortality. It is available in **every variant except AK**, which has no host species; there the block is
rejected (FVS11). The model is available in FVSjl although the released FVS programs no longer include it; see [FVS_SOURCE_BUGS.md](../../FVS_SOURCE_BUGS.md).

#### BRUST
**What it does:** Opens the block; `END` closes it. The block accepts the following keywords:

| Keyword | Fields and effect |
|---|---|
| `RUSTINDX` | Rust hazard of the site. (1) rust index, default 0.015; (3) method: 0 the index stays the same (default), 1 computed once from basal area, 2 computed from basal area each cycle, 3 a bell-shaped curve over stand age, 4 a logarithmic curve over stand age. Methods 1 and 2: (4)–(6) shares of the three *Ribes* species, default 0, 0.5, 0.5. Methods 3 and 4 read a record of four values: smallest and largest index, age of the peak, shape; 0 = default. |
| `RIBES` | *Ribes* bushes per acre: (1) date, 0 = now, then old and new number for each of three species: (2), (3) default 0, 0; (4), (5) 200, 75; (6), (7) 200, 75. |
| `STOCK` | Types of planting stock: (1) date, 0 = now, (2) species, (3) type 1 wild, 2 F1, 3 F2, 4 GCOP, (4) share of the trees, (5) adjustment of the rust index for them. |
| `DEVFACT` | (1) date, 0 = now, (2) species, (3)–(6) spread of the infection between trees for the stock types 1–4, 0.01 to 6. |
| `GROWRATE` | Canker growth in centimeters per year: (1) species, 0 = all, (2) stock type, 0 = all, (3) on the stem, default 4.5, (4) on branches, default 5.0; 0.1 to 10. |
| `INACT` | (1) date, 0 = now, share of cankers that become inactive each year (2) on branches, default 0.05, (3) on the stem, default 0.01. |
| `PRUNE` | (1) year, default 1, (2) success, default 0.9, (3) 1 = prune infected trees that can be saved, (4) 1 = prune clean trees, (5) not 0 = remove only infected branches, so that the crown base does not change. Without (3) and (4) the card is ignored. |
| `PRNSPECS` | Limits for `PRUNE`: (1) date, 0 = now, (2) share of the tree height that may be pruned, default 0.5, (3) greatest height, default 8 ft, (4) smallest distance of a canker from the stem, default 6 in, (5) distance beyond which it is harmless, default 24 in. |
| `EXCISE` | Cuts cankers out of the stem: (1) year, default 1, (2) success, default 0.5. |
| `EXSPECS` | Limits for `EXCISE`: (1) date, 0 = now, (2) smallest DBH, default 3 in, (3) greatest height of the canker, 6 ft, (4) greatest girdling that can still be cut out, 50 percent, (5) girdling that kills the top, 100 percent, (6) smallest height of the canker, 3 in. |
| `CANKDATA` | Canker inventory: (1) unit, default 55; 15 = the data follow in the keyword file, otherwise the next record names the file (blank = `<stem>.can`); (2) 1 = centimeters, otherwise feet and inches; (3) 1 = only the number of cankers is given, the model places them. |
| `CANFMT` | Next record: Fortran format of those data. Default `(I7,1X,I1,1X,F3.0,1X,F5.1,1X,F5.1,1X,F4.0,1X,F4.0)`. |
| `BROUT` | (1) summary table, 0 = off, default on; (2) table by diameter class, default off. |
| `BRTLST`, `BRCLST` | List of trees, list of cankers: (1) cycle, 0 = all, (2) unit, default 56 / 57, (3) any value = the next record names the file, otherwise `<stem>.brt` / `<stem>.brc`. |
| `BRSEED` | (1) seed of the random numbers of the model. |
| `COMMENT` | Text up to `END`, copied into the report. |

```text
BRUST
RUSTINDX       0.010
RIBES              0       0.0       0.0     150.0      50.0     150.0      50.0
PRUNE           2010       0.9         1         1
BROUT              1         1
END
```
```yaml
- keyword: "BRUST"
- keyword: "RUSTINDX"
  params: ["0.010"]
- keyword: "RIBES"
  params: ["0", "0.0", "0.0", "150.0", "50.0", "150.0", "50.0"]
- keyword: "PRUNE"
  params: ["2010", "0.9", "1", "1"]
- keyword: "BROUT"
  params: ["1", "1"]
- END: {}
```
*A site with a moderate rust index and few bushes; in 2010 infected and clean trees are pruned. Both tables are printed.*
