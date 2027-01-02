# FVS restart files

FVSjl can continue a run from a restart file written by the Fortran program of the same variant, and it can write a restart file from which the Fortran program continues. The corresponding options are described in
[COMMAND_LINE.md](COMMAND_LINE.md), "The restart file", together with the FVSjl format, which is the default and preserves the complete state.

## File structure

`--stoppoint=code,year,file` stores COMMON (pg/putstd.f) and `--restart=file` reads it back (pg/getstd.f). The file contains no names, types or record marks:

| Part | Content |
|---|---|
| Header | Three 4-byte integers (stop point, year, length of the name) and the name of the keyword file (base/cmdline.f) |
| Each stand | Buffers of 1024 words with all numbers and switches, then buffers of 4096 characters |

The variables, their order and their number depend on the variant and on the extensions that a stand uses. A file can be read only by the variant that wrote it, and only by an FVS version with the
same COMMON blocks; files of older or newer releases may be incompatible. FVSjl uses the layout of the FVS version from which it was ported. FVSjl checks the header and the variant code in the first
stand; if neither matches, it reports that the file is not a restart file and ends with status 20.

## Implementation

The conversion takes place only when a stop file is written or read. The models and the state of a stand are independent of it, and a run without a stop does not use it.

| File (src/io) | Task |
|---|---|
| restart_file.jl | Session interface: header, sequence of stands |
| restart_layout.jl | Bytes ⇄ named arrays in the shape used in COMMON |
| restart_state.jl, restart_fire.jl, _climate, _cover, _econ, _rd, _organon, _ak, _bc, _svs, _keys | FVSjl's state ⇄ these arrays, for the stand and for each extension |
| restart_events.jl | Events and test variables of the Event Monitor, and the operation codes of FVS (which FVSjl keeps as well) |
| restart_rcon.jl | Site constants that FVS stores in COMMON and FVSjl does not |
| restart_reports.jl | The scratch file on which FVS collects the tables of the report |
| restart_cards.jl, restart_read.jl | Reading: activities and events are written as keyword cards and processed by FVSjl's keyword handlers; the values of the file then replace those set by the handlers and the setup |

The tables in data/restart are generated from the Fortran source. After a change of the source, regenerate them:

```bash
python3 tools/restart/make_layout.py  <Fortran source>                         # layout.txt, dims.txt
python3 tools/restart/make_rcon.py    <Fortran source> data/restart/rcon.txt
python3 tools/restart/make_evnames.py <Fortran source> data/restart/evnames.txt
julia --project tools/restart/make_init.jl <programs> <scratch folder>          # init.txt, from FVS with the corrections (below)
```

`<programs>` holds the reference programs (test/harness/sweep/reference) under the names FVS<v>_up, so that a stand continued by FVS has the corrected
starting values. OC and OP are built without organon_maxtre.patch: its larger arrays change the layout of the file.

## Information lost in a restart

The Fortran file does not contain the complete state, so a run continued from it can differ from the same run without a stop. This is the case in FVS, and FVSjl gives the same results as FVS when it reads the file,
apart from the cases in the next section. The FVSjl format preserves the complete state. The Fortran source lines are listed in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "pg/putstd.f, getstd.f".

| Information lost at the stop | Effect |
|---|---|
| The code of an IF whose expression FVS has rejected (FVS12) | FVS21 in every cycle after the restart, status 20 |
| Stumps cut before the stop | The stumps do not sprout. FVSjl gives a message when it writes the file |
| State of the insect models and of the white pine blister rust model | The run continues without these models. FVS gives no message; FVSjl names the model when it writes the file |
| Dead trees of the inventory (stop point 7) | Not in the file; see the next section |
| Summary rows from about cycle 11 on | The last rows are truncated |
| Height to the top diameter (HT2TD) | 0 or the value of another stand in the tree lists |
| SN: the ecological unit (PCOM) | Other site constants, also after a later SETSITE |
| NE: basal area by diameter class (EBAU), stop points 5 and 6 | Trees planted in that cycle grow as if without competition |
| Period of the growth measurement, stop points 1 to 4 of the first cycle | The serial correlation of growth takes the length of the cycle |
| Number of records before the thinning, stop points 3 and 4 of a cycle that can triple | `grincr.f:77` repeats the decision: the records are tripled if no more than a third of the maximum number remain, even if there were more before the thinning |
| ON: the species with the most basal area (IBASP) | The line of the density mortality is computed again at the restart: the number of trees differs in the following cycles |
| Ecological region, and the biomass totals of FIAVBC | Not stored |
| Files of OPEN cards | The units are closed: tree lists go to the end of `<keyword file>.trl`, the rows of FVSSTAND to `fort.27` |
| Parts of the report on the scratch file | Not printed if no later table requires them |

## Differences between FVSjl and FVS after a restart

In the following cases FVS stops or loses a value that is available in FVSjl. FVSjl does not reproduce this behavior.

| Case | FVS after a restart from its own file | FVSjl |
|---|---|---|
| Dead trees in the inventory, stop point 7 | Stops with a floating-point exception in most variants; continues with species 0 in the others | Continues without these trees |
| AK, stop point 6, establishment | PTPAA is 0, so different trees are established | Computes PTPAA from the trees of the file |
| AK: PRMFROST carried out before the stop | The switch LPERM is not stored: growth continues as without permafrost (`ak/dgf.f:503`, `ak/htgf.f:316`) | Continues with permafrost, as specified by the activity in the file |
| CRNMULT carried out before the stop | The multiplier and its diameter limits are local variables of `crown.f` and not stored: no effect on later cycles | Continues with the multiplier of the card, as without the stop. A card with the dub flag (field 7) has done its work on the crowns missing in the inventory and has no effect after the stop |
| BC, root disease, stop points 2 and 3 | Stops, or does not terminate | Continues |
| AK, BC, EM, IE, ON: sprouts of suckering species | Stops: `esuckr.f` divides by ASTPAR, which is not stored | Continues |
| WC, stop point 6, no living trees | Stops at `morts.f:463` | Continues |
| A stand without RDIN after one with root disease | Continues with the root disease of the preceding stand: `getstd.f:841` reads the model data for a stand that has them and does not clear them for a stand without | Continues without root disease |
| SVS without the fire model | `putstd.f:868` stores the constants of the snags (fall rate, decay, height loss) only with the fire model, but the pictures use them without it (`svsnage.f`). They are 0 after the restart: the run stops in `fmsfall.f`, or dead trees become soft immediately and keep their height | Continues with the constants of the variant |
| Root disease, more than 500 records, stop points 1 to 4 of a cycle that triples | `grincr.f:77` repeats the decision without the limit of the root disease model (`rdtrp.f`), whose arrays have 1500 elements. The run stops in `rdinsd.f` or does not terminate | Does not triple, as without the stop |
| COVER, stop point 6 | The row for the end of that cycle contains only 0: LCVATV is lost, `gradd.f:261` | Writes the row |

FVS also ends (FVS19, status 40) in the run that writes the file, when a stand has stopped and a later stand does not stop: `prtexm.f` finds the sample trees of the stopped stand in the scratch file. The
subsequent stands are neither run nor stored. FVSjl runs and stores them.

The DEBUG text also continues after a restart, because the names of the DEBUG cards are stored in the file. Some lines cannot match those of another FVS run, because FVS prints uninitialized variables (the
random `IDT=` of ESNUTR, `H,I1=` of the volume routines, `TPACRE=` of ESTAB), and COVER at stop point 6 writes the text of the row that FVS omits.

When tree lists of several units opened with OPEN are written to the same `.trl` file after a restart, FVS loses part of the text, because each unit has its own position in the file; FVSjl writes all of it.

In individual cases (cuts of the mistletoe and Climate-FVS fixtures) FVS also stopped when reading its own file; FVSjl continues in these cases.
