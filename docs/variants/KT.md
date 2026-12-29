# KT, Kootenai

_State of 2026-12-29._

11 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/kootenai/` (13 files), data in `data/kootenai/`.
- **Comparison with live FVS:** the reference program is `FVSkt_up`. The tiered suite (`test/fixtures/tiered/kt/`) has 10 stands under all 11 regimes: 110 cases, 666,024 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty. FIA has no KT stands, so IE stands of forests 110, 113 and 114 are used.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with FVS's own data. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_kt_ktt01_live.jl`, `test_kt_match.jl`, `test_kt_grinit_defaults.jl`, `test_kt_crwidth.jl`.
- **Good to know:** Stand 753200841290487 of the port record waits for the final sweep. KT has no FIA stands of its own.

How the variant was ported, step by step: [the port record](../archive/ports/KT.md).
