# Faults found in the FVS Fortran source

This file records faults in FVS itself that were found while checking FVSjl against it, and what FVSjl does about each one.
The entries are in the order they were found. Each names the Fortran file and line, how the fault shows, how it was measured,
and, where there is one, the patch in [patches/](patches/).

**What FVSjl does.** FVSjl reproduces live FVS except in two kinds of cases. Each such entry has a line "Divergence from stock FVS" that says which results change, and in which variants:

1. *Runs that FVS cannot finish properly*, because it crashes, never ends, or uses memory that it has not set or that lies outside an array. FVSjl completes the run.
2. *Proven errors in the logic* (since 0.4.4). FVSjl has the corrected result, and a patch with the same correction for FVS is in [patches/](patches/). An error counts as proven only if the whole path was
   read, at least two independent sources show what was intended, the best argument for the present behaviour fails, a run shows that the wrong value is used and changes a result, and only one correction
   is plausible.

Everything else is kept as in FVS: modelling choices, coefficients, rounding, the order of sums, and behaviour whose intention is not clear. The oldest entries (D36 and the ones after it, July 2026) follow
an earlier decision to keep FVSjl correct on those paths; each states its own outcome.

**Words used in the headings.**

| Heading | Meaning |
|---|---|
| FIXED: source guard, or oracles rebuilt | the reference programs ("oracles") used for testing contain the patch |
| FIXED: private oracle | the patch is only in a separate test build |
| not patched, ported; EMULATED | live finishes the run; FVSjl gives the same as FVS |
| repaired in 0.4.4 | live finishes the run with a wrong result; FVSjl has the corrected one, and the patch for FVS is in patches/ |
| not patched | see the entry for what FVSjl does |

**Credits.** The endless and short mortality searches (varmrt.f) were reported by Dr. Aaron Weiskittel, University of Maine. Several
faults were found through the [fvs-modern](https://github.com/advanced-forestry-systems/fvs-modern) project; see "Faults found
through the fvs-modern repository", where each entry says who found what.

Faults of an older machine translation of FVS to Julia, not of FVS, are in [ORACLE_A_BUGS.md](archive/audit/ORACLE_A_BUGS.md).

---

### D36 — econ HRVRVN leaves removed-sawlog-cubic (`OSCREM(7)`) stale into a no-cut cycle
- **Live Fortran:** the `.sum` "removed cubic saw volume" column (col 16) = `IOSUM(22,IKNT)` =
  `INT(OSCREM(7)/GROSPC+0.5)` (`disply.f:342`). `ONTREM(7)` (removed trees) is explicitly re-zeroed
  every cycle (`cratet.f:158`, `fvs.f:433`); the full `O*REM(I)` removal arrays are zeroed only inside
  `cuts.f:324-329` **during an actual cut**. There is **no matching per-cycle reset of `OSCREM(7)`**
  (grep-confirmed). With the ECON `HRVRVN` keyword active, the econ path re-populates `OSCREM(7)` after
  the cut and leaves it set, so the NEXT (no-cut) cycle's summary row reports the prior cut's value.
- **FVSjl:** CORRECT — it zeroes all removal columns on a no-cut cycle (`remScuft = 0`).
- **Evidence it's a bug:** the live 2005 row for `econ_strtecon` is `rem: 0 0 0 23 0` — i.e. **23 cuft
  of sawlog "removed" with 0 removed-trees AND 0 removed-total-cubic**, which is physically impossible
  (you cannot remove sawlog cubic volume while removing zero trees and zero total cubic). The thin year
  (2000) is bit-exact both engines (`rem: 20 106 97 23 106`); only the subsequent no-cut cycle diverges.
- **Impact / how found:** found 2026-07-03 by broadening `divergence_sweep.jl` to the REMOVALS columns
  (13–17), which the state-only sweep never checked. Scope: TRIGGERED BY `HRVRVN` — `cut_thinsdi`
  (identical THINSDI, no econ) correctly zeroes `remScuft` at 2005; only econ-harvest stands
  (`econ_strtecon`, `econ_u5`) exhibit it. Affects only the `.sum` removal column; the ECON revenue
  TABLES themselves are bit-exact (validated separately).
- **Disposition:** 📌 jl stays correct; NOT replicated (user decision 2026-07-03). Documented here + as
  D36 in [DIVERGENCE_FIX_CAMPAIGN.md](archive/audit/DIVERGENCE_FIX_CAMPAIGN.md). Upstream-reportable to FVS maintainers.

---

### D37 — htgf.f: the height cap of TREESZCP is tested on a tripled copy with a height that is not there yet (repaired in 0.4.4)

HTGF gives the two copies of a tripled tree their height growth in the places ITFN and ITFN+1 and then applies the size cap
of the TREESZCP card: `IF((HT(ITFN)+HTG(ITFN)).GT.SIZCAP(ISPC,4))` (sn/htgf.f:297-307, ec/htgf.f:434-444, three places in
ws/htgf.f, and the same lines in every variant except BC). TRIPLE writes HT(ITFN) only afterwards (called at grincr.f:543,
triple.f:64). The place holds 0, or the height of a tree that left the list earlier, so the copies usually escape the cap that
holds the tree itself. The cap works as documented in REGENT, which uses the height of the tree for all three records, and with
NOTRIPLE. canada/bc/htgf.f:1630 has a comment by the developers that HT(ITFN) is not defined at this point and that HT(I) is to
be used.

Seen in EC (stand 171244159020004, cap of 9 ft): the tree of 84 ft grows 0.1 ft, its two copies 8.1 ft. Accretion of the cycle is 43
cubic feet per acre and year, 37 with the correction. Found in 2026-07 with test_treeszcp.jl; FVSjl reproduced the leftover height
from 2026-09-19 to 0.4.2.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: runs with a height cap on the TREESZCP card and
tripling (all variants except BC): heights of the copies, and volumes with them. Correction for FVS:
[htgf_size_cap_copies.patch](patches/htgf_size_cap_copies.patch).

### D38 — SN volume init (R9 Clark `r9ht`) SIGFPE-crashes on real FIA stands with short trees (≤17.3 ft: invalid-op; just >17.3 ft: FE_UNDERFLOW — `r9ht` is missing the underflow guard `r9cuft` already has at `r9clark.f:1015`)

> ★★ **RESOLVED — FIX APPLIED TO LIVE FVS, ALL 4 VARIANTS (2026-07-11).** A crash is a *bug*,
> not a tolerable divergence; the faithful action is to fix FVS at source (for maintainer
> submission) so the stand yields comparable output — never to replicate the crash in FVSjl.
> Sites pinned by `-g` backtraces on real crashers at the **exact original flags** (`-O0
> -ffpe-trap=invalid,zero,underflow,overflow,denormal`; note **`-O2` masks the trap**):
> `r9ht:1286`, `r9dib:~1213`, `r9cuft:1018`, `r9cuft`-V2:1086 — all the Clark taper terms
> `(1-h/totHt)**p`. **Measurement** (e.g. crasher `1224249126290487`: `totHt=17.49, U2=17.30,
> p=19.17, base=0.0108` → `base**p·(totHt-U2)` **subnormal**) showed the dominant failure is a
> **legitimate gradual underflow to a denormal**, not a logic error — and the `YW-2023` fixed
> threshold `0.005748.AND.p.GT.14` can't cover it (it's p-dependent). Since denormal underflow
> is well-defined IEEE and **FVSjl/Julia does not trap it**, the clean FVSjl-exact fix is
> **two-part**:
> 1. **BUILD FLAG** (`bin/makefile_Xbuild`): drop `underflow,denormal` from `-ffpe-trap`
>    (→ `invalid,zero,overflow`). Denormals flow exactly as the port computes them; **fixes
>    every denormal crash site at once with ZERO output change**.
> 2. **SOURCE** (`volume/NVEL/r9clark.f`): guard the residual **invalid-op** (negative base,
>    `totHt<17.3`) in `r9ht`+`r9dib` — `Y=0` is the correct limit (17.3′ term vanishes),
>    mirroring the guard `r9cuft` already has (~:1015). Matches FVSjl (`r9clark_vol.jl` r9ht:236).
> **Validation:** 8/8 first-wave + **162/162 second-wave** SN crashers now emit `.sum`; **cycle-0
> volume bit-exact vs FVSjl**; **40/40 normal stands byte-identical** patched-vs-pristine (data
> rows). **All 4 oracles relinked** (`/tmp/FVS{sn,ne,cs,ls}_new`): SN+CS get the build-flag +
> source guards; **NE/LS get the build-flag only** — their build dirs were compiled with a
> different gfortran (`.mod` ABI mismatch blocks recompiling r9clark.o), but the trap-drop is
> `main.o`-only and clears their (denormal) crashers, verified. Any residual `totHt<17.3`
> invalid-op crash in NE/LS would need the source guard via a full rebuild (tiny: NE 5 / LS 1
> live_crash total). Clean maintainer patch (build flag + source): **`docs/patches/
> r9clark_D38_allsites.patch`**. Previously-crashed SN stands re-run through the patched oracle
> reclassify into the ordinary cornered taxonomy (structure_densephase / print_boundary /
> count_straddle), 0 `live_crash`, 0 UNCLASSIFIED.

- **Live Fortran — EXACT LINE:** `bin/FVSsn_buildDir/r9clark.f:1286`, in subroutine `r9ht`:
  ```fortran
        Y = (1.0 - 17.3/totHt)**p
  ```
  When a tree's total height `totHt < 17.3 ft`, `17.3/totHt > 1`, so the base `(1.0 - 17.3/totHt)` is
  **negative**, and raising a negative real base to the **real (fractional) exponent `p`** yields
  **NaN → SIGFPE (invalid operation)**. The SN binary is built with FP-exception trapping, so it
  **aborts (exit 136)** instead of propagating NaN. Call path (symbolized `-g` backtrace):
  `r9ht (r9clark.f:1286) ← r9clark (r9clark.f:253) ← volinit (volinit.f:414, the `CALL R9CLARK`) ←
  VOLINITNVB (volinit.f:838) ← UPDATE (update.f:108) ← TREGRO (tregro.f:52)`. The whole run aborts with
  **no `.sum` produced**. (Sibling lines 1283/1285 `(1.0-4.5/totHt)**{r,p}` have the same hazard for
  `totHt < 4.5`; 1284 `/(1-G)` and 1287 `/(X-Y)` are related singularities.)
- **Trigger:** any tree with **total height < 17.3 ft** reaching the R9 Clark profile — short
  understory/sapling trees, ubiquitous in dense real FIA stands, and dubbed heights of the many
  `HT`-null records. The R9 Clark profile implicitly assumes `totHt ≥ 17.3` (17.3 ft = the merch/upper
  reference height) and never guards the short-tree case. Confirmed crashing stand `238869289010854`:
  **35 trees, 1 with measured `HT`<17.3 ft and 7 with NULL/zero `HT`** (dense: SDI≈350, RELDEN≈260).
- **FVSjl:** **CORRECT / strictly more robust** — jl's ported volume path (`r9clark_vol.jl`) does NOT
  crash; it produces a valid `.sum`. Measured: jl produced a valid `.sum` on **119/120** treed SN FIA
  stands, **including all 34** that live FVS SIGFPE-killed.
- **Evidence it's a bug:** (1) gfortran backtrace pins the fault at `volinit.f:414` (the R9CLARK call);
  (2) `exit=136` (128+SIGFPE) is uniform — **34/34** no-sum treed SN stands in a stratified sample
  exit 136; (3) reproducible on **both** the extracted subset DB **and** the full 66 GB
  `SQLite_FIADB_ENTIRE.db` (so it is real live-FVS-on-real-data, not an input/harness artifact);
  (4) crashing on valid FIA inventory is by definition wrong — a growth simulator must not abort on a
  stand containing zero-height tree records.
- **Impact / how found:** surfaced by the **stratified FIA-plot mass validation** (task #94,
  `test/harness/fia/sweep/`). Live FVS SN fails to emit a `.sum` on **~28–42%** of *treed* SN FIA COND
  stands (seed-99 sample: 34/120 = 28%). Because these have no live oracle output, they are necessarily
  excluded from the FVSjl↔live `.sum` bit-exact denominator (the 98.4% cycle-0 rate is on both-produced
  stands only); they are NOT jl failures — jl runs them fine.
- **Cross-variant:** the R9 Clark volume library (`r9clark.f`/`r9ht`) is shared, so **all four variants
  crash** on short-tree FIA stands — measured live-FVS SIGFPE rate on 100 treed FIA COND stands/variant:
  **SN 30% · NE 2% · CS 5% · LS 3%** (SN by far the worst; live-OK rates SN 70 / NE 98 / CS 95 / LS 97).
  jl runs all of them.
- **ROOT CAUSE SHARPENED + VERIFIED FIX (2026-07-08):** there are TWO distinct trap conditions in
  `r9ht`, and the second is the more common one:
  1. **Invalid-op** — `totHt < 17.3` ⇒ negative base ⇒ `(neg)**p = NaN` (the line-1286 case above).
  2. **FE_UNDERFLOW** — `totHt` *just above* 17.3 ⇒ base `(1-17.3/totHt)` is tiny and `p` large, so
     `Y = base**p` **underflows to a denormal**, which SIGFPEs under the SN binary's underflow trapping.
     Measured on real crasher `1152014964290487` via a `-g` value stamp: `totHt=17.40, base17=0.00575,
     p=17.81 ⇒ Y≈1e-40` (Float32 denormal) → trap at `r9ht`'s `Y=` line (NOT the `X-Y` divide).
  - **THE FIX IS FVS'S OWN EXISTING GUARD.** FVS *already* guards this identical underflow in the
    **cubic-volume** routine `r9cuft` at **`r9clark.f:1015`**: `IF((1.0-17.3/totht).LT.0.005748.AND.
    p.GT.14)THEN` (and again at `:1082`). The **height** routine `r9ht` is simply **missing the same
    guard**. Applying the verbatim guard to `r9ht`'s `Y=` line — plus a `totHt<=17.3` early return for
    the invalid-op case, and denominator guards on `(1-G)`/`(X-Y)` for very tall stems — is the fix.
  - **Empirically verified** (debug relink `/tmp/FVSsn_fixtest`, since restored): on 300 SN FIA stands
    the fix **cleared 18/18 SIGFPE crashers** (all now emit `.sum`) and left **276/282 non-crashers
    BIT-IDENTICAL**. The **6 changed** non-crashers are cases where `r9cuft` *already* zeroed `Y` (via
    `:1015`) but `r9ht` computed the tiny denormal — i.e. the fix makes `r9ht` **consistent with the
    already-shipping `r9cuft` guard**, arguably a correctness improvement, not a regression.
  - Full fixed source saved at `docs/patches/r9clark_D38_underflow_fix.f` (NOT applied to the oracle —
    the live binaries stay pristine as ground truth per campaign doctrine).
- **Disposition:** live-FVS UB — **jl stays correct (does not crash)**. Upstream fix is the one-guard
  port above (mirror `r9clark.f:1015` into `r9ht`). Recommended alternative for maintainers: since
  gradual underflow to a denormal is well-defined IEEE behavior, simply **not trapping FE_UNDERFLOW**
  clears the underflow case with zero output change (the invalid-op `totHt<17.3` case still needs a
  base guard). Fault lines confirmed via `-g` recompiles: `r9ht` `Y=` (underflow, `totHt=17.4`) and
  `r9clark.f:1286` (invalid, `totHt<17.3`).

## Shared SDI overflow on degenerate ultra-dense micro-stands (SN; FVSjl reproduces)
CN 218434248010854 (SN, 2 tree records, fixed 1/300ac plot ⇒ TPA~7000, AGE 28): at cycle 2026 the reported SDI
jumps to ~4.38 MILLION (physically impossible; SDImax<1500) and TCuFt momentarily reports 0, in BOTH live FVSsn
AND FVSjl. This is a live-FVS numerical pathology on a degenerate micro-stand, not an FVSjl divergence — FVSjl
tracks the (absurd) live SDI within 0.46% (4381035 vs 4361021). Recorded as a FIDELITY success (jl reproduces
even FVS's degenerate behavior). The residual TCuFt/MCuFt wobble (412/350 cuft) is a small-magnitude consequence,
cornered by the vol_max_abs≥300 escalation floor (audit slice 43n).

## `live_crash` sweep category = the D38 `r9ht` SIGFPE bug (already root-caused + fixed + validated)
The full-population sweep's `live_crash` dig_class (ledger_fia run_live detects termsignal/exit>128; e.g. CN
1224249623290487, sp611 dbh 0.1") is the SAME live-FVS SIGFPE documented and RESOLVED above as **D38** — the R9
Clark `r9ht` short-tree underflow/invalid-op crash (r9clark.f:1286 / the missing `r9cuft` guard at :1015). It is
NOT a new bug and NOT "plausible-but-unvalidated": jl carries the D38 fix, and the fix was **empirically validated
against a PATCHED live binary** (`/tmp/FVSsn_fixtest`) — 18/18 crashers cleared (all emit .sum) and 276/282
non-crashers BIT-IDENTICAL. So on a `live_crash` stand jl produces the CORRECT projection (the buggy SHIPPING
oracle just can't run it to confirm; the FIXED oracle does, and jl matches). The sweep records `live_crash` only
for honest COVERAGE ACCOUNTING — {comparable = bit_exact+ulp_class} + {live_crash = D38, jl-correct} + {skip} —
so the crash stands are visible, not silently skipped. The D38 measurement (SN ~30% of treed stands crash live)
explains the region-variable comparable rate. (Meta: this "new" finding was a RE-DISCOVERY of D38 — always grep
FVS_SOURCE_BUGS.md before writing up an FVS crash.)

## D38 addendum — the guard EXISTS in FVS's own tree but is ORPHANED (NVEL vs fvsMod)
Root of the D38 `r9ht` gap: there are TWO copies of the Clark profile in the FVS source tree:
- `volume/NVEL/r9clark.f` — the National Volume Estimator Library (git submodule) copy. **This is what EVERY
  variant compiles** (confirmed in all `bin/FVS*_CmakeDir/FVS*_sourceList.txt`: `../../volume/NVEL/r9clark.f`).
  Its `r9ht` (line 1286) is UNGUARDED — the D38 crash. (It DOES guard `r9cuft`/`r9dib` at line 1015.)
- `volume/r9clark_fvsMod.f` — an older FVS-internal copy (last commit 2025-01-08) that **DOES** carry the
  underflow guard in `r9ht` (at lines 1015/1213/1292). But it is in **NO** variant's source list — orphaned,
  not compiled by anything.
So FVS ships the unguarded NVEL copy while a guarded copy sits unused in the same repo. The D38 fix is therefore
literally FVS's OWN code (the `fvsMod` guard = the `r9cuft` guard). UPSTREAM REPORT: NVEL's `r9ht` should carry
the same guard its sibling `r9cuft` already has (or FVS should compile `r9clark_fvsMod.f`). SN uses this via NVEL
because the Clark profile is the shared national eastern taper model (SN=R8/NE/CS/LS all route to it through
NVEL) — the "R9" filename is the library's origin, not a variant misroute.

## D38 CORRECTION (multi-site) — the crash is NOT single-site, and the fix/patched-oracle are INCOMPLETE
Earlier D38 text (and audit slices 43t/43q) implied the r9ht Y-guard (or my 5-guard patch) fully fixes the crash
and that FVSjl's live_crash stands validate bit-exact against a "D38-patched oracle". THAT WAS OVERCLAIMED.
Measured (backtrace on 40 real live_crash SN stands, -g relink):
- The r9ht Y-guard alone (= FVS's own orphaned fvsMod fix, isolated to a19c41b4, 16 lines) clears 32/40.
- My 5-guard patch (docs/patches/r9clark_D38_underflow_fix.f) clears the SAME 32/40 — NOT more.
- The remaining 8/40 crash at a DIFFERENT site: `r9cuft` (cubic volume), `r9clark.f:1086` — the V2/V3 log-segment
  volume computation `(1-U2/totHt)**p`/`(1-L2/totHt)**p` + `/(totHt-17.3)`,`/(totHt-17.3)**2` divisions. NEITHER
  the fvsMod guards NOR my patch touch this. Trigger: degenerate multi-species 0.1"-seedling stands, NULL heights.
⇒ D38 is a MULTI-SITE hazard (≥ r9ht:1286 AND r9cuft:1086). NO existing guard set (FVS's own or mine) clears all
crashers. Therefore `/tmp/FVSsn_patched` is an INCOMPLETE oracle — it can validate the r9ht-crash subset but NOT
the r9cuft-crash subset. The honest, unaffected ground remains: these are FVS-UB stands the SHIPPING oracle
crashes on (dig_class `live_crash`, honest coverage accounting); FVSjl projects them (its ported r9clark_vol.jl
does not crash), but the "validated bit-exact vs a patched oracle" claim holds ONLY where a COMPLETE guard set
exists — which it does not yet. Root cause of the whole gap unchanged (submodule migration dropped FVS's local
r9clark guards; see D38 addendum). Do NOT claim the crash stands are oracle-validated until r9cuft is also guarded.
RESOLVED since: `docs/patches/r9clark_D38_allsites.patch` guards all these places and is in the reference programs (see the addendum above).

---
## CS essprt.f:216-217 — stump-sprout logistic EXP OVERFLOW SIGFPE under THINBBA (FIXED: source guard, validated 2026-12-21)

**Symptom.** Live FVScs SIGFPE-crashes under **THINBBA** on CS FIA stands that carry tiny post oak (FIA 835/836 → CS
species 57 PO / 58 DO). Backtrace (all crashers, FVScs_up @ upstream-1220 9f4c056d):
```text
essprt.f:217 (SIGFPE) ← esuckr.f:239 ← esnutr.f:119 ← gradd.f:229 ← tregro.f:52 ← fvs.f:386 ← main.f90:33
```
**Root cause (corrected 2026-12-21: EXP OVERFLOW, not divide-by-zero).** `vstrp/essprt.f` CS CASE(57,58):
```fortran
PREM = PREM * (1. / (1. + EXP(-(-2.8058 + 22.6839 * (1./((DSTMP/0.7788)-0.4403))))))
```
The predictor uses the *reciprocal* of `DEN=(DSTMP/0.7788)-0.4403` (sibling branches 47/54/55 use the same base term as
a linear predictor ×2.54). DEN < 0 for every stump DBH below 0.3429"; for DSTMP in (0.137", 0.3429") the logistic argument
`-(-2.8058+22.6839/DEN)` exceeds 88.72283 (the largest REAL*4 x with a finite EXP), so `EXP` overflows and the shipped
trap set (`main.o -ffpe-trap=invalid,zero,overflow`) raises SIGFPE. Instrumented (private debug build, every one of the 162
sampled crashers): first trapping call ISPC 57 (sprouting from a THINBBA-cut PO), DSTMP 0.2075–0.3411, DEN −0.1738…−0.0023, argument 133.3–9677. E.g. CN 152039540010661: DSTMP 0.207527, DEN −0.173830, argument
133.30 ⇒ `EXP(133.3)` = +Inf. `1./0.` (DEN exactly 0, DSTMP = 0.3429056) is the second, measure-zero trap; it was hit by
none of the crashers. The 2026-07 note's "divide by zero at DSTMP≈0.343" diagnosis was wrong about which trap fires.
The same statement is at NE CASE(58) (essprt.f:414-415) and SN CASE(77, forests 809/810/905/908) (essprt.f:578-579).

**FVSjl** (src/engine/sprout.jl:216/352/472) evaluates the same Float32 expression under IEEE rules: EXP → +Inf ⇒
factor 1/(1+Inf) = 0 (and 1/0 → +Inf ⇒ EXP(−Inf) = 0 ⇒ factor 1). FVSjl is the correct side; no FVSjl change.

**Fix** — `docs/patches/livecrash_cs_essprt_overflow.patch` (all three sites in vstrp/essprt.f; `git apply`-clean on
upstream-1220, blob f2ced2d). The guard returns exactly the IEEE limits instead of trapping and leaves every other input
on the original arithmetic:
```fortran
SPRDEN = (DSTMP/0.7788)-0.4403
IF(SPRDEN .NE. 0.)THEN                     ! DEN = 0: 1./0.=+INF => factor 1, PREM unchanged
  SPRARG = -(-2.8058 + 22.6839 * (1./SPRDEN))
  IF(SPRARG .GT. 88.72283)THEN              ! EXP would overflow => factor 0
    PREM = 0.
  ELSEIF(SPRARG .GE. -87.)THEN              ! below -87: 1.+EXP() rounds to 1. => factor exactly 1
    PREM = PREM * (1. / (1. + EXP(SPRARG)))
  ENDIF
ENDIF
```
88.72283 (0x42B17217) is the largest float whose EXP is finite (0x42B17218 overflows in glibc expf and Julia `exp`; the
boundary holds for any faithfully-rounded EXP). The −87 branch is not a crash site for the eastern trap set; it skips an
EXP underflow that a build trapping `underflow` (the stock makefile's main flags) would raise, and it is exact
(EXP(<−87) < 1.7e-38 ⇒ 1.+EXP rounds to 1.). A stock-makefile build can still trap `underflow` for an argument in
(87.33, 88.72283], where the true factor is a subnormal; the eastern oracles do not trap underflow.

**Validation (2026-12-21).** Build: copy of the FVScs_up objects (`/workspace/.fvsup/work/cs_new/obj`); relinking them
unchanged reproduces FVScs_up's sha256 (bcab6ec4…); unpatched `essprt.f` recompiled with the DW_AT_producer flags (gfortran
16.2.0, `-c -fPIC -g -cpp -DCMPgcc -Wall -Wno-integer-division -ffpe-trap=invalid,zero,underflow,overflow,denormal
-fbacktrace -w`) gives identical .text/.data/.rodata and disassembly ⇒ the source route is faithful (the July 12.2.0-vs-15.2.1
blocker does not apply to the gfortran-16 upstream-1220 oracles). Patched binary
`/workspace/.fvsup/tmp/cs_essprt/FVScs_essprt` sha256 e69e06135ee88e86307e4a2fda2a66cb8c7cf50371367604931e5d3d96c4a67a.
- **Exhaustive unit check** (traps off, original vs patched ESSPRT, output bit patterns): CS 57 and CS 58 over all
  2,139,095,040 non-negative finite DSTMP floats, NE 58 and SN 77 over every float in [0, 1]: 0 differences (10,681,499
  floats get factor 0 — the overflow window — in both). With `-ffpe-trap=invalid,zero,overflow` the patched routine runs
  CS 57 for every DSTMP up to 2.65e38 (and NE 58 / SN 77 over [0, 1]) without a trap; the original traps in the window.
  (Above 2.65e38 `DSTMP/0.7788` itself overflows — the pre-existing subexpression shared with CASE 47/54/55, unchanged.)
- **Zero regression** (FVScs_up vs patched, .sum with the timestamp header line stripped): 938 CS FIA stand runs —
  400 random thinbba + 100 none + 100 plant + 100 simfire (random from pop_cs.txt) + the 238 non-crashing stands of a
  targeted thinbba sample (stands with PO/DO < 1" DBH, which run the CASE(57,58) arithmetic): 937 byte-identical .sum;
  the 938th, plant stand 224878157010661, SIGFPEs identically in BOTH binaries at varmrt.f:175 (a separate bug: the
  negative-PASS1 path, NPASS −1251 ⇒ TEMSUM −1.30e11 ⇒ `IFIX((TEMSUM-TEMKIL)/PASS1)` = IFIX(3.3e13) overflows INTEGER ⇒
  `invalid` trap; not addressed by this patch — fixed by the varmrt.f:175 section below).
  Canonical tests/FVScs: cst01 (.sum + .out), cst01_method5, cst02 stop/restart byte-identical, both = cst01.sum.save.
- **Crashers:** the targeted sample of 400 PO/DO stands under thinbba: 162 SIGFPE on FVScs_up (all essprt.f:217, all EXP
  overflow) + 152039540010661 ⇒ 163 crashers; all 163 run clean on the patched oracle and are **bit-exact vs FVSjl**
  (every .sum row, fields 1-21). Fixture: test/fixtures/east_sweep/cs_152039540010661@thinbba.{db,kw,live.sum} (golden from
  the patched oracle; provenance in test/unit/test_east_sweep_mort.jl). (The random 400-stand thinbba sample hit none: only
  ~1.4% of CS stands carry a PO/DO below 1".)

**The guard is incomplete (measured 2026-12-27, not fixed).** Below 88.72283 EXP does not overflow, but the product can still be subnormal, and the
strict build traps that: FVSsn_up stops at essprt.f:620 with SPRARG 85.658 and PREM 0.1083 (result 6.8E-39; SN stand with a SIMFIRE in three successive
cycles). FVSjl equals live with the traps off in every table.

## varmrt.f:175 `IFIX((TEMSUM-TEMKIL)/PASS1)` INTEGER overflow SIGFPE on the negative-PASS1 path (FIXED: source guard, validated 2026-12-21)

**Symptom.** Live FVScs / FVSls SIGFPE in VARMRT on PLANT-regime FIA stands (cycle 4, after the planted cohort and the
inventory trees enter the density-mortality search). Backtraces (FVS{cs,ls}_up @ upstream-1220 9f4c056d):
```text
CS 224878157010661@plant: varmrt.f:175 (SIGFPE) ← morts.f:556 ← grincr.f:545 ← tregro.f:43 ← fvs.f:386 ← main.f90:33
LS 224710613010661@plant: varmrt.f:172 (SIGFPE) ← morts.f ← grincr.f ← tregro.f ← fvs.f ← main.f90
```
**Root cause (instrumented, private CS/LS builds).** The search's "exhausted record" bookkeeping subtracts the bare
efficiency, `PASS1=PASS1-EFFTR(I)` (cs varmrt.f:203), from a PASS1 that was accumulated as `Σ PROB(I)*EFFTR(I)` (:110), so
PASS1 can go negative (the path already documented for CS 286469543489998 / LS 18655882010661, where FVS keeps going with
`NPASS=IFIX(SHORT/PASS1)+1 ≤ 0` and a negative TEMSUM). When the negative PASS1 is *tiny*, NPASS is very negative,
`(1.0-EFFTR(I))**NPASS` is huge, TEMSUM is huge and negative, ADJUST=TEMKIL/TEMSUM < 0.8, and the step
`IFIX((TEMSUM-TEMKIL)/PASS1)` at :175 exceeds INTEGER*4 — `cvttss2si` raises `invalid`, trapped by the shipped
`-ffpe-trap=invalid,…`. Operands at the trapping statement (both cycle 4, JPASS 2, after a JPASS-1 SHORT):

| stand | SHORT (=TEMKIL) | PASS1 | NPASS=IFIX(SHORT/PASS1)+1 | TEMSUM | (TEMSUM-TEMKIL)/PASS1 |
|---|---|---|---|---|---|
| CS 224878157010661 | 4.87120533 | −0.00388904288 | −1251 | −1.29857380e11 | 3.33905752e13 |
| LS 224710613010661 | 1.85418701 | −0.00201610103 | −918 | −5.27121680e7 | 2.61455974e10 |

(The same LS stand's first cycle-4 VARMRT call reaches the same statement with a step of 1.68e7 — in range — and proceeds.)
**Relationship to the existing fixtures:** same mechanism as CS 286469543489998 / LS 18655882010661 (negative PASS1 ⇒ NPASS
≤ 0 ⇒ TEMSUM < 0 ⇒ the :175 step); there |PASS1| is ~0.2 (LS: PASS1 −0.2066, NPASS −22, TEMSUM −7.371, step 59 ⇒ NEW
NPASS −81; CS: TEMSUM −4.904 ⇒ NEW NPASS −42), so the step stays in range. Only the size of |PASS1| decides whether FVS
traps. FVSjl handled all four because its step is an Int64 `trunc`, which holds 3.3e13.

**Correct value.** Once the step is ≥ 2^31 the new NPASS is ≤ 0 for every INTEGER*4 NPASS, so the code's own next test
(`IF(NPASS .LE. 0)GO TO 110`) sends it to the apply loop at 110 with ADJUST=TEMKIL/TEMSUM (and NPASS is dead there: it is
reassigned at :216 before any use). The same holds when NPASS < 0 and the step is ≥ NPASS+2^31, where `NPASS-step` itself
would wrap INTEGER*4 (no trap, but a wrong positive NPASS). A step < −2^31 is MINSTP (MAX(MINSTP, negative)). FVSjl's
Int64 arithmetic gives exactly these values; for the two crashers jl's .sum was already bit-exact with the patched oracle.

**Fix** — `docs/patches/livecrash_varmrt_negpass1.patch` (`git apply --check`-clean on upstream-1220 9f4c056d), the same
hunk in the 13 built source files that carry the statement: {cs,ls,ne,sn,cr,ca,ec,ws}/varmrt.f, canada/on/varmrt.f,
so/scomrt.f, nc/nwcmrt.f, tt/ttmrt.f, ut/utmrt.f (ca/varmrt.f is also OC's). acd/varmrt.f has the statement but is in no
bin/FVS*_sourceList.txt (not built; not patched). The comparison is in DOUBLE PRECISION, exact for both operands:
```fortran
        TEMSTP=(TEMSUM-TEMKIL)/PASS1
        IF(DBLE(TEMSTP) .GE.
     &    MIN(2147483648.D0,DBLE(NPASS)+2147483648.D0))GO TO 110
        IF(TEMSTP .LT. -2147483648.)TEMSTP=0.
        NPASS=NPASS-MAX(MINSTP,IFIX(TEMSTP))
```
FVSjl runs the same guard (`_varmrt_step_down`, src/variants/southern/mortality.jl; also ontario/teton mortality.jl, the
ON/TT ports of the same statement) — identical values to the old Int64 step everywhere that step is defined, and no
InexactError for a quotient beyond Int64.

**Validation (2026-12-21).**
- **Build route.** Private copies of each oracle's objects under /workspace/.fvsup/tmp/cs_varmrt/<v>; relinking them unchanged
  reproduces FVS<v>_up's sha256 for all 14 (cs sn ls ne cr oc ca ec ws so nc tt ut on), and the unpatched source recompiled
  with the oracle's flags (stock/stock_east: the DW_AT_producer flags `-c -fPIC -g -cpp -DCMPgcc -Wall -Wno-integer-division
  -ffpe-trap=invalid,zero,underflow,overflow,denormal -fbacktrace -w`; g16: `-c -std=legacy -w -fno-automatic -O0`; on_g16:
  + `-finit-local-zero`) gives identical .text/.data and disassembly. Only the mortality object is rebuilt with the patch.
- **Exhaustive step check** (Fortran driver, -O0, `-ffpe-trap=invalid,zero,overflow`): every finite REAL*4 quotient
  (4,278,190,080 values) × NPASS ∈ {−2147483647, −2^30, −1251, −918, −1, 0, 1, 25, 60, 2^30, 2147483647}: 0 differences
  from the exact (INTEGER*8) step and branch; vs the original statement, 0 differences wherever the original is defined except
  the 260,046,863 cases in which the original's `NPASS-IFIX(Q)` wraps INTEGER*4 (exactly that count); the remaining
  17,901,289,472 cases are the ones in which the original IFIX traps. No trap in the patched step for any finite quotient.
- **Zero regression** (stock vs patched .sum, timestamp header stripped): 53,733 non-crashing FIA stand runs, every one byte-identical —
  CS 14,972 (10,000 plant + 4,972 thinbba; FVScs_varmrt = varmrt + essprt patches), LS 9,999 (4,999 plant + 5,000 thinbba),
  NE 10,000 and SN 10,000 (5,000 plant + 5,000 thinbba each), CR 6,000 (1,000 none + 3,000 plant + 2,000 thinbba), CA EC NC
  SO TT UT WS 300 each (100 none/plant/thinbba; native FIA populations), ON 300 (LS FIA stands), OC 362 (PN/WC FIA stands;
  38 more crash identically in both binaries at ORGANON execute2.f:909 ×30, dgdriv.f:448 ×3, mortality.f:341 QUAD1 ×5 —
  not this bug). Random draws from /workspace/.sweep_{east,west}/pop_<v>.txt.
- **Canonical tests** /workspace/.fvsup/tests/FVS<v> for all 13 variants, every key + the makefile stop/restart: every output
  file (.sum/.out/.sng/fort.2, and the .db outputs via sqlite iterdump; run date/time and case GUIDs masked) byte-identical
  stock vs patched. (Pre-existing, identical in both: snt01, sot01, Hardwood .sum differ from their .save.)
- **Crashers:** the 45,001 eastern stock runs (CS 10,000 plant + 5,000 thinbba + the target; SN/LS/NE 5,000 plant + 5,000
  thinbba each) SIGFPE on 30 stands: CS 224878157010661@plant (varmrt.f:175), LS 224710613010661@plant (varmrt.f:172) and
  28 CS thinbba at essprt.f:217 (the essprt EXP-overflow section above). No SN/NE varmrt crash; the 6,000 CR stands (trapping
  `stock` build) did not crash. All 30 run clean on the patched oracles and every .sum row is bit-exact vs FVSjl. Fixtures:
  test/fixtures/east_sweep/{cs_224878157010661,ls_224710613010661}@plant.{db,kw,live.sum} (goldens from the patched oracles;
  provenance in test/unit/test_east_sweep_mort.jl) + a unit test of the step at the crash operands and the 2^31 boundaries.
  (5 stands — LS 1536038873290487, NE 207950605010661 / 31286321020004 / 76918373010538 / 1852456014290487, all plant — end
  in a controlled `STOP 20`, not a signal, identically in both binaries.)

**Related, not changed (same routine, other statements).** The other IFIX quotients — `IFIX(TOKILL/PASS1)` (:120),
`IFIX((TEMKIL-TEMSUM)/PASS1)` (:183), `IFIX(SHORT/PASS1)` (:216) — can only leave INTEGER range through a tiny *positive*
PASS1 (or, at :216, a negative PASS1 so small that the next `(1.0-EFFTR)**NPASS` overflows first); none was reached in these
sweeps. ca/ec/ws/so/nc/tt/ut/on carry no `TEMSUM .EQ. 0.` guard (the 2026-07 div-by-zero patch covered cs/ls/ne/sn/cr only).
The root oddity — `PASS1=PASS1-EFFTR(I)` subtracting an efficiency from a PROB-weighted sum — is FVS's model and is kept.

## rd/rdrate.f:121-125 `RRA(GCENTS+1)` out-of-bounds read/write at 100 disease centers (FIXED: source guard, validated 2026-12-23)

**Symptom.** Live FVStt_up / FVSie_up SIGFPE in RDRATE (`rdrate.f:124` ← rdsprd.f:581 ← rdcntl.f:195 ← rdtreg.f:197 ←
gradd.f:131) once a WRD disease type reaches the 100-center cap: RRTYPE 2 + `SPORE 2002 .3 10 2 .8 2` + an ES clearcut
(test/fixtures/rd_spore_rdrate/tt_spore, ie_spore) — the ~92 spore stumps become centers in 2012-2021 (capped at 100), and
the next RDRATE has GCENTS = 100 > NSIM = 10.

**Root cause.** In the GCENTS > NSIM branch, `DO 250` assigns `RRA(I)`, increments I, then tests `RRA(I) .EQ. 0.0` — a
look-ahead that reads `RRA(GCENTS+1)` = `RRA(101)` (RRA is dimensioned 100; garbage ⇒ the `invalid`/`denormal` trap).
The REAL-accumulated `NUM = INT(DIV+REM)` can also overshoot GCENTS (GCENTS 100: 32 of the 50 NSIM values; NSIM 3 writes
`RRA(100..133)`). Below 100 centers the overshoot stays inside RRA and is never read.

**Fix** — `docs/patches/livecrash_rd_rdrate_oob.patch` (`git apply`-clean on upstream-1220): `IF (I .GT. GCENTS) GOTO 260`
before the assignment, and the look-ahead only while `I .LE. GCENTS`. Exhaustive driver check (NSIM 1-50 × GCENTS NSIM+1..100
× 3 MCRATE patterns = 11,175 cases, original with RRA padded to 200): 0 differences in RRA(1:GCENTS) and LZERO — LZERO is
already .TRUE. after the first pass (it reads the unassigned RRA(2) = 0), so the guard changes nothing where the original is
defined. Upstream report draft: /workspace/.postswap/resume/upstream_rdrate_oob.md.

**Private oracles.** `/workspace/.fvsup/tmp/rdrate_oob/FVS{tt,ie}_rdrate`, built by `/workspace/.fvsup/tmp/rdrate_oob/build.sh <v>`
from the FVS<v>_up objects (`/workspace/.fvsup/tmp/strict/work/<v>/obj`): relinking them unchanged reproduces FVS<v>_up's
sha256; the unpatched rdrate.f recompiled with the stock flags gives identical .text/.data and disassembly (only the embedded
source path in .rodata differs); only rdrate.o is swapped. Zero regression stock vs patched (.sum, header dropped): 38 TT/IE
RD keyfiles (tiered rootdis, rd_* fixtures, SPORE+BORATE) + the canonical tests/FVStt, tests/FVSie keyfiles, all identical.

**FVSjl.** `rd_rate!` carries the same guard. The crash scenario was not reachable in jl before because the SPORE (2431) and
BORATE (2430) keywords were unported (rdinit SPINF 0.1/SPDBH 14 ⇒ 45 centers vs live 100); both are now ported
(rdin.f options 30/31, rdcntl.f:101-115, rdspup.f:69-104) and test/unit/test_rd_spore_rdrate_live.jl matches the patched
oracles (.sum, FVS_TreeList, FVS_RD_Sum).

## ne/cutstk.f AUTSTK reads `SPTPA`/`SPATOT` uninitialised — every NE THINAUTO crashes (FIXED: source zeroing, validated 2026-12-23)

**Symptom.** Live FVSne_up dies with SIGFPE at `ne/cutstk.f:71` (`SPTPA(IISPG) = SPTPA(IISPG) + PROB(I)` ← ENTRY AUTSTK :62 ←
cuts.f:582 ← grincr.f:302) on the first cycle THINAUTO is evaluated — all three tiered NE FIA stands tried (66746760010538,
17955726010661, 9740818010661; `THINAUTO 1 40 55`, test/harness/cuts/make_thinauto.jl). `acd/cutstk.f` is the same file
(only the `$Id` line differs), so ACD has the same defect.

**Root cause.** AUTSTK accumulates the per-group TPA into the local `REAL SPTPA(8)` and the total into the local `SPATOT`,
but neither is ever zeroed and neither has SAVE/DATA: only `TPRED(1:7)` is cleared (:63-65). Under the makefile flags
(no `-fno-automatic`) they live on the stack, so the sums start from whatever the previous calls left there — with the
`-ffpe-trap=invalid,…,denormal` flags the first add on a NaN/denormal pattern traps. Built with `-fno-automatic` they would
instead carry over from the previous AUTSTK call (never reset), equally wrong. `SPTPA(8)` (the "other species" group) is
read at :83/:90 for the same reason.

**Fix** — `docs/patches/livecrash_ne_autstk_uninit.patch` (`patch -p1`-clean on upstream-1220; applies to acd/cutstk.f with the
path changed): zero `SPTPA(1:8)` and `SPATOT` at the ENTRY, next to the existing TPRED loop. Nothing else is changed — in
particular the group-8 TPA is still spread twice (proportionally at :81-84 and then equally at :89-93, because label 50 is
fallen through) which is as written and is reproduced. The divisor of group 4 (:111) has a patch and a section of its own since 2026-12-30.

**Private oracle.** `/workspace/.fvsup/tmp/ne_autstk/FVSne_autstk` (sha256 5d32c29a…), built by
`/workspace/.fvsup/tmp/ne_autstk/build.sh ne` from the FVSne_up objects: the unchanged relink reproduces FVSne_up's sha256,
the unpatched cutstk.f recompiled with the stock flags has identical .text/.data/disassembly, and only cutstk.o is swapped.
Zero regression: the 70 tiered NE keyfiles and tests/FVSne/net01 give identical .sum (header dropped) on both binaries
(none of them reaches AUTSTK).

**FVSjl.** `_autstk_ne` (src/engine/cuts.jl) ports ne/cutstk.f with the corrected (zeroed) semantics; before it NE used the
ie/cutstk.f Reineke form. test/integration/test_thinauto.jl ne/auto (17955726010661: thins 483 TPA in 1995) and
ne/auto_nothin (66746760010538: FSTOCK above the stand TPA, no thin) match FVSne_autstk in every .sum row and FVS_Compute
row. Upstream report draft: /workspace/.postswap/resume/upstream_ne_autstk.md.

## NE summary volume dropped to 0 at extreme-height cycles (FVSjl reproduces the CORRECT nonzero volume)
Found via the FIA-compat sweep (audit 43do), NE stand 207147469020004 (dense regen, 900 TPA seedlings → sawtimber).
The NE .sum reports **0 for ALL volume columns (TCuFt/MCuFt/SCuFt/BdFt) at 2053 and 2063** while the stand carries
135→92 TPA at QMD 16→20 (structure — TPA/BA/SDI/CCF/TopHt/QMD — is bit-exact vs FVSjl every cycle). Volume is
bit-exact 2013-2043, then drops to 0 from 2053 on.
ROOT (proven by instrumenting r9clark.f on a scratch NE build; source restored + oracle pristine): live's
r9clark COMPUTES CORRECT NONZERO per-tree cubic volume for these trees — RCTRACE at the r9cuft gate shows
cfVol = 172-257 cuft/tree with errFlg=0 at all four internal gates (r9Prep/r9dia417/r9totHt/r9cuft). So the
volume is LOST DOWNSTREAM of r9clark (the vollib09 driver or the summary accumulation), NOT in the Clark taper
model. The trigger correlates with extreme tree heights: this stand's NC-128 NE height model yields TopHt 258 ft
(2053) / 295 ft (2063) — 22" trees at ~293 ft, even 0.7" seedlings at ~351 ft (FVSjl reproduces these heights
BIT-EXACTLY, so the height behaviour itself is faithful, not the bug). FVSjl sums the per-tree volumes correctly
(15284 TCuFt @2053) — i.e. FVSjl reports what the .sum SHOULD show; it does NOT replicate this FVS summary bug.
STATUS: cornered as FVS-bug in the FIA-compat campaign (FVSjl is the correct side; no FVSjl change). Exact FVS
loss-location (vollib09.f vs sumout/summary array) not yet pinned — needs a second instrumentation pass on the
driver/summary; low priority since FVSjl is already correct. Repro: run NE stand 207147469020004 to cycle 2053.
RESOLVED 2026-07-19: the loss is the 20-log limit, see "r9clark >20-log cap zeroes ALL volume" below. The reference programs carry that patch: on this
stand FVSne_up of 2026-12-27 gives 15284 total cubic feet in 2053 and board feet 0 from 2053 on.

## Three SIGFPE crash classes on real FIA inventory — FIXED with minimal source guards (2026-07-18)
Full write-up + patches: `docs/archive/sweeps/FVS_LIVECRASH_AUDIT.md`, `docs/patches/livecrash_*.patch`. The FIA sweep recorded
60 `live_crash` stands (SIGFPE on the shipped trapping build); the 12 that still reproduced collapse to 3
unguarded-arithmetic root classes (backtraces named the *caller* frame — several `dgdriv:134/:353`/`grincr:437`
are `CALL DGF`, and `grincr:449`→`regent:324` is `CALL HTDBH`). FVSjl runs all clean (correct side). Each trigger
was confirmed by direct instrumentation (not just reproduction, which is FP-precision-sensitive under the
in-container gfortran 12.2.0 ≠ official 15.2.1). Fixes are no-ops off the degenerate path (51/51 normal stands
byte-identical patched-vs-official across all 4 variants) and match FVSjl on the degenerate one.

1. **DGF `ALOG(0)`** — `{ls,cs}/dgf.f` (LS:456 / CS:550): a large tree with tiny growth underflows
   `DIAGRO→0` (Float32) ⇒ LN arg `=0` ⇒ `ALOG(0)`. Fix: guard arg≤0 → `DDS=-9.21` (the code's own floor
   sentinel). LS/CS only (NE/SN dgf compute DDS differently).
2. **varmrt `TEMKIL/TEMSUM` div0** — `{cs,ne,ls,sn}/varmrt.f:162`: mortality-search `TEMSUM=0` (no killable TPA
   left) with `TEMKIL>0` ⇒ `+Inf`. Instrumented `TEMSUM=0.0, TEMKIL=0.067`. Fix: `IF(TEMSUM.EQ.0.) {ADJUST=1;
   GO TO 110}` = apply zero additional mortality. All 4 variants (line identical); CR has the same guard
   (livecrash_cr_varmrt_div0.patch). The July patch tested `.LE. 0.`. That also skipped upstream's step-down for a
   NEGATIVE TEMSUM, which does not crash. It was narrowed to `.EQ.` on 2026-12-20 (local commit 9f4c056d; FIA CS
   286469543489998 2054 TPA 483 upstream vs 490 under `.LE.`). The docs/patches copies were refreshed on 2026-12-25.
   **Superseded 2026-12-25** by the search fix below ("varmrt.f mortality search"): the `.EQ.` guard alone stops
   short when NPASS is 0 with trees left.
3. **htdbh H→D inverse `ALOG(<0)`** — `{cs,ne,ls,sn}/htdbh.f` Curtis-Arney branch: a tree grown TALLER than its
   asymptote `4.5+P2` makes `ratio=(ln(H-4.5)-ln(P2))/(-P3)<0` ⇒ `ALOG(negative)`. Instrumented `H=114.7 >
   asymptote 85, ratio=-0.0116`. Fix mirrors FVSjl volume.jl:92-98 exactly. Only when `H-4.5 ≥ P2` is H clamped to
   `0.9999*P2` (the July `MIN(H-4.5,0.9999*P2)` also clamped `[0.9999·P2, P2)`, where upstream is finite; narrowed in
   9f4c056d). Then `ratio>0 ? EXP(ALOG(ratio)/P4) : 100`. All 4 variants. (`fvs:197`/CRATET was a STALE record — runs clean.)

## varmrt.f mortality search: stops short, never ends, underflows (FIXED 2026-12-25)
Reported by **Dr. Aaron Weiskittel (University of Maine)**. Patch: `docs/patches/livecrash_varmrt_search.patch` (on top of
the oracle source; the upstream report fvs-02 carries the whole fix against `5fa2d247`). All 16 copies of the search:
`{sn,ne,cs,ls,cr,ca,ec,ws,acd}/varmrt.f`, `canada/on/varmrt.f`, `ak/seamrt.f`, `bm/bmtmrt.f`, `nc/nwcmrt.f`,
`so/scomrt.f`, `tt/ttmrt.f`, `ut/utmrt.f` (CA's copy also builds OC; ACD is in no source list, compile-checked only).

The search (label 105) picks NPASS, the number of imaginary rounds in which each record loses a fraction EFFTR of what
it has left, so that the predicted kill TEMSUM comes within [0.8, 1.2] of the target TEMKIL. Records that a scaled kill
would wipe out are capped, and the excess (SHORT) is searched again with `NPASS=IFIX(SHORT/PASS1)+1`. Four defects:

- **A. Stops short (our July guard).** After records are wiped out, PASS1 can be negative and the new NPASS can be 0.
  Zero rounds give TEMSUM = 0 although killable trees remain; the `IF(TEMSUM.EQ.0.)` crash guard exits and the rest
  of SHORT is never killed. Stock FVS divides by zero there (a crash under the trapping build; +Inf otherwise, which
  takes the "too big" branch and searches again). Only the copies carrying our guard (CS/LS/NE/SN/CR) stop short.
- **B. Never ends (stock).** TEMSUM can never exceed TPAREM, the TPA the rounds can reach (Σ TPA left over records with
  `1-EFFTR < 1`; the exact REAL*4 limit of TEMSUM). With TEMKIL > 1.2 × TPAREM, ADJUST stays above 1.2 and the
  "too big" branch raises NPASS forever. Without FP traps NPASS eventually wraps past 2³¹ and the record kills become NaN.
- **C. Underflow (stock, trapping build).** `(1-EFFTR)**NPASS` underflows once the search has raised NPASS far enough; the
  upstream makefile traps underflow, so this crashes before B can loop.
- **D. AK/BM/ACD** lacked the step-down `IFIX` overflow guard the other copies got on 2026-12-21 (section above).
- **E. ON's mortality rate underflows (stock, trapping build).** `canada/on/varmrt.f` clamps the Penner logit to ±88,
  but `EXP(-88.)` and `1/(1+EXP(88.))` are both below the smallest normal REAL, so a tree whose X passes ±88 traps:
  a large tree in a stand of small ones (DM/DQM large, negative MB4) or a large tree in a group with a big DM² term.

**Fix** (fires only where upstream crashes, never ends or stops short; identical everywhere else):
A: `TEMSUM.EQ.0` with `TPAREM.GT.0` ⇒ `NPASS=NPASS+MINSTP`, `ISWTCH=2`, search again (the stock +Inf step); with
`TPAREM=0` nothing more can be killed. B: in the "too big" branch, `TEMKIL/TPAREM.GT.1.2` ⇒ kill every killable record
(TEMWK2 = TPA left, ADJUST = 1) and end the search (LKILAL). C: when `NPASS·ln(1-EFFTR) < −23` the power is below 1e-10
and `-TPALFT*(power-1.0)` is exactly TPALFT in REAL*4, so assign TPALFT and skip the power. D: the step-down guard.
(The shared CS, LS, NE, SN, CA, AK and OC binaries were built minutes before guard C went into the source, so they do not carry it: `objdump`
shows no `logf` call in their VARMRT. Three LS and two NE stands still stop there, and so does LS stand
1536044338290487 with PLANT 2028 species 3, 400 trees, 10 cycles; the traps-off rerun, last section, covers them: same tables as FVSjl.)
E: clamp at ±80 instead (PEFF is 1.0 for X < −17 and 1−PEFF is 1.0 for X > 17.3 in REAL*4, so nothing else changes;
1,500 random ON cases bit-identical without traps). `canada/bc/regent.f:1401,1859` use the same `EXP(MAX(-88.0,…))`
on a height increment that is used further, so that change is not bit-identical there; not changed (no case reaches it).
FVSjl: `_varmrt_killall!` / `_varmrt_killable` (src/variants/southern/mortality.jl), used by `_varmrt!`, `_tt_ttmrt!`
and `on_varmrt!`; C and E need no FVSjl change (Julia does not trap, and the results are bit-identical).

**Measured** — direct calls of the routine on random tree lists built to stress the search (test/fixtures/varmrt_search,
1,500 cases per routine, targets up to 3 × the trees left), unfixed routine without FP traps:
the search never converges in 551 CS, 653 TT, 687 UT and 678 ON cases (still searching after 3 s, or NPASS wrapped
and the kills came back NaN), and 11 CS cases stop short (worst 7.4 % of the target). With the upstream trapping flags
the unfixed CS routine crashes on 990 of 2,000 such cases.
Fixed routine: every case finishes, none short, results bit-identical with and without FP traps, and FVSjl matches it
bit for bit (test/unit/test_varmrt_search.jl). Real stands: all 1,594 tiered cases of the 16 variants give
byte-identical output with the fixed oracles (the guards never fire on them). Shared oracles rebuilt 2026-12-25
(`FVS<v>_up.pre_varmrt` = previous).
**Divergence from stock FVS:** where stock `5fa2d247` finishes the search normally the results are identical; where it
never ends (D), traps (C, E) or divides by zero (A), FVSjl and our oracles instead finish with every killable record
killed (B) or the extra rounds; our earlier July guard's short kills (A) are gone.

## rd/rdarea.f: SQRT of a negative target radius for a small RRINIT area (FIXED 2026-12-25; oracles rebuilt)
Patch: `docs/patches/livecrash_rdarea_sqrt.patch` (applies to `5fa2d247` and to the oracle source). All 15 WRD builds
(BC BM CI CR EC EM IE KT NC PN SO TT UT WC WS). At initialization RDAREA fits the center radii to the RRINIT area on a
75×75 grid: `PERDIF = (AREAI−ARCAL)/AREAI`, `ARTAR = ARTEM·(1+PERDIF)`, `RNURAD = SQRT(ARTAR/3.14159)`. When the
circles cover more than twice the target (`ARCAL > 2·AREAI`, a target too small for the grid: e.g. 1 center of 0.05 ac
on SAREA 100, ~0.018 ac per cell), `ARTAR < 0` and SQRT traps (FVSie_up SIGFPE at rdarea.f:253; FVSjl threw
DomainError). Fix: `IF (ARTAR .LT. 0.0) GOTO 220` — keep the area reached, exactly as the routine's own exit after 25
tries ("the geometry does not allow us to reach it"). Fires only where upstream crashes: all 1,696 tiered cases of the 15
variants byte-identical with the guarded builds. FVSjl `rd_area!` (root_disease.jl) has the same guard. Test:
test/fixtures/rdin_kw `ie_o_tiny`. The 15 shared oracles were rebuilt with the patch (USER-approved 2026-12-25; previous
= `FVS<v>_up.pre_rdarea`). Upstream draft: /workspace/upstream_reports/fvs-21 (not posted).
**Divergence from stock FVS:** stock `5fa2d247` built with its makefile flags aborts (SIGFPE, rc 136) on such a stand;
FVSjl and our oracles keep the area the grid reached (the rest of the run then follows that area) — FVSjl output for
these stands cannot be compared with a stock binary. The sweeps' root-disease regime (default RRINIT area 0.25·SAREA)
never reaches it.
`canada/bc/regent.f:1401,1859` (`EXP(MAX(-88.0,…))`) is the other underflow-prone clamp noted on 2026-12-25; not changed.


## rd/rdarea.f:157-207 — the loops over a disease centre leave the map, and the run does not end (root disease variants; 2027-01-01, repaired in 0.4.4)

RDAREA measures the diseased area on a map of 75 x 75 cells. Its loops go over the whole circle of a centre and test for each cell whether it is on the map. When RRINIT gives more diseased acres
than the stand has (SAREA), the area on the map can never reach the target, and RDAREA enlarges the circles up to 25 times, each time by the ratio that is missing. Soon they are 10^5 and more
cells wide, and the loops visit 10^10 cells outside the map. Measured in IE, ten centres, SAREA 100: with 200 acres 1.5 seconds, with 2000 acres not ended after 60 seconds.
docs/patches/rdarea_loops_end_at_grid.patch ends the four loops at the edge of the map. The results stay the same (10, 90, 99 and 200 acres: report and summary equal) and the run with 2000 acres
takes 0.8 seconds.

**Divergence from stock FVS:** none in the results. FVSjl ends its loops at the edge of the map too, so that it finishes where FVS does not. Test: test_rd_spore_rdrate_live, ie_area200 and ie_area2000.

## r9clark >20-log cap zeroes ALL volume (incl. total cubic) for extreme-height trees — FIXED (2026-07-19)
Full trace: this section. Patch: docs/patches/nvel_r9clark_extremeheight_zerovol.patch (NVEL submodule
volume/NVEL/r9clark.f — the FMSC National Volume Estimator Library, shared by all Region-9 variants CS/LS/NE).
This is the "extreme-height volume-zeroing" class (2,140 sweep stands, ~0.5% of non-bit-exact; FVSjl is the
correct side and was cornered as an FVS bug).

ROOT CAUSE (instrumented, NE stand 1167721956290487, VOLEQ 900CLKE): for a very tall tree the merchantable
stem needs MORE than 20 logs, overflowing the fixed 20-slot log arrays (LOGLEN/LOGDIA/LOGVOL). r9logs.f flags
this with ERRFLG=12 and returns. Back in r9clark.f the error handler (line 373, DO 525; and the prod!=1
handler DO 575) does `DO I=1,15: VOL(I)=0.0; RETURN` — discarding the TOTAL and MERCH cubic volume too.
But those cubic volumes are r9cuft TAPER INTEGRALS computed BEFORE the log bucking and are perfectly valid
(instrumented: a 33-38" x ~300ft tree had vol(1)=536-680 cuft, vol(4)=529-674, vol(7)=5 right before the
zeroing). Only the board-foot LOG detail is invalid when >20 logs. Net effect on the .sum: TCuFt/MCuFt/SCuFt
collapse to 0 once the stand's tallest trees exceed the ~20-log height (e.g. TopHt>~240 ft), even though the
trees are large and carry hundreds of cuft each.

FIX (both handlers): when ERRFLG.EQ.12, preserve the cubic (vol 1/4/7), report 0 board-foot, and ALSO apply the
same Region-9 correction the normal path applies AFTER bucking (r9cor cf=1.04 softwd/1.10 hardwd, whose cubic
scaling does NOT depend on the log arrays) + the vol rounding, then RETURN — instead of zeroing all 15 slots.
Without the r9cor step the recovered cubic is low by the cf factor (~4-9%); WITH it, patched-live matches FVSjl
bit-exact-or-ULP. No-op on every tree that buckets into <=20 logs (ERRFLG=0 skips the whole handler). Board foot is reported 0 for the >20-log giants (they cannot be bucked
into the fixed arrays — an acceptable degradation; these heights are already beyond the model's realistic range
via the AVHT40-inflated height model).

VALIDATION: NE 1167721956290487 TCuFt 17912/21405/24137/26429 at 2050-2080 (was 13555/217/0/0) == FVSjl
17897/21397/24147/26445 to ~0.05% (ULP); LS 499580541126144 13667@2066 == FVSjl 13667 BIT-EXACT (was 4). Normal
NE stands 12/12 byte-identical patched-vs-official. CONFIRMED SAME BUG ON LS (499580541126144, red pine,
fia125): live TCuFt collapsed 12924(2036)->12047(2046)->2832(2056)->4(2066) as TopHt passed ~200ft; the fix
recovers it to 12432 (within ~9% of FVSjl), 12/12 normal LS stands byte-identical. So the memory's "LS live=half"
was just an earlier collapse cycle, NOT a separate issue. In-container gfortran 12.2.0 relink (validation vehicle);
deliverable = the NVEL source patch. Applies to CS/LS/NE (shared FMSC NVEL library; CS latent-same). Build caveat #5.

## volume/NVEL/profile.f R10HTS — red-alder Newton search diverges for RH > 1 → SIGFPE (FIXED: source guard, validated 2026-12-23)

**Symptom.** Live FVSwc_up SIGFPE in R10HTS (`profile.f:1936` `DS(I) = DVREDA(RH,RH32,RH40,H,D)` ← PROFILE:225 ← VOLINIT
← fvsvol.f:299 NATCRS ← vols.f) at inventory-year volumes on Gifford Pinchot (603), where red alder is `A16CURW351`
(PROFILE, R10TAP taper + R10HTS merch length), for small RA (measured D = 1.9"/H = 13', D = 3.70"/H = 17.54', TOP 4.5").
ECON is not needed. Same routine in FVSak (`A32CURW351`); the AK fixtures happen not to diverge far enough to trap.

**Root cause.** The start value `RH = (H − H·XLL)/(H − 4.5)`, `XLL = 1 − (2/3)·TOP/D`, exceeds 1 (below breast height)
whenever the merch top is near/above the tree's DBH. RH is clamped below (≤0 ⇒ 0) and for the small-RH underflow cases,
never above; for RH > 1 the shape terms `RH**1.5 − RH**3`, `RH**1.5 − RH40**40` blow up, the Newton step diverges
(DS = 2.5E+21 after one step), `RH40**40` overflows and DVREDA traps. With the traps off R10HTS returns LMERCH = NaN and
PROFILE traps at `IF (LMERCH .LE. 0)` (profile.f:321) — the run cannot complete either way.

**Fix** — `docs/patches/livecrash_nvel_r10hts_rh_cap.patch`, after each of the three RH assignments (profile.f:1806, 1857, 1911):

```fortran
            IF(RH.GT.1.0) THEN
               IF(40.*ALOG(RH)+2.*ALOG(H).GT.86.0) RH = 1.0
            ENDIF
```

i.e. RH goes back to breast height only where `H**2 · RH40**40` would leave REAL*4 (the trap). The first version of this guard
(2026-12-23) capped every RH > 1; that also changed trees on which the stock iteration converges from RH > 1 — seen
2026-12-25 with lowered merch standards (VOLUME DBHMIN 1", TOPD 3"): MCuFt and Ht2TDCF of A32CURW351/A16CURW351 differ
between that build and stock on runs that stock completes. Upstream report draft: /workspace/upstream_reports/nvel-04-*.md.

**Divergence from stock FVS:** none on a run that stock completes (below); stock dies on the others.

**Private oracles.** `/workspace/.fvsup/tmp/volbf1225/FVS{ak,ec,wc,ie,em,kt}_vol` (strict build, this guard + the two NVEL
guards of the next sections). Stock vs guarded: 684/684 tiered keyfiles (ak 90, ec 110, wc 110, ie 132, em 132, kt 110)
identical in every table and .sum row; on 179 synthetic VOLEQNUM stands 134 are identical and stock dies with SIGFPE on the
other 45. The older `/workspace/.fvsup/tmp/r10hts_uf/FVSwc_r10fix` (full cap) gives the same wc603ra tables.

**FVSjl.** `_r10hts_rhguard` (southeastalaska/volume.jl; shared AK/WC R10HTS port) is the same test. ECON coverage case
wc603ra (EconSummary + EconHarvestValue + FVS_Summary) is bit-identical to the guarded FVSwc.

## volume/NVEL/r10tapo.f FF — `(1./33.)*R32**33` underflows when a log ends within 7.8 % of the tip ⇒ SIGFPE (FIXED: private oracle, 2026-12-25)

**Symptom.** FVSak_up SIGFPE in FF (r10tapo.f:473) for Demars trees (`A01DEMW000` / `A02DEMW000`: FORST 04 Chugach's default
spruce/hemlock equation, or any AK forest through VOLEQNUM), e.g. D 29.6"/H 131' and D 41.7"/H 163'.

**Root cause.** FF integrates the Demars profile; its last term is `(1./33.)*R32**33`. The callers replace R32 by 0.078 below
that value because R**32 underflows there — but the integral has exponent 33 and a factor 1/33: 0.078**33/33 = 8E-39 is
below the smallest normal REAL*4 (1.18E-38), and `-ffpe-trap=underflow,denormal` stops the run.

**Fix** — `docs/patches/livecrash_nvel_r10tapo_ff_underflow.patch`: the term is 0 for R32 < 0.079. It is subtracted from
`0.4*RH**2.5`, whose last bit is many orders of magnitude larger. Upstream draft: nvel-05.

**Divergence from stock FVS:** none on a run that stock completes (same comparison as above); stock dies otherwise.

**FVSjl.** `_ak_dem_vol` computes the term in Float32 without traps; the sum is the same. Cases: ak_*_*x / ak_1005_0b/0c/y_* in
test/fixtures/legacyvol/voleqnum_cases.txt.

## volume/NVEL/r1allen.f:173 R1ALLENC compares DTRUNC, which it never sets ⇒ stack garbage, SIGFPE (FIXED: private oracle, 2026-12-25)

**Symptom.** FVSie_up / FVSem_up SIGFPE at r1allen.f:173 with a region-1 Allen cubic equation (`101DVEW119`, `102DVEW202`, …)
on VOLEQNUM. The default equations do not get there: FVS's defaults with this family (101DVEW375 birch, 101DVEW740
cottonwood) return from an earlier branch.

**Root cause.** `IF(TKILL.AND.DTRUNC.GT.DMRCH)`: TKILL is set .FALSE. at entry and never changes, DTRUNC is never assigned, and
gfortran evaluates both comparisons; a stack word that is a denormal or NaN traps.

**Fix** — `docs/patches/livecrash_nvel_r1allen_dtrunc.patch`: `DTRUNC = 0.0` at entry. The branch stays dead. Upstream
draft: nvel-06.

**Divergence from stock FVS:** none (the comparison's result is discarded).

**FVSjl.** nvel_dve.jl has no such branch. Cases: ie_113_* / em_108_0x.

## volume/NVEL/f_ingy.f:335 `DO 60 IP=1,14` with 16 subregion entries in PPSUB ⇒ `I23FW2W122` gets no subregion coefficients (repaired in 0.4.4)

PPSUB/PPSUBF/PPSUBC hold 8 INGY ponderosa subregions × 2 coefficients = 16 entries; the loop stops at 14, before the two of
subregion 23, so that equation runs with the base coefficients. Reached through VOLEQNUM `I23FW2W122`. No crash.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: volumes of ponderosa pine with equation I23FW2W122 (about 4 percent in cubic feet) (EC, and any variant with a VOLEQNUM card for that equation). Correction for FVS: [nvel_f_ingy_subregion_23.patch](patches/nvel_f_ingy_subregion_23.patch).

## fiavbc/nvbeqdef.f + volume/NVEL/nsvb.f:72-78 VOLUME METHC 10 without FIAVBC: the raw ECOREG goes into the NVB equation number ⇒ "Bad integer" stop, exit 2 (FIXED: private oracle, 2026-12-25)

**Symptom.** `VOLUME … 10` (field 7) on an FIA-database stand: FVScs/ls/ne/op/pn/sn_up exit 2 with no .sum on the tiered
stands ("At line 73 of file nsvb.f, Bad integer for item 1 in list input"); any variant does on ECOREGION `231I`, `313A`, …
or a blank one ("End of file").

**Root cause.** sitset.f calls NVB_REGION_CHECK only `IF (LFIANVB)`, but NVBEQDEF for every METHC 10 species, so VEQNNC =
`NVB231I131`. NVBC reads VOLEQ(5:7) with a list-directed READ when column 7 is not '0'. `M332`, `0342` or `411` read fine
(the province only feeds the crown-loss biomass; column 7 is then zeroed).

**Fix** — `docs/patches/livecrash_nvbeqdef_raw_ecoreg.patch`: NVBEQDEF tests that READ with IOSTAT and, only when it fails,
cuts the division as NVB_REGION_CHECK does ('0000' when it is not one of the 19). Upstream draft: fvs-22.

**Divergence from stock FVS:** only where stock stops. No FVS43 message is added (stock has none here).

**FVSjl.** `nvbeqdef` (fiavbc.jl) does the same. FVS_InvReference shows the equation as NVBEQDEF built it (`NVBM332122`).
Cases: `<v>_<loc>_m*` in test/fixtures/legacyvol/voleqnum_cases.txt.

## volume/fvsoldgro.f (AK OCFVOL) — HEST tested unset, `R**32` and `R**33` underflow ⇒ SIGFPE on `VOLUME … 5` with FFE (FIXED: private oracle, 2026-12-25)

**Symptom.** FVSak_up exits 136 on any FFE stand with `VOLUME` field 7 = 5: fire/base/fmsvol.f sends METHC 5 to OCFVOL →
FVSBRUCEDEMARS → FVSOLDGRO (D ≥ 9, H > 40), which stops at fvsoldgro.f:55. VOLS itself does not get there.

**Root cause.** (a) `IF(HEST.GT.0.01)BK=BRATIO(…)` tests HEST for every tree, but it is set only when H < 0.01; (b) PROF1's
`R**32` underflows for R < 0.0655 and (c) the integral's `(1./33.)*R**33` for R < 0.079 (a point near the tip).

**Fix** — `docs/patches/livecrash_ak_fvsoldgro_underflow.patch`: `HEST=0.0` at entry; the two terms are 0 below those limits,
where they are > 20 orders of magnitude below the `R**1.5` / `R**2.5` they are subtracted from. Upstream draft: fvs-23.

**Divergence from stock FVS:** none on a run that stock completes (stock never returns from this routine under the traps).

**FVSjl.** `ocfvol_brucedemars` / `_fvsoldgro` (legacy_vol.jl) carry the same two limits. Cases ak_f5, ak_f5x, ak_1005_y_ffe5,
ak_1004_y_ffe5 in test/fixtures/legacyvol, oracle `/workspace/.fvsup/tmp/volbf1225/FVSak_vol`.

## ON volume methods 5, 6 and 9 — NVEL calls with too few arguments ⇒ SIGSEGV; blank-less VOLEQ loses FVS_InvReference (FIXED: private oracle, 2026-12-25)

**Symptom.** FVSon_up exits 139 at the first tree with `VOLUME` field 7 = 5 or 6, or `BFVOLUME` field 7 = 6 or 9. Method 8
(default), the CFVOLEQU / BFVOLEQU regressions and the methods that give no volume run.

**Root cause.** canada/on/varvol.f and ls/gvrvol.f kept old argument lists: (a) NATCRS's five `R9CLARK` calls lack
`TLOGS,NUMLOGP,NUMLOGS` (r9clark.f:283 `TLOGS = 0`); (b) GVRVOL's five `R9VOL` calls lack `MTOPP`; (c) `ENTRY OCFVOL` hands GVRVOL
`BTKFLG`, a dummy argument of the other entries only; (d) fire/base/fmsvol.f calls NATCRS with the U.S. list, ON's has 13
arguments; (e) canada/on/sitset.f never blanks `VOLEQ*11` and VOLEQDEF fills 10 characters: the 11th is a NUL in this build,
it ends the INSERT text in dbsreference.f, and FVS_InvReference has no row from the first such species on.

**Fix** — `docs/patches/livecrash_on_nvel_call_args.patch`: the calls completed (GVRVOL's MTOPP = BFTOPD), a local logical for
(c), an ON copy of fmsvol.f for (d) (bin/FVSon_sourceList.txt), `VOLEQ=' '` as in ls/sitset.f for (e). Upstream draft: fvs-24.

**Divergence from stock FVS:** none on a run that stock completes, except the FVS_InvReference rows of (e). Stock vs patched:
60/60 tiered ON keyfiles identical; of 103 synthetic stands 30 are identical, 6 (`VOLUME` 9, `BFVOLUME` 5) differ only by those
rows, and stock dies on 67.

**FVSjl.** ontario/volume.jl (`on_natcrs`, `on_gvrvol`, `on_cfvol`, `on_bfvol`). FVSjl also reproduces R9VOL's write into a blank
VEQNNB under METHC 5 (r9vol.f:46-49: FVS_InvReference BFVolEq `       000`). Cases on_* in
test/fixtures/legacyvol/voleqnum_cases.txt, oracle `/workspace/.fvsup/tmp/volbf1225/FVSon_vol`.

## ak/dgf.f:549 `LOG(TEMPD2**2 − TEMPD1**2)` = LOG(0) SIGFPE when predicted growth is below the Float32 ULP (FIXED: source guard, validated 2026-12-23)

**Symptom.** Live FVSak_up SIGFPE in DGF (`dgf.f:549` ← dgdriv.f:377 ← cratet.f:600 calibration ← fvs.f:207) on the
synthetic red-alder/alder fixture test/fixtures/southeastalaska/akcur (108 trees, D 3-29", three heights each).

**Root cause.** Tree 55 (AD, D = 3.0"): BASEDG = 5.1E-12 ⇒ DGPRED = 2.3E-11, so `DUP = D + DGPRED` rounds to D in
Float32, TEMPD2 = TEMPD1 (both 0x403A0337) and `LOG(0)` raises divide-by-zero. The next statement already floors DDS at
-9.21; −Inf + COR + DGCON would land there (same class as the CS `livecrash_dgf_alog0.patch`).

**Fix** — `docs/patches/livecrash_ak_dgf_log0.patch`: compute the argument, take the -9.21 floor when it is ≤ 0, else
`LOG(arg)+COR+DGCON` as before. Upstream report draft: /workspace/.postswap/resume/upstream_ak_dgf_log0.md.

**Private oracle.** `/workspace/.fvsup/tmp/akdgf/FVSak_dgffix` (`build.sh <dgf.f> <out>`, relink sha256-checked, only
dgf.o swapped). Zero regression: tiered/ak + southeastalaska keyfiles 96/96 identical (akcur, the crasher, excluded).

**FVSjl.** Julia's `log(0f0) = -Inf32` reaches the same floor; jl akcur = FVSak_dgffix (FVS_Summary, 1990 + 2000
FVS_TreeList, 108 records, bit-identical) — test/unit/test_ak_port.jl now checks the 2000 list (akcur_2000.live.csv).

## base/exbm.f `ENTRY BMIN` writes JOPPRT/IRECNT (dummies of ENTRY BMPPIN) ⇒ SIGSEGV on any BMIN keyword (FIXED: private oracle, 2026-12-23)

**Symptom.** Live FVSbc_up (and every build: all `bin/FVS*_sourceList.txt` link the `base/exbm.f` WWPB stub) dies with
SIGSEGV at exbm.f:128 ← initre.f `CALL BMIN(LKECHO)` on any keyfile with a `BMIN … END` block while keyword echo is on.

**Root cause.** `JOPPRT` and `IRECNT` are dummy arguments of `ENTRY BMPPIN` only; in `ENTRY BMIN` they are not associated
(F2018 15.6.2.5), so the echo WRITE dereferences a stale pointer (the FORMAT also has `A8` for the integer IRECNT).

**Fix** — `docs/patches/livecrash_exbm_bmin_echo.patch`: drop the echo WRITE and report like the sibling stubs (exmpb.f
MPBIN, exdftm.f DFTMIN): `CALL ERRGRO(.TRUE.,11)` and return (LKECHO kept referenced via LDANUW). Upstream report draft:
/workspace/.postswap/resume/upstream_exbm_bmin.md.

**Private oracle.** `/workspace/.fvsup/tmp/swap1/FVSbc_bmfix` (`build.sh <v> <unit> <patched.f> <out>`: relinks FVS<v>_up's
objects, sha256-checked, swaps only exbm.o). With BMIN: rc 30, FVS11 + FVS01 per BMIN sub-keyword, run completes. Zero
regression by construction: the patched lines execute only inside ENTRY BMIN, which every stock run that reaches it crashes.

**FVSjl.** BC already stubs BMIN (ext_stub_keywords ⇒ FVS11 / FVS01s, bit-identical .sum + FVS_Error vs FVSbc_bmfix).
The western US builds link the same stubs (exbm/exmpb/exdftm/exbrus/exdfb + exbudl), so stock
FVS{v}_up reject BMIN/MPB/DFTM/BRUST/DFB/WSBWE with FVS11 while FVSjl still runs those extensions there. The comparison with private
builds of the original code, and what will be rejected, is under "Known open items" in CERTIFICATION_STATUS.md.

## organon/execute2.f:909 EDIT_RUN reads an unset B0 for western hemlock (FIA 263) under SWO ⇒ SIGFPE (FIXED: private oracle, 2026-12-23)

**Symptom.** Live FVSoc_up SIGFPE in EDIT_RUN (`execute2.f:909` ← EXECUTE ← oc/dgdriv.f) whenever a WH record is reached
before any other species has set B0 — the "38 identical crashes, execute2.f:909 ×30" seen on PN/WC FIA stands run in OC
(varmrt section above). Minimal repro: the OC ECON fixture with its first two records changed to WH
(test/fixtures/econ_logs/ocwh.{key,tre}).

**Root cause.** The height-sanity loop `PHT = 4.5 + B0·DBH/(1 − B1·DBH)` sets B0 per species, but `CASE(263)` assigns it only
`IF(VERSION .EQ. 2 .OR. VERSION .EQ. 3)` / `IF(VERSION .EQ. 4)`; OC runs SWO (VERSION 1), so B0 keeps the previous tree's
value — or uninitialised stack memory for the first tree (an instrumented build read B0 = 0x00000000 for records 1-2;
the stock build traps). PHT only sets TWARNING(I), which nothing on the FVS side reads, so the value has no effect on any
output — only the trap does.

**Fix** — `docs/patches/livecrash_organon_edit_run_b0.patch`: `CASE(263)  B0=19.04942539` for every version (both
existing branches already use that value). Upstream report draft: /workspace/.postswap/resume/upstream_organon_edit_run_b0.md.

**Private oracles.** `/workspace/.fvsup/tmp/swap1/FVS{oc,op}_e2fix` (swap1/build.sh, relink sha256-checked, only execute2.o
swapped). Zero regression stock vs patched (.sum + .out): every tiered/oc + oregoncoast + econ_logs/oc* keyfile 105/105,
tiered/op + olympic + econ_logs/op* 103/103 (the one crasher in both builds is oporg, the known fvs-17 voleqns.f:844).

**FVSjl.** jl does not model the warning-only check; jl ocwh = FVSoc_e2fix (FVS_Summary, FVS_EconSummary,
FVS_EconHarvestValue bit-identical); locked by the `ocwh` case of test/integration/test_econ_logs.jl.

## {oc,op}/dgdriv.f ALOG(0): an EXECUTE stopped by EDIT_RUN hands back DGRO = 0 ⇒ SIGFPE (FIXED: private oracle, 2026-12-23)

**Symptom.** Live FVSop_up / FVSoc_up SIGFPE at `op/dgdriv.f:436` / `oc/dgdriv.f:448`
(`DDS = ALOG( (DIAGR * (2.0 * DBH(I) * BARK + DIAGR)) )` ← GRINCR ← TREGRO) on any stand with no stand age that is clear-cut
in cycle 1 and replanted with a big-6 species (5-year cycles). Repro: test/fixtures/ocop_clearcut/{opcca0,occca0}
(op0.db / oc0.db = the clearcut fixtures with FVS_STANDINIT_COND.AGE blanked). Likely the same site as the
"dgdriv.f:448 ×3" OC crashes noted in the varmrt section above (not re-run: no sweeps).

**Root cause.** SITSET makes an ageless stand uneven-aged (`{oc,op}/sitset.f:314-320` INDS(4)=0). The clear-cut cycle's DGDRIV
finds ITRN=0 and declares a bare-ground plant (`dgdriv.f:129-132` INDS(4)=1, INDS(11)=1). The next DGDRIV computes
`STAGE = IAGE+IY(ICYC)−IY(1) = 5`, `BHAGE = STAGE−5 = 0` (`dgdriv.f:190-196`), and EXECUTE's EDIT_RUN flags
`EVEN .AND. BHAGE .LE. 0` (SERROR(6), `organon/execute2.f:528-530`) ⇒ ERROR ⇒ EXECUTE RETURNs (`execute2.f:158-162`) before it
zeroes or writes a single output. DGDRIV only reports IERROR under DEBUG (`dgdriv.f:369-416`) and goes on to fold
/ORGANON/ DGRO into WK2: never written (ORGANON has not run in this stand) ⇒ DGRO = 0 ⇒ `ALOG(0)` traps under the makefile's
`-ffpe-trap=invalid,zero,…`. (Measured with an instrumented FVSop: ICYC 2 IERROR=1, SERROR(6)=1, STAGE=5, BHAGE=0, INDS(4)=1.)
The same stop is reachable in a stand where ORGANON already ran (e.g. SERROR(16): a second thin booking after a
BART(1)=0 one), where the copy-back silently reads the previous EXECUTE's DGRO/HGRO/CR2/MORTEXP by slot.

**Fix** — `docs/patches/livecrash_organon_dgdriv_alog.patch`: guard the argument, `IF(arg .LE. 0.0) DDS=-9.21 ELSE
DDS=ALOG(arg)` — −9.21 is the routine's own floor on the next line, so every non-trapping run is unchanged. The ignored
IERROR itself is left as FVS has it (that is the behaviour being ported). Upstream report draft:
/workspace/.postswap/resume/upstream_organon_dgdriv_alog.md.

**Private oracles.** `/workspace/.fvsup/tmp/dgdlog/FVS{op,oc}_dgdfix` (swap1/build.sh: stock objects, relink sha256-identical to
FVS{op,oc}_up first, only dgdriv.o rebuilt from dgdriv.{op,oc}.fix.f). Zero regression stock vs patched (.sum + .out, date/time
masked): every tiered/op + olympic + econ_logs/op* + ocop_clearcut/op* keyfile 106/106, tiered/oc + oregoncoast + econ_logs/oc*
+ ocop_clearcut/oc* 109/109 (the ageless repro cases excluded; the crashers in both builds are oporg, the known fvs-17
voleqns.f:844, and ocwh, the EDIT_RUN B0 trap above, which this build does not carry).

**FVSjl.** `organon_edit_run_error` (oregoncoast/organon_execute.jl) ports EDIT_RUN's reachable checks for the growth-cycle
EXECUTE; on an error the cycle copies back `organon_com` (/ORGANON/ DGRO/HGRO/CR2/MORTEXP as the COMMON holds them,
`organon_common_store!`) and STOR is not updated; `{op,oc}_organon_dds` floors arg ≤ 0 like the patch. jl opcca0/occca0 =
FVS{op,oc}_dgdfix (.sum + every FVS_TreeList/FVS_StrClass column) — test/integration/test_ocop_clearcut.jl.

## fire/sn|cs/fmcfmd.f:131-151 uninitialised `MOISWT` read in the low-fuel-model weights — SIGFPE on the strict build (FIXED: source init, validated 2026-12-23)

`MOISWT(ICLSS)` is a local array that is never initialised. In the hardwood / hardwood-pine / pine-hardwood branch
(IFFEFT 1-3, SMALL ≤ 6) only ONE element is assigned when the 3+-inch moisture MOIS(1,4) is ≤ 0.15 (`MOISWT(9)=1`) or
> 0.25 (`MOISWT(8)=1`); lines 146-150 then read BOTH `MOISWT(8)` and `MOISWT(9)`. The other one is stack garbage: on the
strict oracle (automatic locals, `-ffpe-trap=invalid,zero,underflow,overflow,denormal`) the product at :149
`EQWT(8) = (1.0 - (SMALL - 4)/2)*MOISWT(8)` traps (MEASURED FVSsn_up, SN FFE stand with `MOISTURE 1995 5 8 12 15 50 100
120` + `SIMFIRE 1995` — MOIS(1,4)=0.15: SIGFPE fmcfmd.f:149 ← fmburn.f:400 ← fmmain.f:170). On a release build the
garbage weight silently enters the FMDYN fuel-model weighting. CS carries the identical code (fire/cs/fmcfmd.f).

FIX: `MOISWT = 0.0` before the `SELECT CASE (IFFEFT)` (the intended "the other model gets no weight"). FVSjl already
zero-initialises it (src/engine/fire/fuel_model.jl). Patch: docs/patches/livecrash_fmcfmd_moiswt_uninit.patch. VALIDATED:
a private relink of FVSsn_up with the patched fmcfmd.f (built as /workspace/.fvsup/tmp/strict/instr/sn.moiswt, since removed; rebuild with instr_mod.sh + the patch) runs the stand to completion and FVSjl matches
it (.sum + TreeList + FFE tables); unchanged output on every stand whose MOIS(1,4) lies in (0.15, 0.25] (both weights
assigned — the kwfin_parms FFE fixtures). Upstream draft: /workspace/.postswap/resume/upstream_fmcfmd_moiswt.md.

2026-12-27: with several fires in a row, the garbage changes results on a build without traps (SN, 1000-hour moisture 15 %: the 2003 fire carries and
kills 169 instead of 9 trees per acre). FVSjl equals SN and CS builds with this patch in every table on 16 such runs.

## htgf.f ALOG(DG): a MISTGMOD proportion <= 0 zeroes DG ⇒ SIGFPE in AK/CI/IE/KT height growth (FIXED: private oracles, 2026-12-23)

**Symptom.** Live FVSak_up / FVSci_up / FVSie_up / FVSkt_up SIGFPE in HTGF (← GRINCR ← TREGRO) in the first cycle when a MISTOE
block carries `MISTGMOD` with a proportion of 0 (or a negative one) for an infected tree's DMR class:
ak/htgf.f:286, ci/htgf.f:440, ie/htgf.f:151, kt/htgf.f:114. The other western variants complete the same run.
Repro: test/fixtures/mistmod/{ak,ci,ie,kt}_zero.key.in (MISTGMOD 0.0 0.0 −0.5 −0.5 0.0 0.0 + MISTPINF).

**Root cause.** `mistoe/misdgf.f:150-161` clamps MISDGF to [0,1] and misin.f option 7 documents values near 0 as valid, so
DGDRIV's `DG(I)=DG(I)*MISDGF(I,ISPC)` can be exactly 0. The Wykoff height-growth form then takes its log:
`HTG(x)=EXP(CON+HDGCOF*ALOG(DG(x)))+BIAS` (ie/ci/kt, central record and both tripled copies), and AK's
`B6*LOG(DG10)` with `DG10 = DGLT/BRAT`, DGLT being DG(I) *before* the routine's own `IF(DG(I).LE.0.) DG(I)=0.0001` (:245).
The repository makefile builds with `-ffpe-trap=invalid,zero,…`, so log(0) traps.

**Fix** — `docs/patches/livecrash_htgf_alog_dg.patch`: ie/ci/kt `IF(DG(x).GT.0.0) THEN <expression> ELSE HTG(x)=BIAS` (EXP(−∞) = 0,
the untrapped value); ak `IF(DG10.LE.0.0) THEN HTG(I)=0.1; GO TO 161` (the untrapped path ends at the routine's own
`IF(DG(I).LE.0.04) HTG(I)=0.1`). Upstream report draft: /workspace/.postswap/resume/upstream_htgf_alog_dg.md.

**Private oracles.** `/workspace/.fvsup/tmp/htgfdg/FVS{ak,ci,ie,kt}_htgfix` (build.sh: stock objects, relink sha256-identical to
FVS<v>_up first, only htgf.o rebuilt). Zero regression stock vs patched (.sum + .out, date/time masked): every tiered keyfile of
the four variants, 442/442 identical (regress.py).

**FVSjl.** IE/CI/KT HTGF take the EXP term as 0 for DG ≤ 0 (central and tripled copies; previously the central record was skipped
with HTG 0 and its copies left flat); AK already reached HTG 0.1. jl {ak,ci,ie,kt}_zero = the patched builds (.sum +
FVS_TreeList + FVS_DM_*) — test/integration/test_mistmod.jl.

## SPDECD accepts the blank species slots (WC 6/38, PN/OP 38) ⇒ PLANT with that index SIGFPEs in smhgdg.f:279 (NOT patched: invalid input)

**Symptom.** Live FVSwc_up (and FVSpn_up / FVSop_up for 38) SIGFPE at `vwc/smhgdg.f:279` (← ESSUBH ← ESTAB ← ESNUTR ← GRADD)
when an ESTAB `PLANT` (or any SPDECD species field) names species 6 or 38 by number. Those JSP slots are blank (`'   '`,
wc/blkdat.f:136-142) and carry no coefficients, so `HG5=DGS/BETA(ISPC)` divides by BETA = 0. Tree records cannot reach them
(a blank / "6" / "38" tree code maps to OT); only SPDECD's numeric index does (it accepts any 1..MAXSP).
Repro: scratchpad crw/pl.key (WC thinmist tree list + `PLANT 1991 6 300` / `PLANT 1991 38 300`).

**Not patched.** A slot without a code is not a species; the fix belongs in input validation (SPDECD should reject an index
whose JSP code is blank, like an out-of-range one), not in a value for the growth equations. FVSjl fails on the same input
(NaN in the establishment height growth). The only other consumer, FMCROWW with SPIE 0 (fmcrow.f ISPMAP 0 for these slots),
is ported from the reading (zero crown, test_core_resid.jl) — unreachable live for the same reason.

## DBS user-SQL defects (dbsprssql.f, dbsin.f STANDIN); item 1 can crash (RVAL patched 2026-12-24)

1. **dbsprssql.f:56-73 inverted ALGKEY test.** For a `%NAME%` token in a scheduled SQLIN/SQLOUT, `CALL ALGKEY(CTOK,…,IRETVAL,IRC)`
   returns the variable code in IRETVAL (non-zero when found) and EVLDX never changes it, yet the substitution is taken under
   `IF(IRETVAL.EQ.0)`. A variable ALGKEY knows becomes ` NULL`; an unknown name substitutes RVAL — a local that the
   `-fno-automatic` build keeps from the last EVLDX call. MEASURED FVSsn_up (test/fixtures/dbssql sn_sql): `%BBA%` ⇒ NULL,
   `%ZZQQ%` ⇒ the BBA value. Intended: `IF(IRC.EQ.0)`.
   **Crash (2026-12-24):** the strict/stock build is NOT `-fno-automatic`, so RVAL is an uninitialised stack local whenever
   no EVLDX call in this invocation defined it; IFIX of the garbage traps (`-ffpe-trap=invalid`): SIGFPE at dbsprssql.f:103
   (DBSEXECSQL ← DBSEVM ← EVTSTV ← FMMAIN fmmain.f:220). MEASURED FVSsn_up: a dated SQLOUT with `… WHERE name LIKE 'FVS%'`
   (the text after the lone '%' becomes an unknown "token") on a two-stand FFE run, exit 136, no further output. Patch
   docs/patches/livecrash_dbsprssql_rval_uninit.patch (`SAVE RVAL` + `DATA RVAL/0.0/` — keeps the inverted test, makes the
   stale value defined: the last EVLDX value of the run, 0 before any). Private oracle
   /workspace/.fvsup/tmp/dbst1224/sn/FVSsn_rvalfix (build.sh sn); byte-identical to FVSsn_up on test/fixtures/dbssql (all
   tables.sha256). FVSjl (`ev_x.sql_rval`, io/dbs_sql.jl) follows the patch, 0 at the start of a run and carried from stand to stand; case
   test/fixtures/dbs_timing sn_pct (`%NoSuchVar%` first ⇒ 0; LIKE 'FVS%' fails to prepare, no crash; `%BBA%,%NoSuchVar%` ⇒
   NULL, BBA). Upstream draft: /workspace/.postswap/resume/upstream_dbsprssql_rval_uninit.md.
2. **dbsprssql.f FVSCASE leaves KODE = 0.** The FVSCASE branch never sets KODE = 1, so a statement whose last substitution is
   `%FVSCASE%` fails with "SQLOUT/SQLIN PARSING FAILED".
3. **dbsin.f option 7 STANDIN can never succeed.** DBSIN_GETCMD always appends ';' to the column list, which DBSPRS keeps on
   the last column, so the built statement is `SELECT c1,c2; FROM FVS_StandInit …`; the prepared statement ends before FROM.
   MEASURED FVSsn_up (dbssql sn_standin): "no such column", SQL COMMAND FAILED. (Inv_Year is also IY(1) at keyword time, 0
   unless INVYEAR came first.)

**Divergence from stock FVS (0.4.4):** the following results.

- FVSjl has the corrected result since 0.4.4. Changed: values of known Event Monitor names in SQLOUT and SQLIN commands, which are no longer NULL, and unknown names, which are NULL (all variants). Correction for FVS: [dbsprssql_event_monitor_names.patch](patches/dbsprssql_event_monitor_names.patch).
- FVSjl has the corrected result since 0.4.4. Changed: SQL commands that end with %FVSCASE% inside quotes (all variants). Correction for FVS: [dbsprssql_fvscase.patch](patches/dbsprssql_fvscase.patch).
- FVSjl has the corrected result since 0.4.4. Changed: the STANDIN command, which reads the stand columns (all variants). Correction for FVS: [dbsin_standin_semicolon.patch](patches/dbsin_standin_semicolon.patch).

## base/algcmp.f:340-344 exponent number without a '.' ⇒ READ(G20.0) runtime error, run aborted (FIXED: private oracle, 2026-12-23)
- ALGCMP scans `1E-1` / `2E3` / `1E+2` as one number token (the 'E' may take its sign, :302-311), then appends '.' to any
  number token without one (:340-343) ⇒ `1E-1.`, which `READ (CTOK,'(G20.0)') RLNUM` (:344, no IOSTAT) cannot convert:
  "Fortran runtime error: Bad value during floating point read", exit status 2, no output tables. Same for any unreadable
  number token (`3E`, `3NE4`). MEASURED FVSsn_up: `COMPUTE … X = 1E-1*10` aborts while reading the keywords.
- Patch docs/patches/algcmp_number_read.patch: no '.' appended when the token has an 'E'; `IOSTAT` ⇒ GOTO 470 ("AN ILLEGAL
  VARIABLE WAS FOUND", IRC 7 ⇒ FVS12). Private oracle /workspace/.fvsup/tmp/algfix/<v>/FVS<v>_algfix (build.sh <v>);
  byte-identical to FVSsn_up on test_em_functions sn_err. jl (ev_compile) follows the patched semantics; case sn_algnum.
  Upstream draft: /workspace/.postswap/resume/upstream_algcmp_number_read.md.

## Event-monitor expression semantics FVS has that are easy to mistake for bugs (reproduced, not patched)
- A COMPUTE of a logical expression stores XREG(1) — the first value left at the bottom of the real stack — not 1/0:
  `X = 3 NE 4` = 3, `X = YEAR GT 0` = YEAR (algevl.f 1020: ILSTK+IXSTK = 1 is "ok", EVTSTV reads XREG(1)).
- Only '(' ',' and the logical/relational operators make a following '-' unary (LSTONE, algcmp.f); after `* / + - **` it
  is binary, so `2*-3`, `2--3`, `2**-2` underflow ⇒ undefined (write `2*(-3)`). `**` is LEFT-associative (pop on equal
  precedence): `2**3**2` = 64. Bare operator words are operators anywhere (`EQ 3 4` = 3; `X = AND` underflows).
- A ')' or ',' with no '(' on the operator stack leaves NTMP = 1 (the DO variable after a full loop), so the bottom
  operator is emitted twice: `1+2)` ⇒ `1 2 + +` ⇒ undefined (no compile error).

## base/triple.f:94-99 — six FIAVBC arrays are written to slot ITRN instead of the new copy ITFN (repaired in 0.4.4)
TRIPLE copies every per-record attribute of record I to its two new copies ITFN = ITRN+2I−1 and ITRN+2I, but six of the
FIAVBC (LFIANVB) arrays use the wrong subscript:
```fortran
      FOLI_BIO(ITRN) = FOLI_BIO(I)          ! triple.f:94  (ABVGRD_BIO/MERCH_BIO/CUBSAW_BIO above use ITFN)
      ABVGRD_CARB(ITRN) = ABVGRD_CARB(I)    ! :95
      MERCH_CARB(ITRN) = MERCH_CARB(I)      ! :96
      CUBSAW_CARB(ITRN) = CUBSAW_CARB(I)    ! :97
      FOLI_CARB(ITRN) = FOLI_CARB(I)        ! :98
      CARB_FRAC(ITRN) = CARB_FRAC(I)        ! :99
```
Effect: (1) a tripled copy keeps whatever its slot held for these six values — what TREDEL left there (TREMOV swaps,
tremov.f:65/133/172), 0 for a never-used slot; (2) slot ITRN is overwritten 2·ITRN times and ends with record ITRN−1's
values (the I = ITRN pass copies the slot onto itself). ie/vols.f recomputes all six for every record with PROB > 0
(ie/vols.f:130 `IF(P.LE.0.0) GO TO 200`), so the defect is visible only on records VOLS skips: records whose PROB a
cycle's mortality drove to 0 report the stale values in FVS_FIAVBC_TreeList (and anything reading them before the next VOLS).
MEASURED (FVSie_up, FIAVBC + FFE SIMFIRE/SALVAGE 2010, IE stand 3285544010690 = test/fixtures/fiavbc/ie_ffe): the 2012
FVS_FIAVBC_TreeList rows of the tripled copies (TreeIndex 115-120) of three dead subalpine-fir seedling records report
CarbFrac 0 while their parent records report 0.481; FVSjl copying the parent gave 0.481 (6 cells).
FVSjl up to 0.4.2 reproduced it (`triple_fvb6_slot!`, src/core/trees.jl, called from `triple_records!`; per-slot shadow
`TreeList.stale_fvb6` maintained by `_stale_slot!` in TREDEL). The intended code is `…(ITFN) = …(I)` for all six.
No patch or upstream draft (the effect is limited to FIAVBC outputs of PROB-0 records).

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the biomass, carbon and carbon fraction columns of FVS_FIAVBC_TreeList for tripled trees that die within the cycle or are cut (all variants, keyword FIAVBC). Correction for FVS: [triple_biomass_slot.patch](patches/triple_biomass_slot.patch).

## BC / ON: FIAVBC (keywds.f option 147) falls through the INITRE computed GO TO into PROCESS (repaired in 0.4.4)
Both builds take their keyword table from the shared base/keywds.f (FIAVBC = entry 147), but their own INITRE dispatch
stops short of it: canada/bc/initre.f:228-243 `GO TO (…, 14600), NUMBER` has 146 targets and metric/vbase/initre.f
(ON) 145. An out-of-range computed GO TO continues with the next statement, which is option 1 (PROCESS). Their DBSIN
(metric/dbsqlite/dbsin.f) has no VBCSUMDB/VBCTRLDB/VBCCUTDB/VBCATRDB either (dbsqlite/dbsin.f:51-52 adds them as 40-43).
MEASURED (FVSbc_dbfix on BC SkyRanch-Control, FVSon_up on ON 21047926010661; keyfile = test/fixtures/fiavbc/pn_db
layout): the main output echoes `FIAVBC     PROCESS THE STAND.`, the stand is projected without any NSVB volume or
FIAVBC table, the keywords after FIAVBC start a second stand (blank StandID, FVS08 "TOO FEW PROJECTABLE TREE RECORDS"),
and each VBC*DB record raises FVS01 "INVALID KEYWORD". No crash. PRMFROST (option 146) does the same in ON. Neither version has the code for these keywords, so the card is
refused: FVS01, and the stand is read on (fixtures bc_proc, on_proc). See [Faults that were listed as unclear](#faults-that-were-listed-as-unclear-all-variants-2027-01-01-repaired-in-044).

## organon/vols.f (OC/OP) under FIAVBC: unsubscripted `CUBSAW_CARB = 0` and no `SCFV(I) = SCF` (repaired in 0.4.4)
organon/vols.f:357 writes `CUBSAW_CARB = 0` where ie/vols.f:226 writes `CUBSAW_CARB(I) = 0`; on the whole array this zeroes
every record's sawlog carbon at each record VOLS processes, so after VOLS only the last processed record (the last live
one, or at the inventory the dead record in slot MAXTRE) keeps a nonzero CUBSAW_CARB. organon/vols.f also omits
ie/vols.f:207-208 (`… .OR. LFIANVB) SCFV(I)=SCF`), so the sawlog cubic of OC/OP stays 0 under FIAVBC, and it leaves MCFV
without the cubic defect (`IF(.NOT.LFIANVB)`, :452) while applying the board defect to SCFV unconditionally (:537/:540).
MEASURED (FVSop_up, OP 12973618010497 = fixture op_db): FVS_FIAVBC_TreeList has exactly one record per year with
SawCarb > 0 (TreeIndex 3000 at 2005, 6 afterwards) and SCuFt = 0 everywhere; FVS_FIAVBC_Summary SawCarb is that one
record's value. FVSjl up to 0.4.2 reproduced it (`_fiavbc_override!` with `scfv0`). Intended: `CUBSAW_CARB(I) = 0` and the
ie/vols.f SCFV assignment. No patch (the volume and the other biomass outputs are unaffected).

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the sawlog carbon columns of the FIAVBC tables (OC and OP, keyword FIAVBC). Correction for FVS: [organon_cubsaw_carb_subscript.patch](patches/organon_cubsaw_carb_subscript.patch).

## estb/estime.f `SQRVEC(IYR−IEVTYR+1)` has no bound check — index > 20 reads past the array (NOT patched: unreachable)

`SQBWAF = Σ SQRVEC(IYR−IEVTYR+1)` over the BUDWORM years in `[IEVTYR, KDT]` indexes the `REAL SQRVEC(20)` DATA table
(SQRVEC(k) = √k − √(k−1)) with no check. Past 20 it reads whatever the linker placed after it — in FVSie_up, 16 bytes of
padding and then estock.f's `SHAB` DATA — so the result is binary-specific. ESNUTR keeps every caller at k ≤ 20: a tally is
cancelled once `KDT+1−IDSDAT > 20` (esnutr.f:192), the AUTOES ingrowth IDSDAT is `IY(ICYC+1)−20`, and ZMECH/ZBURN/KDTOLD
lie inside those windows. FVSjl (`es_estime`) continues the table's own formula √k − √(k−1) past 20 instead of mimicking
a layout-dependent read. Upstream fix: extend the formula or clamp the index.

## ci/htgf.f:466-472 the DEBUG trace formats locals the woodland branches never set — SIGFPE on the strict build (NOT patched: DEBUG only)

With `DEBUG` on, `WRITE (JOSTND,9000) HTG(I),CON,HTCON(ISPC),H2COF,D,WK1(I),HGLH,HTNEW,HDGCOF,…` runs for every tree, but
the CI woodland species (CASE 14, 15 — e.g. curlleaf mountain-mahogany) compute HTG without assigning CON/H2COF/D/HGLH/
HDGCOF. Formatting the uninitialised REALs trapped (`-ffpe-trap=…,denormal`) inside libgfortran: FVSci_up SIGFPE at
htgf.f:468 on FIA 12276084010690 (`DEBUG` + any ESTAB). Without DEBUG nothing reads them, and FVSjl has no DEBUG trace, so
no projection is affected. Upstream fix: initialise those locals (or print them only on the branches that set them).

## vbase/prtrls.f FORMAT 20 (eastern TREELIST record with PROB or dead PROB ≥ 9999.9995) ⇒ runtime error, run aborted (FIXED: private oracle, 2026-12-23)
- PRTRLS writes an eastern (CS/LS/NE/SN) TREELIST record with FORMAT 21, or with FORMAT 20 when `P` or `DP` ≥ 9999.9995.
  FORMAT 20 (`A8,1X,2I4,I5,F9.3,…`) is an old layout that no longer matches the item list: item 3 is the A2 species code
  `NSP(ISP(I),1)(1:2)` and meets the second `I4` ⇒ "Fortran runtime error: Expected INTEGER or UNSIGNED for item 3 in
  formatted transfer, got CHARACTER" (prtrls.f:384), exit status 2, no .sum, run aborted mid-projection. The western pair
  23/24 is correct (24 = 23 with F8.2 probabilities). MEASURED FVSls_up: east_sweep/ls_176140322010661 + `VOLUME …5`, FFE
  SIMFIRE 2 and `TREELIST 0` (a post-fire regen record of ≥ 10000 TPA) aborts.
- Patch docs/patches/livecrash_prtrls_format20.patch: FORMAT 20 = FORMAT 21 with F8.2 probabilities. Private oracles
  /workspace/.fvsup/tmp/prtrls20/FVS{cs,ls,ne,sn}_prtrls20 (build.sh <v>: the untouched relink is sha-identical to
  FVS<v>_up, then prtrls.o recompiled). Only the .trl text changes: on a non-crashing case (dvee ff_ls_imc0) every DB table
  and the .sum are identical to FVSls_up. Case test/fixtures/dvee ff_ls_trl20 (golden from the
  private oracle). Since 2026-12-28 FVSjl writes the text file too; see "TREELIST and FVSSTAND with 10,000 trees per acre" below.

## fvsvol.f OCFVOL / vvolume/twigcf.f read IMC(0) when FFE volumes a METHC 5 species (CS/LS/NE) — emulated, NOT patched
- fire/base/fmsvol.f:137-139 sends METHC 5 (DVEE) and 8 to `OCFVOL(…,IT)` with `IT = 0`; OCFVOL's CS/LS/NE branch tests
  `IMC(IT) .GE. 3` and TWIGCF picks its coefficients by `IMC(I)` (CS 1 ⇒ A else C, VM only for IMC ≤ 1; LS 2 ⇒ ×LSC1;
  NE VM only for IMC = 1). IMC(0) is one element before the array: in COMMON /ARRAYS/ IDTREE precedes IMC, so it reads
  IDTREE(MAXTRE) — the id of the first inventory dead record read (intree.f:544-546; fvs.f:352 resets IREC2 but never
  clears the slot), 0 for a stand without dead records, or a live record's id when the list fills slot MAXTRE. FFE's
  snag/stem/crown volumes therefore depend on a tree id: first dead id ≥ 3 ⇒ VN = VM = 0 (every bole = the 1-inch cone).
  No crash (an aliased in-bounds read), so not patched; jl emulates it (src/engine/twigcf.jl `ocfvol_imc0`). MEASURED
  FVS{cs,ls,ne}_up: test/fixtures/dvee ff_{cs,ls,ne}_imc{0,1,2,…} (NE IMC(0)=1 from a copied stand with that id set to 1).
- Related, unreachable: ie/vols.f:191-193 (the CS/LS/NE VOLS) calls OCFVOL for METHC 8 into VN/VM but then stores TCF/MCF/
  SCF, which :169-171 zeroed ⇒ the TWIGS cubic option would report 0. VOLUME/BFVOLUME remap methods 1,2,3,4,7,8 to 6 at
  read time (vbase/initre.f:1800-1809 FVS48 / :1970-1980 FVS47), so neither this nor OBFVOL/TWIGBF is reached; jl ports
  the remap. Upstream draft: /workspace/.postswap/resume/upstream_ocfvol_imc0.md.

## canada/newmist (BC NEWSPRED): DMBCI echo WRITE dies on every valid card; DMCAP 0 / small DMCAP trap in DMCYCL (FIXED: private oracle, 2026-12-23)

**(1) metric/newmist/misin.f:1361 DMBCI.** The keyword echo
`WRITE(JOSTND,2902) KEYWRD,I,KARD(2)(1:3),(BC(I)%Mort(K),K=1,ACTIVE),…` feeds FORMAT 2902
`(/A8,/T8,'…Agent: ',I2,/T8,'Host species: ',A,' (CODE= ',I2,')',…4F10.1…)` — the `(CODE= ',I2,')'` edit has no integer
item, so the first REAL (Mort(1)) meets `I2` and gfortran stops the run: `Fortran runtime error: Expected INTEGER or
UNSIGNED for item 4 in formatted transfer, got REAL` (misin.f:1362 ← initre.f:3448). Every DMBCI card with a valid agent
(1..5) kills the run while the keywords are read (MEASURED FVSbc_up and FVSbc_dbfix, YSM029-265, `DMBCI 1 PL` + its three
records). FIX: write the decoded species code, `KARD(2)(1:3),ISPL,` (the `BC(I)%Spp = ISPL` just above).

**(2) canada/newmist/dmcycl.f:509-510 DMCAP pushback.** `New = xPrv + (DMCAP(ISPC)-xPrv) *
(1.0 - EXP((-1.0/DMCAP(ISPC)) * (xNow-xPrv)))` runs for every crown third of every host record every simulated year.
The life-history pools are not bounded by DMCAP (YSM029-265 cycle 1: xPrv 2744.6 vs DMCAP 3), so when a third's
observable loading falls (xNow < xPrv) the argument is (xPrv−xNow)/DMCAP: with DMCAP 1 tree 10 third 3 has
xNow 2530.8, xPrv 2744.6 ⇒ EXP(213.8) overflows ⇒ SIGFPE (strict trap set) at dmcycl.f:510 ← dmtreg.f:509 ← mistoe.f:252
← gradd.f:96. DMCAP 0 — what a blank DMCAP field gives (misin.f opt 22: blank or < 0 ⇒ 0) — traps at once on −1.0/0.
A release build gets ±Inf/NaN pools instead.

The exponential is the cause: for a loading above DMCAP that falls, `(DMCAP-xPrv)` and `1-EXP(+)` are both negative, so the
new loading is larger than the old one, and more so the next year. The inventory gives a crown third a loading of up to 2, so any
DMCAP below 2 leads there. MEASURED (FVSbc_up, the ten stands of test/fixtures/tiered/bc): nine of them stop with DMCAP 0.5, 1.0 and
1.5, five with 1.9, none with 1.99; Fir.20 has no mistletoe.

FIX: the stock value is kept until the loading is more than 1000·DMCAP (or the argument more than 60); it is then DMCAP. From there
stock is about one simulated year from the overflow. DMCAP ≤ 0 takes the IEEE limits for growth (EXP(−Inf) = 0 ⇒ xPrv + (DMCAP − xPrv)) and
leaves the pools unscaled for a fall; no change keeps xPrv; an argument < −87 gives 1.0 − EXP = 1.0 without the underflow trap.

Patch (both): docs/patches/livecrash_bc_dmcap_dmbci.patch. Private oracle `/workspace/.fvsup/tmp/bcdm/fix2/FVSbc_dmfix` (build.sh there;
sha256 05b28aa2506e37a66a42258c22098348f44ff5876c4da83bc3f65156c320986b). It runs DMCAP 0, 0.01, 0.1, 0.5, 1, 1.25, 1.5, 1.9, 2 and 3 on five stands,
and its .sum is that of FVSbc_up in the 11 of these 50 runs that were made with both and that stock finishes. `DMBCI` only loads an
agent; DMBCA applies it (misin_dmbca_schedule.patch, [Faults that were listed as unclear](#faults-that-were-listed-as-unclear-all-variants-2027-01-01-repaired-in-044)). FVSjl: `dm_pushback`
(src/variants/britishcolumbia/newspred.jl); goldens cap0, cap01, cap05, cap1, cap15 and bci come from FVSbc_dmfix.

**Divergence from stock FVS:** with a DMCAP below 2 FVSjl runs where FVS stops; a runaway loading is set to DMCAP.
Upstream draft: fvs-92 (/workspace/.postswap/resume/upstream_bc_dmcap_dmbci.md has the DMBCI part).

## fire/vbase/fmburn.f + fmpofl.f (and the canada/metric copies) scorch height 63/(140−T): T = 140 °F divides by zero ⇒ SIGFPE (FIXED: private oracle, 2026-12-23)

The Van Wagner scorch height `SCH = (63.0 / (140.0 - ATEMP)) * (BYRAM ** (7.0/6.0) / (BYRAM + FWIND ** 3.0) ** 0.5)` is
singular at 140 °F (60 °C, the lethal foliage temperature) and no code path guards it. It occurs in four sources, each at
two sites (surface fire and the crown-fire FINTEN recompute):

| source | sites | linked by | temperature |
|---|---|---|---|
| fire/vbase/fmburn.f | :471, :579 | all 22 US FFE variants | SIMFIRE field 4, `ATEMP = INT(CPRMS(3))` (fmburn.f:286) |
| canada/fire/bc/fmburn.f | :490, :599 | BC, ON | the same, after metric fmin.f converts °C (`ARRAY(4)*CtoF1+CtoF2`) |
| fire/vbase/fmpofl.f | :162, :190 | all US FFE variants | POTFTEMP (fmin.f opt 36), REAL, not truncated |
| metric/fire/vbase/fmpofl.f | :198, :233 | BC, ON | POTFTEMP in °C (metric fmin.f) |

(wwpb/bmfire.f:308 has the same expression, but there ATEMP is hard-coded to 70 or 90 °F, bmfire.f:131-164, so it cannot be reached.)

Because SIMFIRE truncates, every temperature in [140, 141) °F traps, which in the metric builds is 60.0 to 60.55 °C.
MEASURED (all with `ulimit -c 0`):
- FVSie_up 3356357010690, `SIMFIRE 2 , , 140`: SIGFPE at fmburn.f:472, called from fmmain.f:170 and gradd.f:118.
- FVSie_up, `POTFTEMP 140 140`: SIGFPE at fmpofl.f:163, called from fmmain.f:196. This is the potential-fire report, which runs every cycle.
- FVSbc_up YSM029-265, `SIMFIRE` at 60 °C and at 60.1 °C: SIGFPE at canada/fire/bc/fmburn.f:491.
- FVSbc_up, `POTFTEMP 60 60`: traps.

A release build instead gets SCH = +Inf (or NaN if BYRAM is 0), and that value then flows into FMEFF and the reports.

On the strict oracles the neighbouring temperatures run. 139 °F gives Scorch_Ht 32069 ft. 141 °F gives a negative scorch
(−32069 ft) and 150 °F gives −3207 ft. That is a second consequence of the same singularity, and it is non-trapping in the US
variants (see the sprout-age bug below).

FIX (minimal guard; every non-trapping input stays bit-identical): `SCHDEN = 140.0 - T; IF (SCHDEN .EQ. 0.0) SCHDEN = 1.0`.
A zero denominator becomes 1, which is the value at 139 °F, the nearest temperature SIMFIRE can represent below the pole.
This matches the physical limit from below: at the lethal temperature the whole crown scorches.
Temperatures above 140 °F keep their stock (negative) scorch. The upstream note proposes rejecting T ≥ 140 when the keyword is read instead.

Patch: docs/patches/livecrash_fmburn_scorch140.patch (`git apply`-clean on upstream-1220 9f4c056d).

Private oracles: /workspace/.fvsup/tmp/fm140/FVSie_fm140 and FVSbc_fm140. They are built by build.sh in that directory, which
relinks FVS{v}_up's objects (the untouched relink reproduces the strict sha256) and recompiles fmburn.o and fmpofl.o with the
stock strict flags. The sha256 values are:
- FVSie_fm140: 88dd69144be11b5915db4d1c4f6f92ab971511b6f6131ecbe0701325ee971764
- FVSbc_fm140: 955e644d0645e3243f529d9b92d6f84c9be734cd9f5788f1a01a3782ab9149c4 (scorch guard only; rebuilt 2026-12-23 with the htgf/regent guards of the section below ⇒ 64f3f7714f91024ded4044c5034a922c4745e6667eba85a635aec9f0cc34b628)

Zero regression: at 139, 141 and 139.5 °F (SIMFIRE and POTFTEMP) and at 59.9, 60.1 and 60.6 °C (BC POTFTEMP), and at
59.9 °C (BC SIMFIRE), every output table and the .sum match the stock oracle.
At the singular input the guarded run equals the 139 °F run. The only difference is FVS_PotFire_Cond, which records the
temperature itself.

FVSjl ports the guard as `_sch_den` (src/engine/fire/fire_effects.jl), used at all four sites. Test:
test/integration/test_fm140.jl, with goldens from test/fixtures/fm140/make_goldens.py.

Upstream draft: /workspace/.postswap/resume/upstream_fmburn_scorch140.md.

## fire/base/fmkill.f:60-64 FMKILL sprout age falls back to PBURNYR = −1 ⇒ ~2000-year-old sprouts; BC then traps in htgf (repaired in 0.4.4)

`IF ((IY(ICYC+1) - BURNYR) .LE. IFINT) THEN ISHAG = IY(ICYC+1)-BURNYR ELSE ISHAG = IY(ICYC+1)-PBURNYR`.

BURNYR is set only when SCH > PBSCOR (fmburn.f:414/478, where PBSCOR comes from SNAGPBN field 5, default 0).
PBURNYR is set only by a PILEBURN (fmtret.f:137), and starts at −1 (fminit.f:112).

So a fire that burns and kills, but whose scorch does not exceed PBSCOR, ages every fire-killed sprout IY(ICYC+1)+1 years.
This happens with a negative scorch (T > 140 °F) or with any SNAGPBN PBSCOR above the scorch height.

MEASURED:
- FVSie_up 3356357010690, SIMFIRE 2 at 141 °F: the 2022 fire-killed MM sprouts are 1184-1482 ft tall.
- FVSie_up, `SNAGPBN , , , , 1000` + SIMFIRE 2 at 70 °F: the run completes with the same fallback.
- FVSbc_up YSM029-265, the same two keywords: SIGFPE at canada/bc/htgf.f:2106, called from htgf.f:1635 and grincr.f:447 (the
  V3HTG EXP/product underflows on 317-356 m aspen sprouts). It also traps at SIMFIRE 60.6 °C (141 °F).
- Adding a same-cycle `PILEBURN 2 1 1 1 1 0` (which sets PBURNYR) makes the BC run complete. That confirms the root cause.

The comment at fmkill.f:54-58 states the intent: "If there was a simulated fire this cycle, use its year …". A fire whose scorch
stays under PBSCOR is still a simulated fire this cycle, so the fallback is a bug.

FVSjl up to 0.4.2 ported the STOCK rule (fmburn.jl `_ishag`), so it matches FVSie_up (test_fm140 cases ie_s141, ie_pbs, ie_pbspile,
ie_fadj), and on BC it matches the guarded FVSbc_fm140 (bc_pbs, bc_s606).

The reference programs used for testing up to 0.4.3 leave FMKILL as it is and only guard the stops it leads to in BC (next section).

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: age, and through it height growth, of sprouts of trees that die in the cycle of a fire with SNAGPBN (all variants with the fire extension). Correction for FVS: [fmkill_sprout_age.patch](patches/fmkill_sprout_age.patch).

## canada/bc/htgf.f:2101-2109 V3HTG underflow + canada/bc/regent.f:1401 small-tree HTGRL overflow on FMKILL-fallback sprouts — SIGFPE (FIXED: private oracle, 2026-12-23)

Root cause: the FMKILL PBURNYR = −1 sprout-age fallback (previous section, left stock). BC fire-killed aspen then re-sprout
about 2000 years old, i.e. about 900-1170 ft tall. Two strict-build traps follow, in this order:

| site | expression | what traps | measured operands (YSM029-265, `SNAGPBN , , , , 1000` + `SIMFIRE 2`) |
|---|---|---|---|
| htgf.f:2101-2109 V3HTG (both the NEW and the OLD V3 branch) | `(…)·HTM**(…)·EXP(COEF·HTM·HTM)` | EXP or product underflow | 9 AT records of 1040-1167 ft: 8 with an EXP argument from −88.07 to −107.6, 1 with argument −85.35 (EXP normal) but a product of 6.8e-39 |
| regent.f:1401 (V3 non-SBS small-tree HTGRL) | `EXP(MAX(-88.0,HTGRL)) * MtoFT` | EXP overflow | 18 AT records of 922-1149 ft, HTGRL ≈ 1516.7 (RDJ = −82948.85) |

Guarding htgf alone moves the trap to regent.f:1401. With both guards the run completes.

PATCH (docs/patches/livecrash_bc_htgf_sproutage.patch; private oracle /workspace/.fvsup/tmp/fm140/FVSbc_fm140, sha256 64f3f771…,
`build.sh bc` = FVSbc_up objects + fmburn/fmpofl/htgf/regent recompiled with the stock strict flags):
- V3HTG computes the stock factors (same operation order) and returns 0 growth when the EXP argument is below −87.33654 (the
  smallest REAL whose EXP is normal) or when |product| < FLT_MIN. Otherwise HTGM is the stock product.
- regent.f returns 0 growth when DBLE(HTGRL) > LOG(HUGE/MtoFT), i.e. exactly where EXP(HTGRL)·MtoFT overflows. Otherwise the
  stock line runs.

Why 0 growth: it is what non-trapping IEEE gives on the underflow side (a subnormal), and it keeps the overflow side finite. Both
guards fire only where stock traps.

ZERO REGRESSION: FVSbc_fm140 is sha-identical to FVSbc_up, on the .sum (minus the −999 wall-clock header) and on every output
table, for all 90 tiered BC keyfiles (test/fixtures/tiered/bc, 10 stands × 9 regimes) and for every non-trapping test_fm140 BC case.

FVSjl ports both guards (britishcolumbia/height_growth_coefficients.jl `bc_v3_htg`, regent_coefficients.jl `bc_v3_sthg`). In jl
the htgf guard is visible only in the TreeList HtG column (0 vs a subnormal), so the strict case bc_pbs writes a TreeList.

## canada/bc/log.f:283-299 LOG writes VLOG(50)/TDL(50) past their bounds when NL > 50 — silent COMMON /VOLMET/ corruption (REPAIRED in FVSjl, 2026-12-28; stock is wrong without a crash)

VLOG/TDL are dummies on min.f's `COMMON /VOLMET/ GROS,VLOG(50),TDL(50),HLL,DBT,TVOL,BAR,HMERC`. NL = number of 3 m logs, so a
merchantable height over ~150 m (only the sprouts in the previous section get that tall) writes past the arrays:
- TDL(51..55) overwrite HLL, DBT, **TVOL**, BAR and HMERC.
- TDL(56..61) fall in the link padding.
- TDL(62..) overwrite root disease's `/PRPDATD/ CDF(1001)` (FVSbc_up symbol layout: volmet_ 0x1a8 bytes, then prpdatd_ at +0x1c0).

The strict build is −O0, so every access goes to memory and the corruption is deterministic: at I = 53, TVOL is replaced by
TDL(53), and the next log's D1 reads it back.

MEASURED (FVSbc_fm140, bc_pbs): six 2048 aspen at NL = 81-89 report TCuM 26.8-32.4 m³, against 13-18.5 m³ from the in-bounds
integration.

**Divergence from stock FVS:** FVSjl gives the volume that arrays of sufficient size give (volume.jl `bc_log`), and root disease data are not touched. From
2026-12-23 to 2026-12-28 it copied the overwritten COMMON. Trees of up to 50 logs are not affected: the reference with large arrays equals the original for each of 180,339 trees.

Patch: [divergence_bc_log_over50.patch](patches/divergence_bc_log_over50.patch), arrays of 1000; not in the shared programs, which stay as they are because stock does
not stop. Reference: `/workspace/.fvsup/tmp/rep1228/bc/FVSbc_log50`. LOG alone agrees for 216,000 trees, 35,661 of them over 50 logs; whole runs: test_fm140 cases bc_pbs, bc_s606 and bc_tall
(68 to 254 m). Upstream draft: fvs-76.

## rd/rdin.f:267 + vorganon/orin.f:78 (+ metric/estb/esin.f:107) EOF inside an RDIN / ORGANON block: the fatal FVS02 is not followed by a return-code test ⇒ the run loops forever (FIXED: private oracle, 2026-12-24)

Every other keyword-block reader handles end-of-file inside its block the same way (fire/base/fmin.f:116-118,
covr/cvin.f:142-144, estb/esin.f:104 and the ECON/CLIMATE/MISTOE readers):
```fortran
      IF (KODE .EQ. 2) CALL ERRGRO(.FALSE.,2)
      CALL fvsGetRtnCode(IRTNCD)
      IF (IRTNCD.NE.0) RETURN
      CALL ERRGRO (.TRUE.,6)
      GOTO 10
```
The fatal ERRGRO (errgro.f:9000: DBSERROR, then fvsSetRtnCode ⇒ cmdline.f:382 FILCLOSE) closes the output files, the reader
returns, and INITRE returns at its label-10 rtn-code test (vbase/initre.f:127-128). rd/rdin.f:266-269 (RDIN, root disease),
vorganon/orin.f:77-80 (ORIN, ORGANON) and metric/estb/esin.f:106-109 lack the two middle lines: after the FVS02 they call
ERRGRO(.TRUE.,6) (an FVS06 to the now-closed unit, i.e. fort.16) and GO TO the keyword read again, which returns EOF again.

MEASURED (all with `ulimit -c 0`, `timeout`): a 2-stand IE keyfile whose second stand ends with `RDIN` / `RRTREIN` (no `END`, no
`STOP`) — FVSie_up never ends (killed at 20 s; .out ends with the FVS02 line). The same file hangs FVS{bm,bc,ci,cr,ec,em,kt,nc,pn,
so,tt,ut,wc,ws}_up — every variant that links rd/rdin.f. OC stands ending with `ORGANON` / `ORGVOLS 1.0` hang FVSoc_up and FVSop_up.
metric/estb/esin.f is not linked in any build (BC/ON link metric/strp/esin.f, which has the test) and no longer compiles
(stale 6-argument SPDECD calls at :309/:515/:659, stock and patched alike), so it cannot be measured; it is patched for
completeness only.
The same unguarded pattern is in the unlinked readers dftm/dftmin.f:108, lpmpb/mpbin.f:78, dfb/dfbin.f:129, metric/dfb/dfbin.f:126,
wwpb/bmin.f:54, {,metric/}wwpb/bmppin.f:151-152, wpbr/brin.f:133, rd/rdinca.f:261 and metric/rd/rdin{,ca,cr,ie,so33,ut}.f.

FIX (the FMIN/ESTAB pattern, nothing else): `CALL fvsGetRtnCode(IRTNCD); IF (IRTNCD.NE.0) RETURN` after the FVS02, plus the
`IRTNCD` declaration. Patch: docs/patches/livecrash_rdin_orin_eof.patch (rd/rdin.f, vorganon/orin.f, metric/estb/esin.f).
Patched behaviour = the FMIN/ESTAB EOF case: the earlier stands complete, the fatal stand gets FVS_Cases + its FVS_Error rows
(the FVS02 last) and no .sum/Summary, exit code 20.

FVSjl already ends the run this way: its RDIN (root-disease) and ORGANON block readers stop at EOF, and the stand reader's EOF
FVS02 (src/engine/init.jl:343) ends the run with the same rows (no jl change).
Tests: test/integration/test_errgro_fatal.jl cases ie_eofrdin and oc_eoforg, goldens from the private oracles via
test/fixtures/errgro_fatal/make_goldens.py.

## sn/dgdriv.f:494-504 (every variant's dgdriv.f) a zero-variance DG growth sample: CSNXX = 0 passes the `CSNXX .LT. 0.` guard and divides by zero ⇒ SIGFPE (FIXED: private oracle, 2026-12-24)

DGDRIV's large-tree DG calibration regresses the ln residual on predicted DDS (EDDS) per species:
`CSNXX=SNXX-BNX*BNX*SNP` (:493) is the corrected sum of squares of EDDS. Mathematically CSNXX ≥ 0, and the code's only guard,
`IF(CSNXX .LT. 0.)` ⇒ "POOR SELECTION OF GROWTH SAMPLE TREES DETECTED … CALIBRATION ABORTED" (:494-500, GO TO 190), catches the
REAL*4 cancellation that makes it slightly negative. When every growth-sample tree of the species has the same EDDS — identical
records — the cancellation can come out exactly 0, and then `SLOP=CSNXY/CSNXX` (:504) divides by zero (and
`DIST=ABS(BPOPX-BNX)/SDPRED` (:513) by SDPRED = 0).

MEASURED: FVSsn_up, a stand of 500 one-tree plots (test/fixtures/errgro_fatal/sn_p500: the sn_p501 30-record pattern ×16⅔, so 17
identical SO records with DG): SIGFPE at sn/dgdriv.f:504 ← cratet.f:551. Instrumented operands for SO: FN 17, SNP 6.1095285,
SNX 24.653875, SNXX 99.486168, BNX 4.0353155, CSNXX 0.0, CSNXY −3.81e-6. (500 plots also trip the sdical overrun below, but the
trap comes first: an sdical-only private build still traps at :504.) Whether the cancellation lands exactly on 0 is luck: the
first 480 records of the same file (16 identical SO) run on FVSsn_up, as does the 480-plot file on FVS{cs,ls,ne}_up. The other
variants' copies are identical code; no trapping input was constructed for them.

Every variant has the same code (ak bm ca ci cr cs ec em ie kt ls nc ne oc op sn tt ut wc ws, canada/bc, canada/on dgdriv.f).
so/dgdriv.f has NO guard at all (:498-512): a negative CSNXX traps there too, in `SDPRED=SQRT(CSNXX/…)` (:512, invalid).

FIX: `IF(CSNXX .LE. 0.)THEN` in the 22 guarded copies, and the same 7-line POOR SELECTION block (label 161, GO TO 190) inserted
after so/dgdriv.f:499. A zero (or, in SO, negative) CSNXX now takes the existing abort branch: that species is not calibrated.
Both changes fire only where the stock build traps. Patch: docs/patches/livecrash_dgdriv_csnxx0.patch.

FVSjl (src/variants/southern/diameter_growth.jl `calibrate_diameter_growth!`, shared by every variant) had `if csnxx >= 0f0`, so
a zero CSNXX calibrated with SLOP = ±Inf and the NaN reached `round(Int, …)` (InexactError, run aborted). Now `csnxx > 0f0`, the
patched oracle's branch. Test: test_errgro_fatal.jl sn_p500 (private FVSsn_fb1224).

The same for the residuals (sn/dgdriv.f:562-565, every variant's copy; read in the source, not seen in an ordinary run): `SVAR=DEVSQ-(DEV*DEV)/FN` of a species whose measured trees all have the same
residual is rounding error and can be negative; `SQRT(SVAR/SIGMR1)` and `SQRT(SVAR/PVAR)` then stop with SIGFPE.
**Divergence from stock FVS:** FVSjl takes 0 for a negative SVAR (`_dg_svar`), as live does where the rounding gives 0. No patch was built.

## vbase/sdical.f:113 + :183 the point loops run to NPNT+10 = IPTINV+10 but BAXPSP(MAXSP,MAXPLT) and XMAXPT(MAXPLT) hold MAXPLT = 500 points ⇒ IPTINV ≥ 491 overruns them (FIXED: private oracle, 2026-12-24)

```fortran
      NPNT = INT(PI)
      DO I=1,MAXSP
        DO II=1,(NPNT+10)   ! initialize for up to 10 unregistered plots
          BAXPSP(I,II) = 0.0          ! local REAL BAXPSP(MAXSP,MAXPLT)
      …
      DO 65 II=1,(NPNT+10)
        XMAXPT(II) = 0.0              ! COMMON /VARCOM/ XMAXPT(MAXPLT), the last member
```
PI = FLOAT(IPTINV), which initre.f:327 caps at MAXPLT (500) — so with IPTINV in 491-500 (a DESIGN field 4, or simply ≥ 491
plot IDs, since IPTINV defaults to IPTKNT) both loops write up to 10 columns/elements past the arrays: the zeros and the stand
XMAX land on whatever follows the static BAXPSP and /VARCOM/. The "10 unregistered plots" can never exist at that size: FVS38
(initre.f:330) stops any stand with more plot IDs than IPTINV > 1, and FVS13 any stand with more than MAXPLT plots.

MEASURED (FVSsn_up): sn_t2999 (2999 records, one plot) + `DESIGN … 500` ⇒ SIGSEGV inside the sqlite step of DBSERROR
(dbserror.f:54 ← errgro.f:666 ← sdichk.f:103 FVS41 ← cratet.f:624). A -fcheck=bounds build of the same sources stops at
sdical.f:114 `Index '501' of dimension 2 of array 'baxpsp' above upper bound of 500`, then (that loop capped) at :185 for XMAXPT.
A 30-record stand: IPTINV 490 and 491 run, 495 and 500 SIGSEGV. FVSie_up, an FIA stand + `DESIGN … 500` ⇒ SIGSEGV at
sdical.f:136. sdical.f is vbase (all 24 variants). With 500 one-tree plots (no DESIGN) FVSso_up SIGSEGVs in dbsreference.f:55.
The western `I2 = INT(PI)` point loops (pn/dgf.f:364 ZRD(MAXPLT) etc.) stop at NPNT ≤ MAXPLT and are safe.

FIX: `DO II=1,MIN(NPNT+10,MAXPLT)` at both loops (no point index ITRE can exceed MAXPLT). Every IPTINV ≤ 490 is byte-identical;
IPTINV 491 (one column over) also gave the same .sum stock vs patched. Patch: docs/patches/livecrash_sdical_maxplt.patch.

FVSjl's point arrays are sized to the data (src/engine/crown_init.jl `point_zeide!`), so it never overran: the jl .sum for
sn_t2999 + IPTINV 500 already equalled the bounds-capped build. Tests: test_errgro_fatal.jl sn_ipt495, sn_t2999i500 (private
FVSsn_fb1224).

### Private oracles for the three sections above
/workspace/.fvsup/tmp/fvsbug1224/build.sh <v> relinks FVS<v>_up's objects (the untouched relink reproduces the strict sha256) and
recompiles dgdriv.o, sdical.o and, where linked, rdin.o / orin.o with the stock strict flags from the patched sources in
/workspace/.fvsup/tmp/fvsbug1224/gitsrc (a git repo: `git diff` = the union of the three patches):
- FVSsn_fb1224 f0d94c80eae986f7e9051154115b7539d62997110e4ba27a1695dfce88e02129
- FVSie_fb1224 6e4e718a62d91a1418bab6a5800d7aa7f8f06dd2e517f26bb2bb7b1d405216a9
- FVSoc_fb1224 7d1d07e1e35a513b0dd3540451007f9e936a6536db0bd833ccbc142dbb4d8938
- FVSop_fb1224 098a1d1635146d6e48dc265715ed9f4fdb51934ed2e8ec26d8cd074c791b6966
- FVSso_fb1224 5a86274f8b90b0c54e1b1b44d2ee1e66b61e1265b45ced503cb3ffa33222dc79

Zero regression, stock FVS<v>_up vs FVS<v>_fb1224 (.sum and .out with dates/times masked, every output-DB table, rows sorted):
591/591 identical — every tiered keyfile of sn (132), ie (132), oc (107), op (106), so (110), plus kwgap/organon/{oc,op}_*,
econ_logs/{oc,op}org and escprs/ie_rd_entry (the ORGANON / RDIN block keyfiles). The one crasher (econ_logs/oporg, the known
fvs-17 voleqns.f:844 SIGFPE) crashes identically in both.

Upstream drafts: /workspace/.postswap/resume/upstream_rdin_orin_eof.md, upstream_dgdriv_csnxx0.md, upstream_sdical_maxplt.md.

## vbase/sumout.f FORMAT 2/9014 overflow ⇒ `*****`, and the .sum accretion/mortality are PCTILE totals (jl formatting/summation, 2026-12-24 — not an FVS bug)

Not a source bug; recorded with the crash work that found it. With 2999 trees on one BAF-40 point (sn_t2999b40) the per-acre
values overflow the .sum fields: gfortran prints every I field that does not fit as w asterisks (jl already did, `_fi`) and also
the F5.1 QMD/ATQMD and the F6.1 MAI (54048.5 ⇒ `******`), which jl printed as numbers. jl now formats those through `_ff`
(src/io/summary.jl), and the header's I5/I3 through `_fi`. The same case's 1995 accretion was 18256 live and 18255 in jl: FVS's
OACC(7) is the PCTILE total (pctile.f) of WK5(I) = (TCF−CFV(I))·P/FINT — each record divided by FINT, summed in REAL*4 from the
last IND entry back to the first (vols.f:279-283, called from update.f:108 before gradd.f:186 re-sorts) — and OMORT(7) likewise of
WK6(I) = MIN(WK2,PROB)·CFV(I)/FINT (update.f:72-93). jl summed record-order Σ(ΔCFV·P) and divided once. grow_cycle! now forms both
totals with `update_accmort_wk` + `pctile_total` over UPDATE's IND (`_ev_update_ind`), the arrays the DBHDIST event-monitor
distributions already used (src/engine/event_monitor.jl). On a BAF-60 point (sn_t2999b60) the 1990 mortality is 53603 live and
with the PCTILE total, 53604 with the record-order sum. Tests: test_errgro_fatal.jl sn_t2999b40, sn_t2999b60 (stock FVSsn_up).

## canada/bc/regent.f:1392 + :1401 V3 small-tree height: SBPS stands evaluate the SBS logistic coefficients in the log-linear form (EXP overflow), and the SBS logistic EXP underflows — SIGFPE (FIXED: private oracle, 2026-12-24)

Two traps in the V3 small-tree height increment (REGENT, called from grincr.f:453). Both kill FVSbc_up and also the older
FVSbc_up.pre_strict build, at the same lines. The fixture is two copies of bcv2sei stand kamdk01s with only the Ecoregion
changed, `CAR-SBPSmk/01` and `CAR-SBSdw1/01`, run on tree set SBS15 (1540 small trees cycling through all 15 species).

**Root cause 1 (SBPS, :1401). The zone test does not match the coefficient sets.** The Zumrawi logistic small-tree sets
ST_COEF(21-27) (FD ×2, SX ×2, PL "SBS & SBPS", BL, AT; EXPMLT/HCCFL/CCFSL ≠ 0) list the PrettyNames `SBPSmc/01`,
`SBPSmk/01`, `SBPSdc/01` and `SBPSxc/01` next to the eight SBS subzones. No other set names an SBPS subzone, and the
`SBPS/all` fallback matches nothing. So in an SBPS stand every species with a small-tree fit gets a logistic set. The
form, however, is chosen by `INDEX(BEC%Zone,'SBS') .GT. 0` (:1252 SBSCC partition, :1343 CCFS/CCFL, :1386 form; the
calibration copies at :1755 and :1831), and `INDEX('SBPS','SBS') = 0`. SBPS therefore falls into the Temesgen
log-linear branch, `EXP(CON + LNHT·ln H + HT·H + …)`, with logistic coefficients: CON = 172.1 / 157.0 / 301.2 / 76.4 /
178.2 cm.

becset.f:856-859 shows the authors know the pitfall: it tests `'SBS'` and `'SBPS'` separately. REGENT forgot to.
Consequences:
- FD, SX, PL and AT always overflow.
- BL overflows when H ≥ 3.05 m. Below that it grows ~1e36 ft and then traps at :1444 (`AA*(H2-4.5)**BB`) or later.
- MEASURED: every SBPS probe with a small FD/SX/PL/BL/AT record traps (see the table below). The only SBPS stands that run
  are those without such records (NOFIT, V2big).

**Root cause 2 (SBS, :1386-1392). The logistic denominator underflows.** The denominator is
`1 + EXPMLT·EXP(HCCFL·H1m/max(CCFL,36) + CCFSL·CCFS/max(CCFL,36))`. AT has CCFSL = −2034.2 (BL −2.9184, SX −4.0851/−9.49),
so any record with appreciable CCF below it drives the exponent far under −87.34 and EXP underflows. Without the trap,
IEEE gives a subnormal or 0, the denominator is exactly 1.0, and HTGRL is the asymptote (CON + HT·H1m)·CMtoFT. That is a
sensible value, so this is a trap-only bug. The calibration copy (:1831-1836, which divides by CCFL with no 36 floor) has
the same underflow.

MEASURED (strict FVSbc_up; operands from hex-only instrumentation with GFORTRAN_UNBUFFERED_ALL=y, replayed in float32
with fenv flags):

| case | trap site | ISPC / record | operands | what traps |
|---|---|---|---|---|
| sbpsmk (CAR-SBPSmk/01, SBS15) | regent.f:1401 | 3 FD, I=3 | BEC%Zone='SBPS'; H1 = 21.017061 ft, RDJ = 95.80, BAL = 45.45; STG%CON = 172.1, HT = −0.3657, LNHT = CCF = BAL = 0, RHCON = 0; CCFL = CCFS = 0 (the SBSCC block was skipped) | HTGRL = 169.75732, EXP(169.76) overflows |
| sbsdw1 (CAR-SBSdw1/01, SBS15) | regent.f:1392 | 12 AT, I=12 | H1 = 19.4717846 ft, CCFL = 95.7064056, CCFS = 27.6699886; CON 178.2, HT 5.0664, EXPMLT 1.0, HCCFL 273.3, CCFSL −2034.2 | exponent 16.948 − 588.114 = −571.166, expf → 0 + FE_UNDERFLOW (IEEE HTGRL would be 6.83297539 ft) |
| sbsdw1 + SBS15h (HTG on every record) | regent.f:1839 (calibration) | 12 AT, I=12 | H = 18.3234901 ft, same CCFL/CCFS | exponent −572.166, underflow |
| sbpsmk + SBS15h | regent.f:1859 (calibration EDH3 `EXP(MAX(-88,EDH))`) | the same SBPS mis-route (not separately instrumented) | — | EXP overflow |

The FMKILL-sprout guard at :1401 (livecrash_bc_htgf_sproutage, previous sections) happens to stop the SBPS trap. It does so
by giving every small FD/SX/PL/AT in the zone 0 growth, and small BL still traps at :1444. It hides the mis-route and does
not fix it.

PATCH (docs/patches/livecrash_bc_sthgzone.patch, against stock; new version of 2027-01-02):
- The zone tests of the CCF partition (:1252, :1343, :1755) become `INDEX(BEC%Zone,'SBS') .GT. 0 .OR. INDEX(BEC%Zone,'SBPS') .GT. 0`, the becset.f idiom.
- The form of the model (:1386, :1831) is decided by the set, `STG%EXPMLT(ISPC) .GT. 0.0`, and no longer by the zone. SBPS takes the logistic form its sets were fitted for, and the log-linear sets that SBS borrowed from IDF take the log-linear one (section "height growth of small trees in BC" below).
- The exponent SBSX is the same in the subcycles and in the calibration, with CCFL >= 36. Below -87.33654 (the smallest REAL whose EXP is normal) the denominator is 1.0, which is what IEEE arithmetic gives; above 60 the growth is 0.

The measurements below are those of the first version, which only had the routing of SBPS and the lower limit.

Why route rather than guard SBPS: a value guard (0 growth, as at :1401) would freeze every small conifer in the zone, and
it would leave BL trapping. The data blocks say explicitly that these SBPS subzones use the logistic sets. Because every
stock SBPS run that reaches the changed code traps, the routing changes no non-trapping output (proved below).

Private oracle: /workspace/.fvsup/tmp/bc_sthgzone/FVSbc_sthgzone, sha256
6a2e6d11fda9ee0941342f1298518f0d18e6ead613a0731bf11fa573ea0466fa. `build.sh` there relinks FVSbc_up's objects (the
untouched relink is sha-identical to FVSbc_up). It then recompiles four units with the stock strict flags:
- fmburn.o, fmpofl.o and htgf.o from the fm140 sources verbatim;
- regent.o from fm140's regent.f plus this patch.

It therefore carries every FVSbc_fm140 guard and supersedes FVSbc_fm140 for BC. The sources are in src/; orig/ holds the
stock copies.

ZERO REGRESSION. Compared with stock FVSbc_up, matching means: the .sum minus the −999 header line, every output DB table
row-by-row minus CaseID/RunDateTime, and the .out and .trl minus the lines that carry the run date/time.
- 90 tiered BC keyfiles (test/fixtures/tiered/bc; all IDF stands) and the 13 bcv2sei stands (keys regenerated from
  stand.key.in as make_goldens.py does; these include sbsmm, sbsdk and sbsmmh, which are SBS `SBS/all` stands that run the
  logistic branch): 103/103 identical, 496 tables, 186,896 rows.
- The 9 BC test_fm140 cases, compared with FVSbc_fm140: 9/9 identical.
- Probe matrix: 12 logistic subzones (4 SBPS, 8 SBS, CAR-) × 7 tree sets (SBS15, SBS15h, V2blank = all FD, V2big = no
  small trees, NOFIT = the 10 unfit species, FDSEPL, BLONLY) = 84 runs.
  - All 40 runs that complete on stock are identical (160 tables, 514,432 rows). These include the SBS FD-only and FD/SE/PL
    logistic runs, where the stock logistic runs without trapping, and the SBPS NOFIT/V2big runs, where the newly-enabled
    SBSCC block goes unused.
  - The 44 stock traps (16 at :1392, 16 at :1401, 8 at :1839, 4 at :1859) all run to completion on the private oracle.
    Exit 0, or 20 for SBS15h, the same as stock sbsmmh.

The two crash stands on FVSbc_sthgzone (.sum; the SBS15h variants give the same .sum):

| year | sbpsmk TPH | BA | SDI | CCF | TopHt | QMD | TCuM | sbsdw1 TPH | BA | SDI | CCF | TopHt | QMD | TCuM |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2030 | 2893 | 20 | 605 | 137 | 17 | 9.6 | 95 | 2891 | 21 | 620 | 140 | 17 | 9.7 | 98 |
| 2040 | 2658 | 25 | 699 | 158 | 20 | 11.1 | 142 | 2651 | 26 | 721 | 163 | 20 | 11.3 | 148 |
| 2050 | 2458 | 28 | 741 | 167 | 21 | 12.0 | 170 | 2436 | 29 | 773 | 174 | 21 | 12.4 | 182 |
| 2060 | 2268 | 30 | 783 | 176 | 22 | 13.1 | 203 | 2253 | 31 | 805 | 181 | 22 | 13.4 | 213 |
| 2070 | 2097 | 32 | 810 | 181 | 23 | 14.0 | 234 | 2078 | 33 | 832 | 187 | 23 | 14.4 | 246 |

Left unguarded (unmeasured, no case reaches them):
- The logistic overflow tail, an exponent > ln(HUGE/EXPMLT) ≈ 86-88.7. For AT it needs H1 > ~11.7 m at CCFL = 36; IEEE
  would give HTGRL = 0.
- The calibration copy dividing by CCFL = 0.

Not bugs, left alone: ST_COEF(22) and (24) can never be reached, because sets 21 and 23 list the same species and zones
first. And in `SBS/all` stands, PL/AT/AC/OH get log-linear sets (6, 20, EXPMLT = 0) that are evaluated in the logistic
form, i.e. HTGRL = CON + HT·H1m. That is stock behaviour and does not trap.

FVSjl (done 2026-12-24, gaps-1224: `bc_sthg_logistic` in britishcolumbia/regent.jl; sbpsmk / sbsdw1 goldened from
FVSbc_sthgzone in test/fixtures/bcv2sei, bit-exact; sbsdw1 also needed the crown.f:696-701 SBSdw1 BL/EP/AT IDF-crown
override, unrelated to the trap):
- Route SBPS to the logistic path at all three sites:
  - britishcolumbia/regent.jl:81 (subcycles),
  - regent.jl:338 (the ESTAB copy),
  - southern/diameter_growth.jl:1214 (V3 small-tree height calibration).

  The predicate is `sbs = !v2 && (occursin("SBS", zone) || occursin("SBPS", zone))`, the same idiom as mortality.jl:85.
- No code is needed for the underflow guard. `bc_v3_sthg_sbs` computes `1f0 + b.EXPMLT*fexp(x)`, and for x < −87.33654f0
  `fexp` (expf or Julia exp) returns a value < 2^-126, so the sum is exactly 1f0. This is bit-identical to the oracle's
  guard branch. An explicit `x < -87.33654f0 && return ((con + b.HT*(h1*BC_FTtoM)) * BC_CMtoFT) * fexp(Float32(rhcon))`
  is equivalent.
- regent_stcoef.csv matches all 27 Fortran ST_COEF blocks: species, zone lists and all 12 coefficients as Float32, 0
  mismatches.

Upstream draft: /workspace/.postswap/resume/upstream_bc_sthgzone.md.

## dbsqlite/dbscalib.f:180 + canada/bc/htgf.f:2103-2106 + canada/bc/dgf.f:1950-1988 + canada/bc/morts.f:660 — four BC traps behind a measured-DG SBS stand and EP/OH-only SBS stands (FIXED: private oracle, 2026-12-24)

Found by fu-1224 while goldening an SBS stand with a measured DG (bcv2sei KAM-SBSmm/03 on SBS15hd = SBS15h + a DG on every
record) and EP/OH-only SBS stands (KAM-SBSmm/03 on EPOH / BIGEPOH, the V2blank / V2big lists with every species EP or OH).
Each trap only shows once the one before it is guarded; stock FVSbc_up dies at the first.

**1. dbsqlite/dbscalib.f:180 `RCORMULT=EXP(LOG(DCORTEM)/DWCI)` with WCI = 0 (shared by every variant).** DGDRIV's large-tree
calibration aborts a species whose corrected sum of squares is negative ("POOR SELECTION OF GROWTH SAMPLE TREES",
canada/bc/dgdriv.f:510-516, GO TO 190; every variant's dgdriv.f has the block). That path leaves WC = 0 (:487), so
WCI(IREFI) = 0 at :637, CORTEM = EXP(COR) = 1 and NUMCAL = N ≥ FNMIN (:194). DBSCALIB writes the row (CORTEM ≠ 1 .OR.
NUMCAL ≥ FNMIN) and evaluates LOG(1)/0 = 0/0 ⇒ SIGFPE (invalid) whenever CALBSTDB is on. MEASURED (instrumented
FVSbc_up, KAM-SBSmm/03 + SBS15hd, any GROWTH periods): K = 12 AT and 13 AC, DCORTEM 1.0, DWCI 0.0, NUMCAL 13 / 22, FN 13 / 22,
SVAR not recomputed (the :180 block is skipped). The main output prints the POOR SELECTION line for AT and AC. Any variant
with a POOR SELECTION species and CALBSTDB traps the same way (and, since the 2026-12-24 csnxx0 private guard, a zero
CSNXX takes this path too).
FIX: `IF (DWCI.GT.0.0D0) THEN RCORMULT=EXP(LOG(DCORTEM)/DWCI) ELSE RCORMULT=DCORTEM`. With no weight given to the input data
there is no read correction to back out; the row reports the scale factor (1.0).

**2. canada/bc/htgf.f:2103-2106 V3HTG `HTM ** (DBH1 + DBH2·D)` with HTM < 0.** Behind (1), the run traps in V3HTG
(htgf.f:1635 ← grincr.f:447). MEASURED: ISPC 15 OH, HTM −8.015 m, D 36.42 cm, DGM 3.155 cm, exponent −0.2224 − 0.00098·D;
a negative base to a non-integer power is invalid. The negative height comes from the V3 height model itself: its
`DG·DGM + DG2·DGM²` factor goes negative for a large DGM, e.g. OH HTM 11.44 m, DGM 18.92 cm ⇒ V3HTG −63.8 ft. Those DGs
come from the EP/OH stale DDS (bug 3) scaled ×4 by the ln(4)-capped calibration. A zero height with the new-model
exponent < 0 traps too (0**x divides by zero).
FIX: `IF (HT .LE. 0.0) RETURN` (V3HTG = 0, zero growth) right after the test of LTH%FIT. Stock traps on every such call of the
new model; the old model's exponent is positive for these species, where 0**x = 0 already gave 0. FVSjl's
britishcolumbia/height_growth.jl already gated V3HTG on `hti > 0`.

**3. canada/bc/dgf.f:1950-1988 — EP/OH (CASE (11,15)) outside IDF and ICH never assign DDS.** The IF/ELSEIF covers IDF and ICH
only, so in every other V3 zone (SBS, SBPS, …) the record reads whatever DDS holds: the previous record's final
`MAX(-9.21,LOG(MAX(0.001,DDS)))` inside one DGF call (deterministic — the existing sbsmm fixture runs it), but for the
FIRST record of a call (a stand with no PW…PY trees ahead of EP in the species-major DO 20 / DO 10 order) an undefined
stack value: DDS is a non-SAVEd local and the strict build has no -fno-automatic. MEASURED: an EP/OH-only SBS stand after
another stand in the same keyfile, and EP/OH-only alone, trap at dgf.f:1987-1988 `DDS*DDS` (overflow/denormal of the
garbage) — and NOT reproducibly: KAM-SBSmm/03 on EPOH alone completed in one working directory and trapped at :1988 in
another (same binary, same keyfile), i.e. the result depends on the stack contents.
First fix (2026-12-24): `DATA DDS/0.0/`, so that the first record of a call reads what the call before left and the run does not stop.
Since 0.4.4 the cause is corrected, too: see "canada/bc/dgf.f:1948 — paper birch grows like the tree before it" ([bc_dgf_birch_outside_idf_ich.patch](patches/bc_dgf_birch_outside_idf_ich.patch)).

**4. canada/bc/morts.f:660 `WKI=P*(1.0-(1.0-RIPP)**FINT)*X` underflow.** MEASURED (EP-only BIGEPOH SBS stand on the
private build with 1-3, cycle 2+): ISPC 11 EP, P 0.4047, RIPP 0.999894 (BA near BAMAX after the EP/OH runaway), FINT 10
⇒ (1.06E-4)**10 ≈ 1E-40 < FLT_MIN ⇒ SIGFPE (underflow). Also 20-cycle runs of the SBS15hd stands reach it.
FIX: `SURV1=1.0-RIPP; IF (SURV1.GT.0.0) THEN; IF (FINT*LOG(SURV1).LT.-87.33654) SURV1=0.0; ENDIF; WKI=P*(1.0-SURV1**FINT)*X`
— the same powf on the same operand otherwise; the underflowed power's limit is 0 (WKI = P·X, which is what IEEE gives).

Not reproduced: the previous report's "canada/bc/dgf.f:1972 (aspen D2** form) with FINT 5". On stock every measured-DG SBS
probe (KAM-SBSmm/03 and KAM-SBSdk/01 × GROWTH FINT 5/10 × FINTH 5/6/10) traps at dbscalib.f:180 first; with (1) guarded,
all 12 trap at htgf.f:2106 (bug 2); with (1)+(2) all 12 complete; the measured-HTG-only SBS15h variants (12 × 4 stands)
complete on stock. The EP/OH garbage-DDS trap at dgf.f:1987-1988 (bug 3) is the nearest match.

PATCH: docs/patches/livecrash_bc_calib.patch. Built with livecrash_bc_sthgzone.patch and livecrash_bc_htgf_sproutage.patch, too; the order does not matter.
Private oracle: /workspace/.fvsup/tmp/bc_calib/FVSbc_calib, sha256
8f849ae0c251d580b377146d7df31c67ca70a60568db326925c041f7c3b7291b. `build.sh` there relinks FVSbc_up's objects (the untouched
relink is sha-identical to FVSbc_up) and recompiles, with the stock strict flags, the four bc_sthgzone units (fmburn, fmpofl,
htgf, regent) plus dbscalib, dgf and morts from src/ (orig/ = stock). It supersedes FVSbc_sthgzone (its sbpsmk/sbsdw1
goldens regenerate hash-identical from FVSbc_calib).

ZERO REGRESSION vs stock FVSbc_up (the .sum minus the −999 line, every output DB table row by row minus
CaseID/RunDateTime, .out and .trl minus date/time lines; the gaps-1224 regress.py method):
- 90 tiered BC keyfiles + 13 bcv2sei stands + the 9 fm140 BC cases + bcv2sei sbsmmh10/ichh10/msdkh10/carry_ich_sbs/
  carry_v2_sbs + the 36 probe runs that complete on stock (SBS15h × 4 stands × 6 periods, SBS15hd × ICH/MSdk) + 2 more
  SBS15h GROWTH probes: **150/150 stock-completing runs
  byte-identical** (719 tables, 609,917 rows).
- The 19 + 5 runs that trap on stock (12 dbscalib.f:180, 2 htgf.f:2106 fm140 sprouts, 3 fmburn/fmpofl, 2 regent.f, and the
  5 EP/OH carry probes at dgf.f:1988 / morts.f:660) all complete on FVSbc_calib.

FVSjl (2026-12-24 fu-1224), all bit-exact vs FVSbc_calib in test/fixtures/bcv2sei (make_goldens.py PATCHED_STANDS /
PATCHED_MULTI):
- sbscal / sbscal10 / sbscal5 (SBS15hd; default periods, GROWTH 0 10 0 10 10, GROWTH 0 5 0 10 5): the POOR SELECTION rows
  needed `calibrate_diameter_growth!` (southern/diameter_growth.jl, shared) to keep NUMCAL/CORTEM/STDRAT 1/WCI 0 for an
  aborted species; FINT 5 needed BC/ON GROWTH to set IFINT (canada/bc/initre.f:2300 ⇒ the inventory TreeList PrdLen 5).
- sbsepoh (BIGEPOH alone: the call-entry DDS 0) and carry_ich_epoh / carry_v2_epoh (ICH / V2 MSdk stand, then the EP/OH-only
  SBS stand: the carried DDS is read).

## wwpb/bmppin.f:1777 OWIPSDV echo + wwpb/bmppin.f:693 WETSCORE read — format reversion past the edit list aborts the PPE+WWPB run (FIXED: private oracle, 2026-12-24)

Historical PPE tree (bc6e2377^; WWPB is linked only into the PPE programs, e.g. bin/oldmakefile:12431 FVSppbmp).
Live oracle: /workspace/.fvsup/tmp/ppbmp/FVSppbmp, built by test/fixtures/wwpb_ppin/build_fvsppbmp.sh (PPE + Blue
Mountains + WWPB + bmblkdbm, the oldmakefile FVSppbmp object list; + dbs/src/dbsbm*.f which that 2014 list omitted).

1. OWIPSDV (option 32) sets NPARMS=4 but echoes `WRITE(JOPPRT,4210) KEYWRD, IDT, (PRMS(I), I=1,6)` through FORMAT 4210,
   which has I5 + four F edits. PRMS(5) reverts the format onto the I5 descriptor ⇒ gfortran: "Expected INTEGER or UNSIGNED
   for item 8 in formatted transfer, got REAL" — every run with an OWIPSDV keyword aborts (exit 2) while reading the
   master keyfile. Correct limit: `I=1,4` (the four OWIPSDV parameters, as the FORMAT text describes).
2. WETSCORE (option 15) reads each supplemental record with `READ (IUNIT,'(A26,T31,F10.3)',END=2530) SUPLRECS,ARRAY` —
   ARRAY is the 7-element keyword-field array, so the one-F format reverts three times: each wetness entry consumes FOUR
   records (A26 into REAL ARRAY(2/4/6), F10.3 from cols 31-40 of records 2-4), and any record whose cols 31-40 are not
   numeric (e.g. the next keyword) aborts with "Bad value during floating point read". The pre-2000 code read
   `KEYWRD,ARRAY` with '(A8,T11,7F10.0)'; the 26-char rewrite kept the 7-item list. Correct limit: `SUPLRECS,ARRAY(1)` (one
   record per stand, as the -999 / '*' tests on SUPLRECS assume).

PATCHES: docs/patches/livecrash_bmppin_owipsdv.patch, docs/patches/livecrash_bmppin_wetscore.patch (applied by
build_fvsppbmp.sh; PATCHES=0 builds stock). ZERO REGRESSION vs stock FVSppbmp (.out minus date lines, .bmc, .bml): the 9
stock-completing runs (test/fixtures/wwpb_ppin p03 p05-p10 + two 2-stand outbreak runs) are byte-identical; the 3 runs that
abort on stock (p01/p02 OWIPSDV, p04 WETSCORE) complete. FVSjl ports the fixed form (src/engine/wwpb_ppin.jl kw_bmppin!);
test/unit/test_wwpb_ppin.jl locks the BMPPIN state dump (bmpdmp.f) for all ten cases. Upstream draft:
/workspace/.postswap/resume/upstream_bmppin_format_reversion.md.

## rd/rdmort.f:147 + rd/rdranp.f:86 INFKILL 0 (PKILLS = 0): CURAGE = PROPI·YTKILL/PKILLS is 0/0, and RRTREIN's RDSETP calls RDRANP(0) ⇒ NINT(5/0) ⇒ SIGFPE (FIXED: private oracle, 2026-12-24)

The RDIN keyword INFKILL sets PKILLS, "the proportion of root infection at death" (rd/rdin.f option 13, :1403-1495): one
species (field 3) or all species (supplemental record). rdin.f accepts any value, 0 included. PKILLS is then a divisor in
two places:

* rdmort.f:147 `CURAGE = PROPI(I,IT,IP) * YTKILL/PKILLS(IRTSPC(KSP),IDI)`. The infection age backs out of PROPI, which
  grows at PKILLS/YTKILL per year. With PKILLS = 0, PROPI is 0 too, so this is 0/0 ⇒ invalid ⇒ SIGFPE in the strict
  (-ffpe-trap) build. A non-trapping build gets CURAGE = NaN, then PROPI = NaN; `NaN .LT. 0` is false, so the tree is killed
  and PROPI is left NaN.
* With RRTREIN, RDSETP draws each damage-coded record's initial PROPI as RDRANP(PKILLS·0.1 / 0.65 / 0.75) (rdsetp.f:280/
  :292/:304). RDRANP's first statement is `INTNUM = NINT(5 / PROPIN)` (rdranp.f:86): 5/0 ⇒ SIGFPE (zero divide).

MEASURED: FVSie_up and FVSbm_up, test/fixtures/rdin_kw {ie,bm}_k_infk0 (RRINIT stand + `INFKILL 0 DF 0.0`) trap at
rdmort.f:147 ← rdcntl.f:442 ← rdtreg.f:197 in cycle 1. {ie,bm}_r_infk0 (RRTREIN + `INFKILL 0 0` with 23 × 0.0) trap at
rdranp.f:86 ← rdsetp.f:292 ← rdmn1.f:210 (fvs.f:169).

FIX (docs/patches/livecrash_rd_pkills0.patch):
* rdmort.f: `IF (PKILLS .LE. 0.0) GOTO 255`, with 255 the kill branch (RRKILL/RDKILL/RRGEN(3)/PROBI = 0). The lethal test is
  PROPI ≥ PKILLS, so with PKILLS = 0 every infected tree is lethal. PROPI is left as it was, not NaN.
* rdranp.f: for PROP ≤ 0, return the routine's PROP → 0+ limit, after the same RDRANN draw(s) (label 290 mirrors 300).
  Below ~1e-7, INTNUM is capped at 100 and the CDF walk never leaves its start, so the result is 0.7/INTNUM = 0.007 for
  every draw. Measured with FVSjl's bit-exact port: every PROP from 1e-3 to 1e-7 gives 0.0069999998.

Both branches fire only where the stock build traps. Zero regression: the patched FVS{ie,bm}_rdm0
(/workspace/.fvsup/tmp/rdmort0) reproduce all 63 strict goldens of test/fixtures/rdin_kw (.sum rows, FVS_TreeList,
FVS_RD_Sum, FVS_RD_Beetle).

FVSjl (src/engine/root_disease.jl):
* `rd_mort_kernel!` computed `curage = propi·ytk/pk` in Float32, so the tree was killed with PROPI = NaN.
* `rd_ranp!` → `_rd_ranp_setup!` hit `round(Int, 5/0)` ⇒ InexactError, and the run aborted.

Both now follow the patched oracle. Tests: test/integration/test_rdin_keywords.jl {ie,bm}_{k,r}_infk0. Their goldens come
from the patched oracle; make_goldens.py's PATCHED set.

## WWPB under PPE (wwpb/bm*.f, historical bc6e2377^) — quirks ported AS-IS (no crash; FVSjl reproduces them, 2026-12-24)

Found while porting the BMDRV routines against the state-dump oracle FVSppbmp_sdmp
(test/fixtures/wwpb_ppin/build_sdmp.sh). None aborts a run, so none is patched: FVSjl
(src/engine/wwpb_ppe_drv.jl, wwpb_landscape.jl) reproduces each, and the bit-exact replays in
test/unit/test_wwpb_ppe_drv.jl lock that.

1. The BM stand arrays are indexed three ways at once. bmdrv.f:90-92/158-160 hand every DO 40/DO 45 routine
   SINDX = BMSDIX(ISTD), a PPE stand number; BMOUT, BMAVG/BMDRGT (after their STOCK(ISTD) test) and the spatial lookups
   SPLAAR/SPLALO/SPLADS (bmatct.f, bmavg.f) use SINDX too. BMSDIT and BMKILL (OPBISR), the STOCK flags, NONSTOCK and
   BMATCT's own arrays use ISTD, the stand's position in the DISPERSE list; BMPHER/BMAPH/BMPSTC loop ISTD = 1..BMSTND.
   BMHIST and the stand-list keywords (RPHERO, APHERO, SANITIZE, SALVAGE, SLASHMGT, SPRAY) use the PPE stand number
   itself. BMSETP's SPLAEX(BMSTDS, BMSTND) (bmsetp.f:248) rebuilds LAORD by list position, so from the first master cycle
   on SPLAAR(k) is the area of BMSTDS(k). STOCK and BMSTDS past BMSTND read .FALSE. / NUL bytes (never set). The
   index sets agree only when DISPERSE lists stands 1..N in order; with any other layout BMOUT dies first (next section).
   FVSjl reproduces all of it (wwpb_ppe_drv.jl `_bm_nstd`/`_stk`/`_wwpb_splaex!`, the SINDX maps in bmavg!/bmdrgt!/
   bmatct_ppe!/bmout!; wwpb_landscape.jl `locok` for SPLADS's DIST = 0). MEASURED: cases d_dsub (DISPERSE after STAND1:
   BMSDIX = [2,3]) and d_dsub2 (the same layout with every d_year keyword family) .bml/.bmc and per-stand .sum rows equal
   the patched oracle's (test_ppe_beetle_runs.jl); the .bmc row of BM index 3 carries a 26-NUL stand label, area
   0 → 1.0. d_noloc (an AREALOCS record with a blank X) locks SPLADS's DIST = 0. FVSjl applies SPLADS's `I .LE. NLAS`
   test to both stands (splads.f tests only I = the target); they differ only if the BM list holds more located entries
   than there are AREALOCS records, i.e. a duplicated BMSTDS entry. BMDRGT's SINDX (vs ISTD) is not observable: both read
   the stand arrays, SPLAAR and WTSC at the same index, and the slots only one of them visits carry no trees in a DO-40
   routine.
2. bmkill.f:178-186 `DMX` is used before it is set and never reset. It is static under -fno-automatic, so the down-wood
   increment carries over trees, stands and master cycles.
3. bmmort.f:88-92/137 accumulate left to right: (FASTK+a)+b and (TPBK+PBKILL)+ALLKLL. Julia's `x += a + b` is not
   the same; it was a FVSjl bug, fixed in 5f08092f.
4. REMBKP is declared in BMCOM.F77 but is not in COMMON /BMPCOM/. It is routine-local, so it is always 0 in the
   .bmc/.bml output.
5. bmout.f's JCNT reset zeroes an undeclared `W_SPCL` (a typo for W_SPCLT), so W_SPCLT accumulates over the whole run.
   VOLREM(·,2) is never reset.
6. bmsdit.f:
   - HGS(·,·,2) is never zeroed (`HGS(IBMSTD,ISIZ,1)` twice; no consumer reads it).
   - DWT is never accumulated, so SDMR/SRR/SSR always end at 0. Mistletoe, root rot and stem rust therefore never reach
     the WWPB GRF.
   - The BMDAMAGE seed uses the stale K (the class of the last binned tree).
   - ISPH uses ascending species and a strict >, and is not reset.
7. bmfire.f passes the INTEGER fuel model to bmfmrt.f's REAL dummy FM, so the small-tree branch always gives PMORT=1.
   That branch is unreachable anyway: UPSIZ(1)=3, so DBH(1)=1.5. Also in bmfire.f:
   - MPS is INTEGER, so `MPS(2,1)=.092` truncates to 0.
   - SMALL/LARGE are SAVEd and never reset.
   - bmfint.f's FLAG(1)=1 (fire goes out) is unreachable: the largest MOIS, 0.18, is below the smallest MEXT, 0.2.
8. bmsani.f: the TARVR block is unreachable (GO TO 35).
9. QWINDTH is inert: bmppin.f files NPARMS=3, so CRASH=PRMS(4) never reaches bmcwin.f.
10. SPRAY is inert: BMPPIN's stand list tests a stale SUPLRECS, so no stand is ever listed.
11. QRROT/QSRUST are inert: BMRRSS has no caller.
12. BMDVOUT is inert: its calls are commented out at bmdrv.f:180-181.
13. QFIRE "years between" re-files (GPADD) enter only the NEXT master cycle's option set.

## rd/rdestb.f:68 + rd/rdbout.f:211 + rd/rdbbdo.f:192 + rd/rdcsd.f + rd/rdbb3.f/rdbb4.f — annosus non-hosts read PAREA(0)/FRINGE(0) out of bounds (SIGFPE at rdbout.f:211); rd/rdprin.f HHT never assigned; rd/rdpr.f WK1 left over from the previous stand (reproduced) (FIXED but for WK1: private oracle, 2026-12-24)

**PAREA(0).** In an annosus run (RRTYPE 1 and/or 2, so MAXRR < 3), a species that is not a host of the active types gets
IDI = IDITYP(IRTSPC(ISP)) = 0. Several routines then index the per-type arrays with it:

* rdestb.f:68 `PROBIU(N) = ANS*PAREA(IDI)` (new regeneration records);
* rdbout.f:188/:211-:242 (the BBOUT table: SUMLIV/ROWSUM/CLKILL divided by PAREA(IDI), and SAREA − PAREA(IDI));
* rdbbdo.f:191-192 (PAREA(RRTYPE), FRINGE(RRTYPE) with RRTYPE = 0);
* rdcsd.f:151/:198/:200/:284 and rdbb3.f:102/:123, rdbb4.f:121/:146/:204 (the same RRTYPE = 0 reads).

In /RDCOM/ the word before PAREA is ORATE(3·MAXSP) and the word before FRINGE is EXPINF(4,2). Both are normally 0.
ORATE(3·MAXSP) becomes non-zero only once 3·MAXSP bark-beetle events are booked in a cycle (69 for IE).

MEASURED with FVSie_up and FVSbm_up. Every case is the 464-record test stand, AS/OH/DF PLANT in 2012, and
`BBTYPE1 2022 AS`. The test/fixtures/rdin_kw cases:

* e_bbas (RRTYPE 1): exact. PAREA(0) = 0, and the non-host is booked as outside-only.
* e_bbas2 (RRTYPE 1 2): SIGFPE (invalid, 0/0) at rdbout.f:211 `SUMLIV(J,SP)/PAREA(IDI)`, called from rdoagm.f:140 ←
  rdtreg.f:188 ← gradd.f:131. rc 136.
* e_orbb (RRTYPE 1 plus 69 × `BBTYPE1 2002 DF … 0.05 1`, so ORATE(69) = PAREA(0) = 0.05): no trap, but wrong output.
  A debug print in RDESTB showed PROBIU = 0.27 for the AS/OH regeneration (ANS·0.05). Live therefore books 27% of each
  non-host record as inside-patch uninfected. The AS beetle row then shows an in-uninfected kill of 0.128, and the outside
  kill is computed over SAREA − PAREA(0) = 99.95 acres.

**HHT.** rdprin.f:100 `CALL RDROOT(KSP,DBH,ANS,PROOT,RSLOP,HHT)` sizes each infected inventory stump. HHT is a local
that is never assigned. It is automatic, since the build does not use -fno-automatic. RDROOT uses the height only for a
stump under 3.5" DBH, and only when BA > 0: `EXP(0.61157·ALOG(HEI)+0.04032·ALOG(BA)−0.80815)`. In a run's first stand,
BA is 0 at NOTRE, so ANS = 0.01. From the second stand on, BA holds the previous stand's value.

MEASURED with a WRITE in rdprin.f. The input is two identical RRTREIN stands (ie_r_ctl twice, REWIND 2). Stand 2 read
HHT = 2.11E-19 (stack contents) and BA = 75.14, so the < 3.5" stumps got a root radius of 2.0E-12 instead of 0.01. As a
result, every FVS_RD_Sum year of stand 2 differs from stand 1. For example, 2012 has 4.14 vs 1.41 infected TPA.

The EFFECT factor in the same RDROOT call is always 1 here. SDINEW = OLDTPA/GROSPC·(ORMSQD/10)^1.605, and every variant's
GRINIT sets ORMSQD = 0 (e.g. ie/grinit.f:241). That happens before NOTRE (fvs.f:165), and the first ORMSQD assignment is
at fvs.f:447. So SDINEW = 0, and EFFECT = 1.

**WK1.** rdpr.f:215 `CFVPA = CFVPA + TCLAS*WK1(I)/…` feeds FVS_RD_Sum Live_Merch_CuFt. The US VOLS no longer loads WK1
(ie/vols.f:202-205: "WK1 array has been replaced with MCFV"; canada/bc/vols.f:169 still does).

* At the inventory RDPR (fvs.f, before any growth), WK1 holds whatever the previous stand left: 0 in a run's first stand,
  then the previous stand's last values.
* MEASURED with the same two-stand run, after the HHT patch: 2002 Live_Merch_CuFt is 0 for stand 1 and 22.58 for
  stand 2. A 4-stand run (BBOUT + INFSIMS stand A, then B, C without RD, D) gave 34.06 and 33.52 for B and D.
* During the projection, WK1 holds DGDRIV's DG (ie/dgdriv.f:142). So in US variants the column reports Σ TCLAS·DG, not
  merchantable volume. Corrected in 0.4.4: [rdpr_merch_volume.patch](patches/rdpr_merch_volume.patch) takes the volume where it is now (see the section on RDPR).

FIX (docs/patches/rd_nonhost_parea0_hht_wk1.patch; private FVS{ie,bm}_rdp in /workspace/.fvsup/tmp/rdwk1225, which also
carries livecrash_rd_pkills0.patch):

* PAREA/FRINGE: PA (and FR) = 0 when IDI (RRTYPE) ≤ 0. RDESTB: PROBIU = 0. RDBOUT: the inside-patch SUMLIV/ROWSUM/CLKILL
  are set to 0 when PA ≤ 0, because no patch means no inside-patch density. RDBB3/RDBB4 skip a type-0 record.
* rdprin.f: `HHT = 0.0` before the RDROOT call. A stump has no height, and RDIN's STREAD path passes 0.0 the same way
  (rdin.f:2005).
* WK1 is not touched by this patch. It is 0 at the start of each stand since 0.4.4 ([fvs_tree_values_of_earlier_stand.patch](patches/fvs_tree_values_of_earlier_stand.patch)), and the column no longer uses it.

Zero regression: FVS{ie,bm}_rdp reproduces all 67 pre-existing goldens of test/fixtures/rdin_kw (.sum rows,
FVS_TreeList, FVS_RD_Sum, FVS_RD_Beetle). With the patch, stand 2 of the two-stand run is identical to stand 1 (.sum,
FVS_TreeList, and FVS_RD_Sum except the inventory Live_Merch_CuFt).

FVSjl already followed the patched semantics, except in two places, both now fixed in src/engine/root_disease.jl:

* RDESTB set FPROB/FFPROB only for host regeneration. rdestb.f:56-57 sets it for every new record, so e_bbas differed.
* `rd_bout!` divided by PA = 0, which gives NaN.

FVSjl's stump radius is 0.01 (HHT = 0 / BA = 0), and its inventory WK1 term is the previous stand's WK1, as live's. Tests: test_rdin_keywords.jl
{ie,bm}_e_bbas (strict), {ie,bm}_e_bbas2, ie_e_orbb, and ie_m_ms (the 4-stand run). The last three take their goldens
from the patched oracle (make_goldens.py PATCHED).

14. bmkill.f:88 `DO I = 1, MAXTREE` zeroes BTKL up to an undeclared implicit-INTEGER MAXTREE (a typo for MAXTRE) = 0, so
    the loop never runs. BTKL is static (-fno-automatic): each host record sets BTKL(I) (:285-297, WK2 or MBTL) and every
    other entry keeps the value the previous stand / master cycle left at that index. That stale vector is the
    SVMORT(2, BTKL, MIY(ICYC)) argument (:309): non-host records can become WWPB (status 90) SVS snags. MEASURED: the
    instrumented oracle prints MAXTREE 0 and BTKL after every call (bmsdmp.f BMKBTK, 'X'/'x' records in
    <case>.BMKILL.dump); FVSjl's `WwpbPpeCtx.btkl` replays them bit-exact (test_wwpb_ppe_drv.jl BMKILL; zeroing BTKL per
    call fails it), and d_svs's 2000 STAND2 picture has a grand-fir status-90 snag. The BTKL = MBTL branch needs
    BASMRT > WK2 after BMKILL's PROB − 1E-6 clamp (:205-206), i.e. Prognosis mortality within 1E-6 of PROB; BM MORTS
    does not produce that (MEASURED max WK2/PROB 0.175, even with MORTMULT ×50 on small trees), so it is ported but
    not reached by any case.
15. OCVREM(7) (bmkill.f:318) gets CVOLREM(ISTD,1) + CVOLREM(ISTD,2) of the WWPB sanitation/salvage after CUTS has set it;
    LDSUM books IOSUM(8) = OCVREM(7)/GROSPC + .5 (ldsum.f:181) whether or not a tree was cut, so the .sum "removed total
    cuft" shows beetle-management volume with 0 removed trees (d_year 1990: 2514 / 2512). Not a bug, ported
    (summary.jl after grow_cycle!).

## wwpb/bmout.f:641-642, 712-713, 772-773 MOD(…, ISTP(k,I)) with ISTP = 0 when DISPERSE does not list the stands 1..N ⇒ SIGFPE (FIXED: private oracle, 2026-12-24)

Historical PPE tree (bc6e2377^), oracle FVSppbmp (test/fixtures/wwpb_ppin/build_fvsppbmp.sh). BMOUT's per-stand output
gates read `IF ((IYEAR .GT. IEND(k,I)) .OR. (IYEAR .NE. IBEG(k,I) .AND. MOD(IYEAR-IBEG(k,I),ISTP(k,I)) .NE. 0))`
with I = SINDX = BMSDIX(ISTD), a PPE stand number. BMSETP initializes IBEG/IEND/ISTP to -1 only for I = 1..BMSTND
(bmsetp.f:174-184), so when the DISPERSE list does not hold the stands 1..N (e.g. DISPERSE placed after the first stand:
BMSDIX = [2,3], BMSTND = 2) the entry I = 3 is still 0. Fortran gives no short-circuit guarantee and gfortran evaluates
the MOD although IYEAR > IEND = 0 already decides the test: integer division by zero ⇒ SIGFPE (exit 136) in the first
BMOUT call of the stand, whenever BMOUT/BMTOTALS output is on (LBMLPY/LBMCYC; without it bmout jumps to 800 first).
Operands (a -g copy with a WRITE before the gate; backtrace bmout.f:641 ← bmdrv ← alstd2): IYEAR 1990, I 3, BMSTND 2,
IBEG/IEND/ISTP(1,3) = 0/0/0 (the I = 2 call before it: -1/-1/-1). The fourth gate (:836-837) reads ISTP(3,1),
a typo for ISTP(3,I), and cannot trap.

Correct limit: evaluate the MOD only when the IEND test has not already bypassed — split each gate into
`IF (IYEAR .GT. IEND(k,I)) GOTO lab` and `IF (IYEAR .NE. IBEG(k,I) .AND. MOD(…) .NE. 0) GOTO lab`. Same result
whenever the stock code does not trap (an unset I always bypasses, IEND = 0 < IYEAR).

PATCH: docs/patches/livecrash_bmout_istp0.patch (applied by build_fvsppbmp.sh). ZERO REGRESSION: the 22 committed
drv cases rerun on the patched oracle — every .bml/.bmc byte-identical to the goldens. Case d_dsub (the layout above)
completes and is the golden for FVSjl's faithful mixed indexing (previous section, item 1). Upstream draft:
/workspace/.postswap/resume/upstream_bmout_istp0.md.

## ppbase/src/putstd.f + getstd.f save the SVS commons only up to NDEAD / NSVOBJ / NCWD — stands share the slots past them (EMULATED, no patch, 2026-12-24)

PPE swaps each stand in and out of the FVS commons with PUTSTD/GETSTD. For SVS it saves ISNSP IYRCOD ISTATUS OIDTRE
CRNDIA CRNRTO OLEN ODIA FALLDIR PBFALL SNGDIA SNGLEN SPROBS for 1..NDEAD, IOBJTP IS2F XSLOC YSLOC for 1..NSVOBJ and
CWDDIA CWDLEN CWDPIL CWDDIR for 1..NCWD (putstd.f:368-373, 755-791), and never SNGCNWT, CWDWT, SVMSAVE or FMSVCM. The
slots past a stand's counts keep the previously processed stand's data. SVSNAD looks for free snag slots over all
MXDEAD entries (ISTATUS = 0, svsnad.f:154/335/479/530) and SVOUT's compress also scans MXDEAD (svout.f:737). So in a
2-stand SVS run STAND2's cycle-1 snags go to slots 486..970 behind STAND1's leftovers, STAND2's PUTSTD saves the
leftovers 1..485 as its own, and at the next picture each stand's compress picks up the other's snags (NDEAD 485 → 970;
the STAND2 pictures show tree numbers up to 970 and unaged status-90/98 snags). MEASURED (FVSppbmp with SVMORT/SVSNAD/
SVOUT traces): `SVO 1 2 2000 485`, then `SVM 1 2 2 2000 970`. No crash; only the SVS pictures are affected.

FVSjl emulates it in the PPE runner: the stands' SVS arrays are one shared set (svs.jl `svs_ppe_adopt!`), PUTSTD/GETSTD
copy the first NDEAD/NSVOBJ/NCWD entries (`svs_ppe_putstd`/`svs_ppe_getstd!`) at the ppmain.f points (initial
processing, phase 1 GRINCR…BMSDIT, phase 2 BMKILL…GRADD, with a phase-1 rendezvous so the order is P2(1) P2(2) P1(1)
P1(2)), and BMKILL's SVMORT(2, BTKL) runs after the stand's phase-2 GETSTD. Case d_svs (d_year + SVS): all six
pictures, the index and the ground file equal the oracle's except the four crown-diameter fields, which come from the
historical BM crown-width equation (4.0 ft; the current FVSbm_g16 single-stand run of STAND1 draws 5.0, as FVSjl does).
PPE writes no "End of projection" picture (that SVOUT is MAIN's, fvs.f:463). Not emulated: the never-saved SNGCNWT /
CWDWT / FMSVCM scalars (FFE fire pictures under PPE) and the SVS bookkeeping of stands without an SVS keyword (their
SVMORT calls still run on the shared common in FVS).

## ppbase/src/ppin.f:84-91 a STOP record (KEYRDR KODE = 3) is reported as FVS06 then FVS02 (cosmetic, NOT patched, 2026-12-24)

KEYRDR returns KODE = 3 for STOP (base/src/keyrdr.f:59-62); PPIN only knows 0/1/2, so `IF (KODE.NE.2) GOTO 20` calls
ERRGRO(.TRUE.,6) ("FVS06 … RECORDS READ=…", the count being the restored stand's IRECNT), reads on, hits EOF and calls
ERRGRO(.FALSE.,2) (FVS02). The run still exits 0 after PROJECT; STOP is ignored. Present since the open-fvs import
(dbdbb998). Not the reason the per-stand summaries are missing: PPE writes them only through post-PROJECT output
keywords (ppin.f options 21 COPYSUM, 26 YIELDS → yields.f SUMOUT; STNDTABS → sndtbs.f). make_goldens.py adds
`COPYSUM` + `YIELDS` before STOP to get <case>.ysum, the reference for FVSjl's per-stand .sum.

## ws/htgf.f:503-634 — CASE(41) (curl-leaf mountain-mahogany) never sets HTG(ITFN)/HTG(ITFN+1); in a multi-stand run the tripled MC copies grow by the previous stand's HTG (2026-12-24, repaired in 0.4.4)

Every other ws/htgf.f species branch ends with the LTRIP block that hands the two tripled copies their height growth
(e.g. :795-815, `HTG(ITFN)=TEMHTG`, `HTG(ITFN+1)=TEMHTG`). The MC branch, CASE(41), falls from label 161 to END SELECT
without it. The copies therefore keep whatever the HTG array held at ITRN+2I-1 and ITRN+2I.

* Within one stand that is the HTG the slot last held (0 for a slot never used). FVSjl up to 0.4.2 ported this as `t.stale_htg`
  (src/variants/westsierra/height_growth.jl `ws_triple_htg!`, FIA WS 7689598010901).
* HTG is not cleared between stands. In a keyfile with several stands, stand N's MC copies grow by stand N−1's values, so
  results depend on stand order.

MEASURED with FVSws_up, FIA WS stand 24221943010900 (29 MC records), cycle 1 (2003-2013):

| Run | 2013 TopHt | 2013 TCuFt |
|---|---|---|
| alone | 33 | 4802 |
| after stand 23790553010900 | 33 | 4861 |
| 12th stand of a 30-stand keyfile | 37 | 5252 |

FVSjl up to 0.4.2 reproduced all three. A full DEBUG trace of the alone and chained runs is identical up to the
cycle-end VOLS, where copy 51 (MC, original height 17.0) has HT 17.0 alone and 30.81 chained.

The same chained trace also shows WK4(I) printed by SDICLS (vbase/sdical.f:264) and the I1 argument printed by the
VOLINIT debug line differing between runs. Those values are not used (SDICLS reads WK4 only with IWHO = 2), so they do not
change results.

Consequence for validation: compare the same stand order. The FIA sweep harness runs one stand per FVS run.

Upstream draft: /workspace/.postswap/resume/upstream_ws_htgf_mc_ltrip.md.

**Divergence from stock FVS (0.4.4):** the following results.

- FVSjl has the corrected result since 0.4.4. Changed: height growth of mountain-mahogany copies made by tripling; it no longer depends on the stand before (WS). Correction for FVS: [ws_htgf_mahogany_copies.patch](patches/ws_htgf_mahogany_copies.patch).
- FVSjl has the corrected result since 0.4.4. Changed: height growth of juniper and pinyon copies of 90 inches and more (IE and EM). Correction for FVS: [ie_em_htgf_juniper_copies.patch](patches/ie_em_htgf_juniper_copies.patch).

## base/grincr.f:105-107 — a SETSITE habitat overwrites IPHAB with ITYPE; estb/estab.f:491 then indexes the 16-group tables with a 1-30 index (2026-12-25, repaired in 0.4.4)

ESPLT2 (called once, from vbase/initre.f:553) maps ICL5 to one of 16 habitat groups and stores it in IPHAB(I). When a SETSITE
with a habitat code fires, GRINCR sets `IPHAB(I)=ITYPE` for every plot. ITYPE is the 1-30 growth habitat index, a different
numbering. ESTAB (IE, EM, KT, CI) uses it as the group: `IHAB=IPHAB(NNID)`, `ISER=MYHABG(IHAB)`, `IHTSER=MYHTS(IHAB)`,
OCURHT(IHAB,·), CHAB/DHAB/FHAB, MAXTPP/MAXING/MAXSPP.

* ITYPE <= 16: the wrong group. IE habitat 260 is group 3 at inventory and group 4 after `SETSITE 260`; the AUTOES ingress of a
  cleared stand is 0.6339 TPA per record live against 0.5746 with group 3. FVSjl up to 0.4.2 ported this (`estab.eshap.iphab`).
* ITYPE 17 (habitat 570 in IE and KT, 580-593 in CI; no EM habitat maps to it): FVS reads row 17 of the 16-row tables and runs on. FVSjl up to 0.4.2 ported the values it reads (`_ihtser_coef` and the
  `_IE_*17` constants, src/variants/inlandempire/establishment.jl): the COMMON arrays give row 1 of the next column (the last
  column runs into the next array: CPRE, DPRE, FPRE, OCURNF), the DATA locals MYHABG 1, MYHTS 9, MAXTPP 4, MAXING 4, MAXSPP 10000000,
  SHAB 0 (the same bytes in FVS{ie,kt,ci}_up), and MYHTS = 9 then indexes the 5-row THAB/UHAB, T(9,s) = T(4,s+1). IHABT(17) is the
  scalar IHTYPE (ESHAP.F77), which only ESPLT2 reads, after setting it: those plots are missing from FVS_Regen_HabType.
  MEASURED against live in IE, KT and CI (test/fixtures/plotdata, ss_{ie,kt}_570*, ss_ci_580*).
* ITYPE 18-30 (habitats 610 to 999): FVS stops with SIGFPE or SIGSEGV (IE, all of them measured).

**Divergence from stock FVS:** for ITYPE 18-30 FVSjl runs, with the group of the new habitat code.

Suggested upstream fix: map the new ICL5 through ESPLT2's IEND/MYGRUP bracket instead of storing ITYPE.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: regeneration after a SETSITE with a habitat code (IE, EM, KT and CI). Correction for FVS: [setsite_habitat_group.patch](patches/setsite_habitat_group.patch).

## vbase/initre.f:5705-5722 — the SETSITE card itself changes the stand's habitat index in EM, KT and CI, whatever its date (2026-12-25, repaired in 0.4.4)

At keyword time INITRE calls HABTYP to translate the habitat field, then restores ICL5, ITYPE, KODTYP, CPVREF and PCOM. HABTYP also
writes the variant commons IEMTYP (EMCOM), KKTYPE (KOTCOM) and ICINDX (CICOM), which are not restored. A `SETSITE 2052 260` card therefore
changes the projection from the inventory on: EM SDIDEF (em/sitset.f:150) and MD1/MD2 fuel models, KT DGCON (kt/dgf.f:384) and
RHCON (kt/regent.f:1021), CI BAMAX (ci/sitset.f:160) and DGCON (ci/dgf.f:546). MEASURED FVSkt_up: the first 2012 WP heights of the
cleared stand are 2.4941 with a 2052 SETSITE card and 2.6985 without it. FVSjl up to 0.4.2 ported it (`_setsite_card_index!`).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: site-dependent values before the date of a SETSITE card (EM, KT and CI). Correction for FVS: [setsite_card_habitat_index.patch](patches/setsite_card_habitat_index.patch).

Suggested upstream fix: save and restore the three variables with the others. Upstream draft fvs-27.

## canada/on/grinit.f never initialises CCCOEF / CCCOEF2 — THINCC cuts nothing and THINSDI stops FVS (ON; repaired in 0.4.4)

CCCOEF and CCCOEF2 say how much the crowns of a stand overlap (`CCADJ` card). GRINIT sets both to 1.0 in every other variant, among them LS, from which ON is derived (ls/grinit.f:264-265), and BC
(canada/bc/grinit.f:275-276). canada/on/grinit.f does not, so they stay 0 as long as a stand has no `CCADJ` card. With 0:

- CUTS divides by the coefficient (cuts.f:846-884). `THINCC` compares the stand with an infinite cover and cuts nothing. `THINSDI` stops with a division by zero in a build that traps it.
- COVOLP multiplies the crown areas with it (covolp.f:46). Every cover in `FVS_StrClass_Metric` is 0, and the structure class is judged with a cover of 0.

Measured: FVSon stopped in all 21 `THINSDI` runs on 7 stands. With the correction 14 of 60 test cases of ON have other covers and structure classes in `FVS_StrClass_Metric`, and `THINCC` cuts to its target.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `THINCC`, and cover and structure class, in ON stands without a `CCADJ` card. Correction for FVS: [on_grinit_cccoef.patch](patches/on_grinit_cccoef.patch).
The earlier [livecrash_on_thinsdi_ccc_zero.patch](patches/livecrash_on_thinsdi_ccc_zero.patch), a guard in CUTS, only avoids the division; with the initialisation it is not needed. Tests: test_setsite_cuts.jl (`cut_on_sdi*`),
test_sweep_trial.jl (M-ON-32-4, M-ON-32-38), the tiered cases of ON. Upstream draft fvs-25.

## {estb,strp}/esplt2.f:97-134 — PLOTINFO site data follow the card order, not the plot id (2026-12-25, repaired in 0.4.4)

ESIN keeps card I's data at index I. ESPLT2 looks up the card of each tree plot J, keeps only J, and then decodes and uses index J: plot J
gets the J-th card's data whatever its id, and :129 tests card J's site prep for the nonstockable mark. MEASURED FVSie_up: nine
cards in plot order and the same nine reversed give 486.77 and 512.68 TPA in 2020 (test/fixtures/plotdata pi_ie_all, pi_ie_perm).

The plots added when DESIGN counts more than the tree data have (:184-193) take the index NPTIDS. After a nonstockable plot was dropped that
index is a real plot, which then has the stand's site values and is listed twice (td_ie_padnon).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: slope, aspect, topography, habitat and site preparation of the plots, if the PLOTINFO cards are not in the order of the tree data (variants with the establishment model). Correction for FVS: [plotinfo_card_order.patch](patches/plotinfo_card_order.patch).

Suggested upstream fix: move card I's data to index J at the match; number the added plots from N+1. Draft: fvs-28.

## estb/estab.f:1452 — PROB1 of the replicate plots is unset when STOADJ is 0 (2026-12-25, not patched)

With STOADJ < 0.0001 (the CI default, ci/esinit.f:73) :504 skips the stocking model with its DO 30, so only the first plot of each
site-prep group has a PROB1 (:474). `SUMPRB=SUMPRB+PROB1(NCOUNT)` adds the others' leftovers. ESPLT2 has stored integers there with PLOTINFO
(EQUIVALENCE (NEW,PROB1)), which are denormals as REAL. MEASURED FVSci_up: any PLOTINFO run of the 9-plot stand stops with SIGFPE at
:1452 unless STOCKADJ is above 0.

**Divergence from stock FVS:** FVSjl runs. The sum is not reported when STOADJ is 0.

Suggested upstream fix: set PROB1 for all NTIMES replicates in the skipped branch. Draft: fvs-29.

## dbsqlite/dbsprs.f:18 — a %name% past character 1000 of an SQL command is not substituted (2026-12-25, repaired in 0.4.4)

DBSPRS copies the up to 5000-character command into CHARACTER*1000 SAVESTR to look for `%`. A `%StandID%` after character 1000 is not
found and the command runs as written. MEASURED FVSie_up: a 1096-character TREESQL ending in `WHERE STAND_CN = '%StandID%'` reads 0 rows
and the stand is projected bare (FVS08).

A command that does hold a name before character 1000 is cut at character 1000.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: names between percent signs past character 1,000 of an SQL command (all variants). Correction for FVS: [dbsprs_long_commands.patch](patches/dbsprs_long_commands.patch).

Suggested upstream fix: give SAVESTR the length of SOURCE. Draft: fvs-30.

## tt/regent.f:753 — TT ponderosa pine loses height above about 290 ft²/ac of basal area, and a height ≤ 0 stops at vie/cwcalc.f:1767 (2026-12-25, repaired in 0.4.4)

TT ponderosa pine (species 10) under 5 in takes CI's small-tree increment `HTGRL = 2.764559 − 0.009643·BA + 0.025303·RCR²` (:512), times
NTYR/5. It is negative above BA 289 (crown class 1) to 499 (class 9). ci/regent.f:907-908, :925 and :960 clamp it at 0 and then at 0.1 ft. TT computes
the clamped HTGR1 (:735) but uses the unclamped HTGR (:753), and its 0.1-ft check (:780) sits in the UT-species branch. No other variant has
the equation. When `HT + HTG ≤ 0`, CWCALC's `ALOG(H)` raises SIGFPE: from CWIDTH (cwidth.f:77 ← gradd.f:254) or, for a new record,
from ESTAB (estab.f:704). With a CWEQN for the species CWIDTH does not call CWCALC, and stock runs on with negative heights.

MEASURED FVStt_up (test/fixtures/tt_pp_height): a 2.0-ft seedling at BA 1260 (DESIGN with 8 of 9 plots nonstockable) has HTGRL −9.36,
HTG −18.8 and HT −16.8 at the end of cycle 1, and the run stops. Ordinary stands get there too: natural
PP seedlings of 1-2 ft under 360 ft²/ac of 15-in spruce and fir stop in cycle 1 (330 ft²/ac: 0.4 ft tall, no stop), PP planted under
500-600 stops in a later cycle, and with 20-year cycles 340 is enough. Of the 3,578 TT stands with trees in the FIA database 9 have BA above
290, and none has a PP under 5 in, so the FIA sweeps do not meet it.

The lines after :753 belong to the species that TT takes from UT and CR: each of them has its own HTGR1, the growth without a negative value, but the sum for the record takes HTGR. em/regent.f has the same
lines for the species from UT and CR. With HTGR1 ponderosa pine gets CI's limits, and nothing falls or stops.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: height growth of small trees (TT: ponderosa pine and the species from UT and CR; EM: the species from UT and CR). Corrections for FVS:
[tt_regent_height_growth.patch](patches/tt_regent_height_growth.patch), [em_regent_height_copies.patch](patches/em_regent_height_copies.patch). The guard livecrash_tt_pp_negative_height.patch is
no longer needed. Tests: test_tt_pp_height.jl.

## volume/NVEL — eight faults behind VOLEQNUM equations that no default uses (FIXED: private oracles, 2026-12-25)

All were measured on the shared strict oracles with a one-species stand and one VOLEQNUM card. The private oracles
`/workspace/.fvsup/tmp/volrest1225/FVS{ak,cs,ls,ne,sn}_vol` carry the patches and produce the test/fixtures/legacyvol goldens; the shared
oracles are unchanged. Regenerating the 134 older cs/ls/ne/sn cases with them changed no golden.

| Site | Fault | Patch (docs/patches/livecrash_nvel_*) | Draft |
|---|---|---|---|
| profile.f:2050 R10HTS | A16/A32CUR except 351: the search step underflows for a stem thinner than the top (AK 703 `A16CURW260`); DS(0); ISP unset | r10hts_cedar_search | nvel-08 |
| profile.f:1403 TAPERMODEL, :927 PROFILE; r1tap.f:150, :250 | every JB2 equation: DIB tested but never set by R1TAP's volume-only call (IE, EM, KT, CI on Region 1 numbers); DEX(2), copied to DRCOB, unset; square root of a negative number near the tip of a short thick tree; 100JB2W019 valid but without coefficients | jb2_dib_unset (`ins1228/FVS<v>_vol`) | nvel-09 |
| r9vol.f:651 HAHN_NC250 | 925DVEE: 1.00001 - TOP/D < 0 to a real power | hahn_top | nvel-10 |
| r8vol2.f:1743, :1806, :1126, r8clkdib.f:388 | 8x4/8x7/8x8/8x9CLKE: 17.3/UPSHT1 with UPSHT1 = 0, negative radicands, coefficients kept from a failed lookup, V1*V2 read unset (:1382, 8x8CLKE) | r8clark_old | nvel-11 |
| r8vol1.f:74-75, voleqdef.f R8_CEQN | 8xxDVEE: area code > 32 or a species above the last row leaves the table; GEOAREA unset on a Region 9 forest | r8vol1_table | nvel-12 |
| r2oldv.f:111 | 201DVEE746: LOG10(DIB-4) for DIB < 4 | r2oldv_aspen_top | nvel-13 |
| honer.f:270, :324 | CxxDVEE315 and 318: SpeciesIndex unset. SIGFPE at :344 if evaluated first, else about 300 cubic feet for a 12-inch maple | honer_maples (`rep1228/FVS<v>_vol`) | nvel-14 |
| honer.f:227-318 | CxxDVEE: the other SpeciesIndex values count groups, not the rows of the 29-row tables (white pine reads black spruce) | none, emulated | nvel-14 |
| r8vol2.f:889-893 (TOTHT) | `THT = 47.49` for a tree of 47.5 ft and more, thinner than the 4-, 7- or 9-inch class top and with a low form class (47.5-57 ft by species). THT is the caller's height by reference, so VOLS and FMSVOL go on with 47.49: board call, CFTOPK, BFVOL, BFTOPK, FMSVOL's floor. Only 8x4, 8x7, 8x9CLKE and 8xxDVEE. Measured: BdFt 5 where the real height gives 10, TCuFt + 3 % on a broken top | [nvel_r8vol2_height_argument.patch](patches/nvel_r8vol2_height_argument.patch): the routine keeps the height of its caller | |

The patch files, in the order of the table: [livecrash_nvel_jb2_dib_unset.patch](patches/livecrash_nvel_jb2_dib_unset.patch), [livecrash_nvel_hahn_top.patch](patches/livecrash_nvel_hahn_top.patch), [livecrash_nvel_r8clark_old.patch](patches/livecrash_nvel_r8clark_old.patch), [livecrash_nvel_r8vol1_table.patch](patches/livecrash_nvel_r8vol1_table.patch), [livecrash_nvel_r2oldv_aspen_top.patch](patches/livecrash_nvel_r2oldv_aspen_top.patch), [livecrash_nvel_honer_maples.patch](patches/livecrash_nvel_honer_maples.patch), [livecrash_nvel_r10hts_cedar_search.patch](patches/livecrash_nvel_r10hts_cedar_search.patch).

The FVSsn private build does not trap underflow: the 8x8CLKE taper powers underflow close to the tip.

**Divergence from stock FVS:** FVSjl completes the runs of rows 1 and 3 to 6 and equals the patched build; stock stops there. In runs that
stock completes, the second of two trees whose 8x7/8x9CLKE lookup fails gets a volume from stale coefficients in stock and none in FVSjl.

**Divergence from stock FVS:** JB2 equations give the volumes of R1TAP, where stock stops at the first tree (2026-12-28). DIB is 0 where R1TAP sets none, and the
squared diameter is not below 1E-10, the floor r1tap.f itself has for its other two radicands. 100JB2W019 (subalpine fir) takes the coefficients of
017 (grand fir): voleqdef.f:207 lists the number as valid, r1tap.f:166-178 has nothing for 019, and the companion routine for the same six species, r1allen.f:240-251, names
grand fir as the "assumed species correspondence" of subalpine fir. The scaling of logs that are left over (segmnt.f:98-153, option below 20) came with it, as only JB2 reaches it in Region 1.

**Divergence from stock FVS:** the Honer maples 315 and 318 use the row of the striped maple (11). The hard maple's row (14) holds the same numbers in all of
honer.f's tables, so the choice does not matter. The other species read a wrong row in stock and in FVSjl.

Checked for both against `/workspace/.fvsup/tmp/{ins1228/FVS{ie,em,kt,ci},rep1228/FVS{cs,ls,ne,sn}}_vol`: 25 runs in test_legacyvol and the kernel's 12 groups of trees (test/fixtures/legacyvol/make_goldens.py).

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: volumes of the Honer equations for the species that have a row of their own in the tables, such as red pine, jack pine and white spruce (LS, CS, NE with a VOLEQNUM card for a DVE equation of Honer). Correction for FVS: [nvel_honer_species_row.patch](patches/nvel_honer_species_row.patch).

## ak/estab.f:979 — EXP overflow in the final stocking probability stops AK runs (FIXED: private oracle, 2026-12-25)

`FTEMP= 1.0/(1.0+EXP(-(PN+ESB-ESB1(NCOUNT) )))` overflows when the sum is below about -88 (SIGFPE under `-ffpe-trap=overflow`). estb/estab.f:579
has the same line; no crash has been seen there. 67 of the 17,516 AK stands in the FIA database stop here. The next lines raise the result to
0.0001 in any case.

Patch: `docs/patches/livecrash_estab_exp_overflow.patch` (argument not below -80). Private oracle:
`/workspace/.fvsup/tmp/estab_exp1225/bin/FVSak_exp`; the shared oracle is unchanged. Upstream draft fvs-32 (not posted).

**Divergence from stock FVS:** FVSjl completes these stands; stock stops. No run that stock completes changes.

## vcovr/cvbrow.f:510 — RESETAGE with a COVER SHRUBS block reads an unset age (2026-12-25, repaired in 0.4.4)

`CALL OPGET (I,0,KDT,IACT,NP,A)` asks for no parameters, so `A(1)` is never set, and `SAGE = A(1)` takes whatever is in that memory.
`FVSie_up` stops with a SIGFPE at :516 in every run tried (RESETAGE in 2027 and 2040, with and without a thin). The correction is
`OPGET (I,1,…)`.

**Divergence from stock FVS:** FVSjl uses the age on the RESETAGE card, as the comment in the code intends. Correction for FVS: [cvbrow_resetage.patch](patches/cvbrow_resetage.patch).

## Four stops found by the sweeps: balmod.f, nc/morts.f, vwc|ak|op/morts.f, sn/fmcfmd.f (FIXED: private oracles, 2026-12-25)

Patch for all four: `docs/patches/livecrash_comb1225.patch`. Private oracles `/workspace/.fvsup/tmp/comb1225/{ls,nc,pn,sn}/FVS<v>_g`; the shared oracles
are unchanged. Upstream drafts fvs-33 to fvs-36 (not posted). Tests: test/fixtures/resweep, cases `ls_balmod_exp`, `nc_morts_exp`, `pn_morts_ta0`,
`pn_morts_ta0b`, `sn_no_redcedar`.

| Site | What happens | Stands seen | Guard |
|---|---|---|---|
| ls/balmod.f:117 | `EXP(-OMEGA*BETA*SQRT(ARG))` underflows (GM is 1.0 there) | 5 LS | argument at most 80 |
| nc/morts.f:477 | `EXP(B0+B1*D)` overflows for a large tree (RI is 0 there) | 2 NC | argument at most 80 |
| vwc/morts.f:463, ak/morts.f:376, op/morts.f:513 | the fire killed every tree above the minimum DBH: `SD2SQA/TA` is 0/0 | 20 PN | leave the loop when TA = 0 |
| fire/sn/fmcfmd.f:181 | redcedar forest type without live redcedar: `RCHT/RCTPA` is 0/0 | 7 SN | `IF (RCTPA .GT. 0)`, as fire/cs/fmcfmd.f has it |

**Divergence from stock FVS:** FVSjl completes these stands; stock stops. No run that stock completes with its makefile's traps changes.

## morts.f (every variant): a MORTMULT card for a species group writes outside its arrays (2026-12-25, repaired in 0.4.4)

`ISPCC=IFIX(PRM(1))` is `-g` for group g, and morts.f stores `XMMULT/XMDIA1/XMDIA2(ISPCC)` without a test for it. In /MULTCM/ these are
`XMDIA2`, `XHMULT` and `XMDIA1` of species MAXSP-g. The species of the group keep their normal mortality; species MAXSP-g loses its height
growth from the next cycle on when the lower DBH limit is 0. Every other multiplier goes through base/mults.f, which handles groups.

The layout of the common block fixes the effect, so FVSjl up to 0.4.2 reproduced it (`_multcm_mort`, keyword_dispatch.jl). Tests: test/fixtures/kwfields,
cases `ie_mortgrp`, `kt_mortgrp`, `sn_mortgrp`. Upstream draft fvs-37 (not posted).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: mortality: a MORTMULT card for a species group acts on the species of the group, and no longer on the height growth of another species (all variants). Correction for FVS: [morts_mortmult_species_group.patch](patches/morts_mortmult_species_group.patch).

## ie/crown.f:512 — the crown-ratio exponential overflows INTEGER on an extremely dense stand (2026-12-25, not patched)

The species-expansion crown model is `PCR = XCRCON + ...`, `EXPPCR = EXP(PCR)` (:463-465), and XCRCON has a RELDEN**2 term (:311-313).
On the synthetic all-species stand of test/fixtures/growth_periods/ie_dead.db (current CCF in the thousands) species 11 gets
XCRCON 33.5, so EXPPCR is about 1E14 and `ICRI = INT(REAL(ICR(I)) + CRNMLT*CHG*100. + 0.50005)` (:509-512) converts a value beyond
2**31: an invalid-operation stop in the trapping build, INTEGER -2147483648 with traps off (then bounded to the minimum crown).

Reproduce: `ie_idg2.key.in` or `ie_fint7.key.in` of that directory on FVSie_up (exit 136). Not seen in the FIA sample sweeps.
**Divergence from stock FVS:** none in values; FVSjl gives the traps-off result (inlandempire/crown.jl) where the trapping build stops.

## Faults found through the fvs-modern repository (2026-12-27)

**Credit.** fvs-modern, by Aaron R. Weiskittel and contributors, University of Maine:
https://github.com/advanced-forestry-systems/fvs-modern, doi:10.5281/zenodo.19802673 (base: FVS b183c10f). We went through its issues, pull
requests and converted sources. The Credit line of each entry says which of these holds: raised by their PR; found by us while checking their PR
or source; found by us independently. All patches and Julia code
here are our own; none was taken from their files. Fixture and
test for all of them: `test/fixtures/fvsmodern`, `test/unit/test_fvsmodern.jl`. The shared oracles are not rebuilt with these patches.

### {bm,ca,ec,nc,pn,so,wc,ws,canada/on}/htdbh.f, {ci,tt,ut}/regent.f: height to diameter at or above the asymptote ⇒ SIGFPE (FVSjl fixed)
The eastern fix (`livecrash_htdbh_inverse.patch`, above) covers CS, LS, NE and SN only; the same Curtis-Arney line
`D=EXP(ALOG((ALOG(H-4.5)-ALOG(P2))/(-1.*P3))*1./P4)` is in every western copy (CA's also builds OC, pn's OP). `H-4.5 >= P2` makes the
inner value ≤ 0. REGENT calls it for trees below its diameter limit (about 3 in) with the start and end height.
Measured on the shared oracles, 4 records of 100 trees per acre of one species, 5 cycles, 2.5 in at 1 ft below the asymptote: 116 of 220 stands stop
(bm:169, ca:172, ec:354, nc:86, so:163, ws:168, on:349); at 300 ft also tt/regent.f:886 and ut/regent.f:445. ci/regent.f:1059/1069, pn and wc
have the same line but no case stopped there. FVSjl aborted too (NaN). A real stand needs a very slender tree: of the western FIA trees below 6 in with
H ≥ 20 ft, 49 are at or above their species' asymptote, all of them 5 in or more; no FIA stand is known to stop.
Patch: `docs/patches/livecrash_htdbh_inverse_west.patch` returns D = -1 there. Every western REGENT already treats a negative DK or DKK as "no diameter"
and uses its rule of thumb (DG = 0.2·HTG·BARK). The eastern clamp to 0.9999·P2 is no use in the west: DK became 1e24 for CA willow, and whole stands died.
FVSjl: `curtis_arney_dbh` (src/engine/volume.jl), one function for all variants. With the patched Fortran no stand stops and no other one changes;
FVSjl matches it on all 388 stands at the asymptote.
Alaska has a curve of another form (Chapman-Richards, ak/regent.f:367-373) with the same limit. AK-21-85, an ordinary stand with a cycle of 20 years: red alder seedlings
on a good site reach 147 ft, 28 ft above the limit of the curve; FVS stops there, and FVSjl went on with diameters that are no number. The correction is the same, D = -1:
[livecrash_ak_regent_height_limit.patch](patches/livecrash_ak_regent_height_limit.patch) (2027-01-02, repaired in 0.4.4).
Credit: raised by their [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157). The PR extended the guard to the western
htdbh.f copies, canada/on and the CI, TT and UT regent.f. The measurements and the patch are ours.
**Divergence from stock FVS:** only where stock stops.

### {bm,ec,so}/smhtgf.f: effective age of a tree above its site curve ⇒ SIGFPE (FVSjl fixed)
`EFFAGE=ALOG((1-(C1/SI*H)**(1/C4))/C2)/C3` (bm:97, ec:125 white pine; so:72 white pine, so:206 redcedar) for `H >= SI/C1`. USFS guards this itself for EC
redcedar (ec/smhtgf.f:159-164, EFFAGE = 100). Patch: `docs/patches/livecrash_smhtgf_effage.patch`, the same rule in the other four places.
FVSjl (`smhtgf_effage`) had NaN in EC and SO, and age 0, the fastest growth, in BM.
Credit: found by us while checking their [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157), which does not cover it.
**Divergence from stock FVS:** only where stock stops.

### varmrt.f (16 copies): PASS1 cancels to about 0 ⇒ SIGFPE that the search guards do not catch (FVSjl fixed, no Fortran patch)
PASS1 = Σ PROB·EFFTR loses the bare EFFTR of each used-up record, so it can end at 0 or at a rounding residue with trees and SHORT left. `IFIX(SHORT/PASS1)`
(cs/varmrt.f:257) then divides by zero or leaves INTEGER*4, or `(1-EFFTR)**NPASS` overflows for a hugely negative NPASS (:152). Direct calls of the
guarded CS routine on 1,177 two-record lists constructed to cancel: 710 stop. None of 2,000 random lists does, and no real stand is known to.
FVSjl gave NaN kills (238) or stopped short of the target (384); it now goes to NPASS = 0 and searches on (`_varmrt_passes`): the target is met in all 710.
Credit: an exact PASS1 of 0 was raised by their [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157); the rounding residue was found by us while checking it.
**Divergence from stock FVS:** only where stock stops.

### nc/regent.f:290-295, ak/regent.f:414-420: the rule-of-thumb diameter growth is thrown away (repaired in 0.4.4)
With DK or DKK negative the branch sets DG(K), but DG(K) is computed again below from DGSM, which the branch leaves unset. The tree gets the DGSM of the
tree before it. Reached in stock with NOHTDREG calibration (the Wykoff curve levels off below a slender tree's height). For the first tree of a call DGSM is
whatever is on the stack: 0 in NC in every cycle looked at; in AK the integer ICYC, a denormal, so the trapping build stops at ak/regent.f:420
(6 of 20 constructed stands).
FVSjl up to 0.4.2 did the same, starting each call at 0; it used the rule of thumb in NC before. All 20 NC stands and all 20 AK stands (6 with the traps off) match. In
two NC stands the wrong value is over 1,000 inches; dgbnd.f then holds the tree at the default DBH cap, 999 in, and morts.f kills it.
Correction: set DGSM in that branch (`docs/patches/unapplied_regent_dgsm.patch`, upstream report fvs-46).
Credit: found by us while checking their [PR 157](https://github.com/advanced-forestry-systems/fvs-modern/pull/157).
**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: diameter growth of small trees for which the height-diameter relation gives a negative diameter (NC and AK). Correction for FVS: [unapplied_regent_dgsm.patch](patches/unapplied_regent_dgsm.patch).
### vie/spctrn.f:1354: OP tree codes WA and PB overwrite the stand's habitat type (repaired in 0.4.4)
The OP column of the crosswalk sends FIA 352 and 360 (M, ARBUT, ALRH2) to `WA` and 370, 375, 378 (BEPAC, BEPAP) to `PB`. Those are PN codes, OP has
neither, so ISPC1 = 0 and `JSPIN(ISPC1)=IJSPIN` writes the word ahead of JSPIN in COMMON /PLOT/: ITYPE becomes 1, 2 or 3 (alpha, FIA, PLANTS code). The tree itself
becomes OT. The OP fire model reads ITYPE (op/fmcba.f:428-465, 623-629, fmr6sdcy.f:611, fmr6fall.f:834). Stand on forest 708, habitat 40: 2005 fuel below 3 in
2.13 tons/acre with the code WA and 2.43 with OT; growth and volume are the same. No other variant's column has a target it lacks.
FVSjl up to 0.4.2 did the same, and FVS_Fuels was bit-identical. Correction, checked on a private build (WA = OT): store JSPIN after the `ISPC1.EQ.0` test (`docs/patches/unapplied_spctrn_jspin_zero.patch`, upstream report fvs-44).
Credit: the missing guard on JSPIN(0) was raised by their [PR 20](https://github.com/advanced-forestry-systems/fvs-modern/pull/20), for unknown species in their ACD build; its effect in OP was found by us
while checking it.
**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: fuels and snag fall of stands with the tree codes for madrone and birch, which no longer overwrite the habitat type (OP). Correction for FVS: [unapplied_spctrn_jspin_zero.patch](patches/unapplied_spctrn_jspin_zero.patch).
### vie/cwcalc.f:1516-1517: knobcone pine crown width, `*` twice across a continuation reads as `**` (repaired in 0.4.4)
CASE('10305'): the first line ends in `(CL**0.13143)*` and the continuation starts with `*(EXP(EL)**(-0.00842))`, so CL is raised to a power of a power. The ELSE
branch is right. PN, forest 612: 11.00 ft for an 8 in, 40 ft tree against 9.86 ft with the extra `*` removed, 16.42 against 14.84 at 14 in. Used for knobcone pine in CA, OC, OP,
PN, WC and WS, and for the other entries mapped to 10305. Old (already in b183c10f). FVSjl up to 0.4.2 reproduced it. Correction: `docs/patches/unapplied_cwcalc_knobcone.patch`, upstream report fvs-45.
Credit: found by us while comparing their converted source (src-converted/vie/cwcalc.f90, where this expression has one `*`) with stock. No issue or PR of
theirs names it.
**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: crown width, CCF and canopy cover of knobcone pine (CA, OC, SO, WC, PN and the other variants with the species). Correction for FVS: [unapplied_cwcalc_knobcone.patch](patches/unapplied_cwcalc_knobcone.patch).
### ak/morts.f:345, vwc/morts.f:432, op/morts.f:481: the TREESZCP kill takes the bark ratio of the last tree's species (repaired in 0.4.4)
`BARK=BRATIO(IS,D,HT(I))` is inside the species loop on ISPC; IS keeps what the DO 20 loop left, the species of the last record. The other variants set IS in the
loop. BARK turns the diameter growth into the growth that is compared with the DBH cap, so which trees are killed depends on the order of the tree list. AK, eight
Sitka spruce of 11 to 11.7 in, cap 12 in, proportion 0.4: 137 trees/acre are left after ten years if a redcedar is the last record, 130 with the species' own
ratio. Only runs with a DBH cap (TREESZCP field 2). FVSjl up to 0.4.2 did the same as live.
Correction: `docs/patches/unapplied_morts_sizecap_bark.patch`, upstream report fvs-49.
Credit: found by us independently, while testing the DBH cap.
**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: which trees a diameter cap kills (AK, PN and WC with a TREESZCP card that has a proportion). Correction for FVS: [unapplied_morts_sizecap_bark.patch](patches/unapplied_morts_sizecap_bark.patch).
### volume/NVEL/r6vol1.f: a log of more than 120 in leaves its part of the Scribner table (reproduced up to 126 in)
IFTR(132) holds the 12 to 120 in factors in entries 18-126 and those of 8-ft logs of 6 to 11 in in 127-132. The index is KD+6, so a log of 121 to 126 in gets the
factor of a small half log, and a larger one reads past the array (:70, :73, :110, :124; a build with bounds checks stops there). Behre equations (Region 6, and
CA's coulter pine and limber pine). CA, one coulter pine of 160 in and 200 ft: 45,232 board feet, 613,106 after ten years; with the index held at the 120-in entry
78,573 and 78,057. In a stand grown to 600 in the board feet print as asterisks. The largest such trees in FIA (194 in in SO, 152 in in PN) use other equations.
FVSjl reproduces the small-log factors up to 126 in, which are fixed values. Beyond, live's value is whatever follows in memory; FVSjl uses the
120-in factor (`_r6_iftr`; it gave 0 before), like a build with `docs/patches/livecrash_r6vol1_table_end.patch`. Upstream report nvel-15 proposes the
120-in factor from 121 in on.
Credit: found by us independently, in the 300-ft stands of the test above.
**Divergence from stock FVS:** the board feet of a tree with a log over 126 in: the 120-in factor instead of unrelated memory.

### FVSjl errors found on the way (fixed)
Credit: found by us independently, except NC's DGSM (above).
- Size cap: morts.f kills the trees that reach SIZCAP(1) with the default cap too (999 in, proportion 1). FVSjl skipped the default, and NC, TT and UT, which
  have their own mortality routine, had no size-cap kill at all (nc/morts.f:667-683, tt:804-821, ut:674-691). One function now, `size_cap_mortality!`.
- MORTMSB did nothing in NC, TT and UT (nc/morts.f:597-665, tt:735-803, ut:605-673), and elsewhere MSBMRT walked the trees in a stable sort by DBH instead
  of FVS's IND, the last sort before REGENT raises the DBH of the trees below 4.5 ft. One function now, `msb_mortality!`; ON and EM use it too.
- The DBH cap in REGENT (`CALL DGBND`): missing in BC (canada/bc/regent.f:1634), BM (bm/regent.f:624) and OP (op/regent.f:471).
- Dwarf mistletoe: MISDGF comes before DGBND in every variant. BC, BM, CI, CR, EM, IE, KT, TT and UT had it after, so an infected tree held at the
  DBH cap grew 0.01 in times its factor. Now in the diameter growth driver for all.
- PN and WC: a tree coded `__`, the filler of the unused species slots, became that slot's species; live makes it OT.
- NVEL below 1 ft of height returns no volume (volinit.f:785); FVSjl evaluated the DVEE equations.
- OP, forest 612: red alder's default equation is NVBM240351 (voleqdef.f:940), an NSVB equation; FVSjl volumed it as a Behre equation (48 for 50 cuft/acre in a
  small stand, 10424 for 15438 bdft/acre 20 years on). `r6_nvb_natcrs`, shared with PN.
- vbase/fortyp.f:516-520 sets size and stocking class 5 when the stocking of the forest type groups is below 10. FVSjl kept STKVAL's classes, which differ for
  ON stands of CH, NC or SO only (species without an FIA code, hence without a group).
- NC, DGSM: see above.

## Species groups on the fire snag keywords: fmin.f uses the group number as an array index (2026-12-27, repaired in 0.4.4)

SPDECD returns -g for species group g. SNAGFALL, SNAGBRK, SNAGDCAY, FUELPOOL and SNAGPSFT (fire/base/fmin.f:468-484, 517-568, 634-644, 965-976,
1677-1694) test only `JSP .NE. 0` and then store to `FALLX(JSP)`, `HTX(JSP,k)` and so on, before the start of the array. The species of the
group keep their values. What is overwritten follows from the layout of /FMCOM/ (FMCOM.F77:326-350):

| Card for group g | Element hit | Effect |
|---|---|---|
| SNAGPSFT | PRDUFF(45-g), counted through the 11 x 4 table | the share of decay that becomes duff, class 4 for g <= 11 |
| SNAGBRK | g = 1: HTR1; every g: HTX(MAXSP-g, 1 to 3) | the height-loss constant of all species, and the height loss of species MAXSP-g |
| FUELPOOL | DKR(44-g), an integer stored in a real | a decay rate of about 0 for one size class |
| SNAGFALL | DSPDBH(MAXSP-g,19); ALLDWN(-g) lies before the common block | none |
| SNAGDCAY | DBHS(2000-g) | none below 1970 snag records |

**Divergence from stock FVS:** none for the first three (keyword_dispatch.jl `_fm_htx!`, `_ffe_group_psoft!`, `_ffe_group_dkrcls!`). What SNAGFALL writes before
the common block is ignored. Tests: test/fixtures/kwmethods, cases `*_spfgrp*`, `*_spfpool`.

Two of these cards stop the trapping build (SIGFPE), and FVSjl goes on with the traps-off result:
- FUELPOOL for a group: the integer in DKR is a denormal number when fmcwd.f or fmcba.f reads it (cases `*_spfpool`).
- SNAGBRK for one species with only the years to the next 30 % (field 4 or 5), at or below the years to the first 50 %: fmin.f:539/559 sets
  YRS30 = YRS50 + 0.001 and `(0.3/0.5)**(1./(YRS30-YRS50))` underflows (cases `*_spfcode`).

**Divergence from stock FVS:** in these two, only that FVSjl does not stop.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: snags, fuels and decay with SNAGFALL, SNAGBRK, SNAGDCAY, FUELPOOL or SNAGPSFT for a species group: the card acts on the species of the group (all variants with the fire extension). Correction for FVS: [fmin_snag_keywords_species_group.patch](patches/fmin_snag_keywords_species_group.patch).

## FIAVBC and ECON defects reported upstream by others (#111, #113, #115; 2026-12-27)

- econ/ecin.f:43 declares `ISPGRP(10,52)`; the array is (30,92). An HRVRVN card for a group prices other species (#115). Repaired in 0.4.4: section
  econ/ecin.f:43.
- CARBFACTOR is a local that is never set for a species without a carbon factor (#111), and gradd.f DO 160 multiplies the biomass arrays in stands without
  FIAVBC. Patch: [up1227_ecin_carbfactor.patch](patches/up1227_ecin_carbfactor.patch), second hunk.
- organon/vols.f: no sawlog carbon for most OC and OP trees (#113), described above.

**Divergence from stock FVS:** CarbFrac, MerchCarb and SawCarb of a species without a carbon factor: live prints what is in memory, FVSjl uses 0.475.

## SCFV and cuts.f:1777: sawlog cubic volume left over from an earlier FIAVBC stand (2026-12-27, repaired in 0.4.4)

Only the eastern vols.f and FIAVBC assign SCFV. In a western run with a FIAVBC stand first, the next stand without FIAVBC keeps the
earlier values in the tree slots, and they reach its removed-volume columns. cuts.f:1777-1783 computes the sawlog removal behind the test on merchantable
cubic, so a cut without merchantable cubic reports none.

The leftover also decides about board feet (ie/vols.f:361): below BFMIND, or at or below BFTOPD, a tree with SCFV 0 has none, but one with a
leftover above 0 keeps the board volume of the cubic call, which is set from BFMIND up. So with BFVOLUME cards a tree between BFMIND and
BFTOPD gets board feet that it would not get in a run of its own, if its volume equation ignores the board top (red alder in AK does). With
an older board foot method (BFVOLUME field 7) that still is the volume of the equation, not of the method. FVSjl up to 0.4.2 did the same.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the sawlog cubic columns, and board feet with BFVOLUME cards, of a stand that follows a stand with FIAVBC in the same run; they are what the stand gives in a run of its own (western variants). Correction for FVS: [vols_scfv_earlier_stand.patch](patches/vols_scfv_earlier_stand.patch).

## volume/NVEL/nsvb.f NVB_EcoProv: binary search in an unsorted table (2026-12-27, without effect on results)

District 61631 is in the table of ecological provinces but out of order, so the search misses it and the forest's province is used. FVSjl's
table (data/centralrockies/nvb/ecoprov.csv) holds what the search finds. **Divergence from stock FVS:** none.

## SO fire model: first-cycle cut and a stand without canopy (2026-12-27, repaired in 0.4.4)

- so/fmvinit.f:228 leaves DECAYX at -1 until the first FMCBA, which runs after the first cycle's CUTS. FMSCRO then has a negative
  time to soften and books nothing: the crowns of trees left standing by a first-cycle cut (YARDLOSS) disappear, except for a species with a SNAGDCAY card. TFALL,
  the years a dead crown takes to fall, has no value before that call either, and the crowns of the dead trees of the inventory (FMSDIT) go the same way.
- fire/base/fmcfir.f returns early when the canopy bulk density is 0, with RFINAL as it was: see "fire/base/fmcfir.f:84 — no spread rate without a canopy".

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: down wood from the crowns of the inventory snags and of the trees cut in the first cycle (SO). Correction for FVS: [so_first_cycle_decayx.patch](patches/so_first_cycle_decayx.patch).

## fire/base/fmin.f: SNAGFALL, SNAGDCAY and SNAGPBN with a blank field in SO (2027-01-01, repaired in 0.4.4)

In SO the defaults of the snag values depend on the forest. so/fmvinit.f:227-229 and 240-241 therefore set ALLDWN, DECAYX, FALLX, PBSOFT and PBSMAL to -1, "an unset state", and FMCBA gives each value that is
still below 0 its default in the first cycle (so/fmcba.f:898-994). The cards change the mark: after the test for a blank field, fmin.f applies the limits to the stored value in any case. A blank field leaves 0.001 in FALLX
(fmin.f:472, 481) and 0 in ALLDWN (:475, :483), DECAYX (:638, :643), PBSOFT (:1236) and PBSMAL (:1238). FMCBA takes these for values of the user.

| Card (SO) | Blank field | FVS uses | Default of the forest |
|---|---|---|---|
| `SNAGFALL`, species and age | rate | 0.001: these snags hardly fall | 0.687 to 1.235 (California), 1 (Oregon) |
| `SNAGFALL`, species and rate | age | 0: the last 5 percent of the large snags fall at once | 100 or 150 years (California; the forests of Oregon do not use the age) |
| `SNAGDCAY`, species only | rate | 0 | 999 (California: snags stay hard), 1 (Oregon) |
| `SNAGPBN`, for example the years only | proportions | 0: no faster fall after a fire | 1.0 and 0.9 (California), 0 (Oregon) |

- Evidence: 1. The comment in so/fmvinit.f:221-224 and 236-237, and the tests `.LT. 0.0` in FMCBA for every one of these values. 2. The blank test in fmin.f itself: a blank field is meant to change nothing. 3. In the other variants the
  values are set before the cards are read, and there a blank field keeps the default. 4. `SNAGBRK` leaves the mark of its values alone, and FMCBA completes them.
- Best argument for the present code: the limits keep out values that make no sense. They still do so for values that are given.
- Runs, FVS and corrected FVS: `SNAGFALL` for ponderosa pine with an age of 60 years only (Oregon), standing dead carbon in 2047 3.73 and 2.74, the second as without the card. `SNAGFALL` with a rate of 1.5 for all species (California), 0.11 and
  0.13. `SNAGPBN` with the years only (California, fire in 2011), snags per acre after the fire 123 and 10, standing dead carbon 2.60 and 2.15, the second as without the card.

The report prints the value of the card, as before 0.001 or 0 for a blank field; the default follows in the first cycle.

**Divergence from stock FVS:** FVSjl has the corrected result; for `SNAGPBN` since 0.4.4, for `SNAGFALL` and `SNAGDCAY` in earlier versions too. Changed: snags, down wood, fuels and carbon in SO with one of these cards and a blank field. Test: sweep_trial F-SO-FMIN. Correction for FVS:
[fmin_so_snag_cards_blank_fields.patch](patches/fmin_so_snag_cards_blank_fields.patch).

## base/sstage.f with one tree record: the class before the cuts uses last cycle's SDI (2026-12-27, repaired in 0.4.4)

For a stand with a single tree record the test on stand density reads SDIAC (sstage.f:252). GRINCR computes SDIAC after CUTS, so the row
before the cuts uses the value of the cycle before; with more records the routine uses SDIBC (sstage.f:544-548). A stand of one 5.5-inch
record in SN changes from SI to SE between the two rows of 1999 although nothing is cut. Patch:
`docs/patches/unapplied_sstage_one_tree_sdi.patch`; upstream draft fvs-54. Test: test/fixtures/whole_runs, sn_1_one and sn_2_one.

The FFE's calls (FMSSTAGE) read SDIAC and ATSDIX as stored after the cuts, all cycle long. After a fire the structural stage behind the
fuel model is therefore judged with the density before the fire. That may be intended; FVSjl up to 0.4.2 did the same (cr_1_u-fi there).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the structure class before the cuts of a stand with one tree record (all variants, STRCLASS). Correction for FVS: [unapplied_sstage_one_tree_sdi.patch](patches/unapplied_sstage_one_tree_sdi.patch).

## organon/voleqns.f:341, 441, 542, 844 — underflow of EXP in the ORGANON volumes (OC, OP with ORGVOLS; filed 2026-12-30)

**Symptom.** A build that traps underflow stops with SIGFPE in SCRIB_VOL (:844) for a tall, slender tree, or in the cubic volumes (:341, :441, :542) for a cedar of more than about 22 inches.
**Cause.** The argument of EXP is below -87.3, so that the result is smaller than the smallest normal number. It is then multiplied and added to a much larger number, or subtracted from 1, and has no effect.
**Divergence from stock FVS:** none on a run that FVS completes: the guard gives the number that the arithmetic gives without the trap. FVSjl needs no guard. Correction for FVS:
[livecrash_voleqns_exp_underflow.patch](patches/livecrash_voleqns_exp_underflow.patch). Test: test/fixtures/econ_logs, `oporg`. Upstream draft fvs-17.

## organon/voleqns.f RAP_CCFV — the species tables are read one row off (OC with ORGVOLS and an INPFILE of model type 4; 2026-12-27, repaired in 0.4.4)

`RAP_CCFV` computes the cubic volume of conifers for ORGANON's red alder plantation version. Its two tables have a row for Douglas-fir,
hemlock and redcedar; the species groups are 2, 3 and 4. The routine computes `ISPGRP=SPGRP-1` and then indexes with `SPGRP`: Douglas-fir
gets the hemlock parameters, hemlock the redcedar parameters, and redcedar reads the next column and, for the last one, past the arrays.
That gives a negative number to a power: FVSoc stops at voleqns.f:542 on any redcedar (two trees tried). The version is reached
through the model type in the header of an ORGANON INPFILE (org_intree.f:136 does not check it); OP resets it to 2 (op/sitset.f:58-70).

FVSjl up to 0.4.2 reproduced the Douglas-fir and hemlock rows. Compared with the Fortran routine for 40,000 random trees (every volume equal to the
last bit but redcedar's cubic) and with two FVSoc runs (test/integration/test_orgvols.jl, `rap/`).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: cubic volumes of Douglas-fir, western hemlock and redcedar in the red alder plantation version (OC with ORGVOLS and an INPFILE of model type 4). Correction for FVS: [unapplied_voleqns_rap_species_index.patch](patches/unapplied_voleqns_rap_species_index.patch).

Patch: [unapplied_voleqns_rap_species_index.patch](patches/unapplied_voleqns_rap_species_index.patch); upstream draft fvs-50.

## Insect models — which ones FVSjl runs, and why FVS no longer links them (2026-12-27)

Every current FVS program links stubs (`ex*.f`) for the insect and rust models: a DFB, DFTM, MPB, BRUST or BMIN block gives FVS11 and changes nothing (WSBW is
silent in the eastern builds). They were last built in the 2018 "X" programs (`bebb2771`). Their release note
(changeNotes/2018.04.30_ldavid.txt) gives an integration reason only: the models "do not use the FVS General Report Writer facility and
cannot use the stop/restart functionality". No commit or change note says that the science or the code of a model was wrong; the source
lists were dropped in 68836e6a / 509bee04 / 4cc51a97 without a stated reason.

To decide which to run, today's sources were linked with the models (test/fixtures/insects/build_reference.sh), with and without static locals:

| Model | FVS code | FVSjl |
|---|---|---|
| Douglas-fir beetle (DFB) | no defect found | runs, matches the linked build |
| Mountain pine beetle (MPB), rate of loss | no defect found | runs, matches |
| Budworm (WSBW), DEFOL | runs clean; the keyword echo reads past an 80-character record (bwekrd.f:101, unused fields) | runs, matches |
| White pine blister rust (BRUST) | small defects, listed below; no wrong result with the default options | runs, matches |
| Tussock moth (DFTM) | does not link (inscyc.f calls the removed PPECYC); 0/0 with BIOMASS method 2; values carried from tree to tree | runs with the repairs below, matches the repaired build |
| MPB, POPDYN | relies on unsaved locals; the build with automatic locals stops on 9 of 10 stands | runs with the repairs below, matches the repaired build |
| WSBW, GENDEFOL and SETPRBIO | relies on unsaved locals; weather files, reports and SETPRBIO read wrongly | runs with the repairs below, matches the repaired build |
| Westwide pine beetle (BMIN) | needs the parallel processing extension, removed 2014-2018; exbm.f writes to an unopened unit | runs in landscapes, and in an ordinary run as a landscape of one stand (below) |

A model runs in every variant that has a tree of one of its host species (since 2026-12-28). Elsewhere the block gives FVS11 (WSBW: nothing) as in stock FVS, and the names that follow
are read as base keywords (FVS01). FVS's own host tables are used where a program linked them (the X source lists, `git show bebb2771:bin/FVS<v>x_sourceList.txt`) or the source has them; the others are in `data/insect_hosts.csv`.

| Model | FVS linked it | Data in the source, never linked | Tables from data/insect_hosts.csv | No host tree: FVS11 |
|---|---|---|---|---|
| DFB | BM CI EC IE PN TT UT (BC in 2012) | CR (`dfblkdcr.f`), KT (`dfblkd.f`) | CA EM NC OC OP SO WC WS | AK CS LS NE ON SN: no Douglas-fir |
| DFTM | BM EC EM IE SO TT UT | KT (`tminit.f`) | AK BC CA CI CR NC OC OP PN WC WS | CS LS NE ON SN: neither Douglas-fir nor a western true fir |
| MPB | BM CI CR EC EM IE KT SO TT UT | | AK BC CA OC OP PN WC WS | CS LS NC NE ON SN: no lodgepole pine |
| WSBW | BM CI EC EM SO TT (BC in 2012) | KT (`bwebk.f`, `bwebms.f`) | AK CA CR IE LS NC NE OC ON OP PN UT WC WS | CS SN: no Douglas-fir, western true fir or white spruce |
| BRUST | CR IE SO | KT (`brblkd.f`) | BC BM CA CI CS EC EM LS NC NE OC ON OP PN SN TT UT WC WS | AK: no white pine |
| BMIN | BM CA CR IE NC SO WC (landscape programs) | KT (`bmblkdni.f`) | AK BC CI EC EM OC OP PN TT UT WS | CS LS NE ON SN: no lodgepole, ponderosa or sugar pine |

**Divergence from stock FVS:** these blocks run where stock FVS answers FVS11. In the variants of the fourth column no FVS program ever had the model.

- **The values.** A species gets the value that FVS's tables give the same species (by FIA code) in other variants. DFB: `dfblkd<v>.f`, and for species in none of them the root
  disease map IRTSPC (`rd/rdblk1<v>.f`), whose numbers 1 to 39 are the beetle's species; otherwise 30, "other". MPB: `mpblkd<v>.f`. WSBW: `bwebk<v>.f` (host) and `bwebms<v>.f` (foliage). BRUST: `brblkd<v>.f`. BMIN: `bmblkd<v>.f`.
- **Where the tables differ.** White fir is budworm host 1 as in SO (EC has 7, "not a host"). Western larch is 7 in IE as in NI, whose tables were IE's (BC, EM and SO have 6). Blue spruce is 7 as in TT.
  Corkbark fir goes with subalpine fir (4), white spruce with Engelmann spruce (5) as in the species crosswalk (`spctrn.f`). Balsam fir and the other eastern spruces are no host in any table and
  stay out. The tussock moth has room for one true fir: grand fir, or white fir (CR and where there is no grand fir), or subalpine fir (AK, which has no Douglas-fir).
- **Rust.** The model has two hosts. Western white pine, or eastern white pine in the East, is host 1; sugar pine is host 2, limber pine where there is no sugar pine. ON has two rows of eastern white pine; the second is host 2.
  Whitebark pine is no host in any FVS table and stays out. (CR has a table of its own, `brblkdcr.f`, whose hosts are lodgepole and ponderosa pine.)
- **What cannot be checked.** Every value is of a table that FVS has, but nobody fitted the models in these variants. The results are what FVS's code gives with them, not a tested prediction.
- **Two errors that the new variants reach** ([insects_hosts.patch](patches/insects_hosts.patch)). `bwepdm.f` raises EXP to a power that overflows from about 10,500 feet on (seen in CR at 11,040 feet; the
  probability is 0 there), and `bwebms.f` takes the logarithm of 0 for a tree without diameter growth (its foliage is 0). `dftmgo.f`, `tmcoup.f` and `tmotpr.f` index with IDFCOD = 0 in AK. FVSjl has the repaired values; in other runs nothing changes.

Comparison: 232 runs in the newly opened variants, on stands made to hold every species of the variant (thinning, fire, 5-year cycles, no tripling). FVS stops in four of them outside these models
(`htgf.f` in BC, `fmcadd.f` in ON). 219 of the other 228 agree in every table and in the main report. The other nine showed three faults of
FVSjl outside the models, repaired since: redwood missing among the softwoods of the canopy density (CA), the merchantable volume in the East (`ie/vols.f`), and OLDPCT of cycle 1 in EM
(goldens: test_all_species). 62 runs are goldens in test_insects_repaired (`*_hosts_*`).

Reference: `test/fixtures/insects_repaired/build_reference.sh`, which writes the block data files from the CSV (`host_blockdata.py`) and links the models. Upstream draft: fvs-82.

- **KT.** The files without a variant in their name are written for the old NI variant, whose 11 species (WP WL DF GF WH RC LP ES AF PP OT) are those of KT.
  `dfblkd.f` names KT, and the 2018 FVSkt linked the pine beetle's file for NI, `mpblkd.f`.
- **CR, Douglas-fir beetle.** `dfblkdcr.f` leaves IFVSSP (the row of WINSUC, the odds of windthrow, for each species) to `dfbincr.f`, which sets it for the 11 species a CR model type
  had. CR has 38 today. The table for them comes from the root disease model: `rd/rdblk1cr.f` (IRTSPC) maps the 38 to a species list whose numbers 1 to 39 are the
  beetle's. In BM and IE the two maps are the same; in CI, EC, PN, TT and UT they differ only where root disease has 40, "not a host", which the beetle lacks. In CR only paper birch has 40; it gets
  "other species" (30), as in `dfblkdie.f`. Everything else the model uses (IDFSPC = 3) is in the file. Only WINDTHR reads the table.
**Divergence from stock FVS:** the DFB block in CR and the DFB, DFTM, WSBW and BRUST blocks in KT run; no FVS program ever linked them there. Patch for CR: [insects_dfb_cr.patch](patches/insects_dfb_cr.patch);
KT needs only the source list. Reference: `test/fixtures/insects_repaired/build_reference.sh cr kt`. 391 runs (56 in CR, 335 in KT) agree in every table and every report line; in four of them FVS also leaves an empty
`.can` file. 23 are goldens in test_insects_repaired. As elsewhere, this shows agreement with the code, not that the predictions are right. Upstream draft: fvs-77.

**Westwide pine beetle in one stand.** In FVS the model runs only in a landscape (PPE), where one stand is enough. BMIN asks for the stand's tables; the hosts (BMPARM; `bmblkd*.f` has none), the start of the
outbreak (DISPERSE) and the area of the stand (AREALOCS) are given in the landscape's key file, and there is no default for them.

**Divergence from stock FVS:** in an ordinary run FVSjl reads the landscape's cards AREALOCS and BMPPIN among the stand's keywords and runs the stand as a landscape of one, its cycles being the master cycles
(`src/engine/wwpb_one.jl`; docs/guide/KEYWORDS.md, "Westwide pine beetle"). Stock FVS answers FVS11 to BMIN and FVS01 to the two cards. The result is that of the landscape run of the same stand. Without the cards BMIN does
nothing, as in the 2014 program: no outbreak starts, and one without an area is "cancelled due to a lack of required spatial data" (bmsetp.f). The area counts: with 400 acres instead of 40, sanitation
and salvage remove 2414 cubic feet per acre in the first cycle instead of 2585 (test_ppe_beetle_runs, cases s1, s1a, s1n).

FVS behaviour that FVSjl reproduces as is:
- In the keyword echo: PRNSPECS with a bad field 4 prints the value kept for field 5 (brin.f:959); TITLE counts its record in a variable nobody reads, so later "RECORDS READ=" are one low (bwein.f); an unnamed Oregon weather station is called "station6n" (bwebk.f:431).
- The CURRMORT, QVALUES and INITMORT cards of MPB have a second record for classes 8-10.

Five further faults of the blister rust code, reproduced until 0.4.3, are repaired: see [the section on them](#wpbr-and-basetriplef--five-wrong-indices-or-units-in-the-blister-rust-model-variants-with-brust-2026-12-30-repaired-in-044).

Where the blister rust code stops, FVSjl goes on: PIMAX underflows when DFACT(1,1) is 0 (brtreg.f:322); RUSTINDX 3 underflows far from the peak
age (brical.f:60). From reading only, not run: RUSTINDX 4 takes the LOG of a non-positive number up to the peak age (brical.f:63), and
the redraw at brstyp.f:242 never ends once every stock type has met its target.

Validation: 344 runs in the 11 variants BM CI CR EC EM IE KT PN SO TT UT, with fire, thinning, NOTRIPLE, a 5-year cycle and mistletoe:
FVS_Summary, FVS_TreeList and FVS_StrClass identical in every cell to the build with static locals. 48 of them are goldens
(test/integration/test_insects.jl). Blister rust: 504 of 507 runs in IE, CR and SO identical in every table but FVS_Cases; the other three are stops at
brtreg.f:322. 49 are goldens (test/integration/test_brust.jl). Its text reports (BROUT, BRTLST,
BRCLST, CANFMT) are compared as whole files in 79 cases (test/integration/test_brust_reports.jl).
**Divergence from stock FVS:** a stock program answers DFB, MPB, WSBW and BRUST blocks with FVS11 (or silently) and projects the stand without
insects; FVSjl runs these models in the variants that had them, and, as described above, in the others that have a host tree.

### Tussock moth (DFTM): repairs

Patch: [insects_dftm.patch](patches/insects_dftm.patch); upstream draft fvs-51.

| Place | Stock code | Repair |
|---|---|---|
| inscyc.f:76, :88 | calls PPECYC of the landscape extension, removed in 2014 | dftm/ppecyc.f, which answers "the cycle may be inserted", as the last version and the stub without the extension did |
| inscyc.f | the year tested for the inserted cycle (IYPB) is that of the wrong cycle | `IYPB=IY(IFROM)+IBOUND` |
| base/fvs.f:330 | sets ICL6 to 1 after the first cycle insertion has set it | only when it is not set |
| gfcomp.f | G19TOT, G17TOT not saved, PHI not set for one instar | SAVE, PHI=0 |
| tmcoup.f:330 | BIOMASS method 2 without a third Douglas-fir egg class: ZZ1 is never drawn, 0/0 | draw it in the grand fir branch |
| tmcoup.f:734-806 | JTRUNK not reset per tree: every tree after a top-killed one counts as top-killed | JTRUNK=0 per tree |
| tmcoup.f | class sums only zeroed when the summary is printed | always zeroed |
| tmotpr.f | the host share of the outbreak probability reads species 3 and 4 in every variant; BA=0 divides by 0 | IDFCOD and IGFCOD; probability 0 without trees |
| garbel.f | the class ends stay unset when fewer sums differ than classes are wanted | the gaps start at -1 |
| dftmin.f | RSEED not saved between the RANNSEED card and its use | SAVE |

Kept as in the Fortran: tmbchl.f divides 0 by 0 for a deviate of exactly 0.5; TMPARMS 22-25 do not reach B1(1..6); LDF and LGF stay off
after an outbreak in a stand without the host; LREDIS is never set; INSCYC's fatal test is ISPOT > 40. TT's old source list named
tminit.f; the reference uses the TT version tminittt.f.

### Mountain pine beetle, POPDYN: repairs

Patch: [insects_mpb_popdyn.patch](patches/insects_mpb_popdyn.patch); upstream draft fvs-52.

| Place | Stock code | Repair |
|---|---|---|
| emerg.f:25, ptint.f:29 | C, OLD and OLDAX keep values between calls but are not saved | SAVE |
| mpbmod.f | the state of an epidemic that goes on in the next cycle (BY, P, TA, TM, FM1, PX, LGO, PASS1) is not saved; the sex ratio and spill surface are not set there; NEPIYR is not reset at the end, so a second epidemic starts with the old count | SAVE, set, reset |
| mpbmod.f | PIODEN divides by the live surface, which can be 0 | 0 then |
| mpgr.f | bark ratio of species 7 in every variant; trees without past growth divide by 0 | the lodgepole pine index; such trees are left out; ratio 0.9 when none is left |
| mpsdlp.f | dead lodgepole pine: species 7 in every variant | the lodgepole pine index |
| tafit.f | a fit with slope 0 divides by 0 | the first trial's value |
| garbel.f | as for DFTM | as for DFTM |

### Budworm, GENDEFOL and SETPRBIO: repairs

Patch: [insects_wsbwe.patch](patches/insects_wsbwe.patch); upstream draft fvs-53.

| Place | Stock code | Repair |
|---|---|---|
| bwewea.f, bwedie.f:98, bwep1.f, bwep3.f, txnote.f | GSET, SAVKIL and the report counters keep values between calls but are not saved | SAVE |
| bwesit.f:60 | SETPRBIO's proportions are read one place off, the last from a leftover value | index IFAGE+1 |
| bwein.f | FORMAT 1820 and 1822 lack a comma; TITLE counts its record in a real nobody reads; BWOUTPUT 3 does not switch its table on; a second WEATHER card opens a unit in use | commas; IRECNT; IDEFSP=1; CLOSE first |
| bwewea.f | at the end of a user's weather file, REWIND goes back to the header, which is then read as weather; RAIN is not set before the read | skip the 11 header records; RAIN=0 |
| bwewea.f, bwelit.f, bwedr.f, bwego.f, bwecup.f, bweob.f | defoliation rows for years before the inventory; IBUDYR passes 100; a weather year 0 is reported; an outbreak "starts" in year 0 | tests on the year; IBUDYR stays at 100 |
| bweest.f | after BWESIT starts over, ICUMYR is 0 and APRBYR(,,,0) is read outside the array; the establishment model can then see an outbreak | return |
| bweraws.f | a larval stage not reached within the year gives a day of 0 and loops outside the arrays | the stage ends on day 365 (our choice; the code gives no hint) |
| bwedam.f:135 | `DO 70 ITYPE=1,2` uses the stand's habitat type (PLOT.F77) as its counter: it is 3 after the first budworm year, and FFE's snag fall and fuel decay (fmr6sdcy.f, fmr6fall.f, fmcba.f) in BM, EC and SO read the wrong class | a local variable |
| bweint.f, bwep1.f, bwep3.f | the marks "first row printed" and the year of the tables 1 and 3 stay from stand to stand: a later stand lacks rows, or the headings come twice | set at each stand; headings once in a run |
| bwelit.f, bwedr.f, bwep1.f, bwekrd.f | dispersal without foliage unset; the overflow message goes to another table's file; DEFTOT is an integer; fields 8-12 of a card are read past an 80-character record | 0; unit 4; real; 130 characters |

Kept as in the Fortran: the whole-tree percentages of the DEFOL table are SUMEL2 and SUMSPR, which table 6 turns into percentages first when
both are on; WHOTM and RAINM are never set, so the rain and hot-fall columns of a user's file have no effect; a user's file starts at the year
after the inventory year; ISPRAY=1 prints no spray line in PARAMS; the station files (c:/fvsbin/*.DAT) are not distributed, so GENDEFOL
without a WEATHER card stops; WEATHER units 41-47 are those of the BWOUTPUT tables, which then go on in fort.4x.

In all three models a top-killed tree gets a negative crown ratio so that CROWN leaves it alone. The fire model took it for a crown of 1 per cent (fmkill.f:92-94); it uses the size of the ratio since 0.4.4
([fire_crown_ratio_sign.patch](patches/fire_crown_ratio_sign.patch)).

### What the comparison shows

Reference: the FVS programs of build_reference.sh (test/fixtures/insects_repaired) with static locals. Each case is one stand of the test
databases with one keyword block, as it stands and with NOTRIPLE, a 5-year first cycle, 5-year cycles throughout (beetles), THINBBA, or
SIMFIRE in cycles 1 and 3. Compared: every database table except FVS_Cases, the .sum file, and the main report and other text files line
by line, with version, date and time masked.

| Set | Cases | Variants | Differ |
|---|---|---|---|
| Tussock moth | 448 | BM EC EM IE SO TT UT | 1: one line of the main report |
| Mountain pine beetle, rate of loss and POPDYN | 514 | BM CI CR EC EM IE KT PN SO TT UT | 1: one line of the main report |
| Budworm, DEFOL, GENDEFOL and SETPRBIO | 279 | BM CI EC EM SO TT | 0 |
| The same blocks with a fire and the fuel, snag, burn and carbon reports | 155 | all of these | 1: the first case above again |
| Two stands in one run | 17 | BM EM IE SO TT | 0 |

The line that differs (em_3_dt4-fi, ec_2_db1) is the species composition of the accretion or mortality in the main report: FVS adds the
volumes in record order, FVSjl's report writer in species order, and two species with equal percentages change places. The insect
models are not involved. The unformatted file of POPDYN's plot points (unit 20) is compared byte for byte in the 9 of them that have one. 39 of the cases are goldens
(test/integration/test_insects_repaired.jl).

The same Fortran built with and without static locals gave the same tables in all 1241 cases of the first three sets, so no unset local
variable is left that these cases reach.

This shows that FVSjl does what the repaired Fortran does. It does not show that the predictions are right: nobody has compared these
three models, repaired, with field data here, and stock FVS cannot run them.

**Divergence from stock FVS:** a stock program answers DFTM with FVS11 and ignores MPB and WSBW blocks as described above; FVSjl runs the
repaired models in the variants of the table.

## fire/cfim (USECFIM, BC and ON): the keyword and the model stop live, and the ignition flag depends on the clock (FIXED: private oracle, 2026-12-27)

Patch: `docs/patches/livecrash_cfim.patch`. Private oracles `/workspace/.fvsup/tmp/cfim1225/bin/FVS{bc,on}_cfim`; the shared oracles are unchanged.
Port: `src/engine/fire/cfim.jl`. Tests: test/fixtures/cfim. Upstream draft fvs-38 (not posted).

| Site | What happens | Patch and FVSjl |
|---|---|---|
| metric/fire/base/fmin.f:2625 | the echo writes a REAL with I3: exit 2 at every USECFIM card, unless NOECHO is on | INT() |
| cfim.cpp `flameheight` | wind 0: division by 0 | flame height = flame length |
| cfim.cpp `derivs` | no fuel consumed, so no flame depth: 0/0 | no plume; the canopy does not ignite unless the flame reaches it |
| cfim.cpp `taur` | negative consumption (wet duff): `pow(<0,.25)` | 0 |
| cfim.cpp `maxflametemp` | 1-hr moisture 0: `pow(0,<0)` | 1 % |
| cfim.cpp `windprofile` | no trees: 0/0 | the open wind |
| cfim.cpp `fillconvect0` | column NPTS+1 of `convect` is searched but never set | the downwind edge, ambient |
| cfim.cpp `getrad` | seeds the VEGAS integral from the clock at every time step | seed -1 |

Only the ignition flag depends on the random numbers. In 328 distinct calls from the comparison runs, six seeds gave the same intensity, spread rate and
flame height and the same flag; the final particle temperature moved by up to 2.8 K. So the flag can change for a stand that ends that close to 600 K.
Three runs each of 32 cases on the unpatched FVSbc_up / FVSon_up (NOECHO, traps off) gave no table difference either.

The intensity was divided by MtoFT only and then used as Btu/ft/min, and the flame height was reported as flame length (repaired in 0.4.4, [bc_cfim_units.patch](patches/bc_cfim_units.patch)). Reproduced as they are: the plume path
length (`static x2`) grows over all calls of a run; FMPOFL uses FMBURN's ATEMP, not POTEMP; ON's CFIM COMMON starts at 0 and stays set for the next stands.
CFIMdebug.txt is written as FVS writes it (golden cfimdebug.save).

**Divergence from stock FVS:** the fixed seed, one of the 10000 that stock draws from, and defined results where stock stops.

## canada/fire/bc/fmsvol.f — FMSVL2 takes 8 arguments, its callers pass 10 (2026-12-27, repaired in 0.4.4)

In BC, LMERCHIN receives the argument meant for the crown ratio. FMSCUT gets merchantable volume where it asks for total (Biomass_Removed,
Total_Removed_Carbon too small); FMSALV passes 0 and gets total volume where it asks for merchantable (salvage products too large). FVSjl up to 0.4.2 did the same
(`_fmscut_total`, carbon.jl; `lmerch`, snag.jl). Patch: `docs/patches/fmsvl2_arguments.patch` (a full cut of 70 t/ha becomes 79). Tests: test/fixtures/cfim,
cases `bc_bare`, `bc_salvage`. Upstream draft fvs-39 (not posted).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: FVS_Carbon_Metric, FVS_Fuels_Metric, down wood and the fire results of a stand with cut or fire-killed trees (BC with the fire extension). Correction for FVS: [fmsvl2_arguments.patch](patches/fmsvl2_arguments.patch).

## metric/fire/vbase/fmpofl.f:324 — FVS_PotFire_Cond_Metric tests the moderate scenario's POTFMOIS for both rows (2026-12-27, repaired in 0.4.4)

The test has IDPL, left at 2 by the loop before, where fire/vbase/fmpofl.f has IDPM. Patch: `docs/patches/metric_fmpofl_cond_moisture.patch`.
Test: case `bc_pmsev`. Upstream draft fvs-40 (not posted).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the moisture columns of the severe row of FVS_PotFire_Cond_Metric with POTFMOIS (BC and ON). Correction for FVS: [metric_fmpofl_cond_moisture.patch](patches/metric_fmpofl_cond_moisture.patch).

## fire/base/fmfint.f:185 — FLAG(1) is that of the last fuel model (every variant; 2026-12-27, repaired in 0.4.4)

FLAG(1) = 1 (dead fuel too moist to spread flame) makes FMBURN skip mortality and consumption, but each fuel model clears it. So the last weighted model decides, however small its weight. FMDYN can leave a
model a weight near 1E-7 (SN, 1000-hour moisture 25 %); it is reported with weight 0 and still decided. The report shows flame length and scorch height of the models that burn, so there is a fire as soon as one
of them burns. Tests: cases `bc_lastmodel`, `cr_wet`, `cr_wetpm`, `sn_wet`, `sn_moist25` of test_fires.jl; `bc_0_2models` of test_whole_runs.jl.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: mortality and fuel consumption of fires with several fuel models of which at least one is too moist (all variants). Correction for FVS:
[fmfint_any_model_burns.patch](patches/fmfint_any_model_burns.patch).

## esuckr.f — a sucker keeps the merchantable heights of the record that had its slot (every variant; 2026-12-27, repaired in 0.4.4)

ESUCKR writes every volume of a new record but not HT2TD. VOLS zeroes the array each cycle, before the suckers are made, so this shows only when
ESUCKR fills the tree list and calls ESCPRS: the slots freed by that compression are used again. FVS_TreeList then lists Ht2TDCF up to
71 ft for suckers of 1.9 inches, until the next cycle. Volumes are not affected. FVSjl wrote 0. Patch (strp and estb; the other copies of esuckr.f
have the same lines): `docs/patches/esuckr_ht2td_unset.patch`. Test: case `ls_three` of test_fires.jl. Upstream draft fvs-47 (not posted).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the merchantable heights printed for sprouts in FVS_TreeList (all variants). Correction for FVS: [esuckr_ht2td_unset.patch](patches/esuckr_ht2td_unset.patch).

## Keyword readers of the extensions: what the comparison of the echoed options showed (2026-12-27, repaired in 0.4.4)

Every extension keyword was read by live FVS and by FVSjl with blank, normal and bad cards (test/unit/test_report_echo_extensions.jl; keyfiles from test/fixtures/mainout/echo_ext/gen.py).

Live stops:

- metric/fire/base/fmin.f:2551 (FORMAT 5410): a comma is missing after `F10.2`. FMORTMLT in BC and ON stops at the first card that is echoed.
- metric/clim/clin.f:435 (FORMAT 425): the same after `F6.2`. AUTOESTB with a date in the CLIMATE block stops BC. FVSjl writes the line as the format was meant. The number of trees is written as F8.2, because the corrected number per hectare (metric_autoestb_units.patch) does not fit in F6.2.
- rd/rdin.f:267: at the end of the file ERRGRO(.FALSE.,2) returns instead of ending the run, the return code is not tested, and the reader reads on for ever. A RDIN block
  without END hangs the program and fills the disk. The other readers return. FVSjl ends the run with FVS02.

- estb/estab.f:1484-1485 and strp/estab.f: a PLANT or NATURAL card whose PARMS expression gives a species number above MAXSP writes `IPLANT(species)` past its
  end. IE stops with species 100. FVSjl plants nothing for that card; see the section on estab.f:438 for species 0 and the correction.
- fire/base/fmcwd.f:117: `LOG(1-DKR)` with a decay rate of 1 or more. In SO, CA and OC a FUELMULT multiplier is applied without the cap of 1 of the other variants,
  so a large one (30 in the test) stops there. FVSjl moves all of the hard wood of that class to soft.

Live reads outside its tables: a SHRUBS card (covr/cvin.f:218, :232) takes any physiography and disturbance code, and cvscon.f:492 uses it as an index.
For a code outside the table FVSjl uses that of a blank field (lower slope, no disturbance). Correction for FVS:
[cvin_shrub_codes.patch](patches/cvin_shrub_codes.patch).

Live goes on, FVSjl up to 0.4.2 gave the same:

- econ/ecin.f:205: the durations on the supplemental record of a HRVVRCST go to `fixHrvDur(fixHrvCnt,·)`, the arrays of HRVFXCST; `varHrvDur` keeps its default.
- covr/cvin.f:301-335: SHRUBHT with four records and no -999 falls into the code of SHRUBPC, which reads the next four.
- econ/ecin.f: STOP inside the block reads the last card again before the end of the file is noticed.
- rd/rdin.f:1886 (RRCOMP out of bounds) and metric/newmist/misin.f:1435 (backward coefficients) print a number with an A edit: a few bytes of storage in the report.
- metric/newmist/misin.f:1384: DMBCA tests IPRMPT, which nothing sets, and files the activity of MISTHMOD: see [Faults that were listed as unclear](#faults-that-were-listed-as-unclear-all-variants-2027-01-01-repaired-in-044).

**Divergence from stock FVS:** the following results.

- FVSjl has the corrected result since 0.4.4. Changed: the duration in the echo of HRVVRCST and related cards (all variants, ECON). Correction for FVS: [ecin_hrvvrcst_durations.patch](patches/ecin_hrvvrcst_durations.patch).
- FVSjl has the corrected result since 0.4.4. Changed: the message for an RRCOMP value outside its limits (variants with the root disease model). Correction for FVS: [rdin_rrcomp_message.patch](patches/rdin_rrcomp_message.patch).

## fire/base/fmin.f:1730, :1829 — FUELMODL and DEFULMOD records (2026-12-27, repaired in 0.4.4)

- FUELMODL with an unreadable supplemental record jumps past `IRECNT = IRECNT + 1`, so the "RECORDS READ=" of later messages is one too low.
- DEFULMOD without a model number leaves IFMD unset and reads SURFVL and FMLOAD at that index. In the runs made it was 0: no fuel found, FVS04.

Both cards are dropped with FVS04 when the record cannot be read; the record is used up, even when it is the next keyword. FVSjl applied the FUELMODL card
and ignored bad DEFULMOD values. Patch: `docs/patches/fmin_defulmod_no_model.patch`. Tests: cases `ie_fuelmodl_*` and `ie_defulmod_*`. Upstream
draft fvs-48 (not posted).

**Divergence from stock FVS:** none, except that a DEFULMOD without a model number always gives FVS04.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the record count in messages after a FUELMODL record that cannot be read; a DEFULMOD without a model number always gives FVS04 (all variants with the fire extension). Correction for FVS: [fmin_defulmod_no_model.patch](patches/fmin_defulmod_no_model.patch).

## dbsqlite/dbsclsum.f — FVS_Climate stops at the first cycle without a viable species (every climate variant; 2026-12-27, repaired in 0.4.4)

When no species has enough viability or basal area, CLAUESTB calls DBSCLSUM with the species code `--` (clauestb.f:214). DBSCLSUM looks
the code up in the species list, finds nothing, and builds the INSERT from three local names that it never set. SQLite refuses the
statement and DBSCLSUM sets `ICLIM = 0`: the table gets no more rows for that stand, although later cycles may have viable species again.
The text report prints the `--` row and goes on.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: FVS_Climate, which has all cycles (variants with the climate extension). Correction for FVS: [dbsclsum_no_viable_species.patch](patches/dbsclsum_no_viable_species.patch).

## estb/estab.f:880-888 — the best-tree flags of planted trees are not cleared for each plot (IE, EM, KT, CI; 2026-12-27, repaired in 0.4.4)

`NOTE(99)` marks the best trees of a plot. Each plot clears the first `ITPP + NOFSPE` positions; planted trees sit at `ITPP + 1` and up.
With more PLANT and NATURAL cards in a cycle than the variant has species, the positions beyond keep the flag that an earlier plot set.
Those trees then have value class 1 instead of 2. It shows in the class digit of the species codes (`DF1`, `DF2`) in the stand table and the tree lists.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the tree value class of planted trees on stands with more plots, if a stand has more PLANT and NATURAL cards than the variant has species (IE, EM, KT, CI, AK). Correction for FVS: [estab_best_tree_flags.patch](patches/estab_best_tree_flags.patch).

## vbase/initre.f option 22 — ADDFILE: one level only, and a second read of the same file stops FVS (every variant; 2026-12-27, no patch)

`ICL1` holds the unit to go back to. An `ADDFILE` inside an added file overwrites it, so FVS never gets back to the keyword file and ends
with error FVS02. An `ADDFILE` of a unit that was already read to its end, without a `REWIND`, stops the program with a Fortran read error.

**Divergence from stock FVS:** FVSjl goes on in both cases. It returns from each file to the one that named it, so a run with files in files equals that of one file with all cards (test_addfile.jl), and it finds a file
that was read to its end empty.

## vbase/cuts.f:894, base/cutqfa.f:133 — THINQFA with an SDI target after another thinning of the cycle (every variant; repaired in 0.4.4)

THINQFA cuts to a number of trees, a basal area or an SDI (target types 1, 0 and 2). For an SDI two things depend on the thinnings before it.

1. `ICUT`, the cutting direction, is set at label 400, for THINSDI, THINCC, THINRDEN, THINRDSL and THINPT. THINQFA (label 350) jumps past it to label 425 and then tests
   `IF(ICUT.GT.0)CUTEFF = CUTEF1`. With an earlier directional thinning in the cycle ICUT is that direction; alone, it has no value at all. If it is positive, a diameter class is cut
   tree by tree; if not, every tree of the class loses the same share, which is what THINQFA does for its other targets and what `LSPECL=.TRUE.` at label 350 stands for (comment at :132).
   THINQFA has no field for a direction. Correction: `ICUT=0` at label 350.
2. CUTQFA computes the SDI per tree of a class as the SDI from SDICLS divided by the trees per acre from CLSSTK. CLSSTK counts the trees that the earlier cuts have left (WK4). SDICLS is
   called with IWHO=1 and sums the trees before the cuts (PROB). The four calls of SDICLS in cuts.f have IWHO=2, and so has the correction.

Measured in IE: THINSDI with a target of 9999, which cuts nothing, followed by THINQFA 2 with SDI 60 on grand fir. Live FVS removes 8390 cubic feet with direction 0 in the THINSDI card and 8363
with 1 or 2; corrected, 8390 in all cases. THINSDI to 150 from below and then THINQFA 2 with SDI 60: 8529 live, 8591 with the first correction, 8577 with both.
The same card twice in one cycle (test/fixtures/thinqfa_sdi, `ie_twice`, 60 SDI) removes 426 trees per acre without cutqfa_sdi_after_cuts.patch and 420 with it.
Patches: [cuts_thinqfa_icut_unset.patch](patches/cuts_thinqfa_icut_unset.patch), [cutqfa_sdi_after_cuts.patch](patches/cutqfa_sdi_after_cuts.patch). Upstream draft: fvs-60.
Tests: test_thinqfa_direction.jl (IE and NE, goldens of the repaired reference), test_thin_species.jl (ie_qfa_sdi, ie_sdi_then_qfa).

**Divergence from stock FVS:** the trees removed by a THINQFA with target type 2 when a THINSDI, THINCC, THINRDEN, THINRDSL or THINPT with a direction, or any thinning that cut trees, comes before it in
the same cycle; and one without an earlier thinning, where stock FVS uses what is in memory.

## base/evtact.f:43 — every ALSOTRY stops live (every variant; 2026-12-27, patch not applied to the shared oracles, ported)

ENTRY EVALSO shares label 5 with ENTRY EVTHEN, and that code tests LKECHO, which only EVTHEN has as an argument. Any ALSOTRY inside an IF block ends with a
segmentation fault. The live results in test/fixtures/kwgap/alsotry come from a private build with the argument added.
Patch: docs/patches/unapplied_evtact_alsotry_lkecho.patch.

**Divergence from stock FVS:** live crashes; FVSjl reads the card and goes on, as the patched build does.

## base/intree.f:186 — a TREEFMT with fewer fields than INTREE reads stops live (every variant; 2026-12-27, not patched: invalid input)

The record is read from a character variable. A format with fewer than 28 fields goes back to its start and asks for a second record, which does not exist:
"End of file", and the run is aborted.

**Divergence from stock FVS:** live stops; FVSjl takes the fields that are not in the format as blank.

## BC and ON keyword echo: SETPTHIN, SDIMAX, VOLUME (2026-12-27, repaired in 0.4.4)

- canada/bc/initre.f:4708, metric/vbase/initre.f:4798 (FORMAT 12812): a comma is missing after `I3`. SETPTHIN with the name of a point group stops BC and ON.
  The same fault in FORMAT 5410 and 425 is described above under "Keyword readers of the extensions".
- metric/vbase/initre.f:2970: ON echoes SDIMAX of a species group per acre (400 is printed as 162); the value used is right.
- canada/bc/initre.f:1876-1879: BC echoes "TOP DIAMETER CAN NOT BE MODIFIED" for a VOLUME card for all species, although the value is used.

Patch: docs/patches/unapplied_bc_on_keyword_echo.patch.

**Divergence from stock FVS:** FVSjl finishes the SETPTHIN run in which live stops. The other two lines are printed as live prints them.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the echo of SDIMAX and VOLUME in the main output file (BC and ON). Correction for FVS: [unapplied_bc_on_keyword_echo.patch](patches/unapplied_bc_on_keyword_echo.patch).

## metric/vdbsqlite/dbsstandin.f:658-668 — BC: PV_CODE goes to HABTYP ten characters long, HABTYP reads twenty (2026-12-27, not patched)

`KARD2` is CHARACTER*10 in DBSSTANDIN and CHARACTER*20 in canada/bc/habtyp.f:19. A PV_CODE of ten characters (`ESSFwc1/02`) is therefore followed by whatever
lies behind the variable, and the zone may then not be recognized. ECOREGION is not affected (KARD12 is long enough).

**Divergence from stock FVS:** FVSjl uses the ten characters of the column. The result of live depends on memory contents.

## metric/fire/vbase/fmpofl.f:667-674 — torching probability: the trees of the top height add up to more than their limit (BC, ON; 2026-12-27, repaired in 0.4.4)

FMPTRH averages the top height over the largest trees: 40 per acre in fire/base, 40.47 per acre (100 per hectare) in the metric copy. The metric copy cuts the last tree to `40.57-SSUM`, so the trees can add up to
40.57. The US copy has the same number in both places. The effect on PTORCH is about 0.01.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: torching probability (BC, ON). Correction for FVS: [metric_fmpofl_top_height.patch](patches/metric_fmpofl_top_height.patch).

## ls|sn|cs/cwcalc.f — an empty species slot is evaluated with whatever equation is left in memory (CS, LS, NE; 2026-12-27, not patched, ported)

CWEQ is a local variable without an initial value, and `SELECT CASE (NSP(ISPC,1)(1:2))` has no default. For a species number without a code (CS 14, 68, 78; LS 44;
NE 71; only a numeric species field on a PLANT or NATURAL card can choose one) the routine uses the equation of its previous call. In the CCF loop that is the
species before in the species order; the first tree of the crown width loop has none and gets the minimum width of 0.5 ft.
The DENSE after the growth routines (gradd.f:192), whose point CCF sets the crowns of new trees, has no equation either when such a slot comes first:
its trees add nothing there (case keys~cs_slot_bare).

**Divergence from stock FVS:** none for the builds compared; the result depends on the compiler.

## canada/bc/crown.f:580, :648-722 — crown coefficient of an earlier stand (BC; 2026-12-27, repaired in 0.4.4)

CRCONS sets CRLNCCF only for zones of BEC version 3. In a run with several stands, a version 2 stand that follows a version 3 stand uses the coefficient of
that stand when missing crown ratios are filled in, because label 58 recomputes XCRCON with it for all later trees of the species.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: crown ratios filled in for a stand with a version 2 BEC zone that follows a version 3 stand (BC, several stands in one run). Correction for FVS: [bc_crown_v2_lnccf.patch](patches/bc_crown_v2_lnccf.patch).

## base/intree.f:128 — a second TREEDATA card stops the run (all variants but OC and OP; 2026-12-27, patch not applied to the shared oracles)

IMAX, the upper limit on tree records, is a local variable set only on the first call for a stand (`IF (.NOT.MORDAT)`, line 89). A second TREEDATA card of the
same stand reads it unset; in the builds compared it holds a small number and the run stops with FVS13 "THE MAXIMUM NUMBER OF USEABLE TREE RECORDS HAVE BEEN
PROCESSED" after 60 records. The comment above line 82 says that a second read is meant to work. `SAVE IMAX` repairs it
(docs/patches/unapplied_intree_imax_save.patch; private build).

**Divergence from stock FVS:** FVSjl reads on, as the repaired build does (compared: a second card at the end of the file, and one after REWIND).

## base/ecvols.f:164 — the label of the CHEAPO file writes the management id over the stand id (every variant; 2026-12-28, repaired in 0.4.4)

`FORMAT('-999'/A26,T10,A4,2(1X,A))` goes back to column 10 after the 26 characters of the stand id, so of an id longer than 9 characters the rest is lost
under the management id, the variant and the revision. `1X` in place of `T10` repairs it (docs/patches/unapplied_ecvols_label.patch; private build of IE:
only the label lines change). gfortran writes a blank for the `1X` that follows the backward tab, also over characters already there.

The other rows of the file are written with `A26,1X,A4`, so the label has the same columns with `1X`.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the label line of the CHEAPO file (all variants). Correction for FVS: [unapplied_ecvols_label.patch](patches/unapplied_ecvols_label.patch).

## canada/on/regent.f:483 — the height calibration of a tree near its maximum height takes the growth of the tree before it (ON; 2026-12-28, repaired in 0.4.4)

HTCALC returns without setting HTG1 when the tree is less than 1 ft below the maximum height of its species. The projection section of REGENT tests this and
uses 0.1 ft (:207); the calibration section (:472-486) does not, and HTGR keeps the value of the record before, which can be of another species. Seen on a stand of
the tiered set with measured height growth: a balsam fir of 88.6 ft (maximum 84.0) enters with 8.14 ft in 10 years, that of a tree of 26.8 ft; the factor of the species is 4.561, with
docs/patches/unapplied_on_regent_calib_htmax.patch (private build) 5.909.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the height calibration of a species with a tree less than 1 ft below its maximum height (ON with measured height growth). Correction for FVS: [unapplied_on_regent_calib_htmax.patch](patches/unapplied_on_regent_calib_htmax.patch).

## estb/esnutr.f:186, 241, ak/esnutr.f:197, 252 — a disturbance in a year below 1000 is read as a cycle number (IE, EM, KT, CI, AK; 2026-12-28, patch not applied to the shared oracles)

A run without an inventory year starts in year 0. After a fire FMCONS schedules a TALLY with the year of the fire as its parameter, and ESNUTR takes a parameter from 1 to 999 for the number of a
cycle: `IDSDAT=IY(IDSDAT)`. With a fire in year 10 the disturbance year becomes that of cycle 10, the time since the disturbance is negative and the run stops at SQRT (estime.f:63). A fire in
year 0 schedules nothing (OPADD refuses a date of 0). docs/patches/unapplied_esnutr_years_below_1000.patch converts only when the run starts in 1000 or later.

A parameter from 41 to 999 is worse: IY has 41 entries, and the read goes on into the unit numbers and counters behind it in COMMON /CONTRL/. With a TALLY for year 50, or a fire there, live
prints `DISTURBANCE DATE=    18` (or 0) and cancels the tally (`CANNOT PREDICT REGENERATION TALLIES BEYOND 20 YEARS`), or stops at SQRT.

**Divergence from stock FVS:** FVSjl runs on with the year of the fire, as the repaired program does (private build of IE; a stand with SIMFIRE in cycle 2, every line of the .out and of the CHEAPO file). A parameter from 1 to 40 is a
cycle number where that cycle has begun, or the run starts in 1000 or later; any other is a year. Upstream draft: fvs-67.

## {v}/crown.f — CRNMULT stays on for the later stands of the run (all variants; 2026-12-28, repaired in 0.4.4)

CROWN keeps the multiplier, its two diameter limits and the dub flag of each species in local arrays with DATA values (`ie/crown.f:750-753`). They are saved, and no stand
sets them back, so a CRNMULT card also acts on every stand after it. The same happens to the later stands of a restart file, which GETSTD reads without INITRE (BM, two stands stopped in 2017:
merchantable volume of the second in 2035 is 5870 ft3 after the first one, 5860 alone and in a run without a stop). docs/patches/unapplied_crown_crnmult_new_stand.patch adds an entry that INITRE and GETSTD call for each stand; private builds
of IE, AK, NC and BC, three stands each: the later stands then equal a run without the first one.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: crown change of the stands after one with a CRNMULT card (all variants, several stands in one run). Correction for FVS: [unapplied_crown_crnmult_new_stand.patch](patches/unapplied_crown_crnmult_new_stand.patch).

## vbase/initre.f:2525, 2760 — CHEAPO and CALBSTAT on a unit that FVS reads from (2026-12-28, patch not applied to the shared oracles)

The unit is taken as given. On 15, the keyword file, the first line cuts the file off behind the current stand: the other stands are lost, the file is changed, and the run ends with FVS02. On 2 the same happens to
an open tree data file; when that was read to its end the WRITE stops the run. On 8, an unformatted scratch file, it always stops. docs/patches/unapplied_initre_cheapo_input_units.patch
refuses the three units with FVS04. A related loss: after `OUTPUT 1 40` in a stand, the text of a later stand on unit 17 goes to a file that FVS then deletes.

**Divergence from stock FVS:** in these cases FVSjl writes the text to `fort.<unit>`, leaves the input alone and goes on. The other units that FVS uses itself behave as in FVS: 3 and 4 share one file with the tree lists
and ECHOSUM, 17 is the regeneration report, which is copied into the main one, 2 without tree data is `fort.2` (test/fixtures/cheapo, `*_unit*`). In a landscape run without an OUTPUT card FVS deletes the text on unit 17 unread; `run_landscape` returns it in `units`.
Upstream draft: fvs-69.

## dfb/dfbsch.f:85-160 — RANSCHED without a waiting time and with a probability of 1 or more (2026-12-28, not patched)

`RANSCHED 0 1` schedules an outbreak for the same year over and over, until the activity table (4000 places) is full. Everything after it is refused with FVS10: a THINBBA card that follows is not
done, and with a card for every cycle OPEXPN reduces the run to 0 cycles.

**Divergence from stock FVS:** FVSjl schedules that outbreak once and does the cards after it. In a stand without such cards the predictions are those of FVS (EC, one stand of 6 cycles).


## ak/grinit.f, nc/grinit.f — CALBSTAT stays on for the later stands of the run (AK, NC; 2026-12-28, repaired in 0.4.4)

Every other variant's GRINIT sets `JOCALB = 0` for each stand. In these two the unit of the last CALBSTAT card stays, and each later stand writes its
calibration statistics there (docs/patches/unapplied_grinit_jocalb.patch; private builds of AK and NC, both compared).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the calibration table of the stands after one with CALBSTAT (AK and NC, several stands in one run). Correction for FVS: [unapplied_grinit_jocalb.patch](patches/unapplied_grinit_jocalb.patch).

Two more traits of these files, kept as they are: a stand with dead trees only calls DGDRIV twice (cratet.f), so its CALBSTAT heading appears
twice, and a stand without trees has the heading alone, without `CALBSTAT END`.

## dbsqlite/dbsinit.f:55-113 — CALBSTDB and ECONRPTS stay on for the later stands of the run (all variants; 2027-01-01, repaired in 0.4.4)

DBSINIT switches the output tables off for each new stand. Its heading lists every table with its switch, but of these switches `ICALIB` (`FVS_CalibStats`) and `IDBSECON` (`FVS_EconSummary`, `FVS_EconHarvestValue`) are not among
those that it sets to 0. A stand with calibration statistics or economics that comes after a stand with the card `CALBSTDB` or `ECONRPTS` therefore writes these tables too, without having the card. Seen in SN, two stands with `ECON`, the card `ECONRPTS` in the
first one only: three rows in `FVS_EconSummary` and two in `FVS_EconHarvestValue` for the second. Alone, the second stand writes none.

**Divergence from stock FVS:** in FVSjl the two cards are valid for their own stand, like the cards of all other tables. Correction for FVS: [dbsinit_calibration_economics.patch](patches/dbsinit_calibration_economics.patch).
Test: test_database_cards_per_stand.jl.

## The Parallel Processing Extension of 2014: faults found while porting it (2026-12-27)

PPE is not part of FVS any more, so nothing is reported upstream except as said below (`ppevmi.f`: draft fvs-74); the files are those of the parent of commit bc6e2377. "Reproduced"
means that FVSjl's `run_landscape` does the same as the old program. The reference program was built privately with three repairs, without which
the features could not be run at all; they are marked (repaired).

**Stops**

- `base/evtact.f` ENTRY EVALSO uses LKECHO, a dummy argument of ENTRY EVTHEN only: every ALSOTRY card ends with a segmentation fault
  (repaired). This one is in today's FVS too and has its own report (upstream draft fvs-61).
- `ppause.f` declares `INTS(NINTS)` and `REALS(NREALS)` smaller than what it writes: RESTORE after PAUSE always stops (repaired).
- `fire/fmpphv.f` was deleted before the rest of PPE, although HVPROJ calls it: MSPOLICY field 7 = 1 cannot be linked (repaired: the file is back).
- `bygrps.f` with BYMSPLB and SELMSPLB together never ends.
- `exbm.f` (programs without the beetle): BMPPIN writes to a unit that is not open, with a format that does not fit the list, and stops. FVSjl
  prints the message and goes on, with error 11.
- `ppin.f` WSBWALL (budworm for all stands, never available) switches the option template on and says only that the option is not available. If no
  template was stored, the next stand reads record 0 of the work file and the program stops. FVSjl then has no template.
- `wwpb/bmppin.f` SPRAY tests the stand list of the option before it: it ends after one line if that list ended with -999, and otherwise reads the
  rest of the file as stand names. The first is reproduced; FVSjl does the second too, and ends at the end of the file.
- `wwpb/bmsetp.f`: PBSPEC is never given a default (0 without BMPARM), and PBSPEC = 4 reads past arrays of three.

**Wrong numbers or text (reproduced)**

- `evtact.f:109-136`: the weight of an alternative (IEVACT(,6)) is set only when the card has one, so a stand can use the weight of the stand before.
  *Not* reproduced: FVSjl uses the weight that the card gives. Patch: [`patches/evtact_branch_weight.patch`](patches/evtact_branch_weight.patch).
  **Divergence from stock FVS:** landscape runs with ALSOTRY where a card without a weight follows a stand with one; no other run was found to change.
- `hvinit.f` clears TRGSTS(8), MSPOLICY field 3 sets TRGSTS(9).
- `hvproj.f`/`fmpphv.f`: NYRS is never set in the trial, so from the second cycle each trial year decays the fuels by the length of the cycle before,
  and FMCADD divides by it. FMSDIT does not run before CUTS in the trial, so the crowns of the cut trees are those of the cycle before (0 in the
  first). The potential fire kill (POKILL, POVOLK) is that of whichever stand ran FMPOFL last.
- `bygrps.f`: the last stand of a list always joins the group in front of it.
- `getprt.f` reads the species codes 4 bytes instead of 12 and puts the labels 8 columns too early; `rptwtr.f` prints the density index of an
  earlier stand.
- `hvlbwt.f` loses the policy label that does not fit on a line. `hvreps.f` and `lbrnls.f` cut label lists at 100 characters.
- `ppldx.f`: the bounds of the policy variables are off by one for two of the tables, and its metric conversions cannot be reached.
- `ppevmi.f`: error 4 prints a node that was never set. `mstrpt`'s message for COPYSUM prints the unit of the composite tables.
- `gpload.f` writes IPMODE(0) and IPMODE(10000) for "unknown stand" and "all stands". FVSjl ignores both.
- `ldmgmtid`: the 8 characters of a management id are compared through a 26 character dummy, so columns 9 to 26 of the card count.
- `ppso/ppregt.f`: the bounds are put on PCTRED, not on the variable of the polynomial. `ppni/ppregt.f` returns 1 where the caller adds the result.
- The interaction note prints the mode of the last stand of phase 1 for all stands of phase 2.
- `ppevmi.f`: the parts of a stand that an event splits are made one after another from a template (`mstrpt.f`, `mstrgt.f`). MSTRGT brings back the list of activities, but not
  IMGPTS, the pointers that say which places of the sorted list belong to which cycle (`opcycl.f`). The part without a treatment, and a part whose activity group is empty, keep the
  pointers of the part before, whose list was longer. They find their activities too far on in the list: too early, not at all, or twice (found through a TREELIST of 2020 marked
  as done in 2019). ISEQDN, the running number of what is scheduled or done, is not in the template either, which changes only the order of lines in the activity summary. Past the end of the list OPCSET reads places that an earlier stand left there. The storage is always set and the result is the same in every run.
  A private build with `CALL OPCYCL (NCYC,IY)` after both calls of MSTRGT (docs/patches/unapplied_ppevmi_option_pointers.patch) did every activity in its own cycle in the three
  key files tried with it. In FVSjl: `src/engine/ppe_dates.jl`.
- COMPUTE variables and random numbers run on from one alternative of a stand to the next. A stand that is split goes through the start of GRINCR a
  second time, so RDMN2, RDTRP and FMSDIT are applied twice in that cycle.
- `wwpb/bmout.f`: REMBKP is in no common block (always 0); BKPOUT takes the step of the first stand's request; ACRES in the MAINOUT table is an unset
  local unless BMTOTALS is on (FVSjl prints the area of the stand).
- `wwpb/bmblkdcr.f` has 24 values for 38 species, and in `bmblkdca.f`, `bmblkdso.f` and `bmblkdwc.f` a comma is missing between two lines
  of HSPEC, so they do not compile. FVSjl gives species past the list class 2.
- `ecnput.f`/`ecnget.f` save ECON's cards by stand (COMMON of ECNCOM.F77), but not its state (COMMON /ECONSAVE/ of ECNCOMSAVES.F77: undiscCost, costDisc, costUndisc, revDisc, revUndisc,
  the SEV lists, pretendStartYear, pretendEndYear, isPretendActive). With ECON in a landscape run the totals of all stands run together, and a PRETEND in one stand keeps
  the cuts of the stands after it from being made. **Divergence from stock FVS:** in FVSjl each stand has its own state, as in a run of that stand alone
  (test_ppe_landscape_runs: s18). No patch, as PPE is no longer in the tree. Upstream draft: fvs-75.
- CLPUT and CLGET (`clputget.f`) would save the climate model's state by stand, but nothing calls them. All stands use the state read or set last; the climate model runs for none when the last
  stand read has no CLIMATE cards. **Divergence from stock FVS:** each stand has its own state in FVSjl, as in a run of that stand alone (stand A of s20: same report as today's FVS).
  Upstream draft: fvs-75.
- `ppevmi.f`/`gpclos.f`/`evmon.f`: EVMON takes MAELNK(2,INOCC) and GPCLOS tests MIACT(1,MIMGL) with a stale index; without effect in the cases run.

**Divergence from stock FVS:** the points above where FVSjl is said to differ (exbm.f, WSBWALL without a template, PBSPEC, the weight expression,
the two marks 0 and 10000, the area in MAINOUT, the class of CR's later species), the numbers past the end of a
part's list of activities that belong to no activity of this stand (`ppevmi.f`: FVSjl leaves them out, FVS takes the date and code that an earlier stand left there), and the three repairs. With PBSPEC = 4 the dispersal is called off with a message.

## vbase/prtrls.f, metric/vbase/prtrls.f, vbase/fvsstd.f — TREELIST and FVSSTAND with 10,000 trees per acre (2026-12-28, patch not applied to the shared oracles)

FORMAT 20 of prtrls.f (section "vbase/prtrls.f FORMAT 20" above) also serves the dead trees of the inventory: there it stops every variant, BC and ON included (prtrls.f:490,
metric/vbase/prtrls.f:568). FVSSTAND has the fault the other way round: the live-tree WRITE for such a record (fvsstd.f:304-310) lists four volumes for a format with three, and the run stops.
docs/patches/unapplied_tree_lists_format20.patch corrects all of it; private builds of SN, IE and ON with it.
A live ON record is written with FORMAT 21 whatever its density (metric/vbase/prtrls.f:396), so 10,000 or more per hectare gives asterisks; that is kept.

**Divergence from stock FVS:** FVSjl writes these records as the repaired programs do (compared: six key files over the three variants). Upstream draft: fvs-70.

## cr/htgf.f:194-226 — the GROWTH card's height type is overwritten (CR; 2026-12-28, repaired in 0.4.4)

HTGF passes IHTG of COMMON /CONTRL/ to GEMHT for its flag "direct estimate". From the first cycle on, IHTG is the flag of the last tree HTGF treated, and FVSSTAND chooses the earlier height it
prints by it. FVSjl up to 0.4.2 did the same (centralrockies/height_growth.jl). Repair: docs/patches/unapplied_cr_htgf_ihtg.patch; upstream draft: fvs-71.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the earlier heights in the FVSSTAND file; growth does not change (CR with a GROWTH card). Correction for FVS: [unapplied_cr_htgf_ihtg.patch](patches/unapplied_cr_htgf_ihtg.patch).

## base/filopn.f openIfClosed — two units on one .trl or .sng file (all variants; 2026-12-28, patch not applied to the shared oracles)

When TREELIST, CUTLIST or ATRTLIST cards name two units that are not connected, openIfClosed connects `<keyword file>.trl` to both. Each unit has its own buffer and position (gfortran), so they
write over each other: three TREELIST cards for units 3, 51 and 52 gave 258 of 510 lines. Which part survives depends on the size of the buffer of the Fortran library.
Unit numbers that FVS uses itself give other surprises: with 15 the list is written into the keyword file, with 8 the run stops (a scratch file), with 4 the summary of ECHOSUM lands at the
end of the `.trl` file.

Could the lists be meant for a file per unit? No: the name has nothing of the unit in it (keyword file and suffix, base/filopn.f:291-297), and the file is opened with `POSITION='append'`, so that a list goes behind what is there.

Measured in BC (BC-51-10, two TREELIST cards for units 0 and 2): 28 lists in the file, 56 with the correction, and then the file is equal to that of FVSjl.

**Divergence from stock FVS:** in FVSjl the file has all lists, in the order they were written. Corrections for FVS: [unapplied_openifclosed_connected_file.patch](patches/unapplied_openifclosed_connected_file.patch) for base/filopn.f and
[metric_openifclosed_connected_file.patch](patches/metric_openifclosed_connected_file.patch) for metric/base/filopn.f, the copy of BC and ON (compared: IE with three and with six units, BC with two). A list for unit 4, 8 or 15 goes to the `.trl` file, alone. Upstream draft: fvs-72.

## metric/vbase/fvsstd.f:391 — a field that the FVSSTAND card does not have (BC, ON; 2026-12-30)

For the dead trees of the inventory, FVSSTD prints the diameter growth WORK1 (0 for them) if TEM(6) is 0, else DG as it was read. TEM is a local array, OPGET fills the two fields of the card, and nothing sets TEM(6).
vbase/fvsstd.f, the version of all other variants, sets the array to 0 first (:73-75). The metric version prints what the memory held: the shared programs of BC give 0.00, the same sources compiled with other
corrections gave the measured growth (test/fixtures/tree_lists, bc_ddg7: tree 153, 0.00 and 1.40).

**Divergence from stock FVS:** none. FVSjl prints 0.00, as the other variants do. Correction for FVS: [metric_fvsstd_tem.patch](patches/metric_fvsstd_tem.patch).

## vbase/fvsstd.f:180-192 — SITEAR(0) and FIAJSP(0) in a KT stand without trees (2026-12-28, repaired in 0.4.4)

KT sets no default site species; MBACAL (base/mbacal.f) takes the species with the most basal area once there are trees. FVSSTAND in a stand that never had any prints element 0 of the two arrays:
SDIMAX (555) and ECOREG, the variables before them in COMMON. FVSjl prints the same (case kt_bare). For the same reason the Event Monitor's SITE is 0 in KT without a site species, also when
`SITECODE ALL` gave a site index, until a SETSITE; ported too (case kt_site). Repair of the header: docs/patches/unapplied_fvsstand_no_site_species.patch; upstream draft: fvs-73.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: two fields in the head of the FVSSTAND file of a stand without trees (KT). Correction for FVS: [unapplied_fvsstand_no_site_species.patch](patches/unapplied_fvsstand_no_site_species.patch).

## base/apisubs.f:127-128, 322-323, 506, 1334-1335, 1684-1685 — the API writes into the caller's strings (all variants; 2026-12-28, patch not applied to the shared oracles)

fvsTreeAttr, fvsSpeciesAttr, fvsSVSObjData and fvsFFEAttrs pad the caller's name to 10 characters and the action to 4 in place (fvsEvmonAttr the action only). Shorter strings are written past their
end, and a C program that passes string literals stops with a segmentation fault. Repair: docs/patches/unapplied_apisubs_names.patch (built and run for IE).

**Divergence from stock FVS:** FVSjl's library leaves the caller's strings alone. Upstream draft: fvs-80.

## base/apisubs.f — small faults of the attribute functions (all variants; 2026-12-28, repaired in 0.4.4)

- "agmd" has RFOLCRB's number, 237 instead of 238 (:693-696), so AGMD cannot be read or set.
- "plotsize" and "bapctile" are stored through INT(): a plot size below 1 becomes 0.
- A "set" that fvsTreeAttr refuses (codes 1, 2, 3) sets the caller's array to 0.
- fvsAddTrees leaves KUTKOD, PLTSIZ, LBIRTH, HT2TD and PSCFV of the new records as an earlier record in that place left them.
- fvsSummary returns rows of cycles that have not run; in a later stand of the run they are those of the stand before.

FVSjl up to 0.4.2 did the same. Repair of the first three, KUTKOD and PLTSIZ: docs/patches/unapplied_apisubs_small_faults.patch; upstream draft: fvs-81.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the attributes agmd, plotsize and bapctile, and plot size and cutting code of trees added through the interface (library interface, all variants). Correction for FVS: [unapplied_apisubs_small_faults.patch](patches/unapplied_apisubs_small_faults.patch).

## vbase/cuts.f:314, 649, 1201 — the cut code -1 of fvsCutNow stays on for the next thinning (all variants; 2026-12-28, repaired in 0.4.4)

A THINPRSC with the cut code -1 (rFVS's fvsCutNow) takes from each record the share in WK6. KUTNOW is set to 0 only at the start of CUTS, and the amount
cut is WK4\*WK2 for every method while it is -1. A thinning of another kind that follows in the same cycle therefore uses its sorting priority as the share: a thinning
from below, whose priorities are negative, cuts nothing and is cancelled. IE, 2000: THINBTA to 200 trees removes 259 trees per acre, after a fvsCutNow none.
FVSjl up to 0.4.2 did the same (`_cut_share`; test_api.jl, cut_then). Upstream draft: fvs-83.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: the thinning that follows a THINPRSC with cut code -1 (all variants). Correction for FVS: [cuts_cut_code_reset.patch](patches/cuts_cut_code_reset.patch).

In a keyword file, without a calling program, the code -1 has no meaning: WK6 is a work array and holds what the last pass left there, so FVS cuts by
numbers that belong to something else. IE stand 177571935020004, `THINPRSC 2 1.0 -1`: FVS removes 150 trees per acre.
**Divergence from stock FVS:** FVSjl selects no tree with the code -1 unless fvsCutNow has set the shares, and the keyword is listed as deleted or canceled.

## pg/putstd.f, getstd.f — a stop with a restart file loses part of the stand (all variants; 2026-12-28, two parts patched)

`--stoppoint=code,year,file` stores COMMON with PUTSTD and `--restart=file` reads it with GETSTD. Compared with the same run without a stop (FVS{ie,sn,cs,bc}_up):

- **Stump sprouts.** COMMON /ESHOOT/, the list of cut stumps for ESUCKR, is not stored. A stop at point 6 in a cycle with a cut loses them: an SN stand with a THINBTA has 138 trees per acre in 2017
  instead of 642.
- **Dead trees of the inventory.** They are at the end of the tree arrays (IREC2 to MAXTRE), and only the first ITRN records are stored. A restart from stop point 7 then
  calibrates with empty records: other growth in SN (snt01) and CS (cst01), SIGFPE at ie/dubscr.f:93 in IE (iet01).
- **Reports kept on the scratch file of GENRPT.** GETSTD restores the number of reports, but not the lines written before the stop: the tables of the Fire and Fuels Extension, dwarf mistletoe and
  so on begin with the year of the restart or are missing.
- **Regeneration reports.** They are on one scratch file, stand_RegenRpt.txt, for all stands of the first run. The restarted run prints the ones of all stored stands under the first of them.
- **HT2TD.** The heights to the top diameters come from the stand that was in memory before: Ht2TDCF and Ht2TDBF of FVS_TreeList, FVS_CutList and FVS_ATRTList are wrong for the first cycle.
- **The ecological unit in SN.** PCOM is a character variable that neither PUTSTD nor CHPUT stores; the restarted run goes on with blanks. HTCALC (sn/htcalc.f:150) then takes the height curve for
  yellow poplar outside the mountains, and FMCBA (fire/sn/fmcba.f:122-160) other live fuels. MEASURED FVSsn_up, stand 157577477010854 with yellow poplar in M221Aa, stopped at point 1 in 1977: in 1997
  the top height is 82 instead of 85 feet, with 17,368 instead of 18,119 board feet per acre. Live herbs and shrubs of the fuel reports are 0.01 and 0.03 instead of 0.00 and 1.12 tons per acre (snt01, 2008).
- **SVS without FFE.** SVSNAGE calls FMSFALL, FMSNGHT and FMSNGDK for the snags (base/svsnage.f:185-399). Their parameters and NYRS are stored only when FFE is active (pg/putstd.f:868), so they are 0
  after a restart: SIGFPE at fmsfall.f:138 in some stands of CS, EM, IE, OC, SO and WS; in others the snags are soft at once, lose no height and do not fall.
- **The species with the most basal area in ON.** IBASP (VARCOM.F77) is not stored, so that it is 0 after a restart. MORTS takes this for a change of the main species (canada/on/morts.f:288-292) and computes the line of the density mortality anew from the stand of the restart. MEASURED FVSon, stand
  156717294010661, stopped at point 1 in 2014: 4,005 instead of 3,943 trees per hectare in 2024, 3,704 instead of 3,649 in 2044 (2027-01-01).
- **CHEAPO and CALBSTAT.** LECON is stored (pg/putstd.f:388), but not the unit JOSUME, nor JOCALB: the restarted run writes the CHEAPO records to unit 13 whatever the card said, and the calibration
  statistics to none.
- The files of OPEN cards are not opened again, and an ECHOSUM file that a stand without a stop has written is replaced by the restarted run.

Patches: [restart_snag_parameters.patch](patches/restart_snag_parameters.patch) (SVS without FFE) and [restart_dead_trees.patch](patches/restart_dead_trees.patch) (dead trees of the inventory: after a restart from stop point 7 they are not counted, as their records are
not stored). The other parts have no patch.

Found while FVS's file was being translated (see [RESTART_FILES.md](guide/RESTART_FILES.md)). Read in the source, and seen in runs only where it says so:

- **Summary rows.** IOSUM has 22 values for a cycle, but PUTSTD and GETSTD see it as ROSUM(20,MAXCY1) (pg/putstd.f:734, getstd.f:722): the last rows are cut short, from about cycle 11 on.
- **CRNMULT.** Its multipliers and DBH limits are local variables of CROWN, so a card used before the stop has no effect after it. FVSjl takes them from the card, which is in the file (0.4.4); a card with the dub flag has done its work in the inventory.
- **Values that are not stored:** the site variables of PRMFROST in AK (LPERM and the others), the BUDWORM years of the regeneration model (IBWHST, NBWHST), LBIRTH and DAMSEV of the trees, ASTPAR and
  ASBAR of the sprouts, GMULT_C and REIN_C in BC, and the change in diseased area that RDPR prints first (LYAREA).
- **The insect models.** Nothing of them is stored; the restarted run goes on without them and says nothing.
- **The fire model** stores whole arrays, but the places above ITRN hold what the stand in memory before has left.
- **Restarts that stop (seen):** FVSne from its own file at stop points 4, 5 and 6 and FVSak at 4 and 6, both SIGFPE; FVSie and FVStt with some stands of the root disease model.
- **A restart in the first cycle:** see the section on base/grincr.f:63.
- **Stop point 7 with dead trees in the inventory (seen):** those trees are not stored. In most variants the restart stops with SIGFPE; in CS, LS, NE, KT and ON it goes on with trees of species 0 and
  reads and writes outside its arrays.

- **Trees per acre by plot in AK.** PTPAA (common PDEN, base/dense.f:143, :215) is not stored, and ESTAB uses it for the new trees of each plot (ak/estab.f:823). Seen: 431 instead of 44 trees after a
  stop at point 6.
- **Dwarf mistletoe tables.** MISPRT asks GETLUN for its unit only when it writes the headings (mistoe/misprt.f:675-682). After a restart the headings are done and unit 93 is not open: the rows go to a file
  fort.93 until another report opens the scratch file.
- **Competition of the planted trees in NE.** EBAU, the basal area by diameter class (common TWIGCOM), is not stored. BADIST fills it (ne/badist.f:36-52) when DGF runs, so after a stop at point 5 or 6
  it is 0 for the trees established in that cycle, and BALMOD returns 1, no competition (ne/balmod.f:45-46). Seen: 6.60 instead of 3.54 feet of height growth for a tree planted in 2005; 186 instead of
  183 square feet of basal area in 2015, 5529 instead of 5563 cubic feet in 2025.
- **Root disease in BC (seen, cause not found).** The file holds the right values, but the restarted run shrinks the disease centre (radius 328.06 to 318.06 feet; without a stop it stays), and then
  stops with SIGFPE at rd/rdarea.f:133 or, in another stand, had not ended after 60 seconds.
- **Stumps of the cut in the cycle of the stop (seen).** PUTSTD stores the number of stumps (ITRNRM, pg/putstd.f:207) and not the stumps: ISHOOT, DSTUMP, PRBREM and JSHAGE are in neither pg/putstd.f nor pg/getstd.f. After a stop at point 5 or 6 the trees cut
  in that cycle have no sprouts. Seen in IE, stand 684771295126144, cottonwoods cut in 2028: 18 sprouts per acre in 2033 without a stop, none after the restart. FVSjl does the same when it reads such a file.
- **More restarts that stop (seen).** ESUCKR divides by ASTPAR, the aspen stems cut, which ESTUMP adds up and PUTSTD does not store: AK, EM, ON, IE and BC after a cut of aspen
  (vestb/essprt.f:268, ENTRY ASSPTN; the esuckr.f of CA, CI, CR, TT, UT and WC divide in the same way). And at stop point 6 with no living
  trees left, WC in vwc/morts.f:463, which divides by TA = 0.
- **The leftovers above ITRN.** OLDCRW, the crowns of the year before, and the tree arrays are stored for ITRN records only (pg/fmppput.f:250). Without a stop the trees that ESTAB plants after a cut take
  over what the cut trees left there; after a restart they start with 0. Seen in IE: live wood below 3 inches 0.03203 instead of 0.03206 tons per acre.
- **COVER after stop point 6.** See the section "base/gradd.f:216 — the canopy cover table after stop point 6" below.
- **Root disease of the stand before (seen).** RDATV (rd/rdatv.f) answers RRTINV .OR. RRMAN. For a stand without RDIN that is false, so putstd.f:416 and 853 store nothing of the root disease model for it, and
  getstd.f:841 reads nothing and clears nothing. After a restart such a stand goes on with the disease of the stand before it in the run: a third stand without RDIN, stopped at point 5 in 2022, has no
  rows in FVS_RD_Sum in the ordinary run and four (2032 to 2062) after the restart, and its trees grow differently. FVSjl goes on without the disease.
- **A rejected IF (seen).** EVIF sets IEVNTS(IEVT,1)=ICOD (evif.f:65) before EVCOMP compiles the expression. When EVCOMP rejects it (FVS12) the codes stay behind ICOD, and putstd.f:306 stores IEVCOD only up to ICOD-1.
  After a restart the code of the event is 0, and every cycle gives FVS21 and exit status 20, which the ordinary run does not. A check that skips events whose IF was rejected would end both this and base/evif.f:65.
- **Splitting of tree records after stop points 1 to 4 (seen).** At its top GRINCR sets LTRIP, whether each tree record is split into three, by MAXTRE/3 = 1000 records (base/grincr.f:77), and only
  then branches on the restart code. When a stopped run goes on, line 77 is done again, with the trees there are by then. (1) After stop points 3 and 4 the thinning of the cycle is over: a stand that had too many
  records before it is split after the restart, and not in the run without a stop (seen: EM, stop point 4 in 2030). FVSjl does as FVS when it reads such a file. (2) RDTRP lowers the limit to IRRTRE/3 = 500 for a
  stand with root disease (grincr.f:226, rd/rdtrp.f), because that model's arrays have 1500 places (rd/RDPARM.F77:14), and the branch passes over it. More than 500 records then become more than 1500. In
  COMMON /RDADD/ the variable PINT follows OAKL(3,IRRTRE); FVStt_up stops with SIGFPE at rd/rdinsd.f:270, the division FINT/PINT (seen: `rd_spore_rdrate/tt_borate`, stop point 3 in 2020; without the stop
  it runs through). That OAKL is written past its end follows from the order in memory and the number of records; the write itself was not watched. FVSjl keeps the limit of 500.
  LTRIP is stored (pg/putstd.f:403) and read again, but line 77 overwrites it. Leaving it alone when the restart code is 1 to 4 would mend both.
- **The FVSSTAND file.** FSTOPEN, the file is open, is stored (pg/putstd.f:415), but the restarted run has no such file open: FVSSTD does not open it (vbase/fvsstd.f:117-125) and its records go to
  fort.27 instead of <key>.fst.

**Divergence from stock FVS:** FVSjl stores the whole state, so the stopped and the restarted run together give what the run without a stop gives (test_cmdline.jl). Like FVS it leaves out
the table of the example trees. The file has its own format. FVSjl also reads the files of the Fortran FVS, and writes them with `--stopformat=fvs`; what those cannot hold is lost there too (docs/guide/RESTART_FILES.md). Upstream draft: fvs-78.

## metric/dbsqlite/dbsmis.f:450-454 — FVS_DM_Stnd_Sum_Metric holds only the first year (BC, ON; repaired in 0.4.4)

The metric DBSMIS2 ends with `Commit;`, but the `Begin;` that its twin dbsqlite/dbsmis.f has is missing. Without a transaction SQLite refuses the Commit, the routine takes that for a failed write and sets
IDM2 = 0, and no later year is written. The first row is there, since SQLite stores a single INSERT by itself. MEASURED FVSbc_up: one row for each stand of the tiered mistletoe cases, whatever the number of cycles.
**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: FVS_DM_Stnd_Sum_Metric, which has all cycles (BC and ON). Correction for FVS: [metric_dbsmis_begin.patch](patches/metric_dbsmis_begin.patch).

## base/cmdline.f, filopn.f, main.f90 — the command line (all variants; 2026-12-28, repaired in 0.4.4)

- `--keywordfile= name`, with a blank after `=`, never ends: when no further "--" is found, `i = index(cmdLcopy(i:),"--")+i-1` goes back one character, and the same "=" is found again.
  **Divergence:** FVSjl leaves the loop and asks for the file name.
- The exit status is 0 when the keyword file or the restart file cannot be opened: fvsRtnCode is 1, but main.f90 looks only at ICCODE. Ported.
- The keyword file's name is cut at the first ".k" anywhere in it: `my.kit/s.key` gives my.out, my.sum and so on in the folder above, and the trees are looked for in my.tre. Ported.
- A name without ".k" loses its last character in openIfClosed (base/filopn.f:296), INTREE (base/intree.f:170) and SUMOUT (vbase/sumout.f:102), and in the metric copies (`keywrdfn(:I-1)` with I = its length): `plain` gives plain.out, but plai.trl and plai.sum, and plai.tre is read, so a run with plain.tre has no trees. Repaired in 0.4.4.
- `--stoppoint=2` or `--stoppoint=2,20x` ends with a Fortran run-time error, exit status 2. FVSjl gives a message and the same status.
- The heading before the questions for the file names prints two zero bytes for the variant, because VARACD is not set before GRINIT (IE, BC, CR; ON prints it). **Divergence:** FVSjl prints the variant.
- fvsRestart returns without setting its argument when the return code is not 0; FVS looks at the return code first, so nothing follows from it.

Upstream draft: fvs-79.

**Divergence from stock FVS (0.4.4):** FVSjl has the corrected result since 0.4.4. Changed: names of output files and of the tree data file that is read, if the keyword file is given without its extension (all variants). Correction for FVS: [filopn_name_without_extension.patch](patches/filopn_name_without_extension.patch).

## Undefined memory in the stand pictures and the landscape beetle model (all variants with SVS; PPE 2014; 2026-12-28, patches for the first and for svsnad.f)

FVS reads a value that nothing has set, or writes outside an array. What happens then depends on the build. FVSjl used to stop there; it now goes on with
the value given here. Only SVIMAGES 1 was seen to stop FVS; the others were found by reading.

| Where | What FVS does | FVSjl |
|---|---|---|
| fire/base/fmsvout.f:319, :335 | `SVIMAGES 1`: divides by NFMSVPX-1 = 0, SIGFPE (MEASURED, FVSkt_up) | One picture, "After the fire (01/01)". Patch docs/patches/fvs-90-fire-pictures-svimages-1.patch, golden kt/simfire_1 |
| base/svsnad.f:503-532 | More dead trees than the 1000 places: when NDEAD is more than the snags found in the list, INDEX is sorted and read past the entries set | Only the entries set |
| base/svsnad.f:624 | IBACK of a snag that has no object | No object is removed |
| base/svsnad.f:405, :635 | The mortality code of the *next* tree is used; for the last one ISNADD(0) | For the last one, its own code |
| base/svestb.f:339, svrmov.f | SVOBOL has no branch for objects other than trees and snags and leaves KODE unset | No overlap |
| fire/base/fmsvtree.f | An object outside the plot takes FMY2(II) past the COMMON | The nearest part of the fire line |
| base/svcwd.f | CWDPIL(IS2F) of an object without a piece | Not counted |
| wwpb/bmsalv.f:78, :139 | SALVAGE whose smallest dead-wood class no live size class has: MINLIV stays -1, PBKILL(ISTD,-1) | From the first live class within the card's range |
| wwpb/bmfmrt.f:203 | IQPTYP 0 (no host type in the stand): SDWP(ISTD,0,..) | Type 1, as bmcwin.f does |
| wwpb/bmppin.f:479-484, :447, :733 | BMPARM with a tree species that does not exist, BMHIST and REPRODN with a beetle type above 3 | The value is ignored; REPRODN takes the nearest type, as ATTRACT does |
| wwpb: BMPARM type 4, "both" | Read as an index into arrays of three beetle types. Only bmsdit.f, bmkill.f and bmslsh.f know a type 4: hosts of type 1 or of type 2, the smaller ISCMIN | One population with those hosts and that size class; the mean of the two types for the other parameters (equal unless cards change them) |

Patches for base/svsnad.f: [livecrash_svsnad_snag_index.patch](patches/livecrash_svsnad_snag_index.patch) (:503-532) and [svsnad_iback.patch](patches/svsnad_iback.patch) (:624).

**Divergence from stock FVS:** as in the table; everything FVS defines is unchanged. Tests: test_undefined_memory.jl, test_svs_engine.jl (kt/simfire_1),
test_ppe_beetle_runs.jl. Upstream drafts: fvs-90 (SVIMAGES), fvs-91 (SVS), fvs-93 (beetles).

## Four more places that use a variable nothing has set (found by the DEBUG and FIXMORT/CRNMULT runs, 2026-12-28; CRNMULT in ON patched)

| Where | What happens (MEASURED, FVS<v>_up) | FVSjl |
|---|---|---|
| canada/on/crown.f:113-150, CRNMULT | ISPCC, the species of the card, is never set; ls/crown.f:119 and the crown.f of every other variant have `ISPCC=INT(PRM(1))`. ON ignores the card at the start and stops with SIGSEGV in cycle 2 | Applies the card as LS does. Correction for FVS: [livecrash_on_crown_crnmult_species.patch](patches/livecrash_on_crown_crnmult_species.patch) |
| ak/morts.f:448-487, FIXMORT | The loop over the cards ends before the kill, so of two cards in one cycle only the last one acts. Without a card KPOINT, KBIG and ITODO are unset | The last card only, as FVS |
| vbase/cuts.f:63, :887 | CCCDIF is declared and written with DEBUG, but never set: SIGFPE with THINSDI, THINCC, THINRDEN or THINPT | Writes the line without stopping |
| op/sitset.f:164 | With DEBUG, SI is written before HTCALC has set it: SIGFPE | Writes the line without stopping |

**Divergence from stock FVS:** only where stock stops, and `CRNMULT` in ON. Upstream draft: fvs-94.

## vbase/initre.f, option 96 (also metric/vbase and canada/bc) — the default of the upper diameter on a CRNMULT card is set too late (2026-12-30, repaired in 0.4.4)

The card is filed with `CALL OPNEW (KODE,IDT,81,5,ARRAY(2))`, and only then follows `IF (ARRAY(5) .LE. 0.0) ARRAY(5)=99.0`. The activity therefore has 0, and only the echo of the card shows 99. crown.f takes a limit above 0 only
(`IF(PRM(4) .GT. 0.0)DHI(ISPCC)=PRM(4)`), so a blank field leaves the limit as it was: the start value (99, in AK 999) or that of an earlier card for the species. Measured in LS (stand 103337570010661), a first card with a limit
of 8 inches and, 20 years later, a second one with a blank limit: all crown ratios are those of a second card with 8, not of one with 99. The assignment of 99 can only be meant for the activity: nothing reads ARRAY(5) after the echo.

**Divergence from stock FVS:** a CRNMULT card with a blank upper limit has no upper limit. Correction for FVS: [initre_crnmult_blank.patch](patches/initre_crnmult_blank.patch).

## canada/on/crown.f:234, metric/base/cwidth.f:133 — two DEBUG lines that stop the run (ON, BC; 2026-12-28, patch not applied to the shared oracles)

- **DEBUG for CROWN, a stand with a broken top (ON).** FORMAT 9030 has `2I5,3F10.3` for I, ITRUNC, NORMHT, HN and HD. NORMHT is an integer, so the run stops with
  "Expected REAL for item 3 in formatted transfer, got INTEGER". The other variants have `3I5,2F10.3`.
- **DEBUG for CWIDTH with a FIXCW card (all variants).** The line "ITODO,IDATE,IACTK,NP,PRM=" writes all five values of PRM, of which OPGET fills four. The fifth is what the
  stack holds: 5.64 or 0 in FVSie_up; FVSbc_up stops with SIGFPE (MEASURED, one stand each).

Without DEBUG nothing changes. Patch: docs/patches/debug_on_crown_9030.patch (`3I5,2F10.3`; the first four values).

**Divergence from stock FVS:** FVSjl writes what the patched programs write: the line 9030, and four values of PRM. Goldens on_cr9 and bc_cw of test_debug_trace_base.jl are from the private build
/workspace/.fvsup/tmp/on_crown9030 (build.sh, buildbc.sh). Upstream draft: fvs-96.

## base/evif.f:65, evcomp.f — an IF that does not compile is evaluated all the same (all variants; 2026-12-28, repaired in 0.4.4)

An IF whose expression ALGCMP refuses gives FVS12, "ERROR COMPILING EXPRESSION RENDERS IT USELESS. IT WILL BE IGNORED". It is not ignored. EVIF has set IEVNTS(IEVT,1) = ICOD before the
expression is compiled, and nothing takes the event back. ALGCMP writes its code straight into IEVCOD and on an error only puts ICOD, ILCONS and ITCONS back. EVMON then evaluates what stands at
that place (MEASURED, FVSie_up):

| Left at the place of the event | What EVMON does |
|---|---|
| Nothing (a blank expression), or code that ALGEVL cannot finish (`BBA GT 1)`), and nothing behind it | FVS21 in each phase of each cycle |
| The code of the next IF, COMPUTE or PARMS that compiles; it starts at the same place | The activities are scheduled when *that* expression is true |
| All of the code, when only the test for a logical expression failed (`BBA + 1`), or the code of a COMPUTE that is a number | LREG(1) is not set by it: the event happens when the logical expression evaluated last left it true |
| The part written before the error, behind it the rest of longer code | Runs through both |
| The code of the stand before: OPINIT does not clear IEVCOD | As if the IF had that condition |

The memory is COMMON /OPCOM/, 0 at the start of the run, so the result does not depend on the build.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: an IF whose expression has an error: its activities are not scheduled and the error is reported once (all variants). Correction for FVS: [evif_failed_condition.patch](patches/evif_failed_condition.patch).

## wpbr/brin.f:104 — DEBUG for BRIN stops the run (blister rust; 2026-12-28, repaired in the private build)

BRIN writes `ICYC,PASKEY,ARRAY,TABLE` with FORMAT 10. ARRAY has 12 values, one for each field of a keyword card, but the format has places for 7 (`7F7.3`), so
the eighth value meets the `20A8` of TABLE. gfortran: "Expected INTEGER or UNSIGNED for item 30 in formatted transfer, got CHARACTER". A DEBUG card with the name
BRIN, or without names, before a BRUST card ends the run. No FVS of today links the blister rust model; the build of test/fixtures/brust/build_oracle.sh does.

**Divergence from stock FVS:** FVSjl writes the line with `12F7.3` and goes on, so the other five DEBUG lines of BRIN appear too. Patch: docs/patches/livecrash_brin_debug_format.patch
(applied by build_oracle.sh); FVSjl equals that build (test_debug_trace_extensions.jl, ie_rust_brin). Upstream draft: fvs-95.

## ie/cftopk.f:80 — a snag with merchantable but no total volume (CS, LS, NE, SN; 2026-12-28, not patched)

CFTOPK works out DTRUNC, the diameter where the top is lost, and the shape of the stem (AHAT, BHAT) only when the total volume TCF is above 0: "ASSUME IF TCFV = 0, THEN MCFV = 0 ALSO". The older
volume equations of Region 8 and the Central States break that: a VOLEQNUM card with 801DVEE813 as cubic number leaves VOL(1) at 0 and sets the merchantable volume. DTRUNC is then unset, or holds
the value of the tree before. MEASURED: CS with that card and the fire model stops with SIGFPE at cftopk.f:80, called by FMSVOL, on 6 of the 10 stands of test/fixtures/tiered/cs; without the fire
model on none.

**Divergence from stock FVS:** FVSjl takes DTRUNC as 0, so the merchantable volume stays as it is. On the six stands its whole report equals that of live with the floating-point traps off.
Upstream draft: fvs-98.

A second stop was seen once, in a synthetic SN stand: r8clkdib.f:422 (NVEL) takes the square root of a negative number for a tree with 819CLKE813 as board foot number. The twelve stands of
test/fixtures/tiered/sn run through with it. FVSjl goes on there too.

## fire/ls/fmvinit.f — the plantation conifers of ON have no fire coefficients (ON; 2026-12-28, repaired in a private build)

ON has 72 species and shares `fmvinit.f` with LS, which has 68. Species 69 to 72 (jack pine, white pine, white spruce and black spruce of plantations) have no CASE there, so V2T, LEAFLF, DKRCLS and the
snag values stay 0. FMCADD then uses decay class 0, one element before CWD's range, and divides by LEAFLF = 0. MEASURED: FVSon stops with SIGFPE at `fmcadd.f:74` on a stand with these trees
and the fire model.

**Divergence from stock FVS:** the four species have the values of species 1, 5, 6 and 9, as `canada/fire/on/fmbrkt.f` and `fmcfmd.f` already pair them. FVSjl equals FVSon with
[on_plantation_fire.patch](patches/on_plantation_fire.patch) in the main report and every table (test_all_species: on_fire). Upstream draft: fvs-99.

## common/ORGANON.F77, organon/*.f — room for 2000 trees where FVS allows 3000 (OC, OP; 2026-12-28, repaired in a private build)

FVS hands ORGANON up to MAXTRE = 3000 records, but ORGANON's arrays have 2000 places. More records overwrite the memory behind them. Tripling gets there from 667 records on.
MEASURED: FVSoc and FVSop stop with SIGFPE at `prepare.f:208` on a stand with 2470 and 2242 records in cycle 1; with 1950 and 1770 records they give what the enlarged build gives.

**Divergence from stock FVS:** FVSjl takes 3000 and equals the build with [organon_maxtre.patch](patches/organon_maxtre.patch), which changes the dimensions and the loops over them
(test_all_species: oc_2000). Upstream draft: fvs-100.

## fire/base/fmsadd.f, fmssee.f — SNAGINIT without a diameter or a height (every variant; 2026-12-28, not patched)

A blank diameter or height at death is -1. FMSADD makes no record for a class without a positive height, so a card without a height does nothing, and no message says so. A card without a diameter has
DBH class INT(-1/2 + 1) = 0, and FMSSEE writes MAXHT, MINHT and DSPDBH outside their range (1 to 19). A blank current height stays -1, and FMSNAG removes the snag in the first year.

**Divergence from stock FVS:** none for a missing height (test_all_species: \*_snag). A card without a diameter adds no snag in FVSjl either, and nothing is overwritten. Upstream draft: fvs-101.

## fire/base/fmsadd.f — the height of a snag record is that of the last dead tree read, not the mean (every variant; FIXED 2027-01-01)

The dead trees of the inventory become snag records, one for each species, 2-inch diameter class and height class. The purpose line of FMSADD says "AVERAGING THE APPROPRIATE SNAGS INTO ONE RECORD", and
the diameter (DBHS), the height at death (HTDEAD) and the density (DEND) of a record are means or sums over its trees. The height now (HTIH, HTIS; for a tree with a broken top the height of the break,
ITRUNC) is not: lines 345-353 set it anew for each tree, so that the last tree of the loop decides for all (MAXTRE downwards: the first dead tree of the data).

- **The result depends on the order of the trees.** 21 stands of the main trial, run twice by the official program, the second time with the dead trees in the reverse order: other fire tables in all 21 (down wood of a class
  34 or 228 cubic feet per acre in OP). With the correction 17 of the 21 are equal; in the other 4 the growth of the live trees changes, because their sums are rounded in another order.
- **A snag can be taller than it was when it died.** BC, stand 720628336290487: two lodgepole pines, 46 ft high and broken at 45 ft, 33 ft high and broken at 31 ft. The record: 39.5 ft at death, 45 ft now (the mean: 38 ft). The volume of the part above the top is a power of a negative number, and FVSbc
  stops with SIGFPE (canada/bc/log.f, VLM). FVSjl stopped as well (InexactError in the fuel report).
- **It is common.** 675 of the 2,986 main trial cases with the fire model have a class with two or more dead trees of which one has a broken top. In 65 of them with the carbon report, the carbon in standing dead trees of the first
  year changes by more than 1 percent in 38 and by more than 10 percent in 16, up (23) and down (15).

The best argument for the line as it is: "set actual height here", one height for a record that holds one. But the same record has one diameter and one height at death, and they are means; and no height of a single tree can stand for
a record whose height at death is a mean. The official guide of the extension could not be read for this (the site refuses automated downloads).

**Correction:** HTIH and HTIS are density-weighted means like HTDEAD, over the height of the break of a broken tree and the height at death of any other. Classes of one tree, and classes without a broken top, do not change.
Patch: docs/patches/fmsadd_broken_top_mean_height.patch.

**Divergence from stock FVS:** the fire, fuel, snag and carbon tables of such stands, and what follows from them (fire mortality, salvage). FVSjl has the corrected result (src/engine/fire/snag.jl, `fmsadd_bin!`; test_snag.jl).
Upstream draft: fvs-163.

## base/genrpt.f — the reports of a stopped run appear in the next one (every variant; 2026-12-28, not patched)

GENRPT collects the reports in `<keyword file>_genrpt.txt`, opens it with position="append" and deletes it at the end of the run. After a run that stopped, the file stays, and the next run in that folder
prints the old lines again under the same report numbers. MEASURED: FVSbc printed the three headings of the mistletoe tables twice. Reference runs therefore need a clean folder.

**Divergence from stock FVS:** FVSjl keeps the reports in memory. Upstream draft: fvs-101.

## ie, ci, tt, ut cratet.f — a negative site index in a very dense stand (2026-12-28, ported, not patched)

CRATET lowers the site index of the species on the lodgepole equation of Alexander, Tackle and Dahms with the stand's CCF, without a
lower limit: H = 9.89311 - 0.19177*50 + 0.00124*50**2 - 0.00082*(TEMCCF-125)*SI + 0.01387*50*SI - 0.0000455*50**2*SI
(`ie/cratet.f:111-114` species 13 and 17, `ci/cratet.f:157`, `tt/cratet.f:130`, `ut/cratet.f:130`). Above a CCF of about 940 it is
negative. Pacific yew sprouts in IE and CI, and SPRTHT (`vestb/essprt.f`, (0.1 + SI/100) * age) then gives sprouts heights below 0; live stops
on a floating-point trap in REGENT in the next cycle. Seen only in a synthetic stand with its tree count times 5 and times 9.

FVSjl has the same heights and goes on. Against live with its traps off (ie and ci, both densities) all tables of ci are equal; in ie the tree lists and
the summary are equal and one snag record of small yew differs in the fire year. The cause: FMSADD makes no record for a class whose
largest height is 0 (`MAXHT`), leaves SNGNEW of those trees set, and the next call, the fire's, books them. FVSjl does not book them late.
HTGF gives such trees 0.1 ft times the multipliers and FMEFF shortens their crowns; both are ported.
Case: none in the tests, because live has no result there. Draft: fvs-102.

## organon/orgtrip.f, oc/regent.f, op/regent.f — the copies of an ORGANON tree lose ORGANON's results (OC, OP with NUMTRIP; 2026-12-28, repaired in the private build)

OC and OP do not triple by themselves (ICL4 = 0, {oc,op}/grinit.f), but a NUMTRIP card turns it on (base/grincr.f:77). TRIPLE then calls ORGTRIP for each copy, and ORGTRIP copies
IORG, the mark of a tree that ORGANON grows, and nothing else of COMMON /ORGANON/. Three things follow (MEASURED with FVSoc_up and FVSop_up):

1. CROWN takes the new crown ratio of a tree with IORG = 1 from CR2 (oc/crown.f:282, op/crown.f:280). CR2 of a copy is 0, so its crown falls to 1 percent in the cycle in which it is made.
2. REGENT treats the copies in the cycle in which they are made, before TRIPLE, and asks IORG(K) with K the place of the copy, which is not set yet (oc/regent.f, op/regent.f, two places
   each). The copies of a small ORGANON tree get the height and diameter growth of the FVS small tree model, the tree itself those of ORGANON.
3. When EXECUTE returns an error in a later cycle, DGDRIV goes on with the DGRO of the last one. That of a copy is 0, and `ALOG` of 0 stops the run with SIGFPE (oc/dgdriv.f:448, op/dgdriv.f:436).

Without NUMTRIP, and for stands without ORGANON's trees, nothing changes.

**Divergence from stock FVS:** in FVSjl a copy has CR2, DGRO, HGRO, MORTEXP and IORG of its tree (`organon_orgtrip!`, `organon_regent_slots!`), as with docs/patches/organon_tripling.patch.
The goldens of test/fixtures/ocop_numtrip with ORGANON's trees are from a private build with that patch, the others from stock. Upstream draft: fvs-103.

## base/opexpn.f:47, 114-147 — an event's card loses to an every-cycle card when no card has a date (all variants; 2026-12-29, repaired in 0.4.4)

OPSORT orders the activities of one date by ISEQ, and what an event schedules gets the next number, ISEQDN+1. OPEXPN sets ISEQDN again after it has
copied the cards without a date into every cycle, but only in the branch for a file that also has dated cards (:243). If no card has a date, ISEQDN
stays at the number of cards plus one, while the copies have numbers up to cards times cycles. OPDONE and OPADD count on from there. So as long as
the every-cycle cards are carried out in each cycle, the event's card still comes last and wins. If they are not, as with fire cards in cycles
without a fire, the copies of a later cycle have higher numbers and the event's card has no effect.

Example (IE, SN): `FLAMEADJ` and `MOISTURE` with date 0, and in cycle 4 an event with both cards and a `SIMFIRE`. The fire burns with the moistures
of the every-cycle card. With any dated card in the file it burns with those of the event:
in IE a flame of 10.1 ft with a neutral `HTGMULT 2012 0 1.0` in the file, 0.2 ft without it. Patch: `docs/patches/opexpn_iseqdn.patch` (ISEQDN is set
after the copies in both branches); a private build with it gives the event's moistures in both variants, and the same summary as before in two cases
with `BAIMULT`.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: which of two activities without a date is carried out: the one of the event (all variants). Correction for FVS: [opexpn_iseqdn.patch](patches/opexpn_iseqdn.patch).

## econ/ecvol.f:46, 55 — no limit at 20 logs: trees with more write over other memory (all variants with ECON; 2026-12-29, not patched in the shared oracles)

ECVOL stores the diameter and the volume of every log of a tree for ECON. Both loops run until a diameter is 0. LOGDIA has 21 places, and its first 21 are full when a tree
has 20 logs, so the loop goes on into the next column (the unrounded diameters) and stores "logs" 21 and up behind `logBfVol`, `logDibBf`, `logFt3Vol` and `logDibFt3`.
What is there depends on the variant. MEASURED in the sweep pilot:

- CS, two stands (trees over 170 ft): the run ends with a segmentation fault in ECVOL.
- NE, one stand (red maples of 180 ft, `ECON`): no message, but diameters of about 25 land in `LSW`, the fire model's list of conifers. In 2202 beech and other hardwoods then
  count as conifers, and FVS_CanProfile has 73 rows where a stand of hardwoods has none. A watch on the memory of LSW(40) shows ECVOL as the writer.

Patch: `docs/patches/ecvol_log_limit.patch` (both loops end at MAX_LOGS). With it all three stands run, and FVSjl gives the same output.

**Divergence from stock FVS:** FVSjl keeps the first 20 logs, as the patched program does. Upstream draft: fvs-106.

## rd/rdshrk.f:258 — more shrinking centers than centers (western variants with RDIN; 2026-12-29, not patched in the shared oracles)

RDSHRK stops NSCEN - ISHR centers from shrinking and takes them from the list IPNT, which has only NCENTS entries. NSCEN, the number of shrinking centers, can be larger than NCENTS once
centers have disappeared. The loop then uses whatever IPNT holds behind the list as an index into SHCENT and RRATES. MEASURED in the sweep pilot: FVSbm (BM-1-16) and FVSwc (WC-1-5) end with
a segmentation fault at rdshrk.f:267. Patch: `docs/patches/livecrash_rdshrk_centers.patch` (at most NCENTS steps).

**Divergence from stock FVS:** FVSjl stops at the last center, as the patched programs do. Upstream draft: fvs-107.

## ie/cftopk.f, kt/cftopk.f — a tree that is broken below the stump (every variant with VOLUME; 2026-12-29, not patched in the shared oracles)

CFTOPK takes the volume between the stump and the break from the taper curve. A VOLUME card can set the stump higher than the break, or higher than the tree. BEHRE then takes the logarithm of a
negative number. MEASURED: FVSls with `VOLUME 2029 0 1 4 8` (stump of 8 ft) stops with SIGFPE at behre.f:31, called by FMSVOL for a snag; without the traps the volume is NaN.
The same routine divides by zero for a tree with next to no volume: BHAT = 1 - AHAT is rounded, and AHAT + BHAT is 0. MEASURED: FVSut stops at behre.f:31 for a juniper snag of 1.1 inches and 2 ft (8.6E-11 cubic feet).
Patch: `docs/patches/livecrash_cftopk_low_break.patch`, after the CFTOPK part of `livecrash_bc_dbstreesin_cftopk.patch` (no merchantable volume when the break is not above the stump, no volume when AHAT + BHAT is 0, and DTRUNC = 0 without a total volume, fvs-98).

**Divergence from stock FVS:** FVSjl gives such a tree no merchantable volume, as the patched programs do. Upstream draft: fvs-108.

## base/dgscor.f:36-39 — the draw of the diameter growth error never ends (every variant with SERLCORR; 2026-12-29, not patched in the shared oracles)

DGSCOR draws until RHO times the last error plus the new draw lies within DGSD standard deviations. With SERLCORR the carried part alone can be so large that no draw is ever accepted, since
BACHLO returns at most 4.45 standard deviations. MEASURED: FVSut with `SERLCORR 0.80 0.45` (pilot UT-1-94) runs forever: RHO*OLDRN = -0.344, the bound is 0.113, the largest draw 0.235.
Patch: `docs/patches/livecrash_dgscor_endless.patch` (after 100,000 draws, the bound itself).

**Divergence from stock FVS:** FVSjl stops after 100,000 draws and takes the bound, as the patched programs do. Upstream draft: fvs-110.

## canada/on/morts.f:667, canada/on/volont.f — square roots of negative numbers (Ontario; 2026-12-29, not patched in the shared oracles)

MORTS takes the root of SD2SQN/TN. In a stand that is dying out, rounding can leave SD2SQN slightly below 0. VOLONT solves the taper equation for the height of the merchantable top; for a
diameter that the curve does not reach, its two square roots or its cube root (`**(1.0/3.0)`) have negative arguments. FVSon stops with SIGFPE in both places; without the traps the volume or the mortality is NaN.
Patches: `docs/patches/livecrash_on_sqrt.patch` (MORTS ends its loop as for TN = 0; VOLONT returns no merchantable height) and `docs/patches/livecrash_on_zakht_cube_root.patch` (the same for the cube root).

**Divergence from stock FVS:** FVSjl does the same as the patched program. Upstream draft: fvs-111.

## Small faults seen in the sweep pilot (2026-12-29, repaired in 0.4.4)

| Where | What FVS does |
|---|---|
| rd/rdspor.f:249-250 | ISDATE is shifted inside the loops over type, class and size, 20 times in all, so from the second pass on the 0 just written is copied: the year of the spore infection is lost |
| fire/vut/fmcfmd.f:450 (CR, oaks) | The loop over the oaks counts with J2 but reads `IND1(J)`, J being the species: the average height of the oaks is that of one or two other trees |
| nc/logs.f:151-155 | The board feet of a log with a small end of 9 inches or less come from the table SF(4,2) at INT(DU+.5) - 5. A small end under 5.5 inches gives index 0 or less, outside the table ([nc_logs_small_end.patch](patches/nc_logs_small_end.patch)) |
| fire/base/fmfint.f:112 | The heat content is 9000 for fuel model 106. The test reads FMOD(1), also in the call that computes model 10 for the crown fire: with 106 as the first model of the stand, model 10 gets 9000 too |
| fire/so/fmcfmd.f:370 | The share of lodgepole pine is summed over the trees J, but the test is on `ISP(I)`, I being the species of the outer loop |
| so/adjmai.f:71 | The search for a species ends at entry 32 of a table of 36: the codes 21, 22, 211 and 212 (red fir, noble fir, redwood, giant sequoia) are "illegal" and get no adjusted yield |
| ne/fmcba.f:214 | On a stand without trees the size class is 5, which the table of starting fuels gives a meaning of its own only with `MODTYPE` |
| oc/morts.f:499 | WK2 is not limited to PROB, so more trees can die than a record has; the snags are booked with that number |
| base/cwidth.f | Crown widths from `CWEQN` are not limited to 99.9 ft, the limit of all other equations |
| canada/on/dgbnd.f:12 | The routine changes the diameter of its caller for trees over the limit |
| base/cuts.f | After `SETPTHIN` for a point without trees to cut, the next thinning is marked as deleted although it has cut trees |
| fire/fmtdel.f | FIRKIL is not moved with a record when others are deleted, so the sprouts of a later fire see the wrong trees |
| estb/esnutr.f:192, :244 | A tally more than 20 years after its disturbance leaves ESNUTR before `PLANT` and `NATURAL` of the same cycle are carried out |
| base/opcset.f:35 | With 40 cycles the loop reads entry 41 of an array of 40 |
| fire/base/fmevmon.f:312, :327 | DEBUG is tested but never set |
| vbase/initre.f, option 13 (GROWTH) | The line that sets IFINTH is commented out, so the calibration of the height growth of small trees (LSTART in regent.f) takes the measured growth as that of 5 years, whatever period the keyword gives. The column HTG_MEASURE of the database does set it (dbsstandin.f), so the same stand gives different growth from a keyword file and from a database Repaired in 0.4.4: [growth_integer_periods.patch](patches/growth_integer_periods.patch) |

**Divergence from stock FVS:** the following results.

- FVSjl has the corrected result since 0.4.4. Changed: mean annual increment, and through it mortality, of stands with Shasta red fir, noble fir, redwood or giant sequoia as site species (all variants that use so/adjmai.f). Correction for FVS: [so_adjmai_search_end.patch](patches/so_adjmai_search_end.patch).
- FVSjl has the corrected result since 0.4.4. Changed: snags, mortality columns and down wood in cycles longer than 5 years; the living trees do not change (OC with ORGANON mortality). Correction for FVS: [oc_morts_organon_limit.patch](patches/oc_morts_organon_limit.patch).
- FVSjl has the corrected result since 0.4.4. Changed: crowning index, flame length and fire type of stands whose first fuel model is 106 (all variants with FMFINT). Correction for FVS: [fmfint_model_10_heat.patch](patches/fmfint_model_10_heat.patch).
- FVSjl has the corrected result since 0.4.4. Changed: fuel models and fire behaviour of stands with lodgepole pine mortality (SO). Correction for FVS: [so_fmcfmd_lodgepole_mortality.patch](patches/so_fmcfmd_lodgepole_mortality.patch).
- FVSjl has the corrected result since 0.4.4. Changed: fuel models of stands with oaks (CR). Correction for FVS: [cr_fmcfmd_oak_height.patch](patches/cr_fmcfmd_oak_height.patch).
- FVSjl has the corrected result since 0.4.4. Changed: the status of point thinnings (done or deleted) in the activity summary (all variants, SETPTHIN). Correction for FVS: [cuts_point_thinning_status.patch](patches/cuts_point_thinning_status.patch).
- FVSjl has the corrected result since 0.4.4. Changed: the year of spore infections, and through it the spread of root disease (variants with the root disease model). Correction for FVS: [rdspor_infection_year.patch](patches/rdspor_infection_year.patch).

## Faults found by the trial of the final sweep (2026-12-29, repaired in 0.4.4)

| Where | What FVS does | FVSjl |
|---|---|---|
| dbsqlite/dbssprt.f:69-75, dbstally.f:95-101, :205-211 (also metric/dbsqlite) | The species columns of FVS_Regen_Sprouts and FVS_Regen_Tally are found by comparing the FVS code with JSP. After `SPCODES` JSP has the codes of the user, no species is found, and the three columns contain what is in memory | The codes of the species ([dbs_regen_species_codes.patch](patches/dbs_regen_species_codes.patch)) |
| base/svsnad.f:624 | IBACK of a snag without an object is never set in this call. The value left by an earlier call removes an object that has nothing to do with it. Needs more than 1,000 dead trees in the pictures | No object is removed |
| fire/vut/fmcfmd.f:450 (CR, oaks) | `IND1(J)`, J being the species, lies behind the end of the tree list when there are fewer trees than J; IND1 has the entries of an earlier list there | The oak itself; within the list as FVS |
| so/smhtgf.f:234 | PCT is read with the species number as its index, so the height growth of small trees depends on the percentile of tree record 27, also when that record is empty and has the value of a deleted tree | Repaired in 0.4.4 ([so_smhtgf_percentile.patch](patches/so_smhtgf_percentile.patch)) |
| canada/fire/bc: fmcwd.f:285, fmscut.f:107, :139, :167, fmcrbout.f:128 | More calls of FMSVL2 with ten arguments for eight: the crown ratio arrives as LMERCHIN, so the merchantable volume is used where the total volume is meant (yarding losses, harvested carbon) | Repaired in 0.4.4 ([fmsvl2_arguments.patch](patches/fmsvl2_arguments.patch)) |
| op/morts.f:340, bc/htgf.f:1647, bc/regent.f:1407 | With DEBUG, RELDBH, CON and LSPPOK are written although nothing has set them for this tree | Written; the sweep does not compare these three values |

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: height growth of trees below 3 inches (SO). Correction for FVS: [so_smhtgf_percentile.patch](patches/so_smhtgf_percentile.patch).

**The second reference of the sweep** is upstream FVS with the single patches that test/harness/sweep/reference lists (base_patches.txt, patches.txt), among them those of the places
above, of nc/logs.f:155 (see "Small faults seen in the sweep pilot") and of the restart files. A case of the sweep that differs from live FVS counts as equal only if every output file agrees
with this program.

## metric/base/evldx.f:77 — numbers in Event Monitor expressions have no value (BC, ON; 2026-12-30, repaired in 0.4.4)

The numbers of a `COMPUTE` or `IF` expression are stored from the top of PARMS down and addressed with the codes 8999, 8998 and so on. base/evldx.f:74 loads codes up to 8999. The copy of the
routine for the metric variants still ends at 6999, the limit before the capacity for activities was raised (changeNotes/2025.04.18_ldavid.txt, "Variants affected: All"; commit 86463e16 changed
base/evldx.f only). So an expression with a number in it is undefined in BC and ON: message FVS21, no value for the variable, and the activities of the `IF` are not carried out. Seen in a private build
of ON: `INSTR= 8999`, FVS21, and a `THINBTA` under `IF` that does not take place. In BC and ON nearly every keyword file with an expression is affected.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the values of COMPUTE variables, and the activities under IF, when the expression contains a number (BC and ON).
Correction for FVS: [metric_evldx_constants.patch](patches/metric_evldx_constants.patch).

## fire/vbase/fmburn.f:114, canada/fire/bc/fmburn.f:116 — DROUGHT overwrites the dryness class of the habitat type (IE, KT, BC; 2026-12-30, repaired in 0.4.4)

In these variants FMCBA keeps the dryness class of the habitat type (0, 1 or 2) in IDRYB ("UNUSED IN THIS VARIANT, SO REUSED TO HOLD THIS CATEGORY", fmcba.f:423-436), and FMCFMD chooses the fuel models
with it. FMBURN stores the first year of a `DROUGHT` in the same variable. After that no class fits, and the models of the default class are used for the rest of the run, also after the drought. The comment
in FMBURN says that a drought affects the fuel model in UT, CR and LS. Seen in IE, stand 4761324010690, `DROUGHT` in 2014: IDRYB is 2 up to 2009 and 2016 from 2014 to 2049; flame length 0.656 instead of 3.087 feet.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: fuel models, potential fires and simulated fires after a DROUGHT card (IE, KT and BC). Correction for FVS:
[drought_dry_class.patch](patches/drought_dry_class.patch).

## econ/ecinit.f — prices of an earlier stand hide the price for all species (all variants with ECON; 2026-12-30, repaired in 0.4.4)

A `HRVRVN` card for all species fills in the species without a price of their own; hasRevAmt marks those that have one (ecin.f:255). ECINIT clears the prices for every stand, but not these marks. In the second
stand of a run, the species that had a price in the first stand are left out and bring no revenue. Seen in EM, two stands with the same cards: 3 rows instead of 6 in FVS_EconHarvestValue of the second stand.

**Divergence from stock FVS:** FVSjl has always started each stand without these marks. Changed: revenue and harvest value of the stands after the first (all variants, ECON with HRVRVN for all species). Correction for FVS:
[econ_revenue_marks.patch](patches/econ_revenue_marks.patch).

## Comparing the stands on which live stops: the traps-off rerun

When a shared oracle stops with SIGFPE, the sweep reruns the stand on the same binary with the traps off: `LD_PRELOAD=/workspace/.fvsup/tmp/notrap/notrap.so`
makes `_gfortran_set_fpe` do nothing (source: test/fixtures/resweep/notrap.c; one wrapper per variant in /workspace/.fvsup/tmp/guarded). An
underflow then gives 0 and an overflow Inf, which is what the guards above and in the estab.f section amount to. Such a row carries `oracle=orc` in the ledger.
All 106 stands known to stop (67 AK, 8 LS, 2 NC, 2 NE, 20 PN, 7 SN) match FVSjl there.

0/0 is different, because the NaN goes on:
- SN: the NaN becomes a fuel model weight and FVS_PotFire is wrong for that year, so the SN wrapper runs the patched build instead.
- PN: the loop runs on to its limit of 100 passes, and could kill trees below the minimum DBH on the way. The 20 stands give the same tables as the
  patched build. FVSjl leaves the loop (westcascades/mortality.jl), like the patch.

## strp/estab.f:438 — a PLANT or NATURAL card without a species (all variants; 2026-12-30, repaired in 0.4.4)

SPDECD accepts `ALL`, a blank field and a species group for PLANT and NATURAL, and ESTAB takes the result, 0 or a negative number, as the species of the new trees: `IPNSPE=IFIX(PRMS(1))`. It
then uses the element 0 (or a negative one) of ISCT, JSPIN, TOTTPA, PASTPA, BESTPA, NSP and IPLANT, and the records get ISP = 0. Seen in a run of CR (stand 2672471010690, `PLANT 1998 0 200`): the
FVS_Regen_Tally has a total of 200 trees per acre without a line for any species, and with five cycles FVS stops with a floating point exception in the next one. A number above MAXSP, which PARMS( ) can
give, does the same behind the arrays; IE stops with 100. The copies are strp/estab.f, estb/estab.f, ls/estab.f, ak/estab.f and those of BC and ON.

**Divergence from stock FVS:** the request is cancelled, as FVS does with requests for which a plot has no room, and the activity summary says so. Changed: the totals of the regeneration summary and the status of
such a card. Correction for FVS: [estab_species_range.patch](patches/estab_species_range.patch).

## base/grincr.f:63 — a stop in the first cycle changes the growth measurement period (all variants; 2026-12-30, repaired in 0.4.4)

GRINCR begins with `OLDFNT = FINT` in the first cycle, and sets FINT to the length of the cycle after that (base/grincr.f:63-68, canada/bc/grincr.f:60-65). After a stop at the points 1 to 4 the program enters GRINCR
again from its top, before it branches on the restart code (:83). FINT is then the length of the cycle, and so is OLDFNT, which should be the period of the measured growth. The serial correlation of diameter growth
(AUTCOR) and the mortality of trees with little growth (MORTS) use OLDFNT.

- **Intent.** OLDFNT is stored with the stand and read back (pg/putstd.f:492, pg/getstd.f:485), and then overwritten. From the second cycle on the same lines give the same number however often GRINCR is entered.
- **For FVS.** Nothing found that speaks for a new period after a stop.
- **Runs.** SN (stand 159742802010854, cycles of 5 years) with the shared library, stopped at point 3 of the first cycle and continued without any change: 54 of 75 diameter increments and all mortality rates differ from
  the run without the stop. Stopped in the second cycle nothing differs. CS from the restart file, growth measured over 8 years, cycles of 10: 711.4 trees per acre at the end, 713.4 without the stop. With the patch
  the runs with and without the stop are equal, and equal to FVSjl.

**Divergence from stock FVS:** a stop in the first cycle, from the command line or through the interface (rFVS), does not change the growth. Changed: diameter growth and mortality of runs that stop at the points 1 to 4 of
the first cycle, in all variants, when the length of that cycle is not the measurement period. Correction for FVS: [grincr_restart_growth_period.patch](patches/grincr_restart_growth_period.patch).

## ppbase/ppevmi.f:260 — a copy of a stand made in the first cycle takes the length of the cycle for the growth measurement period (landscape program of 2014; 2026-12-30)

When an event has alternatives (ALSOTRY), or a policy takes a part of a stand, PPEVMI stores the copies with PUTSTD. It is called from GRINCR, which has already done, for ICYC = 1, `OLDFNT = FINT` and then
`FINT = IFINT` (base/grincr.f:57-63). The main program sends each copy through GRINCR once more in the same cycle, and there `OLDFNT = FINT` gives the length of the cycle, for example 5, not the measurement
period of the growth sample, 10. OLDFNT is the period before the cycle in the serial correlation of the diameter growth (AUTCOR) and in the mortality of trees with little growth (MORTS).

- **Intent.** From the second cycle on `OLDFNT = IY(ICYC)-IY(ICYC-1)`, which gives the same number however often GRINCR runs. In the first cycle the first alternative, which is not stored, has the measurement period, and
  so has each alternative when it is the only one, in this program and in FVS of today.
- **For FVS.** A copy could be meant to be a stand with a past of its own; but it has not grown since the store, and copies made from the second cycle on keep the period of the original.
- **Run** (BM, inventory of 2005, cycles of 5 years, `THINBBA` or `THINATA` after 5 years by ALSOTRY). The second alternative has 69.477 sq ft in 2010; alone it has 69.504, in the landscape program and in FVS of today. The
  random draws are the same, their factor differs (1.1640 and 1.1745 for the first tree). With the patch the policy trace of three landscapes (999, 2,391 and 5,537 lines) equals FVSjl in every line.

**Divergence from stock FVS:** FVSjl gives copies the measurement period, as it always has. Changed: growth of the second and further alternatives of an event in the first cycle of a landscape run, when the cycle is not as long as
the measurement period. Runs of single stands do not reach it. Correction for the program of 2014: [ppevmi_growth_period.patch](patches/ppevmi_growth_period.patch); FVS of today has no landscape part.

## econ/ecin.f:43 — prices and weights for a species group go to other species (all variants with ECON; 2026-12-30, repaired in 0.4.4)

ECIN receives the table of the species groups as an argument and declares it with (10,52). The array of the common block, which INITRE passes, is (30,92) (common/CONTRL.F77:27). `HRVRVN` and `LBSCFV` cards for a group
(:269, :341) take the right number of species, but the species are numbers from other places of the table: counts of other groups, their members, or zeros. A zero reads and writes in front of the arrays.

- **Intent.** CONTRL.F77:168-175 describes the table, and the comment on the declaration in ECIN refers to it. Every other routine reads the table through the common block. Reported upstream by others (issue 115).
- **For FVS.** Nothing found.
- **Runs.** IE, test case `ie_ecgrp`: Douglas-fir 4,107 dollars per acre in 2004, 411 with the patch; 254 rows in FVS_EconHarvestValue, 231 with the patch. In six cases with groups FVS with only this patch equals FVSjl; the 61
  other cases of the set that no repaired fault concerns are the same.

**Divergence from stock FVS:** the cards act on the species of the group. Changed: revenue, harvest value and biomass weights of `HRVRVN` and `LBSCFV` cards for a species group (all variants, ECON). Correction for FVS:
[ecin_species_group_table.patch](patches/ecin_species_group_table.patch).

## canada/newmist/dmtreg.f:417 — the spread of mistletoe adds to an array that was never set (BC; 2026-12-30, repaired in the reference)

DMADLV adds to two arrays, SprFld and IntFld. In the loop for the spread only SprFld is cleared (:373); IntFld is cleared later, at :460, for the
loop of intensification. The sums of the first loop are not used, but if the memory holds a denormal number, FVS stops with a floating point exception
in dmadlv.f:287. Test case bc_7_ev_newmist reaches it once the cards of an event act in BC (metric_evldx_constants.patch).

**Divergence from stock FVS:** none in results; FVSjl starts both arrays with zeros and does not stop. Correction for FVS: [bc_dmtreg_intfld_unset.patch](patches/bc_dmtreg_intfld_unset.patch).

## fire/ec/fmcfmd.f:172 — the quadratic mean diameter is the diameter of record 14 (EC; 2026-12-30, repaired in 0.4.4)

The loop over the trees, `DO J = 1,ITRN`, sums `FMPROB(I) * DBH(I) * DBH(I)`. I is left over from the loop before and is 14. The result is the diameter of record 14, or 0 in a stand with fewer records.
The diameter decides between the fuel models of a cover of spruce or larch, and in part of the other covers. The fuel models of SO and CR
had the same kind of mistake (so_fmcfmd_lodgepole_mortality.patch, cr_fmcfmd_oak_height.patch).

Run: three stands of spruce or larch, POTFIRE each year of the cycle. 6 of 24 rows of FVS_PotFire change; in stand 171244159020004 the severe surface flame length is 5.59 instead of 7.60 feet, with
models 5 and 8 in equal parts instead of model 5 alone. Patch: [ec_fmcfmd_qmd.patch](patches/ec_fmcfmd_qmd.patch). Test: test_ec_fuel_qmd.jl. Upstream draft: fvs-135.

**Divergence from stock FVS:** fuel model, flame length and mortality of fires in EC stands, mainly those of spruce and larch.

## wpbr and base/triple.f — five wrong indices or units in the blister rust model (variants with BRUST; 2026-12-30, repaired in 0.4.4)

No current source list links the folder wpbr, so no released program is affected. The programs of the tests link it again (test/fixtures/brust/build_oracle.sh).

1. **base/triple.f:135-147.** A tripled record keeps 0.6 of its trees and gives 0.25 and 0.15 to two copies. For the last step the calls of the extensions use ITFN, which is the lower copy:
   `CALL BRTRIP (ITFN,I,0.6)`. The lower copy gets 0.6 instead of 0.15, and the record keeps everything. The header of BRTRIP says that for the central record both numbers are the same, and RDTRIP
   corrects its number itself (`IF (WEIGHT .EQ. 0.6) ITFN = I`). RDTRIP changes ITFN of its caller too, so with active root disease the calls after it are right; without it RDTRIP returns before that line.
   FMTRIP has the same fault: in the Stand Visualization files the trees killed by fire that become logs have the wrong number per acre.
   [triple_central_record.patch](patches/triple_central_record.patch).
2. **wpbr/brcsta.f:119.** The status of the cankers is computed for every host species from the trees of species 1 (`ISCT(1,1)` instead of `ISCT(I3,1)`). In CR species 1 is no host, so nothing is computed.
   [wpbr_brcsta_host_species.patch](patches/wpbr_brcsta_host_species.patch).
3. **wpbr/brstat.f:121.** `CURDBH=DBH(K)`: K is the place in the species order, the tree is J=IND1(K). A tree is counted in the diameter class of another.
   [wpbr_brstat_dbh.patch](patches/wpbr_brstat_dbh.patch).
4. **wpbr/brin.f:912-947, 1175-1184.** DEVFACT and STOCK use the FVS species number as index of DFACT, PRPSTK and RESIST, which have two rows, one for each host species (BRCOM.F77:50, 76, 80: `DFACT(NBRSP,4)`, NBRSP=2). A number above 2 writes into other
   variables. The index is BRSPM(species), as wherever else these arrays are used. [wpbr_card_species_index.patch](patches/wpbr_card_species_index.patch).
5. **wpbr/brtreg.f:183.** The smallest diameter of a dated EXSPECS stays in inches and is compared with centimetres. The undated card and the other field are converted.
   [wpbr_exspecs_units.patch](patches/wpbr_exspecs_units.patch).

Runs with and without each patch, 52 cases in IE, CR and SO: (1) 25 cases, in lines of the report; (2) cr_can and so_canf, with up to 1799 rows of the tree list; (3) the class report (cases ie_b1, so_b1);
(4) cr_dev2, cr_stk2, ie_dev3; (5) ie_exdm. The goldens of test_brust.jl and test_brust_reports.jl come from the programs with all five. Upstream drafts: fvs-55, and fvs-136 for triple.f.

**Divergence from stock FVS:** runs with BRUST in all variants; with SVS after a fire in all variants the number of logs from trees killed by the fire.

## econ/eccalc.f:210 — without PCTSPEC no harvest has a cost or a revenue (all variants with ECON; 2026-12-30, repaired in 0.4.4)

ECCALC sorts each harvest: below the limits of the PCTSPEC card it is precommercial and only costs, otherwise it is commercial. The commercial part stands in the `else` of the inner of two nested tests; the outer one asks whether
there are limits at all. Without a PCTSPEC card there are none, and the harvest is passed over.

- **Intent.** Until the commit 7208c919 (2016-03-01) the two tests were one, `pctMinUnits > 0 .and. (...)`, and the commercial harvest was its `else`. ECNCOM.F77:282-290 describes the limits as those below which a harvest is precommercial.
- **For FVS.** The card might be required; but no message says so, and 14 of the examples in tests/FVSie/econ have harvest cards without PCTSPEC.
- **Run.** tests/FVSie/econ/Example1A.key, 2004: the stored output has a cost of 1181 and a revenue of 1407 dollars, FVS now gives 30 and 0, corrected 1170 and 1396.

**Divergence from stock FVS:** costs, revenues and all values that follow from them, in every stand with ECON, a harvest and no PCTSPEC card. Correction for FVS: [eccalc_no_pctspec.patch](patches/eccalc_no_pctspec.patch).

## econ/eccalc.f:229-240 — the costs of PCTVRCST are not used (all variants with ECON; 2026-12-30, repaired in 0.4.4)

The branch of the precommercial harvest computes the variable costs from the arrays of HRVVRCST (varHrv*). ECIN stores the PCTVRCST cards in arrays of their own (varPct*, ecin.f:464-473), and sevHrvCosts prices the same harvest with
these (:1133-1140). With PCTVRCST cards alone the cost is 0.

**Divergence from stock FVS:** the costs of precommercial thinnings, and the values that follow from them, in stands with PCTVRCST or HRVVRCST. Correction for FVS: [eccalc_pct_costs.patch](patches/eccalc_pct_costs.patch).

## econ/eccalc.f:999 — present values over long times stop the run (all variants with ECON; 2026-12-30, repaired in 0.4.4)

The search for the internal rate of return raises the rate up to 0.51 and calculates `amt / (1 + rate)**time` for each year. After about 210 years the result is below the smallest single-precision number, and later the power exceeds the largest.
With the trapping flags of the FVS makefiles the run stops with a floating-point exception. The amounts concerned are many orders of magnitude below the sum to which they belong.

**Divergence from stock FVS:** such a present value is 0 and the run continues (stands with ECON for more than about 200 years whose revenues exceed the costs at every rate). Correction for FVS: [livecrash_eccalc_pv_overflow.patch](patches/livecrash_eccalc_pv_overflow.patch).

## ne/cutstk.f:111 — THINAUTO divides the paper birch by the stocking of another species group (NE; 2026-12-30, repaired in 0.4.4)

AUTSTK adds the trees of each species group divided by the number of trees that this group has at full stocking (TPRED). The term of group 4, paper birch, has TPRED(3), the value of upland oak. TPRED(4) is calculated and not used.

- **Intent.** The comment at :52-57 defines TPRED by category with one coefficient for each; the other six terms, and all terms in CS, LS and ON, use the value of their own group. A group without trees has TPRED = 1.0 as a placeholder for a term that is 0;
  without upland oak in the stand the birch is divided by this placeholder.
- **For FVS.** Birch could have been given the line of upland oak on purpose; but then its own coefficient would have that value.
- **Run.** Paper birch, red oak and red maple with THINAUTO in 2000: FVS removes 404 of 537 trees per acre, corrected the stand is below the limit and is not thinned.

**Divergence from stock FVS:** THINAUTO in NE where species of group 4 (or species of the miscellaneous group, which are distributed over all groups) are present. Correction for FVS: [ne_autstk_group4.patch](patches/ne_autstk_group4.patch).

## fire/base/fmprun.f:40 — pruned crowns enter the fuels without the number of trees (all variants with the fire model; 2026-12-30, repaired in 0.4.4)

For PRUNE, CTCRWN is the part of the crown that is pruned, between 0 and 1. FMPRUN multiplies it with the crown weight in pounds per tree and the conversion to tons and adds the result to the down wood, which is in tons per acre.
The number of trees per acre is missing.

- **Intent.** FMCOM.F77 gives the units (:19 pounds of each live tree, :24 tons per acre). FMSCUT has the same statements with a CTCRWN in trees per acre, and cuts.f:243-245 states that the array holds a proportion in the pruning segment. FMCADD multiplies
  the same weights with the trees per acre.
- **For FVS.** The proportion could already contain the trees; cuts.f:2017 calculates it from the crown bases alone.
- **Run.** 212 trees per acre, half of each crown pruned in 2000: litter 2.48 and wood below 3 inches 2.62 tons per acre in FVS, corrected 4.92 and 7.66.

**Divergence from stock FVS:** fuels, and the fires and carbon that depend on them, after PRUNE with the fire model. Correction for FVS: [fmprun_trees_per_acre.patch](patches/fmprun_trees_per_acre.patch).

## cs/dgf.f:460-478, ls/dgf.f:383-390 — the limit of the stand diameter for one species stays for the others (CS, LS; 2026-12-30, repaired in 0.4.4)

DGF calculates the quadratic mean diameter of the trees of 5 inches and larger (QMDGE5) once for the stand. Inside the loop over the trees it limits this value for some species by assigning to the variable itself. All species with a higher number then get the limited
value.

- **Intent.** The comment reads "BOUND QMD FOR SOME SPECIES"; the crown ratio, which is limited in the same block, is set again for each tree; species further on have higher limits of their own.
- **For FVS.** The coefficients could have been fitted with this behavior. But it depends on whether a species with a lower number is in the stand, which the fit of one species cannot contain.
- Size, all trial cases of the variant, reference with this repair alone against the reference without it: a result changes in 35 of 159 cases in CS and in 15 of 161 in LS. At the end of the run the basal area (rounded to 1 sq ft) differs in 10 of 175 stands in CS, median 0.8 percent, at most 4.0,
and in 6 of 178 in LS, median 3.4 percent, at most 13.6, always upward; the merchantable cubic volume in 32 of 178 (median 0.2 percent, at most 4.4) and 12 of 179 (median 0.4, at most 9.3).

**Divergence from stock FVS:** diameter growth, and all that follows from it, of mixed stands in CS and LS with a species whose limit is below the stand value. Correction for FVS: [dgf_qmd_bound_by_species.patch](patches/dgf_qmd_bound_by_species.patch).

## pn/dgf.f:537, wc/dgf.f:522, op/dgf.f:543 — the number of observations is stored by equation and read by species (PN, WC, OP; 2026-12-30, repaired in 0.4.4)

DGCONS stores the number of observations behind the diameter growth equation as `ATTEN(JSPC)`, with the number of the equation. DGDRIV reads `ATTEN(ISPC)`, with the number of the species, to weight the model against the measured growth of the stand.
Most species get the number of another one. Species 21 to 39 (WC 20 to 39), and 17 in PN and OP, get none: no statement assigns their value, which is 0 as COMMON starts with zeros, so the model has no weight for them.

- **Intent.** CA and OC, which group species in the same way, have `ATTEN(ISPC)=OBSERV(JSPC)`; the neighboring lines store their constants by ISPC.
- Size, all trial cases of the variant, reference with this repair alone against the reference without it: a result changes in 46 of 164 cases in PN, 67 of 164 in WC and 4 of 155 in OP. At the end of the run the basal area (rounded to 1 sq ft) differs in 17 of 162 stands in PN and 16 of 151 in WC, median 0.9 percent in both,
at most 13.2 and 10.0; the merchantable cubic volume in 35 of 162 (median 0.3 percent, at most 20.9) and 37 of 145 (median 0.1, at most 33.0). Both directions occur. In OP no summary changes.

**Divergence from stock FVS:** the calibration of diameter growth in PN, WC and OP, for stands with measured growth, and the random part of the growth (DGSTDEV). Correction for FVS: [dgf_atten_species_index.patch](patches/dgf_atten_species_index.patch).

## canada/on/dgf.f:562 — the diameter growth of every tree uses the bark factor of the last tree (ON; 2026-12-30, repaired in 0.4.4)

DGF first calculates the grown diameter of each tree and its bark factor, `BARK=BRATIO(ISPC,D,HT(I))`. The conversion to DDS was moved to a second loop, which uses `BARK` as the first loop left it. That loop runs over all species, so it is the value of the last tree of the species with the highest number in the stand, for all trees of the stand.

- **Intent.** The former statement is still there as a comment, in the first loop, where the factor belongs to the tree. DGDRIV converts DDS back with the factor of the tree.
- **Run.** Jack pine, white pine, black spruce and sugar maple: the DEBUG text shows BARK 0.93721 for all 16 trees. Corrected, a white pine that grows from 4.72 to 5.66 inches has 0.92927, the value of BRATIO at the grown diameter, as in the former statement.
- Size: mostly small, large in a few stands. 151 stands from the Lake States with their data converted to metric units, projection without treatments, live FVS with this repair alone against live FVS. After 50 years the basal area changes by a median of 0.2 percent, by more than 5 percent in 8 stands and by more than 10 percent in 7;
the merchantable volume by a median of 0.5 percent and by more than 5 percent in 10. After 100 years the basal area changes by a median of 0.4 percent and by more than 5 percent in 17 stands, the merchantable volume by a median of 0.6 percent and by more than 5 percent in 22. There is no direction: the median of the signed changes is 0.

**Divergence from stock FVS:** diameter growth, and all that follows from it, of stands in ON with more than one species, or with a species whose bark factor depends on the diameter. Correction for FVS: [on_dgf_bark.patch](patches/on_dgf_bark.patch).

## mistoe/misintbc.f:110-125 — infected trees do not grow in height (BC; 2026-12-30, repaired in 0.4.4)

MISHGF returns `HGPDMR(ISPC,IDMR+1)` as the factor of the height growth of an infected tree. The initialization routines of the other variants set it to 1.0, that is, no effect. MISINTBC does not set it, so the factor is 0. The mistletoe model is active by default: damage codes
30 to 34 in the tree data are sufficient.

- Size: none of the 182 trial cases of BC changes, because none of their stands is infected. In the 10 stands of the tiered suite, which have the damage codes and no mistletoe card, 9 change: after 50 years the top height is 1 to 14 m higher and the merchantable volume 6 to 135 percent larger (median 27 percent). In the stand of the test 481 of 523 rows of the tree list and the summary change.

**Divergence from stock FVS:** height growth of large infected trees in BC, and all that follows from it. A card MISTHMOD, which gives the factors, has the same result in both programs. Correction for FVS: [misintbc_height_growth.patch](patches/misintbc_height_growth.patch).

## kt/smhtrg.f:49 — a stand without living trees counts as a stand of small trees: heights of 0 and 4.5 feet, stop in CWCALC (KT; 2026-12-30, repaired in 0.4.4)

SMHTRG fits the heights of a stand in which every tree is below 3 inches. Its test is a loop over the trees: `DO 50 I=1,ITRN ... IF(DBH(I).GE.3.0) RETURN`. Without living trees ITRN is 0, the loop has no pass, and the flag ISPFL is set for every species although nothing is fitted.
CRATET then takes the fitted height HTKEEP, which is 0, instead of the height that it has calculated for the dead tree: 4.5 feet, or 0 for a tree of 0.1 inch or less. For the latter CWCALC takes the logarithm of 0 (`vie/cwcalc.f:1914`, `:1969`) and the program stops.
With living trees the loop also reads the elements between the last living record and ITRN, which counts the dead records too. These belong to no tree of the stand; after another stand in the same run they can contain its diameters.

- **Intent.** The header: "IF ALL OF THE TREES IN A STAND ARE LESS THAN 3 INCHES DBH"; the comment in the loop over the species: "IF THERE ARE LESS THAN THREE OBSERVATIONS ... DUB HEIGHTS USING DEFAULT COEFFICIENTS". CRATET calculates this default height and discards it. No other variant does.
- **For FVS.** None found: a dead tree of 16 inches is 4.5 feet high only because no living tree is there.
- **Run.** Three stands of KT with dead trees only stop with signal 8; with the correction they run to the end.

**Divergence from stock FVS:** missing heights of dead trees in KT stands without living trees, and the snags, fuels and crown widths that follow from them; stands of small trees after another stand in the same run. Correction for FVS: [kt_smhtrg_live_trees.patch](patches/kt_smhtrg_live_trees.patch).

FVSjl had the default height already. It left the dead trees out of the regression of a stand of small trees, where FVS includes them; this is corrected.

## ws/cratet.f:606-613 — missing height of a dead tree: site class of another species, or unset (WS; 2026-12-30, repaired in 0.4.4)

R5SI, SC and the coefficients AHATR5, BHATR5 and CHATR5 are set in the loop over the species after `IF(I1.LE.0) GO TO 141`. For a species without living trees the loop over the dead trees at label 141 uses the values of the last species that had living trees.
If there was none the variables have no value, and the comparison `R5SI .LE. 0.0` stops the program.

- **Intent.** R5SI is `SITEAR(ISPC)`, the site index of the species; the loop over the living trees uses it in this way.
- **Run.** Two stands of WS with dead trees only and missing heights stop with signal 8; with the correction they run to the end.

**Divergence from stock FVS:** missing heights of dead trees above 3 inches in WS, if the species has no living tree in the stand. FVSjl always used the site index of the species. Correction for FVS: [livecrash_ws_cratet_site_class.patch](patches/livecrash_ws_cratet_site_class.patch).

## base/svsnage.f:434 — DEBUG prints a fall rate that is not set (all variants; 2026-12-30, repaired in 0.4.4)

FALRATE is set in the loop over the years. For a snag of the current year the loop has no pass, and the DEBUG line prints the variable without a value; a run with DEBUG and SVS can stop there with signal 8. FVSjl prints 0.

**Divergence from stock FVS:** one number in the DEBUG text. Correction for FVS: [livecrash_svsnage_debug_falrate.patch](patches/livecrash_svsnage_debug_falrate.patch).

## base/algevl.f:472 — the last argument of an Event Monitor function is not tested (all variants; 2026-12-30, repaired in 0.4.4)

A function with an undefined argument has no value; the comment at the loop says that all arguments must be defined. The loop tests all but the last. LININT, MIN, MAX, BOUND and MININDEX have loops of their own that test all, and TIME and
DECADE, the only functions that may ignore an undefined argument (:20-21), do not come here.

**Divergence from stock FVS:** COMPUTE and IF expressions whose function (SPMCDBH, DBHDIST, SNAGS, FUELLOAD, POTFLEN and others) has an undefined last argument: they are undefined, where FVS uses what is in the place of the
argument. Correction for FVS: [algevl_last_argument.patch](patches/algevl_last_argument.patch).

## ie/crown.f:180, ci/crown.f:116 — the limit of the mean annual increment of limber pine (IE, CI; 2026-12-30, repaired in 0.4.4)

RMAIAS is computed for limber pine, and the next line limits RMAI, the value of the site species, to 128. MAICAL has limited RMAI already. RMAIAS passes 128 with a site index above about 217 on a SITECODE card, which FVS accepts.

**Divergence from stock FVS:** crown ratios, and growth after them, of limber pine and the species that use its equation with such a site index; no other stand. Correction for FVS: [crown_lm_mai_limit.patch](patches/crown_lm_mai_limit.patch).

## tt/crown.f:405 — the crown of a dead tree uses the point of the tree before it (TT; 2026-12-30, repaired in 0.4.4)

In the loop over the dead trees of the inventory the density PCCF(IITRE) is read one line before IITRE is set. The other variants with this loop have the lines in the other order.

**Divergence from stock FVS:** missing crown ratios of dead trees in TT stands with more than one point, and the fuels from these crowns. Correction for FVS: [tt_crown_dead_point.patch](patches/tt_crown_dead_point.patch).

## bm/regent.f:460-492, so/regent.f:493-533 — the crown of a tripled copy that is not there yet (BM, SO; 2026-12-30, repaired in 0.4.4)

The diameter growth of small trees reads ICR(K), K being the place of the copy. TRIPLE stores the crown there later (base/triple.f:71), so the value is 0 or that of a tree that was removed. The same routines take the
crown of the record, ICR(I), everywhere else.

**Divergence from stock FVS:** diameter growth of the copies of small whitebark pine and of the species with the equations of WC, in BM and SO, in cycles with tripling. Correction for FVS: [regent_copy_crown.patch](patches/regent_copy_crown.patch).

## estb/esfltr.f:192, strp/esfltr.f:186 — no best trees on the last point (all variants with establishment; 2026-12-30, repaired in 0.4.4)

ESFLTR chooses the best trees of a point when the next point begins, and those of the last point after the last record. A large tree jumps past the statement for the last record. If the last record of the sorted list is a large tree, no best
trees are chosen on the last point; with the same trees in another order they are.

**Divergence from stock FVS:** the number and the marks of the best trees, and the regeneration that depends on them, in stands whose last record is a tree at or above the breakpoint diameter. Correction for FVS:
[esfltr_last_plot.patch](patches/esfltr_last_plot.patch).

## canada/bc/becset.f:731 — other conifers in the Kamloops region (BC; 2026-12-30, repaired in 0.4.4)

The site limits of the last species, which should be those of Douglas-fir ("OTHER CONIFER (OC=FD)"), are stored under the name LKFD a second time; LKOC is never set.

**Divergence from stock FVS:** growth of species OC in BC stands with version 2 zones in the Kamloops region. Correction for FVS: [becset_other_conifer.patch](patches/becset_other_conifer.patch).

## metric/newmist/misprt.f:492 — diameter classes of the mistletoe report (BC; 2026-12-30, repaired in 0.4.4)

The class is IVAL/5+MOD(IVAL,5), adapted from the report with classes of 2 inches. A tree of 7 cm is counted in the class 10-15 cm, one of 9 cm in 20-25 cm.

**Divergence from stock FVS:** the table of the mistletoe report by diameter classes (FVS_DM_Sz_Sum_Metric); growth is not touched. Correction for FVS: [metric_misprt_dbh_class.patch](patches/metric_misprt_dbh_class.patch).

## base/comprs.f:1007 — COMPRESS with a target of 0 records (all variants; 2026-12-30, repaired in 0.4.4)

The loop that marks the merged records with a minus sign runs over the classes. With a target of 0 there is no class, so TREDEL gets the list without a mark. SVTDEL takes `II=-INDEX(I)` as the number of the
record and writes in front of the array WORK1; the trees leave the tree list but stay in the picture of the stand. Run of FVSbm, 2026-12-30: 0 trees in the summary, 302 trees in the picture; with the patch none.

**Divergence from stock FVS:** the stand pictures (SVS) after `COMPRESS` with 0 records; no other table or report. Correction for FVS: [comprs_no_class_index.patch](patches/comprs_no_class_index.patch).

## vcovr/cvcbms.f:98, 224, vcovr/cvshap.f:164, 290 — COVER takes the coefficients of other species (AK, NC, CA, OC; 2026-12-30, repaired in 0.4.4)

Foliage biomass and crown shape have coefficients for 11 species; a list for each variant gives every species one of them. The comment above the lists says that they must be adjusted "if variant species number or
order changes", and the comments in each list name the pairs.

- AK: the list is the one of the variant with 13 species (WS=ES, RC=RC, SF=GF, ...). The variant now has 23 in another order, so Pacific silver fir gets the values of spruce, western hemlock those of larch, and so
  on. Species 14 to 23, the hardwoods, have the entry 0, and the program reads in front of its tables.
- NC takes the list of North Idaho (`CASE('KT','NC')`), of which only the entry for redwood was added for it: sugar pine gets the values of larch, madrone those of western hemlock, black oak those of lodgepole pine.
- CA and OC: the list has 49 places, redwood is species 50, and the program reads behind the list.

The lists of the other variants agree with the order of their species. The corrected lists use the pairs of those lists (spruces = ES, larches and hardwoods = WL, other softwoods = MH, redwood = RC like giant sequoia).
FVSjl up to 0.4.3 had the lists of FVS for the first 13 species of AK and for NC.

**Divergence from stock FVS:** foliage biomass, crown shape, and the crown profile area and volume of the COVER reports in AK and NC, and for redwood in CA and OC; growth and volume are not touched. Correction for
FVS: [cover_species_maps.patch](patches/cover_species_maps.patch).

## metric/base/intree.f:229, 369 — a tree without a species code becomes commercial hardwood (ON; 2026-12-30, repaired in 0.4.4)

base/intree.f turns a blank species code into OT at both places where it looks for the species (lines 235 and 383). The metric copy of the routine lacks the two lines. The blank is then compared with the codes of
each species, and in ON it equals the first empty place of the FIA codes, number 44, commercial hardwood (FIAJSP, canada/on/blkdat.f:113-124). With OT it is number 49, non-commercial hardwood. In BC every
species has a code of each kind, and a blank gets the species of OT.

**Divergence from stock FVS:** stands in ON with trees that have no species code. Correction for FVS: [metric_intree_blank_species.patch](patches/metric_intree_blank_species.patch).

## base/cutqfa.f:277 — THINQFA on a stand that is at its target already (every variant; 2026-12-30, repaired in 0.4.4)

CUTQFA computes for each diameter class what is to stay. CYCQFA then looks for the next class with an excess and gives CUTS its limits and its target. If no class has an excess, CYCQFA leaves its loop (label 700) without
setting either: the target is 0, and the limits are those of an earlier request, or undefined. CUTS then removes all trees between them.

Evidence that this is not intended: CUTQFA cancels a request if the stand has less than the target ("CHECK TO SEE IF THERE IS ENOUGH INVENTORY", :173-181), so a stand that has exactly the target must not lose trees; and
CYCQFA itself tests each class for an excess above 0.00001 before it names it for a cut. A target of 0, which does ask for all trees, is not affected: there every class with trees has an excess.

Measured in BC (test M-BC-51-10): two `THINQFA` cards of the same cycle with the same target of 150 trees. The first leaves 150.0. The second has nothing to cut, but removes the 7.5 trees of the largest class.
Correction: the request is cancelled if no class has an excess. `LDELQFA`, the flag for a cancelled request, is only cleared at the start of CUTS (cuts.f:320, unlike `LQFA`, :471), so that one cancelled `THINQFA` cancels every
later one of the cycle; the correction clears it for each request.

Measured in IE (test/fixtures/thinqfa_sdi), a target of 60 SDI on grand fir: one card removes 418 trees per acre. A first card with a target of 9999, above the stock, followed by the same card:
live FVS removes nothing; corrected, 418 trees as with one card. Tests: test_thinqfa_direction.jl (`*_cancelled_first`), test_sweep_trial.jl (M-BC-51-10).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: a second `THINQFA` of a cycle, and any `THINQFA` on a stand that is at its target. Correction for FVS: [cutqfa_no_excess.patch](patches/cutqfa_no_excess.patch).

## canada/bc/initre.f:5836 — the target of THINQFA is not converted (BC; 2026-12-30, repaired in 0.4.4)

The keywords of BC are in metric units. `THINQFA` converts its diameters and prints its target as `TARGET TPH=` (trees per hectare; the comment above says the same) or `TARGET BA=`, but stores the number as it is. CUTS reads it as trees or
square feet per acre. A target of 150 trees per hectare leaves 150 trees per acre, 371 per hectare; a target of 20 m2 per hectare leaves 4.6. The same keyword in ON converts the target (metric/vbase/initre.f, option 141), and so do
the other thinning keywords of BC that have a number of trees or a basal area (`THINBTA`, `THINATA`, `THINBBA`, `THINABA`, `THINDBH`, `THINHT`). Correction: the conversion of ON.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `THINQFA` in BC with a target in trees or basal area. Correction for FVS: [bc_thinqfa_target_units.patch](patches/bc_thinqfa_target_units.patch).
Tests: test_report (bc_kw_qf2, bc_kw_wqf3). Not changed: an SDI as target. `THINSDI` and `SDIMAX` do not convert an SDI in ON and BC, the reports print it per hectare, and `THINQFA` in ON divides it by 0.4047 where the
number of trees is divided by 2.471; which unit is meant is not clear.

## bm/dgf.f:528 and the same line of 9 other variants — trees added to a stand without trees grow by 990 inches or not at all (2026-12-31, repaired in 0.4.4)

The diameter growth equations have the term `DGLBA*ALOG(BA)`. A caller of the library can add trees (`fvsAddTrees`) to a stand that has none. The density of the stand is computed again only at the next DENSE, so the added
trees grow in a stand with BA = 0. `ALOG(0.)` is minus infinity: with a negative coefficient the growth is limited to 990 inches in ten years, with a coefficient of 0 the product is NaN.

Lines without a guard: bm/dgf.f:528, ca/dgf.f:387, ci/dgf.f:490, kt/dgf.f:343, oc/dgf.f:385, op/dgf.f:470, pn/dgf.f:470, so/dgf.f:719, tt/dgf.f:520, wc/dgf.f:437; cr/dgf.f:184 divides by the basal area; ws/dgf.f takes the logarithm of the
relative height `HOAVH` with an average height of 0.

Evidence that this is not intended: the same term has the guard `ALBA=0.0`, `IF(BA.GT.0.0)ALBA=ALOG(BA)` in bm/dgf.f:370 (the other equations of the same routine), nc/dgf.f:307, ws/dgf.f:632 and ws/htgf.f:293. So a stand without basal area
was foreseen, and the term is to be 0 there. That the added trees see the density of the last DENSE is not a fault and stays: every tree that is added does.

Measured with six trees added at stop point 2 to an empty stand, 24 variants: diameters of 995.1 inches (CA, CI, KT) and 993.4 (OC, TT); NaN in BM, CA, CI, KT, OC, OP, PN, SO and WC; OC and OP stop in the next cycle; CR gives one tree a DDS of -9.21.
Corrected, all have ordinary growth, and FVSjl gives the same numbers.

**Divergence from stock FVS:** trees added by a caller to a stand without trees. FVSjl up to 0.4.3 stopped with an error in BM, CA, PN and SO. Correction for FVS: [dgf_zero_stand_density.patch](patches/dgf_zero_stand_density.patch).

## pg/putstd.f:144, vbase/disply.f:60 — the stand after a stored stand stops with FVS19 (all variants; 2026-12-31, repaired in 0.4.4)

DISPLY writes the example trees to a scratch file, and PRTEXM prints them at the end of the stand and rewinds the file. When a stand is stored for a restart, PUTSTD turns the table off (`itable(2) = 1`, "FVS turned off the example tree
table output."). The records that the stand has written until then stay in the file, and PRTEXM is not called. The next stand of the run has its table on (GRINIT sets `ITABLE` to 0 for each stand) and writes its records behind them.
At its end PRTEXM reads the file from the start: it prints the trees of the stored stand under the title of that stand, meets the heading of the second stand where it expects trees, and stops with
"FVS19 ERROR: INCORRECT RECORD TYPE OR END OF DATA FOUND WHILE READING SAMPLE TREE SCRATCH FILE." The stand has no `.sum` file and no rows in FVS_Summary.

Could the table be meant to go on in the next stand? No: PRTEXM takes the first record as the one heading of the file (vbase/prtexm.f:69-75) and accepts only the types 1, 2 and 4 after it (:78, :114). A file with two stands always ends in FVS19.

Measured in EC, BC and ON (stop and restart, a second stand behind the stored one): error without the correction, complete output with it, equal to FVSjl.
Correction: DISPLY rewinds the file before it writes the heading of a stand, as PRTEXM does behind each stand (vbase/disply.f and metric/vbase/disply.f).

**Divergence from stock FVS:** runs with a restart file in which another stand follows the stored one. Correction for FVS: [stop_example_trees_rewind.patch](patches/stop_example_trees_rewind.patch).

## vbase/cuts.f:1074, :1604, :1686 — SPMCDBH takes thinning priorities or removed volume for dead trees (all variants; 2026-12-31, repaired in 0.4.4)

The option 1 of the Event Monitor function `SPMCDBH` asks for the trees that died in the last cycle. EVLDX takes them from WK2 (base/evldx.f:312, metric/base/evldx.f), where MORTS has put them. CUTS uses the same array for its own work: the removal
priority of each tree during a trial thinning (vbase/cuts.f:1055-1127), then 0 for every tree (:1604) and the removed cubic volume (:1686). It does not give the mortality back. An expression that is evaluated after the thinning (one that also has a
variable of after the thinning, such as `ATPA`) then reads priorities or cubic feet as trees per acre. Before the thinning the same expression is right. The attribute `mort` of `fvsTreeAttr` at the stop points 3 and 4, and WK2 in a restart file of these stop points, are wrong in the
same way.

Evidence that this is not intended: EVLDX puts the value in the variable TPA and multiplies it with diameter, basal area or volume (:330 and after), and a priority is a diameter or height, with a minus sign when the thinning is from below, plus preference weights (vbase/cuts.f:1069-1075); for the trees that are cut there is an array of its own, which GRINCR
fills after CUTS for just this function (base/grincr.f:306, "STORE THE REMOVED TPA IN WK4 FOR USE IN THE SECOND CALL TO THE EVENT MONITOR (SPMCDBH INVOLVING CUT TREES)").
Could the option be meant for expressions before the thinning only? No: EVLDX refuses the options for cut and residual trees before the thinning (:257-258), and has no such line for the dead ones. Which trees count after it is decided in the same place: the loop ends at ITRN
for the dead trees and at MAXTRE for the cut ones (:259-260), so the dead of a record that is cut entirely leave the sum with the record.
The same holds, with or without a thinning, for a record whose trees have all died: CUTS deletes it first (vbase/cuts.f:274), so after CUTS its dead are missing from the sum. An expression that wants all dead trees must be evaluated before the thinning. This is not changed.

Readers of WK2 between CUTS and the next MORTS: EVLDX, `fvsTreeAttr`, and PUTSTD (pg/putstd.f:763); all three want the mortality. COMCUP sets it to 0 before it compresses the tree list (base/comcup.f:113), and DGF, which writes the array anew, is the next one after it.
TREMOV moves the value with its tree.

Measured with one expression, evaluated before and after a thinning in 2032 (trees per acre that died in 2020 to 2030):

|  | no thinning | thinning rejected (`MINHARV`), FVS | corrected | thinning that cuts, FVS | corrected |
|---|---|---|---|---|---|
| SN | 21.5 | -2982.8 | 21.5 | 2.0 | 0.1 |
| IE | 25.0 | -2368.5 | 25.0 | 7.8 | 1.2 |
| OC | 8.1 | -303.7 | 8.1 | 35.9 | 0.2 |
| SO | 9.8 | -2446.6 | 9.8 | 2.2 | 0.2 |
| BC | 20.4 | -5721.3 | 20.4 | 160.8 | 1.1 |
| ON | 17.1 | -4751.2 | 17.1 | 0.0 | 3.6 |

BC and ON in trees per hectare. FVSjl gives the corrected values in all 18 runs, and all 14 or 15 tables of a run, the summary and the tree lists are equal to those of the corrected FVS.

Correction: CUTS keeps the values and gives them back before it deletes the records of the trees that are cut, so that a tree's value goes with it (vbase/cuts.f and canada/on/cuts.f).

**Divergence from stock FVS:** `SPMCDBH` with option 1 in an expression that is evaluated after a thinning, and `mort` at the stop points 3 and 4. FVSjl up to 0.4.3 gave the mortality after a thinning that cuts nothing, and the removed volume of FVS after one that cuts. Correction for FVS:
[cuts_mortality_after_cuts.patch](patches/cuts_mortality_after_cuts.patch).

## base/apisubs.f:868 — trees added by a caller have the root disease of an earlier tree, or none in the disease centers (variants with the root disease model; 2026-12-31, repaired in 0.4.4)

ESTAB enters every tree that it makes into the root disease model (`CALL RDESTB (ITRN,PROB(ITRN))`, estb/estab.f:1247, :1336, :1426, strp/estab.f:642 and the copies of AK, LS, BC and metric): no infected trees, and its share of trees inside the centers. `fvsAddTrees` sets the
same fields of a new tree but does not call RDESTB. PROBI, PROBIU, WK22 and RROOTT of the record are then what the place holds: 0 in a new place, or the infections of a tree that was deleted from it. With 0 the model has the new trees outside the
disease centers only, and RDTREG puts their full number there (`FPROB=(PROB*SAREA-PROBIU-PROBIT)/DIFF`, rd/rdtreg.f:158).

Evidence that this is not intended: the guide of the model says so (Frankel 1998, User's Guide to the Western Root Disease Model, Version 3.0, PSW-GTR-165, section 4.3 "Regeneration", p. 128): "In the Root Disease Model, when new trees are added (as part of FVS), all the
trees are uninfected. They are placed both inside and outside of centers in proportion to the size of the relative areas."
Which tree had the place before has nothing to do with the new tree; `fvsAddTrees` is the block of ESTAB, field by field, and has its call for dwarf mistletoe (`MISPUTZ`); and RDESTB is there "for putting regeneration onto root disease
patches" (rd/rdestb.f:7).
Could trees of a caller be meant to stand outside the centers? No: their plots are those of the whole stand, and in a place that is used again they are not outside. The call has nothing to choose: the number of the record and its trees per acre.

Measured in NC, centers over most of the stand, five trees added in 2021, values of 2041: the largest has 11.81 inches and 52.4 feet, corrected 11.98 and 53.1; 1.82 trees per acre of the first are left, corrected 1.92.

Correction: the call of ESTAB at the end of the block. Without root disease in the run it returns at once.

**Divergence from stock FVS:** trees added with `fvsAddTrees` to a stand with root disease. FVSjl never had the fault. Correction for FVS: [addtrees_root_disease.patch](patches/addtrees_root_disease.patch).

## base/apisubs.f:868 — trees added by a caller are unknown to the blister rust model (programs linked with the blister rust model; 2027-01-01, repaired in 0.4.4)

ESTAB enters every tree that it makes into the blister rust model: `CALL BRESTB (TIME,5,I)` (estb/estab.f:1265, :1355, :1445, strp/estab.f:661 and the copies of AK, LS, BC and metric). `fvsAddTrees` does not. For a new white pine the stock type, the age, the ground diameter and
the height of the crown base are then what the place of the record holds: 0 in a new place, or the values and cankers of a tree that was deleted from it. The model uses the stock type 0 as an index of RESIST and DFACT, which begin at 1, so that the resistance comes from other variables.

Evidence that this is not intended: BRESTB "sets the Blister Rust variables for new trees that are added by the FVS REGENeration system" (wpbr/brestb.f:7); `fvsAddTrees` is the block of ESTAB, field by field, with its call for dwarf mistletoe; BRCOM.F77 declares four stock types
(`RESIST(NBRSP,4)`, `DFACT(NBRSP,4)`), and BRSETP gives a tree without a stock type the value 5, which BRSTYP replaces by one of the four.
Could a caller be expected to set the values? No: the interface has no access to them. The age is the one that `fvsAddTrees` itself gives the tree (`abirth(itrn)=5`).

Measured in IE with BRUST (test/fixtures/api_stops, IE-rustb), 12 trees added in the second cycle: in 2045 the stand has 39,264 board feet, corrected 39,031.

Correction: the call of ESTAB before that of MISPUTZ. Without hosts or without the model it returns at once.

**Divergence from stock FVS:** trees added with `fvsAddTrees` to a stand with blister rust. Correction for FVS: [addtrees_blister_rust.patch](patches/addtrees_blister_rust.patch).

## wpbr/brtreg.f:293 — a tree that a caller makes a host of blister rust has no stock type (programs linked with the blister rust model; 2027-01-01, repaired in 0.4.4)

`fvsTreeAttr("species","set")` can turn a tree of another species into a white pine. BRSETP gives every host of the inventory its stock type, age, ground diameter and crown base, but it runs once, before the first cycle. The new host keeps the 0 of BRINIT, and BRTREG, BRECAN and BRCGRO read
`RESIST(I4,0)` and `DFACT(I3,0)`, outside the arrays.

Evidence that this is not intended: the arrays have the stock types 1 to 4 (BRCOM.F77); the two places that meet a tree without a stock type give it 5, "to be treated as planted trees during the assignment of stock types" (wpbr/brsetp.f:79-82, wpbr/brcank.f:129).
Could the 0 mean "no rust"? No: the tree is infected like all others, only with a resistance that is the value of another variable (RATINV).

Measured in IE with BRUST, every third tree set to white pine at stop point 2 (IE-rust): one tree of 511 has a crown ratio of 26, corrected 33, and the stand 40,577 board feet in 2045, corrected 40,576.

Correction: BRTREG gives a host without a stock type the values of BRSETP. A tree that was a host before keeps its own.

**Divergence from stock FVS:** a caller that changes trees to hosts of blister rust. FVSjl never had the fault. Correction for FVS: [wpbr_changed_species.patch](patches/wpbr_changed_species.patch).

## base/apisubs.f:176 — after a caller changed species, the trees stay in the order of the old ones (all variants; 2027-01-01, repaired in 0.4.4)

Much of FVS goes through the trees by species: ISCT holds the first and the last place of each species in IND1, and SPESRT makes both. `fvsTreeAttr("species","set")` changes ISP only. Until the next SPESRT (new trees, records removed by a cut, the compression of the list) the diameter growth and
the crowns of a tree are those of its old species (the loops over ISCT in DGF and CROWN), while VOLS, which reads ISP, gives it the volume of the new one. MORTS of SO uses both in one routine (so/morts.f:195-202 and :560).

Evidence that this is not intended: "IND1 is divided into sectors such that each sector contains indices to the input order of all the records of a given species" (ARRAYS.F77:140-143), which is no longer true after the change; every other routine that changes the list makes the order again (COMCUP, ESNUTR,
ESGENT, ESCPRS, CRATET, RDMN1, RDRDEL), and so does `fvsAddTrees` in the same file, "to reestablish the species order sort" (base/apisubs.f:960).
Could the change be meant for reports only? No: the volumes, and with them the cutting of trees by volume, take the new species, and after the next new tree or compression the growth does as well. A tree cannot have two species.

Measured in SO (the stand of SO-s6 of test/fixtures/api_stops), every second tree set to ponderosa pine at stop point 2 of 2002: in 2042 the stand has 591 trees per acre and 3,568 cubic feet, corrected 579 and 3,539; the accretion is different from the first cycle on.

Correction: SPESRT after the change, as in `fvsAddTrees`.

**Divergence from stock FVS:** callers that change the species of trees. Correction for FVS: [treeattr_species_sort.patch](patches/treeattr_species_sort.patch).

## strp/esuckr.f:326 and 14 copies — stump sprouts have the root disease of an earlier tree, or none in the disease centers (variants with the root disease model; 2026-12-31, repaired in 0.4.4)

The same fault as in the section before, and here in ordinary runs. ESUCKR makes the stump and root sprouts after a cut or a fire as full tree records. It has the call for dwarf mistletoe (`MISPUTZ`) that ESTAB has, but not the one for root disease, `RDESTB`: strp/esuckr.f,
estb/esuckr.f, the copies of BC, CA, CI, CR, EM, ON, TT, UT and WC, and those of metric. The number of trees outside the centers is then `PROB*SAREA-PROBIU-PROBIT` (rd/rdtreg.f, loop 843) with what the place of the record holds: 0 in a new place, so that all sprouts stand
outside the centers, or the infected and uninfected trees of a tree that was deleted from it.

Evidence that this is not intended: the guide of the model says so (Frankel 1998, User's Guide to the Western Root Disease Model, Version 3.0, PSW-GTR-165, section 4.3 "Regeneration", p. 128): "In the Root Disease Model, when new trees are added (as part of FVS), all the
trees are uninfected. They are placed both inside and outside of centers in proportion to the size of the relative areas."
That is what RDESTB does, and the guide names no exception. ESUCKR counts on the model taking its trees: it calls RDESCP before it makes them, so that "the space required is below that needed by the root disease model" (strp/esuckr.f:187-193).

Could sprouts be left out on purpose, because the model counts their stumps already? No. They are not left out: RDTREG and RDEND go through all records, so the sprouts are in the model, all of them outside the centers, where the density is then too high. The list of stumps holds
the roots of cut trees as a source of infection (RDSTR, RDSADD); a planted tree stands beside the same stumps and is entered. No line of rd/ mentions sprouts. Should a sprout take over the infection of its stump? Not in this model: all new trees are uninfected, and ESTUMP keeps
species, diameter, plot, number and age of a stump, but no infection. The sprouts can be infected from the stumps in the cycles that follow.

Measured in TT (test_rd_sprout.jl), all aspen cut in 2002: in 2012 the stand has 353 trees per acre, and the root disease model 30.2 uninfected and 14.5 infected trees per acre inside the centers; corrected 324.6 and 14.5. In NC with a clearcut in 2020 there are 461 sprouts per acre: none inside
the centers in 2030 and 2040, and the centers stay at 34.95 acres; corrected 461 per acre inside the centers too, the centers grow, and new infections appear in 2050. 900 planted trees per acre in the same stand are inside the centers without the correction.
In a used place (NC-21-6, 100 acres): a record of 14.8 sprouts has 2.7 infected and 24.9 uninfected trees inside the centers, 27.6 in all. Trees per acre in 2036 and 2041: 689 and 524, corrected 692 and 526.
Among 4,291 runs with random keywords 82 have root disease and sprouts; the correction changes a table or report in 39 of them, the summary in 34 (in 27 the `.sum` file, in 7 only the table with its further digits). The volume changes by less than 4 percent in 23 of the 26 with other trees per acre,
basal area or volume in the `.sum` file. The largest change: in NC-21-8, where the centers cover the whole stand, a record of 1.2 sprouts had 19.6 trees of an earlier one inside the centers; 382 trees per acre in 2028, corrected 901. In 31 of the 82, 163 of 3,499 records of sprouts began with the infections of another tree.

Correction: `CALL RDESTB (ITRN,PROB(ITRN))` before `CALL MISPUTZ`, as in ESTAB. Without root disease in the run it returns at once.

**Divergence from stock FVS:** runs with root disease in which stumps sprout after a cut or a fire. FVSjl up to 0.4.3 did what FVS does. Correction for FVS: [esuckr_root_disease.patch](patches/esuckr_root_disease.patch).

## strp/esuckr.f:303, estb/esuckr.f:307, metric/strp/esuckr.f:290 — sprouts close to the maximum of their height curve have impossible diameters (all variants; 2027-01-01, not patched, needs a decision upstream)

ESUCKR gives a sprout its height by age, times the height multiplier of the SPROUT card, and turns the height curve of the species around to get the diameter: `DBH=(BX/(ALOG(HT-4.5)-AX))-1.0`, at least 0.1. The curve ends at
`4.5+EXP(AX)`. Close below this height the diameter grows without limit; above it the result is negative and becomes 0.1 inch.

Measured in FVS, and the same trees in FVSjl (LS, flowering dogwood with a maximum of 46.2 ft, all trees cut in 2007, a cycle of 20 years):

| Height multiplier of SPROUT | Height, ft | DBH, in | Trees per acre of the stand ten years later |
|---|---|---|---|
| 1.0 | 23.4 | 2.5 | 1154 |
| 1.8 | 42.1 | 26.3 | 200 |
| 1.9 | 44.5 | 65.9 | 7 |
| 1.97 | 46.1 | 2079.1 | 0 |
| 2.0 | 46.8 | 0.1 | 389 |

FVS leaves trees above 999 inches out of the stand density index but not out of basal area and mean diameter; FVSjl counts them in all three. This is the only difference, and only such sprouts reach it.

Not met in ordinary runs: among 4,291 runs of the 24 variants on FIA stands with random plans, 702 have sprouts, and the highest sprout reaches 62 percent of the maximum, where the curve is still reasonable. It takes a height multiplier, long cycles or a
very high site index, mostly with small species (maximum 29 ft for junipers, 46 to 61 ft for some small hardwoods).

Why there is no correction: the result is certainly wrong, but FVS has two rules for the end of the curve, and they disagree. The Ontario copy of ESUCKR, which is not compiled, limits the height to about 90 percent of the maximum (canada/on/htont.f:216,
"to prevent negative diameter prediction"); the small-tree model takes 0.2 inch for a foot of height when the curve gives a negative diameter (sn/regent.f:345). For a dogwood of 46 ft that is 28 or 8 inches. The height itself could be limited as well.
So the last condition of a proven error, only one plausible correction, is not met. Upstream draft fvs-162 asks the FVS team which one is meant (not posted).

**What to do in a run:** keep the height multiplier of SPROUT and the length of the cycles so that sprouts stay below about three quarters of the height their species can reach; `FVS_TreeList` shows their heights and diameters.

REGENT, the growth of small trees, turns the same curve around without an upper limit in 22 variants (all but BC and KT; `DK=(BX/(ALOG(HK-4.5)-AX))-1.0`, for instance ie/regent.f:906 and :911; CR and UT take at least 0.1 inch). There the height is that of a tree below the size limit of the model, so that only species with a low
maximum can come near the end of the curve. It is the same question, and FVSjl does what FVS does.

## fire/cr/fmcrow.f:106 — CR: after a Black Hills stand, ponderosa pine of every later stand has the crowns of the Black Hills (2026-12-31, repaired in 0.4.4)

FMCROW computes the crown fuels of a tree with the equations of its crown group, `ISPMAP(ISP(I))`. In the forests 203 (Black Hills) and 207 (Nebraska) ponderosa pine has a group of its own: `IF ((KODFOR .EQ. 203) .OR. (KODFOR .EQ. 207)) ISPMAP(13) = 25`.
ISPMAP has a DATA statement, so it keeps the 25 after the call. No line sets it back to 13, and every stand of another forest that comes later in the run has the crowns of the Black Hills, and with them other fuels, another fire and other mortality.

Evidence that this is not intended: the comment above the line, "MAKE CHANGE FOR PONDEROSA PINE IN THE BLACK HILLS OR NEBRASKA NF", and the species table in the header, "13 = PONDEROSA PINE  -  13/25". Could the change be meant for the whole run? No: with the
stands in the other order the first one has group 13. It is the only assignment of this kind in the FMCROW of all variants.

Measured with 24 stands dominated by ponderosa pine, each with a fire in the tenth year, once behind a Black Hills stand and once alone: the summary differs in 20. The largest change is in stand 3561480010690: after the fire 3 trees and 1,451 board feet per acre in the run, 46 trees and 23,408
board feet alone. With the correction none of the 24 differs. Test: latch_pp and pp in test_cr_simfire1.jl (7 and 12 trees per acre after the fire; corrected 12 in both).

Correction: `ISPMAP(13) = 13` before the IF.

**Divergence from stock FVS:** CR runs with the fire model in which a stand of another forest comes after one of forest 203 or 207. FVSjl up to 0.4.3 did what FVS does. Correction for FVS: [cr_fmcrow_black_hills_crowns.patch](patches/cr_fmcrow_black_hills_crowns.patch).

## fire/so/fmcba.f:1012 — SO forgets the fall times of dead crowns that a caller has set (2026-12-31, repaired in 0.4.4)

`fvsFFEAttrs` lets a caller read and set `fallyrs0` to `fallyrs5`, the years that dead foliage and dead branches take to fall (TFALL). In every other variant FMVINIT loads the table, when the stand is set up, and a value that a caller sets later stays.
SO loads it in FMCBA, because it depends on the forest code. The call in the first cycle comes after the stop points 1 to 4, and writes over what a caller has set there. The call returns 0 (no error), and `get` gives the new value until the cycle is run.

Evidence that this is not intended: the comment of the block names its proper place, "SPECIAL CODE FOR SO-FFE DEAD CROWN DYNAMICS, NORMALLY IN *FMVINIT*", and the reason why nothing is kept, "THIS VARIABLE IS NOT UNDER USER-CONTROL BUT MIGHT BE SOMEDAY" (:1009-1013); with
`fvsFFEAttrs` (base/apisubs.f) it is. The other tables that this routine loads late, for the decay of down wood and the fall and decay of snags, are filled only where the user has set nothing: FMVINIT marks them with -1 and FMCBA tests for it (`IF (ALLDWN(I) .LT. 0.0)`, `IF (DKR(I,J) .LT. 0.0)`).
Could the table be meant to win? No: a value set at stop point 5 of the first cycle or later is kept in SO too, and nothing tells a caller that one set earlier is lost.

Measured in SO, all fall times set to 20 years at stop point 1 of 2010: at stop point 1 of 2020 FVS has 5 years again for the finest branches, and every value of the fuel table is that of the run without the change. Corrected, `fallyrs1` is 20, and in 2030 there are 3.13 tons per acre
of down wood below 3 inches in place of 3.21, and 1.70 tons of litter in place of 1.68. In EC the same calls change the fuels in FVS as it is.

Correction: the mark and the test that the other tables have. The mark is -0.5 and not -1, because FMSCRO divides by INT(TFALL)+1 when it finds no positive value (fire/base/fmscro.f:124-161): a cut in the first cycle comes before the table is loaded.

**Divergence from stock FVS:** fall times that a caller sets in SO before the growth of the first cycle. FVSjl never had the fault. Correction for FVS: [so_fall_times_of_caller.patch](patches/so_fall_times_of_caller.patch).

## vbase/initre.f:179 — tree values of the stand before: percentile of dead trees in the tree list, and all values at stop point 7 (all variants; 2026-12-31 and 2027-01-02, repaired in 0.4.4)

At stop point 7 the keywords and the trees of a stand are read, but nothing is computed. The arrays PCT, PTBALT, CRWDTH, WK2, CFV, MCFV, SCFV, BFV and RELDSP get their first values later, in CRATET and DENSE. In the first stand of a run they are 0. In
every later stand they still hold the values of the stand before, and `fvsTreeAttr` returns them as `bapctile`, `ptbalt`, `crwdth`, `mort`, `tcuft`, `mcuft`, `scuft` and `bdft` of the new trees, `fvsSpeciesAttr` as `spccf`.
The same holds for the Event Monitor variables of the groups 1 to 3 (TSTV1, TSTV2, TSTV3) that `fvsEvmonAttr` returns: OPINIT clears the groups 4 and 5 for each stand (base/opinit.f), but not these. Only year, age and cycle are set for stop point 7 (base/fvs.f:189-191).
No call tells a caller that these numbers belong to other trees.

Measured in BC (test BC-51-11): the first three trees of the second stand have the percentiles 11.7, 56.4 and 76.8 at stop point 7, where none has been computed. Correction: they are
set to 0 where INITRE sets up a stand (behind `CALL GRINIT`), and the variables in OPINIT, as in the first stand. After the last stand, where INITRE finds `STOP`, the values stay and can still be read.
The projection does not change: all of them are computed before the model reads them.

The tree lists of an ordinary run change in one place. When a stand has only dead trees in its inventory, DENSE computes no percentile (`IF (ITRN.LE.0) GOTO 6`, base/dense.f:63), and nothing else sets it. The tree list of the first year (`.trl`, FVS_TreeList) then prints for each
dead tree the percentile of an unrelated tree of the stand before. In NC-21-72 a dead Douglas-fir has the percentile 44.58 as part of a run, and 0 when its stand is run alone; corrected it is 0 in both. The other arrays of the list are computed for dead trees too (CWIDTH, VOLS), or
set to 0 when there are no live trees (PTBAL). Tests: NC-21-72 and EC-21-81 in test_sweep_trial, ci_carrypct in test_kwmethods.

The correction sets all tree arrays to 0 that a stand can read before it has filled them: also WK1, DBH, DG, HT, HT2TD, ICR, ITRE, KUTKOD and DECAYCD, the registers of the Event Monitor and the sequence numbers of its activities.
FVS reads them for the trees a stand adds later (the height of a sprout's or a seedling's record before it has one) and in the volume columns of the inventory. Test: the two-stand runs of test_sweep_trial and test_bcv2sei.

**Divergence from stock FVS:** the values above at stop point 7 of the second and later stands, and the percentile of dead trees in the first tree list of a second or later stand without live trees. FVSjl up to 0.4.3 printed what FVS prints there. Correction for FVS: [fvs_tree_values_of_earlier_stand.patch](patches/fvs_tree_values_of_earlier_stand.patch).

## rd/rdinit.f:557, rd/rdinitca.f:574 — infections of the last cycle pass to the next stand (variants with the root disease model; 2026-12-31, repaired in 0.4.4)

PROBI and PROPI hold the infected trees and the infected part of their roots for each step at which they were infected: `PROBI(IRRTRE,41,2)` (rd/RDARRY.F77:7). RDINIT clears them for each stand, but only for the steps 1 to 40 (`DO 3400 J=1,40`).
A stand of 40 cycles uses step 41 (RDMN2 adds one to ISTEP, which starts with 1). The infections of its last cycle stay, and the next stand of 40 cycles finds them in its own last cycle.

Evidence that this is not intended: the loop clears all the values of a stand, and the other arrays by step in the same routine are cleared to 41 (rd/rdinit.f:485).

Measured in SO (two equal stands of 40 cycles in one run): infected trees 0.4207 in the last cycle of the first stand and 0.4723 in that of the second; the diameters differ in the fifth digit, the percentiles and one crown ratio more. Corrected,
both stands are the same.

**Divergence from stock FVS:** the last cycle of a stand with 40 cycles and root disease that follows another such stand. FVSjl never had the fault. Correction for FVS:
[rd_infection_last_cycle.patch](patches/rd_infection_last_cycle.patch).

## base/gradd.f:216 — the canopy cover table after stop point 6 (all variants with COVER; 2026-12-31, repaired in 0.4.4)

LCVATV says whether the cover model runs. It is a local variable of TREGRO, which sets it to `.FALSE.` at every call (base/tregro.f:28). In a cycle without a stop GRADD sets it with `CALL CVGO (LCVATV)` (base/gradd.f:197), calls CVBROW with it (:200) and
later CVCNOP (:261). Stop point 6 lies between the two calls. After it the program enters TREGRO again and goes on at label 97 of GRADD, below the call of CVGO: LCVATV is false and CVCNOP is not called. The rows for the end of that cycle in the
canopy cover tables are all 0. This happens with a call of the library that stops there and goes on, and with a restart file.

Evidence that this is not intended: the shrub half of the same row, from CVBROW, is there; every other stop point gives the complete row; and PUTSTD (pg/putstd.f:382) and the main program (base/fvs.f:298) call CVGO anew before they use its answer.
Could the row be left out on purpose, because the caller may have changed the trees? No: the table then has a row, with 0 trees and 0 cover for a stand that has trees, and after a change at stop point 5 it is computed.
CVGO gives the same answer as before the stop: it asks whether the cover model is on or has an activity in the schedule, and counts activities that are done (base/opstus.f).

Measured in CI and KT (CI-43-10, KT-43-21), with one stop at stop point 6: canopy cover 0 percent without the correction; with it 39 percent in 2046 and 48 percent in 2028, and the main report is equal to that of FVSjl. Nothing but this table changes.
Correction: `CALL CVGO (LCVATV)` behind label 97.

**Divergence from stock FVS:** the canopy cover rows of a cycle with a stop at stop point 6. FVSjl never had the fault. Correction for FVS: [cover_after_stop_point_6.patch](patches/cover_after_stop_point_6.patch).

## Cards of BC and ON whose metric values are converted wrongly (2026-12-31, repaired in 0.4.4)

The keyword cards of BC and ON are in metric units (canada/bc/initre.f, metric/vbase/initre.f, metric/fire/base/fmin.f, metric/clim/clin.f). The reader of each card converts its fields to the units of the model. All
223 fields with a unit were compared with the source; 16 of them on eight cards are converted wrongly or not at all, and the unit of 9 is not clear (last paragraph). Each of the 16 is described below. FVSjl has the units
of all cards in one table (src/engine/metric_cards.jl), which the cards, `PARMS( )`, the list of activities and restart files share. Tests: test/unit/test_metric_cards.jl, test/integration/test_metric_cards.jl, whose
goldens are those of FVS with the patches named below.

### canada/bc/initre.f:1317, metric/vbase/initre.f:1287 — THINHT converts its heights like diameters (BC, ON)

Fields 2 and 3 are heights: CUTS compares them with `HT` in feet, and the card is echoed as `HEIGHT`. They are multiplied by `CMtoIN` (0.3937) and not by `MtoFT` (3.2808), so that 10 and 20 m become 3.9 and 7.9 feet, which is 1.2 and 2.4 m.

- Independent evidence: the height limits of `THINBTA`, `THINATA`, `THINBBA` and `THINABA` in the same files are multiplied by `MtoFT`; so are those of `HTGSTOP` and `TOPKILL`. `THINDBH`, whose lines are otherwise the same, has diameters in these fields.
- Best argument for the present code: the fields could be meant in another unit. No unit gives sense to the factor: a height in centimetres would need 0.0328.
- Run: the card without a class of diameters and `THINATA` with the same height class must cut the same trees. In live FVS `THINHT` cuts nothing or small trees only; corrected, the tables agree in BC, and in ON to 6 parts in 10,000 (the trees are taken in another order).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `THINHT` in BC and ON. Correction for FVS: [metric_thinht_heights.patch](patches/metric_thinht_heights.patch).

### vbase/cuts.f:781 — the target of THINPT is taken per acre (BC, ON)

`THINPT` thins points to a target in the attribute that `SETPTHIN` names. For trees and basal area the target goes to CUTS as it is on the card. There it is compared with sums per acre: a target of 300 trees per hectare
leaves 741, a target of 12 m2 per hectare leaves 2.75. The limits of the diameter class in fields 5 and 6 of the same card are converted.

- Independent evidence: the target of every other thinning card with trees or basal area is converted (`THINBTA`, `THINATA`, `THINBBA`, `THINABA`, `THINDBH`, `THINHT`, and `THINQFA` in ON); the echo and the summary of the cut are per hectare.
- Best argument for the present code: the reader cannot know the unit, because the attribute is on another card. That explains the omission; it does not make the number an American one. The attribute is known in CUTS, and the correction is there.
- Run: for the stand as a whole (`SETPTHIN` with point 0), `THINPT` with 300 trees per hectare must leave what `THINBTA` with 300 leaves, and with 12 m2 what `THINBBA` with 12 leaves. After the correction all tables agree.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `THINPT` in BC and ON with a target in trees or basal area. Correction for FVS: [metric_thinpt_target.patch](patches/metric_thinpt_target.patch).

### canada/bc/initre.f:5641, metric/vbase/initre.f:5728 — SETSITE does not convert its values (BC, ON)

Fields 3 (maximum basal area), 5 (site index) and 7 (maximum stand density index) are stored as they are. 25 m2 per hectare act as 25 square feet per acre (5.7 m2), 15 m as 15 feet, and an index of 700 per hectare as 1,730.

- Independent evidence: `BAMAX`, `SITECODE` and `SDIMAX` set the same three variables, and their readers convert the same values from m2 per hectare, metres and per hectare. 
- Best argument for the present code: US units could be intended, because the values are parameters of an activity and go through the same arrays as `PARMS( )` expressions, in which a user can compute with values of the model. This does
  not hold: the other dated cards (the thinning cards, `MINHARV`, `FIXMORT`, `PLANT`) store their parameters in the same arrays and convert them, and
  metric/base/opfind.f converts the values of `PARMS( )` from metric units. A test shows it as well: `SETSITE` with the values that a stand already has, per hectare, changes the stand in live FVS; corrected, it changes nothing.
- Run: `SETSITE` with 25 m2 per hectare leaves no trees in BC and 728 trees per hectare in ON; corrected, the tables are those of `BAMAX` with 25. The same holds in BC for the index and `SDIMAX`.

A percentage in field 5 (field 6 above 0) has no unit and is not converted.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `SETSITE` in BC and ON with fields 3, 5 or 7. Correction for FVS: [metric_setsite_units.patch](patches/metric_setsite_units.patch).

### metric/fire/base/fmin.f:2345 — FIRECALC converts surface to volume ratios the wrong way (BC, ON)

A ratio per metre has to be divided by `MtoFT`; the reader divides by `FTtoM`, which multiplies it by 3.28. The ratios are 10.8 times too high. The echo has the same fault, so that it prints the number of the card.

- Independent evidence: `DEFULMOD` in the same file divides the same ratios by `MtoFT`. The defaults of the model are 2,000, 1,800 and 1,500 per foot; 6,561.68, 5,905.51 and 4,921.26 per metre are the same values, and only with the correction do they give the fire of the card with empty fields.
- Best argument for the present code: none was found; the unit cannot be centimetres or feet, because no factor of 10.8 connects them.
- Run: with these defaults on the card the flames in BC are 11.3 m high, without them 1.26 m; in ON 3.65 and 1.36 m. Corrected, the results agree to 1 part in 10,000 (the constants are rounded).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `FIRECALC` in BC and ON with fields 4 to 6. Correction for FVS: [metric_firecalc_sav.patch](patches/metric_firecalc_sav.patch).

### metric/fire/base/fmin.f:2532 — FMORTMLT does not use its multiplier, and its limits only if they are blank (BC, ON)

The multiplier of the card is replaced by 1 (`PRMS(1) = 1.0`), and `IF(.NOT.LNOTBK(4))` takes the diameter limits when the fields are empty instead of when they are given.

- Independent evidence: fire/base/fmin.f, the US version of the same option, stores the multiplier of the card and its limits, and replaces only an empty limit (by 0 and 999); the card has no other purpose than the multiplier, and the echo prints the values of the card.
- Best argument for the present code: the author could have switched the card off. Then it would not store an activity, which the report lists as done, with a multiplier of 1.
- Run: after a fire BC has 642 trees per hectare without the card and with any multiplier. Corrected: 1,040 with 0.5 and 1,381 with 0. ON: 1,801, 2,841 and 3,797. `PARMS( )`, which does not pass the reader, already gave these values in live FVS.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `FMORTMLT` in BC and ON. Correction for FVS: [metric_fmortmlt_fields.patch](patches/metric_fmortmlt_fields.patch).

### metric/clim/clin.f:404, 429, metric/clim/clauestb.f:201 — trees per hectare of AUTOESTB, and its column in the climate report (BC)

The number of trees is divided by `ACRtoHA` (0.4047) and not by `HAtoACR` (2.471): 6.1 times too many trees are added. The echo multiplies by `ACRtoHA` and so prints the number of the card. Its field, F6.2, is too narrow for a corrected number of 1,000 or more, thus also for the default; the correction makes it F8.2. The column of the report on climate
effects, whose heading in the metric version is per hectare, prints the number per acre.

- Independent evidence: `PLANT` and `NATURAL` (metric/strp/esin.f) divide trees per hectare by `HAtoACR`. The default of the model is 500 trees per acre (clim/base/clinit.f:40), which are 1,235 per hectare; on the card this number acts as 7,540 per hectare.
- Best argument for the present code: none was found; reader and echo cancel each other, so that the fault cannot be seen in the report.
- Run: with 988.42 trees per hectare, which are 400 per acre, BC has 3,204 trees per hectare in 2027, corrected 1,742. The column shows 60.6 per acre; corrected 149.7 per hectare.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `AUTOESTB` in BC with field 3, and the last column of the report on climate effects. Corrections for FVS: [metric_autoestb_units.patch](patches/metric_autoestb_units.patch), [clauestb_tph.patch](patches/clauestb_tph.patch).

### rd/rdin.f:1515 — WINDTHR takes its smallest number of stems per acre (BC)

The smallest number of stems that must be able to fall is compared with a sum per acre (rd/rdowin.f). The reader of the root disease model converts the areas, distances and diameters of its cards if `LMTRIC` is set, but not this number.

- Independent evidence: in the same file `RRINIT` divides its trees per hectare by `HAtoACR` (:672) and the `BBTYPE` cards their smallest density (:1587, :1714, :1810), which is the same kind of threshold for the same kind of event.
- Best argument for the present code: the field could be meant as a number in the whole stand. Then the program would have to use the area of the stand, which it does not.
- Run: with a windthrow of up to 19.8 stems per hectare possible, live FVS lets no tree fall from a limit of 8 on; corrected, from 20 on.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `WINDTHR` in BC. Correction for FVS: [metric_rdin_windthr.patch](patches/metric_rdin_windthr.patch).

### rd/rdin.f:2523 — DNSCALC converts an exponent (BC)

Field 4 is the slope of Reineke's line, an exponent without a unit. The reader divides it by 2.471 and by 0.3937, which multiplies it by 1.028.

- Independent evidence: the reader accepts values from -2.5 to -0.5, the range of an exponent, and the formula (rd/rdcsd.f:300) is the same in all variants and works with inches and acres; the echo names the value `SLOPE OF SDI FUNCTION`.
- Best argument for the present code: the unit of the index itself is converted elsewhere by the same two factors. They belong to the index, not to its exponent.
- Run: the default written on the card must give what the empty field gives. In live FVS the outbreak of `BBTYPE1` starts up to an index of 605 with the empty field and of 585 with -1.605; corrected, 605 with both.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `DNSCALC` in BC with field 4. Correction for FVS: [metric_rdin_dnscalc.patch](patches/metric_rdin_dnscalc.patch).

### metric/base/mcnvrt.f, opfind.f, oplist.f — values in PARMS( ) and in the list of activities (BC, ON)

An activity can have its values as `PARMS( )` instead of in fields. MCNVRT has the factors for both ways: OPFIND converts the values of `PARMS( )` with them, and OPLIST prints the values of all activities with them. The same number on the card and in `PARMS( )` must give
the same result. Of 46 pairs in BC and 44 in ON, 10 in each variant did not. Four faults:

1. MCNVRT finds the card by its option number, modulo 1000, in a list that ends at 115 (a computed `GO TO`). `THINMIST` (122), `THINRDEN` (124), `THINPT` (129), `THINRDSL` (136) and `THINQFA` (141) are above it and are not converted. The lines
   written for `THINQFA`, whose comment names it, stand at option 41, which is `MCDEFECT`: its first and fourth proportion of defect in `PARMS( )` were multiplied by 0.394 and the fifth by 2.47, and so was the number of the species.
2. `THINSDI` and `THINCC` have the factor of the diameters on fields 4 and 5 instead of 5 and 6.
3. OPFIND and OPLIST pass the first parameters of the whole store, not those of the activity, so that the units of `THINQFA` (trees or basal area) and of `SETSITE` (metres or percent) depended on another activity ([metric_mcnvrt_parameters.patch](patches/metric_mcnvrt_parameters.patch)).
4. `DEFULMOD` has factors for four of its thirteen values ([metric_mcnvrt_defulmod.patch](patches/metric_mcnvrt_defulmod.patch)), and the temperature of `SIMFIRE` is multiplied by 1/0.554 without adding 32, so that 20 degrees Celsius act as 36 degrees Fahrenheit
   ([metric_simfire_parms_temperature.patch](patches/metric_simfire_parms_temperature.patch); the list prints it without the 32 as well, and FVS says there that this is only close).

- Independent evidence: the reader of each card, in the same variant, converts the same values; and the entries of the other cards in MCNVRT agree with their readers.
- Best argument for the present code: `PARMS( )` could be meant in US units. MCNVRT, which exists only in the metric versions and is called for this purpose, and the 36 pairs that are right say the opposite.
- Runs: after the corrections all pairs agree, except `THINQFA` in BC with a class limit of exactly 10 cm, where the rounding of the constant decides on which side of the limit a tree lies. `MCDEFECT` with 0.5 in ON: 198 m3 per hectare in 1999 without the card, 189 with it, 191 with `PARMS( )`;
  corrected, `PARMS( )` gives 189 as well, and the card does not change. In BC, where the merchantable volume of the stand is corrected as well (see "BC and ON after the new cubic volumes of FVS"), 0.5 halves it, with the card and with `PARMS( )`. `SIMFIRE` with -10 degrees gives the fire of the card.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed in BC and ON: `PARMS( )` of `THINRDEN`, `THINRDSL`, `THINPT`, `THINQFA`, `THINSDI`, `THINCC`, `THINMIST`, `MCDEFECT`, `SIMFIRE`, `DEFULMOD` and of the cards above, and the values of these cards in the list of activities. Correction for the first two faults:
[metric_mcnvrt_options.patch](patches/metric_mcnvrt_options.patch).

### Units that are not clear, not changed

A stand density index as a target (`THINSDI`, `THINPT`, `THINQFA`) is read per acre, while `SDIMAX` and the reports are per hectare; `THINQFA` in ON divides it by 0.4047, which is wrong for either unit. A relative density (`THINPT`, `THINRDEN`, `THINRDSL`) is converted
like a basal area by two cards and not by the third. The coefficients of `CFVOLEQU` and `BFVOLEQU` in ON are used with inches and feet, although the echo says cubic metres. The canopy base height of `CANCALC` is not converted, and its echo names no unit. FVSjl does what FVS does.

## metric/vdbsqlite/dbssumry.f:184 — FVS_Summary_East_Metric is always empty (ON; 2026-12-31, repaired in 0.4.4)

The command that writes a row names the columns `MCuM, SCuM, NCuM, RMCuM, RSCuM, RNCuM`; the table is created a few lines above with `TCuM, MCuM, CCuM, RTCuM, RMCuM, RCCuM`. SQLite refuses the command, and FVS goes on without a message. The table had no row in 6 of 6 runs.

- Independent evidence: the CREATE command in the same routine, and the command for `FVS_Summary_Metric` a few lines below, which names the columns of its own table.
- Best argument for the present code: none; a table that is created and can never be filled has no purpose.
- Run: corrected, the table has a row for each row of the `.sum` file, with the same values.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `FVS_Summary_East_Metric` in ON has rows. Correction for FVS: [metric_dbssumry_east_insert.patch](patches/metric_dbssumry_east_insert.patch).

## metric/dbsqlite/dbsclsum.f:109 — FVS_Climate_Metric is always empty (BC; 2026-12-31, repaired in 0.4.4)

The rows go to `FVS_Climate`, a table that the metric version does not create, and the list of columns lacks the last one, for which there is a value, and its closing bracket. SQLite refuses the command, and the output of the table is switched off for the run.

- Independent evidence: the CREATE command of the same routine (`FVS_Climate_Metric` with `AutoEstbTPH`), and dbsqlite/dbsclsum.f, the US version, whose command names its own table and all of its columns.
- Best argument for the present code: none; as above.
- Run: 33 rows instead of 0.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `FVS_Climate_Metric` in BC has rows. Correction for FVS: [dbsclsum_metric_insert.patch](patches/dbsclsum_metric_insert.patch).

## BC and ON after the new cubic volumes of FVS (2026-12-31)

Commit 08e833b2 of FVS ("Fia vbc", 28 August 2025) gives every tree a merchantable volume and a sawlog volume of its own (`MCFV`, `SCFV`) and moves summary, cuts, economics and Event Monitor to these arrays. The files that BC and
ON have to themselves (canada/, metric/) were not changed with it. The five sections below are what is wrong there since then. The first three change results, and FVSjl has the corrected ones since 0.4.4; it had reproduced them before.
In the last two FVSjl was right already. The changes of the commit in the files that BC and ON link, and in the US versions of the files they have a copy of, were compared with those copies; volume/NVEL was not part of this.

FVS before the commit (its parent) gives an independent answer for the first three. With their patches together, the `.sum` file is that of FVS before the commit in all of 223 cases with and without cuts, fire, planting and extensions (130 in BC, 93 in ON); without them it differs in 150. The same holds for 180 cases with
minimum harvests, Event Monitor variables and text files of volumes (180 of 180). Tests: test/integration/test_metric_cards.jl (groups `minharv_*`, `volume*`), and the merchantable volume in the goldens of all tests of BC and ON.

### canada/bc/vols.f:167, canada/on/vols.f:311 — the merchantable volume of the stand is 0 (BC, ON; repaired in 0.4.4)

`VOLS` of both variants puts the merchantable volume of a tree into `WK1` only. Since the commit the summary, the cuts, `CHEAPO`, the restart file, the library and the Event Monitor read `MCFV`, which nothing sets there. So `MCuM` and `RMCuM` are 0 in every cycle, with them the mean annual
increment in BC (it is computed from that volume), `BMCUFT`, `AMCUFT` and `RMCUFT` in `IF` and `COMPUTE`, and the merchantable line of the stand composition in the main report, where all percentiles show the largest diameter and the total is 0.

- Independent evidence: the tree lists of the same run, which still read `WK1`, show the merchantable volume of each tree; the commit adds `MCFV(I)=` to `VOLS` of the US variants; FVS before the commit has the volume in all of these places.
- Best argument for the present code: BC and ON could have no merchantable volume of the stand on purpose. Then the tree lists would not have one either, and the heading `MERCH CU M` and the column `MCuM` would not be there.
- Run (BC, stand YSM029-271, no treatment): 0 in every cycle; corrected 2, 16, 52, 96, 147 and 195 m3 per hectare. The growth and the number of trees do not change, except where a `MINHARV` card or a condition of the Event Monitor uses the volume.

The routines for new trees (metric/strp/estab.f, esuckr.f) set `MCFV` and `SCFV` to 0 like those of the US variants; without it a new tree would take the volume of an earlier tree in its place.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: the results named above, in BC and ON. Correction for FVS: [vols_merch_volume_bc_on.patch](patches/vols_merch_volume_bc_on.patch).

### vbase/evtstv.f:362, 408 — the mean annual increment of ON uses another volume in every row but the last (ON; repaired in 0.4.4)

The commit takes ON out of the list of variants whose increment is computed from the total volume and the total removals, together with CS, LS, NE and SN. For those four it is right, because the commit moves their merchantable volume from column 4 of the summary to column 5. In ON column 4 is the
gross total volume as before.

- Independent evidence: metric/vbase/disply.f:516-520 computes the last row of the same column from the total volume for ON; FVS before the commit does it in every row.
- Best argument for the present code: the merchantable volume is the base in the other variants. Then the last row would have to follow it, too: the column would change its meaning in the last line of each table.
- Run (ON, stand 21769405010661, no treatment): 0.0 m3 per hectare and year in the first five rows, because the merchantable volume is 0, and 2.2 in the last; with this correction and that of the volume 2.0, 2.0, 1.6, 1.8, 2.1 and 2.2, as in FVS before the commit.

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `MAI` in the summary and the variable `MAI` of the Event Monitor in ON. Correction for FVS: [evtstv_on_mai.patch](patches/evtstv_on_mai.patch).

### vbase/cuts.f:408 — MINHARV compares its values with the wrong quantities (BC, ON; repaired in 0.4.4)

In the US variants the card has had five values since the commit, in a new order: basal area, total, merchantable, sawlog and board foot volume. `CUTS` reads the activity in this order in all variants. The card of BC and ON still has four: merchantable volume, board feet, basal area, total volume.

What a user of FVS sees, for the three values that BC and ON use:

| Card | Effect in FVS |
|---|---|
| a minimum basal area | no cut takes place, because the value is compared with the merchantable volume, which is 0 |
| a minimum merchantable volume | the value is compared with the basal area |
| a minimum total volume | the value is ignored |

- Independent evidence: the readers of the card, canada/bc/initre.f:2112 and metric/vbase/initre.f:2126, convert and print the values in the order of the card; metric/base/mcnvrt.f has the factors of the same order for `PARMS( )`; `CUTS` before the commit used it.
- Best argument for the present code: `CUTS` is shared, and an activity should have one layout. The commit changed the US card together with `CUTS`; the card of BC and ON cannot give the new layout, because it has no fifth value and prints other names.
- Run: a thinning with a minimum 10 percent below what it takes must cut like the thinning alone, and with 10 percent above like no thinning. For basal area, merchantable and total volume, with the card and with `PARMS( )`, all tables agree after the correction. Cycles with a cut
  in ten stands each (BC, ON), with only the volume corrected and with both corrections:

| Minimum | FVS | volume corrected | both corrected | FVS before the commit |
|---|---|---|---|---|
| basal area 3 m2/ha | 0, 0 | 10, 9 | 12, 9 | 12, 9 |
| merchantable volume 5 m3/ha | 3, 4 | 3, 4 | 7, 9 | 7, 9 |
| total volume 40 m3/ha | 16, 12 | 16, 12 | 7, 7 | 7, 7 |

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. Changed: `MINHARV` in BC and ON. Correction for FVS: [cuts_minharv_bc_on.patch](patches/cuts_minharv_bc_on.patch), to be used together with the correction of the volume.

### metric/vbase/disply.f:543 — every row of the summary after the first is shifted (BC, ON; FVSjl is not affected)

A row of the summary has had 22 values since the commit (`IOSUM(22,MAXCY1)`). The metric version of `DISPLY` still passes 20 as the length of a row to `SUMOUT`, which writes the `.sum` file, the printed summary and `FVS_Summary_Metric` or `FVS_Summary_East_Metric`. The second row then starts at the 21st value of the
first, and the shift grows by two values with every row: the column of the year holds other values of the summary.

- Independent evidence: the declaration in common/OUTCOM.F77, and vbase/disply.f, the US version of the same call, which passes 22.
- Best argument for the present code: none; the length of a row is not a matter of choice.
- Run: 20 stands (10 in BC, 10 in ON) with 20 and with 22. The first row is right in all 20; of the 100 rows after it none is.

FVSjl has never had this fault, and the reference programs for the tests contain the correction. Correction for FVS: [metric_summary_size.patch](patches/metric_summary_size.patch).

### canada/bc/initre.f:74, metric/vbase/initre.f:72 and four more — a card is read into arrays that are too short (BC, ON; FVSjl is not affected)

`KEYRDR` (base/keyrdr.f:33-41) reads twelve fields of a card since the commit and sets a value, a flag for blank fields and a text for each. The routines of BC and ON that call it still declare seven: both initre.f, metric/clim/clin.f, metric/strp/esin.f and metric/newmist/misin.f all three arrays,
metric/dbsqlite/dbsin.f the texts. Fields 8 to 12 are written over the variables that follow in memory.

- Independent evidence: `KEYRDR`, and the US versions of the same six files, whose arrays have twelve elements since the commit.
- Best argument for the present code: the cards of these variants have at most seven fields. That does not help, because `KEYRDR` sets the other five for every card, blank or not.
- Run: what is overwritten depends on the compiler. In the build used here (gfortran 16) it is the name of the keyword: none of 230 cases gets past its first card, which is reported as an invalid keyword. With twelve elements all run.

FVSjl has never had this fault, and the reference programs for the tests contain the correction. Correction for FVS: [metric_keyrdr_twelve_fields.patch](patches/metric_keyrdr_twelve_fields.patch).

## vbase/cuts.f:1669, 1671 — ECON prices the cubic volume of another tree (all US variants; repaired in 0.4.4)

**Economic results with a price or a cost per 100 cubic feet are wrong after a cut in FVS since August 2025 (commit 08e833b2) and in all versions of FVSjl up to 0.4.3. They must be calculated again.**

`CUTS` goes through the cut trees in the order of removal: `I` is the position in this order, `IT = IND2(I)` is the tree. For each tree it calls `ECHARV`, which adds up volume, revenue and costs. The board foot volume, the diameter and the number of the tree belong to `IT`. The cubic volume is
that of tree `I`: `CFVOLI = SCFV(I)` in CS, LS, NE and SN, `MCFV(I)` in the others.

| Affected | Not affected |
|---|---|
| `Mrch_Cubic_Volume` in FVS_EconSummary, in every run with ECON | trees, `.sum` file and all other tables, unless a condition of the Event Monitor uses an ECON value |
| revenue per 100 cubic feet, for whole trees and by logs (`HRVRVN` with unit 3 or 5) | revenue per tree and per 1,000 board feet |
| costs per 100 cubic feet (`HRVVRCST` and `PCTVRCST` with unit 3) | costs per tree, per acre and per 1,000 board feet |
| what follows from them: net present value, benefit/cost ratio, rates of return, value of forest and trees, cubic columns and number of rows of FVS_EconHarvestValue | |
| whether a cut is a sale or pre-commercial, where `PCTSPEC` measures it in cubic feet (unit 3), and with it all its costs and revenue, those per tree included (econ/eccalc.f:211) | |

- Independent evidence: until commit 08e833b2 (2025-08-28) the call passed `WK1(IT)`, the volume of the cut tree; the commit replaced it with `MCFV(I)`. The same commit writes `WK5(IT)=PREM2*MCFV(IT)` for the summary a few lines below. econ/echarv.f describes the argument as the "volume of passed tree".
- Best argument for the present code: `I` and `IT` are equal when the trees are cut in the order of the tree list. No cutting method guarantees this, and the other three values of the same call are those of `IT`.
- Run: 228 runs in the 22 US variants with a thinning from below and a price per 100 cubic feet (test/fixtures/tiered, `*_econ`). ECON's volume must be the removed volume of the summary (sawlog volume in CS, LS, NE and SN). It is in 8 of 119 removals without the correction and in all 119 with it. Revenue
  changes in all 112 runs that have any. In 13 the right revenue is 0, because the cut trees have no merchantable volume; in 98 of the other 99 that of FVS is too high, with a median of about 6 times the right amount. A thinning from below takes small trees, which FVS prices with the volumes of larger
  ones; in other cuts the error can go the other way.
- The only correction that agrees with the rest of the call is `IT`.

FVSjl had the same fault until 0.4.3. Correction for FVS: [cuts_econ_cubic_volume.patch](patches/cuts_econ_cubic_volume.patch).

## base/opnewc.f — the values that a PARMS( ) list leaves out (all variants; 2027-01-01, repaired in 0.4.4)

**Runs with a `PARMS( )` list that has fewer values than the card has fields give other results from 0.4.4 on, in FVSjl and in comparison with FVS.**

A field of a plain card that is left blank has a default. `PARMS( )` takes the place of fields 2 to 7, and its list can end before the last of them. `OPNEWC` stores the values of the list only. `OPGET` (base/opfind.f) gives the program that carries out the activity these values and their number. Most of these programs
do not look at the number and read the rest of their array as well: 0, or what an earlier activity has left there. FVSjl took 0.

| Example | Missing values | What they were | What a blank field means |
|---|---|---|---|
| `SIMFIRE 2026 PARMS(10, 1, 25)` | 4 to 6 | no mortality, 0 percent of the stand, season 0 | mortality of the model, 100 percent, season 1 |
| `PLANT 2026 PARMS(13, 300)` | 3 to 6 | survival 0 percent: the 300 trees are not there | survival 100 percent |
| `THINBBA 2026 PARMS(70)` | 2 to 6 | efficiency 0: nothing is cut | efficiency 1, all trees |
| `MORTMULT 2026 PARMS(0, 1.5)` | 3 and 4 | diameters 0 to 0: no tree | all diameters |

- Independent evidence: 1. The Event Monitor manual (Crookston 1990, INT-GTR-275, page 6), rule 4: "Supply all of the parameters used by the activity keyword. When the PARMS feature is not used, default values are supplied when a keyword field is left blank." Its example 3 calls a full list and a card with blank fields
  equivalent. 2. The readers of the 70 cards that accept `PARMS( )` have a default for every field that may be blank. 3. FVS's own test tests/FVSbc/StandStructure.key has `PLANT 0 PARMS(3,400,90)`, three values of six.
- Best argument for the present code: the manual asks for all values, so that a short list is a fault of the key file. FVS accepts it without a message, however, and the result then depends on which activities came before. No reader of a result can see that.
- Run: a stand of SO with a fire in 2026 has 82 trees per acre after it with the plain card, 82 with the full list and 119 with the short list, the same number as with a list that ends in zeros. Corrected, it has 82 in all three. The other three examples, in a stand of SN: the card and the full list agree, the short
  list does nothing, and corrected it does what the card does.
- Another correction would be to refuse a short list. It would stop the activity in key files that run today; the default is what the card itself says.

The correction completes the list in `OPNEWC`, before the expression is compiled, with the defaults that the card has in the variant, and the report names the fields:

    FIELDS  5 TO  7 HAVE NO VALUE AND ARE TAKEN AS BLANK.

A list without a value that the card needs, for example the number of trees of `PLANT`, is refused: the report says how many values are needed, and the activity is not done. Three rules follow the cards: the efficiency is that of the last `CUTEFF`; the sixth moisture is also the seventh;
the defaults of `PILEBURN` depend on the type of burn. In BC and ON the values have the units of the card. The number of values keeps its meaning where the program uses it (the second value of `THINPRSC`, the fourth of `FLAMEADJ`, the weights of `FUELMODL`). As before, no limits are applied to the values that are given (rule 3 of the manual).

**Divergence from stock FVS:** FVSjl has the corrected result since 0.4.4. All fields of a card have their default in one table (src/engine/card_defaults.jl), which the card, its text in the report and the list share. Test: test/integration/test_short_parms_lists.jl. Correction for FVS:
[opnewc_short_parms_lists.patch](patches/opnewc_short_parms_lists.patch).

## dfb/dfbmod.f:93, :111 — an outbreak in a stand without trees of 9 inches and more divides 0 by 0 (Douglas-fir beetle; 2027-01-01, repaired in 0.4.4)

`DFBMOD` takes the trees that an outbreak of the Douglas-fir beetle kills times `BADF9/BA9`, the share of Douglas-fir in the basal area of the trees of 9 inches and more. An outbreak that the user schedules
(`MANSCHED`) also comes in a stand without such trees: 0/0, and FVS with the insect models stops.

- Independent evidence: dfb/dfbmrt.f kills only trees of 9 inches and more, so there is nothing to kill; dfb/dfbprb.f:55 has the same quotient, and is only reached with a mean diameter of 9 inches and more.
- Best argument for the present code: an outbreak in a young stand makes no sense. But the card names a year, often one far ahead, and the user cannot know the diameters of that year; the model itself finds the other reasons not to act.
- Run: test/fixtures/sweep_trial, `F-IE-DFB-small_trees`, largest tree 8.3 inches: FVS stops; with the patch the report says 0.0 trees and the stand is that of the run without the beetle.

Correction for FVS: [insects_dfb_no_large_trees.patch](patches/insects_dfb_no_large_trees.patch); the programs with the insect models are built with test/fixtures/insects_repaired/build_reference.sh.

**Divergence from stock FVS:** the run goes on and no tree is killed. FVSjl up to 0.4.3 did not end in this case: it draws again until the number of trees is 0 or more, which 0/0 never is.

## vcovr/cvcbms.f:286 — COVER stops when all trees of a stand die in one cycle (western variants; 2027-01-01, repaired in 0.4.4)

`CVCBMS` takes the logarithm of the trees per acre. It returns before that when there are no tree records, but not when the records are there and all their trees have died: FVS then stops with SIGFPE. Seen with the climate model: a stand of canyon and
interior live oak, species without a column in the climate data, loses all 367 trees per acre in the first cycle.

- Independent evidence: the test at the top of the routine ("RETURN IF NOTREES OPTION IN EFFECT"); CVSUM multiplies the foliage of a tree by its trees per acre, which are 0.
- Best argument for the present code: after a thinning or a fire the density before it is used (`OLDTPA`), and then the logarithm is defined. Climate, root disease and `FIXMORT` are neither.
- Run: test/fixtures/sweep_trial, `F-NC-COVER-no_living_trees`, a `FIXMORT` of 1.0 for all trees and `COVER`: live FVS stops; with the patch the report has no foliage in that cycle and the run goes on.

Correction for FVS: [cover_no_living_trees.patch](patches/cover_no_living_trees.patch).

**Divergence from stock FVS:** the run goes on, and the cover report has no foliage in that cycle. FVSjl up to 0.4.3 had `NaN` there and stopped when the report was written.

## metric/base/evldx.f — Event Monitor values of BC and ON in another unit than their name says (2027-01-01, repaired in 0.4.4)

`EVLDX` loads the values of the Event Monitor and converts them to metric units with jump lists. The lists are older than the values: group 1 has 40 places for 60 values, group 2 has 25 for 38, group 4 has 25 for 50. A value behind the end of its list is loaded in US units, and some places have the factor of a
neighbour.

| Values | FVS | Corrected |
|---|---|---|
| `BCCF`, `LAT` | multiplied by 2.47 | as they are (percent, degrees) |
| `BHTWTBA`, `AHTWTBA`, `BMAXHS`, `AMAXHS`, `BMINHS`, `AMINHS`, `CRBASEHT` | feet (`BHTWTBA`: multiplied by 2.47) | m |
| `BDBHWTBA`, `ADBHWTBA`, `BGMD`, `AGMD` | inches | cm |
| `ASDI`, `ASDIMAX`, `BSDI2`, `ASDI2` | per acre | per ha |
| `MAI` | ft3/acre | m3/ha |
| `CROWNIDX`, `TORCHIDX` | miles/h (`CROWNIDX`: multiplied by 0.3048) | km/h |
| `SNAGS(1,...)`, `SNAGS(2,...)`, `ACORNS(1,...)` | the factor of volume or weight | per ha, m2/ha |

- Independent evidence: the same quantity has the metric unit in another place of FVS, for every value in the table: its partner before or after the cut (`ACCF`, `BSDI`, `BSDIMAX`), the function for a part of the stand (`SPMCDBH`, `SUMSTAT`, `STRSTAT`), or the printed report (`FVS_PotFire`, the summary). The comment beside
  `ACORNS` says that the factor converts pounds, but kind 1 is a number.
- Best argument for the present code: an old keyword file may contain a limit that was found by trial. It does not hold for a value that differs from its partner by a factor: `ASDI` after a period without a cut is 40 percent of `BSDI`.
- Run: each value in a `COMPUTE` and in an `IF` with a limit between the number before and after the correction (test/fixtures/em_metric, cases `on_units` and `bc_units`): every `IF` decides differently. 400 of 400 numbers agree with the tables and reports in which the same quantity is printed.

Not changed, because the sources do not settle the unit: `ARDEN` and its use in `THINRDEN` (Curtis density multiplied by 2.47; in ON `BRDEN` was 3.309 and `ARDEN` 1.339 in a period without a cut), the board foot values of ON, and place 7 of `DBHDIST`. Always 0 in both variants: `BRDEN2`, and `BSCUFT`, `ASCUFT` and `RSCUFT`, whose unit the patch corrects as well.

**Divergence from stock FVS:** FVSjl has the corrected units (one table, `EV_VALUE_UNITS` and `EV_FUNCTION_UNITS` in src/engine/event_monitor.jl). Changed: `COMPUTE` and conditions in BC and ON that use one of these values. Correction for FVS: [metric_evldx_units.patch](patches/metric_evldx_units.patch).

## Values of the stand before (all variants; 2027-01-01, repaired in 0.4.4)

FVS keeps its arrays between the stands of one run. Three values of a stand came from the stand before it, so the result of a stand depended on its place in the keyword file.

### fire/base/fminit.f — the fuel model of a stand without trees

`FMCBA` fills `FMTBA`, the basal area by species, only if the stand has trees (fire/ws/fmcba.f:424-432). `FMCFMD` reads it in every stand to choose the fuel model (fire/bm/fmcfmd.f:132-139, and the other variants in the same way). `FMINIT` does not clear it. A stand that starts without trees has the fuel model of the species of the
stand before.

- Independent evidence: `FMCBA` clears the array itself before it fills it, so no value is meant to last; the same stand alone, or first in the file, has the default model of its cover type.
- Best argument for the present code: the cover type is kept on purpose when a stand loses its trees. That is another variable (`OLDCOVTYP`) and the same stand; the correction does not touch it.
- Run: six stands in each of 22 variants, first without trees alone, then after a stand with trees. After the correction 132 of 132 have the result of the stand alone; stands with trees and a stand that is cut down keep their results. Potential flame lengths change in WS and BM (test/fixtures/repairs1230, `stands_ws`, `stands_bm`).

**Divergence from stock FVS:** FVSjl starts each stand with an empty array. Changed: fuels and potential fire of a stand without trees at the inventory that follows a stand with trees. Correction for FVS: [fminit_species_basal_area.patch](patches/fminit_species_basal_area.patch).

### base/tremov.f, estb/estab.f and 24 more — the age mark belongs to the place in the list, not to the tree

`LBIRTH` says whether `ABIRTH` is the age of a tree at the inventory (base/intree.f:190-194), and the tree list prints `TreeAge` only with it (dbsqlite/dbstrls.f:207, 353). `TREMOV`, which moves a tree after a cut, moves `ABIRTH` and all other values but not the mark, and the routines that add a tree set `ABIRTH` and not the mark.
After a thinning an inventory tree loses its age, and a new tree gets one if its place belonged to an inventory tree, also of the stand before.

- Independent evidence: `TRIPLE` copies the mark with the tree (base/triple.f:82); `TREMOV` moves all other arrays of the tree, `ABIRTH` too.
- Best argument for the present code: none found; the mark has no other reader.
- Run: one stand of EM with a thinning in 2022 (test/fixtures/em_treeage): of 1,461 rows 64 change, all of them inventory trees that had lost an age of 110 to 143 years. Only `TreeAge` changes in the tree lists. Four stands of KT, UT, PN and WS that are thinned
  and planted (test/fixtures/repairs1230, age_*): planted trees and sprouts had the ages of the inventory trees whose places they took.

**Divergence from stock FVS:** in FVSjl the mark goes with the tree. Changed: `TreeAge`. Correction for FVS: [tree_age_input_mark.patch](patches/tree_age_input_mark.patch).

### vbase/initre.f, metric/vbase/initre.f, canada/bc/initre.f — the point number of a stand without trees

`INTREE` sets `IPVEC`, the numbers of the points, for the points that have trees (base/intree.f:338, 346). The tree list prints `IPVEC` of a tree's point as `ActPt` (dbsqlite/dbstrls.f:292, 442), and the report lists all points. In a stand without trees both show numbers of the stand before.

- Independent evidence: the same stand alone prints 0.
- Best argument for the present code: none found.
- Run: ten stands of KT in one file (test/fixtures/kt_match, `multi`): `ActPt` of a stand without trees was 2, the number of another stand, and is 0.

**Divergence from stock FVS:** FVSjl starts with no point numbers. Changed: `ActPt` and the list of points of a stand without trees. Correction for FVS: [initre_point_numbers.patch](patches/initre_point_numbers.patch).

## rd/rdpr.f:213 — the live merchantable volume of the root disease report is a sum of diameter growth (variants with the root disease model; 2027-01-01, repaired in 0.4.4)

`RDPR` sums `WK1` for the column `Live_Merch_CuFt` of `FVS_RD_Sum` and for the same column of the text report. `WK1` once held the merchantable volume of a tree. In the US variants the volume is now in `MCFV`, and `DGDRIV` fills `WK1` with the diameter growth of the last period (ie/dgdriv.f:138-142). The column is a sum of diameter
growth, and 0 in a stand without measured growth.

- Independent evidence: ie/vols.f:202-205, "WK1 array has been replaced with MCFV", with the old statement as a comment; the title of the column; `RDPR` uses `CFV`, the total volume, for the trees that die, four lines above.
- Best argument for the present code: none; no reader of a volume can want a growth. In the US programs this is the last reader of `WK1` that means the volume; the others carry, clear or compress the array.
- Run: 2,400 keyword files of 24 variants (the tiered tests): 415 numbers change, all in this column. In 1,125 ordinary runs of the 22 US variants the same column changes in 39 runs and nothing else. In one stand of TT the column was 0, 29, 263, 257 and is 510, 592, 599, 601 ft3/acre.

**Divergence from stock FVS:** FVSjl prints the volume. Correction for FVS: [rdpr_merch_volume.patch](patches/rdpr_merch_volume.patch). In BC it needs [vols_merch_volume_bc_on.patch](patches/vols_merch_volume_bc_on.patch), which fills `MCFV`; without that the column would be 0.

## base/gradd.f, canada/on/varmrt.f:245 — a tree record loses more trees than it has (all variants; 2027-01-01, repaired in 0.4.4)

`WK2`, the trees that die, can be larger than `PROB`, the trees of the record: after `FIXMORT` with a proportion above 1 and an option above 3, and in ON in ordinary stands. There `VARMRT` removes trees in several passes, and the last one takes `PROB` and not what the passes before have left. `UPDATE` has the limit
(base/update.f:73-76), so the living stand is mostly right. The root disease model, the snags, the carbon report, the tree list and the stand pictures read `WK2` before that. In very dense stands of ON the living stand is wrong, too: `MORTS` subtracts `WK2` to see how many trees are left,
gets less than nothing, and ends the search before the density limit is reached.

- Independent evidence: `UPDATE` sets the limit, and so does the fire model: "MAKE SURE WE ARE NOT KILL MORE TREES THAN WE HAVE!!!" (fire/base/fmkill.f:73-75).
- Best argument for the present code: the limit in `UPDATE` may have been meant to be the only one. Then the snags would hold trees that never stood.
- Run: 12 records of 20 trees per acre and a `FIXMORT` of 2.0 (test/fixtures/repairs1230, `limit_ie`): 120 trees of 60 became snags in one class, 373 of 193 in the total; the rows of the living stand do not change. `VARMRT` of ON called alone (test/fixtures/varmrt_search): of 231 cases 19 had records with more dead trees than trees, 185 records in
  all; after the correction none. 120 ordinary runs of ON: no summary changes. A stand of 950 records and 64,000 trees per hectare (test/fixtures/ontario, `ont_c950`): 852 trees per hectare after ten years, not 948.

The limit is at the start of `GRADD`. What writes `WK2` after it keeps the limit itself: dfb/dfbmrt.f:172 and rd/rdend.f:132 limit it to `PROB`, dftm/tmcoup.f:550 takes a share of `PROB`, and fire/base/fmkill.f:86 takes `FIRKIL`, which line 75 has limited to `PROB`.

**Divergence from stock FVS:** FVSjl has the limit in the same place, and ON uses the search of the other variants. Changed: dead trees, snags and carbon after such a `FIXMORT`; in ON the last digits of `MortPH`, and the number of trees in very dense stands. Correction for FVS: [mortality_limit.patch](patches/mortality_limit.patch).

## Reports of BC and ON (2027-01-01, repaired in 0.4.4)

### metric/vdbsqlite/dbssumry.f:600, 604, 620 — the net volume of the second summary table is 0 (ON)

`NCuM`, `TPrdNCuM` and `RNCuM` of `FVS_Summary2_East_Metric` are multiplied by 0.0. The commit that gave the table its metric units (bb5b5bf3, 2022-02-16) put the 0 where the US table has board feet. In ON the value is the net merchantable volume in cubic feet, which the summary file prints.

- Independent evidence: the name of the column; the first summary table and the `.sum` file of the same run have the value.
- Best argument for the present code: there are no board feet in a metric table. In BC the value is 0 before the factor, so the factor is not needed for that.
- Run: test/fixtures/repairs1230, `netvol_on`: 70.8, 95.1, 92.0 and 106.8 m3/ha instead of 0.

Correction for FVS: [dbssumry_net_volume.patch](patches/dbssumry_net_volume.patch).

### metric/vbase/disply.f:153, 163, 167 — species and total in the lines of the removed volume (BC, ON)

The line of the removed merchantable volume prints its four shares (`OSPMR`) beside the species of the removed total volume (`IOSPTV`), and in ON the line of the net volume prints the total of the merchantable volume.

- Independent evidence: vbase/disply.f:106 prints `OSPMR` with `IOSPMR`; the lines of the standing volume use the species and the total of their own.
- Best argument for the present code: none found.
- Run: 9 reports of BC and ON in test/fixtures/report change, only in these lines; a removal without any volume now has no species.

Correction for FVS: [disply_removals_bc_on.patch](patches/disply_removals_bc_on.patch).

### canada/bc/dgdriv.f:323, canada/on/dgdriv.f:295 — the site index of the calibration file is cut off (BC, ON)

`CALBSTAT` writes the site index of the site species as a whole number in feet. BC and ON cut the fraction off, all US variants take the nearest number. A site index in metres is almost never a whole number of feet.

- Independent evidence: the 21 US versions of `DGDRIV` with this line have `NINT`.
- Best argument for the present code: a cut off number is still in the class of the site index. No reader of the file uses classes.
- Run: test/fixtures/cheapo, `bc_site` and `on_site`: 19.7 m (64.6 ft) gives 65 and not 64, 17.9 m (58.7 ft) gives 59 and not 58.

Correction for FVS: [dgdriv_site_index_rounded.patch](patches/dgdriv_site_index_rounded.patch).

**Divergence from stock FVS:** FVSjl has the corrected reports.

## estb/esuckr.f:374, metric/strp/esuckr.f:361 — the sprout report divides 0 by 0 when no stump sprouts (AK, BC, CI, EM, IE, KT, ON; 2027-01-01, repaired in 0.4.4)

The last row of the sprout report has the mean height of all sprouts, a sum divided by `TPATOT`, the sprouts per acre. When stumps were counted but give no sprout, both are 0 and FVS stops with SIGFPE. Variants that link the two
files are AK, BC, CI, EM, IE, KT and ON; the others link strp/esuckr.f.

- Independent evidence: strp/esuckr.f:369-373, the same routine for the other variants, writes a mean height of 0 when `TPATOT` is 0; rows of single species are left out without trees in all three files.
- Best argument for the present code: none found. The row is written in any case, and its other value is then 0.
- Run: test/fixtures/sweep_trial, `F-IE-SPROUT-none`: cottonwoods cut in 2028, stopped at point 5 and restarted. The restart file has the number of stumps and not the stumps, so nothing sprouts (see the section on restarts). FVS stops; with the patch the row is 0 trees, 0 feet.

Correction for FVS: [esuckr_no_sprouts.patch](patches/esuckr_no_sprouts.patch).

**Divergence from stock FVS:** the run goes on. FVSjl up to 0.4.4 had the corrected result.

## canada/on/vols.f:197-202, ie/vols.f:311-316 — the logarithm of a pulpwood volume of 0 (MCFDLN; ON, CS, LS, NE, SN; 2027-01-01, repaired in 0.4.4)

`MCFDLN` gives the form correction of the cubic volume as a line in logarithms: EXP(b0 + b1*ALOG(volume)). In ON, CS, LS, NE and SN the volume is the pulpwood, merchantable minus sawlog volume, and it is 0 in a tree without pulpwood. VOLS has the test for 0
(`IF(TEMVOL .EQ. 0.) GO TO 20`), but behind the line with the logarithm. FVS stops with SIGFPE.

- Independent evidence: the test itself, which skips the whole correction for such a tree; the same lines for board feet test the volume first (canada/on/vols.f:262).
- Best argument for the present code: in a build without the stop at a division by 0 the logarithm is minus infinity, the exponential 0, and the test then skips the correction. So the order does no harm there. The makefile of FVS sets the stop.
- Run: test/fixtures/sweep_trial, `F-ON-MCFDLN-no_pulpwood` (`MCFDLN 0 0.10 0.98`): live FVS stops in the inventory year. The same program without the stop, and the one with the patch, run to the end.

**Divergence from stock FVS:** FVSjl tests for 0 first. The volumes are those of an FVS without the stop. Correction for FVS: [vols_form_line_log0.patch](patches/vols_form_line_log0.patch).

## metric/fire/vbase/fmpofl.f:689 — fire in a dense stand stops BC and ON (2027-01-01, repaired in 0.4.4)

The potential fire report decides at random which trees stand on a virtual plot: `IF (PRB(I).GT.1000. .OR. RAN .GT. EXP(-PRB(I)*PSIZE))`. The first condition is meant to avoid the exponential for many trees, but Fortran may evaluate both sides of an
`.OR.`, and does here: above about 3,500 trees per acre in one record the exponential underflows and FVS stops with SIGFPE. A record of seedlings often has that many.

- Independent evidence: fire/vbase/fmpofl.f:540-545, the same routine for the US variants, has the two conditions in an `IF` and an `ELSE IF`.
- Best argument for the present code: none found. Above 1,000 trees per acre the result is the same in both forms.
- Run: test/fixtures/sweep_trial, `F-BC-POTFIRE-dense`, a stand with 31,426 trees per hectare and the card `POTFIRE`. In a random sample of 42 runs of BC 3 stopped here. With the patch all run to the end.

Correction for FVS: [metric_fmpofl_dense_stand.patch](patches/metric_fmpofl_dense_stand.patch), the lines of the US file.

## Patches without a section of their own

Each keeps FVS from stopping. The two for calls with too few arguments also give a value to arguments that had none.

| Patch | What it does |
|---|---|
| [livecrash_organon_quad_underflow.patch](patches/livecrash_organon_quad_underflow.patch) | organon/mortality.f, QUAD1 and QUAD2, the line of the greatest density: after a heavy thinning a term with EXP gets too small for single precision, and after planting under few trees the result itself does; the build traps the underflow. The term is then far below the last digit of the sum, and the result is only compared with the mean diameter, so both become 0 (the second case since 0.4.4: `F-OC-QUAD1-planted` in test/fixtures/sweep_trial, a cut of 98 % and a planting the year after) |
| [livecrash_on_fmdout_fmsvl2.patch](patches/livecrash_on_fmdout_fmsvl2.patch) | metric/fire/base/fmdout.f and canada/on/vols.f: calls of FMSVL2 and CFTOPK with fewer arguments than the routines have (ON) |
| [livecrash_bc_dbstreesin_cftopk.patch](patches/livecrash_bc_dbstreesin_cftopk.patch) | the same kind of fault in BC: the calls of DBSTREESIN and CFTOPK |
| [livecrash_cr_woodland_bio_log0.patch](patches/livecrash_cr_woodland_bio_log0.patch) | volume/NVEL/fia_rm.f: the logarithm of a stem biomass of 0 for woodland species (CR) |
| [livecrash_varmrt_div0.patch](patches/livecrash_varmrt_div0.patch) | the first guard of the VARMRT search (division by a TEMSUM of 0, when no tree is left to kill; CS, LS, NE, SN); replaced by the guards of the VARMRT sections above |

## vbase/initre.f, option 96 (also metric/vbase and canada/bc) — a CRNMULT card with an empty multiplier means 0 (2027-01-01, repaired in 0.4.4)

CRNMULT multiplies the change of the crown ratio, or the crown ratio of trees that came without one. On the other multiplier cards an empty field 3 means 1, no change: `IF (.NOT.LNOTBK(3)) ARRAY(3)=1.0` for BAIMULT, HTGMULT, REGHMULT
and REGDMULT (vbase/initre.f:2363), MORTMULT (:2408) and FIXCW (:608). Option 96 has no such line, so the card is filed with 0. crown.f takes every value from 0 on (`IF(PRM(2) .GE. 0.0)CRNMLT(ISPCC)=PRM(2)`), although it starts with 1.0.

Measured in KT (stand with trees that have no crown ratio, CRNMULT with the year and the species only): the crown ratio of these trees is 0, the crown length 0, and FVS stops at the logarithm of 0 in the crown width (vie/cwcalc.f:1767).
With 1.0 the same run ends normally. Against it speaks that a 0 on the card is allowed and means that crowns do not change; that stays so, only the empty field is meant here.

Correction: the same line ahead of `CALL OPNEW (KODE,IDT,81,5,ARRAY(2))`. A PARMS list without the multiplier is completed with the same value (opnewc_short_parms_lists.patch).

**Divergence from stock FVS:** CRNMULT cards without a multiplier. Correction for FVS: [initre_crnmult_blank.patch](patches/initre_crnmult_blank.patch).

## Faults that were listed as unclear (all variants; 2027-01-01, repaired in 0.4.4)

These places were on the list of unclear behavior until 31 December 2026. Each was read again with the whole path of its values and compared with a second source: the publication of the equation, a sister routine, or a run
of another length. For these there is only one correction that fits. Those not listed here are either right, or questions to the developers ([Questions to the developers of FVS](#questions-to-the-developers-of-fvs-2027-01-01)).
The corrections of FMFINT, TOTHT, the crown ratio in the fire model, GROWTH, ponderosa pine in TT, the label of the CHEAPO file and the top height of FMPOFL are described at their own entries on this page.

| Place | Fault | What changes | Correction for FVS |
|---|---|---|---|
| bm, so, ec htcalc.f:70, :51, :108 | Douglas-fir: in the second term of the height curve the exponent 0.966998 stands inside the bracket, `1.0 - EXP(-0.022399*AG)**0.966998`. The source of the curve (Cochran 1979, PNW-RP-251) and the first term of the same statement have `(1.0 - EXP(...))**0.966998`. With the line as it stands the curve does not pass through the site index at its base age | height growth of Douglas-fir (BM, SO, EC) | [htcalc_douglas_fir_exponent.patch](patches/htcalc_douglas_fir_exponent.patch) |
| ak, op, vwc morts.f (GOTO 59) | The loop that looks for the trees to die runs again with other limits, but TA, the sum of the trees, is not set back to 0: the trees of the last species are counted twice, and fewer trees die than the density limit asks for | density mortality, and through it all later values, of dense stands (AK, OP, PN, WC) | [morts_trees_counted_twice.patch](patches/morts_trees_counted_twice.patch) |
| em, ie, kt htgf.f | The third copy of a tripled record gets the smallest growth of 0.1 ft after the scaling to the length of the cycle, the first two before it (or the reverse) | height growth of the third copy in cycles of other than 10 years, for trees that hardly grow (EM, IE, KT) | [htgf_lower_copy_minimum.patch](patches/htgf_lower_copy_minimum.patch) |
| ws/htgf.f:622 | Mountain-mahogany: the growth of 10 years is used for a cycle of any length, and HTGMULT and the calibration are not applied. Every other branch of the routine has the line | height growth of mountain-mahogany (WS) in cycles of other than 10 years, or with HTGMULT | [ws_htgf_mahogany_scale.patch](patches/ws_htgf_mahogany_scale.patch) |
| so/regent.f:629-630 | Small hardwoods: the diameter growth, already that of the cycle, goes through the conversion to the length of the cycle twice | diameter growth of small hardwoods (SO) in cycles of other than 10 years | [so_regent_hardwood_scale.patch](patches/so_regent_hardwood_scale.patch) |
| fire/vbase/fmcrowe.f | Weight of the unmerchantable bole of small trees: the piece below breast height is added as a volume, the pieces above it as a weight (`SG * TEMP / P2T`). Corrected in the eastern variants only; for the western ones see the [questions](#questions-to-the-developers-of-fvs-2027-01-01) | crown weights, fuels and carbon of small trees (CS, LS, NE, SN, ON) | [fmcrowe_bole_below_breast_height.patch](patches/fmcrowe_bole_below_breast_height.patch) |
| base/gradd.f:141-154 | The test whether a fire burned in this cycle includes the first year of the next one (`IY(ICYC+1)`), so a fire counts twice for the shrub cover: in its own cycle and in the one before | shrub and cover statistics of the cycle before a fire (COVER with the fire model) | [cover_fire_of_this_cycle.patch](patches/cover_fire_of_this_cycle.patch) |
| canada/fire/bc/fmcfim.f, metric fmpofl.f | The crown fire model gives the intensity in kW/m. It is divided by 3.28 and used as BTU/ft/min, and FMPOFL converts back with another factor; the flame length is taken from the column of the flame height | flame length, scorch height and intensity with USECFIM (BC, ON) | [bc_cfim_units.patch](patches/bc_cfim_units.patch) |
| fire/so/fmcons.f | Six slips in the consumption equations of Consume (Ottmar et al. 1985), which fire/ie/fmcons.f has right: the share of the 1-3 inch class is not set; its percentage is used as a fraction; 5.2 stands for 13.7; 0.57 for 0.057; `+ SQRT` for `* SQRT` in three lines | fuel consumption, smoke and mineral soil exposure of fires (SO) | [so_fmcons_consumption.patch](patches/so_fmcons_consumption.patch) |
| vbase/disply.f:392 | The mean annual increment of the last row of the summary leaves out the removals of the last cycle and the age that RESETAGE has set. A run with one more cycle gives another value for the same year | MAI of the last row, in runs with a removal in the last cycle or RESETAGE (all variants) | [disply_final_mai.patch](patches/disply_final_mai.patch) |
| base/fvs.f:439-454, clim/base/clmaxden.f:63 | Before the last row of the summary everything is computed again for the last year but BTSDIX, the maximum of the stand density index. The last row has that of the cycle before; planted bare ground has a maximum of 1 and a relative density of 600 percent after one cycle, where a run with one more cycle has 820 and 0.7 percent for the same year. CLMAXDEN would take the middle of a cycle that does not exist | `SDIMax` and `RDSDI` in the last row of FVS_Summary2 and the structure class of the last year (all variants) | [fvs_last_row_sdimax.patch](patches/fvs_last_row_sdimax.patch) |
| vdbsqlite/dbssumry.f:503-505, metric/vdbsqlite/dbssumry.f:639-643 | DBSSUMRY2 writes the row of a cycle at its end, when FORTYP has just computed the classes for the next row. The forest type was corrected in 2024 (97629f75: IOSUM(18,ICYC)), the size class and the stocking class were not, and the metric routine has none of it. FVS_Summary has other classes for the same year | `SizeCls` and `StkCls` in every row of FVS_Summary2 but the last, in BC and ON also `ForTyp` | [summary2_size_stocking_class.patch](patches/summary2_size_stocking_class.patch) |
| metric/vdbsqlite/dbssumry.f:406-407 | The last row repeats the accretion and the mortality of the last cycle. vdbsqlite/dbssumry.f has 0 there since 2024 (97629f75, "no accretion or mortality on last record") | `Acc` and `Mort` in the last row of FVS_Summary2 (BC, ON) | [metric_summary2_last_row.patch](patches/metric_summary2_last_row.patch) |
| canada/newmist/misin0.f | DMRMIN, the smallest tree in the mistletoe statistics, is not set; mistoe/misin0.f sets 1.0, and the report prints 0.0 for it | mistletoe ratings of stands with trees under 1 inch (BC) | [bc_mistletoe_minimum_dbh.patch](patches/bc_mistletoe_minimum_dbh.patch) |
| wsbwe/bwepdm.f:350 | `PCTK = ITRUNC(I)/NORMHT(I)` divides whole numbers, and it is the part of the height that is left. The equation needs the proportion that earlier top kill has taken; the same routine has it right a few lines on (KTK) | top kill of trees killed back before (western spruce budworm) | [bwe_earlier_topkill.patch](patches/bwe_earlier_topkill.patch) |
| wsbwe/bweest.f | A height class without host trees counts as defoliated in every budworm year, so the regeneration model sees an outbreak whatever DEFOL gives | regeneration in stands with the budworm model | [bwe_empty_class_defoliated.patch](patches/bwe_empty_class_defoliated.patch) |
| wsbwe/bwein.f:390 | `IS.GE.0.OR.IS.LE.3` is true for every number: a wrong file status passes. The values are 1 to 4 | the message for a wrong OPEN card in the budworm block | [bwe_open_status.patch](patches/bwe_open_status.patch) |
| base/svestb.f:248-254 | Stand visualization: the place of a new tree is drawn from the running sum of the trees, but the number of the record is stored in place of the sum | the plots in which new trees are drawn (SVS) | [svestb_running_sum.patch](patches/svestb_running_sum.patch) |
| rd/rdtim.f:36 | The sum of the trees of the third disease type is not set back to 0 | a line of the DEBUG text | [rdtim_third_disease_type.patch](patches/rdtim_third_disease_type.patch) |
| fire/ne/fmcba.f:214 | A stand without trees has size class 5, non-stocked. With a forest type from MODTYPE the row is `(type-1)*3 + 5`, which belongs to the next type; the table has a row for non-stocked stands | starting fuels of stands without trees and with MODTYPE (NE) | [ne_fmcba_bare_stand_fuels.patch](patches/ne_fmcba_bare_stand_fuels.patch) |
| canada/bc, metric/vbase initre.f | See the section on FIAVBC above | FIAVBC in BC and ON, PRMFROST in ON: refused with FVS01 | [bc_on_keyword_not_in_version.patch](patches/bc_on_keyword_not_in_version.patch) |
| estb, ie, ci espxcs.f | Probability of western hemlock: the effect of the site preparation is that of western redcedar, `FPRE(IPREP,7)`. Every other species, and hemlock in the sister routines, has its own index, 5 | number of hemlock seedlings after MECHPREP, BURNPREP or a fire (IE, KT, CI) | [espxcs_hemlock_site_prep.patch](patches/espxcs_hemlock_site_prep.patch) |
| rd/rdtreg.f:115 | The switch that lets SPORE cards be read is set back only in runs with a BORATE card: without one, only the first SPORE card acts | root disease with more than one SPORE card | [rd_spore_every_cycle.patch](patches/rd_spore_every_cycle.patch) |
| metric/newmist/misin.f:1377, canada/newmist/dmcycl.f | DMBCA, biological control of mistletoe: the card tests a variable that nothing sets and is always refused (FVS25); it files the activity of MISTHMOD (2004) where DMCYCL looks for 2010; and DMCYCL applies an agent in every year once one year is due | DMBCI with DMBCA (BC) | [misin_dmbca_schedule.patch](patches/misin_dmbca_schedule.patch) |

How much the two corrections of ordinary growth change was measured with FVS itself, with and without them, in 1,030 stands of the FIA database over 100 years: 217 stands change (EC 97 of 144, BM 83 of 135, SO 20 of 172, WC 11 of 145,
PN 4 of 141, OP 2 of 146, AK 0 of 147). The final volume changes by 0 to 0.2 percent in the median (PN 0.9, OP 1.9) and by at most 8.0 percent.

**Divergence from stock FVS:** FVSjl has the corrected results since 0.4.4; the third column says where. Tests: test_whole_runs.jl, test_tt_pp_height.jl, test_bc_dmtune.jl, test_insects_repaired.jl, test_tiered.jl.

## base/opfind.f:83-86 and its callers — a card whose PARMS( ) list cannot be computed is carried out with values that nothing has set (all variants; 2027-01-01, repaired in 0.4.4)

OPGET hands the values of an activity to the routine that carries it out. If they are a `PARMS( )` list, it computes them first (OPEVAL). When that fails, for example because a variable has no value yet, it returns at once with the
activity number -1 and without values: the message FVS21 says "ANSWER IS IGNORED". Many callers look at the number and go on with the next card (mults.f, resage.f, htgstp.f, ffert.f, esnutr.f, cuts.f, `FIXMORT` in morts.f). 68 calls in 56 files do not. They take the
values from their array, which is not set or still has those of the card before, and report the activity as done.

- crown.f of 23 variants (`CRNMULT`) and morts.f of BM, CA, CR, EC, NC, OC, ON, SN, SO, UT, WS and vls (`MORTMULT`)
- fmburn.f, fmmain.f, fmtret.f, fmusrfm.f, fmcfmd2.f: `MOISTURE`, `SIMFIRE`, `FLAMEADJ`, `DROUGHT`, `DEFULMOD`, `PILEBURN`, `FUELMOVE`, `FUELMODL`, `FUELTRET`, `FIRECALC`, `FMODLIST`, `FMORTMLT`; fmsalv.f: `SALVAGE`, `SALVSP`
- estab.f, esuckr.f, esaddt.f: `PLANT`, `NATURAL`, `SPROUT`, `ADDTREES`; sstage.f: `STRCLASS`; dmcycl.f (BC): `DMBCA`

The rule is that of OPGET's own description ("IACTK = -1 IF …") and of the routines that follow it. Seen in runs: with `CRNMULT 2 PARMS(0,XZ,0,999)` in SN, where XZ gets its value in cycle 5, FVS stops with an invalid number (the array holds
the bits of something else); a build that runs on reports the card as done in 2 cycles and has another basal area than the same run without the card.

Correction: `IF (IACTK .LT. 0) CYCLE` after these calls. The fuel cards (fmcba.f) and the models of insects, mistletoe and root disease take no `PARMS( )` and stay as they are.

**Divergence from stock FVS:** in FVSjl a card whose list cannot be computed does nothing and is not listed as done, for every keyword that takes a list. Correction for FVS: [opget_failed_list.patch](patches/opget_failed_list.patch). Test:
test_short_parms_lists.jl (each keyword, with the list and without the card).

## base/fvs.f:207 and :369 — MXDENMLT and CRNMULT with PARMS( ) take the variables of the stand as 0 in the first cycle (all variants; 2027-01-01, not patched, kept right in FVSjl)

`MXDENMLT 1993 PARMS(0.1+BBA/400)` in the first cycle: FVS computes 0.1000, as if the stand had no basal area. CRATET (fvs.f:207) fetches both cards: MXDENMLT in SDICAL (CLMAXDEN), CRNMULT in CROWN when a tree has no crown ratio. OPGET evaluates the expression there, but FVS fills the variables
of the Event Monitor only afterwards, with `CALL EVTSTV(-1)` (fvs.f:369, "initialize type 1 event monitor variables"). Until then they hold the 0 of the start of the program. Only YEAR, AGE and CYCLE are set earlier (fvs.f:189-191).

Evidence that the 0 is not intended:

1. The variables are described as "set in phase 1 and always known" (vbase/evtstv.f:69 and :249).
2. Other cards with the same expression get the stand in the same cycle: `SETSITE 1993 PARMS(0,100+BBA,0,0,0,0)` is done with 268.73, the basal area of the inventory, because GRINCR fetches it after EVTSTV(-1).
3. From the second cycle on MXDENMLT and CRNMULT themselves get a value of the stand.
4. FVS reports nothing: the activity summary shows the card as done, with 0.1000.

Could the 0 be right because the densities are not computed when the card is read? That explains the place of the call, not the card: it means the stand, and FVS knows the basal area of the inventory before the first cycle begins.

Measured in IE: MXDENMLT 0.1000, in FVSjl 0.5218 (basal area 168.7); `CRNMULT 1993 PARMS(0,0.5+BBA/400,0,999,0)` 0.5000, in FVSjl 0.9218.

There is no small patch: EVTSTV needs the volumes, which VOLS makes only after CRATET, and it calls RDCLS2, an entry of SDICAL, the routine that fetches MXDENMLT at that moment.

**Divergence from stock FVS:** MXDENMLT and CRNMULT in the first cycle with an expression that contains a variable of the stand. FVSjl takes the value of the inventory.

## volume/NVEL/r9clark.f:1516 — the board feet of a log of more than 120 inches are read behind the Scribner table (SN, NE, CS, LS; 2027-01-01, repaired in 0.4.4)

R9BDFT takes the factor of a log from `scrbnr(int(dib))`. The table has 120 entries (r9clark.f:1467), and nothing limits the diameter. A wider log gets whatever stands behind the table in memory.

Evidence that this is not intended: SCRIB, the Scribner table of the same library for all other equations, has `if(DIA .GT. 120) DIA = 120` (volume/NVEL/scrib.f:148). Could the larger number be right, because a wider log has more board feet? No: it does not come from the diameter at all.

Measured with a tree of 250 inches: in SN 21,414 board feet, corrected 9,416; in NE, CS and LS FVS stops. The inventory has no such tree. They come from data errors and from sprouts close to the end of their height curve (strp/esuckr.f:303).

Correction: the limit of SCRIB.

**Divergence from stock FVS:** board feet of trees whose logs are wider than 120 inches. FVSjl never had the fault. Correction for FVS: [nvel_r9bdft_wide_logs.patch](patches/nvel_r9bdft_wide_logs.patch). The reference programs for the tests do not contain it, because no test has such a tree.

## vbase/ptbal.f:82-154 — a point that a thinning has emptied keeps its old basal area (CI, WC, PN, OP; 2027-01-02, repaired in 0.4.4)

`PTBAL` computes PTBAA, the basal area per acre of each sample point, for the points 1 to NP, where NP is the highest number of a point that still has trees. When the
trees of the last points of a stand are all cut (or die), NP becomes smaller, and the points above it keep the value they had before. The next trees on such a point are
seedlings; they grow in `REGENT` before `DENSE` is called again, and the height growth of their first years depends on PTBAA (ci/regent.f:622-641; WC, PN and OP through
vwc/smhgdg.f:246). In a run with several stands the value can come from another stand: PTBAA is not cleared between stands either.

That this is not intended can be seen in three places: an emptied point with a lower number gets 0; without any trees in the stand all points are set to 0
(ptbal.f:72); and the other values per point (BAAA, PCCF, PTPA, PTPAA) are set to 0 for all MAXPLT points at the start of `DENSE` (dense.f:139-143).

Shown by runs: S248112 with the points 108 to 111 cut in 2000 and 600 seedlings planted in 2001 (test/fixtures/point_ba): PN has 54,012 board feet in 2040 instead
of 56,531, WC 23,997 instead of 25,138, CI 15,301 instead of 15,298. Found by a comparison that needs no second program: a stand that comes later in a run has to give the results it gives alone
(test/harness/sweep/alone.py); the second stand of CI-00731 had 2.1984 instead of 2.1993 inches mean diameter in 2038.

**Divergence from stock FVS:** in FVSjl a point without trees has the basal area 0. Correction for FVS: [ptbal_points_without_trees.patch](patches/ptbal_points_without_trees.patch).

## Values of the stand before in a later stand of a run (all variants; 2027-01-02, repaired in 0.4.4)

A run projects its stands one after the other in the same program, and the programs keep everything that no routine sets back. So a stand can give other results as the
second stand of a run than alone. Nothing in the documents says that the order of the stands matters, and nearly every value has a place where a new stand clears it
(GRINIT, FMINIT, ESINIT, CVINIT, RDINIT and others); the values below were forgotten there. Found by a comparison that needs no second program (test/harness/sweep/alone.py):
each later stand of a run is run alone, and every table has to be the same. Of the 1,558 later stands of 886 random runs 13 were not; with the corrections all are. The same holds for the 538
later stands of 275 runs with insect models. Values that a user sets for the whole run (RANNSEED, TREEFMT, SPCODES, REUSCORD and the like, files, units) stay.

| Where | What stays from the stand before | What it changes | Correction |
|---|---|---|---|
| fire/base/fminit.f | the number and weights of the fuel models, the fuel moistures and the down wood of the last fire, RFINAL, the output of MOREOUT and, in ON, the cards of CFIM | fuel model and flame length of a first fire, PotFire table, Event Monitor functions of a stand without a fire | [extension_values_of_earlier_stand.patch](patches/extension_values_of_earlier_stand.patch) |
| vbase/svstart.f | the habitat code, the maximum density, the canopy cover and the basal areas by species, which the first picture of a stand needs before they are computed | fuels and everything that follows from them, in stands with SVS pictures | [svstart_fuels_of_first_picture.patch](patches/svstart_fuels_of_first_picture.patch) |
| canada/bc/dgf.f, regent.f | growth coefficients, ATTEN and standard deviations of species that the new site unit has no values for | diameter and height growth in BC when the stands have different zones | [bc_site_unit_coefficients.patch](patches/bc_site_unit_coefficients.patch) |
| estb/esinit.f and its copies | slope, aspect, habitat, position and preparation of the sample points | plots that the new stand's cards do not describe | [extension_values_of_earlier_stand.patch](patches/extension_values_of_earlier_stand.patch) |
| covr/cvinit.f | all values of the cover tables and the number of species of SHOWSHRB | cover tables of a COVER card whose year does not come | the same |
| rd/rdinit.f, rdinitca.f | the switches of BBOUT, INFSIMS and SMCOUT | extra output for a stand that did not ask for it, rows of FVS_RD_Beetle | the same |
| oc/grinit.f, op/grinit.f | crown ratio, growth and mortality that ORGANON computed | growth of a stand for which ORGANON stops with an error | the same |
| ak/forkod.f | "forest code found" | the message and the region of a stand with an unknown forest code | the same |
| fire/cfim/cfim.cpp | the length of the plume's path, which only grows, and the last particle temperature | the ignition of the canopy with USECFIM; also from fire to fire within a stand | [cfim_plume_path_start.patch](patches/cfim_plume_path_start.patch) |
| metric/strp/estab.f | SUMPRB, set only when a species is in the tally | an extra column in FVS_Regen_Tally_Metric | [metric_estab_tally_probability.patch](patches/metric_estab_tally_probability.patch) |
| wsbwe/bweint.f, bwep1.f, bwep3.f | "first row printed" and the current year of the budworm tables 1 and 3 | rows that are missing from the budworm tables of a later stand | [insects_wsbwe.patch](patches/insects_wsbwe.patch) |

Measured, among others: in BC-01721 and BC-02431 (test_sweep_trial) tree growth, volumes, fuels and carbon of the later stand change; in NE-02121, BC-00201 and CI-00731 fuels, fires and carbon; in SO-00051 and BM-00891 FVS_RD_Beetle
has one and two rows more than the stand alone; in IE-budworm-2 the canopy table of the budworm model has 22 rows less, and two more tables lack rows.

**Divergence from stock FVS:** the second and later stands of a run in the cases above; each is now what it is alone. FVSjl up to 0.4.3 kept the same values from stand to stand as FVS.

## canada/bc/dgf.f:1948 — paper birch grows like the tree before it (BC outside the zones IDF and ICH; 2027-01-02, repaired in 0.4.4)

For paper birch and other hardwood (species 11 and 15) DGF has two equations, one for the zone IDF and one for ICH (`ELSEIF (INDEX(BEC%Zone,'ICH') .GT. 0)`). In the zones SBS and SBPS no branch applies, DDS is not set, and the tree takes the growth of the tree
computed before it, whatever its species and size. In a stand of birch alone this is an undefined value. Every other species without coefficients for a zone goes through the general equation with zeros, and the program says for both species, too: "the
re-parameterized model is not available". That all coefficients are 0 there makes the general equation the least growth.

Correction: `ELSE` in place of the test for ICH, whose equation is the general one. A run: the birch of the stand sbsmm (test_bcv2sei).

**Divergence from stock FVS:** diameter growth of birch and other hardwood in BC's zones SBS and SBPS. Correction for FVS: [bc_dgf_birch_outside_idf_ich.patch](patches/bc_dgf_birch_outside_idf_ich.patch).

## base/intree.f — a dead tree of a tree file has no decay code (all variants; 2027-01-02, repaired in 0.4.4)

INTREE gives a dead tree without a valid decay code the code 3 and a live tree the code 0. The test stands where a record of the database has been read, before the place where a record of a file is read. For a file, it therefore
uses the history code of the tree before, and the tree itself keeps what the array holds: 0, or the value of the stand before. A tree file has no field for the decay code at all.

Correction: the test comes after both ways of reading. A run: IE-deadfile (test_sweep_trial); the dead trees have the code 3 in FVS_FIAVBC_TreeList and its biomass.

**Divergence from stock FVS:** decay code and biomass of dead trees read from a tree file, with the FIAVBC tables. Correction for FVS: [intree_decay_code_of_record.patch](patches/intree_decay_code_of_record.patch).

## fire/base/fmcfir.f:84 — no spread rate without a canopy (all variants; 2027-01-02, repaired in 0.4.4)

FMCFIR computes the final spread rate RFINAL from that of the surface fire and the crown fraction burned. When the canopy has no bulk density it returns early, with RFINAL and the fire type of the fire before, or 0. FMBURN then computes the flame length
from RFINAL if the user gave a share of crowns burned (FLAMEADJ): 0, or a flame of another fire. Without a canopy there is only the surface fire; its rate is right there in the next lines (`RFINAL = SFRATE(FMOIS)` where no crown burns).

**Divergence from stock FVS:** flame length and scorch height of a fire in a stand without a canopy with FLAMEADJ. Correction for FVS: [fmcfir_no_canopy_spread_rate.patch](patches/fmcfir_no_canopy_spread_rate.patch).

## fire/vbase/fmpofl.f — POTSRATE(3) and POTSRATE(4) are 0 (SN, CS; 2027-01-02, repaired in 0.4.4)

The Event Monitor function POTSRATE gives the spread rate of the potential fire: 1 and 2 that of the surface fire, 3 and 4 the total one, in severe and moderate weather. FMPOFL stores RFINAL for 3 and 4, which FMCFIR computes. SN and CS have no crown fire model and do
not call FMCFIR, so RFINAL is 0. Without a crown fire the total rate is that of the surface fire, as in every other variant.

Runs: SN-potsrate, 0 in place of 16.6 and 7.4 ft/min; CS-potsrate, 0 in place of 11.8 and 3.6 (test_sweep_trial).

**Divergence from stock FVS:** POTSRATE(3) and POTSRATE(4) in SN and CS. Correction for FVS: [fmpofl_spread_rate_sn_cs.patch](patches/fmpofl_spread_rate_sn_cs.patch).

## canada/bc/varget.f — a run that is stopped and restarted loses its background mortality (BC in the zones ESSF, MS and PP; 2027-01-02, repaired in 0.4.4)

The mortality of these zones works with two sets of rates per species, GMULT_C and REIN_C, which `MORCON` computes at the start of a run from the site unit, the forest and
the site index (canada/bc/morts.f). They are not in the restart file, and `VARGET` does not compute them again, so after a restart both are 0 and no tree dies of anything
but crowding. The same run without a stop has the mortality; all other variants, and BC in the zones ICH, IDF, SBS and SBPS, continue a stopped run without a change.

Shown by a run: BC-00127 stopped after the cuts of 1993 and restarted has 3,031 trees per hectare in 2003, without the stop 2,307. With the correction both have 2,307,
and the other years agree too.

**Divergence from stock FVS:** in FVSjl a restarted run gives the results of the run without a stop. Correction for FVS: [bc_restart_mortality_rates.patch](patches/bc_restart_mortality_rates.patch).

## canada/bc/becset.f, canada/bc/varget.f — a run that is stopped and restarted loses the limits of large-tree growth (BC in the zones ESSF, MS and PP; 2027-01-02, repaired in 0.4.4)

In these zones the diameter growth of a tree is reduced between two diameters that depend on the subzone and the species, and is 0 above the second one (`SEIMORT`, called by dgdriv.f). The
index of the subzone, JBECY, is in a common block of its own (/BECREF/, "need to remember this between calls") that is not in the restart file. After a restart it is 0, and `SEIMORT` then
returns without a reduction: the largest trees grow on.

Shown by runs: in BC-00278 (MSdk) a tree of 62.48 cm grows by 0.00002 cm in the cycle after the stop point without a stop, and by 0.23 cm after a restart. Four random runs with a stop (BC-00127, BC-00278, BC-00449
and BC-00669) differ from the same runs without one; with the correction all tables and reports agree.

**Divergence from stock FVS:** in FVSjl a restarted run gives the results of the run without a stop. Correction for FVS: [bc_restart_subzone_index.patch](patches/bc_restart_subzone_index.patch), which finds the
index again from the name of the site unit, as `BECSET` does.

## base/opadd.f OPCOPY, wsbwe/bwedr.f — an activity that is scheduled in the course of a run has the wrong place in the list (all variants; 2027-01-02, repaired in 0.4.4)

Every activity has a place in the list (1 to 1,000) and a running number (ISEQ). The running number of a finished activity counts from ISEQDN, so that the activity summary
lists what was done in the order it was done; the change note of 2005-05-05 says so. Two routines do not take the next number. `OPCOPY`, which root disease uses to schedule its
bark beetles again, sets ISEQ to the place in the list; the budworm model sets no number at all for the year of an outbreak. Such an activity stands in the wrong place of the
summary, and activities of the same date can change places.

Shown by runs: IE-ins-6, EM-ins-8, KT-00151 and others; the lines of the bark beetles of root disease, and those of the budworm outbreaks, stand ahead of activities that were done earlier.
With the running number both are in the order of the work. No result of the stand changes.

**Divergence from stock FVS:** in FVSjl such an activity has the next running number. Corrections for FVS: [opcopy_running_number.patch](patches/opcopy_running_number.patch) and, for the
budworm model, [insects_wsbwe.patch](patches/insects_wsbwe.patch).

## vbase/prtrls.f:97, metric/base/prtrls.f, metric/vbase/prtrls.f — a tree list request takes values of the request before it (all variants; 2027-01-02, repaired in 0.4.4)

A tree list request has up to six values, and a request with fewer leaves the rest of the array TEM as the request before it filled it. So a second TREELIST card of the same year
without values prints the list of the first card once more: with its dead trees, its format and its unit. `OPGET` only writes the values that an activity has; the other callers
set the array to 0 before, or look at the number of values.

Shown by a run: ON-00800, with a list of the dead trees and an ordinary one in the same year.

**Divergence from stock FVS:** in FVSjl a request only has its own values. Correction for FVS: [prtrls_values_of_request.patch](patches/prtrls_values_of_request.patch).

## covr/cvin.f:248, :299, :341 — shrubs are calibrated twice (variants with COVER; 2027-01-02, repaired in 0.4.4)

The cover model can be fitted to measured shrubs in two ways: by layer (SHRBLAYR) or by species (SHRUBHT, SHRUBPC). `CVBCAL` takes one of them: when values by species are
there, it computes the factors from them and leaves the layers alone (covr/cvbcal.f:97). `CVBROW` applies the factors, which stand in the same arrays BHTCF and BPCCF for both methods, once
for each of the two switches (vcovr/cvbrow.f:851-869). With both kinds of cards in a run both switches are on, and every height and every cover is multiplied by its factor twice: a species
measured with half the predicted cover gets a quarter of it.

Shown by runs: IE-00550, KT-00041, CI-00741, CI-02361 and EM-00951, which have cards of both kinds.

**Divergence from stock FVS:** in FVSjl the method by species goes ahead of the one by layer, as in `CVBCAL`, and only one is applied. Correction for FVS:
[cvin_one_calibration_method.patch](patches/cvin_one_calibration_method.patch).

## base/svsnad.f — the picture of a fire does not end when a tree lost its top in the same cycle (all variants with SVS; 2027-01-02, repaired in 0.4.4)

A negative crown ratio is a mark: top kill, pruning, an insect or a fire has set the crown, and `CROWN` must leave it alone. `SVOUT` takes its size for a living tree and says why
(vbase/svout.f:422: "ICR can be negative when SVOUT is called during a fire or bug model call"). `SVSNAD`, which draws the trees that have died, uses the value with its sign in six places:
the crown ratio of the dead tree becomes negative, or a killed top gets a negative length. Most pictures then only lack the crown of the tree. During a crown fire, though, `FMSVTREE` draws flames from the base of the crown
upwards, in steps that depend on the crown ratio; with a ratio under -50 the steps lead downwards, the loop never reaches the top of the tree, and the program does not end.

Shown by runs: CR-ins-0 and CR-ins-1 (budworm or tussock moth and a fire in the same cycle) ran until they were stopped; with the correction they end after 2 seconds. Programs without insect models
have negative ratios after TOPKILL, HTGSTOP and fires.

**Divergence from stock FVS:** FVSjl takes the size of the crown ratio. Correction for FVS: [svsnad_negative_crown.patch](patches/svsnad_negative_crown.patch).

## covr/cvclas.f:320 — an all-aged stand without a dense crown layer gets the stage of another one (variants with COVER; 2027-01-02, repaired in 0.4.4)

`CVCLAS` looks for one layer, two layers or an all-aged stand and then takes the successional stage from a diameter DIAM. The last block is meant for the stands in which no layer dominates: its comment says "the stand is
all-aged, set DIAM equal to the RMSQD of 3 densest 10' layers". The test in front of it (`IF (TEST .LT. 0.20) GO TO 185`) leaves out exactly the stands that the comment names, those whose densest layer has less than 20 percent
of the crown area. They reach the stage equations with a DIAM that has no value.

Shown by a run: BM-21-64 gets stage 7 (saplings) from FVS and 8 (poles) with the diameter of the comment.

**Divergence from stock FVS:** FVSjl computes DIAM as the comment says. Correction for FVS: [cvclas_all_aged_diameter.patch](patches/cvclas_all_aged_diameter.patch). Upstream draft: fvs-266.

## fire/vbase/fmburn.f:287-289 — SIMFIRE with PARMS can burn more than the whole stand (all variants; 2027-01-02, repaired in 0.4.4)

`FMIN` limits three values of a SIMFIRE card: the mortality code to 0 or 1, the share of the stand that burns to 0-100 percent, and the season to 1-4. With `PARMS( )` the values are known only in the year of the fire, and
`FMBURN` takes them as they are. NE-51-18 has `SIMFIRE 2032 PARMS(0, 2, 10, 1, 150, 2)`: 1.5 times the dead wood is taken away, every pool becomes negative (-201 cubic feet of sound wood under 3 inches), and the cover of the
down wood, a power of the volume, is no number.

**Divergence from stock FVS:** in FVSjl the limits of the card also hold for `PARMS( )`. Correction for FVS: [fmburn_simfire_parms_limits.patch](patches/fmburn_simfire_parms_limits.patch). Upstream draft: fvs-267.

## canada/bc/initre.f, metric/vbase/initre.f — a case row written early keeps an empty stand and a weight of -1E25 (BC, ON; 2027-01-02, repaired in 0.4.4)

A message before `PROCESS` (and `DSNOUT`) writes the row of `FVS_Cases` at once, with the values of that moment. At `PROCESS` INITRE gives it the final stand identifier, sampling weight and groups: `CALL DBSCASE(2)` in vbase/initre.f:342, added in February 2025
("Lance's updates for cases table handling", #88). The two metric copies of INITRE did not get the call, although they compile the same DBSCASE. `SamplingWt` stays at the start value -1E25 (canada/bc/grinit.f:233, canada/on/grinit.f:274) and `StandID`
stays empty when the message came ahead of `STDIDENT`, so the tables of the stand cannot be found by its name.

Shown by runs: bc_early, bc_early_plots and bc_late in test/fixtures/dbscase, and ON-1312-14.

**Divergence from stock FVS:** in FVSjl the row gets the final values in BC and ON too. Correction for FVS: [bc_on_update_case_row.patch](patches/bc_on_update_case_row.patch). Upstream draft: fvs-269.

## kt/regent.f:386, :544 — a young stand with a mean height of 4.5 feet stops the program or disappears (KT; 2027-01-02, repaired in 0.4.4)

The diameter of a small tree depends on its height relative to the mean height of the largest trees, both above breast height: `RELH=(H-4.5)/(AH-4.5)`. In a stand of seedlings measured at 4.5 feet this is 0/0. The sister variants EM, IE and BC have a guard:
`IF (ABS(AH-4.5).LT. 0.01 ) THEN RELH=0.0` (em/regent.f:457, :865 and the same lines in ie and canada/bc). KT has the old line without it, in both places.

Shown by runs: 565 seedlings per acre of subalpine fir, 0.1 or 0.3 inch and 4.5 feet. FVSkt stops with SIGFPE; without the floating-point traps the stand has no trees after one cycle. IE and EM grow it normally. With the guard KT does too.

**Divergence from stock FVS:** FVSjl has the guard in KT. Only these stands change. Correction for FVS: [livecrash_kt_regent_mean_height.patch](patches/livecrash_kt_regent_mean_height.patch). Upstream draft: fvs-270.

## Divisions by zero in organon/start2.f and base/cutqfa.f, and other numeric stops (2027-01-02)

Official FVS is built with floating-point traps and stops at a division by zero or an invalid number. In the trial of 5,891 runs, 105 passed only when the traps were off. All were run again with the trap for underflow alone off:
77 then run to their end. The other 28 stop in the places below.

| Place | What happens | Result |
|---|---|---|
| organon/start2.f, CALTST | In an extremely dense stand all predicted crown ratios of a species are 0, and the calibration is 0/0 | Corrected: no calibration, factor 1 ([livecrash_organon_caltst_zero.patch](patches/livecrash_organon_caltst_zero.patch)) |
| base/cutqfa.f:195 | THINQFA without a tree in any diameter class and a target of 0 divides 0 by 0 | Corrected: nothing is cut ([livecrash_cutqfa_empty_classes.patch](patches/livecrash_cutqfa_empty_classes.patch)) |
| ak/regent.f, canada/on/volont.f, covr/cvclas.f, fmburn.f | See the sections of these files | Corrected |
| fire/base/fmcwd.f:122, canada/bc/regent.f:1405, oc/dgf.f:406, op/dgf.f:486, fire/vbase/fmpofl.f:604 | The logarithm of 0 is minus infinity. Each result has its right limit: everything decays, no growth, the lower bound of the growth, certain torching for a crown that reaches the ground | Right; FVSjl goes on |
| canada/bc/regent.f:1939, estb/estime.f:60, base/ffert.f | The value is discarded afterwards, or only DEBUG prints it | Right; FVSjl goes on |
| kt/dgdriv.f:206, metric/vbase/disply.f:432, volume/NVEL/r9clark.f (r9cuft) | Input that is impossible: 324,000 trees per acre, a stand in US units read as metric, a stump of 20 feet under a tree of 17 | FVSjl goes on; the tables have no invalid number |

The first two corrections: upstream draft fvs-268.

**Divergence from stock FVS:** only where stock stops.

## canada/bc/regent.f — height growth of small trees in BC (zones SBS and SBPS, and the errors in IDF and ICH; 2027-01-02, repaired in 0.4.4)

In the version 3 zones of BC the height growth of a small tree comes from one of 27 sets of coefficients (`ST_COEF`). Sets 1-15, 19 and 20 are Temesgen's models for ln(growth), sets 16-18 and 21-27 Zumrawi's logistic models for the growth in cm:
`(CON + HT*H) / (1 + EXPMLT*EXP(HCCFL*H/CCFL + CCFSL*CCFS/CCFL))`. Five things were wrong:

1. **Lost minus signs (sets 21 and 23).** Set 21 (Douglas-fir) is set 16 again, and set 23 (spruce) is set 18: all other coefficients are the same, and the comments show that it is the same fit (n=55, MSE 266.7 cm**2, whose root is 16.33 cm; n=77, MSE 655.1, root 25.59 cm).
   Only HCCFL has another sign: 102.4 and 68.3412 in place of -102.4 and -68.3412. With the plus the growth goes to 0 as a tree gets taller: a Douglas-fir of 2 m in the open grows 0.0 cm in 5 years, with the minus 162 cm. The second sets for the same two species (22, 24) and the
   set for fir (26) have the minus. Patch: [bc_sbs_height_curve_sign.patch](patches/bc_sbs_height_curve_sign.patch).
2. **Centimetres taken as feet (sets 21-27).** The random error `ZZRAN*STG%SD` is added to a growth in feet. Sets 16-18 have their standard deviation in feet (0.536 ft = 16.33 cm, 0.643 = 19.6 cm, 0.840 = 25.59 cm), sets 21-27 have it in cm: 16.33 to 78.89. So a tree gained up to 16 to 79 feet in one cycle by chance, or nothing.
   This hid the first fault, because the trees did grow. Patch: [bc_sbs_error_units.patch](patches/bc_sbs_error_units.patch).
3. **The zone decides on the form of the model, not the set.** SBS has borrowed sets for pine and hardwoods from IDF (6, 19, 20; the comments say so). They are models for ln(growth), but in an SBS zone they went through the logistic formula: with EXPMLT = 0 that is `CON + HT*H` centimetres,
   -1.2 cm for pine and -0.2 cm for aspen. These trees did not grow. This is the other half of the fault in SBPS zones, whose logistic sets went through EXP() (section "V3 small-tree height" above). Now the set decides: a logistic one has a multiplier. Patch: [livecrash_bc_sthgzone.patch](patches/livecrash_bc_sthgzone.patch), new version.
4. **The error of the models for ln(growth).** REGENT adds `ZZRAN*SD` in feet for all sets. The comment at the coefficients says that the error term of Temesgen's models "is applied before exponentiation" and that Zumrawi's are "additive to the predicted height growth"; the one at the error says that "V3 SBS uses additive error".
   The standard deviations of the sets 1-15 are those of ln(growth), and the formula that these sets replaced (SEISTHG, still in the source) has its error inside the exponent as well. Now `HTGR1*EXP(ZZRAN*SD)`, as in the version 2 zones. Patch: [bc_sthg_log_error.patch](patches/bc_sthg_log_error.patch).
5. **The calibration uses another formula than the growth.** The growth has CCFL >= 36, "the minimum from the modelling dataset" (comment at :1334). The calibration, which compares the measured growth with the growth of the same model, divides by CCFL itself. Same patch as 3, as is an upper limit of the exponent, where
   EXP overflowed for tall aspen and the run stopped.

Shown by runs: 1,500 trees per hectare planted on bare ground at 0.3 m, mean height in m after 5 and 25 years, in brackets the tallest tree.

| Zone | Species | FVS, 5 years | FVS, 25 years | corrected, 5 years | corrected, 25 years |
|---|---|---:|---:|---:|---:|
| SBSdw1/01 | lodgepole pine | 5.6 (22.9) | 17.0 (26.9) | 1.7 (2.7) | 6.8 (9.0) |
| SBSdw1/01 | aspen | 6.3 (25.9) | 17.2 (43.2) | 2.0 (3.1) | 8.2 (9.9) |
| SBSdw1/01 | spruce | 2.0 (8.1) | 7.5 (13.9) | 0.5 (1.2) | 3.7 (6.5) |
| SBSdw1/01 | Douglas-fir | 1.4 (5.3) | 5.6 (12.5) | 0.6 (1.2) | 5.2 (7.5) |
| SBSmk1/01 | Douglas-fir | 0.6 (1.2) | 5.2 (7.5) | the same | the same |
| SBSmk1/01 | lodgepole pine | 0.3 (0.6) | 0.3 (0.6) | 0.7 (1.0) | 2.6 (2.9) |
| SBSmk1/01 | aspen | 0.3 (0.7) | 0.4 (0.9) | 1.4 (2.3) | 6.1 (8.5) |
| IDFdk1/01 | lodgepole pine | 1.6 (2.0) | 8.2 (8.9) | 1.6 (2.7) | 8.2 (10.7) |
| ICHmw2/01 | Douglas-fir | 1.5 (1.9) | 8.6 (9.6) | 1.5 (2.5) | 8.4 (11.8) |

(For aspen in SBSdw1 the first columns are FVS with the guards of this folder; the official program stops with SIGFPE.) With the corrections Douglas-fir and spruce grow alike in SBSdw1/01 and SBSmk1/01, whose sets are the same model. In IDF and ICH the mean hardly changes, and the trees of a stand differ more.

**Divergence from stock FVS:** heights of trees up to 4 inches in BC's zones SBS, SBPS, IDF and ICH, and everything that follows from them. The zones ESSF, MS and PP do not change. Upstream draft: fvs-271. Four points of the same table are not clear and stay as in FVS: see the questions below.

## Questions to the developers of FVS (2027-01-01)

Here the source does not decide what is meant. FVSjl gives the result of FVS.

| Place | Question |
|---|---|
| ws/dgf.f:777-779 | The limit DDSMAX is computed after the growth has been stored, so it has no effect. Was the growth fitted with the limit or without it? |
| wpbr/brcmpr.f:172 | ITCAN of a compressed record is a sum weighted with the trees per acre, divided by the number of records. Should it be divided by the trees per acre, or not be weighted? |
| fire/vbase/fmcrowe.f:421-462, western variants | Small hardwoods: the weights by size class are formed by taking the bole (UMBTW) off the crown weight TTOPW. In the East the bole has been added to TTOPW before (:255-280). In the West it has not, and FMSVL2 gives it to the stem. So a part of the branches is counted as bole: an aspen of 5 inches and 30 ft has 53 percent of its crown weight in the class above 3 inches, where the equations for its branches give 0. With the piece below breast height as a weight, as corrected in the East, it would be 85 percent, and hardly anything would be left of the finest class. Should the bole be left out for these trees, and the tip above 4 inches too? FVSjl does what FVS does |
| fvsvol.f OCFVOL, twigcf.f (CS, LS, NE) | The fire model calls the volume routine without a tree, and IMC(0) decides on the class. Which class is meant? |
| strp/esuckr.f:303, estb/esuckr.f:307 and the metric copies | The diameter of a tall sprout is the inverse of the height curve, which has a pole: 145.8 inches just below it, 0.1 above. Which upper limit is meant? |
| base/apisubs.f:1183 (`fvsAddActivity`) | When a caller gives fewer values than the activity has, the routine that reads them keeps for the others what it read last (`MORTMULT` with two of four values: ca/morts.f:146-152). Should the call be refused, or the values of blank fields be taken? FVSjl takes 0. |
| canada/bc/initre.f, metric/vbase/initre.f, options 112, 129 and 141 | THINSDI, THINPT (with SETPTHIN 3) and, in BC, THINQFA pass a target given as stand density index on without a conversion, while `SDIMAX` and the reports of BC and ON have the index per hectare; ON multiplies that of THINQFA by 2.471. THINPT has no conversion for a relative density either. In which unit is the target given? |
| vdbsqlite/dbssumry.f:526-527 | In the row after a thinning `SDIMax` is the maximum after the thinning (ATSDIX), and `RDSDI` is the density after the thinning over the maximum before it (BTSDIX). Is the relative density meant to be over the maximum of the same row? |
| canada/bc/regent.f, ST_COEF(25) and (27) | Height growth of lodgepole pine and aspen in SBS and SBPS: HCCFL is +4.3821 and +273.3, while it is negative in all sets that can be compared (two others with a plus had lost their minus). With +273.3 a dominant aspen with no trees below it does not grow. Has the minus been lost here too? |
| canada/bc/regent.f, ST_COEF(21) to (24) | There are two sets each for Douglas-fir and spruce ("TODO: Model Set 1", "Model Set 2"). The first is used. Which one is meant? |
| canada/bc/regent.f:1345, :1833 | The comment says that the SBS models use the CCF in larger and in smaller trees. CCFL is the CCF of all other trees, the smaller ones included. Which one was the model fitted with? |
| canada/bc/regent.f, ST_COEF(6) and (19) | Both are for lodgepole pine in SBS. The first one is found first, so the one with the comment "SBS - borrowed from IDF (PL Intol)" is never used. Which one is meant? |
| canada/on/onsthg.f, groups 13, 21, 22 and 23 (white cedar; beech; ironwood and blue beech; black cherry) | The growth is a power of the height (exponents of 2.7 to 6.1), which gives practically nothing below breast height: planted at 1 foot, these five species have 2.2 to 3.0 feet after 55 years (0.1 foot per cycle, the lower limit in REGENT). Was the equation fitted to trees of 1.3 m and more, and what should smaller ones grow by? |
| wc/dgf.f, red fir | The comment in pn/dgf.f says "RED FIR EQUATION IS BAD (RESULTS IN 3" TREES 150' TALL)"; PN and OP have used the equation of noble fir since 2002. WC still has the old one: planted red fir is 52 to 57 feet tall with 3.3 to 3.9 inches after 55 years. Should WC change as well? |
