# FVSjl — integration history

> **Historical record.** What each merge to master changed, newest first, with the measurements taken at the time. For the
> current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md). Moved here unchanged from
> those two files on 2026-12-27.

## Version 0.4.4 of 2027-01-02 (`final-sweep`, `merch-vol`, `release-publish`)

The trials of the final sweep: 4,291 runs with random mixes of stands, keywords, reports and extensions, 4,180 of the 4,188 that both programs completed are equal. 2,357 of them were repeated with the later corrections: 2,280 equal and the same 8
different. New cases in BC and ON: 114 of 118 equal. A search over the limits of every input field (16,286 runs) is closed and will not be repeated.

From this version on, proven faults of FVS are corrected instead of reproduced: 101, each with a patch for FVS, a run with only that patch left out, and a section in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md). The reference for these cases is FVS
with the patches. The expected results of the tests that these corrections change were made again with that reference and compared by a second program (704 cases, about 5,300 files, all equal).

Tests on the frozen commit `decdf6b47`: full suite of 417 test files and tiered suite of 24 variants (2,488 cases, 12,484,547 values, 0 differences): 195,813 checks passed, none failed. Scripts for the library interface: 143 of 164 equal (131 before the last corrections), 18 different, 3 stops of FVS.
Web app: 170 and 88 checks passed on the merged version. They showed that the app converted the target of a thinning by share twice in BC and ON, which had been hidden by a fault of FVS; corrected in the app.

The cases that were open at that point (16, 12 of them only with scripts for the library interface) were settled before the release: 7 were faults of FVSjl, 7 of FVS, one difference is kept on purpose, and one is unclear behaviour that FVSjl shares with FVS
([table](../testing/FINAL_SWEEP.md#the-16-open-cases-of-the-trials)). Of the 189 scripts for the library interface, 183 are now equal, 3 differ and 3 stop FVS.

**Final test run** on the frozen commit `85cd68db9`, which has all corrections named here: full suite of 419 test files and tiered suite of 24 variants, 196,113 checks passed, none failed.
Added after the first run: the 16 cases, sprouts with root disease, the redwood crowns of NC, and two values that FVS keeps from the stand before (percentile of dead trees; crowns of ponderosa pine in CR).
The last two were found by running every later stand of a run once more alone (275 pairs).

**Added before the release:** in ON and BC a stand of more than 3,000 tree records stopped the library interface, and any run with `DEBUG`: three arrays had 3,000 or 3,001 places, the variants allow 6,000 and 4,000 records.
Found by comparing 696 ordinary runs with and without `DEBUG`. Checked with 1,200 inventory trees in each variant (library, command line, both with `DEBUG`: the same `.sum`; in BC equal to FVS) and 18 test files.
Stump sprouts enter the root disease model (a fault of FVS; of 82 trial runs with root disease and sprouts, 39 change). The crown ratio of redwood in NC is rounded as in FVS. In a run with several stands, a stand with only dead trees no longer shows percentiles of the stand before
(a fault of FVS that FVSjl had copied), and in CR a stand after one of the Black Hills has its own crown equations again. Found by running the later stands of 208 runs once more alone. The clean reference of the sweep, with all local variables at 0, now has the same patches as the corrected FVS; the scripts compare the two lists.

**Cards of BC and ON:** all 223 fields of the keyword cards that have a unit were compared with the source of FVS. 16 fields on eight cards were converted wrongly or not at all, in FVS and in FVSjl, and so were the values in `PARMS( )`; the unit of 9 more is
not clear and stays as in FVS. One table (`src/engine/metric_cards.jl`) now holds the units of all cards. 444 cases in BC and ON agree with the corrected FVS in every table and in the `.sum`. Two tables that FVS leaves empty, `FVS_Summary_East_Metric` and
`FVS_Climate_Metric`, have their rows.

**Merchantable volume in BC and ON:** a change in FVS of August 2025 (commit 08e833b2) moved the merchantable volume to another array and left out the files of BC and ON, so that the summary, the mean annual increment and the reports had 0. Corrected in FVSjl, with
`MINHARV`, whose four values were compared with the wrong quantities. FVS with the patches agrees with FVS of before that change in 223 comparable cases, and FVSjl with FVS with the patches in 180 new ones.

**Revenue in the US variants:** the same change made `ECON` price the cubic volume of another tree. In 228 saved runs with a thinning from below, the volume sold was the volume cut in 8 of 120 years with a cut; it was too high in 98, with a median of about 6 times,
and not 0 in 13 years without any merchantable cut. FVSjl had copied the fault; both are corrected and equal.

**Test run before the last corrections** on the frozen commit `ce8b7841a`: 197,662 checks in 445 test files. 439 files passed. The other six had 116 failures: 115 in goldens that dated from before the corrections of the merchantable volume and of `ECON`, and one in the economics tutorial,
whose results had changed. The goldens were renewed from the corrected FVS and the tutorial was calculated again, without any change of the engine; the six files then passed with all 6,101 checks. Web app: 170 and 136 checks passed.

**Last corrections (2027-01-01, `gold-044`, `parms-044`).** The release was held back for faults that were proven after the run above:

- `PARMS( )` lists with fewer values than the card has fields: the missing values are those of blank fields, for every card. FVS takes 0 or what an earlier activity has left in memory.
- Fields left blank: `SNAGPBN` in SO, `THINAUTO` in TT, UT and in the first cycle, the latitude in WS; also `CRNMULT`, `THINRDSL` and `MXDENMLT` with `PARMS( )`, `FIXCW` in the inventory year, and sprouts in the tables of the climate model.
- The mean height of inventory snags with a broken top (`FMSADD`, a fault of FVS): it changes snags, fuels and carbon, in at most one in five trial runs with the fire model.
- Root disease in stands with many tree records: density before the first cut, and the order of trees with the same diameter (a fault of FVSjl).
- The Douglas-fir beetle without trees of 9 inches and more (a run without end), and `COVER` when all trees have died (a stop); both are faults of FVS that FVSjl had copied.

Proven faults of FVS that were corrected at this point: 106. Diameters of sprouts close to the greatest height of their height curve stay as in FVS; that needs a decision of the FVS developers.

The 4,291 runs of the trial were repeated on `be7da1c70`: all 4,191 that both programs can complete are equal ([table](CERTIFICATION_STATUS.md)). Of 81 runs with fields left blank, 77 are equal, FVS stops in one, and three differed in lines of the text report or of the list of messages only (two in ON, one in KT; corrected since). The 903 trial runs with root disease, `COVER` or the beetle on the final code: 876 equal, 23 in which FVS stops, 2 in which both stop, and 2 that no program of FVS can run as they are meant.
Full suite and tiered suite on `be7da1c70`: 446 files, of which 55 failed, all with expected values from before the correction of the snag height. Those values were made again with the corrected FVS, and only where FVS without that one correction gives the old value exactly.
**Test run** on the code of that day (`560e2eded`; the files with renewed values on `3abec2c7b`, the same source): 198,212 checks in 446 test files, among them the tiered suite of 24 variants. Every file passed. In a first round three files had failed: two with values
from before the correction of the snag height, and one that compared two switches which FVS prints before it sets them; they passed after that. Web app: 136 and 170 checks passed.

**Held back once more (2027-01-02, `unclear-044`, `small-044`).** The points that were still listed as open were settled before the release, and the search for their causes found more faults in both programs:

- Every stand of a run starts afresh. Each of 1,558 later stands of 886 runs, and of 538 later stands of 275 runs with insect models, was also run alone. 13 of the first, and a few with the budworm model, had other tables than alone, because FVS, and FVSjl with it, kept values of the stand before. None differs now.
- 1,516 new runs that combine more: several stands, two and more extensions, the insect models, all zones of BC. 1,447 were equal at once. Corrected in FVSjl: the order of blister rust and root disease in a cycle; sizes of snags, infection by height and potential fire
  in OC, where ORGANON grows the trees earlier in the cycle; planted heights in cycles of less than 5 years (WC, PN, OP). Corrected in both: the mortality and the growth limits of BC after a restart, the values of a second tree list request, the double
  calibration of shrubs, the running number of activities that models schedule, and pictures of a fire with top-killed trees, which do not end in FVS.
- 41 runs with blister rust and root disease in one stand, of which 21 were wrong before.
- The runs that only pass with the floating-point traps of FVS switched off were taken apart one by one. Corrected in FVSjl: the first-cycle densities of stands with empty records, tall seedlings in AK, the calibration of ORGANON in extremely dense
  stands, and the sprouting reports after a restart with several stands. Corrected in both: the share of a stand that `SIMFIRE` burns with `PARMS( )`, and one successional stage of the cover model.
- A seed-tree cut with root disease, in which a step of the infection was missing in FVSjl (the largest fault of this round).
- 447 runs of BC and ON with the stands converted to metric units and rounded as in an inventory. 7 stopped in FVSjl, because a guard was missing for young stands without measured heights; KT has the same fault in FVS. The row of `FVS_Cases` was incomplete in BC and ON in both programs.
- The height growth of small trees in the zones SBS, SBPS, IDF and ICH of BC: five faults of FVS that FVSjl had copied, so that no comparison showed them. One of these runs stopped with an overflow in FVS; planted stands of one species in each zone then showed the size of the error.
  All 778 runs of BC were repeated with the corrections: 769 are equal, 8 cannot be completed by FVS, and one reads no stand.
- Because of that fault, growth was looked at without a comparison of the two programs: every species planted alone on three sites of each variant, 2,835 stands over 55 years. Only two more things were out of line, five species in ON that hardly grow as seedlings and the thin red firs of WC.
  Both are equations as FVS means them; they are among the questions to its developers.
- The permanent test of the trial cases (`test_sweep_trial.jl`): 49 of its 313 cases had run without their stand since they were added, because its number was stored in a form that the query does not find. All of them had been compared with their stands in the trials.
  With the stands in place they are equal to the corrected FVS. Three trace lines of stands without trees came to light this way and were corrected.
- The runs that the tool had put aside because their stand has no living trees or no projection: all but eight were equal. In seven FVS stops at text in a number field. FVSjl went on and read a 0, without a word; with a tree file it now stops, too,
  and names the record and the columns. In the eighth FVSjl had not made an output file that a card opens.
- Ten output and trace texts.

Full suite and tiered suite on the final code (`917512014`): 200,775 checks in 450 test files, all passed; 16 of them, in three files with BC stands, after their expected values were renewed from the corrected FVS. All 6,508 runs of the trials on the same code: [table](CERTIFICATION_STATUS.md). Web app: 306 checks passed.
102 reports for the FVS developers were drafted, one for each group of corrections that had none; the patches apply to unchanged upstream FVS (`5fa2d247`) and NVEL (`3d9780d`); where a patch needs another one first, its section in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) names it.

## Review of the web app, 2026-12-30 (`release-publish`)

After the report that FIA stands of the list were not shown on the map, the whole web app was reviewed: every page in the browser, and the server side by a second reader. About 40 faults were corrected (see the change log).
Tests: 170 checks of the server side and 56 new ones for the faults found (`test/app/review.jl`), 50 of the browser walk, 1,204 links of the help pages. Thinnings in British Columbia were measured with the repair of
`metric/base/evldx.f` in place, which comes with the final sweep; until then conditions and thinnings that are written as a formula have no effect in BC and ON, as in FVS.

## Version 0.4.2 of 2026-12-29 (`sweep-0.4`, `rst-1228`, `sweep-text`, `app-docs`)

The pilot of the final sweep: 2,400 stands with random mixes of keywords, reports and extensions, 100 in each variant, compared with FVS in all output files. The faults of FVSjl that it showed are
repaired; 57 of the stands were kept and run again, 52 are equal and 5 differ for known reasons, 52 are now tests (`test/integration/test_pilot_cases.jl`). The 2,400 stands were not run again as a whole.
FVSjl and the Fortran program read each other's restart files.

Tests: the full suite passed in 405 of 406 files; the last one (DEBUG text of the extensions) was repaired and passes its 96 checks. The tiered suite passes for all 24 variants.
The later changes (YAML reader, export tool, web app, documentation) were followed by: pilot stands 630 checks, interface of the library 129, file formats, keyword pages, export and guide, web app 148; all passed.

The container image with all 24 variants was built from the release's code and has 694 MB. Every variant ran a stand in it, and the web app in it ran a plan. The first run of a stand with a new combination of
output tables took 32 seconds and takes 1.6 seconds now: the options of a run have one type, so Julia compiles the simulation cycle once. The tests that this change can affect were repeated.

Also new: the documentation as a website in the web app and the container, eleven tutorials, the use of the shared library from Python (same output with the Fortran library), a shared library of 424 MB with four variants and the Julia runtime
(all 51 checks passed). `fvsjl export` takes the variant from the database; before, it wrote SN for every stand.

## Version 0.4.1 of 2026-12-29 (`port-1229`, `app-1229`)

FVSjl calls the C library's math functions directly; the small Fortran library it used before is gone, and macOS and Windows use the openlibm of Julia
([what that means for the numbers](../design/DIVERGENCES.md)). The tiered suite was run again for all 24 variants: 12,483,632 values, 0 differences. The compiled library
(IE, SN) was built again and passes its 28 checks, the short test on Linux its 7, the server tests of the web app their 136. The container was built without a Fortran
compiler and tried with a read-only folder of data. macOS and Windows are tested only by GitHub.

## Phase-4 code integration of 2026-12-27 (`out-1227`)

Full suite of 2026-12-29 (427 test files): 187,769 checks passed. Tiered suite: 24 variants, 2,488 cases, 12,483,632 values, 0 differences. 47 checks in 7 files failed;
two were faults of FVSjl, repaired on `tidy-1229`: a VOLUME or BFVOLUME card inside IF … THEN was not applied (upstream_1220), and a run with a fire and stand pictures but without the
main text report stopped with an error (svs_engine, svs_variants). The other four files (report, report_echo_base, core_resid, wsbwe) still expected the state before the insect
models came to more variants and before the shared COR rule. After the repair the 7 files and all others that the later changes touch (77 in all) were run again and passed.

| Area | What now matches live FVS |
|---|---|
| Main text report (`.out`) | every section: options by input and by default with all their messages, calibration statistics, stand composition, sample trees, summary statistics, activity schedule and activity summary, regeneration, structure, fire, soil heating, mistletoe, ECON, climate, COVER, ORGANON and root disease. Compared line by line with live over the ~2,600 fixture runs that live finishes and all 2,488 tiered cases |
| CHEAPO, CALBSTAT, POPDYN's plot points | the text files of the two cards on their units, in one run or many stands, in every variant and in landscape runs; the unformatted fort.20 of the beetle's plots; a second OPEN of the same file; NOCALIB in BC, ON and NC still estimates the variance; THINAUTO with a lower limit of 0, or in a stand of 1 sq ft or less, removes all trees; the height calibration of ON near the maximum height; natural regeneration, fires, their tallies and COMPUTE in a run that starts in year 0 |
| Dates on keyword cards | 1 to 40 is a cycle number, any other date a year, also 41 to 999; activities added during a run have a year of any size. CRNMULT also acts on the later stands of a run, as in FVS. CHEAPO, CALBSTAT and ECHOSUM on units that FVS uses itself |
| Tree lists as text | TREELIST, CUTLIST and ATRTLIST write `<key>.trl`, FVSSTAND writes `<key>.fst`: all fields, units and OPEN files, several stands, metric lists of BC and ON. Found on the way: inventory ages in CS, LS and NE, the site species of KT (base/mbacal.f), crowns of dead trees in ON with GROWTH type 1, the estimated growth of dead trees in FVS_TreeList |
| Exit on database errors | a DSNIN or DSNOUT file that cannot be opened is reported and the run goes on; STOP and end of file inside a DATABASE block |
| NOCALIB | also stops the calibration of small-tree height growth, in every variant |
| PARMS | a PLANT, NATURAL or thinning card with PARMS keeps its year; `=`, `&` and `\|` alone in an expression are user variables |
| Thinning | diameter ranges and class bounds are taken as given; THINQFA with an SDI target keeps the cutting direction and reads its target type from column 1 only |
| Planting | requests past 99 trees on a plot are cancelled for the later plots too, in every variant; NATURAL cards in EM vary the seedling heights as PLANT cards do |
| Tree input | STOP or the end of the file without PROCESS reads no trees; a second TREEDATA card keeps the dead trees of the first (stock FVS stops there) |
| Root disease | an RDIN block without a disease (no RRINIT, no RRTREIN) still runs the model each cycle; RRTYPE 1 with 3 or 4; the summary of the disease input |
| Fire | SNAGINIT snags bring their dead roots into the carbon tables; SNAGOUT writes its text list (.sng); the torching probability of BC and ON uses the metric plot limits; FUEL_MODEL is a dated FUELMODL activity; decay rates of 1 or more |
| BC zones | STDINFO, PV_CODE and ECOREGION change the zone only when it can be read, otherwise the one before stays; blank or missing ECOREGION gives the default with a warning |
| USECFIM | the crown fire initiation model of BC and ON |
| White pine blister rust | canker model and its database tables in IE, CR and SO; the text reports (BROUT, BRTLST, BRCLST, CANFMT); canker growth in cycles of any length; establishment with strp/estab.f |
| Insect models | outbreak decisions before growth, damage on the tripled list, windthrow tables of six more variants; the tussock moth, the beetle population model (POPDYN) and the budworm population model (GENDEFOL, SETPRBIO) run as FVS does with the repairs in docs/patches (compared with FVS repaired that way; whether the predictions are right was not examined); their text reports |
| Crowns | an empty species slot of CS, LS and NE takes the width equation used before it; a BC stand keeps the crown coefficient of the stand before it |
| Landscape runs (PPE) | many stands run together: every master keyword, harvest policies with outside selection, stands split by events, pause and restart, the reports, the Westwide Pine Beetle. Compared with programs built from the source of 2014 ([PPE_PORT.md](../design/PPE_PORT.md)) |
| Planted trees in SN | they also grow in cycles longer than 5 years |
| COVER | shrubs in CI use the mapped habitat code |
| Volume | ORGANON volumes of red alder plantations (RAP); the sawlog volume an FIAVBC stand leaves to the next stand; DBH cap and MORTMSB in every variant, r6vol1 table end; faults found through the fvs-modern repository (height-diameter inverse, site curve, DGSM, OP habitat type) |
| DEBUG keyword | the trace text of the base model, the variants and the extensions, on the cycles and routines named on the card ([DEBUG_TRACE_EXTENSIONS.md](../testing/DEBUG_TRACE_EXTENSIONS.md)) |
| Command line, stop points, restart | FVS's arguments, exit status, stop points 1 to 7 and a restart that loses nothing ([COMMAND_LINE.md](../guide/COMMAND_LINE.md)) |
| Shared libraries | the routines of FVS's own library under the same names, for rFVS and Python ([LIBRARY.md](../guide/LIBRARY.md)) |
| Answers where live FVS has none | the JB2 and Honer maple volume equations, BC trees of more than 50 logs, insect models in every variant with one of their hosts; each filed as a bug with a patch |
| ORGANON | NUMTRIP and DGSTDEV in OC and OP |
| Events | cards of the extension models inside IF…THEN belong to the event; cards of one date run in FVS's order, also when no card has a date (OPEXPN); two fires in one cycle |
| Stored compiled code | `fvsjl variants` stores the compiled code of chosen variants, one unit for each (10 MB): a first run takes seconds instead of about 150 s |
| Speed of tests | `FVSJL_DB_NOSYNC=1` writes output databases without forced disk writes |

## Phase-4 code integration of 2026-12-24/25 (`fields-1225`)

Everything since `integ-1223c`. Full suite (378 files, 179,128 checks) and tiered check (all 24 variants, 2,488 cases, 0 differences) green on 2026-12-25.
How it was run: the whole set on `141e0ce2a`, where one check failed (a second stand's inventory `Live_Merch_CuFt` in a root
disease run, 23.07 against live's 22.58). After its fix (`c3882ae2b`), that file, the 42 other test files the fix can affect
and the tiered check of 12 variants (IE CR NE BC SO WC BM CA KT EM CI ON) were rerun, all green.

| Area | What now matches live FVS |
|---|---|
| Fatal errors and exit status | ERRGRO stops, FVS exit codes, unterminated THEN/PARMS, FFERT and ESTAB warning paths |
| Activities dated 0 or earlier | OPEXPN copies them into every cycle, after that year's dated cards (base/opexpn.f) |
| Mortality search (VARMRT) | the search no longer stops short or runs forever, in all 16 Fortran copies and FVSjl. The problem was reported by Dr. Aaron Weiskittel, University of Maine |
| SETSITE | site index, habitat, BAMAX and SDImax changes re-run the site constants in every variant (base/grincr.f:92-200) |
| Several cut methods in one year | one shared trial cut, one removal pass (vbase/cuts.f label 1400, DO 1700); THINAUTO start and precedence |
| Western Root Disease | RDIN keywords, FVS_RD_Beetle, the RDCNTL habitat carryover and its order after the fire |
| Establishment | TALLY with a disturbance before the inventory (ESB1 TIME), STOCKADJ, plot site preparation, shade codes |
| Database tables | FVS_Summary2, FVS_Regen_* tables, table write timing, DBSPRSSQL |
| Volume | every VOLUME/BFVOLUME field-7 method (the legacy CFVOL/BFVOL regressions included), VOLEQNUM fields 2 and 3 with every NVEL equation number a build accepts (exceptions below), FIAVBC, the Ontario methods |
| Tree size cap | TREESZCP height and diameter caps in all 24 variants, MORTMSB in the 16 that have it |
| Per-plot site data | slope, aspect, habitat, topographic position and site preparation by plot, from the database, TREEDATA or PLOTINFO; SETSITE to habitats past the regeneration tables' rows (IE/KT 570, CI 580-593) |
| Database input | StandSQL and TreeSQL run as their card is read; %name% substitution and its 1000-character limit; `%Stand_CN%` from the stand row |
| Stand defaults | a stand without slope and aspect data runs on GRINIT's 5% and 0 (KT 30% and 45) on every input path |
| Small trees and mortality | the average height saved before COMCUP in PN/WC/OP/CI small-tree growth, the background-mortality floor of giant sequoia and redwood in OC |
| Fire fuels | the cover species of BC stands without live trees, tied cover species in PN and WC, Gambel oak crown weights |
| TT ponderosa pine | height loss of small trees under a dense overstory, as in live; a run that live cannot finish gets CI's 0.1-ft minimum |
| Planted trees | one planted tree of every species in all 24 variants: birth diameter and age, small-tree growth, labels and crown widths of empty species slots |
| NOHTDREG | height curves fitted from the stand's own trees, in every variant that has them |
| Numeric plant codes | PV_CODE as a number in BM, CA, EC, NC and SO |
| COMPRESS, SALVAGE, TCONDMLT, MORTMULT | COMPRESS dated inside a cycle, SALVAGE's hard-snag flag and volume, point weights and cut order, species groups |
| Several stands in one keyfile | each stand is read after the previous one has run, so SQLOUT, event-monitor values and FVS_Cases follow live's order |
| Landscape (PPE/WWPB) | PPE master runner, WWPB routines and stand lists |

Two groups of volume equations stopped FVSjl with an error until 2026-12-28, because live FVS has no defined answer for them: JB2 (live accepts the card
and crashes at the first tree) and the two Honer maple numbers (live reads outside a table). They now give the volumes of a repaired build.

Where FVSjl completes a run that stock FVS cannot (crashes and endless loops), the difference is listed in
[FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) under "Divergence from stock FVS".

## Integration history

The FIA sweeps were stopped on 2026-12-23; one certification sweep follows the final merge.

`integ-1223b` (2026-12-23) = `svs-engine` @aa05cd38 + `estab-followups` @68496730:
- SVS driven by the main engine incl. the fire path (SVCWD, FMSVTOBJ/SVMORT(1)/FMSVOUT, FMSVFL/FMSVTREE, SVIMAGES); FUELFOTO/
  FUELINIT/FUELSOFT as activities.
- Cycle-1 thin: OLDBA/RELDM1, OLDPCT and the DO-220 WK1 are taken before CUTS (grincr.f:291-294); YARDLOSS is the dated
  CUTS activity 203 (cuts.f:367-370, 1393-1397, 1457).
- CR fire (sweep `simfire1` digs): Black Hills ponderosa crown group 25 (cr/fmcrow.f:106, KODFOR 203/207, latched across
  stands like the static ISPMAP); fuel-model snag BD on the current snag height + top-killed volume (vut/fmcfmd.f:484-600).
- Establishment: TALLYONE/TALLYTWO field 2 + LTALLY + one ESNUTR user-tally selection; ESFLTR best-tree flagging (IESTAT
  immunity); IE ICHOI at the tally's TIME; the DO-220 DG follows its record through TREDEL/COMCUP; WRD regeneration keeps
  its DG in the RDPR WK1; ESUCKR sprouts are not RDESTB'd; ESCPRS/COMCUP FINDAG dub covers every species (IE/BC).
- Test: test_cuts_coverage YARDLOSS now schedules the keyword (re-grounded vs FVSsn_up).

Previous integration: `integ-1223` (2026-12-23) = `port-fmcmpr` + `port-escprs`:
- COMPRS extension hooks: FMCMPR (FFE per-tree merge, FMPROB as its own array), RDCMPR + RDTDEL, BRCMPR + BRCSTA + BRTDEL,
  SVCMP1/2/3 + SVTDEL; one stale-slot record of the TREMOV swaps (EC fmcfmd.f slot-14 FMPROB/DBH, HT2TD).
- COMCUP order: CUTS-entry + COMCUP deletions before COMPRESS (grincr.f:401); FFE crown width reads the stored CRWDTH
  everywhere (FMCBA, SSTAGE); SVS snags fall while aging + SVESTB(1) draw.
- Cycle-1 SIMFIRE: the initial dead-fuel load is FMMAIN's own FMCBA (was pre-loaded on the cycle-start list) — 21 of 38
  stands in 14 variants were off by 1-101 cells; SN fmburn.f:588 re-entry books it twice.
- Establishment: ESCPRS triggers esnutr.f:391 (ITRN > MAXTRE·.7, NTODO > 0) and the per-plot ESTAB room check
  (estab.f:1183-1190, ITRN ≥ MXRR−99 ⇒ ESGENT + ESCPRS(MXRR/2)); PLANT-record field clears in every strp/metric estab; SN
  new-record DG; AK forkod TLAT/TLONG/ELEV defaults.

Earlier: `integ-1222` (2026-12-22) = strict oracles + `west-resid3-1221` + `east-resid3-1221`:
- Oracles rebuilt as **upstream + needed patches only** (FVS 5fa2d247 + fvs-01..15, NVEL 3d9780de + nvel-01..03), upstream
  makefile flags (no `-fno-automatic`). 23/24 variants byte-identical on all 2,488 tiered cases; BC changes by design (metric
  base/dense.f with #118, real InvReference). A signalling-NaN/sentinel "poison" build is byte-identical on all 15,990
  tiered output files + 109 FIA fixtures: nothing in the corpus reads an unset local. jl: BC InvReference + species codes +
  100-TPH top height + DB SITE_INDEX in feet; TT regent POTHTG per tree; AK r10tap ISP blank (stale-'RA' emulation removed);
  KT cratet IERRCK per species; RDPR LYAREA control; FMFOUT PGR3 per fire.
- `west-resid3-1221` — EC SIMFIRE QMD = record 14 (fmcfmd.f loop index), NVEL >20-log guard (FW2/WC/NC WO2W/BLM), CR DVE
  cubic on PROD '02', input-snag HTIH uncapped; all 102 queued W1 digs bit-exact.
- `east-resid3-1221` — SN R9CLARK >20-log BdFt, LS ESCPRS + REAL COMPRS scores, SN Fort Bragg FFE bark, LP open-grown CW.

Previous integration: `integ-1221h` (2026-12-21) =
- `cs-varmrt-crash` — live CS/LS SIGFPE at varmrt.f:175: IFIX((TEMSUM-TEMKIL)/PASS1) overflows INTEGER when PASS1 has been
  driven tiny-negative (CS 224878157010661 PASS1=-0.00389, quotient 3.3e13). Guard in REAL (go to 110 as the NPASS test would)
  in all 13 varmrt-family files; exhaustive 4.28e9 quotients x 11 NPASS exact, 53,733 stand runs byte-identical; both crashers
  bit-exact vs jl. Patch docs/patches + /workspace/upstream_reports fvs-02.
- `west-resid2-1221` — CI stump/root sprouting (essprt.f CASE('CI')), CI DGSCOR-draw cap, WS MC stale-slot HTG + CRATET dub +
  LSTART GB crown, IE ESTAB empty-point slope/aspect + AUTOES ESB1 PSLO/PASP, BM REGENT crown PCCF, Climate-FVS SDICAL BAMAX,
  SO SBB IAGE + FINT + WO PCT slot, CI/TT single ZRAND; live-golden fixtures each (fail at c4c3c8ff, pass after).

Previous: `integ-1221g` (2026-12-21) =
- `east-resid-1221` — every SN/CS/LS dig-list stand exact (SN 32/32, CS 79/80 + 1 live crash, LS 31/31): FMCFIR for every
  variant but SN/CS (fmburn.f:493-510; LS simfire ×7); LS ITYPE from habtyp.f for the fmcfmd.f fuel models (×3); REGENT(LESTB)
  HTGR·CON in NE/CS/LS (regent.f:224-225; CS plant ×5); planted records zero DG/HTG/OLDPCT/OLDRN/WK1/WK2 (estab.f:644-660; SN
  RNG desync); cut-row start TPA from OLDTPA (disply.f:317-318); REGCAL keeps HTGR across records when htcalc.f:389 returns
  early (CS 1910887002290487). Compaction: one rule — the CUTS-entry compaction runs only when a cut method is due (FVS calls
  CUTS every cycle, grincr.f:302, and re-DENSEs only when trees were removed, :318-321); replaces integ-1221f's ESTAB-only
  early return. Regime fixtures named `<var>_<CN>@<regime>` with a `.kw` block.
- `cs-essprt-crash` — live FVScs SIGFPE at essprt.f:217 is a REAL*4 EXP overflow (CS 57/58 logistic with a negative
  denominator for stump DSTMP 0.137–0.343"); 163 crashing thinbba stands (≈40% of CS stands with a sub-1" post oak). Source
  guard (docs/patches/livecrash_cs_essprt_overflow.patch, also NE 58 / SN 77 sites) returns the IEEE limit jl computes:
  bit-identical routine output over all 2.1e9 finite inputs, 937 CS stands byte-identical, all 163 crashers bit-exact vs jl.

Previous: `integ-1221f` (2026-12-21) =
- `west-resid-1221` — re-measure of every accumulated western dig list (NC 824, UT 138, BM 7, PN 23, TT 22, WC 95 of 96 already
  exact), then: spctrn.f:1335 SPCOUT='XX' ⇒ CA/OC 49, NC 11, else MAXSP (FIA 763 chokecherry → OH; 5 CA stands); CR sitset.f
  :321/388/449 TLAT 44/40 + default ELEV feeding the cwcalc.f Hopkins index (7 CR simfire stands); LSTART CROWN with the raw
  input HTG (cr/crown.f:159 HF=H+HTG; 2 CR stands); cuts.f:255-275 compaction only when CUTS cuts (ESTAB-only cycles; WC plant
  stand); cratet.f ONE LINE FIX HTG=0 for HT≤0.1 outside the H>0∧NH=0 skip. Regime fixtures carry their keyword block (.kw).

Previous: `integ-1221e` (2026-12-21) =
- `baimult-west` — MORTMULT read through SPDECD with initre.f opt-59 defaults and applied on [D1,D2) (morts.f:257-275) incl. the
  IESTAT factor in IE/CI/PN/WC and TT's background-only rule (tt/morts.f:638-643); REGHMULT/REGDMULT in BM/CR/NC/OC/OP regent.f;
  READCORH → HTCON=ALOG(HCOR2) for AK BM CA CR EC NC OP PN SO TT UT WC + OC EXP(HTCON) (oc/htgf.f:96,256,323-326); BM FINDAG HTMAX
  before the SBB split (bm/htgf.f:221-232, 524-529; closes the 7 BM sweep residuals); WC PP bark exponent and SICHG A transcribed
  exactly (wc/bratio.f:33, wc/sichg.f:24-29); CR cycle-0 dead-record crown from backdated RELDEN/diameters (badist.f:45-49);
  MISTABLE parsed (misin.f opt 11); SPDECD ERRGRO 4/29 + THIN* rejections; keyfile FVS09. BAIMULT was already applied in every
  variant (18 western keys matched live before the change).

Previous: `integ-1221d` (2026-12-21) =
- `r9-20log` — R9LOGS ERRFLG=12 (r9logs.f:61-73, :130-135, R9LOGLEN :244-263): a stem needing more than 20 logs returns VOL(2)=0;
  the topwood logs count when board feet come from the first NVEL call (fvsvol.f:245-251 BFPFLG=1). CS sweep BdFt residue 21/22
  exact. (A per-tree scratch array in the first cut raised NE/CS/LS grow_cycle! allocations to ~36 KB; carried as scalars now.)
- `bmpn-resid` — PN/OP CCF floor 0.001 before ×P (pn/ccfcal.f:113; op/ccfcal.f identical): 20 PN residuals; FIA SITE_SPECIES
  sets ISISP on its own, not only with a SITE_INDEX (dbsstandin.f:780-818): 3 PN stands + CA/WC/WS stands with the same input.

Previous: `integ-1221c` (2026-12-21) =
- `ut-glim` — UT CR-surrogate (GB/NC/FC/BE) DGSCOR upside cap GLIM=WKI·0.33 (ut/dgdriv.f:245-248; the tripled copies stay
  uncapped, :282-321 re-test DG(I)); UT REGENT PCTRED density index X capped at 300 (ut/regent.f:171). UT sweep 90/90 exact.
- `htgmult-oc5` — HTGMULT applied in AK/BM/CA/EC/NC/OC/OP/PN/SO/UT/WC/WS (each {v}/htgf.f); BAIMULT/HTGMULT/REGHMULT/REGDMULT
  parse per initre.f 6005 and schedule per base/mults.f + opexpn/opcycl; OC Region-5 forests (R5CRWD cwcalc.f:385, CA FINDAG/
  HTCALC, RW/GS oc/dgf.f:317-376, KODFOR=JFOR(IFOR) + FVS03, pre-dub backdated CCF, REGENT DIAM shift, NaN-safe DGCALIB SSUM);
  ORGANON PREPARE edits (prepare.f:197-343) + SITSET IAGE=0 ⇒ uneven-aged + HT1OR reload (OC/OP).
- `akvol-stats` — AK NVEL merch rules by the forest's own region (fvsvol.f:89-95 IREGN=KODFOR/100; mrules.f REGN 7/10/default,
  profile.f:367-372/485, volinit.f:463-466): 155/155 LOCATION-703 stands exact; FVS_Stats_Stand/FVS_Stats_Species (stats.f,
  tvalue.f, dbsstats.f; STATS + DATABASE INVSTATS) and FVS_Regen_Ingrow (estab.f label 258 → dbsingrow.f; DATABASE REGREPTS,
  ESTAB OUTPUT IPRINT) for AK/EM/IE.

Previous: `integ-1221b` (2026-12-21) =
- `habfb` — MGMTID keyword (initre.f:2588-2597; FVS_Cases.MgmtID, no FVS_Error from the id record); cuts.f:1529-1553 trivial-
  remainder cut; esplt2.f nonstockable-point IPTIDS for IE/EM/KT/CI AUTOES (TREEDATA path); PV_REF_CODE-only habitat fallback
  audited beyond EM (UT/TT already faithful; locked by west_sweep fixtures). clim_iet multi-stand test vs live FVSie_up.
- `ut-tkill-fixture` — west_sweep fixture ut_198872094020004 for the vols.f:152 TKILL H≥4.5 gate.

Previous: `integ-1221a` (2026-12-21) =
- `tt-ncoh` — TT NC/OH uneven-aged HHU is tt/htgf.f's inline cottonwood form (jl used CR's WWP equation); TT/UT initial FINDAG
  BAUTBA=0 (BAU not yet computed at cratet; NC/OH aged +30 y); TT MORTS T≤35000 cap (tt/morts.f:382); TT CASE(13,16) BI/MC
  missing-height dub (tt/cratet.f:419-448). All 22 TT sweep divergences bit-exact (with `htg-missing`).
- `htg-missing` — GROWTH IHTG=1/3: a missing (≤0) past height stays 0 (every cratet.f `IF(HTG(I).LE.0.) GOTO 233`), not −1;
  removes the dbs_output cycle-0 HtG patch that hid it.
- `tkill-gate` — vols.f:152 `TKILL = H.GE.4.5 .AND. ITRUNC>0` in BM/CA/EC/IE/UT/CI/NC/TT/WS/SO (short broken saplings kept the
  DVE 0.1 ft³ floor in FVS; jl trimmed them). 9 UT sweep stands bit-exact.
- `ev-gap` — every keyword inside IF/THEN through its own handler (IWAIT, delays, read-time keywords, ENDIF errors), phase-2
  EVMON; SETPTHIN point groups + multi-point THINPT + attribute 5; event-monitor groups 1-3 incl. LAT/LONG/STATE/COUNTY, SPMCDBH;
  ORGANON ORIN block (CALH/CALC/CALD, MORT, EVEN), FVS_Cases.RunTitle; OC/OP BLM per-forest form class + OC R5 volume equations.
- `crown-resid` — EM habtyp out-of-table default (em/habtyp.f:113-115), EM PV_REF_CODE-without-PV_CODE default, EM R2OLDV merch
  DBHMIN gate; WC/CA redwood crown via point PRD/QMDPLT; crown update for zero-TPA records (14 western crown loops); TreeId
  BLANK='NULL' parse + I6.6 overflow.

Previous: `integ-1220d` (2026-12-20 late) =
- `rw-smalltree` — LSTART crown PTBAA from the current-dbh DENSE pass (NC/PN/WS/CA/OP/OC/WC), NVEL profile.f:117 HTTOT<5 strict
  (all 143 remaining NC sweep divergences bit-exact), IE post-cut AUTOES prep/ESB/SHORTY fixes, SIMFIRE moisture sentinel,
  CR DVE board-foot rounding.
- `kw-gap` — CWEQN, DEFECT + the western defect pass, SPCODES, ALSOTRY (stock FVS SIGSEGVs on it; goldens from a one-line-fixed
  private build), DATASCRN + intree DBH/HT dubs, LOCATE, SPLABEL/AGPLABEL, STANDCN, PTGROUP parse; SpeciesFIA padding.
- `ut-dub` — UT and IE cratet live-tree height dub uses the BLOCKDATA HT1/HT2 Wykoff (broken-top NORMHT was wrong: UT juniper
  59.7 vs 25.1 ft, IE PP ~38 vs ~61 ft).

Previous: `integ-1220c` (2026-12-20 night) =
- `nc-crown` — nc/crown.f:202-203 Weibull B≥3 / C≥2 floors (NC dense stands took the +1%/yr crown cap instead of −1%/yr).
- `pb-followup` — dense.f history-9 backdated-DBH zeroing; REAL ALOG/EXP via glibc logf/expf in CR/UT/BC-V2/EM/IE/SN paths.
- `thin-species` — THIN*/SPECPREF/SPLEAVE/SPGROUP species fields via SPDECD (alpha codes were read as "all species"); initre.f
  defaults/rejections per THIN* option; STAGE-SDI THINSDI (sdical.f SDICLS) + DO 1100; THINMIST (cuts.f label 450 / DO 850) and
  MISTPREF (miscpf.f) — live in the 19 real-mistletoe variants, inert where base/exmist.f links; test_thin_species 473 +
  test_thinmist 220 vs live.

Previous: `integ-1220b` (2026-12-20 evening) =
- `rden-fix` — THINRDEN faithful cuts.f DO 1100 boundary record (label 955 iterative RDCLS), RDCLS IND1 order + powf, EFF default
  (initre.f opt 124); closes `s25_thinrden`; test_thinrden_boundary (5 live cases; master 10/40 fail).
- `thinrdsl` — THINRDSL + THINPT SETPTHIN attribute 6 (sdical.f RDCLS2/RDSLTR/SILFTY), SPGROUP names in species fields, SETPTHIN
  inventory point ids (POINTREF), BRDEN2/SILVAHFT; test_thinrdsl (40 live FVSne_up cases; 31 wrong before).
- `nc-redwood` — NC redwood PRD = ZRD/XMAXPT (was a 0 placeholder), NC/OP calibration on current DBH, `cor2_of` reading the READCORD
  terms, the DGCONS `ALOG(COR2)` tail in CA/EC/OC/OP/PN/SO/WC, OP red alder COR2; west_sweep fixtures + test_readcord_west
  (64 checks vs live; master fails 34).
- `pb-dig` — all 66 eastern-sweep print_boundary residuals bit-exact: R8/R9 log-top Float32 association, CCF `0.001803*TEMCW**2`,
  CS REGCAL backdated PCT, CORNEW SNP division, glibc expf CON.

## Phase 4 — eastern FIA full-population re-sweep

Restarted from 0 on 2026-12-20 against the upstream-1220 oracles. The 2024 FIA master lost its FVS_STANDINIT_COND
table; the stand table was rebuilt from the December 2026 FIA DataMart (FVS-prep 3.0.1) into a separate database,
so the populations are SN 631,321, NE 169,688, CS 251,266, LS 381,422 (1,433,697 stands). The new release carries
fractional DG/HTG/MORT_MEASURE (remeasurement intervals such as 4.9), which exposed a rounding bug fixed in
`fint-frac`; on the fixed engine the first ~8,000 stands diverge at ~0.05%. Neither the FIADB release notes nor
upstream FVS document the 3.0.1 table changes; FVS itself was unaffected. Cap-and-fix (dig cap 100); a final clean
pass on the frozen final engine follows.

## How work lands (the gate)

1. A fix is measured against the live oracle and committed with the Fortran file:line it follows, plus a live-fixture
   regression test.
2. Branches are combined on an `integ-*` branch with `git merge --no-ff` (never cherry-pick or rebase); conflicts that
   are two ports of one Fortran mechanism are resolved to one implementation.
3. Tiered ALL is measured on the combined tip, the allowlist is reconciled from that measurement (stale entries
   dropped; caps raised only with the measured reason), and the TOML is parsed with `tomllib`.
4. The full `Pkg.test()` runs on that exact commit; failures are compared by name with the previous green run. Any new
   failure is traced to a cause before merging — a test is changed only when a live measurement shows the old
   expectation was wrong.
5. Master only moves by `--no-ff` merge of a green integration branch.

Recent examples of what step 4 caught before master: an FMMAIN pass running ahead of the mistletoe spread (snag
random draws 275 early), ON emptied-record merch volume overwritten by a generic PROB=0 rule, a closure that boxed
captured variables and made SN/NE/CS/LS mortality allocate 471 KB/cycle, and an out-of-bounds species-table read in
KT volume setup.

## Integration history since the 2026-09-28 → 10-04 outage

| Master | Date | What landed | Suite (pass / fail / err / broken) |
|---|---|---|---|
| `279c33b0` | 10-04 | BM regime residuals (`bm-resid`) | 123,953 / 0 / 0 / 23 |
| `ca2483b9` | 10-04 | western shared round 2 | 123,957 / 0 / 0 / 23 |
| `fbf0d819` | 10-04 | CORE round 1 | 124,365 / 0 / 0 / 23 |
| `cb83ec2b` | 10-04 | western crash sweep (180 → 0 crashes) | 138,198 / 0 / 0 / 22 |
| `6c98a149` | 10-05 | KT/WS/CA/AK + TIMEINT 5 | 138,331 / 0 / 0 / 22 |
| `e869f8f5` | 10-05 | western round 3, KT/WS/CA/AK/BC round 2, CORE round 2 | 139,448 / 0 / 0 / 21 |
| `bb2f1f8a` | 10-05 | western round 4 + FMMAIN after MISTOE | 139,495 / 0 / 0 / 20 |
| `f0272193` | 10-05 | all 24 variants in the tiered suite + CORE round 3 (core at 0) | 139,553 / 0 / 0 / 19 |
| `d93375d5` | 10-05 | BC (→ 55), CS/LS/NE (→ 0), status/roadmap docs | 139,622 + 8 promoted improvements |
| `c231a155` | 10-06 | ON (→ 2), OC/OP round 1; no crash case in any variant | 140,340 / 0 / 1 stale test (fixed) |
| `810f78e7` | 10-06 | OC 955, OP 2,092 (ORGANON round) | 140,367 / 0 / 0 / 12 |
| `51a539b9` | 10-06 | western tail → 253, BC 8; all test files registered | 140,367 / 0 / 0 / 12 (+7 newly registered files pass) |
| `6a81e8ec` | 10-06 | OC/OP/CA → 0 (14 variants at 0) | 140,647 / 0 / 0 / 12 |
| `afe0f659` | 10-07 | eastern extension coverage, ORGANON TIMEINT>5, western round 3; BC, ON → 0 (16 variants at 0) | 141,846 / 0 / 0 / 43 |
| integ-1007a | 10-07 | eastern FIA sweep round 1 + NC/UT morts + all 36 kwcov OPEN entries closed; 67 allowlist caps tightened | 141,933 / 0 / 0 / 7 (3 test_west_tail expectations promoted to all-cells-exact) |
| `154edcfb` | 12-20 | integ-1109a: west-tail-4 (24/24 at 0, allowlist empty) + eastern FIA dig round 2 | 142,015 / 0 / 0 / 7 |
| integ-1220 | 12-20 | upstream FVS 5fa2d247 + NVEL 3d9780d reconcile, all goldens re-blessed from `FVS{v}_up`; FIA harness on the restored DB; fractional DG_MEASURE (autcor.f:21) | 142,084 / 0 / 0 / 7 (25 SN tolerance-branch cases + s3_density now strict) |
| oracle-guards | 12-20 | private-oracle crash guards narrowed to upstream's exact crash point (varmrt TEMSUM .EQ. 0, htdbh H-4.5 >= P2; FVS upstream-1220 9f4c056d, sn/ne/cs/ls/cr rebuilt, tiered goldens byte-identical); jl htdbh inverse no longer clamps the non-crash band; CS TEMSUM<0 fixture | 142,097 / 0 / 0 / 7 |
| (integ-1220b) | 12-20 | THINRDEN/THINRDSL, NC redwood + READCORD, eastern print_boundary | 142,594 / 0 / 0 / 7 |
| (integ-1220c) | 12-20 | NC crown floors, hist-9 + logf/expf, THIN* species, THINSDI stage, THINMIST/MISTPREF | 143,315 / 0 / 0 / 7 |
| (integ-1220d) | 12-20 | NC crown PTBAA + FW2, IE estab, keyword ports, UT/IE broken-top dub | 143,607 / 0 / 0 / 7 |
| (integ-1221a) | 12-21 | TT residuals (HHU/FINDAG/35000/BI-MC dub), HTG missing=0, TKILL H≥4.5, IF/THEN + event monitor + ORGANON ORIN, EM habtyp/merch/PV_REF, WC/CA redwood crown, zero-TPA crown, TreeId | 144,624 / 0 / 0 / 7 |
| (integ-1221b) | 12-21 | MGMTID, cuts.f trivial-remainder cut, esplt2 nonstockable IPTIDS, PV_REF fallback fixtures, UT TKILL fixture | 144,708 / 0 / 0 / 7 |
| (integ-1221c) | 12-21 | UT GLIM + PCTRED cap, HTGMULT west + MULTS scheduling, OC Region-5, ORGANON PREPARE/SITSET, AK region merch rules, FVS_Stats_* + FVS_Regen_Ingrow | 145,221 / 0 / 0 / 7 |
| (integ-1221d) | 12-21 | R9LOGS >20 logs ⇒ BdFt 0, PN/OP CCF floor, DB SITE_SPECIES without SITE_INDEX | 145,263 / 0 / 0 / 7 |
| (integ-1221e) | 12-21 | western MORTMULT/REG*MULT/READCORH, OC HTCON, BM SBB HTMAX, WC coefficients, CR dead crown, MISTABLE + ERRGRO | 145,808 / 0 / 0 / 7 |
| (integ-1221f) | 12-21 | spctrn XX default, CR TLAT/ELEV, LSTART crown raw HTG, ESTAB-only no compaction, cratet ONE LINE FIX | 145,905 / 0 / 0 / 7 |
| (integ-1221g) | 12-21 | LS FMCFIR + ITYPE, planted HTGR·CON + record reset, OLDTPA cut rows, REGCAL HTGR carry, one compaction rule, CS essprt crash patch | 145,954 / 0 / 0 / 7 |
| (integ-1221h) | 12-21 | varmrt IFIX-overflow crash guard (13 files), CI sprouting + DGSCOR cap, WS/IE/SO/BM/Climate residue | 146,088 / 0 / 0 / 7 |
| (integ-1222) | 12-22 | strict oracles (upstream + fvs-01..15, nvel-01..03, upstream flags) + west-resid3 + east-resid3; tiered ALL 0 | 146,152 / 0 / 0 / 7 (3 BC pins re-captured from FVSbc_strict) |
| (integ-1223) | 12-23 | COMPRS hooks FMCMPR/RDCMPR/BRCMPR/SVCMP, COMCUP order, CRWDTH, cycle-1 SIMFIRE (14 variants), ESCPRS establishment triggers, SVS snag fall | 161,267 / 0 / 0 / 7 |
| (integ-1223b) | 12-23 | SVS engine + fire path, cycle-1 thin seeds before CUTS, YARDLOSS dated activity, CR fire crown group 25 + snag BD, TALLY field 2/LTALLY/ESFLTR, DO-220 DG through TREDEL, RD regen WK1, FINDAG dub | 161,567 / 0 / 0 / 7 (YARDLOSS coverage test moved to the keyword) |

## Header notes of the status page, 2026-12-21 to 2026-12-25

_Last updated 2026-12-25 (master = `fields-1225`: the 2026-12-24/25 code integration described below. Before it, integ-1223c: Phase-4 code items — small-tree calibration (FVS27, CalibStats SM rows, CALBSTAT), OP calibration + RW LESTB, estb MATCH tally, IPVEC/LBIRTH COMMON carried across stands, FVS08 before FVS14, OC non-tripling fire-cycle MortPA = MAX(MORTS,FIRKIL) (fmkill.f:86), ORGOFF ported, ORGANON ORGVOLS/OSUCFVOL/OSUBFVOL, OP HTDBH through the shared pn/htdbh.f (gfortran libm), CUTS no longer books the THINRDEN boundary PREM twice into the FFE pools, OC/OP cycle-1 FVS_CutList DG from CRATET's DO-220 dub; measured on the integ-1223c tip: tiered ALL 0 cells, full suite 162,896 pass / 0 fail. Previous header: 2026-12-21 (master = integ-1221h: + varmrt.f IFIX-overflow live-crash guard (CS/LS, 13 files), CI/IE/SO/WS/BM/Climate sweep residue — on top of integ-1221g: + LS/ON FMCFIR crown fire, LS ITYPE fuel models, NE/CS/LS planted HTGR·CON, estab.f planted-record reset in SN/CS/LS/NE, cut-row start TPA from OLDTPA, REGCAL HTGR carry (NE/CS/LS), one compaction rule (no CUTS-entry compaction without a cut method); CS essprt.f EXP-overflow live crash patched (docs/patches) — on top of integ-1221f: + unmatched FIA species ⇒ spctrn.f 'XX' default (CA/OC 49, NC 11, else MAXSP); CR sitset.f TLAT/ELEV per model; LSTART CROWN reads the raw input HTG (cratet.f:522 before :578-585); ESTAB-only cycles skip the zero-PROB compaction (cuts.f:255-275); cratet.f ONE LINE FIX; on top of integ-1221e: + western MORTMULT (SPDECD species, [D1,D2) window, IESTAT factor, TT background-only), REGHMULT/REGDMULT in BM/CR/NC/OC/OP, READCORH in 12 western variants (HTCONS), OC EXP(HTCON), BM SBB FINDAG HTMAX, WC PP bark + SICHG coefficients, CR backdated dead-record crown, MISTABLE + keyword ERRGRO 4/29; on top of integ-1221d: + R9LOGS >20-log stems ⇒ board feet 0 (r9logs.f ERRFLG=12, incl. topwood under BFPFLG=1); PN/OP CCF 0.001 floor (pn/ccfcal.f:113); DB SITE_SPECIES applied without a SITE_INDEX (dbsstandin.f:780-818); on top of integ-1221c: + UT DGSCOR GLIM cap (ut/dgdriv.f:245) and REGENT PCTRED X≤300 (ut/regent.f:171) — every UT sweep divergence bit-exact; HTGMULT in 12 western variants + MULTS scheduling (base/mults.f, opexpn/opcycl); OC on Region-5 forests (R5CRWD crown, CA site curves, RW/GS growth, KODFOR=JFOR + FVS03, REGENT DIAM); ORGANON PREPARE edits + SITSET uneven-aged rule; AK volume merch rules by forest region (fvsvol.f IREGN=KODFOR/100); FVS_Stats_Stand/Species + FVS_Regen_Ingrow; on top of integ-1221b: + MGMTID keyword (initre.f:2588-2597), cuts.f:1529-1553 trivial-remainder cut, esplt2.f nonstockable-point IPTIDS for IE/EM/KT/CI AUTOES, UT/TT PV_REF-only habitat fixtures, UT TKILL fixture; on top of integ-1221a: + TT cottonwood HHU / FINDAG BAUTBA / MORTS 35000 cap / BI-MC dub (every TT sweep divergence bit-exact), GROWTH IHTG missing past height kept 0 (shared), vols.f TKILL H≥4.5 gate (10 western variants), keywords inside IF/THEN + SETPTHIN/PTGROUP + event-monitor variables + ORGANON ORIN + RunTitle, OC/OP BLM form class + OC R5 volume, EM habtyp default + EM aspen merch gate + EM PV_REF fallback, WC/CA redwood point crown, zero-TPA crown update (14 variants), TreeId BLANK=NULL; measured on `49432a52`: tiered ALL 0 cells, full `Pkg.test()` 144,624 pass / 0 fail / 0 error / 7 broken)._

## Phase 3 (done) — work list, kept for reference

Priority set by the user on 2026-10-05: **eastern variants first** (CS, LS, NE, ON). CS/LS/NE reached 0 the same day; ON is the remaining eastern item. Subagents (max two, Opus) run per the 2026-11-09 rule; the coordinator re-measures and reviews every branch before integration.

| Priority | Variants | Off / compared | What is known | Estimate |
|---|---|---|---|---|
| ✔ | CS, LS, NE | **0** / 1.28M | done 2026-10-05 (on integ-1006a; lands with its merge) | — |
| ✔ | ON | **0** / 358k | done 2026-10-07 together with the eastern keyword-coverage suites (0 OPEN entries) | — |
| ✔ | OC, OP | **0** / 193k, **0** / 173k | OC startup DG calibration (oc/dgdriv.f) never runs; OP FVS-native paths use Julia math where op/*.f call glibc expf/logf/powf | 3–5 days, in parallel |
| ✔ | Western tail (was UT 71, WS 53, SO 33, WC 9, EC 4, KT 3, AK 2, PN 1) | **0** / 6.0M | closed on `west-tail-4` 2026-11-09 (tiered ALL 0 in all 24 variants, allowlist empty) | — |
| ✔ | BC | **0** / 1.97M | post-fire down-wood carbon (+40% ten years after a burn) | <1 day |

Found outside the tiered fixtures during west-tail-4 (fixed with live-golden tests in test/unit/test_west_tail4.jl): FFE
harvested-wood-products carbon after a live cut (per-variant FAPROP, FMSVL2 FATE volume, fmcba ICHABT) — the tiered
regimes never cut live trees with CARBREDB on; OP redwood (FVS-native DGF/REGENT/crown, no RW in the OP fixtures); BC V2
LSTART crown dub (BC fixtures are V3). Both
items left open there are closed: BC V2 stands (test_bcv2sei) and OP RW regeneration and small-tree calibration (op_rwcal).

Shared items found during phase 3, owned by the western-tail round: FVS_Carbon `Total_Removed_Carbon` never written
(BIOREM(2) harvest terms); FLAMEADJ with FLMULT≠1 skipped the crown-fire path; SO activity-fuel consumption; EC/NC/WC
root-disease cycle-1 WK1; EM NOAUTOES+PLANT planted birth heights; remaining `NORMHT*0.01` sites.

## Timeline (history; the FIA sweeps below were stopped on 2026-12-23 and are replaced by the one certification sweep)

| | Estimate (2026-10-07; re-based 2026-12-20 below) |
|---|---|
| Phase 3 complete (western tail 176 cells) | 1–2 days |
| Eastern FIA re-sweep + digs | ~2.5–3 days at the current ~10,000 stands/hour/lane (lane C, LS+CS, is the long pole; it is split when lane B finishes) |
| Western FIA re-sweeps on the final engine, CORNER re-audit, final full suite | +1–2 days |
| **Certification** | **~4–6 days from 2026-10-07** |
| Phase 5 refactor | +1–2 weeks |

Re-based 2026-12-22: FIA sweeps ~39% of 2.10M stands. Eastern 42% (CS 75%, SN 44%, LS 36%, NE not started; recent batches
0 divergent) — about a day at ~8k stands/hour/lane. Western 34% (BM/CA/EC/NC/PN/TT/WC/UT complete; CI nearly; CR 20%; EM, AK,
IE, SO, WS not started) — restarted on the strict oracles after integ-1222. Then: extension-regime backfill for stretches
swept none-only, the CORNER re-audit, the final clean pass and full suite.

History of the estimate: ~2–3 weeks (2026-09-28, before the API outage), 1.5–2.5 weeks (2026-10-04 restart),
5–9 days (2026-10-05), 3–6 days (2026-10-06). The tiered work is almost done; the long pole is now the FIA
full-population sweep throughput (1.47M eastern stands on a shared machine) and the digs it turns up — round 1 found
five real eastern bugs plus the same two in NC/UT, none of which the tiered fixtures exercised.

## Earlier oracle sets

**Previous (integ-1220 .. integ-1221h):** `/workspace/.fvsup/oracles/FVS{v}_up`, all 24 variants built from FVS branch
`upstream-1220` (upstream main 5fa2d247 plus the local call-site patches below, re-applied) and NVEL efa131c
(3d9780d + the fia_rm guard + the r9clark ERRFLG 12 keep-cubic patch). Local crash guards must be no-ops wherever upstream does not crash: since 9f4c056d
(2026-12-20) the July `varmrt.f` guard is `IF(TEMSUM .EQ. 0.)` (it was `.LE.`, which skipped upstream's negative-TEMSUM
NPASS path — FIA CS 286469543489998) and the `htdbh.f` inverse clamps only when `H-4.5 >= P2`; the `.LE.` builds are
kept as `FVS<v>_up.le_guard`. `/workspace/.fvsup/oracles/control/FVS{v}_ctl`
rebuild the previous sources; every re-blessed value was first reproduced by the control build. Per-fixture provenance:
`test/fixtures/tiered/<v>/PROVENANCE.toml`, `test/fixtures/REBLESS_2026-12-20.toml`. The sections below describe the
previous oracle set, which `FIA_ORACLE_SET=old` still selects in the FIA harness.

The CS/LS/NE/SN goldens are reproduced byte-for-byte by a stock-flag (-O0) rebuild of the current buildDir sources
(`/workspace/.{cs,ls,ne,sn}work/tiered/FVS*_tiered`, audit §9). The CS/LS "oracle object skew" corners were a jl defect:
the buildDir objects had been hand-recompiled with optimisation in July, folding `X**2.0` to `X*X`; jl now follows the
stock build (powf).

Shared live oracles: `/workspace/.{v}work/FVS{v}_g16` (gfortran-16 rebuilds of each variant's buildDir; CR
`FVScr_clean`, KT `FVSkt_clean`). Private relinks used for goldens where the shared binary crashes — each is the shared
build's objects plus a call-site patch, documented in `/workspace/ORACLE_SOURCE_AUDIT_2026-09-19.md`:

| Oracle | Patch | Audit § |
|---|---|---|
| `/workspace/.bcwork/dbfix/FVSbc_dbfix` | DBSTREESIN 34-argument call (every DB tree read segfaulted); CFTOPK SCF argument (FFE/top-kill SIGFPE) | 7 |
| `/workspace/.ocwork/tiered/FVSoc_tiered`, `/workspace/.opwork/tiered/FVSop_tiered` | ORGANON mortality underflow trap after heavy thins | 8 |
| `/workspace/.onwork/tiered/FVSon_tiered` | FMSVL2 / CFTOPK argument lists (SIGSEGV, garbage top-kill volume) | 8 |
| `/workspace/.{cs,ls,ne,sn}work/tiered/FVS*_tiered` | none — stock-flag rebuild of current sources (verification only) | 9 |

Shared oracle binaries and buildDir sources are never modified without explicit approval.
