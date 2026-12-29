# FVS command line, stop points and restart

FVSjl supports the command line of FVS (base/main.f90, base/cmdline.f), the same stop points, and restarting from a file.

```bash
ln -s /path/to/FVSjl/bin/FVS FVSie          # the variant comes from the name, as with FVS
./FVSie --keywordfile=stand.key

fvsjl run --variant IE --keywordfile=stand.key       # the same
```

`fvsjl run` accepts the arguments of FVS and its own (`stand.key --variant IE --output csv -o out.csv`, `--landscape`; [TOOLS.md](TOOLS.md)). If an FVS
argument is given, or only the variant, it behaves like the FVS program. A `.yaml` file can also be used as the keyword file.

Julia compiles the model of a variant before the first stand is run. Compilation takes several minutes, much longer than the simulation itself. `fvsjl run` stores the compiled model, so this
step occurs once for each variant. `bin/FVS` and user-written Julia programs do not store it; prepare the variants for them in advance:

```bash
fvsjl variants IE SN
```

The compiled code is stored in the folder `variants`, one small package for each variant. IE is always included, because its package also contains the code that all variants share. It takes about 4 minutes, 6 GB of memory and 30 MB on the disk;
each further variant takes about 2 minutes, 3 GB and 10 MB. `fvsjl variants ALL` prepares all 24. With `FVSJL_JOBS=3`, three variants are compiled at the same time.

After this preparation, the first stand of a program finishes within seconds instead of minutes. The results are not affected. Code that the synthetic stand of the preparation (`src/precompile.jl`) does not reach is still compiled when
it is first needed. In a Julia program, load the stored code of a variant before the first run:

```julia
using FVSjl
load_variant("SN")          # true if the variant is prepared; prepare_variant("SN") prepares it
```

Start Julia with the option `-g0`, as `fvsjl` does. The compiled code is then stored without debugging information, which makes it considerably smaller; error messages do not include the line numbers of this code. Processes with and without `-g0` do not share compiled code.

## Arguments

| Argument | Meaning |
|---|---|
| `--keywordfile=name` | The keyword file. |
| `--stoppoint=code,year[,file]` | Stop at stop point `code` in the cycle that contains `year`. If a file name is given, the stand is stored in this file. |
| `--restart=file` | Continue with the stands stored in `file`. A keyword file given in addition is ignored. |
| `--stopformat=fvs` | FVSjl only (FVS ignores it): `--stoppoint` writes the restart file in the format of the Fortran program. By default the file has the FVSjl format. |
| `--version`, `--build-info` | Print the version, or six lines of build information, and exit. Only as the first argument. |

The arguments are read in the same way as in cmdline.f. The names are in lower case, no blank is allowed after `=`, and other arguments are ignored. An argument with `--` but without `=`
causes the next argument to be skipped: `--other --keywordfile=s.key` specifies no keyword file. The command line is limited to 1024 characters, an argument to 256 and a file name to 250.

Without a keyword file the program requests the names of six files. An empty answer selects the name of the keyword file with the default extension. If the input ends before
the name of the report is given, the report is `fort.16`.

## Files

`stand.key` produces `stand.out` and, depending on the keywords, `stand.sum`, `stand.trl`, `stand.chp`, `stand.fst`, `stand.sng`, `FVSOut.db` and so on. Existing `.trl`, `.fst` and
`.sng` files are deleted first. The base name ends before the first `.k`, folders included, otherwise before the first `.K`: `my.kit/stand.key` gives `my.out`. A name
without either, such as `plain`, gives `plain.out`, but `plai.sum`, `plai.trl`, and the trees are read from `plai.tre`. This is the behavior of FVS.

The keyword SCREEN writes the summary table to the terminal during the run.

## Exit status

The exit status is ten times the severity of the most severe message, 0 to 50, with a line such as `STOP 20` on the error output. 10 is a warning, 20 an error, such as an invalid keyword or a missing STOP. As in FVS,
the status is 0 when a keyword or restart file cannot be opened (the message appears on the terminal), and a restarted run counts only its own messages. A file that is not a
restart file of this version of FVSjl gives 20. An invalid `--stoppoint` gives 2.

The FOFEM error in the soil heating of a fire is also a message of severity 2: the run continues and ends with status 20 (fire/vbase/fmsoilheat.f:245).

## Stop points

| Code | The run stops |
|---:|---|
| 7 | once for a stand, after its keywords and trees are read, before the calibration |
| 1 | before the first call of the Event Monitor in a cycle |
| 2 | after this call, before the thinnings |
| 3 | after the thinnings, before the second call of the Event Monitor |
| 4 | after this call, before growth and mortality are computed |
| 5 | after growth and mortality are computed, before they are applied |
| 6 | after growth and mortality are applied, before the establishment of new trees |
| -1 | at every stop point |

A code below -1 counts as -1, one above 7 as 7. Year -1 (or any negative year) means every cycle; year 0 disables the stop. For stop point 7 the first cycle applies.

If a file is given, each stand is stored at its first stop, and the run continues with the next stand of the keyword file. Without a file the remainder of the stand is not simulated.
`--restart` processes the stored stands in sequence and can be combined with `--stoppoint` to stop again later.

```bash
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop
./FVSie --restart=stand.stop
```

Together, the two runs produce the same `.sum`, tables, report lines and tree lists as a run without a stop. There are three differences, the first two as in FVS:
the table of the six example trees is omitted from the report; the parts of several stands appear in a different order; and each stand after the first starts from the state of the preceding stand
at its stop, not at its end (this affects only the few values that FVS carries over from stand to stand).

## The restart file

Two formats are supported. `--restart` detects the format automatically.

**The FVSjl format** is the default. It contains the complete state, so no information is lost at the stop. It can be read only by the version that wrote it: the source code of FVSjl and the version of
Julia must be identical, otherwise the program prints a message and ends. It is intended for continuing a run, not for long-term storage. A file requires about 2 MB for each stand. Read only files from trusted sources: like
all files written with Julia's Serialization, a manipulated file can execute code.

**The format of the Fortran program** of the same variant is written with `--stopformat=fvs` and read without an additional argument:

```bash
FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop                          # Fortran
./FVSie --restart=stand.stop                                                         # FVSjl goes on
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop --stopformat=fvs       # FVSjl; the Fortran program can go on
```

This format does not contain the complete state, and the missing information is lost, as in FVS. [RESTART_FILES.md](RESTART_FILES.md) lists the missing information and the few cases in which FVSjl continues differently from FVS.

## Differences from FVS

FVS loses part of its state at a stop; FVSjl does not when it uses its own format ([FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "pg/putstd.f, getstd.f"). With `--keywordfile= name` (with a blank), FVS does not terminate; FVSjl
requests the name. FVS leaves its scratch files `stand_RegenRpt.txt` and `stand_genrpt.txt` after a stop; FVSjl creates none, except with `--stopformat=fvs`, where the program that continues the run needs them. In FVSjl the heading before the file name prompts names the variant.

## Use from Julia

`FvsSession` corresponds to one FVS program and `fvs_step!` to one `CALL FVS(rtnCode)`. Between two steps `fvs_stand(ses)` returns the stand, which may be read and modified.

```julia
using FVSjl
ses = FvsSession(; variant = FVSjl.InlandEmpire())
fvsSetCmdLine(ses, "--keywordfile=stand.key")
fvsSetStoppointCodes(ses, 2, -1)             # pause before the thinnings of every cycle, without a file
while fvs_step!(ses) == 0
    fvsGetRestartCode(ses) == 100 && continue     # the end of a stand
    println(fvs_stand(ses).control.cycle, " ", stand_ba(fvs_stand(ses)))
end
```

The other functions have the names and meanings of base/cmdline.f: `fvsGetRtnCode`, `fvsSetRtnCode`, `fvsGetStoppointCodes`, `fvsGetRestartCode`, `fvsRestart`, `fvsRestartLastStand`,
`fvsGetKeywordFileName`, `fvsGetICCode`. The implementation of the stop points is described at the top of `src/api/session.jl`.

Tests: `test/integration/test_cmdline.jl`, against live FVS for IE, SN, CS and BC; `test/integration/test_restart_fvs.jl` for the restart files of the Fortran programs, all variants.
