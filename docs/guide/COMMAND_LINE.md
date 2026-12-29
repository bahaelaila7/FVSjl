# The command line of FVS, stop points and restart

FVSjl can be started like FVS (base/main.f90, base/cmdline.f), stops at the same points and goes on from a restart file.

```bash
ln -s /path/to/FVSjl/bin/FVS FVSie          # the variant comes from the name, as with FVS
./FVSie --keywordfile=stand.key

fvsjl run --variant IE --keywordfile=stand.key       # the same
```

`fvsjl run` takes FVS's arguments and its own (`stand.key --variant IE --output csv -o out.csv`, `--landscape`; [TOOLS.md](TOOLS.md)). With one of FVS's
arguments, or with nothing but the variant, it is the program FVS. A `.yaml` file works as the keyword file too.

Julia compiles the model of a variant before its first stand runs, which takes minutes, much longer than the stand itself. `fvsjl run` keeps the compiled model, so this
happens once for each variant. `bin/FVS` and Julia programs of your own do not; store the variants for them first:

```bash
fvsjl variants IE SN
```

This writes the variants into the file `LocalPreferences.toml` beside `Project.toml` (`precompile = ["IE", "SN"]` under `[FVSjl]`) and builds FVSjl with them, once: about 3 minutes and 230 MB for the first, 80 seconds and 40 MB for each other. After that the first IE stand of a program took 5 seconds instead of 150.
Name only the variants you use: the build takes memory and time for each of them. All 24 at once needed more than 19 GB of memory (measured until it was stopped). Results do not change. What the made-up stand of the build (`src/precompile.jl`) does not reach is still compiled when it is needed. Every change of the source builds the
package again, so leave the list empty (`precompile = []`) while you work on the code.

## Arguments

| Argument | Meaning |
|---|---|
| `--keywordfile=name` | The keyword file. |
| `--stoppoint=code,year[,file]` | Stop at stop point `code` in the cycle that holds `year`. With a file name the stand is stored there. |
| `--restart=file` | Go on with the stands stored in `file`. A keyword file named as well is ignored. |
| `--stopformat=fvs` | Not of FVS, which passes over it: `--stoppoint` writes the restart file in the format of the Fortran program. Without it the file is FVSjl's own. |
| `--version`, `--build-info` | Print the version, or six lines about it, and end. Only as the first argument. |

They are read as cmdline.f reads them. The names are in lower case, there is no blank after `=`, and other arguments are passed over. An argument with `--` and no `=`
swallows the next one: `--other --keywordfile=s.key` names no keyword file. The whole line has at most 1024 characters, an argument 256, a file name 250.

Without a keyword file the program asks for the names of six files. An empty answer takes the keyword file's name with the usual extension. When the input ends before
the name of the report is given, the report is `fort.16`.

## Files

`stand.key` gives `stand.out`, and as the keywords ask `stand.sum`, `stand.trl`, `stand.chp`, `stand.fst`, `stand.sng`, `FVSOut.db` and so on. An older `.trl`, `.fst` and
`.sng` is deleted first. The name ends before the first `.k` in it, folders included, else before the first `.K`: `my.kit/stand.key` gives `my.out`. A name
without either gives `plain.out`, but `plai.sum`, `plai.trl`, and the trees come from `plai.tre`. FVS does the same.

The keyword SCREEN writes the summary table to the terminal as the run goes on.

## Exit status

Ten times the severity of the worst message, 0 to 50, with `STOP 20` or the like on the error output. 10 is a warning, 20 an error, such as a wrong keyword or no STOP. As with FVS,
the status is 0 when a keyword or restart file cannot be opened (the message is on the terminal), and a restarted run counts only its own messages. A file that is not a
restart file of this FVSjl gives 20. An unreadable `--stoppoint` gives 2.

FOFEM's error in the soil heating of a fire is a message of severity 2 as well: the run goes on and ends with 20 (fire/vbase/fmsoilheat.f:245).

## Stop points

| Code | The run stops |
|---:|---|
| 7 | once for a stand, after its keywords and trees are read, before the calibration |
| 1 | before the first call of the Event Monitor in a cycle |
| 2 | after it, before the thinnings |
| 3 | after the thinnings, before the second call of the Event Monitor |
| 4 | after it, before growth and mortality are computed |
| 5 | after growth and mortality are computed, before they are applied |
| 6 | after they are applied, before the establishment of new trees |
| -1 | at every one of them |

A code below -1 counts as -1, one above 7 as 7. Year -1 (or any below 0) means every cycle; year 0 switches the stop off. For stop point 7 the first cycle counts.

With a file each stand is stored when it first stops, and the run goes on with the next stand of the keyword file. Without a file the rest of the stand is not run.
`--restart` takes the stored stands one after the other, and may be given together with `--stoppoint`, to stop again later.

```bash
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop
./FVSie --restart=stand.stop
```

The two runs together give the `.sum`, the tables and the lines of the report and tree lists that a run without a stop gives. Three things differ, the first two as in FVS:
the table of the six example trees is left out of the report, the parts of several stands come in another order, and a stand after the first starts from what the stand before it
had left when it stopped, not at its end (this matters only for the few values FVS carries over from stand to stand).

## The restart file

There are two formats. `--restart` recognises them.

**FVSjl's own** is the default. It holds the whole state, so nothing is lost at the stop. It is bound to the version that wrote it: the source code of FVSjl and the version of
Julia must be the same, else the program says so and ends. Use it to go on with a run, not to keep one. A file takes about 2 MB for each stand. Read only files you trust: like
every file written with Julia's Serialization, one that was made for the purpose can run code.

**That of the Fortran program** of the same variant is written with `--stopformat=fvs`, and read without any argument:

```bash
FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop                          # Fortran
./FVSie --restart=stand.stop                                                         # FVSjl goes on
./FVSie --keywordfile=stand.key --stoppoint=2,2030,stand.stop --stopformat=fvs       # FVSjl; the Fortran program can go on
```

This file does not hold everything, and what it lacks is lost, as with FVS. [RESTART_FILES.md](RESTART_FILES.md) lists it, with the few places where FVSjl goes on otherwise than FVS.

## Where FVSjl differs from FVS

FVS loses part of its state at a stop; FVSjl does not with its own format ([FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "pg/putstd.f, getstd.f"). `--keywordfile= name`, with a blank, never ends in FVS; FVSjl
asks for the name. FVS leaves its scratch files `stand_RegenRpt.txt` and `stand_genrpt.txt` after a stop; FVSjl has none, except with `--stopformat=fvs`, where the program that goes on needs them. The heading before the questions names the variant.

## From Julia

`FvsSession` is one program; `fvs_step!` is one `CALL FVS(rtnCode)`. Between two steps `fvs_stand(ses)` is the stand and may be read and changed.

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
`fvsGetKeywordFileName`, `fvsGetICCode`. How the engine is cut at the stop points is described at the top of `src/api/session.jl`.

Tests: `test/integration/test_cmdline.jl`, against live FVS for IE, SN, CS and BC; `test/integration/test_restart_fvs.jl` for the restart files of the Fortran programs, all variants.
