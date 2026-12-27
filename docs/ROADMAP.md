# FVSjl — roadmap

_Last updated 2026-12-27. Current numbers: **[CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md)**. Method:
**[DOCTRINE.md](DOCTRINE.md)**. Finished work and old estimates: [INTEGRATION_HISTORY.md](INTEGRATION_HISTORY.md)._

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
| 4 | Certification pass: initial FIA sweep (done: 72% of 2.1M stands, stopped 2026-12-23), then finish every code item, then one final FIA sweep of all variants on the frozen engine, close or justify each OPEN/CORNER entry, full suite on the final tip | **in progress**: the first 77 code items are done (2026-12-27); the main text report was added that day (16 items). Then the full suite and the one final sweep. See "Phase 4" below |
| 5 | Refactor to a cleaner design (jl-vs-jl bit-identity snapshots + oracle fast tier + coverage + mutation + thread-determinism as the net) | after phase 4 |

## Phase 4 — remaining work, in order

Done: an initial certification sweep of the FIA stands, stopped on 2026-12-23 at 72% of 2.1 million stands. It showed what to
fix; it is not certification evidence, because the code has changed since.

1. **Code items**: the 77 items collected up to 2026-12-27 are done. On that day the project owner added the main text report
   (`.out`) to the scope, because it shows how the processes ran: calibration factors, the activity log, distributions, sample
   trees, fire and regeneration tables. Sixteen items:
   1. live reference reports for every tiered case, and the comparison
   2. page headers, order of the tables, warning and error lines
   3. calibration statistics
   4. stand composition table
   5. sample tree and stand attribute table
   6. summary statistics table
   7. activity schedule and activity summary
   8. options selected by default: design, site, maximum stand density, volume equations, forest code messages
   9. echo of the base keywords
   10. echo of the database keywords
   11. echo of the extension keywords
   12. fire tables: burn conditions, consumption, mortality, fuels, snags, potential fire, soil heating, harvested carbon
   13. regeneration report
   14. other extension tables: mistletoe, economics, climate, structure, cruise statistics, insects
   15. ORGANON tables (OC, OP)
   16. metric reports (BC, ON)
2. **Final merge**: one uninterrupted full suite and the tiered suite for all variants, docs, master.
3. **One final certification sweep** of the FIA stands on that frozen engine. A stand that times out or crashes is a dig item, not a skip:
   the VARMRT endless loops had been recorded as timeouts.
4. Close what the sweep finds, re-check the corner entries, and certify.

Out of scope: ACD (Acadian), a separate variant in the FVS tree that the project owner decided to leave out.
What is not covered is listed in [CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md).

## How work lands (the gate)

1. A fix is measured against the live oracle and committed with the Fortran file:line it follows, plus a live-fixture
   regression test.
2. Branches are combined on an `integ-*` branch with `git merge --no-ff` (never cherry-pick or rebase); conflicts that
   are two ports of one Fortran mechanism are resolved to one implementation.
3. Tiered ALL is measured on the combined tip, the allowlist is reconciled from that measurement (stale entries
   dropped; caps raised only with the measured reason), and the TOML is parsed with `tomllib`.
4. The full `Pkg.test()` runs on that exact commit; failures are compared by name with the previous green run. Any new
   failure is traced to a cause before merging — a test is changed only when a live measurement shows the old
   expectation was wrong.
5. Master only moves by `--no-ff` merge of a green integration branch.

## Risks

1. **The final sweep may find new faults.** The tiered stands are a sample. The first sweep covered 72% of 2.1 million stands and
   turned up faults that the fixtures did not show, and the code has changed since. A fault found by the final sweep is fixed,
   and the stands it can affect are run again.
2. **Rare paths.** Keywords and combinations that no FIA stand uses are covered only by the test fixtures.
3. **Integration cost.** All 24 variants share engine code, so a fix there needs the full suite and all tiered variants before it
   reaches master.
