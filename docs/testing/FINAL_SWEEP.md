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

## Known differences

Found in the trials, traced, and not changed for 0.4.4. None of the first four is a different projection of a stand.

- **The sampling weight after a restart (BC, ON).** FVS starts these variants with a weight of -1E25 (canada/on/grinit.f:274, canada/bc/grinit.f:233). An error message before `PROCESS` writes the row of `FVS_Cases` at once
  (dbsqlite/dbscase.f:275). The other variants correct the row with `CALL DBSCASE(2)` (vbase/initre.f:342); metric/vbase/initre.f and canada/bc/initre.f have no such call, so `SamplingWt` stays -1E25. FVSjl does the same, but after a stop and
  a restart it writes the real weight (case ON-1312-14).
- **`FIAVBC` in BC and ON, stopped and restarted.** The keyword readers of these variants have no branch for it (the computed GO TO in canada/bc/initre.f:228 and metric/vbase/initre.f:225
  ends before option 147), so the card acts as `PROCESS`, and the cards after it make a second, empty stand. After the restart FVS reports FVS19 for that stand and writes no `.sum` file;
  FVSjl writes its report (BC-1312-16, ON-1230-51). The place in FVS is not known.
- **`MPBECHO` without a file name.** FVS takes the next card as the name and leaves an empty file with that name; FVSjl makes no file (lpmpb/mpbin.f:376-400; BC-1312-17).
- **A scorch height of 0 in a fire above 60 °C** is printed as -0.0 by FVS and as 0.0 by FVSjl (fire/vbase/fmburn.f:471; ON-1312-13).

Found with scripts of calls to the library interface (stop points, changed and added trees), compared with the shared libraries of FVS:

- **Trees added to a stand without trees** (PN-43-19, NE-43-19, WS-43-16). `fvsAddTrees` computes no density (base/apisubs.f:868), so FVS grows the trees with a density and percentile of 0; FVSjl computes the density
  here. In stands with trees both are the same. In WS the FVS library then has undefined numbers and loses the trees.
- **Trees added to a stand with root disease** (NC-43-3, NC-43-11, EC-43-16, BC-51-11). FVS does not tell the root disease model of them, as establishment does (strp/estab.f:642), and gives them a growth of 0.0001
  (rd/rdgrow.f:93-95). FVSjl grows them. Whether this is a fault of FVS is not yet proven with a corrected FVS.
- **Crown width after a change of the crown ratio or height** (AK-43-17, EM-43-0). The tree lists of FVS have the width of before the change (prtrls.f:350, dbsatrtls.f:181), those of FVSjl the width of the changed tree.
- **`COVER` after a stop at stop point 6** (CI-43-10, KT-43-21, OC-43-1) and **two `TREELIST` units on one file** (BC-51-10): faults of FVS, see [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **`MORTMULT` added with two of its four values** (CA-43-10). FVS takes the diameter limits from what an earlier activity left in memory (ca/morts.f:151-152). With all four values both are the same.
- **Trees of 999 inches and more** (CS-43-3) are not in the stand density index of FVS (base/fvs.f:450, base/grincr.f:244).
- **Crown ratios of OC at stop point 6.** CROWN follows this stop point (base/gradd.f:210, :250), but FVSjl has the crown ratios of ORGANON by then: `cratio` is that of after the update, and a new value stays, where FVS
  computes it again. Only in a cycle that does not triple the trees.
- **Crown ratios of OC after a fire that kills every tree.** FVS leaves CROWN early without living trees (oc/crown.f:129) and prints the crown ratios of before the cycle; FVSjl prints those of ORGANON for these trees, which have 0
  trees per acre. Also without the library interface, in a cycle that does not triple the trees. The summary is the same (examined in one stand).
- **Values read at a stop point that nothing uses:** `mort` after a thinning in the first cycle that cuts nothing (ON-43-21), `fallyrs0` without the fire model in SO (SO-43-22), `fisherin` at stop point 1 of the first
  cycle (WS-43-16), and the event monitor values before the first cycle of a second stand (BC-51-11).
- **Not explained:** changed diameters at stop point 1 of the first cycle in a stand with root disease give another last digit of the growth (SO-43-3).

## Order of work

1. **Pilot**: about 100 cases in each variant. It tests the harness. Faults of FVSjl found here are repaired (0.4.2 and 0.4.4).
2. **Rehearsal**: about 1,000 new cases on the frozen version, without any change of the code. It has to show no new fault of FVSjl.
3. **The sweep**: one run on the frozen version. It stops at 100 cases that need a look.
4. Repairs, then the cases that touch the repaired code again, and the certification.
