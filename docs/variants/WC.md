# WC, West Cascades

_State of 2026-12-29._

39 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/westcascades/` (9 files), data in `data/westcascades/`.
- **Comparison with live FVS:** the reference program is `FVSwc_up`. The tiered suite (`test/fixtures/tiered/wc/`) has 10 stands under all 11 regimes: 110 cases, 345,365 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Westwide pine beetle with FVS's own data; Douglas-fir beetle, tussock moth, mountain pine beetle, budworm and blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_wc_fia_volume.jl`; more cases in the shared fixture folders, for example `test/fixtures/kwmethods`.

How the variant was ported, step by step: [the port record](../archive/ports/WC.md).
