# FVSjl — roadmap

_Last updated 2026-12-29. Current numbers: **[CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md)**. Method:
**[DOCTRINE.md](../design/DOCTRINE.md)**. Finished work and old estimates: [INTEGRATION_HISTORY.md](INTEGRATION_HISTORY.md)._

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
| 4 | Certification pass: initial FIA sweep (done: 72% of 2.1M stands, stopped 2026-12-23), then finish every code item, then one final FIA sweep of all variants on the frozen engine, close or justify each OPEN/CORNER entry, full suite on the final tip | **in progress**: all 135 code items are ported and the faults found by the pilot of the sweep are repaired (2026-12-29). Next the one final sweep. See "Phase 4" below |
| 5 | Refactor to a cleaner design (jl-vs-jl bit-identity snapshots + oracle fast tier + coverage + mutation + thread-determinism as the net) | after phase 4. Includes code that Julia can compile completely in advance (`--trim`), for a library of a few MB: 506 places are to be changed |

**Versions.** 0.4.0 is phase 4: the first release, made from master before the final sweep. 0.4.1 was not published. 0.4.2 contains the corrections from the pilot of the final sweep, FVS restart files,
the map of FIA stands and a build without a Fortran compiler. 0.4.3 contains corrections of the web app only, and 0.4.4 the corrections from the trials of the sweep. Each further round raises the last number. Changes are listed in [CHANGELOG.md](../../CHANGELOG.md).

## Phase 4 — remaining work, in order

Done: an initial certification sweep of the FIA stands, stopped on 2026-12-23 at 72% of 2.1 million stands. It showed what to
fix; it is not certification evidence, because the code has changed since.

1. **Code items** (135, done): 77 items had been collected up to 2026-12-27. On that day the project owner added the main text report
   (`.out`) to the scope, because it shows how the processes ran: calibration factors, the activity log, distributions, sample
   trees, fire and regeneration tables. Its sixteen items are ported and compared on 423 cases (`test/integration/test_report.jl`).
   Also added by the project owner on that day, and now in the code:
   1. the text files of the blister rust model
   2. complete landscape runs (PPE)
   3. repair of the insect models that FVS switched off: tussock moth, POPDYN, GENDEFOL, SETPRBIO; BMIN in landscape runs; with bug report drafts for FVS
   4. ORGANON model type 4 (red alder plantations) and the leftover sawlog volume of western runs
   5. the text of the DEBUG keyword (2026-12-28)
   6. FVS's command line, stop points and restart, and shared libraries with the names of FVS's own routines (2026-12-28)
   7. answers where live FVS has none: two volume equations, BC trees of more than 50 logs, insect models in more variants (2026-12-28)
   8. NUMTRIP in OC and OP, and the order of cards and events in one year (2026-12-29)
   9. restart files that FVS and FVSjl can exchange, in both directions ([RESTART_FILES.md](../guide/RESTART_FILES.md), 2026-12-29)

2. **Revision of the final tests** (done): each code item, keyword, table and report has a test, listed in [TEST_MAP.md](../testing/TEST_MAP.md) with what the test compares
   and whether breaking the source line on purpose made it fail.
3. **Final merge** (done 2026-12-29): one uninterrupted full suite and the tiered suite for all variants, docs, master.
4. **Pilot of the sweep** (done 2026-12-29): 2,400 stands with random mixes of keywords in all variants; the faults it found are repaired.
5. **One final certification sweep** of the FIA stands on that frozen engine. A trial was completed on 2026-12-30, extended to @@N@@ runs and repeated on the code of 0.4.4 on 2027-01-02: all @@E@@ runs that both programs can complete are equal ([CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md)). The [cases that it had left open](../testing/FINAL_SWEEP.md#the-16-open-cases-of-the-trials) are settled there too. Next, the lines of FVS and FVSjl that the cases reach are measured, and cases are added for those that none reaches. A rehearsal with about 1,000 new runs follows, and then the sweep itself with up to 210,000 stands (10 percent of the inventory), chosen to be as different as possible and to engage every extension. The runs also record which functions they compile: this gives the list for the compiled library and the container, and the smallest
   set of stands that reaches every one of them, as a short test suite. A stand that times out or crashes is a dig item, not a skip:
   the VARMRT endless loops had been recorded as timeouts.
6. Close what the sweep finds, re-check the corner entries, and certify.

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
