# AK, Southeast Alaska

_State of 2026-12-29._

23 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/southeastalaska/` (12 files), data in `data/southeastalaska/`.
- **Comparison with live FVS:** the reference program is `FVSak_up`. The tiered suite (`test/fixtures/tiered/ak/`) has 10 stands under 9 of the 11 regimes; root disease and climate are not in this FVS program: 90 cases, 432,626 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** tussock moth, mountain pine beetle, budworm and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_ak_port.jl`, `test_ak_crwidth.jl`, `test_ak_xstore_live.jl`.

How the variant was ported, step by step: [the port record](../archive/ports/AK.md).
