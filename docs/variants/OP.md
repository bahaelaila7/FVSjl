# OP, ORGANON Pacific Northwest

_State of 2026-12-29._

39 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/olympic/` (13 files), data in `data/olympic/`.
- **Comparison with live FVS:** the reference program is `FVSop_up`. The tiered suite (`test/fixtures/tiered/op/`) has 10 stands under 10 of the 11 regimes; root disease is not in this FVS program: 100 cases, 176,464 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty. The stands are PN stands of forest 609, because FIA contains none for OP.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, Climate-FVS, COVER, ECON and FERTILIZ. Growth is computed by ORGANON (northwest Oregon edition). The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_op_multicycle_sum.jl`, `test_op_native_growth.jl`, `test_op_native_mortality_rip.jl`, `test_op_organon_nwo.jl`, `test_op_rwcal.jl`, `test_op_site_and_volume.jl`, `test_op_smc.jl`, `test_op_treelist_dg.jl`.

The port is documented in the [port record](../archive/ports/OP.md).
