# Westwide pine beetle

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

The **Westwide Pine Beetle (WWPB)** model is a *landscape* Parallel-Processing
Extension: it runs a bark-beetle **outbreak** — Mountain Pine Beetle, Western
Pine Beetle, and Ips on lodgepole (sp 7) and ponderosa (sp 10) pine — across
**many stands** with spatial location/area data and beetle **dispersal between
stands**, and returns the mortality of each tree record to the growth model of each stand. In stock
FVS the outbreak is implemented entirely in the PPE landscape driver (BMPPIN/BMDRV/BMKILL,
activated by a `DISPERSE` card in the parallel-processing input); the shipped
single-stand programs link the **no-op stub** `exbm.f`. In FVSjl the landscape
model runs from a PPE master keyword file (`ADDSTAND`, `AREALOCS`,
`BMPPIN` … `END`, `PROJECT`; see [Landscape runs](landscape.md)), as in
the historical FVS program that included it, and in an ordinary keyword file, where the stand
is treated as a separate landscape ([below](#the-beetle-in-an-ordinary-run)). `NEWSPRED` is unrelated to the beetle — it is the BC dwarf-mistletoe
switch that activates the **NISI** spatial spread-and-intensification model
(the model that `DMAUTO`, see [Dwarf mistletoe](mistletoe.md), parameterizes); it is grouped here as the other
spatial/landscape flag.

#### BMIN
> Rejected by current FVS (FVS11). FVSjl reads it in AK BC BM CA CI CR EC EM IE KT NC OC OP PN SO TT UT WC WS; CS LS NE ON SN have no lodgepole,
> ponderosa or sugar pine and keep FVS11.

**What it does:** Opens the Westwide Pine Beetle stand-level keyword block
(keywds.f option 126) and marks WWPB active. Its only sub-keywords are the four
output-scheduling cards plus `END`. Each output card schedules a beetle report
(`.bmm`/`.bmt`/`.bmb`/`.bmv`) at a start date with a year window and increment.
The tables are filled when a `BMPPIN` block starts an outbreak (`DISPERSE`), either in the landscape file
or, in an ordinary run, among the stand's keywords. Without it the beetle model is not run and no
`.bm*` file is opened.

**Parameters:** *(none; `END` closes the block)*
| Keyword | File and table |
|---|---|
| `MAINOUT` | `<stem>.bmm` or `FVS_BM_Main`: main values of the stand. |
| `TREEOUT` | `<stem>.bmt` or `FVS_BM_Tree`: trees by size class. |
| `BKPOUT` | `<stem>.bmb` or `FVS_BM_BKP`: beetle kill by size class. |
| `VOLOUT` | `<stem>.bmv` or `FVS_BM_Vol`: volume by size class. |

Sub-keywords (`MAINOUT` / `TREEOUT` / `BKPOUT` / `VOLOUT`) each take:
- `date`(1) — start date/cycle (`IDT`), INT-truncated. Default **1**.
- `nyears`(2) — number of years to print (`PRMS(1)`). Default **100**.
- `incr`(3) — year increment (`PRMS(2)`). Default **5**.

where `MAINOUT` = stand main-summary (.bmm), `TREEOUT` = by-size-class tree
detail (.bmt), `BKPOUT` = beetle-killing-potential/brood detail (.bmb), and
`VOLOUT` = volume detail (.bmv).

**Example:**
```text
BMIN
MAINOUT         2000       100         5
TREEOUT
END
```
```yaml
- pine_beetle:
    - BMIN: {}
    - MAINOUT: { date: 2000, nyears: 100, incr: 5 }
    - TREEOUT: {}
    - END: {}
```
*Opens the WWPB block and schedules the main and tree reports.*

#### The beetle in an ordinary run
In FVS the outbreak is described in the landscape's master file. FVSjl also reads these cards among the keywords of a stand, after `STDIDENT`
(or the `DATABASE` block that gives the stand's id) and before `PROCESS`, and runs the stand as a landscape of one. Each growth cycle is a master cycle.

| Card | Needed for |
|---|---|
| `AREALOCS` and its records up to `-999` | The area of the stand; form as in [Landscape runs](landscape.md). The id is that of the stand. Without an area the outbreak is cancelled. |
| `BMPPIN` … `END` | The [options of the model](#keywords-of-the-bmppin-block-landscape-runs): `BMPARM` gives beetle and hosts, `DISPERSE` starts the outbreak. Without `DISPERSE` the block has no effect. Several blocks are allowed. |
| `BMIN` … `END` | The tables. Not needed for the outbreak itself. |

```text
STDIDENT
STAND1                    PINE STAND
...
AREALOCS
STAND1                             0.0     100.0      40.0
-999
BMPPIN
BMPARM            1.                  7.       10.
DISPERSE                   40.
BMOUT
END
BMIN
MAINOUT
END
PROCESS
```
*Mountain pine beetle on lodgepole and ponderosa pine (species 7 and 10 in BM), on 40 acres, for up to 40 years from the first cycle on; the
files `<stem>.bml`, `.bmc` (`BMOUT`) and `.bmm` (`MAINOUT`).* The results are those of a landscape run of the same stand. In a file with several stands each has a separate
outbreak and separate cards. The other insect models are inactive in a cycle in which the beetle model runs, as in a landscape run.

#### NEWSPRED
**What it does:** Switches the BC dwarf-mistletoe extension to the **NISI**
(New Interference / spatial Spread-and-Intensification) model (misin.f option 12,
`NEWMOD = true`) — the spatial crown-to-crown seed-dispersal model whose decay
kernel is tuned by `DMAUTO`. It is used **with** `MISTOE`, and (like the other DM
keywords) takes effect only on the BC variant; elsewhere it is recorded as
unrecognized.

**Parameters:** *(none)*

**Example:**
```text
MISTOE
NEWSPRED
DMAUTO          2000     -0.45     -0.10
END
```
```yaml
- dwarf_mistletoe:
    - MISTOE: {}
    - NEWSPRED: {}
    - DMAUTO: { date: 2000, alpha: -0.45, beta: -0.10 }
    - END: {}
```
*Selects the NISI spatial dwarf-mistletoe spread model (BC), tuned by `DMAUTO`.*

### Keywords of the `BMPPIN` block (landscape runs)

`BMPPIN` … `END` is placed in the [master keyword file](landscape.md): `DISPERSE`, the weather and other general options before the first stand, everything that names stands after the last one ([tutorial](../tutorials/12-landscape-beetles.md)). It can also be placed in an [ordinary run](#the-beetle-in-an-ordinary-run) among the stand's keywords. "Unit": blank = the records follow
in the keyword file. Lists end with `-999`; lines that start with `*` are skipped. A list of stands holds one stand id per record;
a card with such a list acts on those stands, without it on all. "Rating" is the attractiveness of a stand to beetles.
Beetle species: 1 mountain pine beetle, 2 western pine beetle, 3 *Ips*.

**The outbreak**

| Keyword | Fields and effect |
|---|---|
| `DISPERSE` | Starts the model: (1) first year, (2) greatest number of years, default 50. In a landscape run, place it before the first `ADDSTAND` and after all other dated keywords of the block; elsewhere it includes no stands. |
| `BMPARM` | (1) beetle: 1 mountain pine, 2 western pine, 3 *Ips*, 4 both pine beetles (FVS reads outside its arrays there; FVSjl runs them as one population), (2) generations per year, 1 to 5, (3)–(7) host species. |
| `BMHIST` | Trees attacked before the start: (1) unit, (2) beetle. Records: stand id (columns 1-26), size class (31-40), trees per acre (41-50). |
| `BMDAMAGE` | Attacks recorded in the inventories are included if the inventory is at most (1) years old, default 2. Without the card they are ignored. |
| `ATTRACT` | (1) beetle, (2) smallest DBH that attracts, (3) multiplier for damaged trees, default 1, (4) factor from the distance unit to miles, (5) weight of the attraction, default 1, (6) greatest flight in miles, default 15. |
| `REPRODN` | (1) beetle, (2) DBH at which a tree gives as many beetles as attacked it, default 6, (3) greatest increase, 4, (4) DBH from which it applies, 36. |
| `BKPKILL` | Years with unfavorable conditions for the beetles: (1) date, (2) years, default 1, (3) beetle, (4) their reproduction in these years, default 0.35 (*Ips* 0.035), (5) that of *Ips* when all beetles are named, 0.035. |
| `BMFDBK` | The outbreak is dampened once the mean beetle kill of the landscape exceeds (1), default 50. |
| `RVDENSE` | The rating does not depend on stand density. |
| `IPSDV` | *Ips* weaken trees for the main beetle: (1) smallest and (2) largest DBH, (3) generations, (4) share that breeds in slash. |
| `NONSTOCK` | (1) unit. List of stands without trees. |
| `RANNSEED` | (1) seed. |

**Weather, disturbance and other causes of death.** Those with (2) years act for that many years, default 20.

| Keyword | Fields and effect |
|---|---|
| `VARYRAIN` | (1) date, (2) 0 = random drought, −1 = off, else a fixed change, (3) standard deviation, default 3, or the change, (4)–(7) effect of DBH 0, elevation 0, density −1, other 0. |
| `WETSCORE` | (1) unit. Records: stand id, moisture score (31-40). |
| `LIGHTN` | (1) date, (2) strikes per acre and year, default 0.002. |
| `QWINDTH` | Windthrow: (1) date, (2) years, (3) smallest height, 8 ft, (4) smallest number of stems, 1, (5) share thrown, 0.4. Field 5 is not stored by FVS or FVSjl. |
| `QFIRE` | (1) date, (2) years, (3) strength 1 to 4, default 3. |
| `QDEFOL` | Defoliators: (1) date, (2) years, (3) mortality, 0.25, (4) smallest DBH, 8, (5) largest DBH, 30. |
| `QRROT`, `QSRUST` | Root rot, stem rust: (1) yearly spread, 0 to 1. |
| `OTHERBB` | Other bark beetles: (1) date, (2) years, (3) smallest DBH, (4) smallest number of stems, 10, (5) share attacked, 0.75, (6) greatest vigor attacked, 0.7. |
| `QMORT` | Any other cause: (1) date, (2) years, (3) species, (4) smallest and (5) largest DBH, 0 and 100, (6) mortality, 0.5. |

**Management**

| Keyword | Fields and effect |
|---|---|
| `SANITIZE` | Cuts attacked trees: (1) date, (2) unit, (3) smallest DBH, 6, (4) largest, 999, (5) greatest vigor, 0, (6) smallest volume required, 10, (7) efficiency, 0.95. List of stands. |
| `SALVAGE` | Cuts dead trees: (1) date, (2) unit, (3) smallest DBH, 10, (4) largest, 60, (5) most years dead, 2, (6) smallest volume, 10, (7) efficiency, 0.8. List of stands. |
| `SLASHMGT` | (1) date, (2) unit, share of slash removed (3) below 3 inches, 0, (4) above, 0.8. List of stands. |
| `RPHERO`, `APHERO` | Repelling, attracting pheromone: (1) date, (2) unit, (3) efficiency in percent, 75. List of stands. |
| `SPRAY` | (1) date, (2) unit, (3) share protected. List of stands. |

**Surroundings of the landscape**

| Keyword | Fields and effect |
|---|---|
| `OWTYPE` | (1) 0 = no surroundings, (2) the surroundings follow the average of the landscape, −1 = stays constant, (3) percent without trees. |
| `OWVALUES` | (1) date, (2) beetle kill, (3) host basal area, (4) basal area and (5) density of damaged trees, (6) total basal area, (7) vigor; −1 = the average. |
| `OWIPSDV` | The same for *Ips*: (1) date, (2) beetle kill, (3) basal area, (4), (5) damaged trees. |

**Output**

| Keyword | Fields and effect |
|---|---|
| `BMOUT` | (1) blank or 0 = file `<stem>.bmc`, one line per stand and year; (2) the same for `<stem>.bml`, the landscape. |
| `BMTOTALS` | Read as `BMOUT`. |
| `NOTOTAL` | No tables of the landscape. |
| `BMDETAIL`, `BMDVOUT` | Obsolete; FVS prints a message. |
| `DEBUG` / `NODEBUG`, `COMMENT` | Debug output, text up to `END`. |
