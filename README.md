# FVSjl

FVSjl is the **Forest Vegetation Simulator (FVS)** of the USDA Forest Service, rewritten in Julia. It reads the same keyword and
tree files, runs all 24 geographic variants with their extensions, and writes the same summary, database tables and reports. The aim
is a drop-in replacement: the same input gives the same printed numbers.

- **Same results.** Every value of the summary and the database tables is compared with programs built from the Fortran source:
  2,488 cases, 12.5 million values, no difference. The main text report is compared line by line. FVSjl repeats FVS's faults too,
  so that the numbers agree. It departs only where FVS crashes, never ends or reads a value that was never set; each such place is
  listed in [FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md).
- **Same interfaces.** FVS's command line with stop points and restart, and shared libraries with the names of FVS's own routines.
- **More besides.** Stands as readable YAML and CSV files, many stands on parallel threads, and models that current FVS programs no longer
  contain: insects, blister rust and landscape runs.

FVSjl is a translation of two works of the USDA Forest Service, FVS and the **National Volume Estimator Library (NVEL)**. Its models,
equations and coefficients all come from them; see [Attribution](#attribution). It is not a product of the Forest Service.

**State:** version 0.4.0, the first release. The port is complete. No variant is certified yet: a last comparison on about two million
stands of the national forest inventory (FIA) is still to come.

## Install & run

Tested with Julia 1.13 on Linux. With `gfortran` installed, FVSjl builds a small library of its math functions on first use; without it
the last printed digit can differ from FVS.

```bash
git clone https://github.com/bahaelaila7/FVSjl && cd FVSjl
julia --project -e 'using Pkg; Pkg.instantiate()'
```

Julia compiles what a stand needs when it first runs it, so a first run takes a few minutes. The compiled code can be kept, and then it takes
seconds: see [COMMAND_LINE.md](docs/guide/COMMAND_LINE.md).

Run a stand from the command line:

```bash
# A .key defaults to Southern; pass --variant <CODE> for any other variant.
julia --project bin/fvsjl-run.jl  stand.key                 # prints the summary (SN)
julia --project bin/fvsjl-run.jl  stand.key  --variant IE   # Inland Empire (any of the 24 codes)
julia --project bin/fvsjl-run.jl  stand.yaml --output csv -o out.csv
```

Or use it as the program FVS, with FVS's own arguments, output files, stop points and restart ([docs/guide/COMMAND_LINE.md](docs/guide/COMMAND_LINE.md)):

```bash
ln -s "$PWD/bin/FVS" FVSie                                       # the variant comes from the name
./FVSie --keywordfile=stand.key                                  # → stand.out, stand.sum, stand.trl, tables, ...
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop    # stop before the thinnings of 2030
./FVSie --restart=stand.stop                                     # and go on
```

Programs that load FVS's shared libraries (rFVS, Python's `ctypes`) can load FVSjl's instead ([docs/guide/LIBRARY.md](docs/guide/LIBRARY.md)):

```bash
julia build/library/build.jl <output directory> ie sn            # → FVSie.so, FVSsn.so and what they need
```

A YAML stand carries its own `variant:`; a `.key` defaults to SN unless you pass
`--variant`. Or call the library directly:

```julia
using FVSjl
txt = run_keyfile("stand.key"; variant = FVSjl.InlandEmpire())   # returns the .sum text
```

Convert between the legacy fixed-column forms and the modern readable forms (lossless,
either direction — inferred from the extensions):

```bash
julia --project bin/fvsjl-translate.jl  stand.key  stand.yaml   # .key ⇄ .yaml
julia --project bin/fvsjl-translate.jl  stand.tre  stand.csv    # .tre ⇄ .csv
```

Export **FVS-ready FIA plots** (by `STAND_CN`) from an FIA SQLite database to standalone
stand files that run with no database:

```bash
# one CN → out/<CN>.key + out/<CN>.tre  (or --format yaml for .yaml + .csv)
julia --project bin/fvsjl-fia-export.jl  fia.db  163384065010854  out/
julia --project bin/fvsjl-run.jl         out/163384065010854.key
```

Worked examples (thinning, multi-stand, multi-scenario, semantic YAML, FIA export) are in
[`examples/`](examples/). The three CLI tools and every workflow are in
[docs/guide/TOOLS.md](docs/guide/TOOLS.md).

## Documentation

Everything is listed in **[docs/README.md](docs/README.md)**. The usual starting points:

- **New to FVS or to forestry:** [install and first run](docs/guide/GETTING_STARTED.md), [forests in ten minutes](docs/guide/FOREST_BASICS.md), eight [tutorials](docs/guide/tutorials/01-first-stand.md), [glossary](docs/guide/GLOSSARY.md)
- **Run stands:** [TOOLS.md](docs/guide/TOOLS.md), [KEYWORDS.md](docs/guide/KEYWORDS.md) (every keyword with an example), [FORMATS.md](docs/guide/FORMATS.md)
- **Replace FVS in other programs:** [COMMAND_LINE.md](docs/guide/COMMAND_LINE.md), [LIBRARY.md](docs/guide/LIBRARY.md)
- **How far it is tested:** [CERTIFICATION_STATUS.md](docs/status/CERTIFICATION_STATUS.md), [ROADMAP.md](docs/status/ROADMAP.md), one page per variant in [docs/variants/](docs/variants/)
- **How a run works:** [DECISION_FLOW.md](docs/design/DECISION_FLOW.md) with diagrams, [ARCHITECTURE.md](docs/design/ARCHITECTURE.md)
- **What changed:** [CHANGELOG.md](CHANGELOG.md)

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
| 🔄 | 4c. Full test suite and tiered suite on the final code | running |
| ⬜ | 4d. Final certification sweep of the FIA stands on that frozen code | not started |
| ⬜ | 4e. Close what the final sweep finds, re-check the documented numerical differences, certify | not started |
| ⬜ | **5. Refactor** to a cleaner design, with the tiered suite as the safety net | after certification |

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

## Why a rewrite

In Fortran, FVS keeps a stand in about 1,300 global variables that every subroutine can change. In FVSjl a stand is one value that is
passed from function to function. So separate runs can share a process and use all processor cores, a single formula can be tested alone,
and the variants are methods of the same functions instead of copies of the same files. [ARCHITECTURE.md](docs/design/ARCHITECTURE.md) explains
the design.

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
