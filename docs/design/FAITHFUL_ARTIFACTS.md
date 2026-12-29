# Code kept as it is in FVS, for equal numbers

_Last checked against the code on 2026-12-27._

FVSjl is an idiomatic Julia rewrite, but a handful of places deliberately reproduce the **exact
implementation** of the Fortran FVS rather than the canonical CS/math idiom. They are kept ONLY because
FVS's downstream numerics are sensitive to their exact behavior, so modernizing them would break
byte-for-byte agreement with the oracle — even though the modern version would be cleaner and just as
*correct* in the forest-science sense.

This file catalogs every such artifact: what it is, the canonical alternative, why it's kept, and
**whether it is bit-validated** (we KNOW it matters) or merely conservative.

Categories:
- **FAITHFUL ARTIFACT** — verbatim port; changing it demonstrably breaks bit-exactness vs the oracle.
  Keep until/unless the bit-exact-vs-Fortran goal is dropped.
- Two former categories are empty now. Last-digit differences of `exp` and `log` were removed by calling the Fortran
  math functions (item 9), and the one stand-in formula was replaced by the FVS one (item 10).

---

## 1. RNG — Park–Miller multiplicative LCG  ·  FAITHFUL ARTIFACT
`src/core/rng.jl` (`rann!`, `esrann!`, `ranseed!`, `rannput!`)

- **What:** a Park–Miller minimal-standard LCG, multiplier `16807`, modulus `2³¹−1`, two independent
  streams (main + establishment, seeded 55329; the picture files have a third, `svrann!`). Each `rann!` is one LCG step returning a Float32 in (0,1).
- **Canonical:** Julia's `Random` (Xoshiro256++ / MersenneTwister) with `rand()`.
- **Why kept:** every stochastic result (diameter-growth serial correlation, mortality kill distribution,
  tripling perturbation, establishment heights) consumes this stream in a specific order; matching FVS
  bit-for-bit requires the identical LCG sequence. A modern PRNG would give statistically-equivalent but
  byte-different results.
- **Validated:** yes — the whole snt01 growth/mortality trajectory is bit-exact only with this stream.
- **Cost of keeping:** the LCG is a known weak generator (short period 2³¹, serial correlation); fine for
  this purpose because we are *reproducing* FVS, not generating high-quality randomness.

## 2. Normal draw — BACHLO composite rejection (Tocher 1963)  ·  FAITHFUL ARTIFACT
`src/core/rng.jl` (`bachlo`)

- **What:** draws `N(xbar, stdev)` by Batchelor/Tocher's composite-rejection method — a specific
  accept/reject loop over uniforms from the LCG.
- **Canonical:** `randn()` (Ziggurat) scaled and shifted.
- **Why kept:** it consumes a *specific number* of LCG uniforms per draw and has specific rejection
  bounds, so it both (a) produces the exact deviate and (b) advances the shared stream by the exact
  amount — every later draw depends on that alignment. `randn` would desynchronize the entire stream.
- **Validated:** yes (coupled to #1).

## 3. Sort — `_rdpsrt!` Singleton/Sedgewick indirect quicksort (with `@goto`)  ·  FAITHFUL ARTIFACT
`src/engine/cuts.jl` (`_rdpsrt!`); the related sorts `rdpsrt!`/`iqrsrt!` are in `src/engine/quickersort.jl`. Other ported loops,
mostly in the variants' mortality and crown files, also keep a `@goto`.

- **What:** a verbatim port of RDPSRT (rdpsrt.f): middle-pivot Hoare-partition quicksort with an explicit
  64-deep stack, sorting an index permutation, descending. Uses `@goto` to mirror the Fortran control flow.
- **Canonical:** `sortperm(key; rev=true)` or `sort!`.
- **Why kept:** quicksort is **unstable** and this one's tie-order among equal keys is an *artifact* of the
  partition mechanics (no semantic meaning). But FVS's downstream IS sensitive to it: which of two
  equal-DBH lineages a from-below cut removes, and the post-thin physical record order that seeds the
  per-record DGSCOR/serial-correlation RNG traversal and tripling. A stable sort or a different quicksort
  would be equally *correct* but byte-different. (See the long comment at the function head.)
- **Validated:** yes — snt01 stands 2/3 post-thin trajectory depends on the exact tie-order.
- **Note:** here we reproduce an *accident* of the implementation, not a rule of the model.

## 4. Serial correlation — AUTCOR ARMA(1,1) + DGSCOR bounded-normal recurrence  ·  FAITHFUL ARTIFACT
`src/variants/southern/serial_correlation.jl`

- **What:** `autcor` computes ARMA(1,1) variance/covariance multipliers; `dgscor` perturbs each tree's
  `ln(DDS)` by `frm = exp(BACHLO(0,ssigma)·rhocp + rho·OLDRN_prev)`, a per-tree auto-correlated error with
  a **bounded redraw** (reject-and-redraw until the deviate is in range).
- **Canonical:** a standard AR(1)/ARMA simulation from a library, or vectorized `randn`-based noise.
- **Why kept:** the exact draw order, the bounded-redraw loop (which consumes a variable number of LCG
  uniforms), and the `OLDRN` carry-over across cycles must match. A last-digit difference in the input can change
  whether a tree is redrawn; that caused a small volume drift until the Fortran math functions were used (item 9).
- **Validated:** yes.

## 5. Rounding — Fortran NINT / add-0.5-and-truncate  ·  FAITHFUL ARTIFACT
`src/core/parameters.jl` (`nint`), `src/io/summary.jl` (`di`/`dt`), `src/engine/volume.jl`,
`src/variants/southern/crown_ratio.jl`, `src/engine/establishment.jl`, `src/engine/compress.jl`

- **What:** two distinct Fortran rounding idioms, both reproduced exactly:
  - `nint(x) = round(x, RoundNearestTiesAway)` — Fortran `NINT` (round half AWAY from zero).
  - `trunc(Int, x + 0.5)` — the `.sum`/report integer conversion (add 0.5, truncate toward zero) and the
    crown-ratio/normht `INT(x+0.5)` casts.
- **Canonical:** Julia's `round(x)` (round half to **even**, banker's rounding).
- **Why kept:** Julia's default ties-to-even differs from Fortran's ties-away exactly on the `.5`
  boundary; the `.sum` columns, crown-ratio integers (ICR), NORMHT, and Scribner board-foot all depend on
  the Fortran rule. One wrong tie-break flips a printed integer or a class boundary.
- **Validated:** yes (the `.sum` integer columns + crown-ratio are bit-exact).

## 6. Float32 / REAL*4 arithmetic throughout  ·  FAITHFUL ARTIFACT (pervasive)
the whole `src/` numeric engine

- **What:** every numeric kernel uses `Float32`, including *forcing* Float32 intermediates where Julia
  would otherwise promote to `Float64` (literals written `…f0`, explicit `Float32(...)` casts, e.g.
  `src/io/summary.jl:203` "Computed in Float32 to match FVS REAL*4").
- **Canonical:** `Float64` everywhere (Julia's default; faster on most hardware, more accurate).
- **Why kept:** Fortran FVS is `REAL*4`; the accumulated single-precision rounding is part of the answer.
  Promoting to Float64 changes the last bits of every transcendental and accumulation → different `.sum`
  values and different DGSCOR redraw outcomes.
- **Validated:** yes (foundational — the entire bit-exact result rests on it).
- **Cost:** Float32 transcendentals are not faster on x86, and Float32 is less accurate; we accept both to
  match the oracle.

## 7. Lookup search order — sequential / binary search matching Fortran  ·  FAITHFUL ARTIFACT (minor)
`src/engine/r8clark_vol.jl` (DIBMEN sequential, `_R8CF` binary search), `src/engine/volume_equations.jl`
(`_VOL_SNFIA` binary search)

- **What:** the volume-coefficient tables are searched with the Fortran's exact search (sequential for
  DIBMEN, binary for the keyed Clark/FIA tables).
- **Canonical:** a `Dict` keyed by (geoa, species).
- **Why kept:** when a key appears more than once or a boundary is ambiguous, the *which-row-wins* must
  match the Fortran's search; a `Dict` could resolve duplicates differently. (Low risk, but kept for
  safety since it's volume-critical.)
- **Validated:** yes (volume is bit-exact).

## 8. Fixed-iteration numerical solvers  ·  FAITHFUL ARTIFACT
the Pretzsch self-thinning line solver (`src/variants/southern/mortality.jl` `_pretzsch_tn10`, fixed
100-iteration loop + ±5 convergence band), the height↔DBH inversion (`_htdbh_dbh`), the establishment /
small-tree bounded-height redraw loops (`src/engine/establishment.jl`, `src/variants/southern/small_tree_growth.jl`)

- **What:** Newton/secant/bisection-style loops with FVS's exact iteration cap and exact convergence
  criterion (e.g. "stop when |diff| ≤ 5").
- **Canonical:** `Roots.jl` / a library solver to a tight tolerance.
- **Why kept:** two reasons — (a) the *converged value* is the FVS value only at FVS's tolerance (a tighter
  solve gives a slightly different number); (b) the redraw loops consume LCG uniforms, so their exact trip
  count keeps the RNG stream aligned (#1/#2).
- **Validated:** yes.

## 9. Math functions: `exp`, `log`, `^`, `sin`, …  ·  FAITHFUL ARTIFACT (pervasive)
`src/core/fmath.jl`, `deps/fvsmath.f90`

- **What:** `fexp`, `flog` and `fpow` call the gfortran functions through a small library; `fsin`, `fcos` and others call glibc;
  `fpowi` repeats gfortran's integer power. The order of operations follows the Fortran.
- **Canonical:** Julia's `exp`, `log`, `^`, and any order of terms.
- **Why kept:** Julia's functions can differ from Fortran's in the last digit. In June 2026 this was thought to be unavoidable. With
  the library it is not.
- **Limit:** without `gfortran` the library cannot be built. FVSjl then uses Julia's functions and can print slightly different values.
- **Validated:** yes (the tiered suite has no differences).

## 10. Normal distribution in the torching probability  ·  FAITHFUL ARTIFACT
`src/engine/fire/fmpofl.jl` (`_pofl_nprob_upper`)

- **What:** the rational formula of `FMPOFL_NPROB` (Adams 1969, Algorithm 39), which gives the upper tail.
- **Canonical:** a library function for the normal distribution.
- **Why kept:** the table `FVS_PotFire` prints the result. An earlier version used a different formula (Abramowitz and Stegun 26.2.17).

## 11. Eigenvalues for COMPRESS  ·  FAITHFUL ARTIFACT
`src/engine/compress.jl` (`_ibm_eigen`)

- **What:** a port of `base/eigen.f`, an IBM routine of 1966 (Jacobi rotations).
- **Canonical:** `LinearAlgebra.eigen`.
- **Why kept:** `COMPRESS` groups the tree records by the eigenvectors. Another correct solver gives vectors with other signs or order,
  and so other groups. An earlier version used `LinearAlgebra.eigen` and accepted the difference.

---

## Summary table

| # | Artifact | File | Canonical alternative | Status |
|---|---|---|---|---|
| 1 | Park–Miller LCG RNG | core/rng.jl | `Random` (Xoshiro/MT) | FAITHFUL (validated) |
| 2 | BACHLO normal rejection | core/rng.jl | `randn` (Ziggurat) | FAITHFUL (validated) |
| 3 | `_rdpsrt!` quicksort + `@goto` | engine/cuts.jl | `sortperm`/`sort!` | FAITHFUL (validated) |
| 4 | AUTCOR/DGSCOR ARMA recurrence | southern/serial_correlation.jl | ARMA lib / `randn` noise | FAITHFUL (validated) |
| 5 | NINT / add-0.5-truncate rounding | parameters.jl, io/summary.jl, … | `round` (ties-to-even) | FAITHFUL (validated) |
| 6 | Float32 / REAL*4 everywhere | all of src/ | Float64 | FAITHFUL (validated, pervasive) |
| 7 | Fortran table search order | r8clark_vol.jl, volume_equations.jl | `Dict` | FAITHFUL (validated, minor) |
| 8 | Fixed-iteration solvers | mortality.jl, establishment.jl, … | `Roots.jl` to tight tol | FAITHFUL (validated) |
| 9 | gfortran/glibc math + expression order | core/fmath.jl | Julia's functions | FAITHFUL (validated) |
| 10 | `FMPOFL_NPROB` normal tail | fire/fmpofl.jl | library CDF | FAITHFUL |
| 11 | IBM `EIGEN` | engine/compress.jl | `LinearAlgebra.eigen` | FAITHFUL (validated) |

If equal numbers with Fortran were ever no longer needed, these items could be replaced by the usual methods. Until then, do not
"clean up" any of them.
