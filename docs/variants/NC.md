# NC, Klamath Mountains

_State of 2026-12-29._

12 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/klamath/` (9 files), data in `data/klamath/`.
- **Comparison with live FVS:** the reference program is `FVSnc_up`. The tiered suite (`test/fixtures/tiered/nc/`) has 10 stands under all 11 regimes: 110 cases, 246,190 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Westwide pine beetle with FVS's own data; Douglas-fir beetle, tussock moth, budworm and blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_nc_habitat.jl`, `test_nc_mortality.jl`, `test_nc_r6_volume.jl`, `test_nc_r7_blmvol.jl`, `test_nc_smalltree_crown.jl`, `test_nc_crwidth.jl`.
- **Good to know:** Stands 1123874220290487 (redwood) and 248613816489998 differed from live FVS on 2026-12-20, before the later NC fixes. The final sweep runs both again.

How the variant was ported, step by step: [the port record](../archive/ports/NC.md).
