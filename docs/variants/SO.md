# SO, South Central Oregon

_State of 2026-12-29._

33 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/southcentraloregon/` (10 files), data in `data/southcentraloregon/`.
- **Comparison with live FVS:** the reference program is `FVSso_up`. The tiered suite (`test/fixtures/tiered/so/`) has 10 stands under all 11 regimes: 110 cases, 823,342 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with FVS's own data; Douglas-fir beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_so_habitat.jl`, `test_so_crwidth.jl`, `test_ca_so_forkod_crash.jl`; blister rust cases in `test/fixtures/brust`.

How the variant was ported, step by step: [the port record](../archive/ports/SO.md).
