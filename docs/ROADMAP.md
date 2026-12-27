# FVSjl — roadmap

_Last updated 2026-12-25. Current numbers: **[CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md)**. Method:
**[DOCTRINE.md](DOCTRINE.md)**. (Supersedes the per-cluster scoping docs `WESTERN_UNPORTED_VARIANTS_ROADMAP.md`,
`WESTERN_ROLLOUT_GOAL.md`, `CS_GOAL.md`/`LS_GOAL.md`/`NE_GOAL.md`, whose port phases are complete.)_

## Goal

Every one of the 24 FVS variants certified as a drop-in replacement: the tiered suite shows zero unexplained cells
(every residual fixed or measured to a named primitive) and the full test suite is green on master. After that, the
code is refactored to a cleaner design with the tiered suite as a lock-step safety net.

## Phases

_The README shows this table as a checklist ("Roadmap progress"): change both together._

| # | Phase | State |
|---|---|---|
| 1 | Port every variant's base model + extensions | **done** |
| 2 | Tiered suite with live goldens for every variant | **done** 2026-10-05 (CS/LS/NE/ON/OC/OP were the last six; BC on 10-04) |
| 3 | Drive every variant's tiered cells to zero or to named corners | **done** 2026-11-09 (integ-1109a: 24/24 at 0, allowlist empty; merged to master 2026-12-20) |
| 4 | Certification pass: initial FIA sweep (done: 72% of 2.1M stands, stopped 2026-12-23), then finish every code item, then one final FIA sweep of all variants on the frozen engine, close or justify each OPEN/CORNER entry, full suite on the final tip | **in progress** — code items first, ONE certification sweep after (user, 2026-12-23: no sweep/resweep cycles). See "Phase 4" below |
| 5 | Refactor to a cleaner design (jl-vs-jl bit-identity snapshots + oracle fast tier + coverage + mutation + thread-determinism as the net) | after phase 4 |

## Phase 4 — remaining work, in order

Done: an initial certification sweep of the FIA stands, stopped on 2026-12-23 at 72% of 2.1 million stands. It showed what to
fix; it is not certification evidence, because the code has changed since.

1. **Code items**: the 2026-12-24/25 integration is merged. What is left is listed under "Known open items" in
   [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md): USECFIM/CFIMCALC in BC and ON. After that, before the
   sweep: a check of other FVS-related repositories for bugs that apply here.
2. **Final merge**: one uninterrupted full suite and the tiered suite for all variants, docs, master.
3. **One final certification sweep** of the FIA stands on that frozen engine. A stand that times out or crashes is a dig item, not a skip:
   the VARMRT endless loops had been recorded as timeouts.
4. Close what the sweep finds, re-check the corner entries, and certify.

Out of scope: ACD (Acadian). It is a separate variant in the FVS tree and the user decided to leave it out.

## Phase 3 (done) — work list, kept for reference

Priority set by the user on 2026-10-05: **eastern variants first** (CS, LS, NE, ON). CS/LS/NE reached 0 the same day; ON is the remaining eastern item. Subagents (max two, Opus) run per the 2026-11-09 rule; the coordinator re-measures and reviews every branch before integration.

| Priority | Variants | Off / compared | What is known | Estimate |
|---|---|---|---|---|
| ✔ | CS, LS, NE | **0** / 1.28M | done 2026-10-05 (on integ-1006a; lands with its merge) | — |
| ✔ | ON | **0** / 358k | done 2026-10-07 together with the eastern keyword-coverage suites (0 OPEN entries) | — |
| ✔ | OC, OP | **0** / 193k, **0** / 173k | OC startup DG calibration (oc/dgdriv.f) never runs; OP FVS-native paths use Julia math where op/*.f call glibc expf/logf/powf | 3–5 days, in parallel |
| ✔ | Western tail (was UT 71, WS 53, SO 33, WC 9, EC 4, KT 3, AK 2, PN 1) | **0** / 6.0M | closed on `west-tail-4` 2026-11-09 (tiered ALL 0 in all 24 variants, allowlist empty) | — |
| ✔ | BC | **0** / 1.97M | post-fire down-wood carbon (+40% ten years after a burn) | <1 day |

Found outside the tiered fixtures during west-tail-4 (fixed with live-golden tests in test/unit/test_west_tail4.jl): FFE
harvested-wood-products carbon after a live cut (per-variant FAPROP, FMSVL2 FATE volume, fmcba ICHABT) — the tiered
regimes never cut live trees with CARBREDB on; OP redwood (FVS-native DGF/REGENT/crown, no RW in the OP fixtures); BC V2
LSTART crown dub (BC fixtures are V3). Both
items left open there are closed: BC V2 stands (test_bcv2sei) and OP RW regeneration and small-tree calibration (op_rwcal).

Shared items found during phase 3, owned by the western-tail round: FVS_Carbon `Total_Removed_Carbon` never written
(BIOREM(2) harvest terms); FLAMEADJ with FLMULT≠1 skipped the crown-fire path; SO activity-fuel consumption; EC/NC/WC
root-disease cycle-1 WK1; EM NOAUTOES+PLANT planted birth heights; remaining `NORMHT*0.01` sites.

## Timeline (history; the FIA sweeps below were stopped on 2026-12-23 and are replaced by the one certification sweep)

| | Estimate (2026-10-07; re-based 2026-12-20 below) |
|---|---|
| Phase 3 complete (western tail 176 cells) | 1–2 days |
| Eastern FIA re-sweep + digs | ~2.5–3 days at the current ~10,000 stands/hour/lane (lane C, LS+CS, is the long pole; it is split when lane B finishes) |
| Western FIA re-sweeps on the final engine, CORNER re-audit, final full suite | +1–2 days |
| **Certification** | **~4–6 days from 2026-10-07** |
| Phase 5 refactor | +1–2 weeks |

Re-based 2026-12-22: FIA sweeps ~39% of 2.10M stands. Eastern 42% (CS 75%, SN 44%, LS 36%, NE not started; recent batches
0 divergent) — about a day at ~8k stands/hour/lane. Western 34% (BM/CA/EC/NC/PN/TT/WC/UT complete; CI nearly; CR 20%; EM, AK,
IE, SO, WS not started) — restarted on the strict oracles after integ-1222. Then: extension-regime backfill for stretches
swept none-only, the CORNER re-audit, the final clean pass and full suite.

History of the estimate: ~2–3 weeks (2026-09-28, before the API outage), 1.5–2.5 weeks (2026-10-04 restart),
5–9 days (2026-10-05), 3–6 days (2026-10-06). The tiered work is almost done; the long pole is now the FIA
full-population sweep throughput (1.47M eastern stands on a shared machine) and the digs it turns up — round 1 found
five real eastern bugs plus the same two in NC/UT, none of which the tiered fixtures exercised.

## Risks

1. **ON and the ORGANON variants (OC/OP)** are the least predictable: ON's FFE is a full subsystem port, and ORGANON
   has been hard every time it was touched.
2. **Integration cost.** Several work streams touch the shared engine (FFE, mortality, volumes), so each merge brings
   out cross-branch interactions. Each is caught by the tiered + full-suite gate before master, but each costs an
   extra ~1 h suite run (more when the machine is saturated by concurrent sweeps).
3. **Diminishing returns.** What remains is increasingly last-digit Float32 drift and rarely exercised paths; each fix
   moves fewer cells, and some residuals may end as measured CORNERs rather than fixes.
4. **Coverage beyond the fixtures.** The tiered stands are a stratified sample. Phase 4 includes re-running the FIA
   full-population sweeps on the final engine for the variants that have FIA plots.
