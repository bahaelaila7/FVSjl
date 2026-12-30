# The final sweep

One comparison of FVSjl with live FVS over the stands of the national forest inventory (FIA), on one frozen version. It replaces the sweep of 2026 (4a in the
[roadmap](../status/ROADMAP.md)), which compared ten columns of the summary under about ten treatments. This one draws from all
keywords of the library below and compares everything that both programs write. What it reaches, by variant, and what it does not reach is counted under [Coverage](#coverage).

## What a run consists of

A **case** is a stand, a variant and a keyword file. The file is put together by a random generator whose seed is the case number, so any case can be made again:

1. **The stand**, from the FIA database: mostly read by both programs from the database itself, for a share of the cases exported to `.key` and `.tre` files first, because the two ways in
   use different code. The variants without FIA stands of their own (KT, OC, OP, ON, BC) take stands of a neighbour with the same species, and the inventory stands of the test fixtures.
2. **The frame**: 1 to 40 cycles, cycle lengths of 1, 5, 10 and mixed years (`TIMEINT`, `CYCLEAT`), with or without `NOTRIPLE`, `NOAUTOES`, a random seed, the starting year.
3. **None to five keyword blocks** from the library, below.
4. **The output**: the plain summary only, or the main report, or everything (all database tables, the text files, stand pictures).

**The library of blocks** is taken from the keyword files of the test fixtures (`test/fixtures`): 1,378 different blocks that live FVS is known to accept, each with the variants it belongs to.
Years are moved to the inventory year of the stand. To these come the blocks of [KEYWORDS.md](../guide/KEYWORDS.md) that no fixture has, `IF` … `THEN` around treatments, and fires, cuts and plantings with random
dates and sizes. The generator prefers the keywords that it has used least.

**Varied data** (`cases.py`, `varied_data`): in three stands of ten the inventory data are changed as well: dead, damaged, topkilled or missing trees, mistletoe, missing heights and crowns, defects, tree values, site
species and index, maximum density, fuel models and loads, missing stand columns.

**Values at the edge** (`edges.py`): an explicit 0, an empty field, a low and a high value. Each field of each keyword, each column of the two tables and each field of a tree file was tried once at each of these values before
the sweep, 16,286 cases over the 24 variants. They were also part of the trial. The rehearsal and the sweep do not have them: they test ordinary use (`cases.py --edges` adds them).

## What is compared

| Output | How |
|---|---|
| Summary (`.sum`) | every character of every row except date and time |
| Main report (`.out`) | every line, after removing date, time, file names and version |
| Database | every table, row and cell; same tables on both sides |
| Text files (tree lists, `.trl`, `.svs`, cover, root disease, `.chp` …) | every line |
| Exit status and the list of `FVSnn` messages | equal |
| `DEBUG` text | on a small sample in every variant, and for each case that differs |

**The repaired reference.** FVSjl does not repeat the faults of FVS listed in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md). A case that differs from live FVS, or in which live FVS stops, is therefore run again with a build of the
same source plus the patches in `docs/patches`, and nothing else that changes a result. Three settings of that build keep it comparable: the insect models write to units 97, 98 and 99 instead of units that other parts use;
the DMBCA card is refused as in live FVS; the CHEAPO report keeps its unit. The two results are counted apart, "equal to live FVS" and "equal to the repaired FVS", and each case of the second kind has the name of the patch.
The goldens of the test suite come from the same build wherever live FVS has a corrected fault; the generators (`make_goldens.py` in each folder of `test/fixtures`) take its folder in `FVS_REPAIRED`. A golden never comes from FVSjl.

A case ends in one of these ways, and each case has a row, none is skipped: **equal** (to live or to the repaired FVS); **different**; **FVS stops** (both builds crash or do not end within the time limit); **FVSjl stops**;
**both stop**. A file or line may be left out only by a rule in `sweep.py` (`excused`, `LOOSE`, `unset.tsv`): files that FVS leaves behind after a stop, and values that FVS prints from memory it never set. A rule works one way
only, for something FVS has and FVSjl has not, and `results.jsonl` names it for each case, so that the report can count the cases of each rule. A tree list that two units share is compared in a second run with one unit.

## Coverage

To be filled in before the rehearsal: keywords and output tables reached by variant, and the functions of `src/` that no case runs, each with a case or the reason why no case can reach it.

A case that differs is repeated with fewer blocks until only those are left that are needed for the difference, and then sorted by table and column. This says which cases have the same cause.

## Order of work

1. **Pilot**: about 100 cases in each variant. It tests the harness. Faults of FVSjl found here are repaired (0.4.2 and 0.4.4).
2. **Rehearsal**: about 1,000 new cases on the frozen version, without any change of the code. It has to show no new fault of FVSjl.
3. **The sweep**: one run on the frozen version. It stops at 100 cases that need a look.
4. Repairs, then the cases that touch the repaired code again, and the certification.
