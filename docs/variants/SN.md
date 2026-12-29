# SN, Southern

_State of 2026-12-29._

90 species. Every part of this variant is ported. Certification follows the final sweep of the FIA (Forest Inventory and Analysis) stands; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/southern/` (13 files), data in `data/southern/`.
- **Comparison with live FVS:** the reference program is `FVSsn_up`. The tiered suite (`test/fixtures/tiered/sn/`) has 12 stands under all 11 regimes: 132 cases, 477,325 compared values of the `.sum` file and the database tables, with no differences in the last complete run (2026-12-29). No differences are exempted: `KNOWN_RESIDUALS.toml` is empty. In the mistletoe, root disease, climate and COVER regimes both programs reject the keyword block.
- **Extensions:** fire and fuels (FFE), ECON and FERTILIZ. Climate-FVS, COVER, mistletoe and root disease are stubs in this FVS variant; FVSjl rejects them with FVS11, as FVS does. The crown fire routine is not used in SN, as in FVS. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** blister rust with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Variant-specific tests:** `test_snt01.jl`, `test_sn_resid_tiered.jl` and the shared engine tests, many of which use SN stands.

SN was the first variant ported. It has no port record; its audits are in [archive/audit](../archive/audit/INDEX.md).
