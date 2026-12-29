# The final sweep

One comparison of FVSjl with live FVS over the stands of the national forest inventory (FIA), on one frozen version. It replaces the sweep of 2026 (4a in the
[roadmap](../status/ROADMAP.md)), which compared ten columns of the summary under about ten treatments. This one gives the stands every keyword and compares everything
that both programs write.

## What a run consists of

A **case** is a stand, a variant and a keyword file. The file is put together by a random generator whose seed is the case number, so any case can be made again:

1. **The stand**, from the FIA database: mostly read by both programs from the database itself, for a share of the cases exported to `.key` and `.tre` files first, because the two ways in
   use different code. The variants without FIA stands of their own (KT, OC, OP, ON, BC) take stands of a neighbour with the same species, and the inventory stands of the test fixtures.
2. **The frame**: 1 to 40 cycles, cycle lengths of 1, 5, 10 and mixed years (`TIMEINT`, `CYCLEAT`), with or without `NOTRIPLE`, `NOAUTOES`, a random seed, the starting year.
3. **None to five keyword blocks** from the library, below.
4. **The output**: the plain summary only, or the main report, or everything (all database tables, the text files, stand pictures).

**The library of blocks** is taken from the keyword files of the test fixtures (`test/fixtures`): 1,020 different blocks that live FVS is known to accept, each with the variants it belongs to.
Years are moved to the inventory year of the stand. To these come the blocks of [KEYWORDS.md](../guide/KEYWORDS.md) that no fixture has, `IF` … `THEN` around treatments, and fires, cuts and plantings with random
dates and sizes. A table counts how often each keyword, each pair of block kinds and each database table was reached, by variant. The generator prefers what has been reached least.

## What is compared

| Output | How |
|---|---|
| Summary (`.sum`) | every character of every row except date and time |
| Main report (`.out`) | every line, after removing date, time, file names and version |
| Database | every table, row and cell; same tables on both sides |
| Text files (tree lists, `.trl`, `.svs`, cover, root disease, `.chp` …) | every line |
| Exit status and the list of `FVSnn` messages | equal |
| `DEBUG` text | on a small sample in every variant, and for each case that differs |

A case ends in one of these ways, and each case has a row, none is skipped: **equal**; **different**; **FVS stops** (crash, or no end within the time limit), then a private build of FVS that has only the guard
against this crash is the reference; **FVSjl stops**; **both refuse** the input with the same message.

A case that differs is repeated with fewer blocks until only those are left that are needed for the difference, and then sorted by table and column. This says which cases have the same cause.

## Order of work

1. **Pilot**: about 100 cases in each variant. It tests the harness. Faults of FVSjl found here are repaired (0.4.2).
2. **The sweep**: one run on the frozen version. It stops at 100 cases that need a look.
3. Repairs, then the cases that touch the repaired code again, and the certification.
