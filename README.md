# FVSjl

An idiomatic, thread-safe Julia reimplementation of the USFS **Forest Vegetation
Simulator (FVS)** — a **drop-in replacement** for the live Fortran FVS. It reads the
same `.key` / `.tre` inputs and writes the same `.sum` / SQLite outputs, and in the
default `faithful = true` mode it is **bit-exact** to the Fortran (barring only
single-precision ULP and a set of documented, named numerical divergences).

The validation doctrine is **bit-exact-or-cornered vs the live relinked Fortran oracle**
(`FVS{v}_up`: upstream FVS and NVEL built with gfortran-16), measured per subsystem/chunk, never inferred. "Cornered"
means a divergence that was *measured* and reduced to a named floating-point primitive
(e.g. the `#206` OLDRN serial-correlation growth straddle, an RDPSRT self-thin tie-break,
a DGSCOR/volume ULP) — not an unexplained difference. The full method is
**[docs/DOCTRINE.md](docs/DOCTRINE.md)**.

FVSjl is a translation of two USDA Forest Service works: the **Forest Vegetation Simulator** and the
**National Volume Estimator Library (NVEL)**. Its models, equations, coefficients and behaviour all come from them.
See [Attribution](#attribution) for details.

## Roadmap progress

✅ done · 🔄 in progress · ⬜ not started (updated 2026-12-28; details in [docs/ROADMAP.md](docs/ROADMAP.md))

| | Phase | Status |
|:---:|---|---|
| ✅ | **1. Port** every variant's base model and extensions | done |
| ✅ | **2. Tiered suite** with live Fortran reference results for all 24 variants | done 2026-10-05 |
| ✅ | **3. Zero differences** in the tiered suite for all 24 variants | done 2026-11-09 |
| 🔄 | **4. Certification** | in progress |
| ✅ | 4a. Initial certification sweep of the FIA stands (72% of 2.1 million stands; stopped 2026-12-23 so that the code could be finished first) | done |
| 🔄 | 4b. Finish the last code items. Done: what the initial sweep found, the crown fire model of BC and ON, checks of related repositories and upstream reports. FVS's main text report (`.out`), compared line by line. Added 2026-12-27 and ported since: blister rust text files, complete landscape runs (PPE), repair of the insect models that FVS switched off | in progress |
| ⬜ | 4c. Full test suite and tiered suite on the final code | not started |
| ⬜ | 4d. Final certification sweep of the FIA stands on that frozen code | not started |
| ⬜ | 4e. Close what the final sweep finds, re-check the documented numerical differences, certify | not started |
| ⬜ | **5. Refactor** to a cleaner design, with the tiered suite as the safety net | after certification |

## Variants (24) and certification status

All 24 FVS geographic variants are ported, and all 24 are measured cell-by-cell against their live Fortran
counterparts by the tiered suite. All 24 are at zero differing cells with an empty allowlist, against Fortran oracles
built from upstream FVS and NVEL (2026-12-15 heads) with only the patches that are needed: live crashes and endless loops,
unset-variable reads, and BC/ON build fixes. Where that makes FVSjl differ from stock FVS, it is documented in
[docs/FVS_SOURCE_BUGS.md](docs/FVS_SOURCE_BUGS.md). Certification is in progress: the code items are
ported, followed by a revision of the final tests and one sweep of the FIA stands on the frozen engine. Latest integration on master: fields-1225 (2026-12-25). Full suite (378 files, 179,128 checks) and tiered check (all 24 variants, 2,488 cases, 0 differences) green on 2026-12-25 ([details](docs/CERTIFICATION_STATUS.md)). Per-variant numbers: **[docs/CERTIFICATION_STATUS.md](docs/CERTIFICATION_STATUS.md)**;
remaining work and estimates: **[docs/ROADMAP.md](docs/ROADMAP.md)**.

| Cluster | Variants |
|---|---|
| **Eastern** | Southern (SN), Northeast (NE), Central States (CS), Lake States (LS) |
| **Western Rockies** | Central Rockies (CR), Kootenai (KT), Inland Empire (IE), Eastern Montana (EM), Blue Mountains (BM), Teton (TT), Utah (UT), Central Idaho (CI) |
| **Pacific / coastal** | Central California (CA), East Cascades (EC), West Cascades (WC), West Sierra (WS), South Central Oregon (SO), Klamath/NC, Pacific Northwest (PN), Oregon Coast (OC, ORGANON), Olympic (OP, ORGANON) |
| **Other** | British Columbia (BC), Ontario (ON, Penner), Southeast Alaska (AK) |

Each variant has diameter/height growth, mortality, density, crown, and volume, and
most also carry FFE / ECON / mistletoe / Climate / establishment, validated per
subsystem against the freshly-relinked live oracle. Every species of a variant is
exercised by an all-species coverage test, and the reference multi-stand scenarios
(control · thinning · shelterwood · ECON · FFE fire · bare-ground planting) are
validated end-to-end against the live binary.

## Extensions

The natural-process core (diameter/height growth, mortality, density, crown, volume,
regeneration/establishment, stump sprouting) and the management & disturbance keywords
(all thinning methods + modifiers, harvest, fertilization, the Event Monitor) are joined
by the full extension suite — all ported and validated bit-exact-or-cornered vs the live
Fortran oracle:

- **FFE** fire / fuels / snags / **carbon**
- **ECON** economic analysis
- **FVS-Climate**
- **Dwarf mistletoe** (MISTOE)
- **Western Root Disease** (WRD)
- **Insect & disease models** the stock builds no longer link: Douglas-fir beetle (DFB), mountain pine beetle (MPB), western
  spruce budworm (WSBW), Douglas-fir tussock moth (DFTM) and white pine blister rust (BRUST). DFTM, MPB POPDYN and budworm
  GENDEFOL/SETPRBIO follow a repaired FVS, because the FVS code behind them has faults; see [FVS_SOURCE_BUGS](docs/FVS_SOURCE_BUGS.md).
  They run in every variant that has a host tree of the model. The westwide pine beetle (BMIN) runs in landscapes and in ordinary runs
- **COVER** canopy/shrub cover
- **DBS** database output tables (FFE, carbon, structure, mistletoe, root disease, …)
- **Establishment / regeneration** (AUTOES, PLANT, NATURAL, SPROUT, site prep, …)
- **Modern readable I/O** — YAML ⇄ `.key`, CSV ⇄ `.tre` (lossless, either direction)

## FIA behaviour-compat validation

Beyond the reference scenarios, FVSjl is validated against **FVS-ready FIA plots** at
full population scale — every stand projected the full horizon, all 10 `.sum` columns
per cycle vs freshly-relinked live FVS.

- **Eastern four — EXHAUSTIVE**: 1,468,376 stands, **99.99% bit-exact-or-cornered**; the
  residuals all classify to named cornered primitives, and the handful of `live_crash`
  cases are where **live FVS itself** SIGFPEs on extreme FIA geometry while FVSjl runs
  clean.
- **Western / non-eastern.** The full-population sweep of the 15 FVS-ready non-eastern variants (688,903 stands) is run
  once, on the frozen engine, under [docs/DOCTRINE.md](docs/DOCTRINE.md) (pause at ~100 unexplained divergences, dig each
  to a named primitive or a real bug, fix upstream-first, resume).
- **Tiered integration suite — all 24 variants, 0 mismatches** against the strict live oracles: every `.sum` field and
  every cell of every output table, over the regime matrix (none / thin / plant / salvage / simfire / mistletoe / climate /
  rootdis / econ / cover). Current state per variant: [docs/CERTIFICATION_STATUS.md](docs/CERTIFICATION_STATUS.md).

## Install & run

```bash
julia --project -e 'using Pkg; Pkg.instantiate()'
```

Run a stand from the command line (the CLI picks the output format and variant):

```bash
# A .key defaults to Southern; pass --variant <CODE> for any other variant.
julia --project bin/fvsjl-run.jl  stand.key                 # → stand.sum (SN)
julia --project bin/fvsjl-run.jl  stand.key  --variant IE   # Inland Empire (any of the 24 codes)
julia --project bin/fvsjl-run.jl  stand.yaml --output csv -o out.csv
```

Or use it as the program FVS, with FVS's own arguments, output files, stop points and restart ([docs/COMMAND_LINE.md](docs/COMMAND_LINE.md)):

```bash
ln -s "$PWD/bin/FVS" FVSie                                       # the variant comes from the name
./FVSie --keywordfile=stand.key                                  # → stand.out, stand.sum, stand.trl, tables, ...
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop    # stop before the thinnings of 2030
./FVSie --restart=stand.stop                                     # and go on
```

Programs that load FVS's shared libraries (rFVS, Python's `ctypes`) can load FVSjl's instead ([docs/LIBRARY.md](docs/LIBRARY.md)):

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
[docs/TOOLS.md](docs/TOOLS.md).

## Documentation

**Current status & method**

- **[docs/CERTIFICATION_STATUS.md](docs/CERTIFICATION_STATUS.md)** — the current per-variant tiered numbers
  (cells off / compared), how work is gated, integration history, and the oracles.
- **[docs/ROADMAP.md](docs/ROADMAP.md)** — phases, remaining work in priority order, estimates and risks.
- **[docs/PORT_STATUS.md](docs/PORT_STATUS.md)** — the longer narrative: every variant, extension, and the FIA
  full-population sweeps.
- **[docs/DOCTRINE.md](docs/DOCTRINE.md)** — the validation doctrine and the fix-execution
  method: bit-exact-or-cornered vs the live oracle, how to trace and fix a divergence,
  and the FIA full-population sweep discipline.

**Using FVSjl**

- **[docs/TOOLS.md](docs/TOOLS.md)** — the three command-line tools and every workflow: run a
  stand, convert `.key ↔ .yaml` / `.tre ↔ .csv`, and export FVS-ready FIA plots (by CN) to
  standalone files. Start here to *do* something.
- **[docs/COMMAND_LINE.md](docs/COMMAND_LINE.md)** — FVS's command line, stop points and restart, and the same from Julia.
- **[docs/LIBRARY.md](docs/LIBRARY.md)** — FVS's API (`base/apisubs.f`): read and change a stand while it runs, from Julia or through shared libraries with the Fortran names.
- **[docs/KEYWORDS.md](docs/KEYWORDS.md)** — every keyword FVSjl recognizes, each with a full
  plain-English explanation of what it does, its parameters (position/units/defaults/codes),
  and a worked `.key` + `.yaml` example.
- **[docs/FORMATS.md](docs/FORMATS.md)** — the input formats: `.key`/`.yaml` (two YAML
  flavors — an order-preserving keyword stream *and* a declarative `fvs-stand/v1`) and
  `.tre`/`.csv`, plus how the keyword and tree files pair up, species groups, and variants.

- **[docs/README.md](docs/README.md)** — the index of all documentation, including one file per variant.
- **[docs/INTEGRATION_HISTORY.md](docs/INTEGRATION_HISTORY.md)** — what each merge into master contained.

**Understanding the model**

- **[docs/DECISION_FLOW.md](docs/DECISION_FLOW.md)** — a bird's-eye map of how a run
  flows from input to output (the major routines and the conditions that gate them).
- **[docs/decision_flow_fvsjl.html](docs/decision_flow_fvsjl.html)** — interactive
  call-graph of **FVSjl** (click a node to expand its callees, hover for the code excerpt;
  shape = scope, fill = port status). Open in a browser.
- **[docs/decision_flow.html](docs/decision_flow.html)** — the same view of the **FVS
  Fortran** semantics (the oracle FVSjl is validated against), for side-by-side reading.

**Design**

- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** — how the code is shaped: explicit
  state (no globals), pure kernels + stateful orchestration, Structure-of-Arrays tree
  data, and variants via multiple dispatch.

## Why a rewrite

Where the Fortran keeps ~52 COMMON blocks (~1,300 globals) mutated by every subroutine,
FVSjl is built around:

- **explicit state, no globals** — one `StandState` passed in, so stands run on separate
  threads with zero contention;
- **pure numeric kernels + stateful orchestration** — easy to test in isolation;
- **Structure-of-Arrays tree data + preallocated scratch** — no hot-path allocation,
  autovectorizable;
- **variants via multiple dispatch** — add a variant without touching the engine.

## Test

```bash
julia --project=. test/runtests.jl
```

The main check is the **tiered suite** (`test/integration/test_tiered.jl`): 24 variants, 2,488 cases, every value of the `.sum`
file and of the database tables compared with committed results of live FVS. The full suite adds tests of single keywords,
extensions and routines, also against live FVS. The latest results are in
**[docs/CERTIFICATION_STATUS.md](docs/CERTIFICATION_STATUS.md)**.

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
  version = {0.1.0},
  url     = {https://github.com/bahaelaila7/FVSjl}
}
```

Name the version you used, and cite FVS (and NVEL where volumes are reported) as the underlying models.

## License

FVSjl is released under the [MIT License](LICENSE). The original FVS and NVEL works keep their own terms, described
under [Attribution](#attribution).
