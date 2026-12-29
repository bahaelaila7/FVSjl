# Landscape runs

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

A landscape run projects many stands together, one *master cycle* at a time, so that they can share a harvest target, influence
the growth of neighbouring stands, or exchange pine beetles. This function corresponds to the Parallel Processing Extension, which FVS included until 2014.
The keywords are written in a **master keyword file**; the ordinary keywords of each stand are placed between `ADDSTAND` and `PROCESS`.
It is run with `run_landscape(path; variant = …)` or `fvsjl run --landscape master.key --variant EC`. Only the `.key` form
is read (no YAML). [PPE_PORT.md](../../design/PPE_PORT.md) lists what was compared with the program of 2014.

```text
STARTYR         1990
MSTRINT                     10
MSTRCYCS           4
MSPOLICY           1         1
MSPLABEL= ALL
TARGET= 150
PRIORITY= BBA
CREDIT= BBA-ABA
END
ADDSTAND
STDIDENT
STAND1
…keywords of the stand…
IF
SELECTED EQ 1
THEN
THINBBA                   60.0
ENDIF
SPLABEL
ALL
PROCESS
ADDSTAND
…next stand…
PROCESS
PROJECT
YIELDS
STOP
```

*Four master cycles of ten years. In each, stands are cut in the order of their basal area until 150 square feet per acre
are removed, added up over the stands.*

Credits are added up per stand and are not multiplied by its area: with `AREALOCS`, use for example `CREDIT= (BBDFT-ABDFT)*STNDAREA`. A credit must depend on the
treatment. For an area target use `CREDIT= SELECTED*STNDAREA`; with `CREDIT= STNDAREA` no stand is selected.

Tutorials: [shared harvest target](../tutorials/09-landscape-harvest.md), [clear cuts and neighboring stands](../tutorials/10-landscape-neighbors.md),
[alternative treatments](../tutorials/11-landscape-alternatives.md), [pine beetle outbreak](../tutorials/12-landscape-beetles.md).

"Unit" means a data set reference number, connected to a file by `OPEN`; records without a unit follow in the keyword file. A
number in `(n)` is the field on the card.

**Schedule and stands**

| Keyword | Fields and effect |
|---|---|
| `STARTYR` | (1) first year of the master schedule. Before the first stand. |
| `MSTRCYCS` | (1) number of master cycles, 1 to 40. Before the first stand. |
| `MSTRINT` | (1) master cycle, blank = all; (2) its length in years, default 10. Before the first stand. |
| `ADDSTAND` | (1) number of copies of the stand, each with a separate series of random numbers. The stand's keywords follow, up to `PROCESS`. |
| `PROJECT` | Projects all stands. After `RESTORE` it continues the paused run. |
| `AUTOID` / `NOAUTOID` | Generates management ids: (1) first number; negative = the first id (4 characters) is on the next record. |
| `TEMPLATE` | The options of the next stand are kept and given to every later stand. |
| `TMPLINIT` | Deletes the template. |
| `LDMGMTID` | (1) unit of records "stand id, new management id (columns 10-13)", ended by `-999`. |
| `NEWEIGHT` | Next record: internal stand number (columns 2-11) and its new branch weight (columns 21-30). |
| `AREALOCS` | (1) unit, (2) factor for x and y, (3) factor for the area. Records: id (1-26), x (29-38), y (39-48), area (49-58); `-999` ends. The area is the weight of the stand. |
| `NEIGHBOR` | (1) unit, (2) factor. Records: id (1-26), id of the neighbour (29-54), length of the common border (55-64). |
| `RDACCESS` | (1) unit, (2) factor. Records: id (1-26), distance to a road (30-39); used as variable `RDACCESS`. |
| `INTERACT` | (1) year whose master cycle is done in two phases, so that stands can use each other's state in the middle of the cycle. |

An event (`IF`/`THEN`) with several alternatives (`ALSOTRY`) splits a stand in a landscape run: each alternative continues as a separate
stand with a share of the weight. Further variables for expressions: `SELECTED`, `BRCHWT`, `STNDAREA`, `RDACCESS`, `STARTYR`,
`STANDWT`, `NODES`.

**Harvest over all stands**

| Keyword | Fields and effect |
|---|---|
| `MSPOLICY` | Opens a policy: (1) number, 1 to 10; (2) any value = report; (3) first value of `OLDTARG`; (4) 1 with policy 1 = stands selected by it are not available to the others; (6) unit of a machine readable report; (7) 1 = the choice is made by outside programs. Then `MSPLABEL=` (stands whose `SPLABEL` holds the label take part), `TARGET=`, `PRIORITY=`, `CREDIT=` with expressions of event monitor variables, and `END`. |
| `EXACT` / `NOTEXACT` | Split the last stand so that the target is met exactly (default) / take whole stands. |
| `CMUNIT` / `NOCMUNIT` | Stands with one management id are chosen together / one by one (default). |
| `MXCLRCUT` | (1) largest contiguous clear cut in acres, default 40. Needs `NEIGHBOR` or places. Turns `EXACT` off. |
| `DEFCCUT` | A stand is clear cut below (1) a top height, default 10 ft, and (2) a density, default 60 trees per acre. |
| `NBDENEFF` | (1) stand size in acres, default 1. Growth then depends on the density of the neighbours (KT, IE, SO, CI, and diameters in BM; no effect elsewhere). Turns `EXACT` off. |

With field 7 = 1, FVSjl writes the fire and stand attributes of every candidate to `PPE_FFESelData.txt`, runs the program `ComputePriority`,
reads priorities from `PPE_FFERdAccess.txt`, writes the choice to `PPE_ActualSelections.txt`, runs `MakeNewActivities` and reads activities
from `PPE_MoreActivities.txt`. Both programs must be on the search path; they are run in the folder of the keyword file.

**Reports**

| Keyword | Fields and effect |
|---|---|
| `YIELDS` | Prints the enabled reports for the selected stands. |
| `SUMMARY` / `NOSUM`, `ACTSUM` / `NOACTSUM`, `COMPOSIT` / `NOCOMPOS` | Summary table and activity summary of each stand; table of all selected stands together, weighted by area and branch. |
| `COPYSUM` / `NOCOPSUM`, `COPYCOMP` / `NOCOPCMP` | (1) unit, default 4 = `.sum`: the same tables without headings. |
| `STNDTABS` with `SNDCMP` / `NOSNDCMP`, `SMPTRE` / `NOSMPTRE` | Stand composition and sample tree tables from the history file. |
| `READHIST` | (1) unit: reads the history file of an earlier run for `STNDTABS`. |
| `CVOUTPUT` | Prints the `COVER` reports; (1) to (4) switch canopy cover, shrubs, summary, table without headings: above 0 on, 0 off, blank unchanged; (5) unit of the last. |
| `LABWTS` / `NOLABWTS` | (1) unit: writes labels and weights of the stands. |
| `COMPID`, `LABWTSID` | Next record: 4 characters that name the composite tables, the label records. |
| `SELSTAND`, `SELMGMID`, `SELISN` | Next record: first and last stand id (columns 1-26, 29-54), management id (1-4, 11-14), internal number (1-11, 21-31) to report. |
| `SELSPLAB`, `SELMSPLB` | Next record: labels; only stands with one of them, or of that policy, are reported. |
| `NOSELECT` | Reports all stands again. |
| `BYSTAND`, `BYMGMID`, `BYSPLAB`, `BYMSPLB` / `NOBYGRP` | Groups the output of `YIELDS`, with a composite table for each group. |

**Beetles, budworm**

| Keyword | Fields and effect |
|---|---|
| `BMPPIN` … `END` | The Westwide Pine Beetle for all stands (every variant but CS, LS, NE, ON and SN, which give error 11). The `BMIN` block of a stand gives the tables `.bmm`, `.bmt`, `.bmb`, `.bmv` or the DATABASE tables `PPBMMAIN`, `PPBMTREE`, `PPBMBKP`, `PPBMVOL`. |
| `WSBWALL` | Prints that the option is not available; it was never implemented. |

**Run control**

| Keyword | Fields and effect |
|---|---|
| `PAUSE` | Saves everything and stops: now, or after master cycle (1). The file is `<stem>.ppe`, in the FVSjl format. |
| `RESTORE` | Continues from that file. The results are those of a run without a pause. |
| `PPSINIT` | Restarts with no stands and the default options. |
| `OPEN`, `CLOSE`, `REWIND`, `ENDFILE` | (1) unit. |
| `ADDFILE` | (1) unit from which keywords are read next. |
| `SYSTEM` | Next record: a command that is run (`run_landscape(…; system = false)` only notes it). |
| `COMMENT` … `END` | Text. |
| `DEBUG` / `NODEBUG` | (1) unit of the report. Writes the debug text of the landscape routines to the landscape report. |
