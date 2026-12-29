# ON, Ontario

_State of 2026-12-29._

72 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/ontario/` (12 files), data in `data/ontario/`.
- **Comparison with live FVS:** the reference program is `FVSon_up`. The tiered suite (`test/fixtures/tiered/on/`) has 10 stands under 6 of the 11 regimes; mistletoe, root disease, climate, economics and COVER are not in this FVS program: 60 cases, 360,838 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty. The stands are LS stands converted to metric units.
- **Extensions:** fire and fuels (FFE), and the crown fire model CFIM (`USECFIM`). Climate-FVS, COVER, mistletoe, root disease, ECON and FERTILIZ are empty stand-ins in FVS here; FVSjl rejects them with FVS11 as FVS does. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** budworm and blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** 21 files `test/integration/test_ontario*.jl` and `test_kwcov_on.jl`; CFIM cases in `test/fixtures/cfim`.
- **Good to know:** The maple and beech hybrid growth equations are switched off in FVS (`canada/on/dgf.f:402`), so FVSjl has them off too.

How the variant was ported, step by step: [the port record](../archive/ports/ON.md).
