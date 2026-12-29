# PN, Pacific Northwest Coast

_State of 2026-12-29._

39 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/pacificnorthwest/` (9 files), data in `data/pacificnorthwest/`.
- **Comparison with live FVS:** the reference program is `FVSpn_up`. The tiered suite (`test/fixtures/tiered/pn/`) has 10 stands under all 11 regimes: 110 cases, 512,717 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle with FVS's own data; tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_pn_pnt01_live.jl`, `test_pn_mortality.jl`, `test_blm_pn_volume.jl`.

The port is documented in the [port record](../archive/ports/PN.md).
