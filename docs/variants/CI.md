# CI, Central Idaho

_State of 2026-12-29._

19 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/centralidaho/` (13 files), data in `data/centralidaho/`.
- **Comparison with live FVS:** the reference program is `FVSci_up`. The tiered suite (`test/fixtures/tiered/ci/`) has 10 stands under all 11 regimes: 110 cases, 215,438 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, mountain pine beetle and budworm with FVS's own data; tussock moth, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_ci_regent_live.jl`, `test_ci_r1vol.jl`, `test_ci_stoadj_live.jl`, `test_ci_stocktally_live.jl`, `test_ci_crwidth.jl`.
- **Notes:** Stand 1856022712290487 differed by one unit of total cubic volume in a climate run on 2026-12-21. Climate-FVS has been modified since then; the stand is to be verified in the final sweep.

The port is documented in the [port record](../archive/ports/CI.md).
