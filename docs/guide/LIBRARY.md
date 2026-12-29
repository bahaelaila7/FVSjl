# FVSjl as a library

FVS can be controlled by another program: `base/apisubs.f`, `base/cmdline.f` and `dbsqlite/dbstables.f` contain routines that start a run, stop it within
a cycle, and read or modify the stand while the run is stopped. The R package rFVS and Python programs use them through the shared libraries
`FVS<variant>.so`. FVSjl provides the same routines in two forms: as Julia functions, and in shared libraries that can be loaded in place of the Fortran ones.

## Use from Julia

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

The functions have the Fortran names and return the Fortran return codes. Values that Fortran returns through other arguments are the remaining elements of the
returned tuple, or are written into the vector that is passed. `src/api/session.jl` contains the run control (command line, stop points, restart),
`src/api/attributes.jl` the attributes, and `src/api/tables.jl` the output tables in memory; the return codes are given in the documentation of each function.
`FVSjl.API_TREE_NAMES`, `API_SPECIES_NAMES`, `API_SVS_NAMES` and `API_FFE_NAMES` list the attribute names.

A session with `api = false` does not store the data that only the attribute functions need; the command line program uses this setting.

Stop points: 7 after the keywords and before the calibration; 1 before and 2 after the first call of the event monitor in a cycle; 3 after the
cuts; 4 after the second call of the event monitor; 5 after growth and mortality are known and before they are applied; 6 before the
establishment. `fvsGetRestartCode` is 100 at the end of a stand. Stop points and restart files are described in
[COMMAND_LINE.md](COMMAND_LINE.md).

## The shared libraries

```bash
julia build/library/build.jl <output directory> [variant ...]
```

The build requires Linux, Julia 1.13, gcc (`CC` selects another compiler), 6 GB of memory and, the first time, network access. The files of all
24 variants are always created. The named variants are compiled in advance and start immediately; the others are compiled when a process uses them
for the first time, which takes one to several minutes. Without names, all variants are compiled in advance. `FVSJL_JOBS` sets the number of variants
that are compiled at the same time (default 2, with 3 GB of memory each).

The output directory then contains

| | |
|---|---|
| `FVS<v>.so` | one small library per variant; it exports the routines by the names gfortran and `bind(C)` give them |
| `fvsjl/lib` | the Julia runtime, and `libfvsjl_call.so`, the C code between the two |
| `fvsjl/share/julia` | FVSjl with its coefficient tables, the packages it uses, and the compiled code: one file for the parts that all variants share and one for each variant |

`FVS<v>.so` locates `fvsjl/` relative to its own location, so the directory can be moved as a whole. An installation of Julia or FVSjl is not required to use it.

The calling conventions are those of the Fortran library: `fvs_`, `fvstreeattr_`, … take the address of every argument, with or without the hidden
lengths of character arguments; `fvsTreeAttrC` and the corresponding functions take C strings; `CfvsTreeAttr` … take `char **`, as R's `.C`
passes strings. The eight names of the Fortran library that begin with `fvs` or `Cfvs` but are not part of the API (`fvsvol_`, `fvsoldfst_` …) are not included.

### Size

The directory with four variants compiled in advance (IE, SN, CS and BC) has a size of 424 MB:

| Part | Size |
|---|---|
| Julia runtime and compiler | 280 MB |
| Compiled code of FVSjl that all variants share | 50 MB |
| Compiled models: 30 MB for IE, which includes shared code, and about 10 MB for each other variant | 58 MB |
| Compiled packages, source code and coefficient tables | 36 MB |

Further variants compiled in advance add about 10 MB each. The library runs on every 64-bit x86 processor; `FVSJL_CPU_TARGET` selects a specific one for the build.

`build.jl` runs a synthetic stand of each variant during the build and stores the code that this requires. No function is left out: Julia compiles all other
functions when they are first needed in a process, which takes seconds. For this reason the library contains the Julia compiler. Future releases are planned
to be smaller: once the certification sweep has recorded which functions FVSjl uses, all of them can be compiled in advance, and the compiler can be left out.

The libraries have been built on Linux only. Windows and macOS require changes to `build.jl` and `fvsjl_call.c`.

### Notes for callers

- All FVS code runs in one thread that the library creates. Calls from several threads are processed sequentially.
- Several variants can be loaded in one process. Each has its own state, as in the Fortran libraries; they share the Julia runtime.
- Signals are handled by the caller: Ctrl-C reaches Python when the running call returns, as with the Fortran library.
- The library must not be used in a child process of `fork()` if the parent process has used it before (`parallel::mclapply` in R, `multiprocessing` with "fork" in
  Python): the library stops the child process with a message. A child process that makes the first call itself is supported, as is "spawn".
- A process can contain only one Julia runtime. The library cannot be used together with JuliaCall or juliacall in the same process.
- An error inside FVSjl is printed on standard error and ends FVS with return code 1.

### Python

No package is required: `ctypes` of the Python standard library loads the library. The module [`fvs.py`](tutorials/files/python/fvs.py) of the tutorial files contains the calls for the most common tasks:

```python
from fvs import FVS

fvs = FVS("lib/FVSie.so")
fvs.start("--keywordfile=stand.key")
fvs.stop_at(2, -1)                      # stop point 2 in every cycle

while fvs.run():                        # to the next stop
    if fvs.at_end_of_stand():
        continue
    dbh, tpa = fvs.trees("dbh"), fvs.trees("tpa")
    print(int(fvs.value("year")), fvs.value("bba"), max(dbh), sum(tpa))
    fvs.trees("special", [1 if d > 20 else 0 for d in dbh])       # change an attribute
    fvs.add_activity(int(fvs.value("year")), 225, [100, 1, 0, 999, 0, 999])
```

| Function of `fvs.py` | Routine of the library |
|---|---|
| `start(command_line)` | `fvsSetCmdLine` |
| `stop_at(point, year)` | `fvsSetStoppointCodes` |
| `run()` | `FVS`; returns `False` when all stands are finished |
| `at_end_of_stand()` | `fvsGetRestartCode` |
| `sizes()` | `fvsDimSizes` |
| `trees(name)`, `trees(name, values)` | `fvsTreeAttr`, get and set |
| `value(name)` | `fvsEvmonAttr`: variables of the Event Monitor, such as `bba` or `year` |
| `add_activity(year, code, parameters)` | `fvsAddActivity`; `225` is `THINBBA` |

Rules for calls that the module does not contain:

- The Fortran routines have lower-case names with an underscore (`fvsdimsizes_`). They take the address of every argument (`byref(c_int(…))`) and, for text, its length as an additional last argument.
- The routines that end with `C`, such as `fvsTreeAttrC`, take C strings and are easier to use for names. Provide a buffer with space (`create_string_buffer(name, 32)`), because the Fortran library pads names in place.
- One process holds one run per variant. Use separate processes to run stands in parallel; with `multiprocessing`, select the start method "spawn".

The same module works with the library compiled from the Fortran source. A complete example is given in [tutorial 19](tutorials/19-fvs-users.md#python).

### rFVS

In R, rFVS loads the library of a variant from a folder:

```r
library(rFVS)
fvsLoad("FVSie", bin = "lib")
fvsSetCmdLine("--keywordfile=stand.key")
fvsRun(2, 2055)                          # to stop point 2 in 2055
trees <- fvsGetTreeAttrs(c("dbh", "tpa"))
```

rFVS itself has not been tested with these libraries, because R was not available; its source is not part of the FVS repository. The following was verified: the
library exports every API name of `FVSie.so` as `bin/makefile` builds it, and the calls of `tests/APIviaR/Rapi.R` have counterparts in the scripts of
`test/fixtures/api`, which were run through Python's `ctypes` with all three calling conventions.

## Differences from the Fortran API

Not included:

| | Reason |
|---|---|
| `fvsvol_`, `fvsoldfst_`, `fvsoldgro_`, `fvsoldsec_`, `fvsstd_`, `fvsbrucedemars_`, `fvshannbare_`, `fvssierralog_` | Internal routines of FVS and NVEL whose names begin with `fvs`. No API caller uses them. |
| All other Fortran symbols (`grinit_`, `vollib_`, …) | A Fortran library exports every routine. FVSjl exports only the 56 of the API (`FVSjl.LIB_CALLS`). A program that takes NVEL's volume routines from `FVS<v>.so` needs the Fortran one. |
| ACD (Acadian) | Not part of FVSjl. |
| `<keyword file>_genrpt.txt`, `fort.1` | Scratch files that FVS does not delete. FVSjl creates none. |

Different:

| | FVS | FVSjl | Reason |
|---|---|---|---|
| Name and action strings | Padded in place with blanks, past the end of a shorter string; a C caller with string literals crashes | Not written to | A fault of FVS ([FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "the API writes into the caller's strings") |
| An activity with fewer parameters than its keyword has | Uses undefined memory contents for the others | Uses 0 | Not defined in FVS. Specify all parameters |
| `fvsCloseFile` | Closes a unit | Does nothing: files are open only while FVSjl writes to them | FVSjl has no Fortran units |
| Version and build information | The Fortran build | FVSjl | |
| Two or more variants in one process | Each library has its own Fortran COMMON | Each has its own session, in one Julia runtime | |
| A child of `fork()` | Works | Refused if the parent has used the library | Julia's threads do not exist in the child |
| A fault inside the program | Stops the process | Message on standard error, return code 1 | |

`fvsCutTrees` is not implemented in FVS either; as in FVS, it returns 1 and prints "Not yet implemented". Minor faults of the attribute functions
([FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "small faults") are reproduced, because a caller may depend on them.

## Tests

`test/integration/test_api.jl` runs the scripts of `test/fixtures/api` with the Julia functions and compares every returned value and all output files
with the results of the Fortran libraries of IE, SN, CS and BC (`make_goldens.py`): all attributes at every stop point of three stands, and runs in which
trees are added, modified and thinned, and species attributes, event monitor variables, fuel and SVS data and activities are set.

`python3 build/library/test_library.py <output directory> [Fortran FVSie.so]` performs the same tests with the compiled libraries, and also tests threads,
signals, two variants in one process and `fork`. It is not part of the test suite. The script
`tests/APImemTables/memtables_ctypes.py <output directory>/FVSie.so` of the FVS repository tests the tables in memory.
