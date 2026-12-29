# KT, Kootenai

_State of 2026-12-29._

11 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/kootenai/` (13 files), data in `data/kootenai/`.
- **Comparison with live FVS:** the reference program is `FVSkt_up`. The tiered suite (`test/fixtures/tiered/kt/`) has 10 stands under all 11 regimes: 110 cases, 666,024 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty. FIA contains no KT stands; IE stands of forests 110, 113 and 114 are used.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with FVS's own data. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_kt_ktt01_live.jl`, `test_kt_match.jl`, `test_kt_grinit_defaults.jl`, `test_kt_crwidth.jl`.
- **Notes:** Stand 753200841290487 of the port record is to be verified in the final sweep. FIA contains no KT stands.

The port is documented in the [port record](../archive/ports/KT.md).
