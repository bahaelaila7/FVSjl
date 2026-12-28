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

This needs Julia 1.13, gcc and gfortran (`CC` and `FC` name others) and, the first time, the network: PackageCompiler is not a dependency of FVSjl
and goes into an environment of its own in the output directory. The variants named are compiled in advance. Building takes long and much memory, so name only
the variants you need. All 24 at once has not been tried.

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

Measured on Linux x86-64, a computer with 8 cores and 30 GB that had other work at the same time:

| | IE, SN, CS, BC | IE, SN |
|---|---|---|
| Time of the build | 29 min | 30 min |
| Largest memory of the build | 14.1 GB | 13.6 GB |
| `libfvsjl.so` | 745 MB | 640 MB |
| The whole output directory | 1.0 GB | 0.9 GB |
| Loading two variants and the first call (Python) | 0.24 s | 0.35 s |
| Memory of a process after runs in two variants | 534 MB | 529 MB |

The Fortran library of IE has 13 MB and starts at once. `build.jl` runs a made-up stand of each variant while it builds; what that run does not reach is compiled when a
caller first needs it, which takes seconds. Only Linux has been tried. Windows and macOS need changes to `build.jl` and `fvsjl_call.c`.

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

Not there:

| | Reason |
|---|---|
| `fvsvol_`, `fvsoldfst_`, `fvsoldgro_`, `fvsoldsec_`, `fvsstd_`, `fvsbrucedemars_`, `fvshannbare_`, `fvssierralog_` | Internal routines of FVS and NVEL whose names begin with `fvs`. No API caller uses them. |
| All other Fortran symbols (`grinit_`, `vollib_`, …) | A Fortran library exports every routine. FVSjl exports only the 56 of the API (`FVSjl.LIB_CALLS`). A program that takes NVEL's volume routines from `FVS<v>.so` needs the Fortran one. |
| ACD (Acadian) | Not part of FVSjl. |
| Exchange of restart files with Fortran FVS | FVSjl's file has its own format ([COMMAND_LINE.md](COMMAND_LINE.md)). |
| `<keyword file>_genrpt.txt`, `fort.1` | Scratch files that FVS leaves behind. FVSjl has none. |

Different:

| | FVS | FVSjl | Reason |
|---|---|---|---|
| Name and action strings | Padded in place with blanks, past the end of a shorter string; a C caller with string literals crashes | Not written to | A fault of FVS ([FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md), "the API writes into the caller's strings") |
| `wk6`, get | What the last routine left in the work array | What the caller has set for this cycle's cuts, else 0 | FVSjl has no such shared array |
| `wk6`, set | At any time, overwritten by the next routine that uses it | Kept at stop points 1 and 2, where `fvsCutNow` needs it; ignored at others | The same |
| Cut code -1 (`fvsCutNow`) and then another thinning in the same cycle | The -1 also changes the amounts of the second thinning | It counts for its own THINPRSC only | A fault of FVS, found by reading (vbase/cuts.f:314, 1201) |
| An activity with fewer parameters than its keyword has | Uses what is left in memory for the others | Uses 0 | Not defined in FVS. Give all parameters |
| `fvsCloseFile` | Closes a unit | Does nothing: files are open only while FVSjl writes to them | FVSjl has no Fortran units |
| Version and build information | The Fortran build | FVSjl | |
| Two or more variants in one process | Each library has its own Fortran COMMON | Each has its own session, in one Julia runtime | |
| A child of `fork()` | Works | Refused if the parent has used the library | Julia's threads do not exist in the child |
| A fault inside the program | Stops the process | Message on standard error, return code 1 | |

`fvsCutTrees` is not written in FVS either; like FVS it returns 1 and prints "Not yet implemented". The small faults of the attribute functions
([FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md), "small faults") are reproduced, because a caller may depend on them.

## Tests

`test/integration/test_api.jl` runs the scripts of `test/fixtures/api` with the Julia functions and compares every returned value and the files the
run writes with what the Fortran libraries of IE, SN, CS and BC gave (`make_goldens.py`): all attributes at every stop point of three stands, and runs in which
trees are added, changed and thinned, and species attributes, event monitor variables, fuel and SVS data and activities are set.

`python3 build/library/test_library.py <output directory> [Fortran FVSie.so]` does the same with the compiled libraries, and checks threads,
signals, two variants in one process and `fork`. It is not part of the test suite. FVS's own
`tests/APImemTables/memtables_ctypes.py <output directory>/FVSie.so` tests the tables in memory.
