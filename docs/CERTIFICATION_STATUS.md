# FVSjl — certification status

_Last updated 2026-12-20 (master = integ-1109a: west-tail-4 + fia-east-2 eastern FIA dig round 2; measured on the merged tip `75893c00`: tiered ALL 0 cells, full `Pkg.test()` 142,015 pass / 0 fail / 0 error / 7 broken). **24 of 24 variants at 0 tiered cells; KNOWN_RESIDUALS.toml is empty; no crash cases; 0 OPEN keyword-coverage entries.** Open beyond the tiered bar: eastern FIA full-population sweep ~60% (13 queued digs from the pre-round-2 engine), BC V2 cycle-1+ growth, tiered coverage of live-cut carbon / OP redwood / BC V2, and reconciliation with upstream FVS (14 commits to 2026-12-15) + NVEL (13 commits to 2026-12-16). Roadmap and remaining work: **[ROADMAP.md](ROADMAP.md)**.
Method: **[DOCTRINE.md](DOCTRINE.md)**. Older narrative status (FIA sweeps, extensions, PPE): [PORT_STATUS.md](PORT_STATUS.md)._

## What "certified" means here

A variant is certified when the **tiered suite** (`test/integration/test_tiered.jl`,
[test/harness/tiered/README.md](../test/harness/tiered/README.md)) reports **zero unexplained cells** for it: every
cell of the `.sum` and of every DBS table that live FVS writes, for every stand × regime in its fixture, equals the
live Fortran oracle at print precision — or is an allowlist entry (`test/fixtures/tiered/KNOWN_RESIDUALS.toml`) whose
cause is measured down to a named primitive (`CORNER`). `OPEN` entries are tracked bugs; a variant with OPEN entries
is not certified. The full `Pkg.test()` must be green on the exact master tip.

Fixtures: 10–12 stratified stands per variant (FIA where the variant has FIA plots; FVS's own test databases for BC;
converted neighbour-variant FIA stands for OC/OP/ON), each run under the regimes its oracle build supports — none,
thinbba, salvage, plant (2 date forms), simfire, mistletoe, climate, rootdis, econ, cover — with goldens produced by
the live Fortran (`FVS{v}_g16`, or the private crash-fixed builds listed below).

## Current state (24 variants)

"Off" = tiered cells that differ from live; "compared" = every golden cell checked (`.sum` rows × fields + Σ table
rows × columns; script `/workspace/.postswap/denom.jl`). A crash counts as one off cell, so crash-heavy rows overstate
exactness.

| Group | Variant | Cases | Cells compared | Off (2026-10-04 AM) | Off (master now) | % exact | Where the rest is |
|---|---|---:|---:|---:|---:|---:|---|
| Core | SN | 132 | 466,237 | 62 | **0** | 100% | — |
| | IE | 132 | 971,091 | 926 | **0** | 100% | — |
| | EM | 132 | 690,049 | 698 | **0** | 100% | — |
| | BM | 132 | 280,949 | 9,350 | **0** | 100% | — |
| Western | TT | 110 | 511,958 | 53,551 | **0** | 100% | — |
| | NC | 110 | 245,530 | 23,002 | **0** | 100% | — |
| | PN | 110 | 509,215 | 7,888 | **0** | 100% | — |
| | EC | 110 | 314,151 | 24,789 | **0** | 100% | — |
| | WC | 110 | 341,295 | 1,757 | **0** | 100% | — |
| | SO | 110 | 819,712 | 56,238 | **0** | 100% | — |
| | UT | 110 | 517,866 | 43,333 | **0** | 100% | — |
| | KT | 110 | 665,474 | 82,984 | **0** | 100% | — |
| | CR | 110 | 431,194 | 62,672 | **0** | 100% | — |
| | CI | 110 | 214,008 | 3,020 | **0** | 100% | — |
| | AK | 90 | 431,138 | 2,283 | **0** | 100% | — |
| | CA | 100 | 434,154 | 14,475 | **0** | 100% | — |
| | WS | 110 | 560,098 | 29,758 | **0** | 100% | — |
| Eastern | NE | 70 | 461,313 | not measured | **0** | 100% | — |
| | LS | 70 | 392,704 | not measured | **0** | 100% | — |
| | CS | 70 | 427,228 | not measured | **0** | 100% | — |
| | ON | 60 | 357,738 | not measured | **0** | 100% | — |
| ORGANON | OC | 100 | 192,907 | not measured | **0** | 100% | — |
| | OP | 100 | 173,264 | not measured | **0** | 100% | — |
| Canada | BC | 90 | 1,968,465 | not measured | **0** | 100% | — |

Totals: all 24 variants at 0 (west-tail-4, /workspace/.postswap/wt4/all_final2.tsv). The last 176 cells (UT 71, WS 53, SO 33, WC 9, EC 4, KT 3, AK 2, PN 1 on master `03c79029`) closed in west-tail-4 rounds 1-4; the allowlist has no entries left.

CS/LS/NE/OC/OP/ON entered the tiered suite on 2026-10-05; before that they were validated only by shipped-test goldens,
keyword-coverage tests and (CS/LS/NE) the FIA full-population `.sum` sweep, which a per-cell tiered comparison is much
stricter than.

## Pending integration

| Branch | Content | State |
|---|---|---|
| `west-tail-4` | the last 176 western cells (all closed), OP redwood growth, BC V2 LSTART crown dub, FFE harvested-wood-products carbon (per-variant FAPROP, FMSVL2 FATE volume, ICHABT) | ready to integrate (tiered ALL 0; full suite see branch report) |
| `fia-east-2` | eastern FIA sweep round 2 digs | Sonnet agent working |

## Phase 4 — eastern FIA full-population re-sweep

Every FIA stand of the four eastern variants (1,472,391: SN 637,641, NE 178,149, CS 255,952, LS 400,649), `.sum` vs the
live stock oracle, cap-and-fix (dig cap 100). Three lanes; on 2026-10-07 ~04:00 SN had 64,618 ledger rows and LS ~49,000 stands; NE and CS had
not started. Of the SN stands so far, ~94% were bit-exact, ~6% differed only at print rounding and ~0.8%
were material — on the round-1 engine, so provisional. Round 1 (above) fixed 21 of 22 SN and 15 of 18 LS dig stands;
round 2 is re-classifying the material rows on the fixed engine. A final clean pass on the frozen final engine follows.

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

Recent examples of what step 4 caught before master: an FMMAIN pass running ahead of the mistletoe spread (snag
random draws 275 early), ON emptied-record merch volume overwritten by a generic PROB=0 rule, a closure that boxed
captured variables and made SN/NE/CS/LS mortality allocate 471 KB/cycle, and an out-of-bounds species-table read in
KT volume setup.

## Integration history since the 2026-09-28 → 10-04 outage

| Master | Date | What landed | Suite (pass / fail / err / broken) |
|---|---|---|---|
| `279c33b0` | 10-04 | BM regime residuals (`bm-resid`) | 123,953 / 0 / 0 / 23 |
| `ca2483b9` | 10-04 | western shared round 2 | 123,957 / 0 / 0 / 23 |
| `fbf0d819` | 10-04 | CORE round 1 | 124,365 / 0 / 0 / 23 |
| `cb83ec2b` | 10-04 | western crash sweep (180 → 0 crashes) | 138,198 / 0 / 0 / 22 |
| `6c98a149` | 10-05 | KT/WS/CA/AK + TIMEINT 5 | 138,331 / 0 / 0 / 22 |
| `e869f8f5` | 10-05 | western round 3, KT/WS/CA/AK/BC round 2, CORE round 2 | 139,448 / 0 / 0 / 21 |
| `bb2f1f8a` | 10-05 | western round 4 + FMMAIN after MISTOE | 139,495 / 0 / 0 / 20 |
| `f0272193` | 10-05 | all 24 variants in the tiered suite + CORE round 3 (core at 0) | 139,553 / 0 / 0 / 19 |
| `d93375d5` | 10-05 | BC (→ 55), CS/LS/NE (→ 0), status/roadmap docs | 139,622 + 8 promoted improvements |
| `c231a155` | 10-06 | ON (→ 2), OC/OP round 1; no crash case in any variant | 140,340 / 0 / 1 stale test (fixed) |
| `810f78e7` | 10-06 | OC 955, OP 2,092 (ORGANON round) | 140,367 / 0 / 0 / 12 |
| `51a539b9` | 10-06 | western tail → 253, BC 8; all test files registered | 140,367 / 0 / 0 / 12 (+7 newly registered files pass) |
| `6a81e8ec` | 10-06 | OC/OP/CA → 0 (14 variants at 0) | 140,647 / 0 / 0 / 12 |
| `afe0f659` | 10-07 | eastern extension coverage, ORGANON TIMEINT>5, western round 3; BC, ON → 0 (16 variants at 0) | 141,846 / 0 / 0 / 43 |
| integ-1007a | 10-07 | eastern FIA sweep round 1 + NC/UT morts + all 36 kwcov OPEN entries closed; 67 allowlist caps tightened | 141,933 / 0 / 0 / 7 (3 test_west_tail expectations promoted to all-cells-exact) |

## Oracles

The CS/LS/NE/SN goldens are reproduced byte-for-byte by a stock-flag (-O0) rebuild of the current buildDir sources
(`/workspace/.{cs,ls,ne,sn}work/tiered/FVS*_tiered`, audit §9). The CS/LS "oracle object skew" corners were a jl defect:
the buildDir objects had been hand-recompiled with optimisation in July, folding `X**2.0` to `X*X`; jl now follows the
stock build (powf).

Shared live oracles: `/workspace/.{v}work/FVS{v}_g16` (gfortran-16 rebuilds of each variant's buildDir; CR
`FVScr_clean`, KT `FVSkt_clean`). Private relinks used for goldens where the shared binary crashes — each is the shared
build's objects plus a call-site patch, documented in `/workspace/ORACLE_SOURCE_AUDIT_2026-09-19.md`:

| Oracle | Patch | Audit § |
|---|---|---|
| `/workspace/.bcwork/dbfix/FVSbc_dbfix` | DBSTREESIN 34-argument call (every DB tree read segfaulted); CFTOPK SCF argument (FFE/top-kill SIGFPE) | 7 |
| `/workspace/.ocwork/tiered/FVSoc_tiered`, `/workspace/.opwork/tiered/FVSop_tiered` | ORGANON mortality underflow trap after heavy thins | 8 |
| `/workspace/.onwork/tiered/FVSon_tiered` | FMSVL2 / CFTOPK argument lists (SIGSEGV, garbage top-kill volume) | 8 |
| `/workspace/.{cs,ls,ne,sn}work/tiered/FVS*_tiered` | none — stock-flag rebuild of current sources (verification only) | 9 |

Shared oracle binaries and buildDir sources are never modified without explicit approval.
