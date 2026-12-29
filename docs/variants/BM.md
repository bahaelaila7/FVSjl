# BM, Blue Mountains

_State of 2026-12-29._

18 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/bluemountains/` (10 files), data in `data/bluemountains/`.
- **Comparison with live FVS:** the reference program is `FVSbm_up`. The tiered suite (`test/fixtures/tiered/bm/`) has 12 stands under all 11 regimes: 132 cases, 282,533 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm and Westwide pine beetle with FVS's own data; blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_bm_resid.jl`, `test_bm_seedling.jl`, `test_bm_crwidth.jl`.

The port is documented in the [port record](../archive/ports/BM.md).
