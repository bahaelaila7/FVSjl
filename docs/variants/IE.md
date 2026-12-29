# IE, Inland Empire

_State of 2026-12-29._

23 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/inlandempire/` (18 files), data in `data/inlandempire/`.
- **Comparison with live FVS:** the reference program is `FVSie_up`. The tiered suite (`test/fixtures/tiered/ie/`) has 12 stands under all 11 regimes: 132 cases, 973,335 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, blister rust and Westwide pine beetle with FVS's own data; budworm with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_ie_addtrees.jl`, `test_ie_crwidth.jl`, `test_ie_default_prep.jl`, `test_ie_esb_inventory.jl`, `test_ie_estab_cohort_wk4.jl`, `test_ie_estab_discrete.jl`, `test_ie_estock.jl`, `test_ie_resid_tiered.jl`, `test_regcal_em_ie.jl`.

How the variant was ported, step by step: [the port record](../archive/ports/IE.md).
