# Event monitor

[All keywords](../KEYWORDS.md) · [Reading an entry](../KEYWORDS.md#reading-an-entry)

The **event monitor** (evmon.f) is FVS's per-cycle expression evaluator. Each cycle it can read *stand variables* — quantities describing the current stand — and evaluate arithmetic/logical expressions over them, so management can be made *conditional* on the stand's state rather than fixed to calendar years. Example stand variables include `BBA` (before-thin basal area per acre), `BSDI` (before-cut Reineke stand density index), `TPA` (trees per acre), `AGE` (stand age = inventory age + elapsed years), `CYCLE`, `YEAR`, the structural-stage variables from `STRCLASS` (`BSCLASS`/`BSTRDBH`/`BCANCOV` and their `A…` after-thin counterparts), and the constants `YES`/`NO`/`ALL`. Expressions support `+ - * /`, `**` exponentiation, the comparators `GT GE LT LE EQ NE`, and functions `FRAC INT MOD EXP SQRT ALOG ABS RANN`. Two constructs are available: `IF…THEN…{activities}…ENDIF` schedules activities only in cycles where a condition is true, and `COMPUTE…END` defines named user variables (evaluated def-before-use) that later conditions can read.

#### IF
**What it does:** `IF` begins an event-monitor conditional. The lines after `IF`, up to a line reading `THEN`, form the condition expression (over the stand variables above); the keywords after `THEN`, up to `ENDIF`, are the activities to schedule if the condition is true. Each cycle the monitor re-evaluates the condition and, when it is true, schedules the enclosed activities (e.g. a thinning) with their year filled in at that time. This is how a prescription like "thin to a target basal area whenever the stand exceeds a density threshold" is expressed. The date field of an enclosed activity is a delay in years after the event; if it is blank, the default of the card applies. A `COMPUTE` block is also allowed inside; its variables are then computed when the event occurs.

**Parameters:**

- condition (raw lines before `THEN`) — an event-monitor boolean expression, e.g. `BBA GT 150`.
- activities (keyword cards between `THEN` and `ENDIF`) — the cards that schedule an activity, those of the extension blocks too (`FMIN`, `RDIN`, `BRUST`, `DFB`, `DFTM`, `MPB`, `WSBW`, `BMIN`, `COVER`, `MISTOE`, …). Field 1 (date) is the delay: the activity is dated that many years after the start of the cycle in which the event occurs; if it is blank, the default of the card applies. Fields 2-7 are the parameters of the activity. A card that only sets an option takes effect when it is read, even inside an event.
- `ENDIF` — closes the block.

**Example:**
```text
IF
BBA GT 150
THEN
THINBBA                    100                   0       999
ENDIF
```
```yaml
- event_monitor:
    - IF: {}
    - raw: "BBA GT 150"
    - THEN: {}
    - THINBBA: { residual_basal_area: 100, dbh_min: 0, dbh_max: 999 }
    - ENDIF: {}
```
*Each cycle, if before-thin basal area exceeds 150 ft²/ac, thins from below to a residual 100 ft²/ac.*

#### COMPUTE
**What it does:** `COMPUTE` opens an event-monitor **user-variable** block (initre.f option 33 → EVUSRV), read as `NAME = expression` assignments until a closing `END`. Field 1 is the start year/date (`IDT`, default 1): the block is evaluated at that date only (`IDT=0` = every cycle; a cycle number `0<IDT<1000` = that 1-based cycle; else the calendar-year cycle that contains it), *not* automatically every cycle — so `COMPUTE MYCYC = CYCLE` with the default date freezes `MYCYC` at 1. Assignments are evaluated in order so a later definition may reference an earlier one (def-before-use), and each defined name persists in the event-monitor variable table for use in subsequent `IF` conditions (and, with `COMPUTDB`, is written to FVS_Compute). It is used to define derived quantities, such as ratios, indices and flags, from the built-in stand variables.

**Parameters:**

- `date`(1) — start year/cycle `IDT` for the block. Default: 1 (cycle 1). Codes: `0` = all cycles; `1…40` = that cycle number; any other = a calendar year.
- block body — `NAME = expression` lines (evaluated in order, def-before-use), terminated by `END`.

**Example:**
```text
COMPUTE            0
DENSE = BBA / BSDI
HEAVY = DENSE GT 1.2
END
IF
HEAVY GT 0
THEN
THINBBA                    120                   0       999
ENDIF
```
```yaml
- event_monitor:
    - COMPUTE: { date: 0 }
    - raw: "DENSE = BBA / BSDI"
    - raw: "HEAVY = DENSE GT 1.2"
    - END: {}
    - IF: {}
    - raw: "HEAVY GT 0"
    - THEN: {}
    - THINBBA: { residual_basal_area: 120, dbh_min: 0, dbh_max: 999 }
    - ENDIF: {}
```
*Defines `DENSE` (a BA-to-SDI ratio) and the flag `HEAVY` every cycle, then thins to 120 ft²/ac basal area whenever `HEAVY` is set.*

### Expressions as field values: `PARMS( )`

A card that schedules an activity can take its values from expressions. `PARMS(` … `)` stands after the date and holds the values of field 2 and the following fields, separated by commas. They are
computed when the activity is due. A list can continue on the next line after a `&`.

```text
THINBBA         2030 PARMS(0.6*BBA)
THINDBH         2040 PARMS(0, MAX(8, 0.5*BADBH), 1)
```

- Every value is required up to the last one that is given: an empty place between two commas is an error. Species are given by their letters, for example `PARMS(DF, 1.2)`.
- Values that are missing at the end of the list are those of blank fields on the same card, in the units of the variant. The report names them: "FIELDS  3 TO  7 HAVE NO VALUE AND ARE TAKEN AS BLANK."
- A list without a value that the card needs is refused, and the report says so. `THINPRSC` takes one value, the efficiency.
- The limits that the plain card checks are not applied to the values of a list.

### `THEN`, `ALSOTRY`, `ENDIF`

| Keyword | Fields and effect |
|---|---|
| `THEN` | Ends the condition of an `IF`. The keywords after it are scheduled when the condition becomes true; their date fields then count years from that moment. (1) share of the stand's weight that is assigned to this alternative in a landscape run. |
| `ALSOTRY` | Starts another set of activities for the same condition. In a run of one stand only the first set is used; a [landscape run](landscape.md) continues with one stand for each set. (1) as in `THEN`. |
| `ENDIF` | Ends the `IF`. |
