# FVSjl — certification status

_Last updated 2027-01-02. Method: [DOCTRINE.md](../design/DOCTRINE.md). What is left to do: [ROADMAP.md](ROADMAP.md). What each merge
changed: [INTEGRATION_HISTORY.md](INTEGRATION_HISTORY.md)._

**In short.** All 24 variants are ported and equal FVS in every compared cell of the test fixtures: the official programs, or FVS with the corrections of [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) where FVSjl departs from them. The main text report
(`.out`) and the DEBUG trace are ported and compared as well. The full test suite passed on 2027-01-02 on the code of version 0.4.4 (@@K@@ checks in @@F@@ test files,
with the tiered suite of all variants). No variant is certified yet: one last sweep of the FIA (Forest Inventory and Analysis) stands comes first.

## What "certified" means here

A variant is certified when all of these hold on the exact master commit:

1. The **tiered suite** (`test/integration/test_tiered.jl`, [test/harness/tiered/README.md](../../test/harness/tiered/README.md))
   reports no unexplained cell. A cell is one value of the `.sum` file or of a database table that live FVS writes. It must
   equal the live Fortran result at print precision. An exception needs an entry in
   `test/fixtures/tiered/KNOWN_RESIDUALS.toml` with a measured cause; that list is empty today.
2. The main text report (`.out`) equals live FVS as well, apart from dates, times and program version.
3. The full test suite passes.
4. The final certification sweep of the FIA stands has run on that code, and everything it found is fixed or explained.

## Tiered suite

Each variant has 10 to 12 stands, chosen to cover different conditions: FIA stands where the variant has them, FVS's own test
databases for BC, and converted stands of a neighbouring variant for OC, OP and ON. Each stand runs under 6 to 11 management
regimes, depending on what the variant's FVS build supports: none, thinning, salvage, planting (two date forms), fire,
mistletoe, climate, root disease, economics, cover.

| Group | Variant | Cases | Cells compared | Off |
|---|---|---:|---:|---:|
| Core | SN | 132 | 477,325 | 0 |
|  | IE | 132 | 973,335 | 0 |
|  | EM | 132 | 691,765 | 0 |
|  | BM | 132 | 282,533 | 0 |
| Western | TT | 110 | 511,298 | 0 |
|  | NC | 110 | 246,190 | 0 |
|  | PN | 110 | 512,717 | 0 |
|  | EC | 110 | 317,011 | 0 |
|  | WC | 110 | 344,705 | 0 |
|  | SO | 110 | 822,676 | 0 |
|  | UT | 110 | 519,846 | 0 |
|  | KT | 110 | 666,024 | 0 |
|  | CR | 110 | 434,692 | 0 |
|  | CI | 110 | 215,438 | 0 |
|  | AK | 90 | 432,626 | 0 |
|  | CA | 100 | 438,543 | 0 |
|  | WS | 110 | 564,129 | 0 |
| Eastern | NE | 70 | 468,152 | 0 |
|  | LS | 70 | 396,974 | 0 |
|  | CS | 70 | 433,318 | 0 |
|  | ON | 60 | 360,871 | 0 |
| ORGANON | OC | 100 | 197,298 | 0 |
|  | OP | 100 | 176,464 | 0 |
| Canada | BC | 90 | 2,000,617 | 0 |
| **All** | **24** | **2,488** | **12,484,547** | **0** |

The last complete run, on 2026-12-31, had 0 differences in all 2,488 cases.

## Known open items (2026-12-31)

**The main text report (`.out`).** FVS prints a long report beside its data files: the echo of the keywords, the calibration factors, the
activity log, the distribution of trees and volume by diameter, sample trees and the tables of the extensions. FVSjl writes it with
`run_keyfile(…; output = :mainout)`. `test/integration/test_report.jl` compares 423 reports with live FVS line by line; only dates, times and
the program version are masked.

**The command line.** FVSjl can be started with FVS's arguments and has its stop points and restart ([COMMAND_LINE.md](../guide/COMMAND_LINE.md)). `test/integration/test_cmdline.jl` compares
6 runs, 28 stops with restart and 29 command lines with live FVS in IE, SN, CS and BC. A stopped and restarted run gives what the run without a stop gives. FVS itself loses part of its state there
(listed in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md)). FVSjl also reads and writes the restart files of the Fortran program ([RESTART_FILES.md](../guide/RESTART_FILES.md)); `test/integration/test_restart_fvs.jl`
compares both directions with live FVS.

**The API and the shared libraries.** The routines of `base/apisubs.f`, `base/cmdline.f` and `dbsqlite/dbstables.f` exist as Julia functions and in shared libraries with
the Fortran names ([LIBRARY.md](../guide/LIBRARY.md)). `test/integration/test_api.jl` compares 11 scripts each in IE, SN, CS and BC with the Fortran libraries: every attribute at every
stop point, and runs in which trees, species values, event monitor variables and activities are changed. rFVS itself has not been run, because R was not available.

**Scripts that change trees during a run (2026-12-31).** 164 scripts with random calls to the library (stop points, changed, added and removed trees, activities, event monitor values), in all variants, were compared with
shared libraries built from the corrected FVS, and 25 further scripts: of the 189, 183 are equal, 3 differ, and in 3 the FVS library stops. The 3 differences are listed under
[Known differences](../testing/FINAL_SWEEP.md#known-differences); [another table](../testing/FINAL_SWEEP.md#the-16-open-cases-of-the-trials) has the cases that were open at the end of the trials, and which program had the fault.

**Every code item is ported (135 of 135, 2026-12-29).** That includes what the project owner added since 2026-12-27: the blister rust text files, landscape runs, red alder
plantations, leftover sawlog volumes, repaired insect models, the text of the DEBUG keyword, the command line with stop points and restart, the shared libraries, and
repairs where live FVS has no defined answer. [TEST_MAP.md](../testing/TEST_MAP.md) names the test of each.

**Pilot of the final sweep (2026-12-29).** 2,400 stands, 100 in each variant, were run with random mixes of keywords, reports, fire and the extensions, and compared with FVS in every output file. Every difference has
been traced: the faults of FVSjl are repaired, and the remaining differences are values that FVS never sets, or faults of FVS (listed in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md)). 52 of the stands are now a permanent test
(`test/integration/test_pilot_cases.jl`). All 2,400 have not yet been repeated on the final code.

**Trial of the final sweep (2026-12-30, extended and repeated 2027-01-02).** @@N@@ runs with new random combinations of stands, keywords, reports and extensions, in all variants, compared in every output file. All of them were run on the final code of 0.4.4.
4,291 are the first trial. The others put more into one run: several stands one after the other, two and more extensions in one stand, the insect models, all zones of British Columbia, blister rust together with root disease, and the stands of BC and ON in metric units.

| Result | Runs |
|---|---:|
| Equal to the official FVS programs | @@L@@ |
| Equal to FVS with the corrections of [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) | @@R@@ |
| FVS stops, FVSjl does not | @@S@@ |
| Both stop | @@B@@ |
| No program of FVS can run the input as it is meant | @@C@@ |
| Different | @@D@@ |

In @@U@@ of the equal runs the stand has no living trees or is not projected, so that they say little about growth.

Of the 1,516 combined runs that were added last, 1,447 were equal at once. The others led to corrections, most of them in FVSjl, and are equal now. The largest was the order of two models: in a stand with blister rust and root disease FVSjl let the root disease act
first, which changed 21 of 41 test runs.

More runs than before are equal only to the corrected FVS, because 0.4.4 corrects more faults of FVS, among them the height of snags with broken tops and values that FVS keeps from one stand of a run to the next.
The first trial, with version 0.4.2 on 2,491 stands, had 148 runs that differed or stopped only in FVSjl.

One known fault that a normal run can meet remains, in FVS and in FVSjl: the diameter of stump sprouts close to the greatest height of their height curve. It needs a decision of the FVS developers on the right equation. This fault and all other known differences are under
[Known differences](../testing/FINAL_SWEEP.md#known-differences). What is left out, and what could not be compared with a reference program, is listed under
"What is not covered".

Closed on 2026-12-27: the faults found through [fvs-modern](https://github.com/advanced-forestry-systems/fvs-modern) (credited one by one in
[FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md)), the DBH cap and MORTMSB in every variant; USECFIM / CFIMCALC in BC and ON (fire/cfim.jl; all output tables of the test cases equal a private build with a fixed random
seed, stock seeds from the clock; the text reports too); several SIMFIREs in one run; FUELMODL and DEFULMOD records; top-killed trees (TOPKILL, HTGSTOP) keep the reduced crown in every variant and the permanent-kill test uses the variant's
own bark ratio; the species field of every keyword follows spdecd.f, species groups included; ECON prices by species group; FIAVBC with several stands in one
run; the SO fire model's first year. Live cases for these are in test/fixtures/kwmethods and test/fixtures/fiavbc.

Closed since 2026-12-25: GROWTH measurement periods with inventory dead (all variants), a tree file whose last record is rejected, the insect
models, blister rust in IE and CR, and the LS planting stand that stops live (the underflow already described under VARMRT in FVS_SOURCE_BUGS.md; FVSjl equals the
traps-off run).

**Insect models.** The stock builds do not link them. FVSjl runs the Douglas-fir beetle, the mountain pine beetle, the budworm, the tussock moth and
blister rust in every variant that has a host tree of the model. Where FVS has no host table for the variant, it is made of those of other variants (`data/insect_hosts.csv`). The tussock moth, POPDYN, GENDEFOL and SETPRBIO follow a repaired FVS (`docs/patches/insects_*.patch`),
because the FVS code has faults. The westwide pine beetle (BMIN) runs in landscapes, and in an ordinary run as a landscape of one stand. Reasons and validation:
[FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "Insect models".

Also closed on 2026-12-27: the text reports of the blister rust model (BROUT, BRTLST, BRCLST, CANFMT); ORGANON volumes for red alder plantations
(model type 4); sawlog volume left over from a FIAVBC stand in a western run; the root disease input summary in the main report; and values
FVS keeps between routines that FVSjl had recomputed (stand density after a fire, relative density after CUTS drops empty records, the cut code
of a reused record slot, the fire model after an insect model in the same cycle). Cases: test/fixtures/whole_runs.

## What is not covered

- **ACD (Acadian).** A separate variant in the FVS source tree. Out of scope by decision of the project owner.
- **Insect and rust models without a host tree**: a model block gives FVS11, as in live, in a variant that grows none of its hosts (the Douglas-fir beetle in SN, for example). The table is in
  [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "Insect models". In the variants for which FVS never had the model, FVSjl agrees with a private build that has the same host tables; nobody has fitted the models there.
- **Ported, but without a reference program to compare with:** landscape runs (PPE, several stands together) in metric units, and their pine beetle outside BM
  ([PPE_PORT.md](../design/PPE_PORT.md)).
- **DEBUG lines about storage positions:** 20 lines of the landscape trace give places in FVS's scratch files, which FVSjl does not have. Left out by decision of the project owner.

Where live FVS has no defined answer, FVSjl gives that of a repaired build: the JB2 and Honer maple volume equations, BC trees of more than 50 logs, and the insect
models. These are compared with private builds, not with a released program; each has a line "Divergence from stock FVS" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

## Where FVSjl differs from stock FVS

FVSjl gives the results of live FVS, with two exceptions. Where live crashes, never ends, or reads a variable that was never set, FVSjl completes the run. Where a fault of FVS is proven, FVSjl has the corrected
result (208 corrections, each with a patch for FVS; the list is test/harness/sweep/reference/patches.txt). Each such place has a "Divergence from stock FVS" line in
[FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md). Behavior whose intention is not clear is that of FVS.

## Oracles

The reference programs ("oracles") are the FVS Fortran programs, one per variant: `/workspace/.fvsup/oracles/FVS<v>_up`. They
are built from upstream FVS main `5fa2d247` and the volume library NVEL `3d9780de` (heads of December 2026) with the upstream
compiler flags and only the patches that are needed:

- `fvs-01` to `fvs-15` and `nvel-01` to `nvel-03`: crashes, variables read before they are set, and the interface and
  source-list faults of BC and ON;
- since 2026-12-25 the corrected mortality search (`fvs-02`, reported by Dr. Aaron Weiskittel, University of Maine) and the root
  disease radius guard (`fvs-21`).

The build script is `/workspace/.fvsup/tmp/strict/build_strict.sh`. Faults found later are patched only in private builds; the
patches are in [patches/](../patches/) and the bug file names each build. Patch files named `unapplied_*` are not in the shared programs.

Some test cases stop the shared oracle on a floating-point trap although its result is usable. Those references come from the
same program with the traps switched off; each `make_goldens.py` lists them by name (`NOTRAP`).

The `PROVENANCE.toml` files of the tiered fixtures name the build of 2026-12-20 that wrote the references. The later builds
were checked to give the same results on all tiered cases, except for intended changes in BC. Older oracle sets are described in
[INTEGRATION_HISTORY.md](INTEGRATION_HISTORY.md). Shared oracle programs are never changed without the project owner's approval.
