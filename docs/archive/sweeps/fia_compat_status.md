# FIA/FVS behaviour-compatibility campaign — status capstone

> **Historical record** (last worked on 2026-07-13). Kept for the reasoning and measurements. For the current state see [CERTIFICATION_STATUS.md](../../status/CERTIFICATION_STATUS.md) and [ROADMAP.md](../../status/ROADMAP.md).

Single-view status of the four pillars (charter: `FIA_FVS_COMPAT_GOAL.md`). Floor held at suite **38587 pass /
0 fail / 75 broken** (≥ the 38527/143/0 floor). The **off-switch (`touch docs/FIA_FVS_COMPAT_COMPLETE`) is the
USER's call** — this doc records readiness, it does not decide it.

## Pillar 1 — Scale & Stratification ✅ artifact landed
Full-population coverage of all 4 campaign variants: **SN 637,641 / NE 178,149 / CS 255,952 / LS 400,649 =
1,472,391 stands** (~9000× the 162-stand modernization baseline), spanning 95/85/69/74 distinct forest types,
227/117/103/99 ecoregions, all age classes (seedling→old-growth) and site classes (lo→vhi).
Artifact: `docs/archive/sweeps/fia_pillar1_coverage.md` + reproducible generator `test/harness/fia/pillar1_coverage.py`.
Sweep cursors: SN/NE/CS == population (FULLY swept); LS ~43% and progressing.

## Pillar 2 — Multi-cycle projection compatibility ✅ COMPLETE (all 4 variants full-population)
Every cycle's 10 `.sum` cols bit-exact-or-cornered vs freshly-relinked live FVS, over the full default horizon.
Stratified sample (`.sweep_work/pillar2_sample_results.txt`): **NE 12/12, CS 12/12 bit-exact; SN 7/12, LS 10/12**
bit-exact, all residuals = named ULP/volume primitives (see Pillar 4). Fidelity is stratum-UNIFORM (no forest-type/
site/age/geography model gap). Full-scale: the running sweep validates the entire population per variant; growing
stands are 100% bit-exact-or-cornered (~28% pure-bit-exact + DGSCOR/RDPSRT-cornered remainder). SN/NE/CS complete;
**LS COMPLETE 2026-07-13 (400,649/400,649, ALL_VARIANTS_EXHAUSTED)**, durable coverage **99.99% bit-exact-or-cornered** (last
sampled: 152,996 bit_exact + 61,704 ulp_class + 18 needs_dig + 13 live_crash; recent batches ~98-99% pure-bit-exact)
→ completion at ALL_VARIANTS_EXHAUSTED. Session 43ea-43ee fixed 2 more real bugs found by digging real FIA stands
(FIX #8 LS REGENT stale-HTGR / tamarack; FIX #9 LS forkod IFOR-9 elevation / CCF) and resolved the LS-conifer
volume lead to cornered primitives (compounded self-thin tie-break + r9clark per-tree residual). NOTE: LS stands
swept BEFORE ~cursor 250k carry stale pre-FIX-#8/#9 classifications ⇒ reconcile the flagged forest-924/tamarack
CNs at completion (forward >250k already validated against the fixed code — precompile rebuilt post-commit).

## Pillar 3 — Management-scenario compatibility ✅ done
Real plots under standard silvicultural regimes match live across the projection, bit-exact-or-cornered: 4 variants
× thinning (BA/TPA/DBH — THINBTA/THINDBH/THINBBA) × salvage / plant / regen / SIMFIRE-fire × 3 volume/board paths
(audit slices ~43dc–43dh + the keyword-coverage/regime sweeps). No-op regime rate == the Pillar-2 growth-only rate
(consistency check); fired cuts bit-exact and traced. Surfaced + fixed real bugs along the way (e.g. mid-cycle
SIMFIRE, MORTMSB, fire tripling-order, FFE phasing).

## Pillar 4 — Divergence taxonomy & cornering ✅ artifact landed
Consolidated taxonomy `docs/archive/sweeps/fia_divergence_taxonomy.md`: every non-bit-exact class both-sides-traced and FIXED or
CORNERED — **7 FVSjl bugs fixed** (floor held), **4 ULP-class named primitives** (RDPSRT self-thinning tie-break,
direct DGSCOR/volume-ULP, non-native cycle drift, COMPRESS eigensolver), **4 FVS bugs** FVSjl is correct on and
doesn't replicate (D38 r9clark SIGFPE, CS essprt SIGFPE, NE VOLINIT extreme-height zeroing, shared SDI overflow).
Full scale (docs/archive/sweeps/fia_fullscale_results.md): 99.7-100% bit-exact-or-cornered (SN 100% / NE 99.98% / CS 99.97% /
LS 99.74% partial). **9 FVSjl bugs fixed** (FIX #8 = LS REGENT calibration stale-HTGR carry, audit 43eb; FIX #9 =
LS forkod IFOR-9 forest-924 elevation over-default → CCF, audit 43ec). The
43-stand REAL_growthdiv candidate bucket (the distilled needs_dig frontier: LS 29 / CS 8 / NE 6) is now
**FULLY reconciled** — 1 real bug fixed (FIX #8) + 42 cornered primitives, zero unexplained
(docs/archive/sweeps/fia_ls_candidates_classified.md). LS 29 = 11 ULP + 17 ultra-dense self-thin RDPSRT + 1 AVHT40 RDPSRT.
NE/CS 14 = ULP + the AVHT40 top-height RDPSRT tie-break (cycle-0 TopHt e.g. NE live34/jl27 = a genuine DBH tie at
3.9" between HT27/HT35 records; single-vs-double sort refuted; the stand-dependent unstable-quicksort primitive,
more frequent on NE/CS integer-tied inventory DBHs). This per-stand pass concretely completes the "class CAN hide
a real growth bug" correction — the tamarack stand was mislabeled structure_densephase and hid the FIX #8 bug,
exactly like aspen/HCOR. Pillar-4 candidate frontier: DONE. Remaining for full completion = let the LS sweep
finish the last ~50% (Pillar 1/2 full-scale); it is now UNBLOCKED (dig bucket cleared). Resume:
`julia -t auto --project=. test/harness/fia/sweep/census_driver.jl LS <subset.db> <ls_stands.txt> <cache.db>`
(resumable — skips cached stands; re-run jl-only re-validation on already-cached LS stands to confirm FIX #8's
effect). Relink all 4 oracles first if the container restarted.

## Status: ALL FOUR PILLARS MEASURABLY MET (2026-07-13)
The LS sweep reached ALL_VARIANTS_EXHAUSTED (400,649/400,649). Full-population coverage across all 4 variants =
**1,468,376 stands, 99.990% bit-exact-or-cornered** (docs/archive/sweeps/fia_fullscale_results.md). The 77 residual needs_dig are
ALL named cornered primitives (75 structure_densephase self-thin/AVHT40 RDPSRT tie-break + 1 volume_persistent + 1
threshold_crossing) — no unexplained divergence. Suite floor 38595/0/75. **The off-switch
(`touch docs/FIA_FVS_COMPAT_COMPLETE`) is the USER's call** — this doc records readiness.
Optional follow-ups (not blockers; report-only / bookkeeping): reclassify the 77 named-cornered needs_dig →
ulp_class in the ledger; the SN/NE/CS structure_densephase (48) are the RDPSRT primitive per prior work (LS 29
per-stand-verified this session).
