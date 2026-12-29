# EC, East Cascades

_State of 2026-12-29._

32 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/eastcascades/` (9 files), data in `data/eastcascades/`.
- **Comparison with live FVS:** the reference program is `FVSec_up`. The tiered suite (`test/fixtures/tiered/ec/`) has 10 stands under all 11 regimes: 110 cases, 317,011 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle and budworm with FVS's own data; blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_ec_fia_habitat.jl`, `test_ec_hbdecd_estab.jl`, `test_ec_volume_topkill.jl`.

The port is documented in the [port record](../archive/ports/EC.md).
