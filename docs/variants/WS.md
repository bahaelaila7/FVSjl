# WS, Western Sierra Nevada

_State of 2026-12-29._

43 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/westsierra/` (10 files), data in `data/westsierra/`.
- **Comparison with live FVS:** the reference program is `FVSws_up`. The tiered suite (`test/fixtures/tiered/ws/`) has 10 stands under all 11 regimes: 110 cases, 564,129 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_ws_crwidth.jl`; more cases in the shared fixture folders, for example `test/fixtures/west_tail`.

The port is documented in the [port record](../archive/ports/WS.md).
