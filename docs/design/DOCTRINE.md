# FVSjl porting & validation rules

_Last checked against the code on 2026-12-27._

These are the rules for porting FVS (Fortran) to FVSjl (Julia) and for showing that a port is right. They were collected during the
work; the reasons are given with each rule. If a rule is inconvenient, follow it anyway. Terms: the "oracle" is the live Fortran
program that serves as reference; a "cornered" difference is one that has been measured down to a named rounding effect; a
"dig" is the search for the cause of a difference. "jl" is FVSjl.

## 1. Compare with the live Fortran program
Compare every change with the live program of the variant: `/workspace/.fvsup/oracles/FVS<v>_up`, built from the current upstream source
with the patches in [patches/](../patches/). The names `FVS<v>_g16` and `FVS<v>_clean` in older notes are earlier builds. The aim is the
same printed value. **Never** compare with an older Julia port (FVSjulia), with a comment, or with a test that does not
reach the code in question. Do not change the shared programs; make a private build to print values.

## 2. MEASURE — never infer
- Add print statements to a private build of the oracle and compare the actual
  numbers at the divergence point, byte-first.
- Read the **FVS Fortran as ground truth** — not the Julia code's own comments (which
  have been wrong: the NC/UT/OC episodes), not a test's expectations.
- "measure-don't-infer" applies to your OWN fix too: implement it, then A/B it.
- The full end-to-end `run_keyfile` `.sum` diff is REQUIRED. Controlled-input
  per-subsystem tests pass while the full engine hides crash / latitude / straddle bugs.
- FVSjl writes tripled records in the order of FVS, so per-tree tables can be compared row by row after tripling too. The
  tiered suite does. (An earlier version of this rule said the opposite; it dates from before the record order was ported.)

## 3. "Cornered" is a MEASURED verdict, not a label of convenience
A divergence may be called *cornered* only when it has been measured and reduced to a
**named floating-point primitive**: the #206 OLDRN serial-correlation growth straddle
(active when DGSD≥1), the RDPSRT unstable-quicksort self-thin tie-break, a DGSCOR /
volume ULP, or the FVS-flagged >1000-TPA-per-record mega-record instability. An
unexplained difference is **not** cornered — it is a needs-dig. The tiered suite has had no cornered cell since 2026-11-09; its list
`KNOWN_RESIDUALS.toml` is empty.
⚠ A "cornered" label can MASK a real bug (proven repeatedly: NSTORE = 3 real bugs, EC
TCuFt, the NC "extreme-dense" residual = a small-tree-growth bug). Re-audit corners
against the live oracle; do not inherit a stale cornered verdict.

## 4. Float & RNG rules
- Use the functions of `src/core/fmath.jl` (`fexp`, `flog`, `fpow`, `fsin`, …) for Float32 math. They call the gfortran and
  glibc functions and so round as the Fortran program does.
- **NEVER FFI an RNG.** Port the RNG faithfully (BMRANN/ESRANN/etc.) so the draw
  sequence matches; an FFI'd RNG is not reproducible or portable.

## 5. The gate
What to run before a merge depends on what changed:

| Change | Run |
|---|---|
| tests or documents only | the changed test files |
| one variant | the tests of that variant, its tiered suite, and `test/integration/test_multicycle.jl` |
| shared engine code | the full suite (`test/runtests.jl`) and the tiered suite of all variants |

The full suite and the tiered suite of all variants also run on the exact commit that goes to master, and before certification. Compare
failures by name with the last green run. Use the default bounds setting; `--check-bounds=yes` is for finding the
cause of a crash. `test_multicycle.jl` is only a short check of SN (10 cases); it was the main gate until the tiered suite existed.

A new subsystem must not change runs that do not ask for it. Wire it into the cycle only when its effect has been compared with the
live program.

## 6. Commit, reuse & merge discipline
- REUSE the shared engine — dispatch a variant into the shared kernels/drivers rather
  than duplicating them (a bug fixed once in a shared driver fixes every variant; a
  divergence found in one often lurks in its siblings — audit the family).
- Commit ONLY validated chunks. A branch with an unverified fix is marked WIP and NOT merged.
- Each fix must be variant-DISPATCH-GUARDED so it cannot regress other variants.
- Use a real merge (`git merge --no-ff`), never cherry-pick or rebase.
- Verify "merged" by RUNNING the ref `.sum`, not by `git cherry` (patch-id gives
  false negatives under different SHAs).

## 7. Trust nothing on an agent's say-so — re-verify through the committed path
An agent's "bit-exact COMPLETE" self-report is NOT verification. Before merging any
agent's work: run its OWN test through the COMMITTED engine path (not a side driver),
and run the gate, in the main session. (The OC crown episode: the agent validated a
side per-tree driver, its committed test failed 3/6.)

## 8. Bias vs straddle needs a SIGNED ≥10-stand sign-tally
A single stand cannot distinguish a systematic bias from a floating-point straddle.
Run ≥10 stands, tally the SIGN of (jl − live) at the divergence cycle: one-directional
⇒ real bug; mixed ⇒ cornered. Magnitude-only ledgers cannot make this call.

## 9. Sweep bugs are REGIME-specific, not variant-specific
Mature reference stands are bit-exact-or-cornered, but LARGE systematic bugs live in
the SEEDLING / WOODLAND / BARE-ESTAB regimes that ref stands don't represent. A "full
sweep" must STRATIFY by regime. This is why full-population FIA sweeping finds bugs
that sampled/ref-stand validation structurally cannot.

## 10. Source archaeology before an "un-portable" verdict
"deleted ≠ absent" — check `git log --all --diff-filter=D` before declaring source
absent. Build the historical **self-consistent** tree (all at one revision) before an
"un-oracle-able" verdict — don't link old code against a modern base. (The PPE/FVSppe
recovery.)

## 11. Persistent infrastructure
Durable state lives on `/workspace` (btrfs, survives container restart), NEVER `/tmp`.
`JULIA_DEPOT_PATH=/workspace/.julia_depot`. Oracles under `/workspace/.fvsup/oracles`.
Long-running jobs must be cursor-checkpointed + resumable (see the FIA sweep harness).
Do NOT read the live sweep DB while a sweep writes it.

## 12. Scope
Port EVERY column / subsystem bit-exact, including report-only and cosmetic output. This includes FVS's main text report (`.out`), which
is in scope for certification: `run_keyfile(...; output = :mainout)` returns it, and `test_report.jl` compares it with live FVS line by line.
When the roadmap order is clear, don't stop-and-ask — proceed and validate. The
off-switch is the user's call.

## 13. FVS's limits are not FVSjl's limits
The comparison with FVS checks that the meaning of the model is ported correctly. A difference means that FVSjl is wrong, or that FVS is wrong; the code of the port is changed only in the first case. The default verdict on every difference is that FVSjl is wrong. "FVS is wrong" needs all five points: the whole path is read; two independent pieces of evidence; the best counter-argument is refuted; a run in which the wrong value is used and changes a result; and exactly one plausible correction. In doubt FVSjl does what FVS does. FVSjl carries no state and no code whose only purpose is to repeat an accident of FVS.

FVS works inside fixed arrays and memory that other statements have left behind. FVSjl does not copy that for its own sake.
- Ordinary input: FVSjl gives the results of FVS (sections 1 to 5). That includes a limit of FVS that shapes an ordinary run, for example the number of tree records above which records are no longer tripled.
- Unusual or senseless input: FVSjl follows FVS only where FVS does something defined and meaningful. It does not copy values left in memory, reads and writes outside an array, table sizes, or the loss of input that it can use itself.
- Such a difference is no fault. It gets one line in the documentation, with the lines of the FVS source that show the limit or the leftover value.
- A change that makes a sensible input give a worse result is not made, also when FVS does the same.

## Executing a fix — the method (how, not just what)
1. **UPSTREAM-FIRST / least-dependent first.** Work the most-upstream, least-dependent
   divergence first — dependents inherit the corrected upstream behavior, so a downstream
   symptom often vanishes once its root is fixed. (The NC "under-mortality" was really an
   upstream small-tree-GROWTH starvation; don't patch the symptom.)
2. **MAP THE FVS SEMANTICS HONESTLY FIRST, before attempting any fix.** Read the exact FVS
   subroutine, trace the data flow (which call sets which value, what gates each block, the
   restore/override order), and implement ONLY what the FVS code does.
3. **TRACE LOGIC, NOT RUNTIME — read the code, don't fit the test.** A fix must match FVS
   SEMANTICS in both the Fortran and the jl path. NEVER infer a fix from test pass/fail.
   "It made the suite pass" is how bandaids + masked bugs are born (the s32 `prod=="01"`
   proxy passed the tested cases but diverged on untested ones). **Bit-exact-on-a-test ≠
   faithful** — bit-exactness on tested scenarios is necessary but NOT sufficient.
4. **PORT THE SEMANTICS FAITHFULLY FIRST, THEN write the test.** Never test-first on a gap
   (it invites fitting the code to the test). And the test scenario MUST actually fire the
   ported branch — if the ported code can be deleted and the test still passes, the test is
   vacuous. Prefer an empirical differential against the live oracle to settle "does X matter".
5. **REGRESSION FROM A FAITHFUL FIX = MASKED-BUG SIGNAL, not a reason to revert.** If a
   semantically-certain fix regresses other tests/stands, that is a GOOD sign it unmasked a
   hidden bug. NOTE it, keep going upstream-first, circle back. Do NOT revert a faithful fix
   to keep a stale test green. (This is why a fix invalidates the whole affected population,
   not just the flagged stands — re-sweep the passers too; see the sweep discipline below.)
6. **SERIALIZE THE GATE.** One fix → run the suite/gate → next fix, so any regression stays
   attributable to the change that caused it. Each fix is variant-dispatch-guarded.
7. **CHUNK large Fortran files.** Skeleton + a saved chunk plan; execute one chunk per
   session (read only that chunk's source), mark verified; don't re-read covered sections.
8. **DOCUMENT every verdict** (the both-sides logic, the faithful fix, any noted masked-bug
   regression) so the work never runs in circles.
9. **Drive completeness from the FVS decision flow, NOT from tests.** Destructure any coarse
   node into its atomic branches, each with a port status, so untested gaps can't hide.

## Rules for sweeps over FIA stands
A sweep runs many FIA (Forest Inventory and Analysis) stands through FVSjl and the live program. Sweeps to find faults are over: the
first one was stopped on 2026-12-23 because the code was still changing. What is left is one certification sweep on the
finished code, after the text report, the merge to master and the full suite ([ROADMAP.md](../status/ROADMAP.md)). Rules 4 to 7 apply to it. Rules 1 to 3
are how the earlier sweeps were run.

1. **CAP-AND-FIX: DIGCAP ≈ 100 (never raise it for fresh clusters).** The loop PAUSES when
   the dig-queue reaches ~100–200 material discrepancies; you then root-cause and fix them
   BEFORE the sweep continues. One slice at a time; validate before the next. (The one time
   the east raised the cap 100→500, it was for a batch that was a KNOWN already-classified
   primitive — never for fresh unexplained divergence.)
2. **STATUS-FLIP LEDGER: re-run a FIXED stand set after EVERY fix, diff BOTH directions.**
   Keep a committed per-stand ledger (e.g. 1000 stratified stands/variant). After any fix,
   re-run it and diff: a `needs_dig` that should now clear is only half — a previously
   `bit_exact` stand that REGRESSED is the dangerous half. The SN gate of that time guarded only the
   ref stands, NOT the swept population, so a fix is not proven safe until the passers are
   re-swept and shown unchanged.
3. **A fix invalidates the population, not just the flagged stands.** A DB that mixes stands
   swept across several code versions is PROVISIONAL — trustworthy numbers need a coherent
   sweep on final code. Use a stale/mixed DB only as bug-finding signal, never as a verdict.
4. **MATERIAL gate for "dig-worthy":** `>1 unit AND ≥1% rel` — a ±1 straddle is never counted
   as a real divergence.
5. **Per-stand both-sides-trace to a named primitive; no unexplained divergence remains**
   (Pillar 4). Cluster-sampling finds bugs but does NOT discharge the endpoint — every
   non-bit-exact stand must end classified (fixed, cornered-to-a-named-primitive, or an FVS
   bug where jl is the correct side).
6. **Don't quote a pass-rate as final while unexplained divergence stands** — the eastern
   README calls that "PREMATURE." In-progress numbers are provisional; say so.
7. **The authoritative endpoint is a FINAL CLEAN PASS on the frozen engine.** The cap-and-fix
   run is the *bug-finding* pass: its results DB (`data/fia_sweep_*.db`, per-stand `dig_class`
   + `swept_at` + `oracle`) mixes code versions (a stand's row reflects the engine *at its
   `swept_at`*, not the final code), so it is NOT the number to quote per variant. Once every
   variant's caps are resolved and the engine is frozen at a single commit, **reset the cursors
   and re-sweep the whole population on that one commit** — *that* DB is the all-on-one-version
   snapshot for the cross-variant analysis (the eastern four's 99.99% table is such a pass).
   Keep the bug-finding DB archived; `swept_at` + the frozen SHA tell you exactly what was
   stale. Budget the final pass as a distinct step — it is not optional.
