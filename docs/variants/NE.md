# NE, Northeast

_State of 2026-12-29._

108 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/northeast/` (9 files), data in `data/northeast/`.
- **Comparison with live FVS:** the reference program is `FVSne_up`. The tiered suite (`test/fixtures/tiered/ne/`) has 10 stands under 7 of the 11 regimes; mistletoe, root disease, climate and COVER are not in this FVS program: 70 cases, 468,152 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), ECON and FERTILIZ. Climate-FVS, COVER, mistletoe and root disease are empty stand-ins in FVS here; FVSjl rejects them with FVS11 as FVS does. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** budworm and blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_net01.jl`, `test_thinrdsl.jl`; also `test/fixtures/kwcov` and `test/fixtures/thin_species`.

How the variant was ported, step by step: [the port record](../archive/ports/NE.md).
