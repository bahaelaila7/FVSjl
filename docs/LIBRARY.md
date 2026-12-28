# FVSjl as a library

FVS can be driven by another program: `base/apisubs.f`, `base/cmdline.f` and `dbsqlite/dbstables.f` hold routines that start a run, stop it inside
a cycle, and read or change the stand while it stands still. The R package rFVS and Python programs use them through the shared libraries
`FVS<variant>.so`. FVSjl has the same routines twice: as Julia functions, and in shared libraries that can be loaded in place of the Fortran ones.

## From Julia

```julia
using FVSjl
ses = FvsSession(variant = InlandEmpire())
fvsSetCmdLine(ses, "--keywordfile=stand.key")
fvsSetStoppointCodes(ses, 2, 2020)              # stop point 2 of the cycle that holds 2020
while fvs_step!(ses) == 0                       # CALL FVS(rtnCode)
    fvsGetRestartCode(ses) == 100 && continue   # the end of a stand
    n = fvsDimSizes(ses).ntrees
    dbh = zeros(n); fvsTreeAttr(ses, "dbh", "get", dbh)
    special = Float64.(dbh .> 20); fvsTreeAttr(ses, "special", "set", special)
    fvsAddActivity(ses, 2020, 228, [0, 20, 1, 0, 0, 0])
end
```

The functions have the Fortran names and return the Fortran return codes. What Fortran returns through other arguments is the rest of the
returned tuple, or is written into the vector that is passed. `src/api/session.jl` has the run (command line, stop points, restart),
`src/api/attributes.jl` the attributes, `src/api/tables.jl` the output tables in memory; each function's documentation has its return codes.
`FVSjl.API_TREE_NAMES`, `API_SPECIES_NAMES`, `API_SVS_NAMES` and `API_FFE_NAMES` list the attribute names.

A session with `api = false` keeps none of what only the attribute functions need; the command line program runs that way.

Stop points: 7 after the keywords and before the calibration; 1 before and 2 after the first call of the event monitor in a cycle; 3 after the
cuts; 4 after the second call of the event monitor; 5 after growth and mortality are known and before they are applied; 6 before the
establishment. `fvsGetRestartCode` is 100 at the end of a stand. [COMMAND_LINE.md](COMMAND_LINE.md) has more on
stop points and restart files.

## The shared libraries

```
julia build/library/build.jl <output directory> [variant ...]
```

@BUILD@

The output directory then has

| | |
|---|---|
| `FVS<v>.so` | one small library per variant; it exports the routines by the names gfortran and `bind(C)` give them |
| `fvsjl/lib` | `libfvsjl.so` (FVSjl, compiled) with the Julia runtime, and `libfvsjl_call.so`, the C code between the two |
| `fvsjl/data`, `fvsjl/deps` | the coefficient tables and `libfvsmath.so` |

`FVS<v>.so` finds `fvsjl/` beside itself, so the directory can be moved as a whole. Neither Julia nor FVSjl's source is needed to use it.

Calling conventions are those of the Fortran library: `fvs_`, `fvstreeattr_`, … take the address of every argument and may be given the hidden
lengths of character arguments or not; `fvsTreeAttrC` and the others of that kind take C strings; `CfvsTreeAttr` … take `char **`, as R's `.C`
passes strings. The eight names of the Fortran library that begin with `fvs` or `Cfvs` but are not part of the API (`fvsvol_`, `fvsoldfst_` …) are not there.

@MEASURED@

### What the caller should know

- All FVS code runs in one thread that the library makes. Calls from several threads are taken one after the other.
- Several variants can be loaded in one process. Each has its own state, as with Fortran; they share the Julia runtime.
- Signals stay with the caller: Ctrl-C reaches Python when the running call returns, as with the Fortran library.
- The library must not be used in a child of `fork()` when the parent has used it before (`parallel::mclapply` in R, `multiprocessing` with "fork" in
  Python): it stops the child with a message. A child that makes the first call itself is fine, so is "spawn".
- A process can hold one Julia runtime. The library cannot be used beside JuliaCall or juliacall in the same process.
- An error inside FVSjl is printed on standard error and ends FVS with return code 1.

### rFVS

R was not available, so rFVS itself has not been run with these libraries. Its source is not in the FVS repository either. What was checked: the
library exports every API name of `FVSie.so` as `bin/makefile` builds it, and the calls of `tests/APIviaR/Rapi.R` have counterparts in the scripts of
`test/fixtures/api`, which were run through Python's `ctypes` with all three calling forms.

## Differences from the Fortran API

- **Strings of the caller are left alone.** `fvsTreeAttr` and the other attribute routines write a null character into the `name` and `action` they
  are given, one place behind the length (`FVS_SOURCE_BUGS.md`, "Strings of the caller"). A C caller with string literals crashes there. FVSjl does not write.
- **`wk6`** is a work array. In Fortran it holds what the last routine left in it. FVSjl returns what the caller has set for the cuts of the
  current cycle, and otherwise 0.
- **`fvsCutNow`** (shares in `wk6`, then `THINPRSC` with the cut code -1) works as in FVS when it is the only thinning of the cycle. In FVS the -1 also
  stays in force for thinnings of another kind that follow in the same cycle and changes their priorities; FVSjl does not do that.
- **`fvsCutTrees`** is not written in FVS either: it returns 1 and prints "Not yet implemented". For a cut use `fvsAddActivity` or `wk6`.
- **`fvsCloseFile`** does nothing: files are closed when they are complete.
- **Version text**: `fvsGetVersion` and the build information describe FVSjl, not the Fortran build.
- **Restart files** are FVSjl's own. Neither program can read the other's.
- The scratch files `<keyword file>_genrpt.txt` and `fort.1` are not written.
- An activity with fewer parameters than its keyword has: FVS then uses what an earlier activity left in memory, or memory that was never set.
  FVSjl uses zeros. Give all parameters.

## Tests

`test/integration/test_api.jl` runs the scripts of `test/fixtures/api` with the Julia functions and compares every returned value and the files the
run writes with what the Fortran libraries of IE, SN, CS and BC gave (`make_goldens.py`): all attributes at every stop point of three stands, and runs in which
trees are added, changed and thinned, and species attributes, event monitor variables, fuel and SVS data and activities are set.

`python3 build/library/test_library.py <output directory> [Fortran FVSie.so]` does the same with the compiled libraries, and checks threads,
signals, two variants in one process and `fork`. It is not part of the test suite. FVS's own
`tests/APImemTables/memtables_ctypes.py <output directory>/FVSie.so` tests the tables in memory.
