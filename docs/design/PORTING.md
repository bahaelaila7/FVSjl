# Porting guide: from Fortran FVS to FVSjl

_Last checked against the code on 2026-12-27._

How to bring a Fortran routine, or a whole variant, into FVSjl. Read [ARCHITECTURE.md](ARCHITECTURE.md) first for the layout and
[DOCTRINE.md](DOCTRINE.md) for the rules on proof.

## Where the truth is

1. The Fortran source of FVS: `/workspace/ForestVegetationSimulator`, with shared code in `base/`, `vbase/`, `common/` and
   `volume/`, and one directory per variant (`sn/`, `ie/`, …). A routine can exist in several directories; the variant's source
   list in `bin/` says which copy is built.
2. Live FVS: the built programs `/workspace/.fvsup/oracles/FVS<v>_up` (upstream `5fa2d247` with the patches in
   [patches/](../patches/)).

Do not take the truth from an older port. `/workspace/FVSjulia`, the line-by-line Julia port of SN, helps with reading but has
[known faults](../archive/audit/ORACLE_A_BUGS.md).

## Names

- Functions are in `snake_case`. A name that ends in `!` changes its arguments.
- Name the Fortran file and lines in a comment (`# sn/dgf.f:179`).
- State fields have readable names, with the COMMON name in a comment.
- Write a formula as a plain function, and the loop over trees as a separate `!` function.

## Types and arithmetic

| Fortran | Julia |
|---|---|
| `REAL`, `REAL*4` | `Float32` |
| `DOUBLE PRECISION`, `REAL*8` | `Float64` |
| `INTEGER` | `Int32` in the state |
| `LOGICAL` | `Bool` |
| `CHARACTER*n` | `String`; pad or trim where the width matters |

- Write `2.5f0`, not `2.5`. One `Float64` in a formula changes the result.
- Keep the Fortran order of operations and of sums. `a*b*c` and `a*(b*c)` round differently.
- `NINT(x)` is `nint(x)`. `INT(x)` cuts off the decimals. Integer division is `div`.
- `EXP`, `ALOG` and `**` are `fexp`, `flog` and `fpow` from `src/core/fmath.jl`; a `REAL` to an integer power is `fpowi`. `SIN`, `COS`, `TAN`
  and their inverses have versions there too. Plain `exp`, `log` and `^` can differ in the last digit.
- Random draws must happen in the same number and order as in Fortran. Never replace the generator.
- Sorting: use `_rdpsrt!` or the ports in `quickersort.jl` where Fortran calls `RDPSRT`. Ties come out in a particular order.

## Control flow

- Turn `GOTO` into loops, `if`, early `return` or small functions. Use `@goto` only where a rewrite would risk the order of
  events. Some ported sorts and mortality loops use it for that reason.
- Turn `ENTRY` points into separate functions.
- A `SAVE` variable becomes a field of the state. If it passes from one stand to the next in Fortran, hand it on in
  `StandReader` as well.
- A variable that Fortran reads before setting it: find out what the live program has there, and write it down in
  [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md).

## One function per mechanism

Before writing a function, search for an existing port of the same routine. Many variants share one (`variant_bratio`,
`size_cap_mortality!`, `msb_mortality!`, `spdecd`, `dub_dead_crowns!`). Add the variant's difference to it. Second copies drift apart.

## Coefficients

- Tables per species go into `data/<variant>/*.csv` and are loaded once (`load_species_coefficients`, `cached_coefficients`).
- Tables with another shape, such as habitat maps, can be `const` arrays in a file of the variant (example:
  `src/variants/kootenai/habitat_tables.jl`).
- Extract them from the Fortran `DATA` statements with a script (`tools/fortran_data_extract.py`, and the scripts in
  `tools/<variant>/`). Do not type them.

## Adding a variant

All 24 variants are in place. For another one:

1. `src/variants/<name>/<name>.jl`: the type, `variant_code`, `nspecies`, `coefficients`, cycle length, and `variant_maxtre` if it is
   not 3000.
2. `data/<name>/`: `species_coefficients.csv`, `species_translation.csv` and the other tables.
3. Methods for the functions declared in `src/variants/variant.jl`: `site_setup!`, `diameter_growth!`, `height_growth!`,
   `small_tree_growth!`, `mortality!`, crown and volume.
4. The `include` lines and the export in `src/FVSjl.jl`, and the code in `variant_from_code`.
5. The places in `src/engine/` and `src/io/` that test the variant type. `grep "isa Kootenai"` shows what such places look like.
6. The extensions its FVS program lacks: `ext_stub_keywords` in `src/io/errgro.jl`.
7. Test fixtures from its live program, including a tiered set ([README](../../test/harness/tiered/README.md)).

## Checking a port

1. Compare the smallest unit first: print the values inside a private build of the Fortran program and compare them with Julia's.
   Never change the shared programs.
2. Then compare whole runs: the `.sum` and every database table, through `run_keyfile`.
3. Add a test that reaches the new branch, with output of the live program as the reference.
4. Run the tests the change can affect, then the tiered suite. [DOCTRINE.md](DOCTRINE.md) has the details.
