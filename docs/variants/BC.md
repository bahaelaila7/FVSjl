# BC, British Columbia

_State of 2026-12-29._

15 species. Every part of this variant is ported. It is certified once the final sweep of the FIA (Forest Inventory and Analysis) stands is done; see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md).

- **Code:** `src/variants/britishcolumbia/` (19 files), data in `data/britishcolumbia/`.
- **Comparison with live FVS:** the reference program is `FVSbc_up`. The tiered suite (`test/fixtures/tiered/bc/`) has 10 stands under 9 of the 11 regimes; economics and COVER are not in this FVS program: 90 cases, 1,999,735 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-29). No difference is excused: `KNOWN_RESIDUALS.toml` is empty. The stands come from FVS's own BC test databases, because FIA has no Canadian stands.
- **Extensions:** fire and fuels (FFE), mistletoe (its own model, NEWSPRED), western root disease, Climate-FVS and the crown fire model CFIM (`USECFIM`). COVER, ECON and FERTILIZ give FVS11, as in FVS. The main text report (`.out`) and the DEBUG text are compared line by line in this variant too.
- **Insect and rust models:** Douglas-fir beetle and budworm with FVS's own data; tussock moth, mountain pine beetle, blister rust and Westwide pine beetle with host tables made from those of other variants. Released FVS programs contain none of them; see "Insect models" in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_bc_port_live.jl`, `test_bc_db_live.jl`, `test_bc_brokentop.jl`, `test_bc_crwidth.jl`, `test_bc_dmntrd.jl`, `test_bc_dmtune.jl`, `test_bc_htdub_live.jl`, `test_bcv2sei.jl`; CFIM cases in `test/fixtures/cfim`.
- **Good to know:** For trees of more than 50 logs FVS writes past its arrays; FVSjl gives the volume of a build with arrays large enough. With `DMCAP` below 2 stock FVS stops and FVSjl runs. Both are in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

How the variant was ported, step by step: [the port record](../archive/ports/BC.md).
