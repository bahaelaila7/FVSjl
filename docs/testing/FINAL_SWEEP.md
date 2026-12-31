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

## The 16 open cases of the trials

At the end of the trials 16 cases were open, 12 of them only with a script of calls to the library interface. Each difference was traced to its cause, the cause was removed in the program that has the fault, and the case was run again. "Equal" means equal to FVS with the corrections of [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), in every value, table and file that the case compares.

| Case | Difference | At fault | Now |
|---|---|---|---|
| PN-43-19, NE-43-19 | trees added to a stand without trees: FVSjl computed a density that FVS does not have there | FVSjl | equal |
| WS-43-16 | the same; the clock of the root disease model one step ahead; `fisherin` before the first cycle | FVSjl | equal |
| | growth of trees added to a stand without trees undefined; added trees missing in the root disease model | FVS | corrected |
| AK-43-17, EM-43-0 | crown width in the tree lists after a caller changed a crown ratio or a height | FVSjl | equal |
| SO-43-3 | last digits of the growth after changed diameters, in a stand with root disease | FVSjl | equal |
| OC, fire that kills every tree | crown ratios of trees with 0 trees per acre | FVSjl | equal |
| NC-43-3, NC-43-11, EC-43-16 | trees added to a stand with root disease | FVS | equal |
| BC-51-11 | tree values and Event Monitor values of the stand before at stop point 7 of the next stand | FVS | equal |
| ON-43-21 | `mort` after a thinning: thinning priorities in place of dead trees | FVS | equal |
| EC-21-88, BC-1312-16 | error FVS19 in the stand that follows a restarted one | FVS | equal |
| SO-43-22 | `fallyrs0` to `fallyrs5` read before the fire model has run: FVS returns a value without a meaning, FVSjl the fall times | kept on purpose | different |
| ON-21-89 | diameter of tall stump sprouts in cycles of 20 years or more | unclear, FVSjl does what FVS does | see below |

## Known differences

Found in the trials, traced, and not changed. None of the first three is a different projection of a stand.

- **The sampling weight after a restart (BC, ON).** FVS starts these variants with a weight of -1E25 (canada/on/grinit.f:274, canada/bc/grinit.f:233). An error message before `PROCESS` writes the row of `FVS_Cases` at once
  (dbsqlite/dbscase.f:275). The other variants correct the row with `CALL DBSCASE(2)` (vbase/initre.f:342); metric/vbase/initre.f and canada/bc/initre.f have no such call, so `SamplingWt` stays -1E25. FVSjl does the same, but after a stop and
  a restart it writes the real weight (case ON-1312-14).
- **`MPBECHO` without a file name.** FVS takes the next card as the name and leaves an empty file with that name; FVSjl makes no file (lpmpb/mpbin.f:376-400; BC-1312-17).
- **A scorch height of 0 in a fire above 60 °C** is printed as -0.0 by FVS and as 0.0 by FVSjl (fire/vbase/fmburn.f:471; ON-1312-13).

Found with scripts of calls to the library interface (stop points, changed and added trees), compared with the shared libraries of FVS:

- **`MORTMULT` added with two of its four values** (CA-43-10). FVS takes the diameter limits from what an earlier activity left in memory (ca/morts.f:151-152). With all four values both are the same.
- **Trees of 999 inches and more** (CS-43-3) are not in the stand density index of FVS (base/fvs.f:450, base/grincr.f:244).
- **Diameter of tall stump sprouts, cycles of 20 years or more** (ON-21-89; also without the library interface). ESUCKR takes the diameter of a sprout from the inverse of the height curve. The curve has a greatest height: a sprout just below it gets a
  diameter far too large, one above it 0.1 inch (red alder in PN: 145.8 inches and 0.1 inch; strp/esuckr.f:303, estb/esuckr.f:307, canada/on/esuckr.f:248). There is no single correct value there, so FVSjl gives what FVS gives. A sprout of 5 or 10
  years does not come near that height in any inventory stand. After a cut or fire in a cycle of 20 years it does in stands with a high site index: red alder in WC (16 of the 1,417 stands that have it) and PN (1 of 3,208), flowering dogwood in LS
  (12 of 359); none in SO (red alder, 3 stands) and NE (dogwood, 5,469). ON-21-89 itself has a site index of 98 m.
- **Values without a meaning, read by a caller.** `fallyrs0` to `fallyrs5` in SO: FVS loads its table only when the fire model runs (fire/so/fmcba.f:1009-1100) and gives a value without a meaning before; FVSjl gives the fall times (SO-43-22).
  `wk6` at stop point 7 is a seed of the random numbers, and FVSjl gives the seed of the first stand after a stand with `RANNSEED` too. `mort` in the first cycle before the growth is what the calibration has left in the array, in both.

## Order of work

1. **Pilot**: about 100 cases in each variant. It tests the harness. Faults of FVSjl found here are repaired (0.4.2 and 0.4.4).
2. **Rehearsal**: about 1,000 new cases on the frozen version, without any change of the code. It has to show no new fault of FVSjl.
3. **The sweep**: one run on the frozen version. It stops at 100 cases that need a look.
4. Repairs, then the cases that touch the repaired code again, and the certification.
