# The final sweep

One comparison of FVSjl with live FVS over the stands of the national forest inventory (FIA), on one frozen version. It replaces the sweep of 2026 (4a in the
[roadmap](../status/ROADMAP.md)), which compared ten columns of the summary under about ten treatments. This one draws from all
keywords of the library below and compares everything that both programs write. What it reaches, by variant, and what it does not reach is counted under [Coverage](#coverage).

## Size and order

The inventory has 2.1 million stands for 24 variants, 863,344 of them with trees. In numbers, blocks 1 to 10 of the sweep are

| | |
|---|---:|
| cases (one stand with one plan in one variant) | **210,000** |
| pairs of variant and stand | 200,221 |
| different stands | **188,422** |

So the cases are 10 % of the number of stands in the inventory, and the stands 9 %. A case is a stand in one variant; the same stand in another variant is computed with other equations, and a second use in the same variant has another plan. Each variant has 6,000 cases, and 66,000 more go to the variants
whose stands differ most (SN 31,610, LS 21,090, CR 15,720, NE 14,660, OP 9,020, ON 8,020, CS 7,880). Every case runs in live FVS, in FVS with the corrections, and in FVSjl.

- **The most different stands come first.** The order of the stands of a variant is fixed (`sequence.tsv.gz`). First every forest, habitat, ecoregion, leading species, site species, plot design, damage code and pattern of missing
  data that the inventory has, each at least twice; then always the stand that is farthest from all stands before it, in location, site, age, density, sizes and species. One case in 20 has a stand without trees.
- **Blocks of 1 %.** Ten cases in a row go to ten different blocks. So each block is a small sweep with the whole mixture, and a sweep that stops early has seen everything in part. Blocks 1 to 10 are this sweep.
- **It can be made larger.** See [More blocks](#more-blocks).

### Variants without stands of their own

KT, BC, OC, OP and ON have no stands in the inventory and take those of their neighbours: ON those of LS north of 46°, OP those of PN and WC, KT those of IE in Montana, BC those of IE north of 48°, OC those of CA and NC in Oregon. They come after the others and take a stand that
no other variant has, as long as there is one (`order/neighbours.py`). For the forests, habitats, species and damage codes that only a few stands have, a stand of the neighbour is taken as well. What is left of the overlap:

| Variant | Cases | Different stands | Also used by another variant | Why |
|---|---:|---:|---:|---|
| ON | 8,020 | 8,020 | 121 | rare habitats, species and damage codes that LS has already |
| OP | 9,020 | 9,020 | 2,931 | PN and WC have 17,073 stands with trees and use 10,984 of them; the others are all taken |
| KT | 6,000 | 6,000 | 3,858 | its part of Montana has 6,113 stands with trees, and KT needs 5,848 |
| BC | 6,000 | 4,623 | 3,488 | 4,497 stands with trees: BC uses all, and 1,377 cases use one a second time |
| OC | 6,000 | 2,772 | 2,719 | 2,638 stands with trees, all used by CA or NC as well, which have fewer stands than cases themselves |

KT and BC share the stands of IE that IE does not use, and take all of them. BC, CA, CI, NC, OC and TT have fewer stands with trees than cases and use some again, with another plan. For BC and ON the stands and all cards are converted to metric units, and BC stands get a site unit of the province.

### More blocks

`compose.py sequence <folder> 2` adds blocks 11 to 20 to `sequence.tsv.gz`, `3` blocks 21 to 30, and so on. It only adds: the order of the blocks before, the numbers of cases for each variant and `design.json`, on which the plans depend, stay as they are. For each step

1. the variants with stands of their own go on in their order. Stands that another variant has had already, such as those of LS used by ON or those of PN and WC used by OP, are put behind all others: LS, PN or WC takes them only when it has no other left;
2. then KT, BC, OC, OP and ON choose, with the same rule as in the first step, among what is left;
3. a variant that has used all its stands begins again with those it has used least, with other plans.

Tried once for blocks 11 to 20: blocks 1 to 10 stay the same in all 24 variants, and the 420,000 cases then have 307,796 different stands. LS and ON share none in the new blocks. PN and WC have hardly any stands left that OP has not used, and OP none that they have not: from there on their stands are shared, in
different variants and with different plans. The programs that make the order are in `test/harness/sweep/order`; what they write (`features.db`, `order_<V>.tsv`, 540 MB) is not in the repository and can be made again from the inventory database. For a second step SN, CR and NE need longer orders from `select.jl`; `compose.py` stops and says so.

## What a case consists of

`compose.py` makes the cases, `plans.py` has their contents. Of the cases with trees

| Share | Content |
|---|---|
| 30 % | an ordinary management plan: 32 plans with few cards, such as thinnings, clearcut and planting, shelterwood, prescribed fire, storm and salvage; a quarter of them with one of 64 lists of less common options |
| 30 % | one extension: fire, root disease, mistletoe, climate, economics, shrub cover, fertilizer, the insects, blister rust, pictures, compression |
| 25 % | two or more of these together; four of five such cases take one of the [pairs](#pairs-of-extensions) below, and a quarter of those a third extension |
| 15 % | one to four blocks of the keyword library: 1,378 blocks from the tests of this project, each only in the variants whose FVS accepts it; a species that the variant does not have is replaced by one of the stand |

The values of the cards are usual ones, chosen at random from a short list; there are no values at an edge. In one case of ten a species group takes the place of a species, and in one of ten the stand has data that the inventory
leaves empty, such as fuel loads or a maximum density. Besides, each case has its own number of cycles (5 to 20), cycle lengths, random seed and amount of reports.

**Blocks with a card that FVS refuses.** 83 of the 1,137 library blocks in use have a card that FVS ignores with an error, 27 of them in the variant they were written for: they test that FVSjl ignores the card too and writes the same message. The other 56 name a species number or a volume equation that
some other variants do not have. `accepts.py refused` has run each block once in each of its variants (1,173 of 23,770 pairs). Such blocks are in the sweep, about 3,100 cases, but have a mark in `cases.jsonl` (`refused`), and are counted on a line of their own; the block itself never counts as the use of an extension.

**An extension has to act.** A disease or an insect is only put into a stand with its hosts, by the host list of the variant. The result of each case says whether the extension has changed something in FVS (`evidence.py`), and only then
the case counts for it. The evidence is a number and not a heading: trees killed by root disease, by the beetles or by climate, infected trees, a year with defoliation, a cost or a revenue, trees from a tally or from planting. The counts
therefore say "planned" and "acting".

**The insects and blister rust** run in FVS with their models linked again (see [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "Insect models"). Each case has an outbreak on a date, by chance or already under way, and up to three further
cards of the model, such as the length of the outbreak, windthrow, the population model of the pine beetle, a treatment against the tussock moth, or pruning and excision of cankers. In about four of ten budworm cases the model computes the defoliation itself from a weather file.

**Rare hosts.** Where fewer than 150 stands of a variant's cases have the hosts of an insect or of blister rust, nine of ten of these stands get that extension. In some variants the inventory still has too few: lodgepole pine for the
mountain pine beetle in CA, for instance, makes up 60 % of the basal area in about 11 of 6,000 stands. The number of cases is then the number of such stands, and the report of the sweep says so.

### Pairs of extensions

`compose.py` (`PAIRS`) has the combinations in which one extension reads what the other has changed: fire with root disease, mistletoe, climate, regeneration, thinning, economics, cover and compression; root disease with mistletoe,
thinning, regeneration and climate; an insect with thinning, fire and root disease; and so on, 23 in all. A pair is chosen the more often the rarer its hosts are, and each should act at least 40 times in every variant that has both. In TT, UT, EM, KT,
IE, CI, BM and EC only about a quarter of the stands have enough trees for a cut. There up to half of the cases in these stands have several extensions, and fewer of those in the open stands.

**Forms.** 62 % of the cases read one stand from the database, 14 % have two to four stands in one run, 10 % stop at a stop point and go on from the restart file, 8 % read `.key` and `.tre` files, and in 6 % the cards come from
a second file (`ADDFILE`).

Before the sweep each option and each recipe runs once in every variant that has it. The trials and the pilot used another generator (`cases.py`), which also changed the inventory data at random and had values at the edge.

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
same source plus the patches in `docs/patches`, and nothing else that changes a result. Two settings of that build keep it comparable: the insect models write to units 97, 98 and 99 instead of units that other parts use, and
the CHEAPO report keeps its unit. The two results are counted apart, "equal to live FVS" and "equal to the repaired FVS", and each case of the second kind has the name of the patch.
The goldens of the test suite come from the same build wherever live FVS has a corrected fault; the generators (`make_goldens.py` in each folder of `test/fixtures`) take its folder in `FVS_REPAIRED`. A golden never comes from FVSjl.

**Four classes.** Each case has a row in `results.jsonl`, none is skipped, and `classes.py` counts them:

1. **Equal**: to live FVS, or to the corrected FVS. The two are counted apart.
2. **FVS cannot run it**: both FVS programs stop, or the program does not contain the model of a card (error FVS11). FVSjl's result is then checked alone: exit status, finite and non-negative values, the same numbers of trees in
   the summary, the database and the tree list.
3. **Both stop.**
4. **Different**: FVSjl differs from the corrected FVS, or only FVSjl stops. Each of these gets a cause.

A case whose stand was not read, in which the first year or the trees are missing, is no test. The tool lists it, and it is made again.

A file or line may be left out only by a rule in `sweep.py` (`excused`, `LOOSE`, `unset.tsv`): files that FVS leaves behind after a stop, and values that FVS prints from memory it never set. A rule works one way
only, for something FVS has and FVSjl has not, and `results.jsonl` names it for each case, so that the report can count the cases of each rule. A tree list that two units share is compared in a second run with one unit.

### Checks inside one run

`classes.py` (`inside`) looks at one run alone, without a second program. This is all there is for a case that FVS cannot run, and it is done for every other case too.

| Check | Rule |
|---|---|
| Exit status | 0, 10 or 20 |
| Numbers | no `NaN` or `Inf` in the summary, the report or a table; no negative trees, diameters, heights, basal areas, volumes, biomass or carbon |
| Totals | the total is the sum of its parts: stand carbon, snags, down wood by volume and cover, fuels |
| Order | total ≥ merchantable ≥ sawtimber volume; height ≥ height of a broken top; trees before the cut ≥ trees removed; all snags ≥ snags of the first size class ≥ those of the next (a class has all snags from its lower limit up) |
| Tree lists | trees, basal area and volumes, summed over the trees of a year, are the values of the summary; the cut list is compared with the removals, where the summary may have less merchantable volume (`YARDLOSS` leaves some in the stand) |
| Summary | the rows of `FVS_Summary` are those of the `.sum` file |

The tolerances cover the rounding of the printed values. Each rule was tried on the output of FVS first: a rule that FVS itself breaks in an ordinary run is not used.

### Two ways to write the same cards

`test/harness/sweep/pairs.py` runs a case as it is and again with the same cards written in another way, in one program. The summary, the tree lists and all tables have to be equal:

| Way | What changes |
|---|---|
| `parms` | the values of an activity card stand in `PARMS( )` |
| `cycle` | the date of an activity is the number of the cycle that starts in that year |
| `number` | a species is given by its number in the variant instead of its two letters |
| `group` | a species is given by a group with one member (`SPGROUP`) |
| `neutral` | cards without an effect are put in front: multipliers of 1, `FIXMORT` that adds 0, a thinning with a target above every stock |
| `twice` | the stand is run a second time in the same file |

A way counts for FVSjl only if the corrected FVS gives equal stands for it too (`--with fvs`); where FVS treats the two differently, FVSjl does the same.

### Each stand as in a run of its own

`test/harness/sweep/alone.py` takes the runs with several stands, runs each later stand alone and compares every table. The order of the stands must not matter; only settings that are meant for the whole run (`RANNSEED`, `TREEFMT`,
`SPCODES`, `REUSCORD` and the like) go along. On 886 random runs with 1,558 later stands, and 275 runs with insect models, this check found the values that FVS keeps from one stand to the next ([FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md)). With
the corrections no table differs. About one case in seven of the sweep has several stands.

## Coverage

**Keywords.** The tables in FVS's readers hold 491 entries: those of FVS itself and of fire, regeneration, root disease, mistletoe, climate, economics, shrub cover, the database, the four insect models and blister rust. The generator writes 425 of them, among them every card for fire, mistletoe, climate and economics. The cases with an inventory file also have the cards that describe the stand and its tree records. The sweep leaves out:

- switches for messages and `DEBUG` text (`ECHO`, `NOSCREEN`, `DFBECHO`, `PUNCH`, …),
- calibration values read from a file (`READCORD`, `REUSCORD`, …),
- the cards of the landscape model (`PPBMMAIN`, …), which has tests of its own,
- starting values and measured data for single insect outbreaks (`STARTYR`, `INITMORT`, `CANKDATA`, …),
- cards without an effect in FVS (`RRIN`, `ANIN`, `DRIVERS`, `RECOVERY`), and entries that are no cards (`xSALVAGE`, `--RDv3--`).

Each card left out is in the keyword file of at least one test.

**Planned cases.** The first ten blocks (210,000 cases) plan the following numbers. The aim for each variant is 300 cases each for fire, root disease, mistletoe, climate and regeneration, 200 for economics, 150 for cover and 40 for each insect and for blister rust. An asterisk marks a number below the aim: there the inventory has too few stands with the hosts.

| Variant | Cases | Fire | Root disease | Mistletoe | Climate | Regeneration | Economics | Cover | DF beetle | Pine beetle | Tussock moth | Budworm | Blister rust | Fertilizer | Compression | Pictures |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| AK | 6,000 | 1,391 |  | 688 |  | 699 | 479 | 840 |  | 27* |  | 120 |  | 204 | 330 | 105 |
| BC | 6,000 | 1,062 | 910 | 550 | 667 | 783 |  |  | 74 | 51 | 91 | 270 | 60 |  | 198 | 98 |
| BM | 6,000 | 964 | 645 | 389 | 416 | 853 | 412 | 502 | 61 | 56 | 116 | 163 | 1* | 78 | 164 | 61 |
| CA | 6,000 | 1,038 |  | 390 | 518 | 810 | 508 | 603 | 81 | 13* | 106 | 120 | 63 | 144 | 243 | 71 |
| CI | 6,000 | 891 | 531 | 365 | 402 | 1,057 | 315 | 548 | 56 | 35* | 93 | 119 | 61 | 128 | 180 | 70 |
| CR | 15,720 | 2,637 | 1,313 | 971 | 1,454 | 2,137 | 777 | 1,609 | 40 | 117 | 131 | 394 | 216 | 364 | 519 | 198 |
| CS | 7,880 | 2,356 |  |  |  | 1,623 | 901 |  |  |  |  |  | 47 | 482 | 622 | 272 |
| EC | 6,000 | 883 | 607 | 366 | 431 | 888 | 382 | 536 | 94 | 44 | 98 | 130 | 24* | 119 | 164 | 60 |
| EM | 6,000 | 913 | 621 | 349 | 471 | 738 | 322 | 578 | 46 | 49 | 99 | 141 | 34* | 122 | 203 | 80 |
| IE | 6,000 | 875 | 651 | 372 | 482 | 715 | 305 | 487 | 53 | 115 | 94 | 193 | 79 | 122 | 188 | 53 |
| KT | 6,000 | 838 | 680 | 400 | 497 | 660 | 329 | 492 | 45 | 40 | 104 | 185 | 11* | 107 | 209 | 64 |
| LS | 21,090 | 6,269 |  |  |  | 4,147 | 2,137 |  |  |  |  | 127 | 425 | 1,154 | 1,584 | 793 |
| NC | 6,000 | 902 | 550 | 367 | 413 | 707 | 539 | 526 | 64 |  | 67 | 80 | 74 | 104 | 271 | 60 |
| NE | 14,660 | 4,435 |  |  |  | 2,841 | 1,573 |  |  |  |  | 24* | 344 | 849 | 1,126 | 550 |
| OC | 6,000 | 1,072 |  | 416 | 530 | 743 | 525 | 544 | 121 | 17* | 131 | 126 | 55 | 121 | 247 | 58 |
| ON | 8,020 | 2,788 |  |  |  | 2,047 |  |  |  |  |  | 89 | 129 |  | 793 | 443 |
| OP | 9,020 | 1,413 |  | 608 | 887 | 1,245 | 800 | 740 | 184 | 44 | 192 | 214 | 42 | 200 | 347 | 92 |
| PN | 6,000 | 870 | 600 | 382 | 463 | 800 | 459 | 449 | 109 | 17* | 124 | 135 | 2* | 112 | 188 | 50 |
| SN | 31,610 | 9,731 |  |  |  | 6,534 | 3,341 |  |  |  |  |  | 161 | 1,855 | 2,439 | 1,148 |
| SO | 6,000 | 970 | 570 | 369 | 423 | 909 | 396 | 546 | 25* | 147 | 54 | 149 | 92 | 111 | 142 | 72 |
| TT | 6,000 | 902 | 596 | 381 | 521 | 840 | 286 | 595 | 30* | 41 | 98 | 166 | 50 | 133 | 207 | 61 |
| UT | 6,000 | 934 | 398 | 405 | 667 | 810 | 318 | 564 | 104 | 34* | 48 | 116 | 79 | 125 | 193 | 72 |
| WC | 6,000 | 776 | 617 | 420 | 455 | 806 | 441 | 419 | 105 | 38* | 118 | 150 | 40 | 102 | 167 | 50 |
| WS | 6,000 | 992 | 427 | 395 | 433 | 919 | 435 | 587 | 119 | 62 | 70 | 59 | 54 | 125 | 204 | 61 |

**Output tables and functions.** To be filled in after the rehearsal: the output tables reached by variant, and the functions of `src/` that no case runs, each with a case or the reason why no case can reach it.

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
2. **Rehearsal**: 42 cases of block 1 in each variant on the frozen version, without any change of the code. It has to show no new fault of FVSjl.
3. **The sweep**: one run on the frozen version, block by block. A difference stops its variant after the block, not the sweep.
4. Repairs, then the cases that touch the repaired code again, and the certification.
