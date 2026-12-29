# CA, Inland California

_State of 2026-12-29._

50 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/centralcalifornia/` (10 files), data in `data/centralcalifornia/`.
- **Comparison with live FVS:** the reference program is `FVSca_up`. The tiered suite (`test/fixtures/tiered/ca/`) has 10 stands under 10 of the 11 regimes; root disease is not in this FVS program: 100 cases, 438,543 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Westwide pine beetle with FVS's own data; Douglas-fir beetle, tussock moth, mountain pine beetle, budworm and blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_ca_habitat.jl`, `test_ca_crwidth.jl`, `test_ca_so_forkod_crash.jl`.

How the variant was ported, step by step: [the port record](../archive/ports/CA.md).
