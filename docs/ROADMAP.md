# FVSjl — roadmap

_Last updated 2026-12-20 (integ-1220). Current numbers: **[CERTIFICATION_STATUS.md](CERTIFICATION_STATUS.md)**. Method:
**[DOCTRINE.md](DOCTRINE.md)**. (Supersedes the per-cluster scoping docs `WESTERN_UNPORTED_VARIANTS_ROADMAP.md`,
`WESTERN_ROLLOUT_GOAL.md`, `CS_GOAL.md`/`LS_GOAL.md`/`NE_GOAL.md`, whose port phases are complete.)_

## Goal

Every one of the 24 FVS variants certified as a drop-in replacement: the tiered suite shows zero unexplained cells
(every residual fixed or measured to a named primitive) and the full test suite is green on master. After that, the
code is refactored to a cleaner design with the tiered suite as a lock-step safety net.

## Phases

| # | Phase | State |
|---|---|---|
| 1 | Port every variant's base model + extensions | **done** |
| 2 | Tiered suite with live goldens for every variant | **done** 2026-10-05 (CS/LS/NE/ON/OC/OP were the last six; BC on 10-04) |
| 3 | Drive every variant's tiered cells to zero or to named corners | **done** 2026-11-09 (integ-1109a: 24/24 at 0, allowlist empty; merged to master 2026-12-20) |
| 4 | Certification pass: re-audit every CORNER entry against the live oracle, close or justify each OPEN entry, FIA full-population re-sweeps, full suite on the final tip | **in progress** — code items first, ONE certification sweep after (user 2026-12-23: no sweep/resweep cycles); integ-1223c (2026-12-23) landed the calibration / ORGANON / CUTS / DO-220 / fire-MortPA items (tiered ALL 0, suite 162,896/0). Open code items: FORKOD FVS03 + per-variant reservation codes + always-written DBS case (in p4-code), CI Region-1 volume (forest 117), KT 621 / OP 800 / SO 799 / ON forest codes, IE AUTALLY divergence, rd/rdrate.f OOB, event-monitor functions, OC/OP ECON per-log volumes, INPFILE, OP SMC. Earlier: upstream FVS 5fa2d247 + NVEL 3d9780d reconciled and every golden re-blessed from the new oracles (integ-1220, 2026-12-20: tiered ALL 0 of 12.47M cells, suite 142,084/0/0/7); 6 upstream changes FVSjl does not model left unported (UPSTREAM_RECONCILE_2026-12.md class d); eastern FIA full-population sweep restarted from 0 on the new oracles and the restored FIA data (FVS-prep 3.0.1, 1.43M stands; fractional DG_MEASURE fix landed); R9CLARK >20-log VOL zeroing kept as an FVS bug (7 stands; jl keeps the volume); integ-1220b (2026-12-20 evening, suite 142,594/0/0/7): THINRDEN/THINRDSL, eastern print_boundary residuals 66/66 bit-exact, western sweep started (NC: redwood PRD + READCORD fixed, dense-stand crown floors); integ-1220c (suite 143,315/0/0/7): THINMIST + MISTPREF ported, THIN* species decode; integ-1220d (suite 143,607/0/0/7): NC sweep residuals 0, CWEQN/DEFECT/SPCODES/ALSOTRY/DATASCRN/LOCATE/labels ported, UT/IE broken-top dub; open: IF/THEN keyword drops, PTGROUP in SETPTHIN, ORGANON ORIN 2026-12-21 integ-1221a: every TT sweep divergence closed (4 TT fixes), shared HTG-missing and TKILL H≥4.5 fixes, keywords inside IF/THEN + event-monitor variables + ORGANON ORIN, EM/WC/CA crown residuals; tiered ALL 0, suite 144,624/0/0/7. 2026-12-21 integ-1221b: MGMTID keyword, cuts.f trivial-remainder cut, esplt2 nonstockable-point IPTIDS; tiered ALL 0, suite 144,708/0/0/7. integ-1221c: UT sweep residue closed (GLIM, PCTRED cap), HTGMULT in 12 western variants, OC Region-5, ORGANON input edits, AK region merch rules, FVS_Stats_*/FVS_Regen_Ingrow; suite 145,221/0/0/7. FIA sweep now interleaves the regime matrix (none / thinbba / plant / simfire + western mistletoe / root disease / climate). integ-1221d: CS >20-log board feet, PN CCF floor + DB site species; suite 145,263/0/0/7. integ-1221e: western multiplier keywords (MORTMULT/REGHMULT/REGDMULT/READCORH), BM SBB cap, WC coefficients; suite 145,808/0/0/7. integ-1221f: western sweep residue (WC/CR/CA incl. simfire/rootdis/plant/mistletoe/thinbba stands) closed; suite 145,905/0/0/7. integ-1221g: eastern sweep residue (SN/CS/LS incl. fire/plant/thin) closed + CS essprt live-crash patch; suite 145,954/0/0/7. integ-1221h: varmrt IFIX-overflow live-crash guard (13 files) + CI/IE/SO/WS/BM/Climate sweep residue; suite 146,088/0/0/7. 2026-12-22 integ-1222: oracles rebuilt as strict upstream (FVS 5fa2d247 + NVEL 3d9780de + only the 15 FVS / 3 NVEL patches reported upstream, upstream makefile flags — no -fno-automatic): 23/24 variants byte-identical on every tiered case, BC changed by design and matched; a signalling-NaN poison build is byte-identical on all 15,990 tiered outputs, so nothing reads an unset local; plus eastern/western sweep residue round 3 (all 102 queued western digs bit-exact); suite 146,152/0/0/7. 2026-12-23 integ-1223: every COMPRS extension hook (FFE/RD/WPBR/SVS), COMCUP order, ESCPRS establishment triggers, and a cycle-1 SIMFIRE dead-fuel fix that reached 14 variants (found by building fixtures for the unported paths — the sweep never burns in cycle 1); tiered ALL 0, suite 161,267/0/0/7.; integ-1223b (2026-12-23, suite 161,567/0/0/7, tiered ALL 0): SVS engine + fire path, cycle-1 thin seeds + YARDLOSS dated activity, CR cycle-1 fire under-kill (Black Hills crown group 25, snag BD) found by the new `simfire1` sweep regime, TALLY/ESFLTR/DO-220/RD-regen establishment follow-ups; targeted sweep backfill running |
| 5 | Refactor to a cleaner design (jl-vs-jl bit-identity snapshots + oracle fast tier + coverage + mutation + thread-determinism as the net) | after phase 4 |

## Phase 3 — remaining work, in priority order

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
LSTART crown dub (BC fixtures are V3). Still open: BC V2 stands diverge from cycle 1 in DG/mortality for every record
even with all crowns supplied (not the crown dub; not in the tiered fixtures); OP RW ESTAB records growing past 4.5 ft in
their birth cycle and the RW small-tree HCOR calibration are ported through the shared WC path but not live-exercised.

Shared items found during phase 3, owned by the western-tail round: FVS_Carbon `Total_Removed_Carbon` never written
(BIOREM(2) harvest terms); FLAMEADJ with FLMULT≠1 skipped the crown-fire path; SO activity-fuel consumption; EC/NC/WC
root-disease cycle-1 WK1; EM NOAUTOES+PLANT planted birth heights; remaining `NORMHT*0.01` sites.

## Timeline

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
