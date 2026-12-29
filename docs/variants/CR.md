# CR, Central Rockies

_State of 2026-12-29._

38 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/centralrockies/` (9 files), data in `data/centralrockies/`.
- **Comparison with live FVS:** the reference program is `FVScr_up`. The tiered suite (`test/fixtures/tiered/cr/`) has 10 stands under all 11 regimes: 110 cases, 434,692 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, mountain pine beetle, blister rust and Westwide pine beetle with FVS's own data; tussock moth and budworm with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_cr_cyc1_heights.jl`, `test_cr_r2woodland.jl`, `test_cr_simfire1.jl`; blister rust cases in `test/fixtures/brust`.
- **Good to know:** 89 FIA stands are named in the port record. The first sweep reached 40 of them and all 40 were equal; the final sweep runs the other 49.

How the variant was ported, step by step: [the port record](../archive/ports/CR.md).
