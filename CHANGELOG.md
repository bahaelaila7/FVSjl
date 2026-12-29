# Change log

The version number follows the [roadmap](docs/status/ROADMAP.md): 0.4 is phase 4, the complete port that the certification sweep
runs on. Faults that the sweep finds are fixed in 0.4.1, 0.4.2 and so on.

## Unreleased

- Runs that write many database tables are up to nine times faster: the rows of a table are written to the disk together and not one by one. The tables are the same.
- When the output database cannot be used (the file is no database, or its folder is read-only), the run goes on without tables, as in FVS, and no longer stops with an error.
- A run of 40 cycles, the largest number, no longer stops with an error at its end.
- SN, NC, OC and OP: the 40th cycle has 10 years, as in FVS, unless `TIMEINT` says otherwise.
- `FVS_Hrv_Carbon` is written only with `CARBREDB`, and `FVS_CalibStats` not for a stand without trees.
- Potential fire report: a fuel model whose weight is zero is no longer listed.
- Root disease with more spore centers than centers, and stand pictures after trees were removed from the list: no more reading outside of memory.
- Root disease in the western variants: spore centers of the stumps of later years are kept or dropped as in FVS.
- `COVER`, `CLIMATE` or another extension that a variant does not have no longer makes the keywords of a later `MISTOE` block unknown (BC, AK).
- BC: the location code is 0 in `FVS_InvReference` and for the event monitor, as in FVS.
- ON: trees with a negative number under a root in the volume equation no longer stop the run.
- `FVS_ATRTList` is made also when no tree is left after a treatment. The rows of `FVS_CalibStats` come in the order of FVS when the inventory has dead trees.
- Volume of trees with a stump higher than breast height, and expressions with more than 399 variables: as in FVS.
- Stand pictures: a fire in a stand without a canopy is drawn as the fire type calculated before it; a pile burn in the year of a fire no longer changes which trees the fire kills in the picture.
- BC and ON: the measurement periods of growth and mortality are read from the database as whole years.
- Mistletoe damage codes: of several codes on a tree, the last one counts; BC knows only its own codes.
- `NOTREES` turns off the comparison of regeneration with the inventory also when trees are read all the same.
- KT: the merchantable carbon of live trees on the Colville forest follows the rules of region 6; regeneration uses the habitat group of the plant association reference code.
- The first stand picture of a stand without trees, the structure class of stands with small height gaps, and the stocking probability of species without trees: as in FVS.
- A fire in a cycle of one year: the main report and the tables follow the normal order of FVS.
- BC and ON: `CWEQN` works in centimetres and metres.
- Stand pictures: no more writing outside of memory when seedlings are added, and trees removed after a cut in a stand with root disease no longer stay in the picture.
- ON: the mortality of a stand that is dying out ends as in FVS when a rounding gives the root of a negative number.
- `IF` with an expression that does not compile, after a `COMPUTE` function with more than 99 arguments: the event is evaluated as in FVS.
- CR: `TREESZCP` also limits the diameter growth of small trees, and the fuel model of an oak stand uses the same tree heights as FVS.
- OC: the ages of the inventory trees on the forests of region 5 use the site curves and the age limit of that region.
- A stand with dead trees only: their percentile in the tree list is 0 in the eastern variants too.
- `FVS_Regen_Ingrow` is made only when there is ingrowth, and the mean height of sprouts is 0 when none came up.
- The text output is closer to FVS: the order of the activities in the activity summary (fuel activities at the start of the pictures, `BORATE`, `SPECRVN`, `SPECCST`, `STRTECON`, `COVER`, `CRNMULT`), blank lines between keywords, the place of the `SHRUBS` warning and of the soil heating report, the values shown for a rejected `THINDBH`, `THINHT`, `BAIMULT`, `VOLUME` or `SETSITE` card, `HABGROUP` in variants without the full establishment model, and `DEFULMOD` for a fuel model that is not in the variant's table.
- A management id with an apostrophe keeps it when the database was opened before the `MGMTID` card, and stand pictures without a stand name have FVS's title.
- A stand cut off by `STOP` before `PROCESS` leaves its row in `FVS_Cases`, as in FVS, and the empty work files `_RegenRpt.txt` and `_genrpt.txt`; `_genrpt.txt` also stays, with the tables, after a run with the fire extension in which no report was asked for.
- `NOTREES` with tree data in the database no longer gives the warning FVS09.
- `SNAGINIT` in a year with a fire: the snags come after that year's reports, as in FVS.
- `CARBCALC` with the Jenkins method also applies to the harvested products.
- `CRNMULT` for the inventory crowns only: the multiplier stays in force for a species without trees in the inventory, as in FVS.
- Snag volumes: red alder on the Siuslaw in OP, and other species on the Colville in KT.
- SO: with stand pictures, the crowns of the inventory's dead trees are counted from the first year.
- The potential fire report uses the stand density from before a fire of the same year, LS takes the season of the potential fire, and the crown fire test uses the heat content of FVS when the first fuel model is 106.
- `RANNSEED` also holds for the stands that follow in the same run, as in FVS.
- `SALVAGE` and `SALVSP` cards of one cycle work in the order given: a `SALVSP` no longer changes the salvage that stands before it.
- Mean annual increment after a `RESETAGE` to 0 in the last cycle: as in FVS.
- OP: the limit on the diameter growth of the first cycle, and the last digit of the potential height growth of ORGANON's trees.
- EM, BM and SO: the warning about a site species that the yield table does not know is printed.
- Stand pictures: a tree that dies in the cycle of a fire that scorched it is drawn as a snag without a crown.
- Structure report: diameters over 999.9 are printed as `*****`.
- The activity summary lists `FUELFOTO`, `SNAGOUT`, `SALVAGE` and `SALVSP` in the order in which FVS carries them out.
- FVS restart files can be read; `--stopformat=fvs` writes them ([restart files](docs/guide/RESTART_FILES.md)).
- Volume: runs with a `VOLUME` stump height above a broken top, and calibrations without a solution, no longer continue indefinitely. The cubic volume of logs over 75 inches (region 4) is calculated.
- ON: trees up to 150 inches in diameter are supported.
- Fire: the fuel model after all trees are cut, after a weak fire and directly after a fire with `FIRECALC` follows FVS; the oak-brush fuel models of UT, CR and TT use the correct live crown; `TOPKILL` and `FERTILIZ` after a fire are handled as in FVS; a pile burn and a wildfire in one cycle produce the correct number of sprouts; the starting fuels of an NE stand without trees are correct.
- Root disease: snags of trees that the disease removes are recorded, crowns of new trees after a fire are correct, and spore centers follow FVS when cycles differ in length.
- Thinning after `SETPTHIN`, and `THINRDSL` with a SILVAH forest type after another thinning, follow FVS.
- Regeneration: a tally more than 20 years after its disturbance adds no trees, as in FVS; planted heights in WC and PN after a clearcut with sprouts are correct; the random numbers of a second tally follow a habitat type that `SETSITE` has changed; sprout and statistics tables use the codes of `SPCODES`.
- `COMPRESS` in the first cycle in CI, and woody debris in stand pictures after `COMPRESS`, follow FVS.
- OC and OP: snag counts, the crown calibration and the crown competition factor of ORGANON agree with FVS to the last digit.
- `COVER`: the crown shapes of species in AK, CA and OC. `CWEQN` supports crown widths over 99.9 feet.
- Salvaged carbon with alternative `VOLUME` methods agrees with FVS.
- The structure class of the last report year uses the maximum density of the last cycle, as in FVS.
- Height growth of young trees in TT, UT and EM, and the sum of residual trees in `SPMCDBH`, agree with FVS to the last digit.
- A run that the fire extension stops leaves its report scratch file with the same content as FVS.
- The documentation has been revised throughout.
- The web app contains the complete documentation: every page under Help, and in the container image also as a searchable website at `/docs/`.
- Version 0.4.1 was not released separately; its changes are part of the next release.

## 0.4.1

Contains everything of 0.4.0, below, and:

- In the app, stands of a large FIA database are chosen on a map or in a list; the database is read where it is and never changed.
- `fvsjl app --files DIR` and the folder `/files` of the container: the app reads your files from there, without an upload.
- No Fortran compiler is needed. On macOS and Windows, not tried yet, last digits can differ from FVS ([why](docs/design/DIVERGENCES.md)).
- A short test for Linux, macOS and Windows, and releases made by GitHub when a version is tagged.
- The tests of 5-year cycles, of sprouts after a cut in Ontario and of root disease in stumps now compare every row with FVS. The results themselves did not change.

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
