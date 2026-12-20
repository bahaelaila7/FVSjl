# FVSjl — certification status

_Last updated 2026-12-20 late (master = integ-1220d: + LSTART crown PTBAA / FW2 HTTOT<5 (NC 143/143 sweep residuals), IE post-cut AUTOES fixes, SIMFIRE moisture, CR DVE rounding, keyword ports CWEQN/DEFECT/SPCODES/ALSOTRY/DATASCRN/LOCATE/SPLABEL/AGPLABEL/STANDCN, UT+IE broken-top NORMHT dub; measured on `2a6f94ff`: tiered ALL 0 cells, full `Pkg.test()` 143,607 pass / 0 fail / 0 error / 7 broken; `ut-dub` on top: tiered IE/UT 0, multicycle 350/350, sweep fixtures 225/225). **24 of 24 variants at 0 tiered cells against the upstream-1220 oracles; KNOWN_RESIDUALS.toml is empty; no crash cases.** A keyword-gap audit (2026-12-20) found base keywords FVSjl silently ignored: THINRDSL, THINMIST (+ MISTPREF), CWEQN, DEFECT (western variants applied no defect at all), SPCODES, ALSOTRY, DATASCRN, LOCATE, SPLABEL/AGPLABEL and STANDCN, all now ported; still open: keywords inside IF/THEN (mostly dropped), PTGROUP in SETPTHIN, ORGANON ORIN options, ADDFILE redirect, so the earlier "0 OPEN keyword-coverage entries" claim covered only the keywords the coverage suites exercise. Open beyond the tiered bar: eastern + western FIA full-population sweeps (running), 6 upstream changes not ported because FVSjl does not model them (docs/UPSTREAM_RECONCILE_2026-12.md, class d), BC V2 cycle-1+ growth, tiered coverage of live-cut carbon / OP redwood / BC V2. Roadmap and remaining work: **[ROADMAP.md](ROADMAP.md)**.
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
| Core | SN | 132 | 478,117 | 62 | **0** | 100% | — |
| | IE | 132 | 974,127 | 926 | **0** | 100% | — |
| | EM | 132 | 692,557 | 698 | **0** | 100% | — |
| | BM | 132 | 283,325 | 9,350 | **0** | 100% | — |
| Western | TT | 110 | 511,958 | 53,551 | **0** | 100% | — |
| | NC | 110 | 246,850 | 23,002 | **0** | 100% | — |
| | PN | 110 | 513,395 | 7,888 | **0** | 100% | — |
| | EC | 110 | 317,671 | 24,789 | **0** | 100% | — |
| | WC | 110 | 345,365 | 1,757 | **0** | 100% | — |
| | SO | 110 | 823,342 | 56,238 | **0** | 100% | — |
| | UT | 110 | 520,506 | 43,333 | **0** | 100% | — |
| | KT | 110 | 666,684 | 82,984 | **0** | 100% | — |
| | CR | 110 | 435,352 | 62,672 | **0** | 100% | — |
| | CI | 110 | 216,098 | 3,020 | **0** | 100% | — |
| | AK | 90 | 433,208 | 2,283 | **0** | 100% | — |
| | CA | 100 | 439,154 | 14,475 | **0** | 100% | — |
| | WS | 110 | 564,828 | 29,758 | **0** | 100% | — |
| Eastern | NE | 70 | 468,803 | not measured | **0** | 100% | — |
| | LS | 70 | 397,394 | not measured | **0** | 100% | — |
| | CS | 70 | 433,738 | not measured | **0** | 100% | — |
| | ON | 60 | 361,198 | not measured | **0** | 100% | — |
| ORGANON | OC | 100 | 197,907 | not measured | **0** | 100% | — |
| | OP | 100 | 177,064 | not measured | **0** | 100% | — |
| Canada | BC | 90 | 1,971,925 | not measured | **0** | 100% | — |

Totals: all 24 variants at 0 of 12,470,566 cells against the upstream-1220 oracles (integ-1220 `f52c1bb7`, /workspace/.postswap/tiered_integ1220.tsv; cell counts /workspace/.postswap/denom_integ1220.tsv — counts moved because the new oracles add 100 BC/ON metric fire tables and the `LocationCode` column). Before the re-bless: 0 against the previous oracles (west-tail-4, /workspace/.postswap/wt4/all_final2.tsv). The last 176 cells (UT 71, WS 53, SO 33, WC 9, EC 4, KT 3, AK 2, PN 1 on master `03c79029`) closed in west-tail-4 rounds 1-4; the allowlist has no entries left.

CS/LS/NE/OC/OP/ON entered the tiered suite on 2026-10-05; before that they were validated only by shipped-test goldens,
keyword-coverage tests and (CS/LS/NE) the FIA full-population `.sum` sweep, which a per-cell tiered comparison is much
stricter than.

## Pending integration

None merged-pending. In progress (subagents): `ev-gap` (keywords inside IF/THEN, PTGROUP in SETPTHIN, event-monitor variables,
ORGANON ORIN) and `crown-resid` (EM crown + EM broken-top stands, WC/CA redwood cycling crown, IE broken-top EstHt).

Last integration: `integ-1220d` (2026-12-20 late) =
- `rw-smalltree` — LSTART crown PTBAA from the current-dbh DENSE pass (NC/PN/WS/CA/OP/OC/WC), NVEL profile.f:117 HTTOT<5 strict
  (all 143 remaining NC sweep divergences bit-exact), IE post-cut AUTOES prep/ESB/SHORTY fixes, SIMFIRE moisture sentinel,
  CR DVE board-foot rounding.
- `kw-gap` — CWEQN, DEFECT + the western defect pass, SPCODES, ALSOTRY (stock FVS SIGSEGVs on it; goldens from a one-line-fixed
  private build), DATASCRN + intree DBH/HT dubs, LOCATE, SPLABEL/AGPLABEL, STANDCN, PTGROUP parse; SpeciesFIA padding.
- `ut-dub` — UT and IE cratet live-tree height dub uses the BLOCKDATA HT1/HT2 Wykoff (broken-top NORMHT was wrong: UT juniper
  59.7 vs 25.1 ft, IE PP ~38 vs ~61 ft).

Previous: `integ-1220c` (2026-12-20 night) =
- `nc-crown` — nc/crown.f:202-203 Weibull B≥3 / C≥2 floors (NC dense stands took the +1%/yr crown cap instead of −1%/yr).
- `pb-followup` — dense.f history-9 backdated-DBH zeroing; REAL ALOG/EXP via glibc logf/expf in CR/UT/BC-V2/EM/IE/SN paths.
- `thin-species` — THIN*/SPECPREF/SPLEAVE/SPGROUP species fields via SPDECD (alpha codes were read as "all species"); initre.f
  defaults/rejections per THIN* option; STAGE-SDI THINSDI (sdical.f SDICLS) + DO 1100; THINMIST (cuts.f label 450 / DO 850) and
  MISTPREF (miscpf.f) — live in the 19 real-mistletoe variants, inert where base/exmist.f links; test_thin_species 473 +
  test_thinmist 220 vs live.

Previous: `integ-1220b` (2026-12-20 evening) =
- `rden-fix` — THINRDEN faithful cuts.f DO 1100 boundary record (label 955 iterative RDCLS), RDCLS IND1 order + powf, EFF default
  (initre.f opt 124); closes `s25_thinrden`; test_thinrden_boundary (5 live cases; master 10/40 fail).
- `thinrdsl` — THINRDSL + THINPT SETPTHIN attribute 6 (sdical.f RDCLS2/RDSLTR/SILFTY), SPGROUP names in species fields, SETPTHIN
  inventory point ids (POINTREF), BRDEN2/SILVAHFT; test_thinrdsl (40 live FVSne_up cases; 31 wrong before).
- `nc-redwood` — NC redwood PRD = ZRD/XMAXPT (was a 0 placeholder), NC/OP calibration on current DBH, `cor2_of` reading the READCORD
  terms, the DGCONS `ALOG(COR2)` tail in CA/EC/OC/OP/PN/SO/WC, OP red alder COR2; west_sweep fixtures + test_readcord_west
  (64 checks vs live; master fails 34).
- `pb-dig` — all 66 eastern-sweep print_boundary residuals bit-exact: R8/R9 log-top Float32 association, CCF `0.001803*TEMCW**2`,
  CS REGCAL backdated PCT, CORNEW SNP division, glibc expf CON.

## Phase 4 — eastern FIA full-population re-sweep

Restarted from 0 on 2026-12-20 against the upstream-1220 oracles. The 2024 FIA master lost its FVS_STANDINIT_COND
table; the stand table was rebuilt from the December 2026 FIA DataMart (FVS-prep 3.0.1) into a separate database,
so the populations are SN 631,321, NE 169,688, CS 251,266, LS 381,422 (1,433,697 stands). The new release carries
fractional DG/HTG/MORT_MEASURE (remeasurement intervals such as 4.9), which exposed a rounding bug fixed in
`fint-frac`; on the fixed engine the first ~8,000 stands diverge at ~0.05%. Neither the FIADB release notes nor
upstream FVS document the 3.0.1 table changes; FVS itself was unaffected. Cap-and-fix (dig cap 100); a final clean
pass on the frozen final engine follows.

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
| `154edcfb` | 12-20 | integ-1109a: west-tail-4 (24/24 at 0, allowlist empty) + eastern FIA dig round 2 | 142,015 / 0 / 0 / 7 |
| integ-1220 | 12-20 | upstream FVS 5fa2d247 + NVEL 3d9780d reconcile, all goldens re-blessed from `FVS{v}_up`; FIA harness on the restored DB; fractional DG_MEASURE (autcor.f:21) | 142,084 / 0 / 0 / 7 (25 SN tolerance-branch cases + s3_density now strict) |
| oracle-guards | 12-20 | private-oracle crash guards narrowed to upstream's exact crash point (varmrt TEMSUM .EQ. 0, htdbh H-4.5 >= P2; FVS upstream-1220 9f4c056d, sn/ne/cs/ls/cr rebuilt, tiered goldens byte-identical); jl htdbh inverse no longer clamps the non-crash band; CS TEMSUM<0 fixture | 142,097 / 0 / 0 / 7 |
| (integ-1220b) | 12-20 | THINRDEN/THINRDSL, NC redwood + READCORD, eastern print_boundary | 142,594 / 0 / 0 / 7 |
| (integ-1220c) | 12-20 | NC crown floors, hist-9 + logf/expf, THIN* species, THINSDI stage, THINMIST/MISTPREF | 143,315 / 0 / 0 / 7 |
| (integ-1220d) | 12-20 | NC crown PTBAA + FW2, IE estab, keyword ports, UT/IE broken-top dub | 143,607 / 0 / 0 / 7 |

## Oracles

**Current (since integ-1220):** `/workspace/.fvsup/oracles/FVS{v}_up`, all 24 variants built from FVS branch
`upstream-1220` (upstream main 5fa2d247 plus the local call-site patches below, re-applied) and NVEL efa131c
(3d9780d + the fia_rm guard + the r9clark ERRFLG 12 keep-cubic patch). Local crash guards must be no-ops wherever upstream does not crash: since 9f4c056d
(2026-12-20) the July `varmrt.f` guard is `IF(TEMSUM .EQ. 0.)` (it was `.LE.`, which skipped upstream's negative-TEMSUM
NPASS path — FIA CS 286469543489998) and the `htdbh.f` inverse clamps only when `H-4.5 >= P2`; the `.LE.` builds are
kept as `FVS<v>_up.le_guard`. `/workspace/.fvsup/oracles/control/FVS{v}_ctl`
rebuild the previous sources; every re-blessed value was first reproduced by the control build. Per-fixture provenance:
`test/fixtures/tiered/<v>/PROVENANCE.toml`, `test/fixtures/REBLESS_2026-12-20.toml`. The sections below describe the
previous oracle set, which `FIA_ORACLE_SET=old` still selects in the FIA harness.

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
