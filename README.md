<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/public/logo-dark.svg">
  <img src="docs/public/logo.svg" alt="FVSjl" width="420">
</picture>

### Forest growth and yield simulation in Julia

A complete Julia implementation of the USDA Forest Service **Forest Vegetation Simulator** (FVS).<br>
Compatible input files and matching results for 24 regional variants, from Alaska to Florida.

[![Version 0.4.2](https://img.shields.io/badge/version-0.4.2-2c8f5f)](CHANGELOG.md)
[![DOI 10.5281/zenodo.25774267](https://img.shields.io/badge/DOI-10.5281%2Fzenodo.25774267-2c8f5f)](https://doi.org/10.5281/zenodo.25774267)
[![MIT license](https://img.shields.io/badge/license-MIT-2c8f5f)](LICENSE)
[![Julia 1.13](https://img.shields.io/badge/Julia-1.13-9558b2)](https://julialang.org)
[![24 variants](https://img.shields.io/badge/variants-24-8dbb2c)](docs/variants/)
[![Certification in progress](https://img.shields.io/badge/certification-in_progress-d9a514)](docs/status/CERTIFICATION_STATUS.md)

**[Installation](#installation)** ·
[Guide](docs/guide/GETTING_STARTED.md) ·
[Tutorials](docs/guide/tutorials/01-first-stand.md) ·
[Keywords](docs/guide/KEYWORDS.md) ·
[Glossary](docs/guide/GLOSSARY.md) ·
[Library](docs/guide/LIBRARY.md) ·
[Web app](app/README.md) ·
[All documentation](docs/README.md)

</div>

<p align="center">
  <img src="docs/images/app.gif" alt="The web app: a thinning is added to a stand, and the projected stand is shown next to the same stand without treatment" width="840">
</p>

## Web app

The web app lets users select a stand, define its management and compare the projection with the same stand left untreated. No background in forestry is
required: technical terms are underlined and explained in place. The app runs locally and is started with `fvsjl app`. See the [web app documentation](app/README.md).

Users with a database of the national forest inventory (FIA) can start the app with the `--files` option and the folder of the database. The database is read in
place, and stands are selected [on a map](docs/images/app-map.png) or from a list.

## Overview

FVSjl simulates the development of a forest **stand** from its tree inventory, site conditions and planned management. It projects stand density, tree
dimensions, volume, mortality, fuels and carbon over several decades. FVS and its predecessor have supported forest planning since the 1970s. The following
example shows one stand without management:

<table>
<tr>
<td><img src="docs/guide/tutorials/img/grow/01.svg" alt="The stand in 2025: many small trees"></td>
<td><img src="docs/guide/tutorials/img/grow/06.svg" alt="The stand in 2075: fewer and larger trees"></td>
<td><img src="docs/guide/tutorials/img/grow/11.svg" alt="The stand in 2125: few, tall trees"></td>
</tr>
<tr>
<td align="center"><b>2025</b><br>250 trees per acre, 71 feet tall</td>
<td align="center"><b>2075</b><br>161 trees, 106 feet</td>
<td align="center"><b>2125</b><br>93 trees, 129 feet</td>
</tr>
</table>


- **Results that match FVS.** The test suite compares 2,488 cases with 12.5 million values against programs built from the Fortran source and finds no
  differences. Known faults of FVS are reproduced so that results agree. FVSjl departs from FVS only where FVS crashes, does not terminate or reads
  uninitialized values; [these cases are documented](docs/FVS_SOURCE_BUGS.md).
- **Drop-in replacement.** FVSjl reads FVS keyword and tree files and writes the same summary, database tables and reports. It supports
  [the FVS command line](docs/guide/COMMAND_LINE.md), including stop points and restart, and provides [shared libraries](docs/guide/LIBRARY.md) for rFVS and Python.
- **Additional input formats.** Stands can also be defined in [YAML and CSV](docs/guide/FORMATS.md).
- **Parallel and landscape simulation.** Independent stands run in parallel on all processor cores, and [landscape runs](docs/guide/tutorials/11-landscape-harvest.md) simulate
  interacting stands: shared harvest targets, limits for contiguous clear cuts, alternative treatments and beetle outbreaks.
- **Restored models.** FVSjl includes bark beetle, budworm, tussock moth and blister rust models that current FVS releases no longer contain.

**Status:** version 0.4 is the first release, and the port is complete. Certification of the variants is in progress; the final comparison on about two million
stands of the national forest inventory (FIA) is still pending.

## Installation

FVSjl requires [Julia](https://julialang.org/downloads/) 1.10 or later (1.13 recommended), which can be installed on Linux and macOS with `curl -fsSL https://install.julialang.org | sh`.
FVSjl is tested on Linux and Windows; macOS has not been tested. On Linux:

```bash
git clone https://github.com/bahaelaila7/FVSjl
cd FVSjl
./install.sh
```

The script installs the required packages and adds the `fvsjl` command to the path. All variants are included. For Windows, see
[Installation and first run](docs/guide/GETTING_STARTED.md).

**Docker:** the container image requires neither Julia nor a copy of the repository. The following commands start the web app and print its address. See the
[container documentation](docs/guide/DOCKER.md).

```bash
mkdir -p ~/FVSjl-projects
docker run --rm --user "$(id -u):$(id -g)" -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data ghcr.io/bahaelaila7/fvsjl
```

With Podman:

```bash
mkdir -p ~/FVSjl-projects
podman run --rm --userns=keep-id -p 127.0.0.1:8425:8425 -v ~/FVSjl-projects:/data:Z ghcr.io/bahaelaila7/fvsjl
```

## Usage

```bash
fvsjl app                                          # start the web app
fvsjl run docs/guide/tutorials/files/grow.yaml     # simulate the stand shown above for 100 years
fvsjl run stand.key --variant IE                   # simulate a stand defined in FVS files
fvsjl                                              # list all commands
```

The first run of a [variant](docs/guide/VARIANTS.md) takes several minutes, because Julia compiles its model and stores the result. Subsequent runs start within
seconds. The output is a table with one row per simulation cycle, which is explained in the [first tutorial](docs/guide/tutorials/01-first-stand.md). Further
examples are available in [examples/](examples/).

FVSjl can also be used in place of the FVS executable or as a Julia package:

```bash
ln -s "$PWD/bin/FVS" FVSie                         # the variant is taken from the name
./FVSie --keywordfile=stand.key                    # FVS arguments and output files
```

```julia
using FVSjl
txt = run_keyfile("stand.key"; variant = FVSjl.InlandEmpire())
```

## Documentation

| Topic | Documents |
|---|---|
| Getting started | [Web app](app/README.md), [installation and first run](docs/guide/GETTING_STARTED.md), [introduction to forest terms](docs/guide/FOREST_BASICS.md) |
| Tutorials | Nineteen [tutorials](docs/guide/tutorials/01-first-stand.md): basics, own inventory data, economics, climate change, root disease, landscapes, databases, FIA stands, and use from Julia, Python and R |
| Terms and results | [Glossary](docs/guide/GLOSSARY.md), [summary table](docs/guide/SUMMARY_TABLE.md) |
| User reference | [Keywords](docs/guide/KEYWORDS.md), [file formats](docs/guide/FORMATS.md), [recipes](docs/guide/RECIPES.md), [troubleshooting](docs/guide/TROUBLESHOOTING.md) |
| Integration with other software | [Command line](docs/guide/COMMAND_LINE.md), [library](docs/guide/LIBRARY.md), [API](docs/guide/API.md) |
| Validation | [Certification status](docs/status/CERTIFICATION_STATUS.md), [port status](docs/status/PORT_STATUS.md), [variant pages](docs/variants/) |
| Development | [Architecture](docs/design/ARCHITECTURE.md), [simulation flow](docs/design/DECISION_FLOW.md), [test map](docs/testing/TEST_MAP.md) |

The guide can also be served as a searchable website: `cd docs && npm install && npm run dev`.

## Variants

| Region | Variants |
|---|---|
| East | Southern (SN), Northeast (NE), Central States (CS), Lake States (LS) |
| Rocky Mountains | Central Rockies (CR), Kootenai (KT), Inland Empire (IE), Eastern Montana (EM), Central Idaho (CI), Tetons (TT), Utah (UT), Blue Mountains (BM) |
| Pacific | Pacific Northwest Coast (PN), West Cascades (WC), East Cascades (EC), South Central Oregon (SO), Klamath Mountains (NC), Inland California (CA), Western Sierra Nevada (WS), Southeast Alaska (AK) |
| ORGANON | Southwest Oregon (OC), Pacific Northwest (OP) |
| Canada | British Columbia (BC), Ontario (ON) |

The Acadian variant (ACD) of the FVS source tree is intentionally not included. Each variant is described on [its own page](docs/variants/).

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
  blister rust. Current FVS releases no longer contain these models, and parts of their code were faulty; FVSjl follows a corrected version.

The extensions available in each variant are listed in [PORT_STATUS.md](docs/status/PORT_STATUS.md).

## Design

The Fortran implementation stores a stand in about 1,300 global variables that any subroutine can modify. FVSjl represents a stand as a single value that is passed
between functions. Independent simulations can therefore share a process and use all processor cores, individual equations can be tested in isolation, and variants
are implemented as methods of common functions rather than as copies of source files. See [ARCHITECTURE.md](docs/design/ARCHITECTURE.md).

## Roadmap

✅ done · 🔄 in progress · ⬜ not started (updated 2026-12-29; details in [docs/status/ROADMAP.md](docs/status/ROADMAP.md))

| | Phase | Status |
|:---:|---|---|
| ✅ | **1. Port** every variant's base model and extensions | done |
| ✅ | **2. Tiered suite** with live Fortran reference results for all 24 variants | done 2026-10-05 |
| ✅ | **3. Zero differences** in the tiered suite for all 24 variants | done 2026-11-09 |
| 🔄 | **4. Certification** | in progress |
| ✅ | 4a. Initial certification sweep of the FIA stands (72% of 2.1 million stands; stopped 2026-12-23 to complete the code first) | done |
| ✅ | 4b. Completion of the remaining 135 code items: findings of the initial sweep, the main text report (`.out`) and the DEBUG trace compared line by line, blister rust text files, complete landscape runs (PPE), repaired insect models, the command line with stop points and restart, shared libraries | done 2026-12-29 |
| ✅ | 4c. Full test suite and tiered suite on the final code | done 2026-12-29 |
| ✅ | 4d. Pilot of the final sweep: 2,400 stands with random mixes of keywords in all variants; its findings are repaired | done 2026-12-29 |
| 🔄 | 4e. Final certification sweep of the FIA stands on the frozen code | trial with 2,491 stands completed, its findings are being corrected |
| ⬜ | 4f. Resolution of the findings, review of the documented numerical differences, certification | not started |
| ⬜ | **5. Refactor** to a cleaner design, with the tiered suite as the safety net | after certification |

## Testing

```bash
julia --project=. test/runtests.jl      # full test suite (several hours)
TIERED_VARIANTS=IE julia --project=. test/integration/test_tiered.jl   # one variant against live FVS
```

The primary validation is the **tiered suite** (`test/integration/test_tiered.jl`): 24 variants, 2,488 cases, every value of the `.sum`
file and of the database tables is compared with reference results produced by FVS. The full suite also tests individual keywords,
extensions and routines against FVS. Current results are reported in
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
upstream sources. The patches applied to them are kept in [docs/patches/](docs/patches/) and listed in
[docs/FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).

FVSjl is not produced, endorsed or supported by the USDA Forest Service. Please report problems with FVSjl here, not
to the FVS or NVEL maintainers. When you publish results from FVSjl, please cite FVS (and NVEL where volumes are
reported) as the underlying models.

### Acknowledgements

- **[fvs-modern](https://github.com/advanced-forestry-systems/fvs-modern)**, the modernized Fortran fork of FVS led by
  Aaron R. Weiskittel, University of Maine ([doi:10.5281/zenodo.19802673](https://doi.org/10.5281/zenodo.19802673)). The
  two projects have exchanged corrections in both directions:
  - *From FVSjl to fvs-modern:* [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157) brings corrections
    of FVS faults found by FVSjl into fvs-modern, and credits them to FVSjl: the mortality search, the height-to-diameter
    inverse, the volume of very tall eastern trees, and calls with missing arguments in the Canadian variants.
  - *From fvs-modern to FVSjl:* the same PR extended the guard of the height-to-diameter inverse to the western variants and
    pointed out one more case in the mortality search. [PR 20](https://github.com/advanced-forestry-systems/fvs-modern/pull/20)
    drew attention to a missing check in the species translation, which in the OP variant overwrites the habitat type. FVSjl
    has its own corrections or records for these, and checking them against FVS revealed further faults.

  The source of each finding is given in [docs/FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).
- **Dr. Aaron Weiskittel**, University of Maine, also alerted us to faults that remained in the mortality search (VARMRT).

## Citation

Citation metadata is provided in [CITATION.cff](CITATION.cff) and through GitHub's "Cite this repository" button. In BibTeX:

```bibtex
@software{alaila_fvsjl,
  author  = {AlAila, BahaaEddin},
  title   = {{FVSjl}: a {Julia} port of the {Forest Vegetation Simulator}},
  year    = {2026},
  version = {0.4.2},
  doi     = {10.5281/zenodo.25774267},
  url     = {https://github.com/bahaelaila7/FVSjl}
}
```

The DOI [10.5281/zenodo.25774267](https://doi.org/10.5281/zenodo.25774267) always refers to the newest version. Each release also has a DOI of its own, listed on
that page; for version 0.4.2 it is [10.5281/zenodo.25774268](https://doi.org/10.5281/zenodo.25774268).

Please state the version used, and cite FVS (and NVEL where volumes are reported) as the underlying models.

## License

FVSjl is released under the [MIT License](LICENSE). The original FVS and NVEL works keep their own terms, described
under [Attribution](#attribution).
