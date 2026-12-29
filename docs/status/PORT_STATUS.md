# FVSjl — port status

_Last checked against the code on 2026-12-29._

This file says what is ported, per variant and per extension, and what is not. Two other files change more often:
[CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) has the test results, [ROADMAP.md](ROADMAP.md) has the work left. The rules
for calling something "ported" are in [DOCTRINE.md](../design/DOCTRINE.md).

FVSjl is a Julia version of the Forest Vegetation Simulator (FVS) of the USDA Forest Service. It reads the same keyword files
(`.key`) and tree files (`.tre`) and writes the same summary (`.sum`) and SQLite tables. The aim is the same printed values as
the Fortran program. "Live FVS" below means the Fortran program built from the current upstream source; it is the reference
("oracle") for all checks.

## In short

- All 24 variants are ported: growth, mortality, volume, regeneration, thinning.
- All extensions of the current FVS source are ported; limits that are FVS's own are listed under [Known gaps](#known-gaps).
- In the tiered suite all 24 variants equal live FVS in every compared cell (2,488 cases, last complete run 2026-12-25).
- FVS's main text report (`.out`) is written by `run_keyfile(…; output = :mainout)` and compared line by line with live FVS
  (`test/integration/test_report.jl`, 423 cases). It is part of the certification.
- The text files of TREELIST, CUTLIST and ATRTLIST (`.trl`), FVSSTAND (`.fst`) and SNAGOUT (`.sng`) are written with it
  (`test/integration/test_tree_lists.jl`, 57 key files over the 24 variants and four landscape runs; `test_snag_list.jl`, 7).
- No variant is certified yet. The merge to master, the full test suite on the final code and one FIA (Forest
  Inventory and Analysis) sweep come first; the order is in [ROADMAP.md](ROADMAP.md).

## How a port is checked

| Check | What it does |
|---|---|
| Tiered suite ([README](../../test/harness/tiered/README.md)) | 10–12 stands per variant under 6–11 management regimes. Compares the `.sum` and the database tables with live FVS at print precision. Exceptions must be listed in `test/fixtures/tiered/KNOWN_RESIDUALS.toml`; the list is empty (2026-12-29) |
| Keyword cases | one keyword per run against live FVS: `test/fixtures/kwcov`, `kwcov_ext`, `kwcov_ffe`, `kwcov_on`, `kwmethods`, `kwfields`, `kwgap` |
| Unit and integration tests | `julia --project=. test/runtests.jl` |
| FIA sweep | many FIA stands, FVSjl and live side by side (`test/harness/fia/`) |

## Variants

"Species" is the number of rows in `data/<directory>/species_coefficients.csv`.

| Code | Variant | Directory | Species |
|---|---|---|--:|
| SN | Southern | `southern` | 90 |
| NE | Northeast | `northeast` | 108 |
| CS | Central States | `centralstates` | 96 |
| LS | Lake States | `lakestates` | 68 |
| ON | Ontario (metric) | `ontario` | 72 |
| CR | Central Rockies | `centralrockies` | 38 |
| KT | Kootenai | `kootenai` | 11 |
| IE | Inland Empire | `inlandempire` | 23 |
| EM | Eastern Montana | `easternmontana` | 19 |
| BM | Blue Mountains | `bluemountains` | 18 |
| TT | Teton | `teton` | 18 |
| UT | Utah | `utah` | 24 |
| CI | Central Idaho | `centralidaho` | 19 |
| BC | British Columbia (metric) | `britishcolumbia` | 15 |
| NC | Klamath Mountains | `klamath` | 12 |
| CA | Inland California | `centralcalifornia` | 50 |
| SO | South Central Oregon | `southcentraloregon` | 33 |
| WS | Western Sierra Nevada | `westsierra` | 43 |
| EC | East Cascades | `eastcascades` | 32 |
| WC | West Cascades | `westcascades` | 39 |
| PN | Pacific Northwest Coast | `pacificnorthwest` | 39 |
| OC | ORGANON Southwest Oregon | `oregoncoast` | 50 |
| OP | ORGANON Pacific Northwest | `olympic` | 39 |
| AK | Southeast Alaska | `southeastalaska` | 23 |

The code directories are `src/variants/<directory>/`. OC and OP run the ORGANON growth model for the trees it covers.

The Acadian variant (ACD) of the FVS source tree is out of scope by decision of the project owner.

## Extensions

Not every FVS program contains every extension. Where a program has only an empty stand-in, the keyword stops with error FVS11 in
live FVS, and FVSjl does the same (`ext_stub_keywords` in `src/io/errgro.jl`).

| Extension | Main keyword | Variants where it runs |
|---|---|---|
| Fire and Fuels (FFE) | `FMIN` | all |
| Economics (ECON) | `ECON` | all but BC and ON |
| Climate-FVS | `CLIMATE` | all but SN, CS, LS, NE, ON, AK |
| Dwarf mistletoe | `MISTOE` | all but SN, CS, LS, NE, ON |
| Western Root Disease | `RDIN` | all but SN, CS, LS, NE, ON, AK, CA, OC, OP |
| Cover and shrubs | `COVER` | all but SN, CS, LS, NE, ON, BC |
| Fertilizer | `FERTILIZ` | all but BC and ON |
| Database input and output | `DATABASE` | all |
| Establishment and sprouting | `ESTAB` | all; the automatic regeneration model runs only where FVS has it |
| Event monitor | `IF`, `COMPUTE` | all |
| Stand visualization files (SVS) | `SVS` | all |
| FIA volume and biomass (FIAVBC) | `FIAVBC` | all but BC and ON, where the card acts as `PROCESS`, as in live FVS |
| Canadian fire model | `USECFIM`, `CFIMCALC` | BC and ON |
| Text files of `CHEAPO` and `CALBSTAT` | `CHEAPO`, `CALBSTAT` | all |

**Insect and disease models.** The current FVS programs do not contain them; the insect keywords stop with FVS11 there (`WSBW` is
ignored without an error in SN, NE, CS, LS and ON). FVSjl
runs them in every variant that has a host tree of the model, with FVS's host tables or, where there is none for the variant, tables made of those of other variants (`data/insect_hosts.csv`): Douglas-fir beetle (`DFB`), mountain pine beetle (`MPB`), western spruce budworm
(`WSBW`), Douglas-fir tussock moth (`DFTM`) and white pine blister rust (`BRUST`). The FVS code behind `DFTM`, `POPDYN` in `MPB`,
and `GENDEFOL` and `SETPRBIO` in `WSBW` has faults; FVSjl follows FVS with the repairs of `docs/patches/insects_*.patch`, and was
compared with FVS built with them. That shows agreement with the repaired code, not that the predictions are right. The Westwide
Pine Beetle (`BMIN`) runs in landscapes, and in an ordinary run as a landscape of one stand, whose area and outbreak (`AREALOCS`, `BMPPIN`) stand among its keywords.
Details: [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "Insect models".

**Landscape runs (PPE).** The Parallel Processing Extension, which runs many stands together, was deleted from FVS after 2014. It was
ported from the git history: every master keyword, the harvest policies with outside selection, stands split by events, pause and
restart, the reports, and the pine beetle. Start it with `bin/fvsjl-run.jl --landscape` or `run_landscape`
([KEYWORDS.md](../guide/keywords/landscape.md#landscape-runs-ppe-master-keywords)). [PPE_PORT.md](../design/PPE_PORT.md) lists every keyword and routine with its test.

It was compared with programs built from the old source, whose stand model is that of 2014:

- East Cascades: 38 of 45 key files give the same report, line by line, once volumes, headings and other changes FVS made since 2014 are
  taken out. In six others the lines that depend on volumes, fire, crown widths or the root disease tables differ, and in one
  FVSjl leaves out a bug of the old program; two more have the CHEAPO and CALBSTAT file of all stands, equal but for the volumes;
- FVS's own example ECPP.KEY: activities and the stands that are thinned are equal; its planted stand follows today's FVS (equal for 15
  cycles), which differs from 2014 by about 1% after the fourth cycle, and the composites follow;
- neighbour density: equal stands in KT, SO, IE and BM; in CI, whose mortality FVS has changed, the two routines are equal call by call;
- pine beetle in BM: 24 of 26 key files give the same beetle tables and summaries; in two the third cycle starts from stands that die
  differently today. The other variants differ from BM only in a table of snag classes.

Not compared: the metric form (no program can be built), beetle runs of variants other than BM, and DATABASE tables of a landscape run,
which 2014 did not have. Those tables equal the ones of an ordinary run of the same stand.

## FIA stands

| Set | Stands | State |
|---|--:|---|
| Eastern `.sum` sweep, 10 columns (summer 2026) | 1,468,376 | 99.990% of stands equal or explained at that time; older code and older reference programs. Table in [fia_fullscale_results.md](../archive/sweeps/fia_fullscale_results.md) |
| Western population (15 variants) | 688,903 | swept in parts while faults were being fixed |
| First sweep with strict reference programs | 2.1 million planned | stopped on 2026-12-23 at 72%, because the code was still changing |

These sweeps were used to find faults. They are not certification evidence, because the code changed while they ran. One sweep on
the final code is still to be done. KT, BC, OC, OP and ON have no FIA stands of their own. Where their tiered stands come from
is explained in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md).

## Known gaps

- **`ANIN` and `RRIN`** only print that those root disease models are obsolete, as in FVS.
- **`ADDTREES`** runs the outside program and reads its result back (`addtrees_bridge!`). The program itself is not part of FVS.
- A few smaller limits are listed in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".
