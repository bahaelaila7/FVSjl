# Change log

The version number follows the [roadmap](docs/status/ROADMAP.md): 0.4 is phase 4, the complete port that the certification sweep
runs on. Faults found by the sweep are corrected in 0.4.2, 0.4.4 and so on.

## 0.4.3

FVSjl 0.4.3 corrects the web app. The update is recommended for all users of the web app and of the container, because it also closes two gaps in the question that the app asks before a keyword file starts a program.

The simulation itself is unchanged: runs from the command line, from Julia and through the shared library give the same results as version 0.4.2. In the web app, results can differ where one of the corrections below applies. The corrections found by the trials of the final sweep will follow in version 0.4.4.

### Security

- Keyword files can start programs and open files, and the app asks before it runs such a file. Some of these lines were not noticed, for example behind a comment that contains the word “If”, and the consent was saved with the project, so that a person who opened the project was not asked. Both are corrected. With version 0.4.2 or earlier, run only keyword files and saved projects from sources you trust.

### Corrections in the web app

- **Map of the stands.** The map showed only the first table of the project. FIA stands that were added to a project with other stands did not appear. It now shows the stands of the list, with county boundaries and zoom.
- **Stands of FIA databases** can be marked together, removed from the project and found with the search. Their species, which are stored as FIA numbers, now have names and colors.
- **Plans for stands that were measured in different years** showed no charts. The stands now first grow to the latest of these years.
- **Trees by size** added up all stands of a plan although the unit is trees per acre. It now shows their mean.
- **Results are calculated again when the data of a stand change.** Before, the results of the earlier data remained without a notice.
- **Links in the help pages** that led to missing pages.
- **Thinnings limited by species or size.** With some settings the keyword line was longer than FVS reads, and nothing was cut. The line is now continued on the next one.
- **British Columbia and Ontario.** Stand density index and relative density are entered per hectare, as in the results. The first look at a stand uses metric units. Costs and income, which FVS does not offer there, are no longer shown.
- **Weights.** A weight entered in a plan was ignored if the stand had one of its own.
- **“Left alone”** kept earlier results if a stand was changed during a run.
- **Import.** Databases with single plots (`FVS_PlotInit`) can be added. Trees are no longer doubled when a stand is imported again, “Replace all” removes all earlier stands, FIA numbers in Excel files are read as names, and text files in UTF-16 are recognized. A zip file with a keyword file and its trees is read as such.
- **Names.** Plans follow when a stand is renamed. Rows without a name and names that occur twice are reported.
- **Long runs** no longer block the app while a tree file is imported. Two browser windows can work on two projects.
- **A damaged project** no longer prevents the app from starting.

### Known limitation

- **British Columbia and Ontario:** treatments that are carried out only under a condition, and thinnings by a share of the stand, have no effect. The cause is an error in FVS that FVSjl reproduces in this version. It will be corrected in 0.4.4.

### Updating

- Installation from source: `fvsjl update`
- Container: `docker pull ghcr.io/bahaelaila7/fvsjl:0.4.3`

## 0.4.2

FVSjl 0.4.2 is a maintenance release with improved agreement with FVS, support for FVS restart files, eleven new tutorials, and the complete documentation in the web app. It is recommended for all users.

Before this release, 2,400 stands with random combinations of keywords, reports and extensions were run in all 24 variants and compared with FVS in every output file. The differences traced to FVSjl are corrected in this version, and the corrections were checked on 57 selected stands. The complete comparison will be repeated for the final certification of the variants, which is still in progress ([status](docs/status/CERTIFICATION_STATUS.md)).

A further trial with 2,491 other combinations is being evaluated. 2,288 (92%) are equal to FVS in every output file; 148 differ or stop only in FVSjl, and the others stop in FVS itself. These combinations are deliberately unusual. The corrections will follow in version 0.4.4.

Version 0.4.1 was not published; its changes are included here.

### New features

- **Restart files.** FVSjl reads the restart files of the Fortran program and writes them with `--stopformat=fvs` ([restart files](docs/guide/RESTART_FILES.md)).
- **FIA databases in the web app.** Stands of a large FIA database can be selected on a map or in a list. The database is read in place and is never modified. `fvsjl app --files DIR`, or the folder `/files` of the container, makes local files available without an upload.
- **Documentation in the web app.** Help contains all pages of the documentation. The container image also provides them as a searchable website at `/docs/`.
- **Simpler installation.** A Fortran compiler is no longer required.
- **Windows.** Every release is tested on Windows as well as Linux. macOS has not been tested. On Windows and macOS the last digits of results can differ from those of FVS ([numerical differences](docs/design/DIVERGENCES.md)).
- **All variants prepared.** The container image contains the compiled models of all 24 variants and has a size of 694 MB ([what it consists of](docs/guide/DOCKER.md#size)). Future releases are planned to be smaller. In an installation from source, each variant is now stored separately: `fvsjl variants` adds a variant without compiling the others again and requires
  3 GB of memory per variant (`fvsjl variants ALL` for all).
- **Smaller shared libraries.** The library with four variants compiled in advance has a size of 424 MB, including the Julia runtime; before, with two variants, one of its files alone had 640 MB. Each further variant adds about 10 MB. The functions are the same.
- **Faster first runs.** A run with a new combination of output tables no longer waits for the compilation of the simulation cycle (about 17 seconds). A stand of a prepared variant starts in one to two seconds.
- **Faster database output.** Runs that write many tables are up to nine times faster.

### Changes that can affect results

The previous version differed from FVS in the following cases; results can change accordingly.

- **Growth:** height growth of young trees in TT, UT and EM (last digit); diameter growth limits of small trees with `TREESZCP` in CR and in the first cycle of OP; tree ages in OC on the forests of region 5; `COMPRESS` in the first cycle in CI; crown calibration and crown competition factor of ORGANON in OC and OP.
- **Regeneration:** a tally more than 20 years after its disturbance adds no trees; planted heights in WC and PN after a clearcut with sprouts; random numbers of a second tally after `SETSITE` has changed the habitat type; habitat group of the plant association reference code in KT; stocking probability of species without trees.
- **Thinning and salvage:** thinning after `SETPTHIN`; `THINRDSL` with a SILVAH forest type after another thinning; `SALVAGE` and `SALVSP` are applied in the order given.
- **Fire and fuels:** fuel models after a complete removal of the trees, after a weak fire and directly after a fire with `FIRECALC`; oak-brush fuel models in UT, CR and TT; starting fuels of NE stands without trees; `TOPKILL` and `FERTILIZ` after a fire; sprouts after a pile burn and a wildfire in one cycle; snags from `SNAGINIT` in the year of a fire; potential fire report in the year of a fire.
- **Root disease:** snags of trees killed by the disease, crowns of new trees after a fire, and spore centers when cycles differ in length or centers exceed their number.
- **Carbon and volume:** harvested carbon with the Jenkins method and with alternative `VOLUME` methods; merchantable carbon in KT on the Colville forest; snag volumes in OP (red alder, Siuslaw) and KT (Colville); logs over 75 inches in region 4; trees with a stump higher than breast height.
- **Cover, mistletoe and structure:** crown shapes of `COVER` in AK, CA and OC; `CWEQN` with widths over 99.9 feet, and in metric units in BC and ON; several mistletoe damage codes on one tree; the structure class of the last report year and of stands with small height gaps.
- **Run control:** `RANNSEED` applies to all following stands of a run; the 40th cycle has 10 years in SN, NC, OC and OP; `NOTREES`, `CRNMULT` and the measurement periods of BC and ON follow FVS; the event monitor evaluates very long expressions as FVS does.

### Stability

- Ctrl-C ends the web app, and `docker stop` its container, also while a page is open in the browser.
- `fvsjl export` uses the variant that the database gives for each stand (previously SN for all), writes long coordinates correctly and accepts long lists of stands. Stands without growth measurement periods in the database no longer stop it.
- A misspelled section in a YAML stand file stops the run with an error; previously it was ignored.
- Runs no longer stop or continue indefinitely in these cases: 40 cycles; an output database that cannot be opened or written; a `VOLUME` stump height above a broken top; `SERLCORR` values without a solution; ON stands with trees up to 150 inches or with very low stocking; root disease with more spore centers than disease centers.
- `COVER`, `CLIMATE` or another extension that a variant does not include no longer invalidates the keywords of a later `MISTOE` block (BC, AK).

### Reports, tables and stand pictures

- `FVS_ATRTList`, `FVS_CalibStats`, `FVS_Hrv_Carbon`, `FVS_InvReference` and `FVS_Regen_Ingrow` are written under the same conditions and with the same content as in FVS. Sprout and statistics tables use the codes of `SPCODES`.
- The text report follows FVS in the order of the activity summary, the display of rejected cards, warnings, blank lines and values that exceed their field. A run that ends early leaves the same work files.
- Stand pictures follow FVS after fires, cuts with root disease, `COMPRESS` and added seedlings, and for stands without trees.

### Documentation

- **Eleven new tutorials.** Four present [landscape runs](docs/guide/tutorials/11-landscape-harvest.md): a shared harvest target, limits for contiguous clear cuts, alternative treatments of a stand and the spread of a pine beetle outbreak. The others cover the [web app](docs/guide/tutorials/06-web-app.md), [your own inventory](docs/guide/tutorials/07-own-inventory.md), [economics](docs/guide/tutorials/08-economics.md), [climate change](docs/guide/tutorials/09-climate.md), [root disease](docs/guide/tutorials/10-root-disease.md), [FIA stands](docs/guide/tutorials/17-fia-stands.md) and [FVSjl for FVS users](docs/guide/tutorials/19-fvs-users.md).
- The [library guide](docs/guide/LIBRARY.md#python) describes the use from Python, with a small module that also works with the Fortran library.
- Code blocks show their language.
- All pages have been revised. Installation steps for Windows were added.
- 52 stands of the comparison are now part of the test suite. Faults found in FVS during this work are described in [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

### Updating

- Installation from source: `fvsjl update`
- Container: `docker pull ghcr.io/bahaelaila7/fvsjl:0.4.2`

## 0.4.1

Not published separately. Its changes are included in 0.4.2.

## 0.4.0

The first release.

- All 24 geographic variants of FVS and all extensions of its source tree, except the Acadian variant (ACD), which was left out by choice.
- Input: keyword files and tree files of FVS, the same in readable form (YAML, CSV), and SQLite databases, FIA data included.
- Output: the summary (`.sum`), the database tables, the main text report (`.out`), tree lists, stand pictures, and the text of the `DEBUG` keyword.
- A web app (`fvsjl app`): plan what happens to a stand and see pictures, numbers and charts next to the same stand left alone.
- A container image with the app and the command, `ghcr.io/bahaelaila7/fvsjl`.
- `./install.sh` and one command, `fvsjl`, to run stands, draw pictures, convert files and store compiled variants.
- The command line of FVS with stop points and restart, and shared libraries with the names of FVS's own routines.
- Landscape runs (Parallel Processing Extension) and the insect and disease models, which current FVS programs no longer contain.
- 24 variants, 2,488 test cases and 12.5 million values compared with programs built from the Fortran source, without a difference.
- Known limits: [CERTIFICATION_STATUS.md](docs/status/CERTIFICATION_STATUS.md), "What is not covered". Faults found in FVS, and what FVSjl does about each: [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

No variant is certified yet: the final sweep of the FIA stands runs on this version.
