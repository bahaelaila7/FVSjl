# EM, Eastern Montana

_State of 2026-12-29._

19 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/easternmontana/` (12 files), data in `data/easternmontana/`.
- **Comparison with live FVS:** the reference program is `FVSem_up`. The tiered suite (`test/fixtures/tiered/em/`) has 12 stands under all 11 regimes: 132 cases, 691,765 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** tussock moth, mountain pine beetle and budworm with FVS's own data; Douglas-fir beetle, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_em_autoes_tiered.jl`, `test_em_bare_ingrowth.jl`, `test_em_functions.jl`, `test_em_metric.jl`, `test_em_regent_dk.jl`, `test_em_wk1dub.jl`, `test_regcal_em_ie.jl`.
- **Notes:** Five FIA stands of the port record are to be verified in the final sweep: 39600883010690, 83402334020004, 31446929010690, 5332701010661 and 753199439290487.

The port is documented in the [port record](../archive/ports/EM.md).
