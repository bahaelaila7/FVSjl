# UT (Utah) variant port — audit log

> **Historical record** (last worked on 2026-08-07). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md) and [ROADMAP.md](ROADMAP.md).

## Current state (2026-12-27)

UT is the Utah variant, with 24 species. Growth, mortality, volume and the extensions listed below are ported. It is not certified yet: FVS's main text report (`.out`) is not written yet, and the full test suite and the final sweep of FIA (Forest Inventory and Analysis) stands wait for it.

- **Code:** `src/variants/utah/` (13 files), data in `data/utah/`.
- **Comparison with live FVS:** the reference program is `FVSut_up`. The tiered suite (`test/fixtures/tiered/ut/`) has 10 stands under all 11 regimes: 110 cases, 520,506 compared values of the `.sum` file and the database tables, none different in the last complete run (2026-12-25). No difference is excused; `KNOWN_RESIDUALS.toml` is empty.
- **Extensions:** fire and fuels (FFE), dwarf mistletoe, western root disease, Climate-FVS, COVER, ECON and FERTILIZ. Insect and rust models that FVSjl runs: Douglas-fir beetle and mountain pine beetle (rate of loss). Stock FVS rejects these blocks; see "Insect models" in [FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md).
- **Tests of its own:** `test_ut_mortality.jl`, `test_ut_sprout.jl`, `test_ut_crwidth.jl`.
- **Items the record below calls open, now closed:** the low diameter growth of dense woodland: stand 434206325489998, measured in the log, was equal to live FVS in the sweep of 2026-12-20.
- **Still open, text report (`.out`):** FVSjl writes only the Stand Carbon Report, the cover tables and the root disease tables of it (`run_keyfile(...; output = :out)`). The rest is planned in phase 4 of [ROADMAP.md](ROADMAP.md) and is needed for certification.
- **Also still true today:** nothing else specific to this variant was found. The gaps that all variants share are in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md), "What is not covered".

## Port record

## 2026-08-06 — #147 VERIFIED FIXED (woodland mortality bit-exact); SEPARATE woodland-DG lead surfaced
Bounded verification of the #147 "UT dense woodland-seedling mortality OVER-KILL ~4×" (tracker still shows pending;
dense-seedling campaign memory says fixed). ut_sub.db has no Gambel-oak(814) but holds the SAME woodland mortality
class — dense pinyon-juniper. Densest stand 434206325489998 (11695 TPA of tiny woodland stems, BA 54), aligned
NUMCYCLE 10, jl vs live FVSut:
  TPA **BIT-EXACT all 9 cycles** (11695→10068 = live exactly; live gently self-thins −14%). ⇒ the ~4× over-kill is
  GONE — #147 mortality is FIXED/verified. Tracker "pending" is STALE.
★ SEPARATE observation (NOT #147, which is mortality): jl BA runs LOW and compounds — 54→**49** vs live 54→**71** by
2095 (jl −31% BA; QMD jl 0.94" vs live 1.14"). TPA identical ⇒ this is a woodland small-tree DIAMETER-GROWTH
under-growth, not mortality. It is a more-severe manifestation of the known UT "multi-cycle BA tail ~−7% by 2090"
(utt01) on a VERY dense PJ stand (11695 TPA). Candidate causes (next session, if pursued): woodland/PJ small-tree DG
(regent/SMDGF) under-prediction on dense sub-1" stems, or a #150/#153-crown-init residual specific to very-dense
woodland. Bounded lead, DISTINCT from #147 (mortality, resolved) — worth a dedicated woodland-DG measurement, low
priority (woodland BA, not mortality; and PJ volume is the DVEW tail already noted). No jl change this session; the UT
port is untouched, so this BA-DG tail is pre-existing.

## SDI-gate tem 35000-cap bug — FIXED (2026-08-07, commit 7ce8f1f, cluster w/ EM 04b15e6)
UT self-thin SDI-in-effect gate `tem` omitted the min(·,35000) cap (ut/morts.f). For UT dq10 IS the
Zeide DR10, so `tem = t55d10` fixes both the missing cap and the correct Zeide d10 basis. On ultra-dense sub-1"
cohorts the uncapped tem ≫ tt → wrong background fallthrough → self-thin under-kill. VALIDATED no-regression:
utt01 TPA bit-exact vs live oracle (fix inert for QMD>~0.9").
