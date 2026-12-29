<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/public/logo-dark.svg">
  <img src="docs/public/logo.svg" alt="FVSjl" width="420">
</picture>

### See how a forest grows, before it does

The **Forest Vegetation Simulator** of the USDA Forest Service, rewritten in Julia.<br>
The same input files and the same numbers, in 24 regional variants from Alaska to Florida.

[![Version 0.4.0](https://img.shields.io/badge/version-0.4.0-2c8f5f)](CHANGELOG.md)
[![MIT license](https://img.shields.io/badge/license-MIT-2c8f5f)](LICENSE)
[![Julia 1.13](https://img.shields.io/badge/Julia-1.13-9558b2)](https://julialang.org)
[![24 variants](https://img.shields.io/badge/variants-24-8dbb2c)](docs/variants/)
[![Certification in progress](https://img.shields.io/badge/certification-in_progress-d9a514)](docs/status/CERTIFICATION_STATUS.md)

**[Install](#install)** ·
[Guide](docs/guide/GETTING_STARTED.md) ·
[Tutorials](docs/guide/tutorials/01-first-stand.md) ·
[Keywords](docs/guide/KEYWORDS.md) ·
[Glossary](docs/guide/GLOSSARY.md) ·
[Library](docs/guide/LIBRARY.md) ·
[Web app](app/README.md) ·
[All documentation](docs/README.md)

</div>

<p align="center">
  <img src="docs/images/app.gif" alt="The web app: small trees are taken out of a stand, and pictures and numbers show what becomes of it next to the same stand left alone" width="840">
</p>

## The web app

Choose a piece of forest, say what happens to it, and see what comes of it, next to the same forest left alone. You need no knowledge of forestry: words with a dotted
line below them are explained when you point at them. It runs on your own computer, with `fvsjl app`. [More about the app](app/README.md)

Have a database of the national forest inventory (FIA)? Start the app with `--files` and its folder. The app reads the database where it is, and you pick stands
[on a map](docs/images/app-map.png) or in a list.

## What it does

You describe a **stand**, a piece of forest: its trees, its ground, and what you plan to do there. FVSjl works out how it grows over the next
decades: how many trees, how thick and how tall, how much wood, what burns, what dies. Foresters
have planned with FVS and its forerunner since the 1970s. One stand, left alone:

<table>
<tr>
<td><img src="docs/guide/tutorials/img/grow/01.svg" alt="The stand in 2025: many thin trees"></td>
<td><img src="docs/guide/tutorials/img/grow/06.svg" alt="The stand in 2075: fewer and larger trees"></td>
<td><img src="docs/guide/tutorials/img/grow/11.svg" alt="The stand in 2125: few, tall trees"></td>
</tr>
<tr>
<td align="center"><b>2025</b><br>250 trees per acre, 71 feet tall</td>
<td align="center"><b>2075</b><br>161 trees, 106 feet</td>
<td align="center"><b>2125</b><br>93 trees, 129 feet</td>
</tr>
</table>


- **The same results as FVS.** 2,488 test cases with 12.5 million values are compared with programs built from the Fortran source, without a
  difference. FVSjl repeats FVS's faults too, so that the numbers agree. It departs only where FVS crashes, never ends or reads a value that was
  never set, and [those places are listed](docs/FVS_SOURCE_BUGS.md).
- **It takes FVS's place.** It reads FVS's keyword and tree files and writes the same summary, tables and reports. It has
  [FVS's command line](docs/guide/COMMAND_LINE.md), with stop points and restart, and [shared libraries](docs/guide/LIBRARY.md) for rFVS and Python.
- **Easier files.** Stands can also be [YAML and CSV](docs/guide/FORMATS.md) files that you can read and edit in any program.
- **Many stands at once**, on all cores of the computer, and [landscape runs](docs/design/PPE_PORT.md) in which stands act on each other.
- **Models that current FVS programs no longer contain:** bark beetles, budworm, tussock moth and blister rust.

**State:** version 0.4.0 is the first release, and the port is complete. No variant is certified yet: a last comparison on about two million stands of the
national forest inventory (FIA) is still to come.

## Install

You need Linux and [Julia](https://julialang.org/downloads/): `curl -fsSL https://install.julialang.org | sh`. Then:

```bash
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
./install.sh
```

This fetches the packages and puts the command `fvsjl` on your path. All variants are included.

**With Docker** you need neither Julia nor the repository. This starts the web app; open the address it prints. [More about the container](docs/guide/DOCKER.md)

```bash
mkdir -p ~/FVSjl-projects
docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data ghcr.io/bahaelaila7/fvsjl
```

## Run

```bash
fvsjl app                                          # the web app, in your browser
fvsjl run docs/guide/tutorials/files/grow.yaml     # grow the stand in the pictures above for a hundred years
fvsjl run stand.key --variant IE                   # a stand of your own, in FVS's files
fvsjl                                              # everything it can do
```

The first run of a [variant](docs/guide/VARIANTS.md), the region your forest is in, takes some minutes: Julia compiles its model and keeps it. After that runs start in
seconds. The result is a table with a row for each decade; [your first stand](docs/guide/tutorials/01-first-stand.md) explains it, and [examples/](examples/)
has more to run.

In place of the FVS program, or from Julia:

```bash
ln -s "$PWD/bin/FVS" FVSie                         # the variant comes from the name
./FVSie --keywordfile=stand.key                    # FVS's arguments and output files
```

```julia
using FVSjl
txt = run_keyfile("stand.key"; variant = FVSjl.InlandEmpire())
```

## Documentation

| You want to | Read |
|---|---|
| start, also without knowing forestry | [Web app](app/README.md), [Install and first run](docs/guide/GETTING_STARTED.md), [forests in ten minutes](docs/guide/FOREST_BASICS.md) |
| learn by doing | eight [tutorials](docs/guide/tutorials/01-first-stand.md): thin, plant, burn, set rules, use a database, run many stands |
| understand a word or a number | [Glossary](docs/guide/GLOSSARY.md), [read the results](docs/guide/SUMMARY_TABLE.md) |
| look something up | [Keywords](docs/guide/KEYWORDS.md), [file formats](docs/guide/FORMATS.md), [recipes](docs/guide/RECIPES.md), [when something goes wrong](docs/guide/TROUBLESHOOTING.md) |
| replace FVS in another program | [Command line](docs/guide/COMMAND_LINE.md), [library](docs/guide/LIBRARY.md), [functions](docs/guide/API.md) |
| know how far it is tested | [Certification status](docs/status/CERTIFICATION_STATUS.md), [port status](docs/status/PORT_STATUS.md), [one page per variant](docs/variants/) |
| work on the code | [Architecture](docs/design/ARCHITECTURE.md), [flow of a run](docs/design/DECISION_FLOW.md), [which test protects what](docs/testing/TEST_MAP.md) |

The guide is also a website with search, explained words and stand pictures you can move through the years: `cd docs && npm install && npm run dev`.

## Variants

| Region | Variants |
|---|---|
| East | Southern (SN), Northeast (NE), Central States (CS), Lake States (LS) |
| Rocky Mountains | Central Rockies (CR), Kootenai (KT), Inland Empire (IE), Eastern Montana (EM), Central Idaho (CI), Tetons (TT), Utah (UT), Blue Mountains (BM) |
| Pacific | Pacific Northwest Coast (PN), West Cascades (WC), East Cascades (EC), South Central Oregon (SO), Klamath Mountains (NC), Inland California (CA), Western Sierra Nevada (WS), Southeast Alaska (AK) |
| ORGANON | Southwest Oregon (OC), Pacific Northwest (OP) |
| Canada | British Columbia (BC), Ontario (ON) |

The Acadian variant (ACD) of the FVS source tree is left out by choice. There is a [page for each variant](docs/variants/).

## Extensions

- Fire and fuels (FFE), with snags, fuels and carbon
- Economics (ECON)
- Climate-FVS
- Dwarf mistletoe and Western Root Disease
- Establishment, sprouting and automatic regeneration
- Canopy and shrub cover (COVER), stand pictures (SVS)
- Event Monitor, database input and output
- Landscape runs of many stands (Parallel Processing Extension)
- Insects and rust: Douglas-fir beetle, mountain pine beetle, Westwide pine beetle, western spruce budworm, Douglas-fir tussock moth, white pine
  blister rust. FVS programs no longer contain them, and parts of their code had faults; FVSjl follows a repaired FVS there.

Which extension runs in which variant: [PORT_STATUS.md](docs/status/PORT_STATUS.md).

## Why a rewrite?

In Fortran, FVS keeps a stand in about 1,300 global variables that every subroutine can change. In FVSjl a stand is one value that is
passed from function to function. So separate runs can share a process and use all processor cores, a single formula can be tested alone,
and the variants are methods of the same functions instead of copies of the same files. [ARCHITECTURE.md](docs/design/ARCHITECTURE.md) explains
the design.

## Roadmap progress

✅ done · 🔄 in progress · ⬜ not started (updated 2026-12-29; details in [docs/status/ROADMAP.md](docs/status/ROADMAP.md))

| | Phase | Status |
|:---:|---|---|
| ✅ | **1. Port** every variant's base model and extensions | done |
| ✅ | **2. Tiered suite** with live Fortran reference results for all 24 variants | done 2026-10-05 |
| ✅ | **3. Zero differences** in the tiered suite for all 24 variants | done 2026-11-09 |
| 🔄 | **4. Certification** | in progress |
| ✅ | 4a. Initial certification sweep of the FIA stands (72% of 2.1 million stands; stopped 2026-12-23 so that the code could be finished first) | done |
| ✅ | 4b. Finish the last code items, 135 in all: what the initial sweep found, the main text report (`.out`) and the DEBUG trace compared line by line, blister rust text files, complete landscape runs (PPE), repaired insect models, the command line with stop points and restart, shared libraries | done 2026-12-29 |
| ✅ | 4c. Full test suite and tiered suite on the final code | done 2026-12-29 |
| ⬜ | 4d. Final certification sweep of the FIA stands on that frozen code | not started |
| ⬜ | 4e. Close what the final sweep finds, re-check the documented numerical differences, certify | not started |
| ⬜ | **5. Refactor** to a cleaner design, with the tiered suite as the safety net | after certification |

## Test

```bash
julia --project=. test/runtests.jl      # all tests, several hours
TIERED_VARIANTS=IE julia --project=. test/integration/test_tiered.jl   # one variant against live FVS
```

The main check is the **tiered suite** (`test/integration/test_tiered.jl`): 24 variants, 2,488 cases, every value of the `.sum`
file and of the database tables compared with committed results of live FVS. The full suite adds tests of single keywords,
extensions and routines, also against live FVS. The latest results are in
**[docs/status/CERTIFICATION_STATUS.md](docs/status/CERTIFICATION_STATUS.md)**.

## Attribution

FVSjl was created and is maintained by **BahaaEddin AlAila**.

FVSjl is an independent Julia port. All of its science comes from the original Fortran programs below and the
research behind them. Code comments cite the Fortran file and line that each routine reproduces. The coefficient tables under
`data/` were taken from the same sources.

- **Forest Vegetation Simulator (FVS)**: USDA Forest Service, Forest Management Service Center (FMSC), Fort
  Collins, Colorado.
  <https://github.com/USDAForestService/ForestVegetationSimulator> · <https://www.fs.usda.gov/fvs/>.
  FVS has been developed since the first northern Idaho model of 1973 by many Forest Service staff, researchers and
  cooperators. FVSjl ports its base model, all 24 geographic variants and its extensions. The extensions include
  Fire and Fuels, Economics, Dwarf Mistletoe, Western Root Disease, the insect models, Climate-FVS, COVER,
  Regeneration/Establishment, the Database extension, the Event Monitor and the Parallel Processing Extension. The
  BC and ON variants were developed for the Canadian forests. The OC and OP variants embed **ORGANON** (Oregon
  State University; D. W. Hann and co-authors), whose growth equations are credited in the cited source.
- **National Volume Estimator Library (NVEL)**: USDA Forest Service, Forest Management Service Center,
  Measurements group.
  <https://github.com/FMSC-Measurements/VolumeLibrary>.
  FVS includes it as the `volume/NVEL` submodule. FVSjl ports the volume, taper and biomass equations FVS calls
  from NVEL.

Both programs are works of the United States Government. They are in the public domain within the United States,
and their authors have waived copyright worldwide through the
[CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/) dedication. See the `license.txt` file in the
FVS repository and `LICENSE.md` in the NVEL repository. FVSjl is validated against binaries built from those
upstream sources. The few patches it needed are kept in [docs/patches/](docs/patches/) and listed in
[docs/FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

FVSjl is not produced, endorsed or supported by the USDA Forest Service. Please report problems with FVSjl here, not
to the FVS or NVEL maintainers. When you publish results from FVSjl, please cite FVS (and NVEL where volumes are
reported) as the underlying models.

### Acknowledgements

- **[fvs-modern](https://github.com/advanced-forestry-systems/fvs-modern)**, the modernized Fortran fork of FVS led by
  Aaron R. Weiskittel, University of Maine ([doi:10.5281/zenodo.19802673](https://doi.org/10.5281/zenodo.19802673)). Going
  through its issues and pull requests led to several fixes in FVSjl. Its
  [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157) guards the height-to-diameter inverse in the
  western variants too, and the mortality search when a pass removes nothing. Its
  [PR 20](https://github.com/advanced-forestry-systems/fvs-modern/pull/20) raised the species translation fault that
  overwrites the habitat type. Checking those leads against FVS turned up further faults. Each one is listed, with its
  source, in [docs/FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).
- **Dr. Aaron Weiskittel**, University of Maine, also alerted us to the fault in the mortality search (VARMRT).

## How to cite

GitHub's "Cite this repository" button gives a ready citation, taken from [CITATION.cff](CITATION.cff). In BibTeX:

```bibtex
@software{alaila_fvsjl,
  author  = {AlAila, BahaaEddin},
  title   = {{FVSjl}: a {Julia} port of the {Forest Vegetation Simulator}},
  year    = {2026},
  version = {0.4.0},
  url     = {https://github.com/bahaelaila7/FVSjl}
}
```

Name the version you used, and cite FVS (and NVEL where volumes are reported) as the underlying models.

## License

FVSjl is released under the [MIT License](LICENSE). The original FVS and NVEL works keep their own terms, described
under [Attribution](#attribution).
