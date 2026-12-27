# SN (Southern) variant — status

SN was the first variant ported. It has no port log of its own; its audits are in [audit/](audit/) and its decision flow is in
[DECISION_FLOW.md](DECISION_FLOW.md). For the state of all variants see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md).

## Current state (2026-12-27)

SN is the Southern variant, with 90 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/southern/` (13 files), data in `data/southern/`.
- **Comparison with live FVS:** the reference program is `FVSsn_up`. The tiered suite (`test/fixtures/tiered/sn/`) has 12 stands under all 11 regimes: 132 cases, 478,117 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty. In the mistletoe, root disease, climate and COVER regimes both programs reject the keyword block.
- **Extensions:** fire and fuels (FFE), ECON and FERTILIZ. Climate-FVS, COVER, mistletoe and root disease are empty stand-ins in FVS here; FVSjl rejects them with FVS11 as FVS does. The crown fire routine is not used in SN, as in FVS. The last FVS programs with insect and rust models (2018) did not include this variant.
- **Tests of its own:** `test_snt01.jl`, `test_sn_resid_tiered.jl` and the shared engine tests, many of which use SN stands.
- **Items the audits call open, now closed:** the deferred list at the top of [audit/INDEX.md](audit/INDEX.md): SNAGBRK and SNAGDCAY (`test_carbon.jl`), TCONDMLT point weights (`test_tcondmlt.jl`), stands with one tree record (`structure_stage.jl`), log-graded revenue (`test_econ_logs.jl`), NOHTDREG (`test_nohtdreg.jl`), and the COMPRESS eigenvalue routine, now a direct port of `eigen.f` (`compress.jl`).
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report of it (`run_keyfile(...; output = :out)`). The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** nothing else specific to this variant was found. The gaps that all variants share are in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".
