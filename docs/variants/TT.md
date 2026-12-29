# TT, Tetons

_State of 2026-12-29._

18 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/teton/` (15 files), data in `data/teton/`.
- **Comparison with live FVS:** the reference program is `FVStt_up`. The tiered suite (`test/fixtures/tiered/tt/`) has 10 stands under all 11 regimes: 110 cases, 511,958 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle and budworm with FVS's own data; blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_tt_mortality.jl`, `test_tt_pp_height.jl`, `test_tt_regent_dg_blend.jl`, `test_tt_regent_rdnext_live.jl`, `test_tt_invyear_thin_live.jl`, `test_tt_rd_simfire_live.jl`, `test_tt_crwidth.jl`.

How the variant was ported, step by step: [the port record](../archive/ports/TT.md).
