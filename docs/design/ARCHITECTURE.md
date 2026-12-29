# FVSjl architecture

_Last checked against the code on 2026-12-29 (465 files under `src/`)._

FVSjl is a Julia version of the Forest Vegetation Simulator (FVS), written new and not translated line by line. It covers all 24
geographic variants and aims to print the same values as the Fortran program. [PORT_STATUS.md](../status/PORT_STATUS.md) lists the
variants, the extensions and the known gaps.

This file explains how the code is laid out. To port a routine or add a variant, see [PORTING.md](PORTING.md). For the order of
work in one growth cycle, see [DECISION_FLOW.md](DECISION_FLOW.md).

## Where things are

| Path | Contents |
|---|---|
| `src/FVSjl.jl` | the module: includes every file in order, and the export list |
| `src/core/` | the stand state (`state.jl`), the tree list (`trees.jl`), random numbers (`rng.jl`), math functions (`fmath.jl`), coefficient loading, units |
| `src/engine/` | the growth cycle (`simulate.jl`), keyword handling (`keyword_dispatch.jl`), thinning, volume, regeneration, the event monitor, economics, climate, root disease, insects, landscape runs |
| `src/engine/fire/` | the Fire and Fuels Extension (FFE) |
| `src/io/` | reading keyword and tree files (`.key`, `.yaml`, `.tre`, `.csv`, SQLite); writing the `.sum`, the database tables, the main text report (`main_report.jl`, `echo_*.jl`, `report_*.jl`) and the text of the DEBUG keyword (`debug_*.jl`); error messages (`errgro.jl`) |
| `src/api/` | the command line of FVS, stop points and restart (`session.jl`), and the routines of FVS's library (`attributes.jl`, `tables.jl`, `library.jl`) |
| `src/variants/<name>/` | what differs per variant: 24 directories |
| `data/<name>/` | coefficient tables per variant (CSV), and `data/fire/` |
| `bin/` | the program `FVS` and three command-line tools, see [TOOLS.md](../guide/TOOLS.md) |
| `build/library/` | builds the shared libraries, see [LIBRARY.md](../guide/LIBRARY.md) |
| `deps/` | `fvsmath.f90`, a small Fortran library with `exp`, `log` and `pow` |
| `test/` | unit tests, integration tests, fixtures and the scripts that compare with live FVS |

## One stand, one state

Fortran FVS keeps its data in COMMON blocks, which are global variables that every subroutine can change. FVSjl has one
`StandState{V}` per stand instead (`src/core/state.jl`). It is the first argument of nearly every function. `V` is the variant.

| Fortran COMMON | Field of `StandState` | Type |
|---|---|---|
| `CONTRL`, `CONCHR` | `control` | `Control` |
| `ARRAYS` | `trees` | `TreeList` |
| `PLOT`, `PLTCHR` | `plot` | `PlotData` |
| `PLTCHR` species tables | `species` | `SpeciesData` |
| `CALCOM`, `HTCAL` | `calib` | `Calibration` |
| `PDEN` | `density` | `Density` |
| `OUTCOM`, `SUMTAB` | `out` | `OutputState` |
| `WORKCM` and per-tree work columns | `scratch` | `Scratch` |
| `RANCOM`, `ESRNCM` | `rng` | `FVSRng` |
| `ESCOMN`, `ESCOM2` and others | `estab` | `Establishment` |
| `DBSCOM` | `dbs` | `DbsState` |
| (`DATA` statements) | `coef` | `SpeciesCoefficients`, read from CSV |

The extensions have their own fields. Each is `nothing` until its keyword is read:

| Field | Extension |
|---|---|
| `fire` | Fire and Fuels |
| `econ` | economics |
| `climate` | Climate-FVS |
| `mistletoe` | the spatial mistletoe model of BC |
| `root_disease` | Western Root Disease |
| `dfb`, `dftm`, `mpb`, `wsbwe`, `wwpb` | insect models |
| `wpbr` | white pine blister rust |
| `cover` | cover and shrubs |
| `svs` | stand visualization files |

What follows from this:

- Separate runs share no changing data, so they can run on separate threads (`test/integration/test_parallel.jl`).
- Stands **of one keyword file** are not independent. FVS carries some COMMON values from one stand to the next, and FVSjl does the
  same: `StandReader` in `src/engine/init.jl` reads the stands one at a time and hands values on.
- A test can build a state, call one function and check the result.

What is still global: coefficient tables that are loaded once and then only read, the addresses of the math functions, the counter
of the clock seed (`RANNSEED 0`), and two task-local switches that tests use.

## Small formulas, larger steps

A formula is a plain function of numbers that returns a number. A step function, whose name ends in `!`, loops over the trees,
calls the formulas and writes the results into the state:

```julia
@inline ln_dds(c, dbh, ba) = c.intercept + c.ldbh * flog(dbh) + c.ba * ba    # formula

function diameter_growth!(s::StandState, v::Southern)                        # step
    t = s.trees
    for i in 1:t.n
        ...
    end
end
```

(Simplified; the real code is in `src/variants/southern/diameter_growth.jl`.)

## Tree list

`TreeList` holds one vector per attribute (diameter, height, species, …) and a count `n` of live records. The vectors are created
at the full size the variant allows (`variant_maxtre`): 3000 records, 4000 in BC, 6000 in ON. Work arrays live in `Scratch`, so
that the cycle does not create new arrays for each tree loop. `test/integration/test_allocation.jl` watches this.

## Variants

Each variant is an empty type, such as `Southern` or `InlandEmpire`. Functions such as `diameter_growth!`, `height_growth!`,
`mortality!` and `site_setup!` are declared in `src/variants/variant.jl` and have a method per variant. Julia picks the method from
the type of the state. `variant_from_code("SN")` turns a code or name into the type.

Several variants share code. For example `southern/` also holds routines that the other eastern variants use, the western variants
share one crown-dubbing routine (`src/engine/crown_init.jl`), one bark-ratio function (`variant_bratio`) and one size-cap
mortality function (`size_cap_mortality!`). The rule is one function per Fortran routine, with the differences between variants
inside or passed in.

The engine is not free of variant checks. Where the Fortran of one variant differs in the middle of a shared routine, the engine
tests the type (`s.variant isa …`). A new variant can therefore need changes in `src/engine/` as well.

## Matching the Fortran numbers

- Numbers are `Float32`, because FVS uses `REAL*4`. Where FVS uses `DOUBLE PRECISION`, `Float64`.
- `nint` rounds halves away from zero, like Fortran `NINT`. Julia's `round` does not.
- `flog`, `fexp` and `fpow` (`src/core/fmath.jl`) call the gfortran math functions through `deps/libfvsmath.so`. Julia's own `log`,
  `exp` and `^` can differ in the last digit, and such differences grow over cycles. The library is built from
  `deps/fvsmath.f90` on first use if `gfortran` is present. Without it FVSjl still runs, with Julia's functions, and can print
  slightly different values.
- `FVSRng` gives the same random numbers in the same order as FVS.

[FAITHFUL_ARTIFACTS.md](FAITHFUL_ARTIFACTS.md) lists code that looks odd but must stay as it is.

## Where FVSjl differs from FVS on purpose

FVSjl also reproduces FVS's faults, so that the numbers agree. It departs only where live FVS crashes, never ends, or uses a variable that was never set.
Each such place has a "Divergence from stock FVS" line in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

`run_keyfile` and `StandState` accept `faithful = true/false`. The value is stored in `control.faithful`, but no code reads it, so
`false` changes nothing today.

## Testing

The reference is live FVS: Fortran programs built from the current upstream source, one per variant
(`/workspace/.fvsup/oracles/FVS<v>_up`, see [CERTIFICATION_STATUS.md](../status/CERTIFICATION_STATUS.md), "Oracles"). Most tests compare with
stored output of these programs, so they run without them.

- `test/unit/` — single functions and small cases.
- `test/integration/` — full runs, the keyword cases, and the tiered suite (`test_tiered.jl`,
  [README](../../test/harness/tiered/README.md)).
- `test/harness/` — scripts that run live FVS to make or check references.

`/workspace/FVSjulia` ("Oracle A") is an older line-by-line Julia port of SN. Early tests used it through `test/oracle/oracle.jl`.
Live FVS takes precedence over it; its known faults are in [ORACLE_A_BUGS.md](../archive/audit/ORACLE_A_BUGS.md).

## Small standalone program

A small binary would need `juliac --trim` (Julia 1.12 or later). The code avoids what would prevent that, but nobody has built or
tested one yet.
