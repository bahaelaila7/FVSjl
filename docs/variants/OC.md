# OC, ORGANON Southwest Oregon

_State of 2026-12-29._

50 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/oregoncoast/` (18 files), data in `data/oregoncoast/`.
- **Comparison with live FVS:** the reference program is `FVSoc_up`. The tiered suite (`test/fixtures/tiered/oc/`) has 10 stands under 10 of the 11 regimes; root disease is not in this FVS program: 100 cases, 197,298 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty. The stands are CA stands of forests 610 and 611, because FIA contains none for OC.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, Climate-FVS, COVER, ECON and FERTILIZ. Growth is computed by ORGANON (southwest Oregon edition). The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle, tussock moth, mountain pine beetle, budworm, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_oc_organon_setup.jl`, `test_oc_crown_change.jl`, `test_oc_firemort.jl`, `test_oc_regent_smtree.jl`, `test_oc_snag_recruit.jl`, `test_oc_treelist_dg.jl`, `test_orgvols.jl`.

The port is documented in the [port record](../archive/ports/OC.md).
